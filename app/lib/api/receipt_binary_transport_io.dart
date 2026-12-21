import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'http_transport.dart';
import 'receipt_binary_transport_base.dart';

class IoReceiptBinaryTransport extends ReceiptBinaryTransport {
  IoReceiptBinaryTransport({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;

  final HttpClient Function() _clientFactory;

  Future<Uint8List> _readBoundedBytes(
    HttpClientResponse response,
    int maxBytes,
  ) async {
    final builder = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in response) {
      total += chunk.length;
      if (total > maxBytes) {
        throw HttpTransportException(
          kind: HttpTransportErrorKind.network,
          message: 'Binary response exceeded max size ($maxBytes bytes)',
        );
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  @override
  Future<BinaryHttpResponse> getBytes({
    required Uri uri,
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 12 * 1024 * 1024,
  }) async {
    final client = _clientFactory();
    client.connectionTimeout = timeout;
    try {
      final request = await client.openUrl('GET', uri).timeout(timeout);
      request.followRedirects = false;
      request.maxRedirects = 0;
      headers.forEach((key, value) {
        request.headers.set(key, value);
      });

      final response = await request.close().timeout(timeout);
      if (response.contentLength > maxBytes) {
        throw HttpTransportException(
          kind: HttpTransportErrorKind.network,
          message: 'Binary response exceeded max size ($maxBytes bytes)',
        );
      }

      final bytes = await _readBoundedBytes(response, maxBytes).timeout(timeout);

      final responseHeaders = <String, String>{};
      response.headers.forEach((name, values) {
        responseHeaders[name.toLowerCase()] = values.join(', ');
      });

      return BinaryHttpResponse(
        statusCode: response.statusCode,
        headers: responseHeaders,
        bytes: bytes,
      );
    } on HandshakeException catch (error) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.tls,
        message: 'TLS handshake failed',
        cause: error,
      );
    } on TlsException catch (error) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.tls,
        message: 'TLS error',
        cause: error,
      );
    } on TimeoutException catch (error) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.timeout,
        message: 'Request timed out',
        cause: error,
      );
    } on SocketException catch (error) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.network,
        message: 'Network error',
        cause: error,
      );
    } on HttpException catch (error) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.network,
        message: 'HTTP transport error',
        cause: error,
      );
    } finally {
      client.close(force: true);
    }
  }
}

ReceiptBinaryTransport createDefaultReceiptBinaryTransport() =>
    IoReceiptBinaryTransport();
