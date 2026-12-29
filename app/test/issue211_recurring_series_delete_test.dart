import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/planning_queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/screens/transaction_detail_sheet.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/vault_and_shared_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/drift_vault_driver_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/local_vault_store.dart';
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

AppState _buildLocalState({
  List<Transaction> transactions = const [],
}) => AppState(
  initialMode: AppMode.localDevice,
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
    transactions: transactions,
    today: DateTime(2026, 3, 15),
  ),
  preferencesStore: InMemoryPreferencesStore(),
  encryptedCache: EncryptedCacheStore(
    storage: InMemoryCacheStorage(),
    keyStorage: InMemoryCacheStorage(),
  ),
);

List<Transaction> _buildSeriesTransactions() => [
  for (var i = 1; i <= 4; i++)
    Transaction(
      id: 100 + i,
      accountId: 'acc-1',
      date: DateTime(2026, 2 + i, 15),
      description: 'Curso Flutter ($i/4)',
      amountCents: -10000,
      kind: TxKind.expense,
      category: SpendingCategory.education,
      essentiality: Essentiality.important,
      paymentMethod: PaymentMethod.pix,
      seriesId: 'series-curso-1',
    ),
  Transaction(
    id: 200,
    accountId: 'acc-1',
    date: DateTime(2026, 3, 15),
    description: 'Café avulso',
    amountCents: -1200,
    kind: TxKind.expense,
    category: SpendingCategory.food,
    essentiality: Essentiality.flexible,
    paymentMethod: PaymentMethod.pix,
  ),
];

Future<void> _scrollAndEnsureVisible(
  WidgetTester tester,
  Finder finder, {
  double delta = 260,
}) async {
  final listViews = find.byType(ListView);
  final scrollable = listViews.evaluate().isNotEmpty
      ? find.descendant(of: listViews.last, matching: find.byType(Scrollable)).first
      : find.byType(Scrollable).first;
  await tester.scrollUntilVisible(finder, delta, scrollable: scrollable);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Issue #211 — seriesId persistence and backward compatibility', () {
    test('transaction JSON handles optional seriesId and legacy payloads', () {
      final legacy = transactionFromJson({
        'id': 1,
        'accountId': 'acc-1',
        'date': '2026-03-10',
        'description': 'Padaria',
        'amountCents': -2000,
        'kind': 'expense',
      });
      expect(legacy.seriesId, isNull);
      expect(transactionToJson(legacy).containsKey('seriesId'), isFalse);

      final linked = Transaction(
        id: 2,
        accountId: 'acc-1',
        date: DateTime(2026, 3, 10),
        description: 'Plano (1/3)',
        amountCents: -5000,
        kind: TxKind.expense,
        seriesId: 'ser-abc',
      );
      final roundTrip = transactionFromJson(transactionToJson(linked));
      expect(roundTrip.seriesId, 'ser-abc');

      final blank = transactionFromJson({
        'id': 3,
        'accountId': 'acc-1',
        'date': '2026-03-10',
        'description': 'Café',
        'amountCents': -900,
        'kind': 'expense',
        'seriesId': '   ',
      });
      expect(blank.seriesId, isNull);

      final parsedWithTopLevelSplits = parseBackupJson(
        '''
{
  "version": 1,
  "banks": [{"id": "b1", "name": "Banco Horizonte"}],
  "accounts": [{"id": "acc-1", "bankId": "b1", "name": "Conta Principal", "kind": "checking"}],
  "transactions": [
    {
      "id": 10,
      "accountId": "acc-1",
      "date": "2026-03-10",
      "description": "Compra dividida (1/2)",
      "amountCents": -1000,
      "kind": "expense",
      "seriesId": "ser-split-1"
    }
  ],
  "splits": [
    {"txId": 10, "id": "s1", "description": "Parte A", "amountCents": 600, "category": "food"},
    {"txId": 10, "id": "s2", "description": "Parte B", "amountCents": 400, "category": "other"}
  ]
}
''',
      );
      expect(parsedWithTopLevelSplits.transactions.single.seriesId, 'ser-split-1');
      expect(parsedWithTopLevelSplits.transactions.single.splits.length, 2);
    });

    test('DriftSqlCipherVaultDriver / LocalVaultStore preserves seriesId', () async {
      final tempDir = Directory.systemTemp.createTempSync('granapaca_s211_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final keyStorage = InMemoryCacheStorage();
      final driver = DriftSqlCipherVaultDriver(
        baseDirectory: tempDir,
        keyStorage: keyStorage,
      );
      addTearDown(driver.close);
      final vault = LocalVaultStore(driver: driver);

      final snapshot = CachedSnapshot(
        serverUrl: EncryptedCacheStore.localDeviceNamespace,
        lastSyncedAt: DateTime.utc(2026, 3, 15),
        syncCursor: null,
        banks: const [Bank('b1', 'Banco Horizonte')],
        accounts: const [
          Account(
            id: 'acc-1',
            bankId: 'b1',
            name: 'Conta Principal',
            kind: AccountKind.checking,
          ),
        ],
        transactions: _buildSeriesTransactions(),
        bills: const [],
        connections: const [],
        rules: const [],
        adjustments: const [],
        alerts: const [],
        transactionUuidById: const {},
        pendingOutbox: const [],
      );
      await vault.saveSnapshot(snapshot);
      final reloaded = await vault.loadBundle(
        LocalVaultStore.localDeviceNamespace,
        bypassMemoryCache: true,
      );
      expect(reloaded, isNotNull);
      expect(
        reloaded!.snapshot.transactions
            .where((t) => t.seriesId == 'series-curso-1')
            .length,
        4,
      );
      expect(
        reloaded.snapshot.transactions.firstWhere((t) => t.id == 200).seriesId,
        isNull,
      );
    });

    test('.gpaca export and restore preserve seriesId cleanly', () async {
      final stateA = _buildLocalState(transactions: _buildSeriesTransactions());
      addTearDown(stateA.dispose);
      final controllerA = VaultAndSharedController(stateA);
      addTearDown(controllerA.dispose);

      const passphrase = 'senha-teste-gpaca-serie';
      final armored = await controllerA.exportGpacaArmored(
        passphrase: passphrase,
        iterations: 1500,
        allowTestIterations: true,
        nowUtc: DateTime.utc(2026, 3, 15),
      );

      final stateB = _buildLocalState();
      addTearDown(stateB.dispose);
      final controllerB = VaultAndSharedController(stateB);
      addTearDown(controllerB.dispose);
      final count = await controllerB.restoreGpacaArmored(
        armoredInput: armored,
        passphrase: passphrase,
        allowTestIterations: true,
      );
      expect(count, 5);
      expect(
        stateB.originalDataset.transactions
            .where((t) => t.seriesId == 'series-curso-1')
            .length,
        4,
      );
    });

    test('editManualTransaction preserves seriesId and single/series deletion + undo work', () async {
      final state = _buildLocalState(transactions: _buildSeriesTransactions());
      addTearDown(state.dispose);

      await state.editManualTransaction(
        txId: 102,
        description: 'Curso Flutter Editado (2/4)',
        amountCents: 11000,
        date: DateTime(2026, 4, 15),
        accountId: 'acc-1',
        paymentMethod: PaymentMethod.pix,
        kind: TxKind.expense,
        category: SpendingCategory.education,
        essentiality: Essentiality.important,
      );
      expect(
        state.originalDataset.transactions.firstWhere((t) => t.id == 102).seriesId,
        'series-curso-1',
      );

      final singleSnap = await state.deleteManualTransaction(102);
      expect(singleSnap, isNotNull);
      expect(
        state.manualSeriesTransactions(101).map((t) => t.id).toList(),
        [101, 103, 104],
      );
      expect(await state.restoreManualTransactionSnapshot(singleSnap!), isTrue);
      expect(
        state.manualSeriesTransactions(101).map((t) => t.id).toList(),
        [101, 102, 103, 104],
      );

      final deleted = await state.deleteManualTransactionSeriesFrom(102);
      expect(deleted.map((s) => s.transaction.id).toList(), [102, 103, 104]);
      expect(
        state.originalDataset.transactions.map((t) => t.id).toSet(),
        {101, 200},
      );
      expect(await state.restoreManualTransactionSnapshots(deleted), isTrue);
      expect(
        state.manualSeriesTransactions(101).map((t) => t.id).toList(),
        [101, 102, 103, 104],
      );
    });
  });

  group('Issue #211 — UI creation and deletion flows', () {
    testWidgets(
      'CashEntrySheet assigns shared seriesId to all created local installments',
      (tester) async {
        final state = _buildLocalState();
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => FilledButton(
                    key: const Key('open_sheet'),
                    onPressed: () => showCashEntrySheet(context),
                    child: const Text('Abrir'),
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
          '400,00',
        );
        await tester.enterText(
          find.byKey(const Key('cash_description_field')),
          'Teclado Mecânico',
        );

        final instBtn = find.byKey(const Key('cash_schedule_installments'));
        await _scrollAndEnsureVisible(tester, instBtn);
        await tester.tap(instBtn);
        await tester.pumpAndSettle();

        final incBtn = find.byKey(const Key('cash_schedule_count_inc'));
        await _scrollAndEnsureVisible(tester, incBtn);
        await tester.tap(incBtn);
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('cash_save_button'));
        await _scrollAndEnsureVisible(tester, saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final created = state.originalDataset.transactions;
        expect(created.length, 4);
        final seriesId = created.first.seriesId;
        expect(seriesId, isNotNull);
        expect(seriesId, isNotEmpty);
        expect(created.every((t) => t.seriesId == seriesId), isTrue);
      },
    );

    testWidgets(
      'TransactionDetailSheet offers Excluir só este and Excluir este e os próximos with confirmation and Undo',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildLocalState(transactions: _buildSeriesTransactions());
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
                        key: const Key('open_detail_2'),
                        onPressed: () => showTransactionDetailSheet(context, 102),
                        child: const Text('Abrir 2/4'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_detail_2')));
        await tester.pumpAndSettle();
        expect(find.text('4 lançamento(s) vinculado(s)'), findsOneWidget);

        final deleteSingleBtn = find.byKey(
          const Key('manual_tx_delete_single_button'),
        );
        final deleteSeriesBtn = find.byKey(
          const Key('manual_tx_delete_series_button'),
        );
        await _scrollAndEnsureVisible(tester, deleteSeriesBtn);
        expect(deleteSingleBtn, findsOneWidget);
        expect(deleteSeriesBtn, findsOneWidget);
        expect(find.text('Excluir só este'), findsOneWidget);
        expect(find.text('Excluir este e os próximos (3)'), findsOneWidget);
        expect(tester.getSize(deleteSingleBtn).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(deleteSeriesBtn).height, greaterThanOrEqualTo(48));

        await _captureEvidence(
          tester,
          boundaryKey,
          '01_series_delete_options_light.png',
        );

        await tester.tap(deleteSeriesBtn);
        await tester.pumpAndSettle();
        expect(find.text('Excluir este e os próximos?'), findsOneWidget);
        await _captureEvidence(
          tester,
          boundaryKey,
          '02_series_delete_dialog_light.png',
        );

        await tester.tap(find.byKey(const Key('manual_tx_confirm_delete_button')));
        await tester.pumpAndSettle();

        expect(state.originalDataset.transactions.map((t) => t.id).toSet(), {101, 200});
        expect(find.text('3 lançamento(s) da série excluído(s).'), findsOneWidget);
        await _captureEvidence(
          tester,
          boundaryKey,
          '03_series_deleted_undo_snackbar_light.png',
        );

        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(state.manualSeriesTransactions(101).length, 4);

        await tester.tap(find.byKey(const Key('open_detail_2')));
        await tester.pumpAndSettle();
        await _scrollAndEnsureVisible(tester, deleteSingleBtn);
        await tester.tap(deleteSingleBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('manual_tx_confirm_delete_button')));
        await tester.pumpAndSettle();

        expect(
          state.originalDataset.transactions.map((t) => t.id).toSet(),
          {101, 103, 104, 200},
        );
        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(state.manualSeriesTransactions(101).length, 4);
      },
    );

    testWidgets(
      'TransactionDetailSheet renders dark series options and standalone delete for last item',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildLocalState(transactions: _buildSeriesTransactions());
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
                home: Scaffold(
                  body: Builder(
                    builder: (context) => Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FilledButton(
                            key: const Key('open_detail_2'),
                            onPressed: () => showTransactionDetailSheet(context, 102),
                            child: const Text('2/4'),
                          ),
                          FilledButton(
                            key: const Key('open_detail_4'),
                            onPressed: () => showTransactionDetailSheet(context, 104),
                            child: const Text('4/4'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_detail_2')));
        await tester.pumpAndSettle();
        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('manual_tx_delete_series_button')),
        );
        await _captureEvidence(
          tester,
          boundaryKey,
          '04_series_delete_options_dark.png',
        );

        Navigator.of(tester.element(find.byKey(const Key('manual_tx_delete_series_button')))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('open_detail_4')));
        await tester.pumpAndSettle();
        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('manual_tx_delete_button')),
        );
        expect(find.byKey(const Key('manual_tx_delete_single_button')), findsNothing);
        expect(find.byKey(const Key('manual_tx_delete_series_button')), findsNothing);
        expect(find.byKey(const Key('manual_tx_delete_button')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
