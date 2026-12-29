import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'http_transport_base.dart';
import 'http_transport_stub.dart';

const bool isDemoWebOnly = bool.fromEnvironment(
  'DEMO_WEB_ONLY',
  defaultValue: false,
);

const int defaultWebMaxResponseBytes = 16 * 1024 * 1024;

abstract interface class WebFetchAbortController {
  void abort();
}

class WebFetchRequest {
  const WebFetchRequest({
    required this.method,
    required this.uri,
    required this.headers,
    this.body,
    this.mode = 'cors',
    this.credentials = 'omit',
    this.redirect = 'manual',
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
  final String mode;
  final String credentials;
  final String redirect;
}

class WebFetchRawResponse {
  const WebFetchRawResponse({
    required this.statusCode,
    required this.headers,
    required this.bodyBytes,
    this.type = 'cors',
  });

  final int statusCode;
  final Map<String, String> headers;
  final Uint8List bodyBytes;
  final String type;
}

class WebFetchAbortedException implements Exception {
  const WebFetchAbortedException([this.cause]);

  final Object? cause;
}

class WebResponseTooLargeException implements Exception {
  const WebResponseTooLargeException(this.maxResponseBytes);

  final int maxResponseBytes;
}

abstract interface class WebFetchExecutor {
  WebFetchAbortController createAbortController();

  Future<WebFetchRawResponse> fetch(
    WebFetchRequest request, {
    required WebFetchAbortController abortController,
    required int maxResponseBytes,
  });
}

bool _isLoopbackHost(String host) {
  final normalized = host.toLowerCase().trim();
  return normalized == 'localhost' ||
      normalized == '127.0.0.1' ||
      normalized == '::1' ||
      normalized == '[::1]';
}

void _validateRequestUri(Uri uri) {
  if (!(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) {
    throw const HttpTransportException(
      kind: HttpTransportErrorKind.network,
      message: 'Unsupported request URL scheme',
    );
  }
  if (uri.userInfo.isNotEmpty) {
    throw const HttpTransportException(
      kind: HttpTransportErrorKind.network,
      message: 'Request URL must not contain credentials',
    );
  }
  if (uri.scheme == 'http' && !_isLoopbackHost(uri.host)) {
    throw const HttpTransportException(
      kind: HttpTransportErrorKind.tls,
      message: 'Insecure HTTP is only allowed for loopback hosts',
    );
  }
}

class WebHttpTransport extends HttpTransport {
  WebHttpTransport({
    required this._executor,
    this.maxResponseBytes = defaultWebMaxResponseBytes,
  });

  final WebFetchExecutor _executor;
  final int maxResponseBytes;

  @override
  bool get isSupported => true;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) async {
    _validateRequestUri(request.uri);

    final upperMethod = request.method.toUpperCase();
    final includeBody =
        request.body != null && upperMethod != 'GET' && upperMethod != 'HEAD';
    final fetchRequest = WebFetchRequest(
      method: upperMethod,
      uri: request.uri,
      headers: Map<String, String>.unmodifiable(request.headers),
      body: includeBody ? request.body : null,
      mode: 'cors',
      credentials: 'omit',
      redirect: 'manual',
    );

    final abortController = _executor.createAbortController();
    final completer = Completer<WebFetchRawResponse>();
    var aborted = false;
    var timedOut = false;

    void abortOnce() {
      if (aborted) return;
      aborted = true;
      abortController.abort();
    }

    final timer = Timer(request.timeout, () {
      timedOut = true;
      abortOnce();
      if (!completer.isCompleted) {
        completer.completeError(
          const HttpTransportException(
            kind: HttpTransportErrorKind.timeout,
            message: 'Request timed out',
          ),
        );
      }
    });

    try {
      unawaited(
        _executor
            .fetch(
              fetchRequest,
              abortController: abortController,
              maxResponseBytes: maxResponseBytes,
            )
            .then(
              (response) {
                if (!completer.isCompleted) {
                  completer.complete(response);
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                if (!completer.isCompleted) {
                  completer.completeError(error, stackTrace);
                }
              },
            ),
      );

      final raw = await completer.future;
      if (raw.type == 'opaqueredirect') {
        throw const HttpTransportException(
          kind: HttpTransportErrorKind.network,
          message: 'Redirects are not allowed',
        );
      }

      final responseHeaders = <String, String>{};
      raw.headers.forEach((name, value) {
        responseHeaders[name.toLowerCase()] = value;
      });

      final rawContentLength = responseHeaders['content-length'];
      if (rawContentLength != null) {
        final contentLength = int.tryParse(rawContentLength.trim());
        if (contentLength != null && contentLength > maxResponseBytes) {
          abortOnce();
          throw HttpTransportException(
            kind: HttpTransportErrorKind.network,
            message:
                'Response body exceeded maximum allowed size ($maxResponseBytes bytes)',
          );
        }
      }

      if (raw.bodyBytes.length > maxResponseBytes) {
        abortOnce();
        throw HttpTransportException(
          kind: HttpTransportErrorKind.network,
          message:
              'Response body exceeded maximum allowed size ($maxResponseBytes bytes)',
        );
      }

      final body = utf8.decode(raw.bodyBytes);
      return HttpTransportResponse(
        statusCode: raw.statusCode,
        headers: responseHeaders,
        body: body,
      );
    } on HttpTransportException {
      rethrow;
    } on WebResponseTooLargeException {
      abortOnce();
      throw HttpTransportException(
        kind: HttpTransportErrorKind.network,
        message:
            'Response body exceeded maximum allowed size ($maxResponseBytes bytes)',
      );
    } on WebFetchAbortedException catch (error) {
      throw HttpTransportException(
        kind: timedOut
            ? HttpTransportErrorKind.timeout
            : HttpTransportErrorKind.network,
        message: timedOut ? 'Request timed out' : 'Request aborted',
        cause: error.cause ?? error,
      );
    } on TimeoutException catch (error) {
      abortOnce();
      throw HttpTransportException(
        kind: HttpTransportErrorKind.timeout,
        message: 'Request timed out',
        cause: error,
      );
    } on FormatException catch (error) {
      throw HttpTransportException(
        kind: HttpTransportErrorKind.network,
        message: 'Invalid UTF-8 response body',
        cause: error,
      );
    } catch (error) {
      throw HttpTransportException(
        kind: timedOut
            ? HttpTransportErrorKind.timeout
            : HttpTransportErrorKind.network,
        message: timedOut ? 'Request timed out' : 'Network or CORS error',
        cause: error,
      );
    } finally {
      timer.cancel();
      if (!completer.isCompleted) {
        abortOnce();
      }
    }
  }
}

HttpTransport createWebDefaultHttpTransport({
  required bool demoWebOnly,
  required WebFetchExecutor Function() executorFactory,
}) {
  if (demoWebOnly) {
    return WebStubHttpTransport();
  }
  return WebHttpTransport(executor: executorFactory());
}
