import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

bool get isGpacaGzipSupported => true;

Uint8List gpacaGzipEncode(Uint8List input) =>
    Uint8List.fromList(gzip.encode(input));

Uint8List gpacaGzipDecode(
  Uint8List input, {
  int maxOutputBytes = 32 * 1024 * 1024,
}) {
  if (maxOutputBytes <= 0) {
    throw ArgumentError.value(
      maxOutputBytes,
      'maxOutputBytes',
      'Maximum uncompressed size must be positive.',
    );
  }
  final outputSink = _BoundedByteSink(maxOutputBytes);
  try {
    final decoderSink = gzip.decoder.startChunkedConversion(outputSink);
    decoderSink.add(input);
    decoderSink.close();
    return outputSink.takeBytes();
  } on FormatException {
    rethrow;
  } catch (_) {
    throw const FormatException(
      'Não foi possível descomprimir o conteúdo do arquivo .gpaca.',
    );
  }
}

class _BoundedByteSink extends ByteConversionSinkBase {
  _BoundedByteSink(this.maxBytes);

  final int maxBytes;
  final BytesBuilder _builder = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (_builder.length + chunk.length > maxBytes) {
      throw const FormatException(
        'O arquivo .gpaca excede o limite seguro de tamanho descomprimido.',
      );
    }
    _builder.add(chunk);
  }

  @override
  void close() {}

  Uint8List takeBytes() => _builder.takeBytes();
}
