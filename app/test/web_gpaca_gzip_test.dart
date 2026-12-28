import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/storage/gpaca_backup_codec.dart';
import 'package:granapaca/storage/gpaca_gzip_pure.dart';
import 'package:granapaca/storage/gpaca_gzip_stub.dart' as gzip_stub;

Uint8List _crcAndSizeGzipWithOptionalHeaders(
  Uint8List payload, {
  List<int> extra = const [],
  String? fileName,
  String? comment,
  bool includeHeaderCrc = false,
}) {
  final ioGz = Uint8List.fromList(gzip.encode(payload));
  final deflated = Uint8List.sublistView(ioGz, 10, ioGz.length - 8);
  final trailer = Uint8List.sublistView(ioGz, ioGz.length - 8);

  var flg = 0;
  if (extra.isNotEmpty) flg |= 0x04;
  if (fileName != null) flg |= 0x08;
  if (comment != null) flg |= 0x10;
  if (includeHeaderCrc) flg |= 0x02;

  final builder = BytesBuilder(copy: false);
  builder.add([0x1F, 0x8B, 0x08, flg, 0, 0, 0, 0, 0, 0xFF]);
  if (extra.isNotEmpty) {
    builder.add([extra.length & 0xFF, (extra.length >>> 8) & 0xFF]);
    builder.add(extra);
  }
  if (fileName != null) {
    builder.add(latin1.encode(fileName));
    builder.addByte(0);
  }
  if (comment != null) {
    builder.add(latin1.encode(comment));
    builder.addByte(0);
  }
  if (includeHeaderCrc) {
    final headerBytes = builder.toBytes();
    final headerCrc = _simpleCrc32(headerBytes) & 0xFFFF;
    builder.add([headerCrc & 0xFF, (headerCrc >>> 8) & 0xFF]);
  }
  builder.add(deflated);
  builder.add(trailer);
  return builder.takeBytes();
}

int _simpleCrc32(Uint8List data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      final mask = -(crc & 1);
      crc = ((crc >>> 1) ^ (0xEDB88320 & mask)) >>> 0;
    }
  }
  return (crc ^ 0xFFFFFFFF) >>> 0;
}

void main() {
  test('pure gzip encode and decode roundtrip empty, repetitive, utf8, and random bytes', () {
    final random = Random(42);
    final cases = <Uint8List>[
      Uint8List(0),
      Uint8List.fromList([0x41]),
      Uint8List.fromList(List<int>.filled(4096, 0x30)),
      Uint8List.fromList(
        utf8.encode(
          List<String>.generate(
            250,
            (i) =>
                '{"id":$i,"desc":"Padaria do Bairro Açúcar Café","amount":-1290},',
          ).join(),
        ),
      ),
      Uint8List.fromList(List<int>.generate(70000, (i) => i & 0xFF)),
      Uint8List.fromList(List<int>.generate(70000, (_) => random.nextInt(256))),
      Uint8List.fromList(List<int>.generate(2048, (_) => random.nextInt(256))),
    ];

    for (final original in cases) {
      final pureEncoded = gpacaPureGzipEncode(original);
      expect(gpacaPureGzipDecode(pureEncoded), original);
      expect(Uint8List.fromList(gzip.decode(pureEncoded)), original);

      final nativeEncoded = Uint8List.fromList(gzip.encode(original));
      expect(gpacaPureGzipDecode(nativeEncoded), original);
    }

    final repetitive = Uint8List.fromList(
      utf8.encode(List<String>.filled(200, '{"bank":"Banco Exemplo"}').join()),
    );
    expect(gpacaPureGzipEncode(repetitive).length, lessThan(repetitive.length));
  });

  test('pure gzip decodes optional headers and concatenated members', () {
    final partA = Uint8List.fromList(utf8.encode('{"part":"alpha","n":1}'));
    final partB = Uint8List.fromList(utf8.encode('{"part":"beta","n":2}'));

    final withHeaders = _crcAndSizeGzipWithOptionalHeaders(
      partA,
      extra: [1, 2, 3, 4],
      fileName: 'backup.json',
      comment: 'synthetic-test',
      includeHeaderCrc: true,
    );
    expect(gpacaPureGzipDecode(withHeaders), partA);

    final concatenated = Uint8List.fromList([
      ...gpacaPureGzipEncode(partA),
      ...gzip.encode(partB),
    ]);
    expect(
      gpacaPureGzipDecode(concatenated),
      Uint8List.fromList([...partA, ...partB]),
    );
  });

  test('pure gzip accepts valid stored blocks and rejects corruption and decompression bombs', () {
    final storedPayload = Uint8List.fromList(utf8.encode('stored-block-check'));
    final crc = _simpleCrc32(storedPayload);
    final len = storedPayload.length;
    final nlen = (~len) & 0xFFFF;
    final storedGz = Uint8List.fromList([
      0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0xFF,
      0x01,
      len & 0xFF, (len >>> 8) & 0xFF,
      nlen & 0xFF, (nlen >>> 8) & 0xFF,
      ...storedPayload,
      crc & 0xFF, (crc >>> 8) & 0xFF, (crc >>> 16) & 0xFF, (crc >>> 24) & 0xFF,
      len & 0xFF, (len >>> 8) & 0xFF, (len >>> 16) & 0xFF, (len >>> 24) & 0xFF,
    ]);
    expect(gpacaPureGzipDecode(storedGz), storedPayload);

    final badMagic = Uint8List.fromList(storedGz)..[0] = 0x00;
    expect(() => gpacaPureGzipDecode(badMagic), throwsA(isA<FormatException>()));

    final badMethod = Uint8List.fromList(storedGz)..[2] = 0x07;
    expect(() => gpacaPureGzipDecode(badMethod), throwsA(isA<FormatException>()));

    final reservedFlag = Uint8List.fromList(storedGz)..[3] = 0x20;
    expect(() => gpacaPureGzipDecode(reservedFlag), throwsA(isA<FormatException>()));

    final badNlen = Uint8List.fromList(storedGz)..[13] ^= 0xFF;
    expect(() => gpacaPureGzipDecode(badNlen), throwsA(isA<FormatException>()));

    final badBlockType = Uint8List.fromList(storedGz)..[10] = 0x07;
    expect(() => gpacaPureGzipDecode(badBlockType), throwsA(isA<FormatException>()));

    final badIsize = Uint8List.fromList(storedGz)
      ..[storedGz.length - 4] ^= 0x01;
    expect(() => gpacaPureGzipDecode(badIsize), throwsA(isA<FormatException>()));

    final crossMemberBackRef = Uint8List.fromList([
      ...gpacaPureGzipEncode(storedPayload),
      0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0xFF,
      0x03, 0x02, 0x00, 0x00,
      0, 0, 0, 0,
      0, 0, 0, 0,
    ]);
    expect(
      () => gpacaPureGzipDecode(crossMemberBackRef),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('fora da janela'),
        ),
      ),
    );

    expect(
      () => gpacaPureGzipDecode(Uint8List(0)),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => gpacaPureGzipDecode(Uint8List.fromList([1, 2, 3, 4])),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => gpacaPureGzipDecode(storedGz, maxOutputBytes: 0),
      throwsArgumentError,
    );

    final corruptedCrc = Uint8List.fromList(storedGz);
    corruptedCrc[corruptedCrc.length - 8] ^= 0xFF;
    expect(
      () => gpacaPureGzipDecode(corruptedCrc),
      throwsA(isA<FormatException>()),
    );

    final badHcrc = _crcAndSizeGzipWithOptionalHeaders(
      storedPayload,
      includeHeaderCrc: true,
    );
    badHcrc[10] ^= 0x01;
    expect(
      () => gpacaPureGzipDecode(badHcrc),
      throwsA(isA<FormatException>()),
    );

    final bomb = Uint8List.fromList(gzip.encode(Uint8List(8192)));
    expect(
      () => gpacaPureGzipDecode(bomb, maxOutputBytes: 1024),
      throwsA(isA<FormatException>()),
    );
    expect(
      gpacaPureGzipDecode(bomb, maxOutputBytes: 8192).length,
      8192,
    );
    expect(
      () => gpacaPureGzipDecode(bomb, maxOutputBytes: 8191),
      throwsA(isA<FormatException>()),
    );
  });

  test('web stub delegates to pure gzip and handles .gpaca payloads with and without gzip', () {
    expect(gzip_stub.isGpacaGzipSupported, isTrue);

    final payload = <String, dynamic>{
      'schema': 1,
      'accounts': [
        {'id': 'acc-1', 'name': 'Conta Exemplo', 'balanceCents': 12345},
      ],
      'transactions': [
        for (var i = 0; i < 40; i++)
          {
            'id': i,
            'description': 'Mercado Exemplo $i',
            'amountCents': -1000 - i,
          },
      ],
    };

    final rawJson = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final stubCompressed = gzip_stub.gpacaGzipEncode(rawJson);
    expect(gzip_stub.gpacaGzipDecode(stubCompressed), rawJson);
    expect(Uint8List.fromList(gzip.decode(stubCompressed)), rawJson);

    final nativeCompressed = Uint8List.fromList(gzip.encode(rawJson));
    expect(gzip_stub.gpacaGzipDecode(nativeCompressed), rawJson);

    final compressedEnvelope = GpacaBackupCodec.encodeBytes(
      payload: payload,
      passphrase: 'frase-teste-portavel',
      preferGzip: true,
      allowTestIterations: true,
      iterations: 1000,
    );
    final decodedCompressed = GpacaBackupCodec.decodeBytes(
      bytes: compressedEnvelope,
      passphrase: 'frase-teste-portavel',
      allowTestIterations: true,
    );
    expect(decodedCompressed.header.compression, 'gzip');
    expect(decodedCompressed.payload['accounts'], payload['accounts']);

    final plainEnvelope = GpacaBackupCodec.encodeBytes(
      payload: payload,
      passphrase: 'frase-teste-portavel',
      preferGzip: false,
      allowTestIterations: true,
      iterations: 1000,
    );
    final decodedPlain = GpacaBackupCodec.decodeBytes(
      bytes: plainEnvelope,
      passphrase: 'frase-teste-portavel',
      allowTestIterations: true,
    );
    expect(decodedPlain.header.compression, 'none');
    expect(decodedPlain.payload['transactions'], payload['transactions']);
  });
}
