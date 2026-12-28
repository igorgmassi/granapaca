import 'dart:convert';
import 'dart:typed_data';

import 'file_transfer_helper_base.dart';
import 'file_transfer_helper_stub.dart'
    if (dart.library.js_interop) 'file_transfer_helper_web.dart'
    if (dart.library.io) 'file_transfer_helper_io.dart'
    as impl;

export 'file_transfer_helper_base.dart';

FileTransferDriver _activeDriver = impl.createDefaultFileTransferDriver();

FileTransferDriver get fileTransferDriver => _activeDriver;

/// Replaces the active [FileTransferDriver] for automated tests; pass `null` to restore the platform default.
void debugSetFileTransferDriver(FileTransferDriver? driver) {
  _activeDriver = driver ?? impl.createDefaultFileTransferDriver();
}

Future<FileSaveResult> saveTextFile({
  required String fileName,
  required String content,
  String? mimeType,
}) {
  final safeName = sanitizeTransferFileName(fileName);
  return fileTransferDriver.saveBytes(
    fileName: safeName,
    bytes: Uint8List.fromList(utf8.encode(content)),
    mimeType: mimeType ?? inferMimeTypeFromFileName(safeName),
  );
}

String describeFileSaveSuccess(FileSaveResult result) {
  if (result.downloadedInBrowser) {
    return 'Download de "${result.fileName}" iniciado no navegador.';
  }
  if (result.savedPath != null && result.savedPath!.isNotEmpty) {
    return 'Arquivo salvo em ${result.savedPath}.';
  }
  return 'Arquivo "${result.fileName}" salvo com sucesso.';
}
