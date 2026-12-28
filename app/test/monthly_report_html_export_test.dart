import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/api/reports_receipts_client.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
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
  await loadFamily('monospace', const [
    'assets/fonts/NunitoSans-Regular.ttf',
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

class _QueueHttpTransport extends HttpTransport {
  final List<HttpTransportRequest> requests = [];
  final List<HttpTransportResponse> queue = [];

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) async {
    requests.add(request);
    if (request.uri.path == '/api/v1/receipts' && request.method == 'GET') {
      return const HttpTransportResponse(
        statusCode: 200,
        body: '{"items":[]}',
      );
    }
    if (queue.isEmpty) {
      throw StateError('No stubbed response for ${request.method} ${request.uri}');
    }
    return queue.removeAt(0);
  }
}

class _FakeFileTransferDriver extends FileTransferDriver {
  final List<({String fileName, Uint8List bytes, String mimeType})> saved = [];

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
  }) async => null;
}

Future<AppState> _buildLocalState({ThemeMode themeMode = ThemeMode.light}) async {
  final state = AppState(
    preferencesStore: InMemoryPreferencesStore(themeMode: themeMode),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
  );
  await state.startLocalDeviceMode(
    initialBankName: 'Banco Horizonte',
    initialAccountName: 'Conta Principal',
    openingBalanceCents: 150000,
  );
  return state;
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

void main() {
  group('ReportsReceiptsClient.exportMonthlyReportHtml', () {
    test('requests /api/v1/export/report.html with month and Accept header, rotating tokens on 401', () async {
      final transport = _QueueHttpTransport();
      var tokens = _fakeTokens('expired-token', 'refresh-1');
      var refreshed = false;

      final client = ReportsReceiptsClient(
        transport: transport,
        baseUrlProvider: () => Uri.parse('https://financas.local'),
        tokensProvider: () => tokens,
        refreshHandler: (refreshToken) async {
          expect(refreshToken, equals('refresh-1'));
          refreshed = true;
          tokens = _fakeTokens('fresh-token', 'refresh-2');
          return tokens;
        },
        onTokensChanged: (next) {
          if (next != null) tokens = next;
        },
      );

      transport.queue.addAll(const [
        HttpTransportResponse(statusCode: 401, body: '{}'),
        HttpTransportResponse(
          statusCode: 200,
          headers: {'content-type': 'text/html; charset=utf-8'},
          body: '<!DOCTYPE html><html><body>Relatorio Marco</body></html>',
        ),
      ]);

      final html = await client.exportMonthlyReportHtml(month: '2026-03');
      expect(html, contains('Relatorio Marco'));
      expect(refreshed, isTrue);
      expect(transport.requests, hasLength(2));
      expect(
        transport.requests.last.uri.toString(),
        equals('https://financas.local/api/v1/export/report.html?month=2026-03'),
      );
      expect(
        transport.requests.last.headers['Accept'],
        contains('text/html'),
      );
      expect(
        transport.requests.last.headers['Authorization'],
        equals('Bearer fresh-token'),
      );
    });

    test('rejects invalid month client-side and surfaces ProblemDetails error', () async {
      final transport = _QueueHttpTransport();
      final client = ReportsReceiptsClient(
        transport: transport,
        baseUrlProvider: () => Uri.parse('https://financas.local'),
        tokensProvider: () => _fakeTokens('token-ok', 'refresh-ok'),
        refreshHandler: (_) async => throw UnimplementedError(),
        onTokensChanged: (_) {},
      );

      await expectLater(
        () => client.exportMonthlyReportHtml(month: '2026-13'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'invalid_report_query'),
        ),
      );
      expect(transport.requests, isEmpty);

      transport.queue.add(
        HttpTransportResponse(
          statusCode: 400,
          body: jsonEncode({
            'title': 'Erro ao gerar relatório mensal',
            'detail': 'Mês inválido no servidor.',
            'code': 'invalid_report_query',
          }),
        ),
      );

      await expectLater(
        () => client.exportMonthlyReportHtml(month: '2026-02'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'invalid_report_query')
              .having((e) => e.message, 'message', 'Mês inválido no servidor.'),
        ),
      );

      transport.queue.add(
        const HttpTransportResponse(
          statusCode: 200,
          body: '<!DOCTYPE html><html><body>Mes atual</body></html>',
        ),
      );
      await client.exportMonthlyReportHtml();
      expect(
        transport.requests.last.uri.queryParameters,
        isEmpty,
      );
    });
  });

  group('Issue #134 — ReceiptsExportScreen monthly HTML report', () {
    late _FakeFileTransferDriver fakeDriver;

    setUp(() {
      fakeDriver = _FakeFileTransferDriver();
      debugSetFileTransferDriver(fakeDriver);
    });

    tearDown(() {
      debugSetFileTransferDriver(null);
    });

    testWidgets(
      'generates escaped local HTML report, switches month, downloads .html, and fits 390x844 @ 2.0x',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = await _buildLocalState(themeMode: ThemeMode.light);
        addTearDown(state.dispose);
        await state.addCashTransaction(
          description: 'Loja <script>alert(1)</script>',
          amountCents: 4500,
          date: state.selectedMonth,
          category: SpendingCategory.food,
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
                home: const ReceiptsExportScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final monthlyBtn = find.byKey(const Key('export_monthly_html_button'));
        await tester.scrollUntilVisible(
          monthlyBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(monthlyBtn);
        await tester.pumpAndSettle();
        await tester.tap(monthlyBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final previewText = tester.widget<SelectableText>(
          find.byKey(const Key('export_preview_text')),
        );
        expect(previewText.data, contains('<!DOCTYPE html>'));
        expect(previewText.data, contains('&lt;script&gt;alert(1)&lt;/script&gt;'));
        expect(previewText.data, isNot(contains('<script>')));

        final downloadBtn = find.byKey(const Key('export_download_button'));
        await tester.scrollUntilVisible(
          downloadBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(downloadBtn);
        await tester.pumpAndSettle();
        await tester.tap(downloadBtn);
        await tester.pumpAndSettle();
        expect(fakeDriver.saved, hasLength(1));
        expect(
          fakeDriver.saved.single.fileName,
          equals(
            'granapaca-relatorio-${ReportsReceiptsClient.formatMonthParam(state.selectedMonth)}.html',
          ),
        );
        expect(
          fakeDriver.saved.single.mimeType,
          equals('text/html; charset=utf-8'),
        );

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_monthly_html_report_light.png',
        );

        final prevMonthBtn = find.byKey(const Key('export_report_prev_month'));
        await tester.scrollUntilVisible(
          prevMonthBtn,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(prevMonthBtn);
        await tester.pumpAndSettle();
        final expectedPrevLabel = formatMonthYear(
          DateTime(state.selectedMonth.year, state.selectedMonth.month - 1),
        );
        await tester.tap(prevMonthBtn);
        await tester.pumpAndSettle();
        final monthLabelText = tester.widget<Text>(
          find.byKey(const Key('export_report_month_label')),
        );
        expect(monthLabelText.data, equals(expectedPrevLabel));

        final scale2xKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: scale2xKey,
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
                home: const ReceiptsExportScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final monthlyBtn2x = find.byKey(const Key('export_monthly_html_button'));
        await tester.scrollUntilVisible(
          monthlyBtn2x,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(monthlyBtn2x);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final prevSize = tester.getSize(
          find.byKey(const Key('export_report_prev_month')),
        );
        final nextSize = tester.getSize(
          find.byKey(const Key('export_report_next_month')),
        );
        expect(prevSize.width, greaterThanOrEqualTo(GranaSpacing.alvoDeToque));
        expect(prevSize.height, greaterThanOrEqualTo(GranaSpacing.alvoDeToque));
        expect(nextSize.width, greaterThanOrEqualTo(GranaSpacing.alvoDeToque));
        expect(nextSize.height, greaterThanOrEqualTo(GranaSpacing.alvoDeToque));

        await tester.tap(monthlyBtn2x);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('export_preview_text')), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          scale2xKey,
          '02_monthly_html_report_dark_2x.png',
        );

        state.toggleHideValues();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('export_preview_hidden_notice')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('export_preview_text')), findsNothing);
      },
    );

    testWidgets('uses server endpoint in authenticated self-hosted mode and shows errors', (tester) async {
      final transport = _QueueHttpTransport();
      final apiClient = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://financas.local'),
        initialTokens: _fakeTokens('srv-token', 'srv-refresh'),
      );
      final reportsClient = ReportsReceiptsClient.fromApiClient(
        apiClient,
        transport: transport,
      );
      final state = AppState(
        apiClient: apiClient,
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.server,
        initialServerUrl: 'https://financas.local',
      );
      addTearDown(state.dispose);

      transport.queue.addAll([
        const HttpTransportResponse(
          statusCode: 200,
          headers: {'content-type': 'text/html; charset=utf-8'},
          body: '<!DOCTYPE html><html><body>Relatório do Servidor</body></html>',
        ),
        HttpTransportResponse(
          statusCode: 400,
          body: jsonEncode({
            'detail': 'Mês inválido na instância.',
            'code': 'invalid_report_query',
          }),
        ),
      ]);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: ReceiptsExportScreen(reportsReceiptsClient: reportsClient),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const Key('export_monthly_html_button'));
      await tester.scrollUntilVisible(
        btn,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();

      expect(
        transport.requests.where((r) => r.uri.path == '/api/v1/export/report.html'),
        hasLength(1),
      );
      expect(find.textContaining('Relatório do Servidor'), findsOneWidget);

      await tester.tap(btn);
      await tester.pumpAndSettle();
      expect(find.text('Mês inválido na instância.'), findsOneWidget);
    });
  });
}
