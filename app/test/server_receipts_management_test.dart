import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/api/receipt_binary_transport.dart';
import 'package:granapaca/api/reports_receipts_client.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/file_transfer_helper.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

bool _fontsLoadedForEvidence = false;

File? _findMaterialIconsFontFile() {
  final candidates = <Directory>[];
  final envRoot = Platform.environment['FLUTTER_ROOT']?.trim();
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(Directory(envRoot));
  }
  var cursor = File(Platform.resolvedExecutable).parent;
  for (var depth = 0; depth < 8; depth++) {
    candidates.add(cursor);
    final parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }
  const relDirs = [
    'bin/cache/artifacts/material_fonts',
    'cache/artifacts/material_fonts',
  ];
  for (final base in candidates) {
    for (final rel in relDirs) {
      final dir = Directory('${base.path}${Platform.pathSeparator}$rel');
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync()) {
        if (entity is File &&
            entity.uri.pathSegments.last.toLowerCase() ==
                'materialicons-regular.otf') {
          return entity;
        }
      }
    }
  }
  return null;
}

Future<void> _ensureRealFontsLoadedForEvidence() async {
  if (_fontsLoadedForEvidence) return;
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> relativeAssets) async {
    final loader = FontLoader(family);
    var added = 0;
    for (final rel in relativeAssets) {
      final file = File(rel);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(bytes)),
        ),
      );
      added++;
    }
    if (added > 0) await loader.load();
  }

  await loadFamily('Outfit', const [
    'assets/fonts/Outfit-Medium.ttf',
    'assets/fonts/Outfit-SemiBold.ttf',
    'assets/fonts/Outfit-Bold.ttf',
    'assets/fonts/Outfit-ExtraBold.ttf',
  ]);
  await loadFamily('Nunito Sans', const [
    'assets/fonts/NunitoSans-Regular.ttf',
    'assets/fonts/NunitoSans-Medium.ttf',
    'assets/fonts/NunitoSans-SemiBold.ttf',
    'assets/fonts/NunitoSans-Bold.ttf',
  ]);

  final iconFont = _findMaterialIconsFontFile();
  if (iconFont != null && iconFont.existsSync()) {
    final iconBytes = iconFont.readAsBytesSync();
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconBytes)),
        ),
      );
    await iconLoader.load();
  }

  _fontsLoadedForEvidence = true;
}

Future<void> _captureEvidenceIfRequested(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    final outDir = Directory(evidenceDir);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
  });
}

AuthTokens _fakeTokens(String access, String refresh) => AuthTokens(
  accessToken: access,
  refreshToken: refresh,
  expiresAt: DateTime.utc(2030, 1, 1),
  sessionId: 'sess-1',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'demo@example.invalid',
    displayName: 'Pessoa Teste',
  ),
);

class _FakeHttpTransport extends HttpTransport {
  final List<HttpTransportRequest> requests = [];
  final List<HttpTransportResponse> queue = [];

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) async {
    requests.add(request);
    if (request.uri.path.startsWith('/api/v1/receipts') &&
        request.uri.path != '/api/v1/receipts/consent') {
      return queue.removeAt(0);
    }
    return const HttpTransportResponse(statusCode: 200, body: '{}');
  }
}

class _FakeBinaryTransport extends ReceiptBinaryTransport {
  final List<Uri> uris = [];
  final List<BinaryHttpResponse> queue = [];

  @override
  Future<BinaryHttpResponse> getBytes({
    required Uri uri,
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 25),
    int maxBytes = 12 * 1024 * 1024,
  }) async {
    uris.add(uri);
    return queue.removeAt(0);
  }
}

class _FakeFileTransferDriver extends FileTransferDriver {
  final List<({String fileName, Uint8List bytes, String mimeType})> saved = [];
  PickedFilePayload? nextPick;

  @override
  bool get supportsNativeSave => true;

  @override
  bool get supportsNativePick => true;

  @override
  Future<FileSaveResult> saveBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    saved.add((fileName: fileName, bytes: bytes, mimeType: mimeType));
    return FileSaveResult(
      fileName: fileName,
      savedPath: '/tmp/fake/$fileName',
    );
  }

  @override
  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async => nextPick;
}

Map<String, dynamic> _sampleReceiptJson({
  String id = 'rcpt-1',
  String? transactionId = 'tx-uuid-1',
  bool withItems = true,
}) => {
  'id': id,
  'transactionId': transactionId,
  'fileName': 'nota-mercado.pdf',
  'contentType': 'application/pdf',
  'fileSizeBytes': 2048,
  'hasStoredFile': true,
  'issuerName': 'Mercado Exemplo Ficticio',
  'issuedOn': '2026-03-27',
  'totalCents': 4900,
  'createdAt': '2026-03-27T13:15:00Z',
  'items': withItems
      ? [
          {
            'id': 'item-1',
            'itemIndex': 1,
            'description': 'Arroz Integral 5kg',
            'quantity': 1,
            'unitPriceCents': 2890,
            'totalCents': 2890,
            'suggestedCategory': 'mercado',
          },
          {
            'id': 'item-2',
            'itemIndex': 2,
            'description': 'Detergente Neutro',
            'quantity': 1,
            'unitPriceCents': 2010,
            'totalCents': 2010,
            'suggestedCategory': 'casa',
          },
        ]
      : const [],
};

void main() {
  group('ReportsReceiptsClient receipts CRUD & binary download', () {
    test('lists, uploads, downloads binary, applies splits, and deletes receipts', () async {
      final transport = _FakeHttpTransport();
      final binary = _FakeBinaryTransport();
      final client = ReportsReceiptsClient(
        transport: transport,
        binaryTransport: binary,
        baseUrlProvider: () => Uri.parse('https://financas.local'),
        tokensProvider: () => _fakeTokens('tok-1', 'ref-1'),
        refreshHandler: (_) async => _fakeTokens('tok-2', 'ref-2'),
        onTokensChanged: (_) {},
      );

      transport.queue.add(
        HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({'items': [_sampleReceiptJson()]}),
        ),
      );
      final list = await client.listReceipts(transactionId: 'tx-uuid-1');
      expect(list, hasLength(1));
      expect(list.single.items, hasLength(2));
      expect(
        transport.requests.last.uri.toString(),
        equals('https://financas.local/api/v1/receipts?transactionId=tx-uuid-1'),
      );

      final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.7 sample'));
      transport.queue.add(
        HttpTransportResponse(
          statusCode: 201,
          body: jsonEncode(_sampleReceiptJson(id: 'rcpt-2', withItems: false)),
        ),
      );
      final uploaded = await client.uploadReceipt(
        fileName: '../../nota.pdf',
        contentType: 'application/pdf',
        bytes: pdfBytes,
        transactionId: 'tx-uuid-1',
      );
      expect(uploaded.id, equals('rcpt-2'));
      final sentBody = jsonDecode(transport.requests.last.body!) as Map<String, dynamic>;
      expect(sentBody['fileName'], equals('nota.pdf'));
      expect(sentBody['contentBase64'], equals(base64Encode(pdfBytes)));

      final pngBytes = Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      binary.queue.add(
        BinaryHttpResponse(
          statusCode: 200,
          headers: const {
            'content-type': 'image/png',
            'content-disposition': "attachment; filename*=UTF-8''comprovante%20teste.png",
          },
          bytes: pngBytes,
        ),
      );
      final downloaded = await client.downloadReceipt('rcpt-2');
      expect(downloaded.fileName, equals('comprovante teste.png'));
      expect(downloaded.contentType, equals('image/png'));
      expect(downloaded.bytes, equals(pngBytes));

      transport.queue.add(
        HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'receiptId': 'rcpt-1',
            'transactionId': 'tx-uuid-1',
            'splitsApplied': 2,
            'totalCents': -4900,
            'splits': [
              {'description': 'Arroz Integral 5kg', 'amountCents': -2890, 'category': 'mercado', 'essentiality': 'essencial'},
              {'description': 'Detergente Neutro', 'amountCents': -2010, 'category': 'casa', 'essentiality': 'essencial'},
            ],
          }),
        ),
      );
      final applied = await client.applyReceiptSplits('rcpt-1', transactionId: 'tx-uuid-1');
      expect(applied.splitsApplied, equals(2));
      expect(applied.totalCents, equals(-4900));

      transport.queue.add(const HttpTransportResponse(statusCode: 204, body: ''));
      await client.deleteReceipt('rcpt-2');
      expect(transport.requests.last.method, equals('DELETE'));
      expect(transport.requests.last.uri.path, equals('/api/v1/receipts/rcpt-2'));
    });

    test('validates path segments, disallowed MIME, empty upload, and binary 404/401', () async {
      final transport = _FakeHttpTransport();
      final binary = _FakeBinaryTransport();
      var tokens = _fakeTokens('old-tok', 'ref-1');
      final client = ReportsReceiptsClient(
        transport: transport,
        binaryTransport: binary,
        baseUrlProvider: () => Uri.parse('https://financas.local'),
        tokensProvider: () => tokens,
        refreshHandler: (_) async {
          tokens = _fakeTokens('new-tok', 'ref-2');
          return tokens;
        },
        onTokensChanged: (next) {
          if (next != null) tokens = next;
        },
      );

      await expectLater(
        () => client.deleteReceipt('../evil'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'invalid_path_segment')),
      );
      await expectLater(
        () => client.uploadReceipt(
          fileName: 'script.sh',
          contentType: 'application/x-sh',
          bytes: Uint8List.fromList(utf8.encode('echo hi')),
        ),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'invalid_receipt_type')),
      );
      await expectLater(
        () => client.uploadReceipt(
          fileName: 'vazio.pdf',
          contentType: 'application/pdf',
          bytes: Uint8List(0),
        ),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'empty_receipt')),
      );

      binary.queue.addAll([
        BinaryHttpResponse(statusCode: 401, bytes: Uint8List(0)),
        BinaryHttpResponse(
          statusCode: 200,
          headers: const {'content-type': 'application/pdf'},
          bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 ok')),
        ),
      ]);
      final file = await client.downloadReceipt('rcpt-ok', fallbackFileName: 'ok.pdf');
      expect(file.fileName, equals('ok.pdf'));
      expect(binary.uris, hasLength(2));

      binary.queue.add(
        BinaryHttpResponse(
          statusCode: 200,
          headers: const {
            'content-type': 'text/html; charset=utf-8',
            'content-disposition':
                'attachment; otherfilename="bad.txt"; filename=""',
          },
          bytes: Uint8List.fromList(utf8.encode('<html></html>')),
        ),
      );
      final sanitized = await client.downloadReceipt(
        'rcpt-safe',
        fallbackFileName: 'safe.pdf',
      );
      expect(sanitized.fileName, equals('safe.pdf'));
      expect(sanitized.contentType, equals('application/octet-stream'));

      binary.queue.add(
        BinaryHttpResponse(
          statusCode: 200,
          headers: const {
            'content-type': 'image/png',
            'content-disposition':
                "attachment; FILENAME*=utf-8''nota%20fiscal.png",
          },
          bytes: Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47]),
        ),
      );
      final rfc5987 = await client.downloadReceipt('rcpt-rfc');
      expect(rfc5987.fileName, equals('nota fiscal.png'));

      binary.queue.add(
        BinaryHttpResponse(
          statusCode: 404,
          bytes: Uint8List.fromList(utf8.encode('{"title":"Nao encontrado"}')),
        ),
      );
      await expectLater(
        () => client.downloadReceipt('rcpt-missing'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 404)),
      );

      await expectLater(
        () => client.uploadReceipt(
          fileName: 'nota.pdf',
          contentType: 'text/html',
          bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 fake')),
        ),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'invalid_receipt_type'),
        ),
      );
    });
  });

  group('Issue #133 — ReceiptsExportScreen server receipts UI', () {
    late _FakeFileTransferDriver fakeDriver;

    setUp(() {
      fakeDriver = _FakeFileTransferDriver();
      debugSetFileTransferDriver(fakeDriver);
    });

    tearDown(() {
      debugSetFileTransferDriver(null);
    });

    testWidgets(
      'lists, uploads, downloads, applies splits, and deletes receipts with confirmation in server mode',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final transport = _FakeHttpTransport();
        final binary = _FakeBinaryTransport();
        final apiClient = GranaPaCaApiClient(
          transport: transport,
          baseUrl: Uri.parse('https://financas.local'),
          initialTokens: _fakeTokens('srv-tok', 'srv-ref'),
        );
        final reportsClient = ReportsReceiptsClient.fromApiClient(
          apiClient,
          transport: transport,
          binaryTransport: binary,
        );
        final state = AppState(
          apiClient: apiClient,
          preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.server,
          initialServerUrl: 'https://financas.local',
        );
        addTearDown(state.dispose);

        transport.queue.add(
          HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'items': [_sampleReceiptJson()]}),
          ),
        );

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(),
                home: ReceiptsExportScreen(reportsReceiptsClient: reportsClient),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final section = find.byKey(const Key('server_receipts_section'));
        await tester.scrollUntilVisible(
          section,
          260,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(section);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('receipt_item_rcpt-1')), findsOneWidget);
        expect(find.text('Mercado Exemplo Ficticio'), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_server_receipts_light.png',
        );

        final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.7 test'));
        binary.queue.add(
          BinaryHttpResponse(
            statusCode: 200,
            headers: const {'content-type': 'application/pdf'},
            bytes: pdfBytes,
          ),
        );
        await tester.tap(find.byKey(const Key('receipt_download_rcpt-1')));
        await tester.pumpAndSettle();
        expect(fakeDriver.saved, hasLength(1));
        expect(fakeDriver.saved.single.fileName, equals('nota-mercado.pdf'));

        fakeDriver.nextPick = PickedFilePayload(
          fileName: 'novo-recibo.pdf',
          bytes: pdfBytes,
          mimeType: 'application/pdf',
        );
        transport.queue.add(
          HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode(_sampleReceiptJson(id: 'rcpt-new', withItems: false)),
          ),
        );
        final uploadBtn = find.byKey(const Key('receipts_upload_button'));
        await tester.ensureVisible(uploadBtn);
        await tester.pumpAndSettle();
        await tester.tap(uploadBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('receipt_item_rcpt-new')), findsOneWidget);

        transport.queue.add(
          HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'receiptId': 'rcpt-1',
              'transactionId': 'tx-uuid-1',
              'splitsApplied': 2,
              'totalCents': -4900,
              'splits': const [],
            }),
          ),
        );
        final splitBtn = find.byKey(const Key('receipt_apply_splits_rcpt-1'));
        await tester.scrollUntilVisible(
          splitBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(splitBtn);
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(tester.element(splitBtn)).clearSnackBars();
        await tester.pumpAndSettle();
        await tester.tap(splitBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('2 item(ns) aplicados'), findsOneWidget);

        final deleteBtn = find.byKey(const Key('receipt_delete_rcpt-new'));
        await tester.scrollUntilVisible(
          deleteBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        transport.queue.add(
          const HttpTransportResponse(statusCode: 204, body: ''),
        );
        await tester.tap(find.byKey(const Key('confirm_delete_receipt_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('receipt_item_rcpt-new')), findsNothing);

        transport.queue.add(
          HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'items': [_sampleReceiptJson()]}),
          ),
        );
        final dark2xKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: dark2xKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaDarkTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2.0),
                  ),
                  child: child!,
                ),
                home: ReceiptsExportScreen(reportsReceiptsClient: reportsClient),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('receipt_item_rcpt-1')),
          260,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await _captureEvidenceIfRequested(
          tester,
          dark2xKey,
          '02_server_receipts_dark_2x.png',
        );

        state.toggleHideValues();
        await tester.pumpAndSettle();
        expect(find.text(r'R$ 49,00'), findsNothing);
      },
    );

    testWidgets('hides server receipts card in local device mode', (tester) async {
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
      );
      addTearDown(state.dispose);
      await state.startLocalDeviceMode(
        initialBankName: 'Banco Horizonte',
        initialAccountName: 'Conta Principal',
        openingBalanceCents: 100000,
      );
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const ReceiptsExportScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server_receipts_section')), findsNothing);
    });
  });
}
