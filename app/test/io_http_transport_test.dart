import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/api/http_transport_io.dart';

void main() {
  group('APP-M02 IoHttpTransport hardening', () {
    test(
      'disables automatic redirects and enforces maxResponseBytes cap',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        var targetHits = 0;
        server.listen((req) async {
          if (req.uri.path == '/redirect') {
            req.response.statusCode = HttpStatus.found;
            req.response.headers.set(HttpHeaders.locationHeader, '/target');
            await req.response.close();
            return;
          }
          if (req.uri.path == '/target') {
            targetHits++;
            req.response.statusCode = HttpStatus.ok;
            req.response.write('redirected');
            await req.response.close();
            return;
          }
          if (req.uri.path == '/large') {
            req.response.statusCode = HttpStatus.ok;
            req.response.write('A' * 256);
            await req.response.close();
            return;
          }
          req.response.statusCode = HttpStatus.ok;
          req.response.write('ok');
          await req.response.close();
        });

        final transport = IoHttpTransport(maxResponseBytes: 64);

        // Must NOT follow 302 redirect automatically.
        final redirectResp = await transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('http://127.0.0.1:${server.port}/redirect'),
            headers: const {},
          ),
        );
        expect(redirectResp.statusCode, HttpStatus.found);
        expect(targetHits, 0);

        // Normal small response succeeds.
        final okResp = await transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('http://127.0.0.1:${server.port}/ok'),
            headers: const {},
          ),
        );
        expect(okResp.statusCode, HttpStatus.ok);
        expect(okResp.body, 'ok');

        // Must reject response exceeding maxResponseBytes.
        await expectLater(
          transport.send(
            HttpTransportRequest(
              method: 'GET',
              uri: Uri.parse('http://127.0.0.1:${server.port}/large'),
              headers: const {},
            ),
          ),
          throwsA(isA<HttpTransportException>()),
        );
      },
    );
  });
}
