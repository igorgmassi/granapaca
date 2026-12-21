import 'dart:typed_data';

import 'file_transfer_helper_base.dart';

class StubFileTransferDriver extends FileTransferDriver {
  @override
  bool get supportsNativeSave => false;

  @override
  bool get supportsNativePick => false;

  @override
  Future<FileSaveResult> saveBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) {
    throw const FileTransferException(
      code: 'save_unavailable',
      message:
          'O download direto de arquivo não está disponível nesta plataforma. '
          'Use o botão "Copiar" como alternativa.',
    );
  }

  @override
  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) {
    throw const FileTransferException(
      code: 'picker_unavailable',
      message:
          'A seleção de arquivo não está disponível nesta plataforma. '
          'Cole o conteúdo diretamente no campo de texto.',
    );
  }
}

FileTransferDriver createDefaultFileTransferDriver() => StubFileTransferDriver();
