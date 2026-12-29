import 'dart:convert';

import '../api/http_transport.dart';
import '../config/app_build_info.dart';

/// Origin used to resolve the latest published release metadata.
enum AppUpdateSource { manifest, githubReleasesApi }

/// Outcome of a public update check.
enum AppUpdateStatus { upToDate, updateAvailable, unsupportedPlatform, error }

/// Reason why a remote release is considered newer than the running build.
enum AppUpdateReason { newerVersion, newerBuild, newerCommit }

/// Categorized error kinds returned without throwing exceptions to the UI.
enum AppUpdateErrorKind {
  offline,
  timeout,
  tls,
  rateLimited,
  notFound,
  httpError,
  invalidResponse,
  invalidSha256,
  untrustedUrl,
  disposed,
  unknown,
}

/// Minimal semantic version representation following SemVer 2.0.0 ordering.
class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.prerelease = const [],
    this.buildMetadata = '',
  });

  final int major;
  final int minor;
  final int patch;
  final List<String> prerelease;
  final String buildMetadata;

  bool get isPrerelease => prerelease.isNotEmpty;

  static final RegExp _pattern = RegExp(
    r'^[vV]?(\d+)\.(\d+)\.(\d+)'
    r'(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?'
    r'(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
  );
  static final RegExp _digitsOnly = RegExp(r'^\d+$');
  static final RegExp _leadingZeros = RegExp(r'^0+');

  /// Parses [raw] into a [SemanticVersion], returning `null` if malformed.
  static SemanticVersion? tryParse(String raw) {
    final trimmed = raw.trim();
    final match = _pattern.firstMatch(trimmed);
    if (match == null) return null;

    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) return null;

    final rawPre = match.group(4);
    final preParts = (rawPre == null || rawPre.isEmpty)
        ? const <String>[]
        : rawPre.split('.');
    final buildMeta = match.group(5) ?? '';

    return SemanticVersion(
      major: major,
      minor: minor,
      patch: patch,
      prerelease: preParts,
      buildMetadata: buildMeta,
    );
  }

  /// Canonical version string without leading `v` or build metadata.
  String get normalized {
    final core = '$major.$minor.$patch';
    if (prerelease.isEmpty) return core;
    return '$core-${prerelease.join('.')}';
  }

  @override
  int compareTo(SemanticVersion other) {
    final majorCmp = major.compareTo(other.major);
    if (majorCmp != 0) return majorCmp;

    final minorCmp = minor.compareTo(other.minor);
    if (minorCmp != 0) return minorCmp;

    final patchCmp = patch.compareTo(other.patch);
    if (patchCmp != 0) return patchCmp;

    if (!isPrerelease && !other.isPrerelease) return 0;
    if (!isPrerelease) return 1;
    if (!other.isPrerelease) return -1;

    final minLen = prerelease.length < other.prerelease.length
        ? prerelease.length
        : other.prerelease.length;
    for (var i = 0; i < minLen; i++) {
      final a = prerelease[i];
      final b = other.prerelease[i];
      if (a == b) continue;

      final aIsNum = _digitsOnly.hasMatch(a);
      final bIsNum = _digitsOnly.hasMatch(b);
      if (aIsNum && bIsNum) {
        return _compareNumericIdentifiers(a, b);
      }
      if (aIsNum) return -1;
      if (bIsNum) return 1;
      return a.compareTo(b);
    }
    return prerelease.length.compareTo(other.prerelease.length);
  }

  @override
  String toString() =>
      buildMetadata.isEmpty ? normalized : '$normalized+$buildMetadata';

  static int _compareNumericIdentifiers(String a, String b) {
    final trimmedA = a.replaceFirst(_leadingZeros, '');
    final trimmedB = b.replaceFirst(_leadingZeros, '');
    if (trimmedA.length != trimmedB.length) {
      return trimmedA.length.compareTo(trimmedB.length);
    }
    return trimmedA.compareTo(trimmedB);
  }
}

/// Validated metadata for an official GranaPaCá release.
class AppUpdateRelease {
  const AppUpdateRelease({
    required this.version,
    required this.commitSha,
    required this.apkUrl,
    required this.releaseUrl,
    required this.sha256,
    required this.releaseNotes,
    required this.source,
    this.buildNumber,
    this.publishedAtUtc,
  });

  final String version;
  final int? buildNumber;
  final String commitSha;
  final DateTime? publishedAtUtc;
  final Uri apkUrl;
  final Uri releaseUrl;
  final String sha256;
  final String releaseNotes;
  final AppUpdateSource source;
}

/// Result returned by [AppUpdateService.checkForUpdate].
class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.status,
    required this.currentBuild,
    required this.checkedAtUtc,
    required this.message,
    this.release,
    this.reason,
    this.ignoredPrerelease = false,
    this.errorKind,
    this.httpStatusCode,
  });

  final AppUpdateStatus status;
  final AppBuildInfo currentBuild;
  final DateTime checkedAtUtc;
  final String message;
  final AppUpdateRelease? release;
  final AppUpdateReason? reason;
  final bool ignoredPrerelease;
  final AppUpdateErrorKind? errorKind;
  final int? httpStatusCode;

  bool get hasUpdate =>
      status == AppUpdateStatus.updateAvailable && release != null;
}

class _ReleaseParseException implements Exception {
  const _ReleaseParseException(this.errorKind, this.message);

  final AppUpdateErrorKind errorKind;
  final String message;
}

/// Queries the official public GitHub Release / `latest.json` manifest without
/// tokens, compares SemVer + build number + commit SHA, and enforces strict
/// host and SHA-256 validation.
class AppUpdateService {
  AppUpdateService({
    HttpTransport? transport,
    AppBuildInfo? currentBuild,
    Uri? manifestUri,
    Uri? releaseApiUri,
    this.timeout = defaultTimeout,
    this.maxRedirects = defaultMaxRedirects,
    this.maxResponseBytes = defaultMaxResponseBytes,
    DateTime Function()? clock,
    this._onDispose,
  }) : _transport = transport ?? createDefaultHttpTransport(),
       _currentBuild = currentBuild ?? AppBuildInfo.fromEnvironment(),
       _manifestUri = manifestUri ?? defaultLatestManifestUri,
       _releaseApiUri = releaseApiUri ?? defaultLatestReleaseApiUri,
       _clock = clock ?? (() => DateTime.now().toUtc());

  static const String repositoryOwner = 'igorgmassi';
  static const String repositoryName = 'granapaca';
  static const String repositorySlug = '$repositoryOwner/$repositoryName';
  static const String _githubHost = 'github.com';
  static const String _githubApiHost = 'api.github.com';
  static const String _githubObjectsHost = 'objects.githubusercontent.com';
  static const String _expectedApiPath =
      '/repos/$repositoryOwner/$repositoryName/releases/latest';
  static const String _sha256Prefix = 'sha256:';
  static const int _maxReleaseNotesLength = 4096;

  static const Duration defaultTimeout = Duration(seconds: 10);
  static const int defaultMaxRedirects = 3;
  static const int defaultMaxResponseBytes = 256 * 1024;

  static final Uri defaultLatestManifestUri = Uri.parse(
    'https://$_githubHost/$repositorySlug/releases/latest/download/latest.json',
  );
  static final Uri defaultLatestReleaseApiUri = Uri.parse(
    'https://$_githubApiHost$_expectedApiPath',
  );
  static final Uri defaultReleasesPageUri = Uri.parse(
    'https://$_githubHost/$repositorySlug/releases/latest',
  );

  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-fA-F]{64}$');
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
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  final HttpTransport _transport;
  final AppBuildInfo _currentBuild;
  final Uri _manifestUri;
  final Uri _releaseApiUri;
  final Duration timeout;
  final int maxRedirects;
  final int maxResponseBytes;
  final DateTime Function() _clock;
  final void Function()? _onDispose;

  bool _disposed = false;

  /// Build metadata currently running on this device.
  AppBuildInfo get currentBuild => _currentBuild;

  /// Whether [dispose] has already been called on this instance.
  bool get isDisposed => _disposed;

  /// Marks this service as disposed so subsequent and pending follow-up checks
  /// stop immediately, and invokes `onDispose` at most once.
  ///
  /// The default `IoHttpTransport` creates and closes its `HttpClient` inside
  /// a `finally` block on every request, avoiding leaked sockets.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _onDispose?.call();
  }

  /// Validates that [rawUrl] is a strict HTTPS URL pointing exclusively to
  /// `github.com/igorgmassi/granapaca/...` or `objects.githubusercontent.com/...`.
  static Uri? tryParseTrustedAssetUrl(String? rawUrl) {
    if (rawUrl == null) return null;
    final trimmed = rawUrl.trim();
    if (!_passesRawUrlSafety(trimmed)) return null;
    if (_hasAuthorityUserInfo(trimmed)) return null;
    final rawPath = _extractRawPath(trimmed);
    if (_hasPathTraversal(rawPath)) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri == null || !isTrustedAssetUri(uri)) return null;
    return uri;
  }

  /// Validates that [uri] is a strict HTTPS URL pointing exclusively to
  /// `github.com/igorgmassi/granapaca/...` or `objects.githubusercontent.com/...`.
  static bool isTrustedAssetUri(Uri uri) {
    if (!_hasSafeHttpsOrigin(uri)) return false;
    if (_hasAuthorityUserInfo(uri.toString())) return false;

    final rawPath = _extractRawPath(uri.toString());
    if (_hasPathTraversal(rawPath)) return false;

    final segments = uri.pathSegments;
    if (segments.any((s) => s == '.' || s == '..')) return false;

    final host = uri.host.toLowerCase();
    if (host == _githubHost) {
      return segments.length >= 3 &&
          segments[0].toLowerCase() == repositoryOwner &&
          segments[1].toLowerCase() == repositoryName &&
          segments[2].isNotEmpty;
    }
    if (host == _githubObjectsHost) {
      return segments.isNotEmpty && segments.first.isNotEmpty;
    }
    return false;
  }

  /// Validates that [uri] targets strictly the official GitHub Releases API
  /// endpoint for `igorgmassi/granapaca`.
  static bool isTrustedReleaseApiUri(Uri uri) {
    if (!_hasSafeHttpsOrigin(uri)) return false;
    if (uri.hasQuery || uri.hasFragment) return false;
    if (uri.host.toLowerCase() != _githubApiHost) return false;

    final rawPath = _extractRawPath(uri.toString());
    if (rawPath.contains('\\') || _encodedTraversalPattern.hasMatch(rawPath)) {
      return false;
    }

    return uri.path == _expectedApiPath;
  }

  /// Validates and normalizes a raw 64-character hexadecimal SHA-256 digest.
  static String? normalizeSha256(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (!_sha256HexPattern.hasMatch(trimmed)) return null;
    return trimmed.toLowerCase();
  }

  /// Checks for a newer official release without ever sending auth tokens or
  /// throwing network/parsing errors to callers.
  Future<AppUpdateCheckResult> checkForUpdate() async {
    if (_disposed) return _disposedResult();
    if (!_transport.isSupported) {
      return AppUpdateCheckResult(
        status: AppUpdateStatus.unsupportedPlatform,
        currentBuild: _currentBuild,
        checkedAtUtc: _clock(),
        message:
            'A verificação automática não está disponível nesta plataforma. '
            'Use o link oficial da versão mais recente.',
      );
    }

    if (!isTrustedAssetUri(_manifestUri)) {
      return _errorResult(
        AppUpdateErrorKind.untrustedUrl,
        'Endereço do manifesto de atualização não permitido.',
      );
    }

    final manifestFetch = await _getWithValidatedRedirects(
      initialUri: _manifestUri,
      acceptHeader: 'application/json',
      allowApiHostForInitial: false,
    );
    if (_disposed) return _disposedResult();

    if (manifestFetch.error != null) {
      return manifestFetch.error!;
    }

    final manifestResponse = manifestFetch.response!;
    if (manifestResponse.statusCode == 200) {
      return _evaluateManifestResponse(manifestResponse.body);
    }

    if (manifestResponse.statusCode != 404) {
      return _httpStatusError(manifestResponse.statusCode);
    }

    if (!isTrustedReleaseApiUri(_releaseApiUri)) {
      return _errorResult(
        AppUpdateErrorKind.untrustedUrl,
        'Endereço da API de releases não permitido.',
      );
    }

    final apiFetch = await _getWithValidatedRedirects(
      initialUri: _releaseApiUri,
      acceptHeader: 'application/vnd.github+json',
      allowApiHostForInitial: true,
    );
    if (_disposed) return _disposedResult();

    if (apiFetch.error != null) {
      return apiFetch.error!;
    }

    final apiResponse = apiFetch.response!;
    if (apiResponse.statusCode != 200) {
      return _httpStatusError(apiResponse.statusCode);
    }

    return _evaluateGitHubReleaseResponse(apiResponse.body);
  }

  Future<({HttpTransportResponse? response, AppUpdateCheckResult? error})>
  _getWithValidatedRedirects({
    required Uri initialUri,
    required String acceptHeader,
    required bool allowApiHostForInitial,
  }) async {
    var currentUri = initialUri;

    for (var hop = 0; hop <= maxRedirects; hop++) {
      if (_disposed) {
        return (response: null, error: _disposedResult());
      }

      final validCurrent = (hop == 0 && allowApiHostForInitial)
          ? isTrustedReleaseApiUri(currentUri)
          : isTrustedAssetUri(currentUri);
      if (!validCurrent) {
        return (
          response: null,
          error: _errorResult(
            AppUpdateErrorKind.untrustedUrl,
            'Endereço de atualização fora dos hosts oficiais permitidos.',
          ),
        );
      }

      final headers = <String, String>{
        'Accept': acceptHeader,
        'User-Agent': 'GranaPaCa-App',
        if (allowApiHostForInitial && hop == 0)
          'X-GitHub-Api-Version': '2022-11-28',
      };

      final HttpTransportResponse response;
      try {
        response = await _transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: currentUri,
            headers: headers,
            timeout: timeout,
          ),
        );
      } on HttpTransportException catch (error) {
        return (response: null, error: _mapTransportException(error));
      } on UnsupportedError {
        return (
          response: null,
          error: AppUpdateCheckResult(
            status: AppUpdateStatus.unsupportedPlatform,
            currentBuild: _currentBuild,
            checkedAtUtc: _clock(),
            message:
                'A verificação automática não está disponível nesta '
                'plataforma.',
          ),
        );
      } catch (_) {
        return (
          response: null,
          error: _errorResult(
            AppUpdateErrorKind.unknown,
            'Não foi possível verificar atualizações agora.',
          ),
        );
      }

      if (_disposed) {
        return (response: null, error: _disposedResult());
      }

      if (_isRedirectStatus(response.statusCode)) {
        if (hop >= maxRedirects) {
          return (
            response: null,
            error: _errorResult(
              AppUpdateErrorKind.offline,
              'Muitos redirecionamentos ao consultar a atualização.',
              httpStatusCode: response.statusCode,
            ),
          );
        }

        final location = _headerValue(response.headers, 'location');
        final trimmedLocation = location?.trim() ?? '';
        if (!_passesRawUrlSafety(trimmedLocation) ||
            _hasAuthorityUserInfo(trimmedLocation) ||
            _hasPathTraversal(_extractRawPath(trimmedLocation))) {
          return (
            response: null,
            error: _errorResult(
              AppUpdateErrorKind.untrustedUrl,
              'Redirecionamento inválido ou não permitido.',
              httpStatusCode: response.statusCode,
            ),
          );
        }

        final refUri = Uri.tryParse(trimmedLocation);
        if (refUri == null) {
          return (
            response: null,
            error: _errorResult(
              AppUpdateErrorKind.untrustedUrl,
              'Redirecionamento malformado bloqueado.',
              httpStatusCode: response.statusCode,
            ),
          );
        }

        final nextUri = currentUri.resolveUri(refUri);
        if (!isTrustedAssetUri(nextUri)) {
          return (
            response: null,
            error: _errorResult(
              AppUpdateErrorKind.untrustedUrl,
              'Redirecionamento para host não confiável bloqueado.',
              httpStatusCode: response.statusCode,
            ),
          );
        }
        currentUri = nextUri;
        continue;
      }

      if (response.statusCode != 404 &&
          (response.body.length > maxResponseBytes ||
              utf8.encode(response.body).length > maxResponseBytes)) {
        return (
          response: null,
          error: _errorResult(
            AppUpdateErrorKind.invalidResponse,
            'Resposta de atualização excedeu o tamanho máximo permitido.',
            httpStatusCode: response.statusCode,
          ),
        );
      }

      return (response: response, error: null);
    }

    return (
      response: null,
      error: _errorResult(
        AppUpdateErrorKind.offline,
        'Muitos redirecionamentos ao consultar a atualização.',
      ),
    );
  }

  AppUpdateCheckResult _evaluateManifestResponse(String body) {
    final Map<String, dynamic> json;
    try {
      json = _decodeJsonObject(body);
    } on _ReleaseParseException catch (error) {
      return _errorResult(error.errorKind, error.message);
    }

    final isPrereleaseFlag =
        json['prerelease'] == true || json['draft'] == true;
    final rawVersion = _asNonEmptyString(json['version']);
    if (rawVersion == null) {
      return _errorResult(
        AppUpdateErrorKind.invalidResponse,
        'Manifesto de atualização sem campo version válido.',
      );
    }

    final remoteSemver = SemanticVersion.tryParse(rawVersion);
    if (remoteSemver == null) {
      return _errorResult(
        AppUpdateErrorKind.invalidResponse,
        'Versão informada no manifesto não segue SemVer.',
      );
    }

    if (isPrereleaseFlag || remoteSemver.isPrerelease) {
      return _ignoredPrereleaseResult();
    }

    final rawApkUrl = _asNonEmptyString(json['apkUrl']);
    final apkUrl = tryParseTrustedAssetUrl(rawApkUrl);
    if (apkUrl == null) {
      return _errorResult(
        AppUpdateErrorKind.untrustedUrl,
        'URL do APK ausente ou fora dos hosts oficiais permitidos.',
      );
    }

    final rawReleaseUrl = _asNonEmptyString(json['releaseUrl']);
    final Uri releaseUrl;
    if (rawReleaseUrl != null) {
      final parsedReleaseUrl = tryParseTrustedAssetUrl(rawReleaseUrl);
      if (parsedReleaseUrl == null ||
          parsedReleaseUrl.host.toLowerCase() != _githubHost) {
        return _errorResult(
          AppUpdateErrorKind.untrustedUrl,
          'URL da release fora do repositório oficial permitido.',
        );
      }
      releaseUrl = parsedReleaseUrl;
    } else {
      releaseUrl = defaultReleasesPageUri;
    }

    final sha256 = normalizeSha256(_asNonEmptyString(json['sha256']));
    if (sha256 == null) {
      return _errorResult(
        AppUpdateErrorKind.invalidSha256,
        'Digest SHA-256 ausente ou em formato inválido.',
      );
    }

    int? buildNumber;
    if (json.containsKey('buildNumber') && json['buildNumber'] != null) {
      buildNumber = _parseOptionalPositiveInt(json['buildNumber']);
      if (buildNumber == null) {
        return _errorResult(
          AppUpdateErrorKind.invalidResponse,
          'Número de build inválido no manifesto de atualização.',
        );
      }
    }

    final commitSha = _asNonEmptyString(json['commitSha'])?.toLowerCase() ?? '';
    final publishedAt = _parseUtcDate(json['publishedAt']);
    final releaseNotes = _sanitizeNotes(_asString(json['releaseNotes']));

    final release = AppUpdateRelease(
      version: remoteSemver.normalized,
      buildNumber: buildNumber,
      commitSha: commitSha,
      publishedAtUtc: publishedAt,
      apkUrl: apkUrl,
      releaseUrl: releaseUrl,
      sha256: sha256,
      releaseNotes: releaseNotes,
      source: AppUpdateSource.manifest,
    );

    return _compareRelease(remoteSemver, release);
  }

  Future<AppUpdateCheckResult> _evaluateGitHubReleaseResponse(
    String body,
  ) async {
    final Map<String, dynamic> json;
    try {
      json = _decodeJsonObject(body);
    } on _ReleaseParseException catch (error) {
      return _errorResult(error.errorKind, error.message);
    }

    final isPrereleaseFlag =
        json['prerelease'] == true || json['draft'] == true;
    if (isPrereleaseFlag) {
      return _ignoredPrereleaseResult();
    }

    final rawTag = _asNonEmptyString(json['tag_name']);
    if (rawTag == null) {
      return _errorResult(
        AppUpdateErrorKind.invalidResponse,
        'Release do GitHub sem tag_name válido.',
      );
    }

    final remoteSemver = SemanticVersion.tryParse(rawTag);
    if (remoteSemver == null) {
      return _errorResult(
        AppUpdateErrorKind.invalidResponse,
        'Tag da release no GitHub não segue SemVer.',
      );
    }

    if (remoteSemver.isPrerelease) {
      return _ignoredPrereleaseResult();
    }

    final rawHtmlUrl = _asNonEmptyString(json['html_url']);
    final Uri releaseUrl;
    if (rawHtmlUrl != null) {
      final parsedHtmlUrl = tryParseTrustedAssetUrl(rawHtmlUrl);
      if (parsedHtmlUrl == null ||
          parsedHtmlUrl.host.toLowerCase() != _githubHost) {
        return _errorResult(
          AppUpdateErrorKind.untrustedUrl,
          'URL da página da release fora do repositório oficial permitido.',
        );
      }
      releaseUrl = parsedHtmlUrl;
    } else {
      releaseUrl = defaultReleasesPageUri;
    }

    final assetsRaw = json['assets'];
    if (assetsRaw is! List) {
      return _errorResult(
        AppUpdateErrorKind.invalidResponse,
        'Release do GitHub sem lista de arquivos válida.',
      );
    }

    final assets = assetsRaw.whereType<Map<String, dynamic>>().toList();
    final apkAsset = _findApkAsset(assets);
    if (apkAsset == null) {
      return _errorResult(
        AppUpdateErrorKind.notFound,
        'Nenhum APK encontrado na última release oficial.',
      );
    }

    final apkName = _asNonEmptyString(apkAsset['name']) ?? '';
    final apkUrl = tryParseTrustedAssetUrl(
      _asNonEmptyString(apkAsset['browser_download_url']),
    );
    if (apkUrl == null) {
      return _errorResult(
        AppUpdateErrorKind.untrustedUrl,
        'URL do APK na release fora dos hosts oficiais permitidos.',
      );
    }

    final sha256Result = await _resolveGitHubApkSha256(
      apkAsset: apkAsset,
      apkName: apkName,
      assets: assets,
    );
    if (_disposed) return _disposedResult();
    if (sha256Result.error != null) return sha256Result.error!;

    final commitSha =
        _asNonEmptyString(json['target_commitish'])?.toLowerCase() ?? '';
    final publishedAt = _parseUtcDate(json['published_at']);
    final releaseNotes = _sanitizeNotes(_asString(json['body']));

    final release = AppUpdateRelease(
      version: remoteSemver.normalized,
      buildNumber: null,
      commitSha: commitSha,
      publishedAtUtc: publishedAt,
      apkUrl: apkUrl,
      releaseUrl: releaseUrl,
      sha256: sha256Result.sha256!,
      releaseNotes: releaseNotes,
      source: AppUpdateSource.githubReleasesApi,
    );

    return _compareRelease(remoteSemver, release);
  }

  Future<({String? sha256, AppUpdateCheckResult? error})>
  _resolveGitHubApkSha256({
    required Map<String, dynamic> apkAsset,
    required String apkName,
    required List<Map<String, dynamic>> assets,
  }) async {
    final rawDigest = _asNonEmptyString(apkAsset['digest']);
    if (rawDigest != null) {
      final candidate = rawDigest.startsWith(_sha256Prefix)
          ? rawDigest.substring(_sha256Prefix.length)
          : rawDigest;
      final normalized = normalizeSha256(candidate);
      if (normalized == null) {
        return (
          sha256: null,
          error: _errorResult(
            AppUpdateErrorKind.invalidSha256,
            'Digest SHA-256 da release em formato inválido.',
          ),
        );
      }
      return (sha256: normalized, error: null);
    }

    if (apkName.isNotEmpty) {
      final expectedSidecar = '${apkName.toLowerCase()}.sha256';
      Map<String, dynamic>? sidecar;
      for (final asset in assets) {
        final name = (_asNonEmptyString(asset['name']) ?? '').toLowerCase();
        if (name == expectedSidecar) {
          sidecar = asset;
          break;
        }
      }
      if (sidecar != null) {
        final sidecarUrl = tryParseTrustedAssetUrl(
          _asNonEmptyString(sidecar['browser_download_url']),
        );
        if (sidecarUrl == null) {
          return (
            sha256: null,
            error: _errorResult(
              AppUpdateErrorKind.untrustedUrl,
              'URL do arquivo SHA-256 fora dos hosts oficiais permitidos.',
            ),
          );
        }
        final sidecarFetch = await _getWithValidatedRedirects(
          initialUri: sidecarUrl,
          acceptHeader: 'text/plain',
          allowApiHostForInitial: false,
        );
        if (_disposed) return (sha256: null, error: _disposedResult());
        if (sidecarFetch.error != null) {
          return (sha256: null, error: sidecarFetch.error);
        }
        final sidecarResponse = sidecarFetch.response!;
        if (sidecarResponse.statusCode != 200) {
          return (
            sha256: null,
            error: _httpStatusError(sidecarResponse.statusCode),
          );
        }
        final firstToken = sidecarResponse.body
            .trim()
            .split(_whitespacePattern)
            .first;
        final normalized = normalizeSha256(firstToken);
        if (normalized == null) {
          return (
            sha256: null,
            error: _errorResult(
              AppUpdateErrorKind.invalidSha256,
              'Arquivo SHA-256 da release em formato inválido.',
            ),
          );
        }
        return (sha256: normalized, error: null);
      }
    }

    return (
      sha256: null,
      error: _errorResult(
        AppUpdateErrorKind.invalidSha256,
        'Digest SHA-256 ausente na release oficial.',
      ),
    );
  }

  AppUpdateCheckResult _compareRelease(
    SemanticVersion remoteSemver,
    AppUpdateRelease release,
  ) {
    final localSemver =
        SemanticVersion.tryParse(_currentBuild.version) ??
        const SemanticVersion(major: 1, minor: 0, patch: 0);

    final versionCmp = remoteSemver.compareTo(localSemver);
    if (versionCmp > 0) {
      return AppUpdateCheckResult(
        status: AppUpdateStatus.updateAvailable,
        currentBuild: _currentBuild,
        checkedAtUtc: _clock(),
        release: release,
        reason: AppUpdateReason.newerVersion,
        message: 'Nova versão v${release.version} disponível.',
      );
    }
    if (versionCmp < 0) {
      return AppUpdateCheckResult(
        status: AppUpdateStatus.upToDate,
        currentBuild: _currentBuild,
        checkedAtUtc: _clock(),
        release: release,
        message: 'Você já está usando a versão mais recente.',
      );
    }

    final remoteBuild = release.buildNumber;
    if (remoteBuild != null) {
      if (remoteBuild > _currentBuild.buildNumber) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.updateAvailable,
          currentBuild: _currentBuild,
          checkedAtUtc: _clock(),
          release: release,
          reason: AppUpdateReason.newerBuild,
          message:
              'Nova compilação v${release.version}+$remoteBuild disponível.',
        );
      }
      if (remoteBuild < _currentBuild.buildNumber) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.upToDate,
          currentBuild: _currentBuild,
          checkedAtUtc: _clock(),
          release: release,
          message: 'Você já está usando a versão mais recente.',
        );
      }
    }

    if (_currentBuild.hasKnownCommitSha &&
        AppBuildInfo.isValidCommitSha(release.commitSha) &&
        !AppBuildInfo.isSameCommitSha(
          _currentBuild.commitSha,
          release.commitSha,
        )) {
      return AppUpdateCheckResult(
        status: AppUpdateStatus.updateAvailable,
        currentBuild: _currentBuild,
        checkedAtUtc: _clock(),
        release: release,
        reason: AppUpdateReason.newerCommit,
        message: 'Há uma nova build oficial da versão v${release.version}.',
      );
    }

    return AppUpdateCheckResult(
      status: AppUpdateStatus.upToDate,
      currentBuild: _currentBuild,
      checkedAtUtc: _clock(),
      release: release,
      message: 'Você já está usando a versão mais recente.',
    );
  }

  AppUpdateCheckResult _ignoredPrereleaseResult() {
    return AppUpdateCheckResult(
      status: AppUpdateStatus.upToDate,
      currentBuild: _currentBuild,
      checkedAtUtc: _clock(),
      ignoredPrerelease: true,
      message: 'Nenhuma nova versão estável disponível (pré-release ignorada).',
    );
  }

  AppUpdateCheckResult _disposedResult() {
    return AppUpdateCheckResult(
      status: AppUpdateStatus.error,
      currentBuild: _currentBuild,
      checkedAtUtc: _clock(),
      errorKind: AppUpdateErrorKind.disposed,
      message: 'Verificação cancelada.',
    );
  }

  AppUpdateCheckResult _errorResult(
    AppUpdateErrorKind kind,
    String message, {
    int? httpStatusCode,
  }) {
    return AppUpdateCheckResult(
      status: AppUpdateStatus.error,
      currentBuild: _currentBuild,
      checkedAtUtc: _clock(),
      errorKind: kind,
      message: message,
      httpStatusCode: httpStatusCode,
    );
  }

  AppUpdateCheckResult _httpStatusError(int statusCode) {
    if (statusCode == 403 || statusCode == 429) {
      return _errorResult(
        AppUpdateErrorKind.rateLimited,
        'Limite de consultas ao GitHub atingido. Tente novamente em instantes.',
        httpStatusCode: statusCode,
      );
    }
    if (statusCode == 404) {
      return _errorResult(
        AppUpdateErrorKind.notFound,
        'Nenhuma release oficial publicada ainda.',
        httpStatusCode: statusCode,
      );
    }
    return _errorResult(
      AppUpdateErrorKind.httpError,
      'Não foi possível consultar atualizações (HTTP $statusCode).',
      httpStatusCode: statusCode,
    );
  }

  AppUpdateCheckResult _mapTransportException(HttpTransportException error) {
    switch (error.kind) {
      case HttpTransportErrorKind.timeout:
        return _errorResult(
          AppUpdateErrorKind.timeout,
          'Tempo esgotado ao verificar atualizações.',
        );
      case HttpTransportErrorKind.tls:
        return _errorResult(
          AppUpdateErrorKind.tls,
          'Falha de conexão segura (TLS) ao verificar atualizações.',
        );
      case HttpTransportErrorKind.network:
        return _errorResult(
          AppUpdateErrorKind.offline,
          'Sem conexão com a internet para verificar atualizações.',
        );
      case HttpTransportErrorKind.unsupportedWeb:
        return AppUpdateCheckResult(
          status: AppUpdateStatus.unsupportedPlatform,
          currentBuild: _currentBuild,
          checkedAtUtc: _clock(),
          message:
              'A verificação automática não está disponível nesta plataforma.',
        );
    }
  }

  static Map<String, dynamic> _decodeJsonObject(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const _ReleaseParseException(
        AppUpdateErrorKind.invalidResponse,
        'Resposta de atualização não é um JSON válido.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const _ReleaseParseException(
        AppUpdateErrorKind.invalidResponse,
        'Formato inesperado na resposta de atualização.',
      );
    }
    return decoded;
  }

  static Map<String, dynamic>? _findApkAsset(
    List<Map<String, dynamic>> assets,
  ) {
    Map<String, dynamic>? fallback;
    for (final asset in assets) {
      final name = (_asNonEmptyString(asset['name']) ?? '').toLowerCase();
      if (!name.endsWith('.apk')) continue;
      if (name.startsWith('granapaca-')) return asset;
      fallback ??= asset;
    }
    return fallback;
  }

  static bool _passesRawUrlSafety(String value) {
    if (value.isEmpty) return false;
    if (_controlCharsPattern.hasMatch(value)) return false;
    if (_encodedControlCharsPattern.hasMatch(value)) return false;
    if (_invalidPercentEncodingPattern.hasMatch(value)) return false;
    if (value.contains('\\')) return false;
    return true;
  }

  static int _authorityStart(String rawUrl) {
    final match = _schemeAuthorityPattern.matchAsPrefix(rawUrl);
    if (match != null) return match.end;
    if (rawUrl.startsWith('//')) return 2;
    return -1;
  }

  static bool _hasAuthorityUserInfo(String rawUrl) {
    final authorityStart = _authorityStart(rawUrl);
    if (authorityStart < 0) return false;
    var authorityEnd = rawUrl.length;
    for (final delimiter in ['/', '?', '#']) {
      final index = rawUrl.indexOf(delimiter, authorityStart);
      if (index >= 0 && index < authorityEnd) {
        authorityEnd = index;
      }
    }
    return rawUrl.substring(authorityStart, authorityEnd).contains('@');
  }

  static bool _hasSafeHttpsOrigin(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.host.isEmpty) return false;
    if (uri.userInfo.isNotEmpty) return false;
    if (uri.hasPort && uri.port != 443) return false;
    return true;
  }

  static bool _hasPathTraversal(String rawPath) {
    if (rawPath.contains('\\') || _encodedTraversalPattern.hasMatch(rawPath)) {
      return true;
    }
    return rawPath
        .split('/')
        .any((segment) => segment == '.' || segment == '..');
  }

  static String _extractRawPath(String rawUrl) {
    final authorityStart = _authorityStart(rawUrl);

    int pathStart;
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
      if (slashIndex < 0 || slashIndex >= boundary) {
        return '';
      }
      pathStart = slashIndex;
    }

    final queryStart = rawUrl.indexOf('?', pathStart);
    final fragmentStart = rawUrl.indexOf('#', pathStart);
    var end = rawUrl.length;
    if (queryStart >= 0 && queryStart < end) end = queryStart;
    if (fragmentStart >= 0 && fragmentStart < end) end = fragmentStart;
    return rawUrl.substring(pathStart, end);
  }

  static bool _isRedirectStatus(int statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  static String? _headerValue(Map<String, String> headers, String targetName) {
    final lowerTarget = targetName.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lowerTarget) {
        return entry.value;
      }
    }
    return null;
  }

  static String? _asNonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _asString(Object? value) => value is String ? value : '';

  static int? _parseOptionalPositiveInt(Object? value) {
    if (value is int) {
      return value > 0 ? value : null;
    }
    if (value is String) {
      final parsed = int.tryParse(value.trim());
      return (parsed != null && parsed > 0) ? parsed : null;
    }
    return null;
  }

  static DateTime? _parseUtcDate(Object? value) {
    final raw = _asNonEmptyString(value);
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  static String _sanitizeNotes(String raw) {
    final cleaned = raw.replaceAll('\u0000', '').trim();
    if (cleaned.length <= _maxReleaseNotesLength) return cleaned;
    var cut = _maxReleaseNotesLength;
    final lastCodeUnit = cleaned.codeUnitAt(cut - 1);
    if (lastCodeUnit >= 0xD800 && lastCodeUnit <= 0xDBFF) {
      cut -= 1;
    }
    return cleaned.substring(0, cut);
  }
}
