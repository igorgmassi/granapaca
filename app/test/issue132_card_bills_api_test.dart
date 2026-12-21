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
import 'package:granapaca/screens/bank_detail_screen.dart';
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
  sessionId: 'sess-card',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'demo@example.invalid',
    displayName: 'Demo',
  ),
);

Dataset _cardDataset() => Dataset(
  today: DateTime(2026, 12, 20),
  banks: const [Bank('bank-1', 'Banco Horizonte', colorValue: 0xFFA0521A)],
  accounts: const [
    Account(
      id: 'card-001',
      bankId: 'bank-1',
      name: 'Cartão Horizonte',
      kind: AccountKind.creditCard,
      lastFourDigits: '4321',
      closingDay: 25,
      dueDay: 5,
    ),
  ],
  transactions: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GranaPaCaApiClient parses card bills list and bill detail contracts', () async {
    final transport = _FakeHttpTransport((request) async {
      if (request.method == 'GET' &&
          request.uri.path == '/api/v1/cards/card-001/bills') {
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'accountId': 'card-001',
            'accountName': 'Cartão Horizonte',
            'lastFourDigits': '4321',
            'institutionName': 'Banco Horizonte',
            'items': [
              {
                'id': 'bill-open',
                'periodMonth': '2026-12-01',
                'closingOn': '2026-12-25',
                'dueOn': '2027-01-05',
                'totalCents': 185400,
                'isOpen': true,
              },
              {
                'id': 'bill-closed',
                'periodMonth': '2026-11-01',
                'closingOn': '2026-11-25',
                'dueOn': '2026-12-05',
                'totalCents': 129900,
                'isOpen': false,
              },
            ],
          }),
        );
      }
      if (request.method == 'GET' &&
          request.uri.path == '/api/v1/cards/bills/bill-closed') {
        return HttpTransportResponse(
          statusCode: 200,
          body: jsonEncode({
            'id': 'bill-closed',
            'accountId': 'card-001',
            'accountName': 'Cartão Horizonte',
            'lastFourDigits': '4321',
            'institutionName': 'Banco Horizonte',
            'periodMonth': '2026-11-01',
            'closingOn': '2026-11-25',
            'dueOn': '2026-12-05',
            'totalCents': 129900,
            'isOpen': false,
            'purchases': [
              {
                'id': 'tx-1',
                'occurredOn': '2026-11-12',
                'purchaseOn': '2026-11-10',
                'description': 'Livraria Central',
                'originalDescription': 'LIVRARIA CENTRAL LTDA',
                'amountCents': -14900,
                'kind': 'expense',
                'category': 'education',
                'essentiality': 'essential',
                'brand': null,
                'installmentNumber': 2,
                'installmentTotal': 3,
                'status': 'posted',
                'hasManualAdjustments': true,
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

    final list = await client.fetchCardBills('card-001');
    expect(list.items.length, 2);
    expect(list.items.first.id, 'bill-open');
    expect(list.items.first.isOpen, isTrue);
    expect(list.items.last.isOpen, isFalse);

    final detail = await client.fetchCardBillDetail('bill-closed');
    expect(detail.purchases.length, 1);
    expect(detail.purchases.first.description, 'Livraria Central');
    expect(detail.purchases.first.installmentNumber, 2);
    expect(detail.purchases.first.installmentTotal, 3);
    expect(detail.purchases.first.hasManualAdjustments, isTrue);
  });

  testWidgets(
    'BankDetailScreen filters open/closed bills and navigates between bill details',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/cards/card-001/bills') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'accountId': 'card-001',
              'accountName': 'Cartão Horizonte',
              'lastFourDigits': '4321',
              'institutionName': 'Banco Horizonte',
              'items': [
                {
                  'id': 'bill-open',
                  'periodMonth': '2026-12-01',
                  'closingOn': '2026-12-25',
                  'dueOn': '2027-01-05',
                  'totalCents': 185400,
                  'isOpen': true,
                },
                {
                  'id': 'bill-closed',
                  'periodMonth': '2026-11-01',
                  'closingOn': '2026-11-25',
                  'dueOn': '2026-12-05',
                  'totalCents': 129900,
                  'isOpen': false,
                },
              ],
            }),
          );
        }
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/cards/bills/bill-open') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': 'bill-open',
              'accountId': 'card-001',
              'accountName': 'Cartão Horizonte',
              'lastFourDigits': '4321',
              'institutionName': 'Banco Horizonte',
              'periodMonth': '2026-12-01',
              'closingOn': '2026-12-25',
              'dueOn': '2027-01-05',
              'totalCents': 185400,
              'isOpen': true,
              'purchases': [
                {
                  'id': 'tx-open-1',
                  'occurredOn': '2026-12-05',
                  'purchaseOn': '2026-12-04',
                  'description': 'Mercado Bairro',
                  'originalDescription': 'MERCADO BAIRRO',
                  'amountCents': -34900,
                  'kind': 'expense',
                  'category': 'food',
                  'essentiality': 'essential',
                  'installmentNumber': 1,
                  'installmentTotal': 1,
                  'status': 'posted',
                  'hasManualAdjustments': false,
                },
              ],
            }),
          );
        }
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/cards/bills/bill-closed') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': 'bill-closed',
              'accountId': 'card-001',
              'accountName': 'Cartão Horizonte',
              'lastFourDigits': '4321',
              'institutionName': 'Banco Horizonte',
              'periodMonth': '2026-11-01',
              'closingOn': '2026-11-25',
              'dueOn': '2026-12-05',
              'totalCents': 129900,
              'isOpen': false,
              'purchases': [
                {
                  'id': 'tx-closed-1',
                  'occurredOn': '2026-11-12',
                  'purchaseOn': '2026-11-10',
                  'description': 'Livraria Central',
                  'originalDescription': 'LIVRARIA CENTRAL',
                  'amountCents': -14900,
                  'kind': 'expense',
                  'category': 'education',
                  'essentiality': 'essential',
                  'installmentNumber': 2,
                  'installmentTotal': 3,
                  'status': 'posted',
                  'hasManualAdjustments': true,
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
        dataset: _cardDataset(),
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
              home: const BankDetailScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('api_card_bill_bill-open')), findsOneWidget);
      expect(
        find.byKey(const Key('api_card_bill_bill-closed')),
        findsOneWidget,
      );
      await _capturePng(tester, boundaryKey, '01_card_bills_list_light.png');

      await tester.tap(find.byKey(const Key('bill_filter_closed_card-001')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('api_card_bill_bill-open')), findsNothing);
      expect(
        find.byKey(const Key('api_card_bill_bill-closed')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('bill_filter_all_card-001')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('api_card_bill_bill-open')));
      await tester.pumpAndSettle();

      expect(find.text('Mercado Bairro'), findsOneWidget);
      await _capturePng(tester, boundaryKey, '02_card_bill_detail_open.png');

      await tester.tap(find.byKey(const Key('bill_nav_older')));
      await tester.pumpAndSettle();
      expect(find.text('Livraria Central'), findsOneWidget);
      expect(find.text('Parcela 2/3'), findsOneWidget);
      expect(find.text('Ajustado'), findsOneWidget);
      await _capturePng(tester, boundaryKey, '03_card_bill_detail_closed.png');

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BankDetailScreen shows fallback banner on bills API error and recovers on retry',
    (tester) async {
      await _loadRealFontsIfCapturing();
      final boundaryKey = GlobalKey();
      var fail = true;
      final transport = _FakeHttpTransport((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/cards/card-001/bills') {
          if (fail) {
            return HttpTransportResponse(
              statusCode: 503,
              body: jsonEncode({'detail': 'API de faturas indisponível.'}),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'accountId': 'card-001',
              'accountName': 'Cartão Horizonte',
              'lastFourDigits': '4321',
              'institutionName': 'Banco Horizonte',
              'items': [],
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
        dataset: _cardDataset(),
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
          child: MaterialApp(
            theme: granaLightTheme(),
            home: RepaintBoundary(
              key: boundaryKey,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
                child: const BankDetailScreen(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final verticalScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('card_bills_fallback_banner')),
        250,
        scrollable: verticalScroll,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('card_bills_fallback_banner')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capturePng(
        tester,
        boundaryKey,
        '04_card_bills_fallback_2x.png',
      );

      fail = false;
      await tester.scrollUntilVisible(
        find.byKey(const Key('retry_card_bills')),
        150,
        scrollable: verticalScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('retry_card_bills')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('card_bills_fallback_banner')), findsNothing);
      expect(
        find.text('Nenhuma fatura registrada para este cartão.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'BankDetailScreen fetches bills on bank switch without deadlock and masks values in privacy mode',
    (tester) async {
      final requestedPaths = <String>[];
      final transport = _FakeHttpTransport((request) async {
        requestedPaths.add(request.uri.path);
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/cards/card-001/bills') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'accountId': 'card-001',
              'accountName': 'Cartão A',
              'lastFourDigits': '1111',
              'institutionName': 'Banco Um',
              'items': [
                {
                  'id': 'bill-a1',
                  'periodMonth': '2026-12-01',
                  'closingOn': '2026-12-25',
                  'dueOn': '2027-01-05',
                  'totalCents': 50000,
                  'isOpen': true,
                },
              ],
            }),
          );
        }
        if (request.method == 'GET' &&
            request.uri.path == '/api/v1/cards/card-002/bills') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'accountId': 'card-002',
              'accountName': 'Cartão B',
              'lastFourDigits': '2222',
              'institutionName': 'Banco Dois',
              'items': [
                {
                  'id': 'bill-b1',
                  'periodMonth': '2026-12-01',
                  'closingOn': '2026-12-20',
                  'dueOn': '2027-01-02',
                  'totalCents': 92000,
                  'isOpen': false,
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
      final dataset = Dataset(
        today: DateTime(2026, 12, 20),
        banks: const [
          Bank('bank-1', 'Banco Um', colorValue: 0xFFA0521A),
          Bank('bank-2', 'Banco Dois', colorValue: 0xFF12805C),
        ],
        accounts: const [
          Account(
            id: 'card-001',
            bankId: 'bank-1',
            name: 'Cartão A',
            kind: AccountKind.creditCard,
            lastFourDigits: '1111',
          ),
          Account(
            id: 'card-002',
            bankId: 'bank-2',
            name: 'Cartão B',
            kind: AccountKind.creditCard,
            lastFourDigits: '2222',
          ),
        ],
        transactions: const [],
      );
      final state = AppState(
        dataset: dataset,
        apiClient: client,
        initialMode: AppMode.server,
        initialServerUrl: 'https://demo.local',
      );
      state.toggleHideValues();
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: granaLightTheme(),
            home: const BankDetailScreen(initialBankId: 'bank-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(requestedPaths, contains('/api/v1/cards/card-001/bills'));
      expect(find.byKey(const Key('api_card_bill_bill-a1')), findsOneWidget);
      expect(find.text('R\$ •••'), findsWidgets);

      await tester.tap(find.byKey(const Key('bank_switch_bank-2')));
      await tester.pumpAndSettle();

      expect(requestedPaths, contains('/api/v1/cards/card-002/bills'));
      expect(find.byKey(const Key('api_card_bill_bill-b1')), findsOneWidget);
      expect(find.byKey(const Key('card_bills_loading')), findsNothing);

      final beforeRefresh = requestedPaths
          .where((p) => p == '/api/v1/cards/card-002/bills')
          .length;
      await tester.tap(find.byKey(const Key('refresh_card_bills')));
      await tester.pumpAndSettle();

      final afterRefresh = requestedPaths
          .where((p) => p == '/api/v1/cards/card-002/bills')
          .length;
      expect(afterRefresh, greaterThan(beforeRefresh));
      expect(find.byKey(const Key('card_bills_loading')), findsNothing);
    },
  );
}
