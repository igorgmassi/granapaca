import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'apk_installer_base.dart';
import 'app_update_service.dart';

const String apkInstallerChannelName =
    'io.github.igorgmassi.granapaca/apk_installer';

typedef NativeApkInstallInvoker =
    Future<Map<Object?, Object?>> Function(
      String filePath,
      String expectedSha256,
    );
typedef NativeUpdatesDirResolver = Future<String?> Function();
typedef NativePermissionSettingsOpener = Future<bool> Function();
typedef DesktopUrlOpener = Future<bool> Function(Uri uri);

class IoApkInstaller implements ApkInstaller {
  IoApkInstaller({
    MethodChannel? channel,
    HttpClient Function()? clientFactory,
    bool Function()? isAndroidPlatform,
    bool Function()? isDesktopPlatform,
    this._nativeInstaller,
    this._updatesDirResolver,
    this._permissionSettingsOpener,
    this._desktopUrlOpener,
    this.maxApkBytes = defaultMaxApkBytes,
    this.maxRedirects = defaultMaxRedirects,
    this.connectionTimeout = defaultConnectionTimeout,
    this.chunkTimeout = defaultChunkTimeout,
    this.totalTimeout = defaultTotalTimeout,
  }) : _channel = channel ?? const MethodChannel(apkInstallerChannelName),
       _clientFactory = clientFactory ?? HttpClient.new,
       _isAndroidPlatform = isAndroidPlatform ?? (() => Platform.isAndroid),
       _isDesktopPlatform =
           isDesktopPlatform ??
           (() => Platform.isMacOS || Platform.isLinux || Platform.isWindows);

  static const int defaultMaxApkBytes = 180 * 1024 * 1024;
  static const int defaultMaxRedirects = 5;
  static const Duration defaultConnectionTimeout = Duration(seconds: 15);
  static const Duration defaultChunkTimeout = Duration(seconds: 30);
  static const Duration defaultTotalTimeout = Duration(minutes: 2);

  final MethodChannel _channel;
  final HttpClient Function() _clientFactory;
  final bool Function() _isAndroidPlatform;
  final bool Function() _isDesktopPlatform;
  final NativeApkInstallInvoker? _nativeInstaller;
  final NativeUpdatesDirResolver? _updatesDirResolver;
  final NativePermissionSettingsOpener? _permissionSettingsOpener;
  final DesktopUrlOpener? _desktopUrlOpener;
  final int maxApkBytes;
  final int maxRedirects;
  final Duration connectionTimeout;
  final Duration chunkTimeout;
  final Duration totalTimeout;

  bool _disposed = false;
  int _generation = 0;
  HttpClient? _activeClient;
  int _downloadCounter = 0;
  final Set<String> _activeTempPaths = <String>{};

  @override
  bool get canInstallDirectly => _isAndroidPlatform();

  @override
  bool get canOpenOfficialLink => _isDesktopPlatform() || _isAndroidPlatform();

  @override
  Future<ApkInstallResult> downloadAndInstall(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    if (_disposed) {
      return const ApkInstallResult(
        status: ApkInstallStatus.cancelled,
        message: 'Download cancelado.',
      );
    }

    if (!canInstallDirectly) {
      return openOfficialDownload(release, preferReleasePage: false);
    }

    final expectedSha256 = AppUpdateService.normalizeSha256(release.sha256);
    if (expectedSha256 == null) {
      return const ApkInstallResult(
        status: ApkInstallStatus.error,
        message: 'Digest SHA-256 ausente ou inválido na release.',
      );
    }

    final initialUri = AppUpdateService.tryParseTrustedAssetUrl(
      release.apkUrl.toString(),
    );
    if (initialUri == null) {
      return const ApkInstallResult(
        status: ApkInstallStatus.untrustedUrl,
        message: 'URL do APK fora dos hosts oficiais permitidos.',
      );
    }

    if (cancelToken?.isCancelled ?? false) {
      return ApkInstallResult(
        status: ApkInstallStatus.cancelled,
        expectedSha256: expectedSha256,
        message: 'Download cancelado.',
      );
    }

    final generation = ++_generation;
    final previousClient = _activeClient;
    final client = _clientFactory();
    client.connectionTimeout = connectionTimeout;
    _activeClient = client;
    previousClient?.close(force: true);

    void onCancel() {
      if (identical(_activeClient, client)) {
        client.close(force: true);
      }
    }

    cancelToken?.addListener(onCancel);

    File? tempFile;
    IOSink? sink;
    var keepFileForInstall = false;
    var receivedBytes = 0;

    try {
      final responseResult = await _openTrustedStream(
        client: client,
        initialUri: initialUri,
        expectedSha256: expectedSha256,
        generation: generation,
        cancelToken: cancelToken,
      );
      if (responseResult.error != null) {
        return responseResult.error!;
      }

      final response = responseResult.response!;
      if (response.statusCode != 200) {
        return ApkInstallResult(
          status: ApkInstallStatus.error,
          expectedSha256: expectedSha256,
          httpStatusCode: response.statusCode,
          message:
              'Falha ao baixar o APK (HTTP ${response.statusCode}). Tente novamente.',
        );
      }

      final declaredLength = response.contentLength;
      if (declaredLength > maxApkBytes) {
        return ApkInstallResult(
          status: ApkInstallStatus.error,
          expectedSha256: expectedSha256,
          message: 'O arquivo de atualização excede o limite máximo permitido.',
        );
      }

      final totalBytes = declaredLength > 0 ? declaredLength : null;
      final updatesDir = await _resolveUpdatesDir();
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          message: 'Download cancelado.',
        );
      }

      await _cleanupStaleApks(updatesDir);
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          message: 'Download cancelado.',
        );
      }
      final fileName =
          'granapaca-update-${DateTime.now().microsecondsSinceEpoch}-${++_downloadCounter}.apk';
      tempFile = File('${updatesDir.path}${Platform.pathSeparator}$fileName');
      _activeTempPaths.add(tempFile.path);
      sink = tempFile.openWrite();

      final hasher = Sha256StreamingHasher();
      final deadline = DateTime.now().add(totalTimeout);
      final iterator = StreamIterator<List<int>>(response);

      try {
        while (true) {
          if (_isAborted(generation, cancelToken)) {
            return ApkInstallResult(
              status: ApkInstallStatus.cancelled,
              expectedSha256: expectedSha256,
              bytesDownloaded: receivedBytes,
              message: 'Download cancelado.',
            );
          }

          final remaining = deadline.difference(DateTime.now());
          if (remaining <= Duration.zero) {
            return ApkInstallResult(
              status: ApkInstallStatus.error,
              expectedSha256: expectedSha256,
              bytesDownloaded: receivedBytes,
              message: 'Tempo limite excedido ao baixar o APK.',
            );
          }

          final waitWindow = remaining < chunkTimeout
              ? remaining
              : chunkTimeout;
          final hasNext = await iterator.moveNext().timeout(waitWindow);
          if (!hasNext) break;

          if (_isAborted(generation, cancelToken)) {
            return ApkInstallResult(
              status: ApkInstallStatus.cancelled,
              expectedSha256: expectedSha256,
              bytesDownloaded: receivedBytes,
              message: 'Download cancelado.',
            );
          }

          final chunk = iterator.current;
          receivedBytes += chunk.length;
          if (receivedBytes > maxApkBytes) {
            return ApkInstallResult(
              status: ApkInstallStatus.error,
              expectedSha256: expectedSha256,
              bytesDownloaded: receivedBytes,
              message:
                  'O arquivo de atualização excede o limite máximo permitido.',
            );
          }

          hasher.add(chunk);
          sink.add(chunk);
          onProgress?.call(
            ApkDownloadProgress(
              receivedBytes: receivedBytes,
              totalBytes: totalBytes,
            ),
          );
        }
      } finally {
        await iterator.cancel();
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }

      if (receivedBytes <= 0) {
        return ApkInstallResult(
          status: ApkInstallStatus.error,
          expectedSha256: expectedSha256,
          bytesDownloaded: 0,
          message: 'O APK baixado está vazio.',
        );
      }

      final computedSha256 = hasher.finishHex();
      if (!constantTimeEqualsHex(expectedSha256, computedSha256)) {
        return ApkInstallResult(
          status: ApkInstallStatus.sha256Mismatch,
          expectedSha256: expectedSha256,
          computedSha256: computedSha256,
          bytesDownloaded: receivedBytes,
          message:
              'Verificação de integridade SHA-256 falhou. O arquivo foi descartado por segurança.',
        );
      }

      final nativeResult = await _invokeNativeInstall(
        tempFile.path,
        expectedSha256,
      );
      final statusText =
          (nativeResult['status'] as String?)?.trim().toLowerCase() ?? 'error';
      final nativeMessage = (nativeResult['message'] as String?)?.trim();
      final nativeSha = (nativeResult['computedSha256'] as String?)?.trim();

      if (statusText == 'installer_launched' ||
          statusText == 'permission_required') {
        keepFileForInstall = true;
      }

      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          computedSha256: computedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Instalação cancelada.',
        );
      }

      switch (statusText) {
        case 'installer_launched':
          return ApkInstallResult(
            status: ApkInstallStatus.installerLaunched,
            expectedSha256: expectedSha256,
            computedSha256: nativeSha ?? computedSha256,
            bytesDownloaded: receivedBytes,
            message:
                nativeMessage ??
                'Integridade SHA-256 confirmada. Siga as instruções do instalador do Android.',
          );
        case 'permission_required':
          return ApkInstallResult(
            status: ApkInstallStatus.permissionRequired,
            expectedSha256: expectedSha256,
            computedSha256: nativeSha ?? computedSha256,
            bytesDownloaded: receivedBytes,
            message:
                nativeMessage ??
                'Autorize a instalação de apps desconhecidos para concluir a atualização.',
          );
        case 'sha256_mismatch':
          return ApkInstallResult(
            status: ApkInstallStatus.sha256Mismatch,
            expectedSha256: expectedSha256,
            computedSha256: nativeSha ?? computedSha256,
            bytesDownloaded: receivedBytes,
            message:
                nativeMessage ??
                'Verificação de integridade SHA-256 falhou no instalador. O arquivo foi removido.',
          );
        case 'cancelled':
          return ApkInstallResult(
            status: ApkInstallStatus.cancelled,
            expectedSha256: expectedSha256,
            bytesDownloaded: receivedBytes,
            message: nativeMessage ?? 'Instalação cancelada.',
          );
        case 'unavailable':
        case 'unsupported':
          return ApkInstallResult(
            status: ApkInstallStatus.unsupportedPlatform,
            expectedSha256: expectedSha256,
            bytesDownloaded: receivedBytes,
            message:
                nativeMessage ??
                'O instalador nativo não está disponível neste dispositivo.',
          );
        default:
          return ApkInstallResult(
            status: ApkInstallStatus.error,
            expectedSha256: expectedSha256,
            bytesDownloaded: receivedBytes,
            message:
                nativeMessage ??
                'Não foi possível iniciar a instalação do APK.',
          );
      }
    } on HandshakeException {
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Falha de conexão segura (TLS) ao baixar o APK.',
      );
    } on TlsException {
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Falha de conexão segura (TLS) ao baixar o APK.',
      );
    } on TimeoutException {
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Tempo esgotado ao baixar o APK. Tente novamente.',
      );
    } on SocketException {
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Sem conexão com a internet durante o download do APK.',
      );
    } on HttpException {
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Erro de rede durante o download do APK.',
      );
    } on MissingPluginException {
      return ApkInstallResult(
        status: ApkInstallStatus.unsupportedPlatform,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Canal nativo de instalação indisponível nesta compilação.',
      );
    } on PlatformException catch (error) {
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: error.message ?? 'Não foi possível acionar o instalador Android.',
      );
    } catch (_) {
      if (_isAborted(generation, cancelToken)) {
        return ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          expectedSha256: expectedSha256,
          bytesDownloaded: receivedBytes,
          message: 'Download cancelado.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        bytesDownloaded: receivedBytes,
        message: 'Não foi possível baixar o APK agora.',
      );
    } finally {
      cancelToken?.removeListener(onCancel);
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (tempFile != null) {
        _activeTempPaths.remove(tempFile.path);
        if (!keepFileForInstall) {
          await _deleteQuietly(tempFile);
        }
      }
      client.close(force: true);
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  @override
  Future<ApkInstallResult> openOfficialDownload(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  }) async {
    if (_disposed) {
      return const ApkInstallResult(
        status: ApkInstallStatus.cancelled,
        message: 'Ação cancelada.',
      );
    }

    final uri = selectTrustedOfficialUri(
      release,
      preferReleasePage: preferReleasePage,
    );
    if (uri == null) {
      return const ApkInstallResult(
        status: ApkInstallStatus.untrustedUrl,
        message: 'Endereço de download fora dos hosts oficiais permitidos.',
      );
    }

    try {
      bool opened;
      if (_desktopUrlOpener != null) {
        opened = await _desktopUrlOpener(uri);
      } else if (_isAndroidPlatform()) {
        opened =
            (await _channel.invokeMethod<bool>(
              'openExternalUrl',
              <String, Object>{'url': uri.toString()},
            )) ??
            false;
      } else if (_isDesktopPlatform()) {
        opened = await _launchDesktopUrl(uri);
      } else {
        return ApkInstallResult(
          status: ApkInstallStatus.unsupportedPlatform,
          openedUrl: uri,
          message:
              'A abertura automática do link oficial não está disponível nesta plataforma.',
        );
      }

      if (!opened) {
        return ApkInstallResult(
          status: ApkInstallStatus.error,
          openedUrl: uri,
          message: 'Não foi possível abrir o navegador para o link oficial.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.openedExternalLink,
        openedUrl: uri,
        message: 'Link oficial aberto no navegador.',
      );
    } on MissingPluginException {
      return ApkInstallResult(
        status: ApkInstallStatus.unsupportedPlatform,
        openedUrl: uri,
        message:
            'A abertura automática do link oficial não está disponível nesta compilação.',
      );
    } on PlatformException {
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        openedUrl: uri,
        message: 'Não foi possível abrir o link oficial neste dispositivo.',
      );
    } catch (_) {
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        openedUrl: uri,
        message: 'Não foi possível abrir o link oficial de download.',
      );
    }
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    if (_disposed || !canInstallDirectly) return false;
    try {
      if (_permissionSettingsOpener != null) {
        return await _permissionSettingsOpener();
      }
      return (await _channel.invokeMethod<bool>(
            'openInstallPermissionSettings',
          )) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    final client = _activeClient;
    _activeClient = null;
    client?.close(force: true);
  }

  Future<({HttpClientResponse? response, ApkInstallResult? error})>
  _openTrustedStream({
    required HttpClient client,
    required Uri initialUri,
    required String expectedSha256,
    required int generation,
    required ApkDownloadCancelToken? cancelToken,
  }) async {
    var currentUri = initialUri;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (_isAborted(generation, cancelToken)) {
        return (
          response: null,
          error: ApkInstallResult(
            status: ApkInstallStatus.cancelled,
            expectedSha256: expectedSha256,
            message: 'Download cancelado.',
          ),
        );
      }

      if (AppUpdateService.tryParseTrustedAssetUrl(currentUri.toString()) ==
          null) {
        return (
          response: null,
          error: ApkInstallResult(
            status: ApkInstallStatus.untrustedUrl,
            expectedSha256: expectedSha256,
            message: 'URL de download fora dos hosts oficiais permitidos.',
          ),
        );
      }

      final request = await client
          .openUrl('GET', currentUri)
          .timeout(connectionTimeout);
      if (_isAborted(generation, cancelToken)) {
        return (
          response: null,
          error: ApkInstallResult(
            status: ApkInstallStatus.cancelled,
            expectedSha256: expectedSha256,
            message: 'Download cancelado.',
          ),
        );
      }
      request.followRedirects = false;
      request.maxRedirects = 0;
      request.headers.set('Accept', 'application/vnd.android.package-archive');
      request.headers.set('User-Agent', 'GranaPaCa-App');

      final response = await request.close().timeout(connectionTimeout);
      if (_isRedirectStatus(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (hop >= maxRedirects) {
          return (
            response: null,
            error: ApkInstallResult(
              status: ApkInstallStatus.error,
              expectedSha256: expectedSha256,
              httpStatusCode: response.statusCode,
              message: 'Muitos redirecionamentos ao baixar o APK.',
            ),
          );
        }
        try {
          await response.drain<void>().timeout(const Duration(seconds: 2));
        } catch (_) {}
        final trimmed = location?.trim() ?? '';
        if (!_passesRawRedirectSafety(trimmed)) {
          return (
            response: null,
            error: ApkInstallResult(
              status: ApkInstallStatus.untrustedUrl,
              expectedSha256: expectedSha256,
              httpStatusCode: response.statusCode,
              message: 'Redirecionamento inválido ou não permitido.',
            ),
          );
        }
        final refUri = Uri.tryParse(trimmed);
        if (refUri == null) {
          return (
            response: null,
            error: ApkInstallResult(
              status: ApkInstallStatus.untrustedUrl,
              expectedSha256: expectedSha256,
              httpStatusCode: response.statusCode,
              message: 'Redirecionamento malformado bloqueado.',
            ),
          );
        }
        final nextUri = currentUri.resolveUri(refUri);
        if (AppUpdateService.tryParseTrustedAssetUrl(nextUri.toString()) ==
            null) {
          return (
            response: null,
            error: ApkInstallResult(
              status: ApkInstallStatus.untrustedUrl,
              expectedSha256: expectedSha256,
              httpStatusCode: response.statusCode,
              message: 'Redirecionamento para host não confiável bloqueado.',
            ),
          );
        }
        currentUri = nextUri;
        continue;
      }

      return (response: response, error: null);
    }

    return (
      response: null,
      error: ApkInstallResult(
        status: ApkInstallStatus.error,
        expectedSha256: expectedSha256,
        message: 'Muitos redirecionamentos ao baixar o APK.',
      ),
    );
  }

  Future<Directory> _resolveUpdatesDir() async {
    String? nativeDir;
    if (_updatesDirResolver != null) {
      nativeDir = await _updatesDirResolver();
    } else {
      nativeDir = await _channel.invokeMethod<String>('getUpdatesCacheDir');
    }
    if (nativeDir == null || nativeDir.trim().isEmpty) {
      throw const FileSystemException(
        'Diretório privado de cache de atualizações indisponível.',
      );
    }
    final directory = Directory(nativeDir.trim());
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<Map<Object?, Object?>> _invokeNativeInstall(
    String filePath,
    String expectedSha256,
  ) async {
    if (_nativeInstaller != null) {
      return _nativeInstaller(filePath, expectedSha256);
    }
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'installApk',
      <String, Object>{
        'filePath': filePath,
        'expectedSha256': expectedSha256,
      },
    );
    return raw ?? const <Object?, Object?>{'status': 'error'};
  }

  Future<void> _cleanupStaleApks(Directory directory) async {
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File &&
            entity.path.toLowerCase().endsWith('.apk') &&
            !_activeTempPaths.contains(entity.path)) {
          await _deleteQuietly(entity);
        }
      }
    } catch (_) {}
  }

  static final RegExp _controlCharsPattern = RegExp(r'[\x00-\x1f\x7f]');
  static final RegExp _encodedControlCharsPattern = RegExp(
    r'%(?:00|0d|0a)',
    caseSensitive: false,
  );
  static final RegExp _invalidPercentEncodingPattern = RegExp(
    r'%(?![0-9a-fA-F]{2})',
  );
  static final RegExp _encodedTraversalPattern = RegExp(
    r'%(?:2e|2f|5c)',
    caseSensitive: false,
  );
  static final RegExp _schemeAuthorityPattern = RegExp(
    r'^[A-Za-z][A-Za-z0-9+.-]*://',
  );

  static bool _passesRawRedirectSafety(String rawUrl) {
    if (rawUrl.isEmpty) return false;
    if (rawUrl.contains('\\')) return false;
    if (_controlCharsPattern.hasMatch(rawUrl)) return false;
    if (_encodedControlCharsPattern.hasMatch(rawUrl)) return false;
    if (_invalidPercentEncodingPattern.hasMatch(rawUrl)) return false;
    if (_hasAuthorityUserInfo(rawUrl)) return false;
    final rawPath = _extractRawPath(rawUrl);
    if (_encodedTraversalPattern.hasMatch(rawPath)) return false;
    return !rawPath
        .split('/')
        .any((segment) => segment == '.' || segment == '..');
  }

  static bool _hasAuthorityUserInfo(String rawUrl) {
    final match = _schemeAuthorityPattern.matchAsPrefix(rawUrl);
    final authorityStart = match != null
        ? match.end
        : (rawUrl.startsWith('//') ? 2 : -1);
    if (authorityStart < 0) return false;
    var authorityEnd = rawUrl.length;
    for (final delimiter in const <String>['/', '?', '#']) {
      final index = rawUrl.indexOf(delimiter, authorityStart);
      if (index >= 0 && index < authorityEnd) authorityEnd = index;
    }
    return rawUrl.substring(authorityStart, authorityEnd).contains('@');
  }

  static String _extractRawPath(String rawUrl) {
    final match = _schemeAuthorityPattern.matchAsPrefix(rawUrl);
    final authorityStart = match != null
        ? match.end
        : (rawUrl.startsWith('//') ? 2 : -1);
    final int pathStart;
    if (authorityStart < 0) {
      pathStart = 0;
    } else {
      final slashIndex = rawUrl.indexOf('/', authorityStart);
      final queryIndex = rawUrl.indexOf('?', authorityStart);
      final fragmentIndex = rawUrl.indexOf('#', authorityStart);
      var boundary = rawUrl.length;
      if (queryIndex >= 0 && queryIndex < boundary) boundary = queryIndex;
      if (fragmentIndex >= 0 && fragmentIndex < boundary) {
        boundary = fragmentIndex;
      }
      if (slashIndex < 0 || slashIndex >= boundary) return '';
      pathStart = slashIndex;
    }
    final queryStart = rawUrl.indexOf('?', pathStart);
    final fragmentStart = rawUrl.indexOf('#', pathStart);
    var end = rawUrl.length;
    if (queryStart >= 0 && queryStart < end) end = queryStart;
    if (fragmentStart >= 0 && fragmentStart < end) end = fragmentStart;
    return rawUrl.substring(pathStart, end);
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  bool _isAborted(int generation, ApkDownloadCancelToken? cancelToken) =>
      _disposed || generation != _generation || (cancelToken?.isCancelled ?? false);

  static bool _isRedirectStatus(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  static Future<bool> _launchDesktopUrl(Uri uri) async {
    final safeUrl = uri.toString();
    final ProcessResult result;
    if (Platform.isMacOS) {
      result = await Process.run('open', <String>[safeUrl]);
    } else if (Platform.isLinux) {
      result = await Process.run('xdg-open', <String>[safeUrl]);
    } else if (Platform.isWindows) {
      result = await Process.run('rundll32.exe', <String>[
        'url.dll,FileProtocolHandler',
        safeUrl,
      ]);
    } else {
      return false;
    }
    return result.exitCode == 0;
  }
}

ApkInstaller createDefaultApkInstaller() => IoApkInstaller();
