import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/rules_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeHttpTransport implements HttpTransport {
  _FakeHttpTransport(this.handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  handler;
  final List<HttpTransportRequest> requests = [];

  @override
  bool get isSupported => true;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) {
    requests.add(request);
    return handler(request);
  }
}

bool _fontsLoaded = false;

File? _findMaterialIconsFontFile() {
  final candidates = <String>[
    '/opt/homebrew/share/flutter',
    '/opt/homebrew/Caskroom/flutter',
    Platform.environment['FLUTTER_ROOT'] ?? '',
  ];
  for (final root in candidates) {
    if (root.isEmpty) continue;
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    final direct = File(
      '${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (direct.existsSync()) return direct;
  }
  return null;
}

Future<void> _loadRealFontsIfCapturing() async {
  if (_fontsLoaded) return;
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> files) async {
    final loader = FontLoader(family);
    var count = 0;
    for (final path in files) {
      final f = File(path);
      if (!f.existsSync()) continue;
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(f.readAsBytesSync())),
        ),
      );
      count++;
    }
    if (count > 0) await loader.load();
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
  if (iconFont != null) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconFont.readAsBytesSync())),
        ),
      );
    await loader.load();
  }
  _fontsLoaded = true;
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final imageWidget = element.widget as Image;
      await precacheImage(imageWidget.image, element);
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return;
    final outDir = Directory(evidenceDir);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    File('${outDir.path}/$filename').writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

AuthTokens _fakeTokens() => AuthTokens(
  accessToken: 'fake-access-token',
  refreshToken: 'fake-refresh-token',
  expiresAt: DateTime.utc(2027, 1, 1),
  sessionId: 'sess-123',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'demo@example.invalid',
    displayName: 'Demo',
  ),
);

Dataset _sampleDataset() {
  return Dataset(
    today: DateTime(2026, 12, 20),
    banks: const [Bank('b1', 'Banco Horizonte', colorValue: 0xFFA0521A)],
    accounts: const [
      Account(
        id: 'a1',
        bankId: 'b1',
        name: 'Conta Corrente',
        kind: AccountKind.checking,
        openingBalanceCents: 250000,
      ),
    ],
    transactions: [
      Transaction(
        id: 1,
        accountId: 'a1',
        date: DateTime(2026, 12, 10),
        description: 'Padaria Solar Centro',
        amountCents: -2450,
        kind: TxKind.expense,
        category: SpendingCategory.other,
        essentiality: Essentiality.essential,
      ),
      Transaction(
        id: 2,
        accountId: 'a1',
        date: DateTime(2026, 12, 15),
        description: 'Padaria Solar Centro',
        amountCents: -1990,
        kind: TxKind.expense,
        category: SpendingCategory.other,
        essentiality: Essentiality.essential,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'RulesScreen fetches backend suggestions in self-hosted mode and applies one with feedback',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/rules/suggestions') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'suggestionKey': 'padaria-solar-sugg',
                  'suggestedName': 'Padaria Solar · Alimentação',
                  'merchantNormalized': 'padaria solar centro',
                  'category': 'food',
                  'categoryLabel': 'Alimentação',
                  'essentiality': 'flexible',
                  'manualCorrectionsCount': 3,
                  'matchingTransactionsCount': 4,
                  'sampleTransactionIds': ['tx-1', 'tx-2'],
                  'explanation':
                      'Você corrigiu este estabelecimento 3 vezes para Alimentação.',
                },
              ],
            }),
          );
        }
        if (request.method == 'POST' &&
            request.uri.path == '/api/v1/rules/suggestions/apply') {
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': '019a0000-0000-7000-8000-000000000001',
              'layer': 'user',
              'priority': 100,
              'name': 'Padaria Solar · Alimentação',
              'matchCnpj': null,
              'matchMerchantNormalized': 'padaria solar centro',
              'matchPattern': null,
              'explanation':
                  'Você corrigiu este estabelecimento 3 vezes para Alimentação.',
              'category': 'food',
              'essentiality': 'flexible',
              'brand': null,
              'isActive': true,
              'createdAt': '2026-12-20T12:00:00Z',
              'matchCount': 2,
              'reclassifiedCount': 2,
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://demo.local'),
        initialTokens: _fakeTokens(),
      );
      final state = AppState(
        dataset: _sampleDataset(),
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      addTearDown(state.dispose);

      tester.view.physicalSize = const Size(420, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: RepaintBoundary(
              key: boundaryKey,
              child: const RulesScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        transport.requests.any(
          (r) =>
              r.method == 'GET' &&
              r.uri.path == '/api/v1/rules/suggestions' &&
              r.uri.queryParameters['minOccurrences'] == '2',
        ),
        isTrue,
      );
      expect(find.text('SUGESTÕES DO SERVIDOR'), findsOneWidget);
      expect(find.text('Sincronizado'), findsOneWidget);
      expect(find.text('Padaria Solar · Alimentação'), findsOneWidget);
      expect(find.text('3 correções · 4 lançamentos'), findsOneWidget);

      await _capturePng(
        tester,
        boundaryKey,
        '01_rules_server_suggestions_light.png',
      );

      await tester.tap(
        find.byKey(const Key('apply_rule_sugg_padaria-solar-sugg')),
      );
      await tester.pumpAndSettle();

      expect(
        transport.requests.any(
          (r) =>
              r.method == 'POST' &&
              r.uri.path == '/api/v1/rules/suggestions/apply',
        ),
        isTrue,
      );
      expect(
        find.text(
          'Regra "Padaria Solar · Alimentação" criada e salva no servidor.',
        ),
        findsOneWidget,
      );
      expect(find.text('Minhas regras'), findsOneWidget);
      expect(
        find.byKey(const Key('repeated_correction_rule_suggestions')),
        findsNothing,
      );

      await _capturePng(
        tester,
        boundaryKey,
        '02_rules_after_apply_light.png',
      );
    },
  );

  testWidgets(
    'RulesScreen falls back to local suggestions on server error and retries cleanly',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      var failGet = true;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/rules/suggestions') {
          if (failGet) {
            return HttpTransportResponse(
              statusCode: 503,
              body: jsonEncode({
                'detail': 'Serviço de regras temporariamente indisponível.',
              }),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'suggestionKey': 'padaria-recovered',
                  'suggestedName': 'Padaria Solar · Recuperada',
                  'merchantNormalized': 'padaria solar centro',
                  'category': 'food',
                  'categoryLabel': 'Alimentação',
                  'essentiality': 'flexible',
                  'manualCorrectionsCount': 2,
                  'matchingTransactionsCount': 2,
                  'sampleTransactionIds': ['tx-1'],
                  'explanation': 'Sugestão recuperada do servidor.',
                },
              ],
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://demo.local'),
      );
      final state = AppState(
        dataset: _sampleDataset(),
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      state.adjustTransaction(
        txId: 1,
        changeCategory: true,
        category: SpendingCategory.food,
      );
      state.adjustTransaction(
        txId: 2,
        changeCategory: true,
        category: SpendingCategory.food,
      );
      client.setTokens(_fakeTokens());
      addTearDown(state.dispose);

      tester.view.physicalSize = const Size(420, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: RepaintBoundary(
              key: boundaryKey,
              child: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(2.0),
                ),
                child: const RulesScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('rule_suggestions_fallback_banner')),
        findsOneWidget,
      );
      expect(find.text('Local'), findsOneWidget);
      expect(
        find.byKey(const Key('repeated_correction_rule_suggestions')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await _capturePng(
        tester,
        boundaryKey,
        '03_rules_fallback_local_2x.png',
      );

      failGet = false;
      await tester.tap(find.byKey(const Key('retry_rule_suggestions')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('rule_suggestions_fallback_banner')),
        findsNothing,
      );
      expect(find.text('Sincronizado'), findsOneWidget);
      expect(find.text('Padaria Solar · Recuperada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RulesScreen restores suggestion and shows clear error if server apply fails',
    (tester) async {
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/rules/suggestions') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'suggestionKey': 'cafe-central',
                  'suggestedName': 'Café Central',
                  'merchantNormalized': 'cafe central',
                  'category': 'food',
                  'essentiality': 'flexible',
                  'manualCorrectionsCount': 2,
                  'matchingTransactionsCount': 2,
                  'sampleTransactionIds': [],
                  'explanation': 'Duas correções semelhantes.',
                },
              ],
            }),
          );
        }
        if (request.method == 'POST' &&
            request.uri.path == '/api/v1/rules/suggestions/apply') {
          return HttpTransportResponse(
            statusCode: 500,
            body: jsonEncode({'detail': 'Banco indisponível.'}),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://demo.local'),
        initialTokens: _fakeTokens(),
      );
      final state = AppState(
        dataset: _sampleDataset(),
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const RulesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('apply_rule_sugg_cafe-central')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Falha ao salvar "Café Central" no servidor: Banco indisponível.',
        ),
        findsOneWidget,
      );
      expect(find.text('Café Central'), findsOneWidget);
      expect(state.rules, isEmpty);
    },
  );

  testWidgets(
    'RulesScreen respects empty server list, supports dismiss and refresh',
    (tester) async {
      var callCount = 0;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/rules/suggestions') {
          callCount++;
          if (callCount == 1) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({'items': []}),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'suggestionKey': 'mercado-verde',
                  'suggestedName': 'Mercado Verde',
                  'merchantNormalized': 'mercado verde',
                  'category': 'food',
                  'essentiality': 'essential',
                  'manualCorrectionsCount': 1,
                  'matchingTransactionsCount': 1,
                  'sampleTransactionIds': [],
                  'explanation': 'Sugestão única.',
                },
              ],
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://demo.local'),
      );
      final state = AppState(
        dataset: _sampleDataset(),
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      state.adjustTransaction(
        txId: 1,
        changeCategory: true,
        category: SpendingCategory.food,
      );
      state.adjustTransaction(
        txId: 2,
        changeCategory: true,
        category: SpendingCategory.food,
      );
      client.setTokens(_fakeTokens());
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const RulesScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('repeated_correction_rule_suggestions')),
        findsNothing,
      );
      expect(find.text('Nenhuma regra personalizada ainda'), findsOneWidget);

      await tester.tap(find.byKey(const Key('refresh_rule_suggestions')));
      await tester.pumpAndSettle();

      expect(find.text('Mercado Verde'), findsOneWidget);
      expect(find.text('1 correção · 1 lançamento'), findsOneWidget);

      await tester.tap(find.byKey(const Key('dismiss_rule_sugg_mercado-verde')));
      await tester.pumpAndSettle();

      expect(find.text('Mercado Verde'), findsNothing);
    },
  );
}
