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
    final direct = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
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
  sessionId: 'sess-prof',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'demo@example.invalid',
    displayName: 'Demo',
  ),
);

Dataset _sampleDataset() => Dataset(
  today: DateTime(2026, 12, 20),
  banks: const [Bank('b1', 'Banco Horizonte', colorValue: 0xFFA0521A)],
  accounts: const [],
  transactions: const [],
);

Map<String, dynamic> _sampleCatalogJson() => {
  'occupations': [
    {
      'id': 'desenvolvedor',
      'kind': 'occupation',
      'label': 'Desenvolvedor',
      'description': 'Rotina remota com internet e ferramentas digitais.',
      'rules': [],
    },
    {
      'id': 'estudante',
      'kind': 'occupation',
      'label': 'Estudante',
      'description': 'Livros, cursos e material acadêmico.',
      'rules': [],
    },
  ],
  'homeTraits': [
    {
      'id': 'casa-pets',
      'kind': 'home_trait',
      'label': 'Tenho pets',
      'description': 'Ração, veterinário e pet shop.',
      'rules': [],
    },
  ],
  'transportModes': [
    {
      'id': 'transporte-publico',
      'kind': 'transport_mode',
      'label': 'Transporte público',
      'description': 'Ônibus, metrô e bilhete único.',
      'rules': [],
    },
  ],
  'currentSelection': {
    'occupations': ['desenvolvedor'],
    'homeTraits': [],
    'transportModes': [],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GranaPaCaApiClient parses profile catalog and preview contracts', () async {
    final transport = _FakeHttpTransport((request) async {
      if (request.method == 'GET' &&
          request.uri.path == '/api/v1/profiles/catalog') {
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode(_sampleCatalogJson()),
        );
      }
      if (request.method == 'POST' &&
          request.uri.path == '/api/v1/profiles/preview') {
        final decoded = jsonDecode(request.body!) as Map<String, dynamic>;
        expect(decoded['occupations'], ['desenvolvedor', 'estudante']);
        expect(decoded['homeTraits'], ['casa-pets']);
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'rules': [
              {
                'templateId': 'tpl-dev-net',
                'sourceType': 'occupation',
                'sourceId': 'desenvolvedor',
                'name': 'Internet residencial · Trabalho',
                'explanation': 'Ferramenta essencial para trabalho remoto.',
                'matchPattern': 'fibra|internet',
                'category': 'services',
                'essentiality': 'essential',
                'brand': null,
                'priority': 200,
              },
              {
                'templateId': 'tpl-pet',
                'sourceType': 'home_trait',
                'sourceId': 'casa-pets',
                'name': 'Pet shop · Cuidados',
                'explanation': 'Alimentação e saúde dos animais.',
                'matchPattern': 'pet|racao',
                'category': 'other',
                'essentiality': 'important',
                'brand': null,
                'priority': 210,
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
      initialTokens: _fakeTokens(),
    );

    final catalog = await client.fetchProfileCatalog();
    expect(catalog.occupations.length, 2);
    expect(catalog.currentSelection.occupations, ['desenvolvedor']);

    final preview = await client.previewProfileRules(
      occupations: const ['desenvolvedor', 'estudante'],
      homeTraits: const ['casa-pets'],
      transportModes: const [],
    );
    expect(preview.length, 2);
    expect(preview.first.templateId, 'tpl-dev-net');
    expect(preview.last.templateId, 'tpl-pet');
  });

  testWidgets(
    'RulesScreen opens profile catalog, previews rules, invalidates on selection change, and applies accepted rules',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      List<String>? savedAcceptedIds;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/rules/suggestions') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'items': []}),
          );
        }
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/profiles/catalog') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode(_sampleCatalogJson()),
          );
        }
        if (request.method == 'POST' &&
            request.uri.path == '/api/v1/profiles/preview') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'rules': [
                {
                  'templateId': 'tpl-dev-net',
                  'sourceType': 'occupation',
                  'sourceId': 'desenvolvedor',
                  'name': 'Internet residencial · Trabalho',
                  'explanation': 'Ferramenta essencial para trabalho remoto.',
                  'matchPattern': 'fibra|internet',
                  'category': 'services',
                  'essentiality': 'essential',
                  'priority': 200,
                },
                {
                  'templateId': 'tpl-pet',
                  'sourceType': 'home_trait',
                  'sourceId': 'casa-pets',
                  'name': 'Pet shop · Cuidados',
                  'explanation': 'Alimentação e saúde dos animais.',
                  'matchPattern': 'pet|racao',
                  'category': 'other',
                  'essentiality': 'important',
                  'priority': 210,
                },
              ],
            }),
          );
        }
        if (request.method == 'PUT' && request.uri.path == '/api/v1/profiles') {
          final body = jsonDecode(request.body!) as Map<String, dynamic>;
          savedAcceptedIds = (body['acceptedRuleIds'] as List<dynamic>)
              .map((e) => e.toString())
              .toList(growable: false);
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'savedRuleCount': 1,
              'reclassifiedCount': 2,
              'savedRules': [
                {
                  'id': 'rule-prof-1',
                  'layer': 'profile',
                  'name': 'Internet residencial · Trabalho',
                  'explanation': 'Ferramenta essencial para trabalho remoto.',
                  'matchPattern': 'fibra|internet',
                  'category': 'services',
                  'essentiality': 'essential',
                  'isActive': true,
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
        initialTokens: _fakeTokens(),
      );
      final state = AppState(
        dataset: _sampleDataset(),
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      addTearDown(state.dispose);

      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const RulesScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_profiles_catalog')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_chip_desenvolvedor')), findsOneWidget);
      await _capturePng(tester, boundaryKey, '01_profiles_catalog_light.png');

      await tester.tap(find.byKey(const Key('profile_chip_casa-pets')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('preview_profile_rules_button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_preview_summary')), findsOneWidget);

      await tester.tap(find.byKey(const Key('profile_chip_estudante')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('profile_preview_summary')), findsNothing);
      expect(
        find.byKey(const Key('apply_profile_selection_button')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const Key('preview_profile_rules_button')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('profile_preview_summary')), findsOneWidget);
      expect(
        find.text(
          '2 de 2 regras selecionadas para substituir as regras do perfil atual.',
        ),
        findsOneWidget,
      );
      await _capturePng(tester, boundaryKey, '02_profiles_preview_light.png');

      await tester.tap(find.byKey(const Key('preview_rule_tpl-pet')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '1 de 2 regras selecionadas para substituir as regras do perfil atual.',
        ),
        findsOneWidget,
      );

      final applyBtn = find.byKey(const Key('apply_profile_selection_button'));
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(applyBtn);
      await tester.pumpAndSettle();
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      expect(savedAcceptedIds, ['tpl-dev-net']);
      expect(
        find.text(
          'Perfil salvo no servidor (1 regra). Sincronize para editar as novas regras.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('pending_profile_rules_heading')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('rule_switch_rule-prof-1')), findsNothing);
      await _capturePng(tester, boundaryKey, '03_rules_after_profile_apply.png');

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Profiles sheet shows retry state on catalog error and renders cleanly at 2.0x scale',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      var failCatalog = true;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/rules/suggestions') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'items': []}),
          );
        }
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/profiles/catalog') {
          if (failCatalog) {
            return HttpTransportResponse(
              statusCode: 503,
              body: jsonEncode({'detail': 'Catálogo temporariamente offline.'}),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode(_sampleCatalogJson()),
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

      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: const RulesScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_profiles_catalog')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('retry_profiles_catalog')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capturePng(
        tester,
        boundaryKey,
        '04_profiles_catalog_retry_2x.png',
      );

      failCatalog = false;
      await tester.tap(find.byKey(const Key('retry_profiles_catalog')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('profile_chip_desenvolvedor')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
