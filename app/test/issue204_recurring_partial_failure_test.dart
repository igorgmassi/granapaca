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
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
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
  for (var depth = 0; depth < 7; depth++) {
    candidates.add(cursor);
    final parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }
  for (final base in candidates) {
    for (final rel in const [
      'bin/cache/artifacts/material_fonts',
      'cache/artifacts/material_fonts',
    ]) {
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
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(file.readAsBytesSync())),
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
    final loader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconFont.readAsBytesSync())),
        ),
      );
    await loader.load();
  }
  _fontsLoadedForEvidence = true;
}

Future<void> _captureEvidence(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final widget = element.widget as Image;
      await precacheImage(widget.image, element);
    }
  });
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
    File(
      '${outDir.path}${Platform.pathSeparator}$fileName',
    ).writeAsBytesSync(byteData.buffer.asUint8List(), flush: true);
  });
}

class _FakeHttpTransport extends HttpTransport {
  _FakeHttpTransport(this.handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  handler;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      handler(request);
}

AuthTokens _sampleTokens() => AuthTokens(
  accessToken: 'tok-rec',
  refreshToken: 'ref-rec',
  expiresAt: DateTime(2027, 3, 29),
  sessionId: 's-rec',
  owner: const OwnerSummary(
    id: 'o1',
    householdId: 'h1',
    email: 'demo@granapaca.local',
    displayName: 'Demo',
  ),
);

AppState _buildServerState(HttpTransport transport) {
  final client = GranaPaCaApiClient(
    transport: transport,
    baseUrl: Uri.parse('https://toca.local'),
    initialTokens: _sampleTokens(),
  );
  return AppState(
    apiClient: client,
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
    preferencesStore: InMemoryPreferencesStore(),
    dataset: Dataset(
      banks: const [Bank('b1', 'Banco Horizonte')],
      accounts: const [
        Account(
          id: AppState.cashAccountId,
          bankId: 'b1',
          name: 'Carteira (Dinheiro)',
          kind: AccountKind.cash,
        ),
      ],
      transactions: const [],
      today: DateTime(2026, 3, 15),
    ),
    initialMode: AppMode.server,
    initialServerUrl: 'https://toca.local',
  );
}

class _FailOnceLocalState extends AppState {
  _FailOnceLocalState({
    required this.failOnCallNumber,
    required super.dataset,
    required super.preferencesStore,
    required super.encryptedCache,
  }) : super(initialMode: AppMode.localDevice);

  final int failOnCallNumber;
  int _calls = 0;
  bool _failed = false;
  final List<String> receivedDescriptions = [];

  @override
  Future<EffectiveTransaction> addManualTransaction({
    required String description,
    required int amountCents,
    required DateTime date,
    required String accountId,
    required PaymentMethod paymentMethod,
    TxKind kind = TxKind.expense,
    SpendingCategory? category,
    Essentiality? essentiality,
    List<String> tags = const [],
    String? seriesId,
  }) async {
    _calls++;
    receivedDescriptions.add(description);
    if (!_failed && _calls == failOnCallNumber) {
      _failed = true;
      throw Exception('Falha temporária no cofre local.');
    }
    return super.addManualTransaction(
      description: description,
      amountCents: amountCents,
      date: date,
      accountId: accountId,
      paymentMethod: paymentMethod,
      kind: kind,
      category: category,
      essentiality: essentiality,
      tags: tags,
      seriesId: seriesId,
    );
  }
}

Future<void> _scrollAndEnsureVisible(
  WidgetTester tester,
  Finder finder, {
  double delta = 260,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Issue #204 server installments handle partial failure on 3 of 5 and resume without duplicates',
    (tester) async {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final sentMutations = <Map<String, dynamic>>[];
      var failedItem3Once = false;
      var serverSeq = 1;

      final transport = _FakeHttpTransport((req) async {
        if (req.uri.path == '/api/v1/transactions/cash' &&
            req.method == 'POST') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          sentMutations.add(body);
          final desc = body['description'] as String;
          if (!failedItem3Once && desc.contains('(3/5)')) {
            failedItem3Once = true;
            return HttpTransportResponse(
              statusCode: 400,
              body: jsonEncode({
                'title': 'Erro temporário na parcela 3',
                'detail': 'Não foi possível registrar a parcela 3 agora.',
                'code': 'invalid_cash_transaction',
              }),
            );
          }
          final idNum = serverSeq++;
          final uuid =
              'bbbbbbbb-bbbb-4bbb-8bbb-${idNum.toString().padLeft(12, '0')}';
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': uuid,
              'accountId': AppState.cashAccountId,
              'occurredOn': body['occurredOn'],
              'description': desc,
              'amountCents': body['amountCents'],
              'kind': 'expense',
              'paymentMethod': 'cash',
              'tags': body['tags'] ?? const [],
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 200, body: '{}');
      });

      final state = _buildServerState(transport);
      addTearDown(state.dispose);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: FilledButton(
                      key: const Key('open_sheet'),
                      onPressed: () => showCashEntrySheet(context),
                      child: const Text('Abrir'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_sheet')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('cash_amount_field')),
        '500,00',
      );
      await tester.enterText(
        find.byKey(const Key('cash_description_field')),
        'Fone Bluetooth',
      );

      final instBtn = find.byKey(const Key('cash_schedule_installments'));
      await _scrollAndEnsureVisible(tester, instBtn);
      await tester.tap(instBtn);
      await tester.pumpAndSettle();

      final incBtn = find.byKey(const Key('cash_schedule_count_inc'));
      await _scrollAndEnsureVisible(tester, incBtn);
      await tester.tap(incBtn);
      await tester.tap(incBtn);
      await tester.pumpAndSettle();
      expect(find.text('5x'), findsOneWidget);

      final saveBtn = find.byKey(const Key('cash_save_button'));
      await _scrollAndEnsureVisible(tester, saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(sentMutations.length, 3);
      expect(state.effectiveTransactions.length, 2);

      final banner = find.byKey(const Key('cash_partial_failure_banner'));
      await _scrollAndEnsureVisible(tester, banner);
      expect(banner, findsOneWidget);
      expect(find.text('2 de 5 lançamento(s) salvo(s)'), findsOneWidget);
      expect(find.textContaining('Salvos: 1, 2'), findsOneWidget);
      expect(find.textContaining('Faltam: 3 a 5'), findsOneWidget);
      expect(find.text('Retomar pendentes (3)'), findsOneWidget);
      expect(
        find.text('Não foi possível registrar a parcela 3 agora.'),
        findsOneWidget,
      );

      final discardBtn = find.byKey(const Key('cash_discard_resume_button'));
      expect(tester.getSize(discardBtn).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(saveBtn).height, greaterThanOrEqualTo(48));

      final failedItem3MutationId = sentMutations[2]['clientMutationId'];
      expect(failedItem3MutationId, isA<String>());
      expect((failedItem3MutationId as String).length, lessThanOrEqualTo(128));
      expect(sentMutations[0]['clientMutationId'], isNot(sentMutations[1]['clientMutationId']));
      expect(sentMutations[1]['clientMutationId'], isNot(failedItem3MutationId));

      await _captureEvidence(
        tester,
        boundaryKey,
        '01_partial_failure_light.png',
      );

      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(sentMutations.length, 6);
      expect(sentMutations[3]['description'], 'Fone Bluetooth (3/5)');
      expect(sentMutations[3]['clientMutationId'], failedItem3MutationId);
      expect(sentMutations[4]['description'], 'Fone Bluetooth (4/5)');
      expect(sentMutations[5]['description'], 'Fone Bluetooth (5/5)');
      expect(state.effectiveTransactions.length, 5);
      expect(find.byType(CashEntrySheet), findsNothing);
      expect(
        find.textContaining('parcelado em 5x registrado.'),
        findsOneWidget,
      );

      await _captureEvidence(
        tester,
        boundaryKey,
        '03_partial_failure_resumed_light.png',
      );
    },
  );

  testWidgets(
    'Issue #204 dark theme renders partial failure banner cleanly without overflow',
    (tester) async {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final transport = _FakeHttpTransport((req) async {
        if (req.uri.path == '/api/v1/transactions/cash' &&
            req.method == 'POST') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          final desc = body['description'] as String;
          if (desc.contains('(3/5)')) {
            return HttpTransportResponse(
              statusCode: 400,
              body: jsonEncode({
                'title': 'Erro na parcela 3',
                'detail': 'Servidor recusou temporariamente a parcela 3.',
              }),
            );
          }
          final idx = desc.contains('(1/5)') ? 1 : 2;
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': 'cccccccc-cccc-4ccc-8ccc-00000000000$idx',
              'accountId': AppState.cashAccountId,
              'occurredOn': body['occurredOn'],
              'description': desc,
              'amountCents': body['amountCents'],
              'kind': 'expense',
              'paymentMethod': 'cash',
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 200, body: '{}');
      });

      final state = _buildServerState(transport);
      addTearDown(state.dispose);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaDarkTheme(),
              home: const Scaffold(body: SafeArea(child: CashEntrySheet())),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('cash_amount_field')),
        '500,00',
      );
      await tester.enterText(
        find.byKey(const Key('cash_description_field')),
        'Fone Bluetooth',
      );

      final instBtn = find.byKey(const Key('cash_schedule_installments'));
      await _scrollAndEnsureVisible(tester, instBtn);
      await tester.tap(instBtn);
      await tester.pumpAndSettle();

      final incBtn = find.byKey(const Key('cash_schedule_count_inc'));
      await _scrollAndEnsureVisible(tester, incBtn);
      await tester.tap(incBtn);
      await tester.tap(incBtn);
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('cash_save_button'));
      await _scrollAndEnsureVisible(tester, saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      await _scrollAndEnsureVisible(
        tester,
        find.byKey(const Key('cash_partial_failure_banner')),
      );
      expect(find.text('Retomar pendentes (3)'), findsOneWidget);
      expect(
        find.text('Servidor recusou temporariamente a parcela 3.'),
        findsOneWidget,
      );
      await _captureEvidence(
        tester,
        boundaryKey,
        '02_partial_failure_dark.png',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Issue #204 discard resume button unlocks inputs and clears partial banner',
    (tester) async {
      final transport = _FakeHttpTransport((req) async {
        if (req.uri.path == '/api/v1/transactions/cash' &&
            req.method == 'POST') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          final desc = body['description'] as String;
          if (desc.contains('(2/3)')) {
            return HttpTransportResponse(
              statusCode: 400,
              body: jsonEncode({'detail': 'Falha na parcela 2.'}),
            );
          }
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': 'dddddddd-dddd-4ddd-8ddd-000000000001',
              'accountId': AppState.cashAccountId,
              'occurredOn': body['occurredOn'],
              'description': desc,
              'amountCents': body['amountCents'],
              'kind': 'expense',
              'paymentMethod': 'cash',
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 200, body: '{}');
      });

      final state = _buildServerState(transport);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const Scaffold(body: SafeArea(child: CashEntrySheet())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('cash_amount_field')),
        '300,00',
      );
      await tester.enterText(
        find.byKey(const Key('cash_description_field')),
        'Academia',
      );

      final instBtn = find.byKey(const Key('cash_schedule_installments'));
      await _scrollAndEnsureVisible(tester, instBtn);
      await tester.tap(instBtn);
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('cash_save_button'));
      await _scrollAndEnsureVisible(tester, saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cash_partial_failure_banner')), findsOneWidget);
      expect(find.text('Retomar pendentes (2)'), findsOneWidget);

      final discardBtn = find.byKey(const Key('cash_discard_resume_button'));
      await _scrollAndEnsureVisible(tester, discardBtn);
      await tester.tap(discardBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cash_partial_failure_banner')), findsNothing);
      expect(find.text('Salvar em 3x'), findsOneWidget);
    },
  );

  testWidgets(
    'Issue #204 local mode resumes mid-series without duplicating already saved items',
    (tester) async {
      final state = _FailOnceLocalState(
        failOnCallNumber: 2,
        dataset: Dataset(
          banks: const [Bank('b1', 'Banco Horizonte')],
          accounts: const [
            Account(
              id: 'acc-1',
              bankId: 'b1',
              name: 'Conta Principal',
              kind: AccountKind.checking,
            ),
          ],
          transactions: const [],
          today: DateTime(2026, 3, 15),
        ),
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
      );
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    key: const Key('open_sheet'),
                    onPressed: () => showCashEntrySheet(context),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_sheet')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('cash_amount_field')),
        '300,00',
      );
      await tester.enterText(
        find.byKey(const Key('cash_description_field')),
        'Curso Online',
      );

      final instBtn = find.byKey(const Key('cash_schedule_installments'));
      await _scrollAndEnsureVisible(tester, instBtn);
      await tester.tap(instBtn);
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('cash_save_button'));
      await _scrollAndEnsureVisible(tester, saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(state.effectiveTransactions.length, 1);
      expect(find.text('1 de 3 lançamento(s) salvo(s)'), findsOneWidget);
      expect(find.text('Retomar pendentes (2)'), findsOneWidget);

      await _scrollAndEnsureVisible(tester, saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(state.effectiveTransactions.length, 3);
      expect(state.receivedDescriptions, [
        'Curso Online (1/3)',
        'Curso Online (2/3)',
        'Curso Online (2/3)',
        'Curso Online (3/3)',
      ]);
      expect(find.byType(CashEntrySheet), findsNothing);
    },
  );
}
