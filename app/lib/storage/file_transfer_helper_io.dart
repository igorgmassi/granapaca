import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'file_transfer_helper_base.dart';

const String nativeFileTransferChannelName =
    'io.github.igorgmassi.granapaca/file_transfer';

typedef DirectoryProvider = Directory? Function();
typedef NativePathPicker = Future<String?> Function(
  List<String> allowedExtensions,
);

class IoFileTransferDriver extends FileTransferDriver {
  IoFileTransferDriver({
    this._outputDirectoryProvider,
    this._pathPicker,
    this._environment,
    MethodChannel? nativeChannel,
    bool Function()? isMobilePlatform,
  }) : _nativeChannel =
           nativeChannel ?? const MethodChannel(nativeFileTransferChannelName),
       _isMobilePlatform =
           isMobilePlatform ?? (() => Platform.isAndroid || Platform.isIOS);

  final DirectoryProvider? _outputDirectoryProvider;
  final NativePathPicker? _pathPicker;
  final Map<String, String>? _environment;
  final MethodChannel _nativeChannel;
  final bool Function() _isMobilePlatform;

  @override
  bool get supportsNativeSave => true;

  @override
  bool get supportsNativePick =>
      _pathPicker != null ||
      _isMobilePlatform() ||
      Platform.isMacOS ||
      Platform.isLinux ||
      Platform.isWindows;

  Directory _resolveOutputDirectory() {
    final injected = _outputDirectoryProvider?.call();
    if (injected != null) {
      return injected;
    }

    final env = _environment ?? Platform.environment;
    final candidates = <Directory>[];
    if (Platform.isMacOS || Platform.isLinux) {
      final home = env['HOME'];
      if (home != null && home.isNotEmpty) {
        candidates.add(Directory('$home${Platform.pathSeparator}Downloads'));
        candidates.add(Directory('$home${Platform.pathSeparator}Documents'));
      }
    } else if (Platform.isWindows) {
      final profile = env['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        candidates.add(Directory('$profile\\Downloads'));
        candidates.add(Directory('$profile\\Documents'));
      }
    }

    for (final dir in candidates) {
      if (dir.existsSync()) {
        return dir;
      }
    }
    throw const FileTransferException(
      code: 'save_unavailable',
      message:
          'Não foi possível localizar uma pasta privada (Downloads ou Documentos) '
          'para salvar o arquivo. Use o botão "Copiar" como alternativa.',
    );
  }

  Future<void> _chmodIfPosix(String mode, String path) async {
    if (Platform.isWindows) return;
    try {
      await Process.run('chmod', [mode, path]);
    } catch (_) {}
  }

  Future<File> _createUniqueTarget(Directory directory, String safeName) async {
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final ext = dot > 0 ? safeName.substring(dot) : '';
    for (var suffix = 1; suffix < 1000; suffix++) {
      final name = suffix == 1 ? safeName : '$stem-$suffix$ext';
      final candidate = File('${directory.path}${Platform.pathSeparator}$name');
      try {
        return await candidate.create(exclusive: true);
      } on PathExistsException {
        continue;
      }
    }
    final fallback = File(
      '${directory.path}${Platform.pathSeparator}$stem-${DateTime.now().millisecondsSinceEpoch}$ext',
    );
    return fallback.create(exclusive: true);
  }

  @override
  Future<FileSaveResult> saveBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final safeName = sanitizeTransferFileName(fileName);
    if (bytes.isEmpty) {
      throw const FileTransferException(
        code: 'empty_file',
        message: 'Não há conteúdo para salvar no arquivo.',
      );
    }

    if (_outputDirectoryProvider == null && _isMobilePlatform()) {
      return _saveOnMobile(
        safeName: safeName,
        bytes: bytes,
        mimeType: mimeType,
      );
    }

    File? createdTarget;
    try {
      final directory = _resolveOutputDirectory();
      if (!directory.existsSync()) {
        await directory.create(recursive: true);
      }
      final target = await _createUniqueTarget(directory, safeName);
      createdTarget = target;
      await _chmodIfPosix('600', target.path);
      await target.writeAsBytes(bytes, flush: true);
      await _chmodIfPosix('600', target.path);
      return FileSaveResult(
        fileName: target.uri.pathSegments.last,
        savedPath: target.path,
      );
    } on FileSystemException {
      if (createdTarget != null) {
        try {
          if (createdTarget.existsSync()) {
            await createdTarget.delete();
          }
        } catch (_) {}
      }
      throw const FileTransferException(
        code: 'save_failed',
        message:
            'Não foi possível salvar o arquivo neste dispositivo. '
            'Você pode usar o botão "Copiar" como alternativa.',
      );
    }
  }

  Future<FileSaveResult> _saveOnMobile({
    required String safeName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    try {
      final response = await _nativeChannel.invokeMapMethod<String, dynamic>(
        'saveFile',
        <String, Object>{
          'fileName': safeName,
          'bytes': bytes,
          'mimeType': mimeType,
        },
      );
      if (response == null) {
        throw const FileTransferException(
          code: 'save_cancelled',
          message: 'Salvamento cancelado. Nenhum arquivo foi gravado.',
        );
      }
      final status = (response['status'] as String?)?.trim().toLowerCase();
      final message = (response['message'] as String?)?.trim();
      switch (status) {
        case 'saved':
          final returnedName = (response['fileName'] as String?)?.trim();
          final returnedPath = (response['savedPath'] as String?)?.trim();
          return FileSaveResult(
            fileName: sanitizeTransferFileName(
              (returnedName != null && returnedName.isNotEmpty)
                  ? returnedName
                  : safeName,
            ),
            savedPath: (returnedPath != null && returnedPath.isNotEmpty)
                ? returnedPath
                : null,
          );
        case 'cancelled':
          throw const FileTransferException(
            code: 'save_cancelled',
            message: 'Salvamento cancelado. Nenhum arquivo foi gravado.',
          );
        case 'permission_denied':
          throw FileTransferException(
            code: 'permission_denied',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'Permissão negada para salvar o arquivo neste local. '
                      'Escolha outra pasta ou use o botão "Copiar".',
          );
        case 'save_unavailable':
        case 'picker_unavailable':
          throw FileTransferException(
            code: 'save_unavailable',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'O salvamento nativo de arquivo não está disponível neste dispositivo. '
                      'Use o botão "Copiar" como alternativa.',
          );
        default:
          throw FileTransferException(
            code: 'save_failed',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'Não foi possível salvar o arquivo neste dispositivo. '
                      'Você pode usar o botão "Copiar" como alternativa.',
          );
      }
    } on MissingPluginException {
      throw const FileTransferException(
        code: 'save_unavailable',
        message:
            'O salvamento nativo de arquivo não está disponível neste dispositivo. '
            'Use o botão "Copiar" como alternativa.',
      );
    } on PlatformException catch (error) {
      throw _mapSavePlatformException(error);
    }
  }

  FileTransferException _mapSavePlatformException(PlatformException error) {
    final code = error.code.trim().toLowerCase();
    final message = error.message?.trim();
    switch (code) {
      case 'cancelled':
      case 'save_cancelled':
        return const FileTransferException(
          code: 'save_cancelled',
          message: 'Salvamento cancelado. Nenhum arquivo foi gravado.',
        );
      case 'permission_denied':
        return FileTransferException(
          code: 'permission_denied',
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Permissão negada para salvar o arquivo neste local. '
                    'Escolha outra pasta ou use o botão "Copiar".',
        );
      case 'save_unavailable':
        return FileTransferException(
          code: 'save_unavailable',
          message: (message != null && message.isNotEmpty)
              ? message
              : 'O salvamento nativo de arquivo não está disponível neste dispositivo.',
        );
      default:
        return FileTransferException(
          code: 'save_failed',
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Não foi possível salvar o arquivo neste dispositivo. '
                    'Você pode usar o botão "Copiar" como alternativa.',
        );
    }
  }

  Future<PickedFilePayload> readValidatedFile(
    String path, {
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async {
    try {
      final file = File(path);
      if (!await file.exists()) {
        throw const FileTransferException(
          code: 'file_not_found',
          message: 'O arquivo selecionado não foi encontrado.',
        );
      }
      final fileName = sanitizeTransferFileName(
        file.uri.pathSegments.isEmpty ? path : file.uri.pathSegments.last,
      );
      validateFileExtension(fileName, allowedExtensions);
      final length = await file.length();
      validateFileSize(length, maxBytes);
      final bytes = await file.readAsBytes();
      validateFileSize(bytes.length, maxBytes);
      return PickedFilePayload(
        fileName: fileName,
        bytes: bytes,
        mimeType: inferMimeTypeFromFileName(fileName),
      );
    } on FileSystemException {
      throw const FileTransferException(
        code: 'read_failed',
        message:
            'Não foi possível ler o arquivo selecionado. '
            'Confira as permissões e tente novamente.',
      );
    }
  }

  @override
  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async {
    String? selectedPath;
    if (_pathPicker != null) {
      selectedPath = await _pathPicker(allowedExtensions);
    } else if (_isMobilePlatform()) {
      return _pickOnMobile(
        allowedExtensions: allowedExtensions,
        maxBytes: maxBytes,
      );
    } else if (Platform.isMacOS) {
      selectedPath = await _pickOnMacOs();
    } else if (Platform.isLinux) {
      selectedPath = await _pickOnLinux(allowedExtensions);
    } else if (Platform.isWindows) {
      selectedPath = await _pickOnWindows(allowedExtensions);
    } else {
      throw const FileTransferException(
        code: 'picker_unavailable',
        message:
            'A seleção nativa de arquivos não está disponível neste dispositivo. '
            'Cole o conteúdo no campo abaixo ou use o app na web ou desktop.',
      );
    }

    if (selectedPath == null || selectedPath.trim().isEmpty) {
      return null;
    }

    return readValidatedFile(
      selectedPath.trim(),
      allowedExtensions: allowedExtensions,
      maxBytes: maxBytes,
    );
  }

  Future<PickedFilePayload?> _pickOnMobile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async {
    final normalizedExtensions = allowedExtensions
        .map(normalizeExtension)
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    try {
      final response = await _nativeChannel.invokeMapMethod<String, dynamic>(
        'pickFile',
        <String, Object>{
          'allowedExtensions': normalizedExtensions,
          'maxBytes': maxBytes,
        },
      );
      if (response == null) {
        return null;
      }
      final status = (response['status'] as String?)?.trim().toLowerCase();
      final message = (response['message'] as String?)?.trim();
      switch (status) {
        case 'cancelled':
          return null;
        case 'picked':
          final rawName = (response['fileName'] as String?)?.trim();
          final rawBytes = response['bytes'];
          if (rawBytes != null) {
            final bytes = rawBytes is Uint8List
                ? rawBytes
                : (rawBytes is List<int>
                      ? Uint8List.fromList(rawBytes)
                      : throw const FileTransferException(
                          code: 'read_failed',
                          message:
                              'Não foi possível ler os dados do arquivo selecionado.',
                        ));
            final fileName = sanitizeTransferFileName(
              (rawName != null && rawName.isNotEmpty) ? rawName : 'arquivo',
            );
            validateFileExtension(fileName, allowedExtensions);
            validateFileSize(bytes.length, maxBytes);
            final rawMime = (response['mimeType'] as String?)?.trim();
            return PickedFilePayload(
              fileName: fileName,
              bytes: bytes,
              mimeType: (rawMime != null && rawMime.isNotEmpty)
                  ? rawMime
                  : inferMimeTypeFromFileName(fileName),
            );
          }
          final path = (response['path'] as String?)?.trim();
          if (path != null && path.isNotEmpty) {
            return await readValidatedFile(
              path,
              allowedExtensions: allowedExtensions,
              maxBytes: maxBytes,
            );
          }
          throw const FileTransferException(
            code: 'read_failed',
            message: 'Não foi possível ler o arquivo selecionado.',
          );
        case 'file_too_large':
          final reportedSize = response['size'];
          if (reportedSize is int) {
            validateFileSize(reportedSize, maxBytes);
          }
          throw FileTransferException(
            code: 'file_too_large',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'O arquivo excede o limite de ${formatByteSizePtBr(maxBytes)}.',
          );
        case 'file_not_found':
          throw FileTransferException(
            code: 'file_not_found',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'O arquivo selecionado não foi encontrado.',
          );
        case 'permission_denied':
          throw FileTransferException(
            code: 'permission_denied',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'Permissão negada para ler o arquivo selecionado. '
                      'Escolha um arquivo acessível e tente novamente.',
          );
        case 'picker_unavailable':
          throw FileTransferException(
            code: 'picker_unavailable',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'Não foi possível abrir o seletor de arquivos do sistema.',
          );
        default:
          throw FileTransferException(
            code: 'read_failed',
            message: (message != null && message.isNotEmpty)
                ? message
                : 'Não foi possível ler o arquivo selecionado. '
                      'Confira as permissões e tente novamente.',
          );
      }
    } on MissingPluginException {
      throw const FileTransferException(
        code: 'picker_unavailable',
        message:
            'O seletor nativo de arquivos não está disponível neste dispositivo. '
            'Cole o conteúdo no campo abaixo.',
      );
    } on PlatformException catch (error) {
      final code = error.code.trim().toLowerCase();
      final message = error.message?.trim();
      if (code == 'cancelled') {
        return null;
      }
      if (code == 'file_too_large') {
        if (error.details is int) {
          validateFileSize(error.details as int, maxBytes);
        }
        throw FileTransferException(
          code: 'file_too_large',
          message: (message != null && message.isNotEmpty)
              ? message
              : 'O arquivo excede o limite de ${formatByteSizePtBr(maxBytes)}.',
        );
      }
      if (code == 'permission_denied') {
        throw FileTransferException(
          code: 'permission_denied',
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Permissão negada para ler o arquivo selecionado.',
        );
      }
      if (code == 'picker_unavailable') {
        throw FileTransferException(
          code: 'picker_unavailable',
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Não foi possível abrir o seletor de arquivos do sistema.',
        );
      }
      throw FileTransferException(
        code: 'read_failed',
        message: (message != null && message.isNotEmpty)
            ? message
            : 'Não foi possível ler o arquivo selecionado. '
                  'Confira as permissões e tente novamente.',
      );
    }
  }

  Future<String?> _pickOnMacOs() async {
    try {
      final result = await Process.run('osascript', const [
        '-e',
        'POSIX path of (choose file with prompt "Selecione o arquivo para o GranaPaCa")',
      ]);
      if (result.exitCode != 0) {
        return null;
      }
      final path = (result.stdout as String).trim();
      return path.isEmpty ? null : path;
    } on ProcessException {
      throw const FileTransferException(
        code: 'picker_unavailable',
        message:
            'Não foi possível abrir o seletor de arquivos do sistema. '
            'Cole o conteúdo no campo abaixo.',
      );
    }
  }

  Future<String?> _pickOnLinux(List<String> allowedExtensions) async {
    final normalized = allowedExtensions
        .map(normalizeExtension)
        .where((e) => e.isNotEmpty)
        .map((e) => '*$e')
        .join(' ');
    try {
      final args = <String>[
        '--file-selection',
        '--title=Selecione o arquivo para o GranaPaCa',
        if (normalized.isNotEmpty)
          '--file-filter=Arquivos ($normalized) | $normalized',
        '--file-filter=Todos os arquivos | *',
      ];
      final result = await Process.run('zenity', args);
      if (result.exitCode != 0) {
        return null;
      }
      final path = (result.stdout as String).trim();
      return path.isEmpty ? null : path;
    } on ProcessException {
      throw const FileTransferException(
        code: 'picker_unavailable',
        message:
            'Nenhum seletor gráfico (zenity) disponível neste sistema. '
            'Cole o conteúdo diretamente no campo abaixo.',
      );
    }
  }

  Future<String?> _pickOnWindows(List<String> allowedExtensions) async {
    final safeExt = RegExp(r'^\.[a-z0-9]+$');
    final patterns = allowedExtensions
        .map(normalizeExtension)
        .where(safeExt.hasMatch)
        .map((e) => '*$e')
        .join(';');
    final filter = patterns.isEmpty
        ? 'Todos os arquivos (*.*)|*.*'
        : 'Arquivos suportados ($patterns)|$patterns|Todos os arquivos (*.*)|*.*';
    final safeFilter = filter.replaceAll("'", "''");
    final script =
        '[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new(\$false); '
        'Add-Type -AssemblyName System.Windows.Forms; '
        r'$d = New-Object System.Windows.Forms.OpenFileDialog; '
        "\$d.Filter = '$safeFilter'; "
        r'if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $d.FileName }';
    try {
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          script,
        ],
        stdoutEncoding: utf8,
      );
      if (result.exitCode != 0) {
        return null;
      }
      final path = (result.stdout as String).trim();
      return path.isEmpty ? null : path;
    } on ProcessException {
      throw const FileTransferException(
        code: 'picker_unavailable',
        message:
            'Não foi possível abrir o seletor de arquivos do Windows. '
            'Cole o conteúdo diretamente no campo abaixo.',
      );
    }
  }
}

FileTransferDriver createDefaultFileTransferDriver() => IoFileTransferDriver();
