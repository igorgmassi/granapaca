import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'http_transport_base.dart';

/// Native (Android, iOS, Linux, macOS, Windows) HTTP transport built on
/// `dart:io`'s [HttpClient] with zero third-party packages.
class IoHttpTransport extends HttpTransport {
  IoHttpTransport({
    HttpClient Function()? clientFactory,
    this.maxResponseBytes = defaultMaxResponseBytes,
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  static const int defaultMaxResponseBytes = 16 * 1024 * 1024;

  final HttpClient Function() _clientFactory;
  final int maxResponseBytes;

  Future<String> _readBoundedBody(HttpClientResponse response) async {
    if (response.contentLength > maxResponseBytes) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.network,
        message:
            'Response body exceeded maximum allowed size ($maxResponseBytes bytes)',
      );
    }
    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;
    await for (final chunk in response) {
      totalBytes += chunk.length;
      if (totalBytes > maxResponseBytes) {
        throw HttpTransportException(
          kind: HttpTransportErrorKind.network,
          message:
              'Response body exceeded maximum allowed size ($maxResponseBytes bytes)',
        );
      }
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes());
  }

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) async {
    final client = _clientFactory();
    client.connectionTimeout = request.timeout;
    try {
      final ioRequest = await client
          .openUrl(request.method, request.uri)
          .timeout(request.timeout);

      ioRequest.followRedirects = false;
      ioRequest.maxRedirects = 0;

      request.headers.forEach((key, value) {
        ioRequest.headers.set(key, value);
      });

      if (request.body != null) {
        final encoded = utf8.encode(request.body!);
        ioRequest.headers.contentLength = encoded.length;
        ioRequest.add(encoded);
      }

      final ioResponse = await ioRequest.close().timeout(request.timeout);
      final body = await _readBoundedBody(ioResponse).timeout(request.timeout);

      final responseHeaders = <String, String>{};
      ioResponse.headers.forEach((name, values) {
        responseHeaders[name.toLowerCase()] = values.join(', ');
      });

      return HttpTransportResponse(
        statusCode: ioResponse.statusCode,
        headers: responseHeaders,
        body: body,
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

HttpTransport createDefaultHttpTransport() => IoHttpTransport();
