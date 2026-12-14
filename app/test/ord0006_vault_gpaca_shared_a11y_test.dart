import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/planning_queries.dart' show maxSafeCents;
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/shared_expenses.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/services/local_reminders.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/vault_and_shared_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/gpaca_backup_codec.dart';
import 'package:granapaca/storage/local_vault_store.dart';
import 'package:granapaca/theme/grana_theme.dart';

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

  final relDirs = [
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

Dataset _buildRichSampleDataset({DateTime? today}) {
  final baseToday = today ?? DateTime(2026, 3, 28);
  return Dataset(
    banks: const [
      Bank(
        'local-bank-horizonte',
        'Banco Horizonte Fictício',
        colorValue: 0xFFE84E10,
        lastSyncedLabel: 'Cofre local cifrado',
      ),
    ],
    accounts: const [
      Account(
        id: 'acct-checking',
        bankId: 'local-bank-horizonte',
        name: 'Conta Casa',
        kind: AccountKind.checking,
        openingBalanceCents: 420000,
      ),
      Account(
        id: 'acct-card',
        bankId: 'local-bank-horizonte',
        name: 'Cartão Horizonte',
        kind: AccountKind.creditCard,
        lastFourDigits: '7712',
        closingDay: 22,
        dueDay: 30,
      ),
    ],
    transactions: [
      Transaction(
        id: 101,
        accountId: 'acct-checking',
        date: DateTime(2026, 3, 5),
        description: 'Receita Mensal Fictícia',
        amountCents: 650000,
        kind: TxKind.income,
        paymentMethod: PaymentMethod.pix,
      ),
      Transaction(
        id: 102,
        accountId: 'acct-checking',
        date: DateTime(2026, 3, 10),
        description: 'Supermercado Serra Verde',
        amountCents: -98500,
        kind: TxKind.expense,
        category: SpendingCategory.food,
        essentiality: Essentiality.essential,
        paymentMethod: PaymentMethod.debit,
      ),
      Transaction(
        id: 103,
        accountId: 'acct-card',
        date: DateTime(2025, 12, 29),
        description: 'Fictício CineClube Mensal',
        amountCents: -3990,
        kind: TxKind.expense,
        category: SpendingCategory.services,
        essentiality: Essentiality.flexible,
        paymentMethod: PaymentMethod.credit,
      ),
      Transaction(
        id: 104,
        accountId: 'acct-card',
        date: DateTime(2026, 1, 29),
        description: 'Fictício CineClube Mensal',
        amountCents: -3990,
        kind: TxKind.expense,
        category: SpendingCategory.services,
        essentiality: Essentiality.flexible,
        paymentMethod: PaymentMethod.credit,
      ),
      Transaction(
        id: 105,
        accountId: 'acct-card',
        date: DateTime(2026, 2, 28),
        description: 'Fictício CineClube Mensal',
        amountCents: -3990,
        kind: TxKind.expense,
        category: SpendingCategory.services,
        essentiality: Essentiality.flexible,
        paymentMethod: PaymentMethod.credit,
      ),
      Transaction(
        id: 106,
        accountId: 'acct-card',
        date: DateTime(2026, 3, 14),
        description: 'Farmácia Estrela',
        amountCents: -14250,
        kind: TxKind.expense,
        category: SpendingCategory.health,
        essentiality: Essentiality.essential,
        paymentMethod: PaymentMethod.credit,
      ),
    ],
    today: baseToday,
  );
}

void main() {
  final logTask = TestWidgetsFlutterBinding.ensureInitialized();
  // ignore: unnecessary_statements
  logTask;

  group('ORD-0006 · 1. LocalVaultStore & VaultMigrationService (ADR-031)', () {
    test(
      'enforces SQLCipher opening pragmas, strict namespace file isolation, '
      'zero plaintext at rest, and indexed transaction queries',
      () async {
        final rawStorage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final driver = EncryptedIndexedVaultDriver(
          storage: rawStorage,
          keyStorage: keyStorage,
        );
        final vault = LocalVaultStore(driver: driver);

        expect(
          vault.pragmaPolicy.openingStatements,
          containsAll(<String>[
            'PRAGMA temp_store = MEMORY;',
            'PRAGMA cipher_memory_security = ON;',
            'PRAGMA journal_mode = WAL;',
            'PRAGMA foreign_keys = ON;',
          ]),
        );

        const localNs = LocalVaultStore.localDeviceNamespace;
        const serverNsA = 'https://instancia-a.toca.local';
        const serverNsB = 'https://instancia-b.toca.local';

        final localFileKey = LocalVaultStore.fileKeyForNamespace(localNs);
        final serverKeyA = LocalVaultStore.fileKeyForNamespace(serverNsA);
        final serverKeyB = LocalVaultStore.fileKeyForNamespace(serverNsB);

        expect(localFileKey, 'local_vault.db');
        expect(serverKeyA, startsWith('offline_cache_'));
        expect(serverKeyA, endsWith('.db'));
        expect(serverKeyA, isNot(equals(localFileKey)));
        expect(serverKeyA, isNot(equals(serverKeyB)));

        final sample = _buildRichSampleDataset();
        await vault.saveSnapshot(
          CachedSnapshot(
            serverUrl: localNs,
            lastSyncedAt: DateTime.utc(2026, 3, 28, 12),
            banks: sample.banks,
            accounts: sample.accounts,
            transactions: sample.transactions,
          ),
        );
        await vault.saveSnapshot(
          CachedSnapshot(
            serverUrl: serverNsA,
            lastSyncedAt: DateTime.utc(2026, 3, 28, 12),
            banks: sample.banks,
            accounts: sample.accounts,
            transactions: [sample.transactions.first],
          ),
        );

        final rawBytes = rawStorage.entries[localFileKey];
        expect(rawBytes, isNotNull);
        final asciiDump = latin1.decode(rawBytes!);
        expect(asciiDump, isNot(contains('Supermercado Serra Verde')));
        expect(asciiDump, isNot(contains('Farmácia Estrela')));
        expect(asciiDump, isNot(contains('GPACADB1')));

        final byId = await vault.findTransactionById(localNs, 102);
        expect(byId?.description, 'Supermercado Serra Verde');

        final byCategory = await vault.queryTransactions(
          localNs,
          const VaultTransactionQuery(
            category: SpendingCategory.health,
            filterByCategory: true,
          ),
        );
        expect(byCategory.map((t) => t.id), [106]);

        final byAccountPeriod = await vault.queryTransactions(
          localNs,
          VaultTransactionQuery(
            accountId: 'acct-checking',
            from: DateTime(2026, 3, 1),
            to: DateTime(2026, 4, 1),
            spendingOnly: true,
          ),
        );
        expect(byAccountPeriod.map((t) => t.id), [102]);

        final byMerchant = await vault.queryTransactions(
          localNs,
          const VaultTransactionQuery(
            exactMerchantKey: 'ficticio cineclube mensal',
          ),
        );
        expect(byMerchant, hasLength(3));

        // Wiping server namespace A never touches local_vault.db.
        await vault.wipeNamespace(serverNsA);
        expect(await vault.hasVault(serverNsA), isFalse);
        expect(await vault.hasVault(localNs), isTrue);
        expect(await vault.checkIntegrity(localNs), isTrue);
      },
    );

    test(
      'VaultMigrationService migrates legacy EncryptedCacheStore atomically, '
      'is idempotent, rolls back safely on mid-flight fault, and locks RAM on AppLock',
      () async {
        final rawStorage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final legacyCache = EncryptedCacheStore(
          storage: rawStorage,
          keyStorage: keyStorage,
        );
        final vault = LocalVaultStore.attachedToEncryptedCache(legacyCache);
        const migrationService = VaultMigrationService();

        final ds = _buildRichSampleDataset();
        final legacySnapshot = CachedSnapshot(
          serverUrl: LocalVaultStore.localDeviceNamespace,
          lastSyncedAt: DateTime.utc(2026, 3, 28, 9, 30),
          banks: ds.banks,
          accounts: ds.accounts,
          transactions: ds.transactions,
          rules: const [
            UserRule(
              id: 'rule-1',
              merchantKey: 'supermercado serra verde',
              name: 'Serra Verde',
              explanation: 'Regra local fictícia',
              category: SpendingCategory.food,
              essentiality: Essentiality.essential,
            ),
          ],
          budgets: const [
            Budget(
              id: 'b-food',
              category: SpendingCategory.food,
              limitCents: 120000,
            ),
          ],
        );
        await legacyCache.saveSnapshot(legacySnapshot);

        // 1. Fault before commit leaves legacy local_vault.enc 100% intact and no partial .db.
        await expectLater(
          () => migrationService.migrateNamespace(
            legacyCache: legacyCache,
            targetVault: vault,
            onBeforeCommitFault: () =>
                throw StateError('Falha simulada de disco'),
          ),
          throwsStateError,
        );
        expect(
          await vault.hasVault(LocalVaultStore.localDeviceNamespace),
          isFalse,
        );
        final intactLegacy = await legacyCache.loadSnapshot(
          expectedServerUrl: LocalVaultStore.localDeviceNamespace,
        );
        expect(intactLegacy?.transactions.length, ds.transactions.length);

        // 2. Clean migration succeeds and verifies integrity & exact counts.
        final firstRun = await migrationService.migrateNamespace(
          legacyCache: legacyCache,
          targetVault: vault,
        );
        expect(firstRun.status, VaultMigrationStatus.migrated);
        expect(firstRun.dbFileKey, 'local_vault.db');
        expect(firstRun.migratedTransactions, ds.transactions.length);
        expect(
          await vault.checkIntegrity(LocalVaultStore.localDeviceNamespace),
          isTrue,
        );

        // 3. Second run is strictly idempotent.
        final secondRun = await migrationService.migrateNamespace(
          legacyCache: legacyCache,
          targetVault: vault,
        );
        expect(secondRun.status, VaultMigrationStatus.alreadyMigrated);
        expect(secondRun.migratedTransactions, ds.transactions.length);

        // 4. AppLock locking immediately triggers localVaultStore.lockInMemory().
        final lock = AppLockController(hashIterations: 1200);
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: legacyCache,
          appLock: lock,
          initialMode: AppMode.localDevice,
        );
        addTearDown(state.dispose);
        final controller = VaultAndSharedController(
          state,
          localVaultStore: vault,
        );
        addTearDown(controller.dispose);
        await controller.ensureHydrated();
        expect(vault.hasUnlockedSession, isTrue);

        await lock.configurePin('246810');
        lock.lockNow();
        expect(lock.isLocked, isTrue);
        expect(vault.hasUnlockedSession, isFalse);
      },
    );

    test(
      'indexes split categories without accountId, blocks InMemoryVaultDriver '
      'queries while locked, and isolates controller RAM across AppLock and namespace switches',
      () async {
        // (b) Split category indexing without accountId + (c) InMemoryVaultDriver lock enforcement
        final memDriver = InMemoryVaultDriver();
        final memVault = LocalVaultStore(driver: memDriver);
        const ns = LocalVaultStore.localDeviceNamespace;
        final splitTx = Transaction(
          id: 777,
          accountId: 'acct-checking',
          date: DateTime(2026, 3, 15),
          description: 'Hipermercado Misto',
          amountCents: -15000,
          kind: TxKind.expense,
          category: SpendingCategory.food,
          splits: const [
            TxSplit(
              id: 'sp-1',
              description: 'Alimentos',
              amountCents: 10000,
              category: SpendingCategory.food,
            ),
            TxSplit(
              id: 'sp-2',
              description: 'Farmácia interna',
              amountCents: 5000,
              category: SpendingCategory.health,
            ),
          ],
        );
        await memVault.saveSnapshot(
          CachedSnapshot(
            serverUrl: ns,
            lastSyncedAt: DateTime.utc(2026, 3, 28),
            banks: const [Bank('b1', 'Banco Fictício')],
            accounts: const [
              Account(
                id: 'acct-checking',
                bankId: 'b1',
                name: 'Conta',
                kind: AccountKind.checking,
              ),
            ],
            transactions: [splitTx],
          ),
        );

        final healthHits = await memVault.queryTransactions(
          ns,
          const VaultTransactionQuery(
            category: SpendingCategory.health,
            filterByCategory: true,
          ),
        );
        expect(healthHits.map((t) => t.id), [777]);

        memVault.lockInMemory();
        expect(memVault.hasUnlockedSession, isFalse);
        await expectLater(
          () => memVault.queryTransactions(ns, const VaultTransactionQuery()),
          throwsA(isA<CacheIntegrityException>()),
        );
        await expectLater(
          () => memVault.findTransactionById(ns, 777),
          throwsA(isA<CacheIntegrityException>()),
        );
        await expectLater(
          () => memVault.readExtension(ns, 'sharedExpenses'),
          throwsA(isA<CacheIntegrityException>()),
        );

        memDriver.unlockInMemory();
        expect(
          (await memVault.findTransactionById(ns, 777))?.description,
          'Hipermercado Misto',
        );

        // (a) Namespace switch + AppLock clears _sharedExpenses in RAM and restores on unlock
        final cache = EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        );
        final lock = AppLockController(hashIterations: 1200);
        final state = AppState(
          dataset: _buildRichSampleDataset(),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: cache,
          appLock: lock,
          initialMode: AppMode.localDevice,
        );
        addTearDown(state.dispose);
        final ctrl = VaultAndSharedController(state);
        addTearDown(ctrl.dispose);

        await ctrl.ensureHydrated();
        await ctrl.setSharedExpensesEnabled(true);
        await ctrl.addSharedExpense(
          description: 'Energia Casa Local',
          amountCents: 18000,
          date: DateTime(2026, 3, 11),
          payerId: sharedParticipantAId,
        );
        expect(ctrl.sharedExpenses.enabled, isTrue);
        expect(ctrl.sharedExpenses.entries, hasLength(1));

        // Lock -> evicts _sharedExpenses from controller RAM immediately
        await lock.configurePin('135790');
        lock.lockNow();
        expect(lock.isLocked, isTrue);
        expect(ctrl.sharedExpenses.enabled, isFalse);
        expect(ctrl.sharedExpenses.entries, isEmpty);

        // Unlock -> rehydrates _sharedExpenses from encrypted local_vault.db
        expect(lock.verifyPin('135790'), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await ctrl.ensureHydrated();
        expect(ctrl.sharedExpenses.enabled, isTrue);
        expect(ctrl.sharedExpenses.entries, hasLength(1));

        // Switch mode/namespace (localDevice -> demo) -> never leaks local://device shared state
        state.enterDemoMode();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(ctrl.activeNamespace, VaultAndSharedController.demoShowcaseNamespace);
        expect(ctrl.sharedExpenses.enabled, isFalse);
        expect(ctrl.sharedExpenses.entries, isEmpty);
      },
    );
  });

  group('ORD-0006 · 2. Backup Portátil Cifrado .gpaca v1 (ADR-032)', () {
    test(
      'completes full .gpaca roundtrip with gzip + authenticated AAD header and '
      'rejects wrong passphrase, tampered ciphertext/AAD, KDF downgrade, and delta kind mismatch without corrupting state',
      () async {
        final stateA = AppState(
          dataset: _buildRichSampleDataset(),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.localDevice,
        );
        addTearDown(stateA.dispose);
        stateA.upsertBudget(
          category: SpendingCategory.food,
          limitCents: 110000,
        );

        final controllerA = VaultAndSharedController(stateA);
        addTearDown(controllerA.dispose);
        await controllerA.setSharedExpensesEnabled(true);
        await controllerA.addSharedExpense(
          description: 'Condomínio Residencial Fictício',
          amountCents: 75001,
          date: DateTime(2026, 3, 12),
          payerId: sharedParticipantAId,
          category: SpendingCategory.housing,
        );

        const passphrase = 'frase-secreta-toca-local';
        final armored = await controllerA.exportGpacaArmored(
          passphrase: passphrase,
          iterations: 1500,
          allowTestIterations: true,
          nowUtc: DateTime.utc(2026, 3, 28, 14, 0),
        );
        expect(armored, startsWith('GPACA1:'));
        expect(
          controllerA.lastGpacaBackupAtUtc,
          DateTime.utc(2026, 3, 28, 14, 0),
        );

        final decodedMeta = GpacaBackupCodec.decodeArmored(
          armored: armored,
          passphrase: passphrase,
          allowTestIterations: true,
        );
        expect(decodedMeta.header.magic, 'GPACA');
        expect(decodedMeta.header.formatVersion, 1);
        expect(decodedMeta.header.kind, GpacaPackageKind.fullBackup);
        expect(decodedMeta.header.kdf, 'pbkdf2-hmac-sha256');
        expect(decodedMeta.header.cipher, 'purecrypto-hmac-sha256-ctr-etm-v1');
        expect(decodedMeta.header.compression, 'gzip');

        // Production decode rejects test-iteration downgrade (< 100000).
        expect(
          () => GpacaBackupCodec.decodeArmored(
            armored: armored,
            passphrase: passphrase,
            allowTestIterations: false,
          ),
          throwsA(isA<GpacaBackupException>()),
        );

        // Prepare clean destination state with sentinel entry to verify atomic non-corruption.
        final stateB = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
        );
        addTearDown(stateB.dispose);
        await stateB.startLocalDeviceMode(
          initialBankName: 'Banco Sentinela',
          initialAccountName: 'Conta Sentinela',
          openingBalanceCents: 50000,
        );
        await stateB.addCashTransaction(
          description: 'Lançamento Sentinela Ativo',
          amountCents: 3300,
          date: DateTime(2026, 3, 20),
        );
        final controllerB = VaultAndSharedController(stateB);
        addTearDown(controllerB.dispose);

        // 1. Wrong passphrase leaves sentinel state 100% untouched.
        await expectLater(
          () => controllerB.restoreGpacaArmored(
            armoredInput: armored,
            passphrase: 'frase-errada-invalida',
            allowTestIterations: true,
          ),
          throwsA(isA<GpacaBackupException>()),
        );
        expect(stateB.originalDataset.transactions, hasLength(1));
        expect(
          stateB.originalDataset.transactions.single.description,
          'Lançamento Sentinela Ativo',
        );

        // 2. Tampered ciphertext byte is rejected before mutating state.
        final rawBytes = Uint8List.fromList(
          base64Decode(armored.substring(GpacaBackupCodec.armorPrefix.length)),
        );
        final tamperedCipher = Uint8List.fromList(rawBytes);
        tamperedCipher[tamperedCipher.length - 10] ^= 0x5A;
        final tamperedCipherArmored =
            'GPACA1:${base64Encode(tamperedCipher)}';
        await expectLater(
          () => controllerB.restoreGpacaArmored(
            armoredInput: tamperedCipherArmored,
            passphrase: passphrase,
            allowTestIterations: true,
          ),
          throwsA(isA<GpacaBackupException>()),
        );
        expect(stateB.originalDataset.transactions, hasLength(1));

        // 3. Tampered authenticated header (AAD) byte is rejected in constant time.
        final tamperedHeader = Uint8List.fromList(rawBytes);
        // Flip a character inside the JSON header timestamp while keeping JSON valid.
        final headerStr = utf8.decode(
          Uint8List.sublistView(
            tamperedHeader,
            10,
            10 +
                ((tamperedHeader[6] << 24) |
                    (tamperedHeader[7] << 16) |
                    (tamperedHeader[8] << 8) |
                    tamperedHeader[9]),
          ),
        );
        final yearIdx = headerStr.indexOf('2026');
        expect(yearIdx, greaterThan(0));
        tamperedHeader[10 + yearIdx + 3] = '5'.codeUnitAt(0); // 2026 -> 2025
        final tamperedHeaderArmored =
            'GPACA1:${base64Encode(tamperedHeader)}';
        await expectLater(
          () => controllerB.restoreGpacaArmored(
            armoredInput: tamperedHeaderArmored,
            passphrase: passphrase,
            allowTestIterations: true,
          ),
          throwsA(isA<GpacaBackupException>()),
        );
        expect(stateB.originalDataset.transactions, hasLength(1));

        // 4. Trying to restore a shared_delta package as a full_backup is rejected.
        final deltaArmored = await controllerA.exportSharedDeltaArmored(
          passphrase: passphrase,
          iterations: 1500,
          allowTestIterations: true,
        );
        await expectLater(
          () => controllerB.restoreGpacaArmored(
            armoredInput: deltaArmored,
            passphrase: passphrase,
            allowTestIterations: true,
          ),
          throwsA(isA<GpacaBackupException>()),
        );
        expect(stateB.originalDataset.transactions, hasLength(1));

        // 5. Valid passphrase restores full vault + shared expenses atomically.
        final restoredCount = await controllerB.restoreGpacaArmored(
          armoredInput: armored,
          passphrase: passphrase,
          allowTestIterations: true,
        );
        expect(restoredCount, 6);
        expect(stateB.originalDataset.transactions, hasLength(6));
        expect(stateB.budgets, hasLength(1));
        expect(controllerB.sharedExpenses.enabled, isTrue);
        expect(controllerB.sharedExpenses.entries, hasLength(1));
        expect(
          controllerB.sharedExpenses.entries.single.amountCents,
          75001,
        );
      },
    );
  });

  group('ORD-0006 · 3. Modo Despesas Compartilhadas Casal / Casa (ADR-032)', () {
    test(
      'computes 50/50 and BigInt income-proportional splits in exact cents '
      'with deterministic residual cent and Web-safe 53-bit upper bounds',
      () {
        // Odd cent 50/50 paid by A vs paid by B.
        final oddByA = computeExactSharedSplit(
          amountCents: 1001,
          mode: SharedSplitMode.fiftyFifty,
          payerId: sharedParticipantAId,
        );
        expect(oddByA.shareACents, 501);
        expect(oddByA.shareBCents, 500);
        expect(oddByA.shareACents + oddByA.shareBCents, 1001);

        final oddByB = computeExactSharedSplit(
          amountCents: 1001,
          mode: SharedSplitMode.fiftyFifty,
          payerId: sharedParticipantBId,
        );
        expect(oddByB.shareACents, 500);
        expect(oddByB.shareBCents, 501);

        // Income proportional: 7000,00 vs 3000,00 on R$ 3,33 (333 cents) -> 233.1 vs 99.9 -> 233 + 100 = 333.
        final prop = computeExactSharedSplit(
          amountCents: 333,
          mode: SharedSplitMode.incomeProportional,
          incomeACents: 700000,
          incomeBCents: 300000,
        );
        expect(prop.shareACents, 233);
        expect(prop.shareBCents, 100);
        expect(prop.shareACents + prop.shareBCents, 333);

        // 53-bit Web safety via BigInt near maxSafeCents.
        const largeAmount = maxSafeCents - 10;
        final largeSplit = computeExactSharedSplit(
          amountCents: largeAmount,
          mode: SharedSplitMode.incomeProportional,
          incomeACents: 600000000,
          incomeBCents: 400000000,
        );
        expect(largeSplit.shareACents + largeSplit.shareBCents, largeAmount);

        // Zero-income proportional falls back safely to 50/50.
        final zeroIncome = computeExactSharedSplit(
          amountCents: 99,
          mode: SharedSplitMode.incomeProportional,
          incomeACents: 0,
          incomeBCents: 0,
          payerId: sharedParticipantAId,
        );
        expect(zeroIncome.shareACents, 50);
        expect(zeroIncome.shareBCents, 49);
      },
    );

    test(
      'computes monthly settlement summary, excludes settlements from category '
      'spending totals (ADR-014), and deduplicates delta imports idempotently',
      () async {
        final stateHomeA = AppState(
          dataset: _buildRichSampleDataset(),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.localDevice,
        );
        addTearDown(stateHomeA.dispose);
        final ctrlA = VaultAndSharedController(stateHomeA);
        addTearDown(ctrlA.dispose);

        await ctrlA.setSharedExpensesEnabled(true);
        await ctrlA.configureSharedHousehold(
          splitMode: SharedSplitMode.incomeProportional,
          nameA: 'Pessoa A',
          incomeACents: 600000,
          nameB: 'Pessoa B',
          incomeBCents: 400000,
        );

        // A pays R$ 200,00 (fair: A=120, B=80 -> B owes A 80).
        await ctrlA.addSharedExpense(
          description: 'Internet Fibra Casa',
          amountCents: 20000,
          date: DateTime(2026, 3, 10),
          payerId: sharedParticipantAId,
          category: SpendingCategory.services,
        );
        // B pays R$ 50,00 (fair: A=30, B=20 -> A owes B 30 -> net B owes A 50,00 = 5000 cents).
        await ctrlA.addSharedExpense(
          description: 'Feira Orgânica',
          amountCents: 5000,
          date: DateTime(2026, 3, 15),
          payerId: sharedParticipantBId,
          category: SpendingCategory.food,
        );

        final march = DateTime(2026, 3);
        final beforeSettle = ctrlA.monthlySummary(march);
        expect(beforeSettle.totalSharedCents, 25000);
        expect(beforeSettle.paidByACents, 20000);
        expect(beforeSettle.paidByBCents, 5000);
        expect(beforeSettle.fairShareACents, 15000);
        expect(beforeSettle.fairShareBCents, 10000);
        expect(beforeSettle.debtorId, sharedParticipantBId);
        expect(beforeSettle.creditorId, sharedParticipantAId);
        expect(beforeSettle.remainingDueCents, 5000);
        expect(beforeSettle.isSettled, isFalse);

        // Export delta to second household device and test idempotent re-import.
        const householdPass = 'casal-toca-local-2026';
        final deltaPackage = await ctrlA.exportSharedDeltaArmored(
          passphrase: householdPass,
          month: march,
          iterations: 1200,
          allowTestIterations: true,
        );

        final stateHomeB = AppState(
          dataset: _buildRichSampleDataset(),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.localDevice,
        );
        addTearDown(stateHomeB.dispose);
        final ctrlB = VaultAndSharedController(stateHomeB);
        addTearDown(ctrlB.dispose);

        final firstMerge = await ctrlB.importSharedDeltaArmored(
          armoredInput: deltaPackage,
          passphrase: householdPass,
          allowTestIterations: true,
        );
        expect(firstMerge.addedEntries, 2);
        expect(firstMerge.skippedDuplicateEntries, 0);

        final secondMerge = await ctrlB.importSharedDeltaArmored(
          armoredInput: deltaPackage,
          passphrase: householdPass,
          allowTestIterations: true,
        );
        expect(secondMerge.addedEntries, 0);
        expect(secondMerge.updatedEntries, 0);
        expect(secondMerge.skippedDuplicateEntries, 2);
        expect(ctrlB.sharedExpenses.entries, hasLength(2));

        // Record monthly settlement and prove category spending totals do NOT change.
        final spendingBefore = summary(
          stateHomeA.effectiveDataset,
          march,
        ).spentCents;
        final rankingBefore = categoryRanking(
          stateHomeA.effectiveDataset.transactions,
        );

        final settlement = await ctrlA.recordMonthlySettlement(month: march);
        expect(settlement.movementKind, TxKind.ownTransfer);
        expect(settlement.countsAsSpending, isFalse);
        final transferTx = settlement.toTransferTransaction(
          id: 9999,
          accountId: 'acct-checking',
        );
        expect(isSpending(transferTx), isFalse);
        expect(categoryRanking([transferTx]), isEmpty);

        final afterSettle = ctrlA.monthlySummary(march);
        expect(afterSettle.isSettled, isTrue);
        expect(afterSettle.remainingDueCents, 0);
        expect(
          summary(stateHomeA.effectiveDataset, march).spentCents,
          spendingBefore,
        );
        expect(
          categoryRanking(stateHomeA.effectiveDataset.transactions).length,
          rankingBefore.length,
        );
      },
    );
  });

  group('ORD-0006 · 4. Lembretes Locais Determinísticos (local_reminders.dart)', () {
    test(
      'triggers all 4 calm local reminders: card bill due soon, budget >= 80%, '
      'subscription renewal soon, and .gpaca backup overdue',
      () {
        final ds = _buildRichSampleDataset(today: DateTime(2026, 3, 28));
        final reminders = evaluateLocalReminders(
          dataset: ds,
          referenceMonth: DateTime(2026, 3),
          syncedCardBills: [
            CardBill(
              accountId: 'acct-card',
              year: 2026,
              month: 3,
              closingDate: DateTime(2026, 3, 22),
              dueDate: DateTime(2026, 3, 30),
              totalCents: 18240,
              isOpen: true,
              purchases: const [],
            ),
          ],
          budgets: const [
            Budget(
              id: 'b-food',
              category: SpendingCategory.food,
              limitCents: 100000,
              alertThreshold: 0.8,
            ),
          ],
          lastGpacaBackupAtUtc: DateTime.utc(2026, 3, 1),
          isLocalDeviceMode: true,
        );

        final kinds = reminders.map((r) => r.kind).toSet();
        expect(
          kinds,
          containsAll(<LocalReminderKind>{
            LocalReminderKind.cardBillDueSoon,
            LocalReminderKind.budgetThresholdReached,
            LocalReminderKind.subscriptionRenewalSoon,
            LocalReminderKind.gpacaBackupOverdue,
          }),
        );

        // Also verifies fallback to local cardBills() when syncedCardBills is empty.
        final fallbackReminders = evaluateLocalReminders(
          dataset: ds,
          referenceMonth: DateTime(2026, 3),
          todayOverride: DateTime(2026, 3, 28),
          syncedCardBills: const [],
          isLocalDeviceMode: true,
        );
        expect(
          fallbackReminders.any(
            (r) => r.kind == LocalReminderKind.cardBillDueSoon,
          ),
          isTrue,
        );
      },
    );
  });

  group('ORD-0006 · 5. UI, A11y (Claro/Escuro, 2.0x, R\$ •••) & PNG Evidences', () {
    Future<(AppState, VaultAndSharedController)> buildConfiguredUiState({
      required ThemeMode themeMode,
      bool hideValues = false,
    }) async {
      final ds = _buildRichSampleDataset(today: DateTime(2026, 3, 28));
      final state = AppState(
        dataset: ds,
        preferencesStore: InMemoryPreferencesStore(
          themeMode: themeMode,
          hideValues: hideValues,
        ),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      state.upsertBudget(
        category: SpendingCategory.food,
        limitCents: 110000,
        alertThreshold: 0.8,
      );
      final ctrl = VaultAndSharedScope.forState(state, autoHydrate: false);
      await ctrl.setSharedExpensesEnabled(true);
      await ctrl.configureSharedHousehold(
        splitMode: SharedSplitMode.incomeProportional,
        nameA: 'Pessoa A',
        incomeACents: 600000,
        nameB: 'Pessoa B',
        incomeBCents: 400000,
      );
      await ctrl.addSharedExpense(
        description: 'Aluguel e Condomínio',
        amountCents: 240000,
        date: DateTime(2026, 3, 10),
        payerId: sharedParticipantAId,
        category: SpendingCategory.housing,
      );
      await ctrl.addSharedExpense(
        description: 'Mercado da Quinzena',
        amountCents: 64000,
        date: DateTime(2026, 3, 18),
        payerId: sharedParticipantBId,
        category: SpendingCategory.food,
      );
      return (state, ctrl);
    }

    testWidgets(
      'SettingsScreen renders LocalVault (.gpaca) & Shared Expenses in Light/Dark, '
      'masks all currency values with "valor oculto" semantics, and has zero overflow at 2.0x',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(430, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        Future<void> scrollToVaultAndShared() async {
          final eyebrow = find.text('COFRE LOCAL & BACKUP CIFRADO (.GPACA)');
          await tester.scrollUntilVisible(
            eyebrow,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(eyebrow);
          await tester.pumpAndSettle();
        }

        final semanticsHandle = tester.ensureSemantics();
        try {
          final (lightState, lightCtrl) = await buildConfiguredUiState(
            themeMode: ThemeMode.light,
          );
          addTearDown(lightState.dispose);
          addTearDown(lightCtrl.dispose);

          final lightKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: lightKey,
              child: AppScope(
                state: lightState,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  home: const Scaffold(body: SettingsScreen()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await scrollToVaultAndShared();

          expect(find.byKey(const Key('settings_local_vault_status')), findsOneWidget);
          expect(find.byKey(const Key('settings_gpaca_overdue_notice')), findsOneWidget);
          expect(find.byKey(const Key('settings_export_gpaca_button')), findsOneWidget);
          expect(find.byKey(const Key('settings_restore_gpaca_button')), findsOneWidget);
          expect(find.byKey(const Key('settings_shared_monthly_summary')), findsOneWidget);
          expect(find.textContaining('local_vault.db'), findsOneWidget);
          expect(find.textContaining('Pessoa B transfere para Pessoa A:'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            lightKey,
            '01_settings_vault_shared_light.png',
          );

          // Dark theme rendering
          final darkKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: darkKey,
              child: AppScope(
                state: lightState,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaDarkTheme(),
                  home: const Scaffold(body: SettingsScreen()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await scrollToVaultAndShared();
          expect(tester.takeException(), isNull);
          await _captureEvidenceIfRequested(
            tester,
            darkKey,
            '02_settings_vault_shared_dark.png',
          );

          // Privacy mode: hideValues = true -> R$ ••• visually + "valor oculto" semantics, zero leaked digits.
          await lightState.setHideValues(true);
          await tester.pumpAndSettle();
          expect(find.text(r'R$ •••'), findsWidgets);
          expect(find.textContaining('2.400,00'), findsNothing);
          expect(find.textContaining('3.040,00'), findsNothing);
          expect(find.textContaining('6.000,00'), findsNothing);
          expect(find.bySemanticsLabel('valor oculto'), findsWidgets);

          final privacyKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: privacyKey,
              child: AppScope(
                state: lightState,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  home: const Scaffold(body: SettingsScreen()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await scrollToVaultAndShared();
          await _captureEvidenceIfRequested(
            tester,
            privacyKey,
            '03_settings_shared_privacy_masked.png',
          );

          // Accessibility scale 2.0x on narrow 390px screen -> zero RenderFlex overflow!
          await lightState.setHideValues(false);
          tester.view.physicalSize = const Size(390, 1400);
          final scale2xKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: scale2xKey,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(390, 1400),
                  textScaler: TextScaler.linear(2.0),
                ),
                child: AppScope(
                  state: lightState,
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    theme: granaLightTheme(),
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: const TextScaler.linear(2.0),
                      ),
                      child: child!,
                    ),
                    home: const Scaffold(body: SettingsScreen()),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await scrollToVaultAndShared();
          expect(tester.takeException(), isNull);
          await _captureEvidenceIfRequested(
            tester,
            scale2xKey,
            '04_settings_a11y_scale_2x.png',
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'AlertsScreen displays local reminders in Light/Dark, masks values with '
      '"valor oculto" semantics, filters read/unread, and has zero overflow at 2.0x',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(430, 1180);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final (state, ctrl) = await buildConfiguredUiState(
            themeMode: ThemeMode.light,
          );
          addTearDown(state.dispose);
          addTearDown(ctrl.dispose);

          final alertsLightKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: alertsLightKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  home: const AlertsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('Cartão Horizonte'), findsOneWidget);
          expect(find.textContaining('Orçamento de Alimentação'), findsOneWidget);
          expect(find.textContaining('Fictício CineClube Mensal'), findsOneWidget);
          expect(find.textContaining('cópia cifrada (.gpaca)'), findsOneWidget);
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            alertsLightKey,
            '05_alerts_local_reminders_light.png',
          );

          // Dark + Privacy Mode + TextScaler 2.0x on narrow 390px viewport -> zero overflow & full masking!
          await state.setHideValues(true);
          tester.view.physicalSize = const Size(390, 1380);
          final alertsDark2xKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: alertsDark2xKey,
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
                  home: const AlertsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.textContaining(r'R$ •••'), findsWidgets);
          expect(find.textContaining('985,00'), findsNothing);
          expect(find.textContaining('1.100,00'), findsNothing);
          expect(find.textContaining('39,90'), findsNothing);
          expect(
            find.bySemanticsLabel(RegExp('valor oculto')),
            findsWidgets,
          );

          await _captureEvidenceIfRequested(
            tester,
            alertsDark2xKey,
            '06_alerts_reminders_dark_privacy_2x.png',
          );

          // Mark all read clears unread count cleanly.
          await tester.tap(find.byKey(const Key('alerts_mark_all_read')));
          await tester.pumpAndSettle();
          expect(find.text('Tudo em dia por aqui'), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
