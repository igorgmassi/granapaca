import 'receipt_binary_transport_base.dart';

class StubReceiptBinaryTransport extends ReceiptBinaryTransport {
  @override
  Future<BinaryHttpResponse> getBytes({
    required Uri uri,
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 12 * 1024 * 1024,
  }) {
    throw UnsupportedError(
      'Na demonstração web do GranaPaCá não há download binário de servidores externos.',
    );
  }
}

ReceiptBinaryTransport createDefaultReceiptBinaryTransport() =>
    StubReceiptBinaryTransport();
