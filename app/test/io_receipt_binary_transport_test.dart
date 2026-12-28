import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/api/receipt_binary_transport_io.dart';

void main() {
  test('IoReceiptBinaryTransport enforces maxBytes and disables redirects', () async {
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
      req.response.add(List<int>.filled(1024, 0x41));
      await req.response.close();
    });

    final ioTransport = IoReceiptBinaryTransport();
    final redirectRes = await ioTransport.getBytes(
      uri: Uri.parse('http://127.0.0.1:${server.port}/redirect'),
      headers: const {},
      maxBytes: 2048,
    );
    expect(redirectRes.statusCode, HttpStatus.found);
    expect(targetHits, 0);

    await expectLater(
      () => ioTransport.getBytes(
        uri: Uri.parse('http://127.0.0.1:${server.port}/big'),
        headers: const {},
        maxBytes: 512,
      ),
      throwsA(isA<HttpTransportException>()),
    );
  });
}
