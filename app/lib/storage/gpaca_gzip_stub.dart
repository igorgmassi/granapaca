import 'dart:typed_data';

bool get isGpacaGzipSupported => false;

Uint8List gpacaGzipEncode(Uint8List input) {
  throw UnsupportedError(
    'Compressão gzip nativa indisponível nesta plataforma.',
  );
}

Uint8List gpacaGzipDecode(
  Uint8List input, {
  int maxOutputBytes = 32 * 1024 * 1024,
}) {
  throw const FormatException(
    'Descompressão gzip indisponível no navegador Web. Gere um arquivo .gpaca sem compressão nativa ou abra no app desktop/mobile.',
  );
}
