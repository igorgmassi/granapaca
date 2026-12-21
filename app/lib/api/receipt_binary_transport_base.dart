import 'dart:typed_data';

class BinaryHttpResponse {
  const BinaryHttpResponse({
    required this.statusCode,
    this.headers = const {},
    required this.bytes,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Uint8List bytes;
}

abstract class ReceiptBinaryTransport {
  Future<BinaryHttpResponse> getBytes({
    required Uri uri,
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 12 * 1024 * 1024,
  });
}
