import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'http_transport_base.dart';
import 'http_transport_web_core.dart';

export 'http_transport_web_core.dart';

@JS('fetch')
external JSPromise<JSObject> _jsFetch(String url, JSObject init);

@JS('AbortController')
extension type _JsAbortController._(JSObject _) implements JSObject {
  external factory _JsAbortController();
  external JSObject get signal;
  external void abort();
}

extension type _JsHeadersIteratorResult._(JSObject _) implements JSObject {
  external bool get done;
  external JSArray<JSString>? get value;
}

extension type _JsHeadersIterator._(JSObject _) implements JSObject {
  external _JsHeadersIteratorResult next();
}

extension type _JsHeaders._(JSObject _) implements JSObject {
  external String? get(String name);
  external _JsHeadersIterator entries();
}

extension type _JsReadResult._(JSObject _) implements JSObject {
  external bool get done;
  external JSUint8Array? get value;
}

extension type _JsStreamReader._(JSObject _) implements JSObject {
  external JSPromise<_JsReadResult> read();
  external JSPromise<JSAny?> cancel();
  external void releaseLock();
}

extension type _JsReadableStream._(JSObject _) implements JSObject {
  external _JsStreamReader getReader();
}

extension type _JsResponse._(JSObject _) implements JSObject {
  external int get status;
  external String get type;
  external _JsHeaders get headers;
  external _JsReadableStream? get body;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

class _BrowserAbortController implements WebFetchAbortController {
  _BrowserAbortController() : _inner = _JsAbortController();

  final _JsAbortController _inner;

  JSObject get signal => _inner.signal;

  @override
  void abort() {
    _inner.abort();
  }
}

bool _isAbortError(Object error) {
  try {
    if (error.isA<JSObject>()) {
      final name = (error as JSObject)
          .getProperty<JSString?>('name'.toJS)
          ?.toDart;
      return name == 'AbortError';
    }
  } catch (_) {}
  return false;
}

Map<String, String> _readHeaders(_JsHeaders headers) {
  final result = <String, String>{};
  final iterator = headers.entries();
  while (true) {
    final step = iterator.next();
    if (step.done) break;
    final pair = step.value;
    if (pair == null) continue;
    final items = pair.toDart;
    if (items.length < 2) continue;
    result[items[0].toDart.toLowerCase()] = items[1].toDart;
  }
  return result;
}

Future<Uint8List> _readBoundedBody(
  _JsResponse response, {
  required _BrowserAbortController controller,
  required int maxResponseBytes,
}) async {
  final contentLengthRaw = response.headers.get('content-length');
  if (contentLengthRaw != null) {
    final contentLength = int.tryParse(contentLengthRaw.trim());
    if (contentLength != null && contentLength > maxResponseBytes) {
      controller.abort();
      final stream = response.body;
      if (stream != null) {
        final reader = stream.getReader();
        try {
          await reader.cancel().toDart;
        } catch (_) {
        } finally {
          try {
            reader.releaseLock();
          } catch (_) {}
        }
      }
      throw WebResponseTooLargeException(maxResponseBytes);
    }
  }

  final stream = response.body;
  if (stream == null) {
    final buffer = await response.arrayBuffer().toDart;
    final bytes = buffer.toDart.asUint8List();
    if (bytes.length > maxResponseBytes) {
      throw WebResponseTooLargeException(maxResponseBytes);
    }
    return Uint8List.fromList(bytes);
  }

  final reader = stream.getReader();
  final builder = BytesBuilder(copy: false);
  var totalBytes = 0;
  var cancelReader = false;

  try {
    while (true) {
      final chunk = await reader.read().toDart;
      if (chunk.done) break;
      final value = chunk.value;
      if (value == null) continue;
      final bytes = value.toDart;
      totalBytes += bytes.length;
      if (totalBytes > maxResponseBytes) {
        cancelReader = true;
        controller.abort();
        throw WebResponseTooLargeException(maxResponseBytes);
      }
      builder.add(bytes);
    }
    return builder.takeBytes();
  } finally {
    if (cancelReader) {
      try {
        await reader.cancel().toDart;
      } catch (_) {}
    }
    try {
      reader.releaseLock();
    } catch (_) {}
  }
}

class _BrowserFetchExecutor implements WebFetchExecutor {
  @override
  WebFetchAbortController createAbortController() => _BrowserAbortController();

  @override
  Future<WebFetchRawResponse> fetch(
    WebFetchRequest request, {
    required WebFetchAbortController abortController,
    required int maxResponseBytes,
  }) async {
    final browserController = abortController as _BrowserAbortController;
    final jsHeaders = JSObject();
    request.headers.forEach((key, value) {
      jsHeaders.setProperty(key.toJS, value.toJS);
    });

    final init = JSObject()
      ..setProperty('method'.toJS, request.method.toJS)
      ..setProperty('headers'.toJS, jsHeaders)
      ..setProperty('mode'.toJS, request.mode.toJS)
      ..setProperty('credentials'.toJS, request.credentials.toJS)
      ..setProperty('redirect'.toJS, request.redirect.toJS)
      ..setProperty('signal'.toJS, browserController.signal);
    if (request.body != null) {
      init.setProperty('body'.toJS, request.body!.toJS);
    }

    try {
      final rawResponse = await _jsFetch(request.uri.toString(), init).toDart;
      final response = _JsResponse._(rawResponse);
      final headers = _readHeaders(response.headers);
      final type = response.type;
      if (type == 'opaqueredirect') {
        return WebFetchRawResponse(
          statusCode: response.status,
          headers: headers,
          bodyBytes: Uint8List(0),
          type: type,
        );
      }
      final bodyBytes = await _readBoundedBody(
        response,
        controller: browserController,
        maxResponseBytes: maxResponseBytes,
      );
      return WebFetchRawResponse(
        statusCode: response.status,
        headers: headers,
        bodyBytes: bodyBytes,
        type: type,
      );
    } on WebResponseTooLargeException {
      rethrow;
    } catch (error) {
      if (_isAbortError(error)) {
        throw WebFetchAbortedException(error);
      }
      rethrow;
    }
  }
}

HttpTransport createDefaultHttpTransport() => createWebDefaultHttpTransport(
  demoWebOnly: isDemoWebOnly,
  executorFactory: _BrowserFetchExecutor.new,
);
