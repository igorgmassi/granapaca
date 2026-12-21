import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'file_transfer_helper_base.dart';

typedef DirectoryProvider = Directory? Function();
typedef NativePathPicker = Future<String?> Function(
  List<String> allowedExtensions,
);

class IoFileTransferDriver extends FileTransferDriver {
  IoFileTransferDriver({
    this._outputDirectoryProvider,
    this._pathPicker,
  });

  final DirectoryProvider? _outputDirectoryProvider;
  final NativePathPicker? _pathPicker;

  @override
  bool get supportsNativeSave => true;

  @override
  bool get supportsNativePick =>
      _pathPicker != null ||
      Platform.isMacOS ||
      Platform.isLinux ||
      Platform.isWindows;

  Directory _resolveOutputDirectory() {
    final injected = _outputDirectoryProvider?.call();
    if (injected != null) {
      return injected;
    }

    final candidates = <Directory>[];
    if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        candidates.add(Directory('$home${Platform.pathSeparator}Downloads'));
        candidates.add(Directory('$home${Platform.pathSeparator}Documents'));
      }
    } else if (Platform.isWindows) {
      final profile = Platform.environment['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        candidates.add(Directory('$profile\\Downloads'));
        candidates.add(Directory('$profile\\Documents'));
      }
    } else if (Platform.isAndroid) {
      candidates.add(Directory('/storage/emulated/0/Download'));
    }

    for (final dir in candidates) {
      if (dir.existsSync()) {
        return dir;
      }
    }
    return Directory.systemTemp;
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

    File? createdTarget;
    try {
      final directory = _resolveOutputDirectory();
      if (!directory.existsSync()) {
        await directory.create(recursive: true);
      }
      final target = await _createUniqueTarget(directory, safeName);
      createdTarget = target;
      await target.writeAsBytes(bytes, flush: true);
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
            'A seleção nativa de arquivos ainda não está ativa neste dispositivo móvel. '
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
