import 'dart:convert';
import 'dart:typed_data';

const int defaultMaxTextTransferBytes = 10 * 1024 * 1024;
const int maxGpacaBackupBytes = 25 * 1024 * 1024;
const int maxStatementFileBytes = 10 * 1024 * 1024;
const int maxReceiptFileBytes = 10 * 1024 * 1024;

class FileTransferException implements Exception {
  const FileTransferException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  @override
  String toString() => 'FileTransferException($code): $message';
}

class PickedFilePayload {
  const PickedFilePayload({
    required this.fileName,
    required this.bytes,
    this.mimeType,
  });

  final String fileName;
  final Uint8List bytes;
  final String? mimeType;

  String decodeUtf8({bool allowLatin1Fallback = false}) {
    final normalized = _stripUtf8Bom(bytes);
    try {
      return utf8.decode(normalized, allowMalformed: false);
    } on FormatException {
      if (allowLatin1Fallback) {
        return latin1.decode(normalized);
      }
      throw const FileTransferException(
        code: 'invalid_encoding',
        message:
            'O arquivo não está em texto UTF-8 válido. Confira se você escolheu o arquivo correto.',
      );
    }
  }

  static Uint8List _stripUtf8Bom(Uint8List input) {
    if (input.length >= 3 &&
        input[0] == 0xEF &&
        input[1] == 0xBB &&
        input[2] == 0xBF) {
      return Uint8List.sublistView(input, 3);
    }
    return input;
  }
}

class FileSaveResult {
  const FileSaveResult({
    required this.fileName,
    this.savedPath,
    this.downloadedInBrowser = false,
  });

  final String fileName;
  final String? savedPath;
  final bool downloadedInBrowser;
}

abstract class FileTransferDriver {
  bool get supportsNativeSave;
  bool get supportsNativePick;

  Future<FileSaveResult> saveBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });

  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  });
}

String sanitizeTransferFileName(
  String rawFileName, {
  String fallback = 'granapaca-arquivo',
}) {
  final replaced = rawFileName.replaceAll('\\', '/').trim();
  final leaf = replaced.contains('/') ? replaced.split('/').last : replaced;
  final cleaned = leaf
      .replaceAll(RegExp(r'[\x00-\x1F\x7F<>:"/\\|?*]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
    return fallback;
  }
  final noLeadingDots = cleaned.replaceFirst(RegExp(r'^\.+'), '');
  final candidate = noLeadingDots.isEmpty ? fallback : noLeadingDots;
  if (candidate.length <= 160) {
    return candidate;
  }
  final dot = candidate.lastIndexOf('.');
  if (dot > 0 && candidate.length - dot <= 12) {
    final ext = candidate.substring(dot);
    final stem = candidate.substring(0, 160 - ext.length);
    return '$stem$ext';
  }
  return candidate.substring(0, 160);
}

String normalizeExtension(String extension) {
  final lower = extension.trim().toLowerCase();
  if (lower.isEmpty) return '';
  return lower.startsWith('.') ? lower : '.$lower';
}

String extensionOfFileName(String fileName) {
  final leaf = sanitizeTransferFileName(fileName, fallback: '');
  final dot = leaf.lastIndexOf('.');
  if (dot <= 0 || dot == leaf.length - 1) {
    return '';
  }
  return leaf.substring(dot).toLowerCase();
}

void validateFileExtension(
  String fileName,
  List<String> allowedExtensions,
) {
  final normalizedAllowed = allowedExtensions
      .map(normalizeExtension)
      .where((ext) => ext.isNotEmpty)
      .toSet();
  if (normalizedAllowed.isEmpty) return;
  final actual = extensionOfFileName(fileName);
  if (actual.isEmpty || !normalizedAllowed.contains(actual)) {
    final list = normalizedAllowed.join(', ');
    throw FileTransferException(
      code: 'invalid_extension',
      message:
          'Formato de arquivo não suportado. Escolha um arquivo com extensão: $list.',
    );
  }
}

void validateFileSize(int byteLength, int maxBytes) {
  if (byteLength <= 0) {
    throw const FileTransferException(
      code: 'empty_file',
      message: 'O arquivo selecionado está vazio.',
    );
  }
  if (byteLength > maxBytes) {
    throw FileTransferException(
      code: 'file_too_large',
      message:
          'O arquivo excede o limite de ${formatByteSizePtBr(maxBytes)} '
          '(selecionado: ${formatByteSizePtBr(byteLength)}).',
    );
  }
}

String formatByteSizePtBr(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    final kb = bytes / 1024;
    return '${kb.toStringAsFixed(kb >= 100 ? 0 : 1).replaceAll('.', ',')} KB';
  }
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(mb >= 100 ? 0 : 1).replaceAll('.', ',')} MB';
}

String inferMimeTypeFromFileName(String fileName) {
  return switch (extensionOfFileName(fileName)) {
    '.csv' => 'text/csv; charset=utf-8',
    '.ofx' => 'application/x-ofx; charset=utf-8',
    '.json' => 'application/json; charset=utf-8',
    '.html' || '.htm' => 'text/html; charset=utf-8',
    '.xml' => 'application/xml',
    '.pdf' => 'application/pdf',
    '.png' => 'image/png',
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.webp' => 'image/webp',
    '.txt' => 'text/plain; charset=utf-8',
    '.gpaca' => 'application/octet-stream',
    _ => 'application/octet-stream',
  };
}
