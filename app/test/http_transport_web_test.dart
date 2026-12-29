import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/api/http_transport_stub.dart';
import 'package:granapaca/api/http_transport_web_core.dart';

class _FakeAbortController implements WebFetchAbortController {
  int abortCalls = 0;
  final Completer<void> aborted = Completer<void>();

  @override
  void abort() {
    abortCalls++;
    if (!aborted.isCompleted) {
      aborted.complete();
    }
  }
}

class _FakeWebFetchExecutor implements WebFetchExecutor {
  _FakeWebFetchExecutor(this._handler);

  final Future<WebFetchRawResponse> Function(
    WebFetchRequest request,
    _FakeAbortController controller,
    int maxResponseBytes,
  ) _handler;

  WebFetchRequest? lastRequest;
  _FakeAbortController? lastController;

  @override
  WebFetchAbortController createAbortController() {
    final controller = _FakeAbortController();
    lastController = controller;
    return controller;
  }

  @override
  Future<WebFetchRawResponse> fetch(
    WebFetchRequest request, {
    required WebFetchAbortController abortController,
    required int maxResponseBytes,
  }) {
    lastRequest = request;
    return _handler(
      request,
      abortController as _FakeAbortController,
      maxResponseBytes,
    );
  }
}

void main() {
  group('Web HTTP transport mode gating (Issue #228)', () {
    test('DEMO_WEB_ONLY=true returns WebStubHttpTransport and blocks network calls', () async {
      var executorCreated = false;
      final transport = createWebDefaultHttpTransport(
        demoWebOnly: true,
        executorFactory: () {
          executorCreated = true;
          return _FakeWebFetchExecutor(
            (_, _, _) async => WebFetchRawResponse(
              statusCode: 200,
              headers: const {},
              bodyBytes: Uint8List(0),
            ),
          );
        },
      );

      expect(transport, isA<WebStubHttpTransport>());
      expect(transport.isSupported, isFalse);
      expect(executorCreated, isFalse);

      await expectLater(
        transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/api/v1/server-info'),
          ),
        ),
        throwsA(isA<UnsupportedError>()),
      );

      final client = GranaPaCaApiClient(transport: transport);
      await expectLater(
        client.fetchServerInfo(Uri.parse('https://financas.example.ts.net')),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'web_demo_only'),
        ),
      );
    });

    test('DEMO_WEB_ONLY=false returns WebHttpTransport and dispatches CORS fetch', () async {
      final executor = _FakeWebFetchExecutor((request, _, _) async {
        expect(request.method, 'POST');
        expect(request.mode, 'cors');
        expect(request.credentials, 'omit');
        expect(request.redirect, 'manual');
        expect(request.headers['X-Test'], '1');
        expect(request.body, '{"ok":true}');
        return WebFetchRawResponse(
          statusCode: 200,
          headers: const {'Content-Type': 'application/json'},
          bodyBytes: Uint8List.fromList(utf8.encode('{"status":"ok"}')),
        );
      });

      final transport = createWebDefaultHttpTransport(
        demoWebOnly: false,
        executorFactory: () => executor,
      );

      expect(transport, isA<WebHttpTransport>());
      expect(transport.isSupported, isTrue);

      final response = await transport.send(
        HttpTransportRequest(
          method: 'post',
          uri: Uri.parse('https://financas.example.ts.net/api/v1/health'),
          headers: const {'X-Test': '1'},
          body: '{"ok":true}',
        ),
      );

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'application/json');
      expect(response.body, '{"status":"ok"}');
      expect(executor.lastController?.abortCalls, 0);
    });

    test('omits body on GET and HEAD requests and allows loopback HTTP', () async {
      final executor = _FakeWebFetchExecutor((request, _, _) async {
        expect(request.body, isNull);
        return WebFetchRawResponse(
          statusCode: 200,
          headers: const {},
          bodyBytes: Uint8List(0),
        );
      });

      final transport = WebHttpTransport(executor: executor);

      await transport.send(
        HttpTransportRequest(
          method: 'GET',
          uri: Uri.parse('http://127.0.0.1:8080/api/v1/server-info'),
          body: 'ignored',
        ),
      );
      await transport.send(
        HttpTransportRequest(
          method: 'HEAD',
          uri: Uri.parse('http://localhost:8080/api/v1/server-info'),
          body: 'ignored',
        ),
      );
      await transport.send(
        HttpTransportRequest(
          method: 'GET',
          uri: Uri.parse('http://[::1]:8080/api/v1/server-info'),
        ),
      );
    });

    test('rejects insecure remote HTTP, unsupported schemes, and URL credentials', () async {
      var calls = 0;
      final executor = _FakeWebFetchExecutor((_, _, _) async {
        calls++;
        return WebFetchRawResponse(
          statusCode: 200,
          headers: const {},
          bodyBytes: Uint8List(0),
        );
      });
      final transport = WebHttpTransport(executor: executor);

      await expectLater(
        transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('http://financas.example.com/api/v1/server-info'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.tls,
          ),
        ),
      );
      await expectLater(
        transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://user:pass@financas.example.com/api/v1/server-info'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.network,
          ),
        ),
      );
      await expectLater(
        transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('ftp://financas.example.com/file'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.network,
          ),
        ),
      );
      expect(calls, 0);
    });

    test('aborts cleanly on timeout without unhandled errors', () async {
      final pending = Completer<WebFetchRawResponse>();
      final executor = _FakeWebFetchExecutor((_, controller, _) {
        controller.aborted.future.then((_) {
          if (!pending.isCompleted) {
            pending.completeError(const WebFetchAbortedException());
          }
        });
        return pending.future;
      });
      final transport = WebHttpTransport(executor: executor);

      await expectLater(
        transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/api/v1/slow'),
            timeout: const Duration(milliseconds: 25),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.timeout,
          ),
        ),
      );
      expect(executor.lastController?.abortCalls, 1);
    });

    test('handles opaque redirect, oversized responses, abort, CORS failure, and invalid UTF-8', () async {
      final opaqueTransport = WebHttpTransport(
        executor: _FakeWebFetchExecutor(
          (_, _, _) async => WebFetchRawResponse(
            statusCode: 0,
            type: 'opaqueredirect',
            headers: const {},
            bodyBytes: Uint8List(0),
          ),
        ),
      );
      await expectLater(
        opaqueTransport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/redirect'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.network,
          ),
        ),
      );

      final passthroughRedirectTransport = WebHttpTransport(
        executor: _FakeWebFetchExecutor(
          (_, _, _) async => WebFetchRawResponse(
            statusCode: 302,
            type: 'cors',
            headers: const {'Location': '/next'},
            bodyBytes: Uint8List(0),
          ),
        ),
      );
      final redirectResponse = await passthroughRedirectTransport.send(
        HttpTransportRequest(
          method: 'GET',
          uri: Uri.parse('https://financas.example.ts.net/redirect'),
        ),
      );
      expect(redirectResponse.statusCode, 302);
      expect(redirectResponse.headers['location'], '/next');

      final contentLengthExecutor = _FakeWebFetchExecutor(
        (_, _, _) async => WebFetchRawResponse(
          statusCode: 200,
          headers: const {'Content-Length': '128'},
          bodyBytes: Uint8List(0),
        ),
      );
      await expectLater(
        WebHttpTransport(executor: contentLengthExecutor, maxResponseBytes: 64)
            .send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/large-header'),
          ),
        ),
        throwsA(isA<HttpTransportException>()),
      );
      expect(contentLengthExecutor.lastController?.abortCalls, 1);

      final oversizedExecutor = _FakeWebFetchExecutor(
        (_, _, _) async => WebFetchRawResponse(
          statusCode: 200,
          headers: const {},
          bodyBytes: Uint8List(128),
        ),
      );
      await expectLater(
        WebHttpTransport(executor: oversizedExecutor, maxResponseBytes: 64).send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/large-body'),
          ),
        ),
        throwsA(isA<HttpTransportException>()),
      );
      expect(oversizedExecutor.lastController?.abortCalls, 1);

      final streamTooLargeExecutor = _FakeWebFetchExecutor(
        (_, _, maxBytes) async => throw WebResponseTooLargeException(maxBytes),
      );
      await expectLater(
        WebHttpTransport(executor: streamTooLargeExecutor, maxResponseBytes: 64)
            .send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/large-stream'),
          ),
        ),
        throwsA(isA<HttpTransportException>()),
      );
      expect(streamTooLargeExecutor.lastController?.abortCalls, 1);

      final abortedTransport = WebHttpTransport(
        executor: _FakeWebFetchExecutor(
          (_, _, _) async => throw const WebFetchAbortedException(),
        ),
      );
      await expectLater(
        abortedTransport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/aborted'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.network,
          ),
        ),
      );

      final corsFailureTransport = WebHttpTransport(
        executor: _FakeWebFetchExecutor(
          (_, _, _) async => throw StateError('TypeError: Failed to fetch'),
        ),
      );
      await expectLater(
        corsFailureTransport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/cors'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.network,
          ),
        ),
      );

      final invalidUtf8Transport = WebHttpTransport(
        executor: _FakeWebFetchExecutor(
          (_, _, _) async => WebFetchRawResponse(
            statusCode: 200,
            headers: const {},
            bodyBytes: Uint8List.fromList(const [0xFF, 0xFE, 0xFD]),
          ),
        ),
      );
      await expectLater(
        invalidUtf8Transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('https://financas.example.ts.net/bad-utf8'),
          ),
        ),
        throwsA(
          isA<HttpTransportException>().having(
            (e) => e.kind,
            'kind',
            HttpTransportErrorKind.network,
          ),
        ),
      );
    });
  });
}
