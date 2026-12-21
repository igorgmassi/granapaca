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
import 'package:granapaca/screens/tags_management_screen.dart';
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
  sessionId: 'sess-tags',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'demo@example.invalid',
    displayName: 'Demo',
  ),
);

Dataset _emptyDataset() => Dataset(
  today: DateTime(2026, 12, 20),
  banks: const [Bank('b1', 'Banco Horizonte', colorValue: 0xFFA0521A)],
  accounts: const [],
  transactions: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GranaPaCaApiClient supports GET, POST and DELETE /api/v1/tags', () async {
    final transport = _FakeHttpTransport((request) async {
      if (request.method == 'GET' && request.uri.path == '/api/v1/tags') {
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'items': [
              {
                'id': 'tag-1',
                'name': 'Viagem',
                'color': '#0c5e43',
                'transactionCount': 3,
                'createdAt': '2026-12-01T12:00:00Z',
              },
            ],
          }),
        );
      }
      if (request.method == 'POST' && request.uri.path == '/api/v1/tags') {
        final decoded = jsonDecode(request.body!) as Map<String, dynamic>;
        expect(decoded['name'], 'Casa Nova');
        expect(decoded['color'], '#1D4ED8');
        return HttpTransportResponse(
          statusCode: 201,
          body: jsonEncode({
            'id': 'tag-2',
            'name': 'Casa Nova',
            'color': '#1D4ED8',
            'transactionCount': 0,
            'createdAt': '2026-12-20T12:00:00Z',
          }),
        );
      }
      if (request.method == 'DELETE' &&
          request.uri.path == '/api/v1/tags/tag-2') {
        return const HttpTransportResponse(statusCode: 204, body: '');
      }
      return const HttpTransportResponse(statusCode: 404, body: '{}');
    });

    final client = GranaPaCaApiClient(
      transport: transport,
      baseUrl: Uri.parse('https://demo.local'),
      initialTokens: _fakeTokens(),
    );

    final tags = await client.fetchTags();
    expect(tags.single.name, 'Viagem');
    expect(tags.single.color, '#0C5E43');
    expect(tags.single.transactionCount, 3);

    final created = await client.createTag(
      name: ' Casa Nova ',
      color: '#1d4ed8',
    );
    expect(created.id, 'tag-2');

    await client.deleteTag('tag-2');
  });

  testWidgets(
    'TagsManagementScreen creates tag, deletes with confirmation, and supports Desfazer',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      final serverItems = <Map<String, dynamic>>[
        {
          'id': 'tag-1',
          'name': 'Viagem',
          'color': '#0C5E43',
          'transactionCount': 2,
          'createdAt': '2026-12-01T12:00:00Z',
        },
      ];
      var seq = 2;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' && request.uri.path == '/api/v1/tags') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'items': serverItems}),
          );
        }
        if (request.method == 'POST' && request.uri.path == '/api/v1/tags') {
          final body = jsonDecode(request.body!) as Map<String, dynamic>;
          final created = {
            'id': 'tag-${seq++}',
            'name': body['name'],
            'color': body['color'] ?? '#A0521A',
            'transactionCount': 0,
            'createdAt': '2026-12-20T12:00:00Z',
          };
          serverItems.add(created);
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode(created),
          );
        }
        if (request.method == 'DELETE' &&
            request.uri.path.startsWith('/api/v1/tags/')) {
          final id = request.uri.pathSegments.last;
          serverItems.removeWhere((e) => e['id'] == id);
          return const HttpTransportResponse(statusCode: 204, body: '');
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://demo.local'),
        initialTokens: _fakeTokens(),
      );
      final state = AppState(
        dataset: _emptyDataset(),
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
          child: RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const TagsManagementScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Viagem'), findsOneWidget);
      expect(find.text('2 lançamentos vinculados'), findsOneWidget);
      await _capturePng(tester, boundaryKey, '01_tags_list_light.png');

      await tester.tap(find.byKey(const Key('create_tag_fab')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('tag_name_input')),
        'Projeto Casa',
      );
      await tester.tap(find.byKey(const Key('tag_color_1D4ED8')));
      await tester.pumpAndSettle();
      await _capturePng(tester, boundaryKey, '02_tags_create_dialog.png');

      await tester.tap(find.byKey(const Key('submit_create_tag')));
      await tester.pumpAndSettle();
      expect(find.text('Projeto Casa'), findsOneWidget);

      await tester.tap(find.byKey(const Key('delete_tag_tag-2')));
      await tester.pumpAndSettle();
      expect(find.text('Excluir tag?'), findsOneWidget);
      await _capturePng(tester, boundaryKey, '03_tags_delete_confirm.png');

      await tester.tap(find.byKey(const Key('confirm_delete_tag')));
      await tester.pumpAndSettle();
      expect(find.text('Projeto Casa'), findsNothing);
      expect(find.text('Desfazer'), findsOneWidget);

      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();
      expect(find.text('Projeto Casa'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TagsManagementScreen renders cleanly at 2.0x text scale in read-only local mode',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      final dataset = Dataset(
        today: DateTime(2026, 12, 20),
        banks: const [Bank('b1', 'Banco Horizonte', colorValue: 0xFFA0521A)],
        accounts: const [
          Account(
            id: 'a1',
            bankId: 'b1',
            name: 'Conta Corrente',
            kind: AccountKind.checking,
          ),
        ],
        transactions: [
          Transaction(
            id: 1,
            accountId: 'a1',
            date: DateTime(2026, 12, 10),
            description: 'Passagem aérea',
            amountCents: -85000,
            kind: TxKind.expense,
            tags: const ['Férias'],
          ),
        ],
      );
      final state = AppState(dataset: dataset, initialMode: AppMode.localDevice);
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
          child: RepaintBoundary(
            key: boundaryKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
                child: const TagsManagementScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tags_local_notice')), findsOneWidget);
      expect(find.text('Férias'), findsOneWidget);
      expect(find.byKey(const Key('create_tag_fab')), findsNothing);
      expect(tester.takeException(), isNull);
      await _capturePng(tester, boundaryKey, '04_tags_local_readonly_2x.png');
    },
  );

  testWidgets(
    'TagsManagementScreen handles undo after failed refresh without dropping tags',
    (tester) async {
      final serverItems = <Map<String, dynamic>>[
        {
          'id': 'tag-a',
          'name': 'Alfa',
          'color': '#0C5E43',
          'transactionCount': 3,
          'createdAt': '2026-12-01T12:00:00Z',
        },
        {
          'id': 'tag-b',
          'name': 'Beta',
          'color': '#1D4ED8',
          'transactionCount': 0,
          'createdAt': '2026-12-01T12:00:00Z',
        },
      ];
      var failGet = false;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' && request.uri.path == '/api/v1/tags') {
          if (failGet) {
            return HttpTransportResponse(
              statusCode: 503,
              body: jsonEncode({'detail': 'Falha temporária.'}),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'items': serverItems}),
          );
        }
        if (request.method == 'DELETE' &&
            request.uri.path == '/api/v1/tags/tag-a') {
          serverItems.removeWhere((e) => e['id'] == 'tag-a');
          return const HttpTransportResponse(statusCode: 204, body: '');
        }
        if (request.method == 'POST' && request.uri.path == '/api/v1/tags') {
          final body = jsonDecode(request.body!) as Map<String, dynamic>;
          final created = {
            'id': 'tag-a-restored',
            'name': body['name'],
            'color': body['color'] ?? '#A0521A',
            'transactionCount': 0,
            'createdAt': '2026-12-20T12:00:00Z',
          };
          serverItems.add(created);
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode(created),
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
        dataset: _emptyDataset(),
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: granaLightTheme(),
            home: const TagsManagementScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('delete_tag_tag-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_tag')));
      await tester.pumpAndSettle();

      failGet = true;
      await tester.tap(find.byKey(const Key('refresh_tags')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tags_fallback_banner')), findsOneWidget);

      failGet = false;
      await tester.tap(find.text('Desfazer'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tags_fallback_banner')), findsNothing);
      expect(find.text('Alfa'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      expect(
        find.text('Tag "Alfa" recriada sem os vínculos anteriores.'),
        findsOneWidget,
      );
    },
  );
}
