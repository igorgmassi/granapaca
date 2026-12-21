import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/local_account_sheet.dart';
import 'package:granapaca/screens/transaction_detail_sheet.dart';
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
    if (added > 0) {
      await loader.load();
    }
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
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
  });
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
}

AppState _createLocalState({
  InMemoryCacheStorage? storage,
  InMemoryCacheStorage? keyStorage,
  InMemoryPreferencesStore? prefs,
}) {
  return AppState(
    preferencesStore: prefs ?? InMemoryPreferencesStore(),
    encryptedCache: EncryptedCacheStore(
      storage: storage ?? InMemoryCacheStorage(),
      keyStorage: keyStorage ?? InMemoryCacheStorage(),
    ),
    initialMode: AppMode.localDevice,
  );
}

Widget _wrapSheetApp({
  required AppState state,
  required GlobalKey boundaryKey,
  required Widget child,
  double textScale = 1.0,
}) {
  return AppScope(
    state: state,
    child: MaterialApp(
      theme: granaLightTheme(),
      builder: (context, appChild) => MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: RepaintBoundary(
          key: boundaryKey,
          child: appChild ?? const SizedBox.shrink(),
        ),
      ),
      home: Scaffold(
        body: SafeArea(child: child),
      ),
    ),
  );
}

void main() {
  group('Manual transactions & local accounts CRUD state (#128)', () {
    test(
      'creates, edits, deletes, undoes and persists manual transactions in localDevice vault',
      () async {
        final storage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final prefs = InMemoryPreferencesStore();
        final state = _createLocalState(
          storage: storage,
          keyStorage: keyStorage,
          prefs: prefs,
        );
        addTearDown(state.dispose);

        final acctA = await state.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Conta Principal',
          kind: AccountKind.checking,
          openingBalanceCents: 100000,
        );
        final acctB = await state.addLocalBankAccount(
          bankName: 'Itaú',
          accountName: 'Conta Reserva',
          kind: AccountKind.savings,
          openingBalanceCents: 50000,
        );

        final created = await state.addManualTransaction(
          description: 'Padaria Bairro',
          amountCents: 2500,
          date: DateTime(2026, 3, 10),
          accountId: acctA.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          essentiality: Essentiality.essential,
          tags: const ['cafe'],
        );
        expect(state.isManualTransaction(created.id), isTrue);
        state.adjustTransaction(
          txId: created.id,
          description: 'Ajuste Antigo',
          changeDescription: true,
        );
        state.replaceSplits(created.id, const [
          TxSplit(
            id: 's1',
            description: 'Pão',
            amountCents: 1500,
            category: SpendingCategory.food,
            essentiality: Essentiality.essential,
          ),
          TxSplit(
            id: 's2',
            description: 'Suco',
            amountCents: 1000,
            category: SpendingCategory.food,
            essentiality: Essentiality.important,
          ),
        ]);
        state.upsertIrpfDeductionMark(
          txId: created.id,
          isDeductible: true,
          deductionCategory: 'health',
        );
        state.recordNfceMetadataForTransaction(
          created.id,
          issuerCnpj: '00000000000191',
        );

        final beforeEdit = state.manualTransactionSnapshot(created.id)!;
        final edited = await state.editManualTransaction(
          txId: created.id,
          description: 'Mercado Central',
          amountCents: 4200,
          date: DateTime(2026, 3, 12),
          accountId: acctB.id,
          paymentMethod: PaymentMethod.debit,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          essentiality: Essentiality.important,
          tags: const ['mercado', 'casa'],
          isAtypical: true,
        );
        expect(edited, isNotNull);
        expect(edited!.description, 'Mercado Central');
        expect(edited.amountCents, -4200);
        expect(edited.date, DateTime(2026, 3, 12));
        expect(edited.accountId, acctB.id);
        expect(edited.paymentMethod, PaymentMethod.debit);
        expect(edited.tags, containsAll(['mercado', 'casa']));
        expect(edited.isAtypical, isTrue);
        expect(edited.splits, isEmpty);
        expect(state.adjustmentsFor(created.id), isEmpty);

        final restoredEdit = await state.restoreManualTransactionSnapshot(
          beforeEdit,
        );
        expect(restoredEdit, isTrue);
        expect(state.effectiveById(created.id).description, 'Ajuste Antigo');
        expect(state.effectiveById(created.id).amountCents, -2500);
        expect(state.effectiveById(created.id).splits, hasLength(2));

        await state.editManualTransaction(
          txId: created.id,
          description: 'Mercado Final',
          amountCents: 5500,
          date: DateTime(2026, 3, 14),
          accountId: acctA.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          essentiality: Essentiality.essential,
        );

        await state.flushLocalPersistence();
        final reloaded = _createLocalState(
          storage: storage,
          keyStorage: keyStorage,
          prefs: prefs,
        );
        addTearDown(reloaded.dispose);
        await reloaded.initialize();
        final reloadedTx = reloaded.effectiveById(created.id);
        expect(reloadedTx.description, 'Mercado Final');
        expect(reloadedTx.amountCents, -5500);
        expect(reloadedTx.date, DateTime(2026, 3, 14));

        final deletedSnap = await reloaded.deleteManualTransaction(created.id);
        expect(deletedSnap, isNotNull);
        expect(
          reloaded.originalDataset.transactions.any((t) => t.id == created.id),
          isFalse,
        );
        expect(
          await reloaded.restoreManualTransactionSnapshot(deletedSnap!),
          isTrue,
        );
        expect(
          reloaded.originalDataset.transactions.any((t) => t.id == created.id),
          isTrue,
        );
        await reloaded.flushLocalPersistence();

        final reloadedAfterUndo = _createLocalState(
          storage: storage,
          keyStorage: keyStorage,
          prefs: prefs,
        );
        addTearDown(reloadedAfterUndo.dispose);
        await reloadedAfterUndo.initialize();
        expect(
          reloadedAfterUndo.originalDataset.transactions.any(
            (t) => t.id == created.id,
          ),
          isTrue,
        );
      },
    );

    test(
      'editManualTransaction overrides active UserRule, handles kind switch, preserves demo cash entry editability, and refuses orphan restore',
      () async {
        final local = _createLocalState();
        addTearDown(local.dispose);
        final acct = await local.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Conta A',
          kind: AccountKind.checking,
        );
        final tx = await local.addManualTransaction(
          description: 'Farmácia Central',
          amountCents: 10000,
          date: DateTime(2026, 3, 10),
          accountId: acct.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.expense,
          category: SpendingCategory.health,
          essentiality: Essentiality.essential,
        );
        local.createUserRuleFromTransaction(
          txId: tx.id,
          category: SpendingCategory.health,
          essentiality: Essentiality.essential,
        );

        final overridden = await local.editManualTransaction(
          txId: tx.id,
          description: 'Farmácia Central',
          amountCents: 10000,
          date: DateTime(2026, 3, 10),
          accountId: acct.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.expense,
          category: SpendingCategory.other,
          essentiality: Essentiality.flexible,
        );
        expect(overridden!.category, SpendingCategory.other);
        expect(overridden.essentiality, Essentiality.flexible);

        final asIncome = await local.editManualTransaction(
          txId: tx.id,
          description: 'Reembolso Farmácia',
          amountCents: 10000,
          date: DateTime(2026, 3, 10),
          accountId: acct.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.income,
          isAtypical: true,
        );
        expect(asIncome!.amountCents, 10000);
        expect(asIncome.category, isNull);
        expect(asIncome.essentiality, isNull);
        expect(asIncome.isAtypical, isFalse);

        final txSnap = local.manualTransactionSnapshot(tx.id)!;
        await local.deleteLocalBankAccount(acct.id);
        expect(await local.restoreManualTransactionSnapshot(txSnap), isFalse);

        final demo = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.demo,
        );
        addTearDown(demo.dispose);
        final cash = await demo.addCashTransaction(
          description: 'Lanche',
          amountCents: 2000,
          date: DateTime(2026, 3, 10),
        );
        expect(demo.isManualTransaction(cash.id), isTrue);
        await demo.editManualTransaction(
          txId: cash.id,
          description: 'Lanche Pix',
          amountCents: 2500,
          date: DateTime(2026, 3, 10),
          accountId: demo.originalDataset.accounts.first.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          essentiality: Essentiality.flexible,
        );
        expect(demo.isManualTransaction(cash.id), isTrue);
      },
    );

    test(
      'updateLocalBankAccount does not mutate shared sibling bank color',
      () async {
        final local = _createLocalState();
        addTearDown(local.dispose);
        final first = await local.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Conta 1',
          kind: AccountKind.checking,
          colorValue: 0xFF820AD1,
        );
        final second = await local.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Conta 2',
          kind: AccountKind.savings,
          colorValue: 0xFF820AD1,
        );
        await local.updateLocalBankAccount(
          accountId: first.id,
          bankName: 'Nubank',
          accountName: 'Conta 1 Renomeada',
          kind: AccountKind.checking,
          colorValue: 0xFF009EE3,
        );
        expect(local.originalDataset.bank(second.bankId).colorValue, 0xFF820AD1);
      },
    );

    test(
      'protects cash wallet, server mode, and imported OFX transactions',
      () async {
        final local = _createLocalState();
        addTearDown(local.dispose);
        expect(local.isLocalAccountEditable(AppState.cashAccountId), isFalse);

        final acct = await local.addLocalBankAccount(
          bankName: 'Banco Aurora',
          accountName: 'Conta Teste',
          kind: AccountKind.checking,
        );
        local.importStatementTransactions([
          Transaction(
            id: 9001,
            accountId: acct.id,
            date: DateTime(2026, 3, 2),
            description: 'Extrato OFX',
            amountCents: -1000,
            kind: TxKind.expense,
            externalFitId: 'FITID-123',
          ),
        ]);
        expect(local.isManualTransaction(9001), isFalse);
        expect(await local.deleteManualTransaction(9001), isNull);

        final server = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.local',
        );
        addTearDown(server.dispose);
        expect(server.isLocalAccountEditable(acct.id), isFalse);
      },
    );

    test(
      'updates, deletes with cascade and restores sibling local accounts and banks',
      () async {
        final storage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final prefs = InMemoryPreferencesStore();
        final state = _createLocalState(
          storage: storage,
          keyStorage: keyStorage,
          prefs: prefs,
        );
        addTearDown(state.dispose);

        final checking = await state.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Conta Nubank',
          kind: AccountKind.checking,
          openingBalanceCents: 150000,
        );
        final card = await state.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Cartão Nubank',
          kind: AccountKind.creditCard,
          lastFourDigits: '4821',
        );
        final tx = await state.addManualTransaction(
          description: 'Mercado Nubank',
          amountCents: 8000,
          date: DateTime(2026, 3, 5),
          accountId: checking.id,
          paymentMethod: PaymentMethod.debit,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          essentiality: Essentiality.essential,
        );

        final editSnap = state.localAccountEditSnapshot(checking.id)!;
        final updatedChecking = await state.updateLocalBankAccount(
          accountId: checking.id,
          bankName: 'Inter',
          accountName: 'Conta Inter',
          kind: AccountKind.checking,
          openingBalanceCents: 200000,
        );
        expect(updatedChecking, isNotNull);
        expect(
          state.originalDataset.bank(card.bankId).name,
          'Nubank',
        );
        expect(
          state.originalDataset.bank(updatedChecking!.bankId).name,
          'Inter',
        );
        expect(updatedChecking.openingBalanceCents, 200000);

        expect(await state.restoreLocalAccountEditSnapshot(editSnap), isTrue);
        expect(
          state.originalDataset.bank(state.originalDataset.account(checking.id).bankId).name,
          'Nubank',
        );

        state.setSpendingFilters(
          bankId: checking.bankId,
          accountId: checking.id,
        );
        state.updateHistoryFilter(
          TxFilter(bankId: checking.bankId, accountId: checking.id),
        );

        final delChecking = await state.deleteLocalBankAccount(checking.id);
        expect(delChecking, isNotNull);
        expect(delChecking!.removedBank, isNull);
        expect(state.spendingAccountId, isNull);
        expect(state.historyFilter.accountId, isNull);
        expect(
          state.originalDataset.transactions.any((t) => t.id == tx.id),
          isFalse,
        );

        final delCard = await state.deleteLocalBankAccount(card.id);
        expect(delCard, isNotNull);
        expect(delCard!.removedBank, isNotNull);
        expect(
          state.originalDataset.banks.any((b) => b.id == card.bankId),
          isFalse,
        );

        expect(await state.restoreDeletedLocalAccount(delCard), isTrue);
        expect(await state.restoreDeletedLocalAccount(delChecking), isTrue);
        expect(
          state.originalDataset.transactions.any((t) => t.id == tx.id),
          isTrue,
        );
        await state.flushLocalPersistence();

        final reloaded = _createLocalState(
          storage: storage,
          keyStorage: keyStorage,
          prefs: prefs,
        );
        addTearDown(reloaded.dispose);
        await reloaded.initialize();
        expect(reloaded.editableLocalAccounts, hasLength(2));
        expect(
          reloaded.originalDataset.transactions.any((t) => t.id == tx.id),
          isTrue,
        );
      },
    );
  });

  group('Manual tx & local account sheets UI + A11y (#128)', () {
    testWidgets(
      'TransactionDetailSheet edits and deletes manual tx with confirmation, Undo, >=48dp targets and zero 2.0x overflow',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = _createLocalState();
        addTearDown(state.dispose);
        final acct = await state.addLocalBankAccount(
          bankName: 'Nubank',
          accountName: 'Conta Dia a Dia',
          kind: AccountKind.checking,
          openingBalanceCents: 120000,
        );
        final tx = await state.addManualTransaction(
          description: 'Café da Esquina',
          amountCents: 1850,
          date: DateTime(2026, 3, 18),
          accountId: acct.id,
          paymentMethod: PaymentMethod.pix,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          essentiality: Essentiality.flexible,
        );

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: state,
            boundaryKey: boundaryKey,
            child: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key('open_tx_detail'),
                  onPressed: () => showTransactionDetailSheet(context, tx.id),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open_tx_detail')));
        await tester.pumpAndSettle();

        expect(find.text('Dados do lançamento manual'), findsOneWidget);
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          'manual_tx_detail_edit.png',
        );

        final saveBtn = find.byKey(const Key('manual_tx_save_button'));
        final deleteBtn = find.byKey(const Key('manual_tx_delete_button'));
        final dateBtn = find.byKey(const Key('manual_tx_date_button'));
        final listScrollable = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          dateBtn,
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(dateBtn).height, greaterThanOrEqualTo(48));

        await tester.scrollUntilVisible(
          deleteBtn,
          250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(saveBtn).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(deleteBtn).height, greaterThanOrEqualTo(48));

        final amountField = find.byKey(const Key('manual_tx_amount_field'));
        await tester.scrollUntilVisible(
          amountField,
          -250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.enterText(amountField, '-45,90');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          saveBtn,
          250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        final errFinder = find.byKey(const Key('manual_tx_error_message'));
        await tester.scrollUntilVisible(
          errFinder,
          -250,
          scrollable: listScrollable,
        );
        expect(errFinder, findsOneWidget);
        expect(state.effectiveById(tx.id).amountCents, -1850);

        await tester.scrollUntilVisible(
          amountField,
          -250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.enterText(amountField, '25,00');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          saveBtn,
          250,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();
        expect(state.effectiveById(tx.id).amountCents, -2500);
        expect(find.text('Desfazer'), findsOneWidget);
        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(state.effectiveById(tx.id).amountCents, -1850);

        await tester.tap(find.byKey(const Key('open_tx_detail')));
        await tester.pumpAndSettle();
        final deleteBtnReopened = find.byKey(
          const Key('manual_tx_delete_button'),
        );
        final listScrollableReopened = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          deleteBtnReopened,
          250,
          scrollable: listScrollableReopened,
        );
        await tester.pumpAndSettle();
        await tester.tap(deleteBtnReopened);
        await tester.pumpAndSettle();
        expect(find.text('Excluir lançamento manual?'), findsOneWidget);
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          'manual_tx_delete_confirm.png',
        );

        await tester.tap(find.byKey(const Key('manual_tx_confirm_delete_button')));
        await tester.pumpAndSettle();
        expect(
          state.originalDataset.transactions.any((t) => t.id == tx.id),
          isFalse,
        );
        expect(find.text('Desfazer'), findsOneWidget);
        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();
        expect(
          state.originalDataset.transactions.any((t) => t.id == tx.id),
          isTrue,
        );

        final boundary2x = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: state,
            boundaryKey: boundary2x,
            textScale: 2.0,
            child: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key('open_tx_detail_2x'),
                  onPressed: () => showTransactionDetailSheet(context, tx.id),
                  child: const Text('Abrir 2x'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open_tx_detail_2x')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _captureEvidenceIfRequested(
          tester,
          boundary2x,
          'manual_tx_detail_2x.png',
        );
      },
    );

    testWidgets(
      'AddLocalAccountSheet lists, edits and deletes local accounts with confirmation, Undo, >=48dp targets and zero 2.0x overflow',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = _createLocalState();
        addTearDown(state.dispose);
        final acct = await state.addLocalBankAccount(
          bankName: 'Itaú',
          accountName: 'Conta Salário',
          kind: AccountKind.checking,
          openingBalanceCents: 250000,
          colorValue: 0xFFEC7000,
        );

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: state,
            boundaryKey: boundaryKey,
            child: const AddLocalAccountSheet(),
          ),
        );
        await tester.pumpAndSettle();

        final editBtn = find.byKey(
          Key('manage_local_account_edit_${acct.id}'),
        );
        final deleteBtn = find.byKey(
          Key('manage_local_account_delete_${acct.id}'),
        );
        await _scrollTo(tester, deleteBtn);
        expect(tester.getSize(editBtn).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(deleteBtn).height, greaterThanOrEqualTo(48));
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          'local_accounts_manage.png',
        );

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('Excluir "Conta Salário"?'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('local_account_confirm_delete_button')),
        );
        await tester.pumpAndSettle();
        expect(state.editableLocalAccounts, isEmpty);
        final undoAccountBtn = find.byKey(
          const Key('local_account_undo_delete_button'),
        );
        expect(undoAccountBtn, findsOneWidget);
        expect(tester.getSize(undoAccountBtn).height, greaterThanOrEqualTo(48));
        await tester.tap(undoAccountBtn);
        await tester.pumpAndSettle();
        expect(state.editableLocalAccounts, hasLength(1));

        final boundaryEdit = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: state,
            boundaryKey: boundaryEdit,
            child: AddLocalAccountSheet(editingAccount: acct),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Editar banco ou cartão'), findsOneWidget);
        expect(find.text('Salvar alterações'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('local_bank_name_field')))
              .controller!
              .text,
          'Itaú',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('local_account_name_field')),
              )
              .controller!
              .text,
          'Conta Salário',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('local_opening_balance_field')),
              )
              .controller!
              .text,
          '2500,00',
        );
        await _captureEvidenceIfRequested(
          tester,
          boundaryEdit,
          'local_account_edit_mode.png',
        );

        final boundaryStacked = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: state,
            boundaryKey: boundaryStacked,
            child: const AddLocalAccountSheet(),
          ),
        );
        await tester.pumpAndSettle();
        final stackedEditBtn = find.byKey(
          Key('manage_local_account_edit_${acct.id}'),
        );
        await _scrollTo(tester, stackedEditBtn);
        await tester.tap(stackedEditBtn);
        await tester.pumpAndSettle();
        final topModal = find.byType(BottomSheet).last;
        final topAccountField = find.descendant(
          of: topModal,
          matching: find.byKey(const Key('local_account_name_field')),
        );
        expect(
          tester.widget<TextField>(topAccountField).controller!.text,
          'Conta Salário',
        );
        await tester.enterText(topAccountField, 'Conta Salário Editada');
        await tester.pumpAndSettle();
        final stackedSaveBtn = find.descendant(
          of: topModal,
          matching: find.byKey(const Key('local_account_save_button')),
        );
        await _scrollTo(tester, stackedSaveBtn);
        await tester.tap(stackedSaveBtn);
        await tester.pumpAndSettle();
        expect(
          state.originalDataset.account(acct.id).name,
          'Conta Salário Editada',
        );
        final undoEditBtn = find.byKey(
          const Key('local_account_undo_delete_button'),
        );
        expect(undoEditBtn, findsOneWidget);
        await tester.tap(undoEditBtn);
        await tester.pumpAndSettle();
        expect(state.originalDataset.account(acct.id).name, 'Conta Salário');

        final boundary2x = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: state,
            boundaryKey: boundary2x,
            textScale: 2.0,
            child: const AddLocalAccountSheet(),
          ),
        );
        await tester.pumpAndSettle();
        await _scrollTo(
          tester,
          find.byKey(Key('manage_local_account_delete_${acct.id}')),
        );
        expect(tester.takeException(), isNull);
        await _captureEvidenceIfRequested(
          tester,
          boundary2x,
          'local_accounts_manage_2x.png',
        );
      },
    );

    testWidgets(
      'keeps immutable bank transaction flow without manual edit/delete actions',
      (tester) async {
        final demo = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.demo,
        );
        addTearDown(demo.dispose);
        final bankTx = demo.originalDataset.transactions.firstWhere(
          (t) => !t.isCashEntry,
        );
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheetApp(
            state: demo,
            boundaryKey: boundaryKey,
            child: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key('open_bank_tx'),
                  onPressed: () =>
                      showTransactionDetailSheet(context, bankTx.id),
                  child: const Text('Abrir banco'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('open_bank_tx')));
        await tester.pumpAndSettle();

        expect(find.text('Dados originais do banco'), findsOneWidget);
        expect(find.byKey(const Key('manual_tx_delete_button')), findsNothing);
        expect(find.byKey(const Key('manual_tx_amount_field')), findsNothing);
        final scroll = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('save_correction_button')),
          250,
          scrollable: scroll,
        );
        expect(find.byKey(const Key('save_correction_button')), findsOneWidget);
      },
    );
  });
}
