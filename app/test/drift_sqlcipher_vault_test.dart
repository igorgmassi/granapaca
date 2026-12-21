import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/drift_vault_driver_io.dart';
import 'package:granapaca/storage/drift_vault_driver_stub.dart' as web_stub;
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/local_vault_store.dart';

CachedSnapshot _buildFullSnapshot(String namespace) => CachedSnapshot(
  serverUrl: namespace,
  lastSyncedAt: DateTime.utc(2026, 3, 28, 12, 30),
  syncCursor: 'cursor-abc-123',
  banks: const [
    Bank(
      'bank-aurora',
      'Banco Aurora Fictício',
      colorValue: 0xFFE84E10,
      lastSyncedLabel: 'Cofre SQLCipher',
    ),
  ],
  accounts: const [
    Account(
      id: 'acct-main',
      bankId: 'bank-aurora',
      name: 'Conta Principal',
      kind: AccountKind.checking,
      openingBalanceCents: 350000,
    ),
    Account(
      id: 'acct-card',
      bankId: 'bank-aurora',
      name: 'Cartão Aurora',
      kind: AccountKind.creditCard,
      lastFourDigits: '4242',
      closingDay: 20,
      dueDay: 28,
    ),
  ],
  transactions: [
    // Deliberately unsorted to verify readBundle preserves digest order.
    Transaction(
      id: 203,
      accountId: 'acct-card',
      date: DateTime(2026, 3, 18, 15, 0),
      description: 'Farmácia Central 100%_Promo',
      amountCents: -14590,
      kind: TxKind.expense,
      category: SpendingCategory.health,
      essentiality: Essentiality.essential,
      paymentMethod: PaymentMethod.credit,
    ),
    Transaction(
      id: 201,
      accountId: 'acct-main',
      date: DateTime(2026, 3, 5, 9, 0),
      description: 'Salário Mensal Fictício',
      amountCents: 820000,
      kind: TxKind.income,
      paymentMethod: PaymentMethod.pix,
    ),
    Transaction(
      id: 202,
      accountId: 'acct-main',
      date: DateTime(2026, 3, 12, 18, 30),
      description: 'Hipermercado Vale Verde',
      amountCents: -23000,
      kind: TxKind.expense,
      category: SpendingCategory.food,
      essentiality: Essentiality.essential,
      paymentMethod: PaymentMethod.debit,
      splits: const [
        TxSplit(
          id: 'sp-a',
          description: 'Mercearia',
          amountCents: 18000,
          category: SpendingCategory.food,
        ),
        TxSplit(
          id: 'sp-b',
          description: 'Itens de Saúde',
          amountCents: 5000,
          category: SpendingCategory.health,
        ),
      ],
    ),
    Transaction(
      id: 204,
      accountId: 'acct-card',
      date: DateTime(2026, 2, 25, 11, 0),
      description: 'Café da Praça Fictício',
      amountCents: -2400,
      kind: TxKind.expense,
      category: SpendingCategory.food,
      essentiality: Essentiality.flexible,
      paymentMethod: PaymentMethod.credit,
    ),
    Transaction(
      id: 205,
      accountId: 'acct-main',
      date: DateTime(2026, 3, 20, 10, 0),
      description: 'Transferência Interna Fictícia',
      amountCents: -50000,
      kind: TxKind.ownTransfer,
    ),
  ],
  bills: [
    CachedCardBill(
      accountId: 'acct-card',
      year: 2026,
      month: 3,
      closingDate: DateTime(2026, 3, 20),
      dueDate: DateTime(2026, 3, 28),
      totalCents: 16990,
      isOpen: true,
    ),
  ],
  connections: const [
    BankConnectionInfo(
      id: 'conn-1',
      provider: 'manual',
      externalItemId: 'ext-item-1',
      institutionName: 'Banco Aurora Fictício',
      brandColor: '#E84E10',
      status: BankConnectionStatus.upToDate,
    ),
  ],
  rules: const [
    UserRule(
      id: 'rule-1',
      merchantKey: 'cafe da praca ficticio',
      name: 'Café da Praça',
      explanation: 'Regra de teste fictícia',
      category: SpendingCategory.food,
      essentiality: Essentiality.flexible,
    ),
  ],
  adjustments: [
    TxAdjustment(
      id: 'adj-1',
      txId: 203,
      field: AdjustmentField.category,
      oldValue: 'other',
      newValue: 'health',
      reason: 'Ajuste inicial',
      timestamp: DateTime.utc(2026, 3, 19, 8, 0),
    ),
    TxAdjustment(
      id: 'adj-2',
      txId: 203,
      field: AdjustmentField.essentiality,
      oldValue: 'flexible',
      newValue: 'essential',
      reason: 'Segundo ajuste no mesmo lançamento',
      timestamp: DateTime.utc(2026, 3, 19, 8, 5),
    ),
  ],
  alerts: const [
    SyncAlertItem(
      id: 'alert-1',
      title: 'Sincronização fictícia',
      body: 'Tudo certo.',
      dateLabel: 'Hoje',
      targetKey: 'sync:aurora',
    ),
  ],
  transactionUuidById: const {201: 'uuid-201', 203: 'uuid-203'},
  pendingOutbox: [
    PendingOutboxMutation(
      id: 'ob-1',
      type: OutboxMutationType.cashEntry,
      createdAt: DateTime.utc(2026, 3, 28, 12, 10),
      localTxId: 203,
      payload: const {'description': 'Lançamento fictício'},
    ),
  ],
  budgets: const [
    Budget(
      id: 'b-food',
      category: SpendingCategory.food,
      limitCents: 150000,
      alertThreshold: 0.8,
    ),
  ],
  goals: [
    Goal(
      id: 'g-reserve',
      name: 'Reserva Fictícia',
      targetCents: 1000000,
      currentCents: 350000,
      targetDate: DateTime(2026, 12, 31),
    ),
  ],
  spendingAlertRules: const [
    SpendingAlertRule(
      id: 'sar-1',
      rawExpression: 'saude > 500',
      label: 'Teto saúde',
      thresholdCents: 50000,
      category: SpendingCategory.health,
      isActive: true,
    ),
  ],
  receiptConsentAccepted: true,
  splitsByTxId: const {
    202: [
      TxSplit(
        id: 'sp-a',
        description: 'Mercearia',
        amountCents: 18000,
        category: SpendingCategory.food,
      ),
    ],
  },
  profileAnswersJson: const {'currency': 'BRL', 'goal': 'reserve'},
  aiProviderConfig: const AiProviderConfig(
    provider: AiProviderKind.ollama,
    endpointUrl: 'http://localhost:11434',
    model: 'qwen2.5:3b',
  ),
);

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('granapaca_sqlcipher_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('DriftSqlCipherVaultDriver (ADR-031)', () {
    test(
      'activates SQLCipher with mandatory pragmas, encrypts DB at rest, '
      'isolates namespaces, and preserves full snapshot fidelity',
      () async {
        final keyStorage = InMemoryCacheStorage();
        final driver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: keyStorage,
        );
        addTearDown(driver.close);
        final vault = LocalVaultStore(driver: driver);

        expect(LocalVaultStore.isNativeSqlCipherSupported, isTrue);

        const localNs = LocalVaultStore.localDeviceNamespace;
        const serverNs = 'https://toca-a.exemplo.local';
        final sample = _buildFullSnapshot(localNs);

        await vault.saveSnapshot(
          sample,
          extensions: const {
            'sharedExpenses': {'enabled': true, 'count': 2},
          },
        );
        await vault.saveSnapshot(
          CachedSnapshot(
            serverUrl: serverNs,
            lastSyncedAt: DateTime.utc(2026, 3, 28, 13),
            banks: sample.banks,
            accounts: sample.accounts,
            transactions: [sample.transactions.first],
          ),
        );

        final diagnostics = await driver.readCipherDiagnostics(localNs);
        expect(diagnostics.isSqlCipherActive, isTrue);
        expect(diagnostics.cipherVersion, isNotEmpty);
        expect(diagnostics.journalMode.toLowerCase(), 'wal');
        expect(diagnostics.tempStore, 2);
        expect(diagnostics.cipherMemorySecurity, 1);
        expect(diagnostics.foreignKeys, 1);
        expect(diagnostics.integrityCheck.toLowerCase(), 'ok');
        expect(diagnostics.matchesMandatoryPolicy, isTrue);

        // Verify zero plaintext leakage across DB and WAL files.
        final localDbFile = driver.databaseFileForNamespace(localNs);
        expect(localDbFile.uri.pathSegments.last, 'local_vault.db');
        expect(await localDbFile.exists(), isTrue);

        for (final suffix in const ['', '-wal']) {
          final candidate = File('${localDbFile.path}$suffix');
          if (!await candidate.exists()) continue;
          final raw = await candidate.readAsBytes();
          if (raw.isEmpty) continue;
          if (suffix.isEmpty) {
            final header = latin1.decode(raw.take(16).toList());
            expect(header, isNot(equals('SQLite format 3\x00')));
          }
          final dump = latin1.decode(raw);
          expect(dump, isNot(contains('Hipermercado Vale Verde')));
          expect(dump, isNot(contains('Farmácia Central')));
          expect(dump, isNot(contains('GPACADB1')));
          expect(dump, isNot(contains('qwen2.5:3b')));
        }

        // Verify lossless roundtrip of all entities and unsorted digest order.
        final restored = await vault.loadBundle(
          localNs,
          bypassMemoryCache: true,
        );
        expect(restored, isNotNull);
        final rs = restored!.snapshot;
        expect(rs.serverUrl, localNs);
        expect(rs.syncCursor, 'cursor-abc-123');
        expect(rs.banks, hasLength(1));
        expect(rs.accounts, hasLength(2));
        expect(rs.transactions.map((t) => t.id).toList(), [
          203,
          201,
          202,
          204,
          205,
        ]);
        expect(rs.bills, hasLength(1));
        expect(rs.connections, hasLength(1));
        expect(rs.rules, hasLength(1));
        expect(rs.adjustments, hasLength(2));
        expect(rs.alerts, hasLength(1));
        expect(rs.transactionUuidById, {201: 'uuid-201', 203: 'uuid-203'});
        expect(rs.pendingOutbox, hasLength(1));
        expect(rs.budgets, hasLength(1));
        expect(rs.goals, hasLength(1));
        expect(rs.spendingAlertRules, hasLength(1));
        expect(rs.receiptConsentAccepted, isTrue);
        expect(rs.splitsByTxId[202], hasLength(1));
        expect(rs.profileAnswersJson['currency'], 'BRL');
        expect(rs.aiProviderConfig?.model, 'qwen2.5:3b');
        expect(restored.extensions['sharedExpenses']?['enabled'], isTrue);

        // Namespace wipe isolation.
        final serverDbFile = driver.databaseFileForNamespace(serverNs);
        expect(serverDbFile.uri.pathSegments.last, startsWith('offline_cache_'));
        expect(serverDbFile.path, isNot(equals(localDbFile.path)));
        await vault.wipeNamespace(serverNs);
        expect(await vault.hasVault(serverNs), isFalse);
        expect(await vault.hasVault(localNs), isTrue);
        expect(await vault.checkIntegrity(localNs), isTrue);
      },
    );

    test(
      'executes SQL-indexed queries with splits, null category, LIKE escaping, '
      'date ranges, spending filter, and pagination',
      () async {
        final driver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: InMemoryCacheStorage(),
        );
        addTearDown(driver.close);
        final vault = LocalVaultStore(driver: driver);
        const ns = LocalVaultStore.localDeviceNamespace;
        await vault.saveSnapshot(_buildFullSnapshot(ns));

        expect((await vault.findTransactionById(ns, 202))?.description,
            'Hipermercado Vale Verde');
        expect(await vault.findTransactionById(ns, 9999), isNull);

        // Split effective category index matches transaction 202 for health.
        final healthHits = await vault.queryTransactions(
          ns,
          const VaultTransactionQuery(
            category: SpendingCategory.health,
            filterByCategory: true,
          ),
        );
        expect(healthHits.map((t) => t.id).toList(), [203, 202]);

        // Null category filter matches income + internal transfer.
        final uncategorized = await vault.queryTransactions(
          ns,
          const VaultTransactionQuery(category: null, filterByCategory: true),
        );
        expect(uncategorized.map((t) => t.id).toList(), [205, 201]);

        // Date window + account + spendingOnly filter.
        final marchMainSpending = await vault.queryTransactions(
          ns,
          VaultTransactionQuery(
            accountId: 'acct-main',
            from: DateTime(2026, 3, 1),
            to: DateTime(2026, 4, 1),
            spendingOnly: true,
          ),
        );
        expect(marchMainSpending.map((t) => t.id).toList(), [202]);

        // Exact merchant key match.
        final byMerchant = await vault.queryTransactions(
          ns,
          const VaultTransactionQuery(
            exactMerchantKey: 'cafe da praca ficticio',
          ),
        );
        expect(byMerchant.map((t) => t.id).toList(), [204]);

        // Literal % and _ in merchantSearch are escaped rather than wildcards.
        final wildcardSearch = await vault.queryTransactions(
          ns,
          const VaultTransactionQuery(merchantSearch: '100%_promo'),
        );
        expect(wildcardSearch.map((t) => t.id).toList(), [203]);

        // Pagination offset and limit (including limit: 0).
        final paged = await vault.queryTransactions(
          ns,
          const VaultTransactionQuery(offset: 1, limit: 2),
        );
        expect(paged.map((t) => t.id).toList(), [203, 202]);

        final emptyPage = await vault.queryTransactions(
          ns,
          const VaultTransactionQuery(limit: 0),
        );
        expect(emptyPage, isEmpty);
      },
    );

    test(
      'rejects wrong encryption key, tampered ciphertext, and enforces PIN lock '
      'with RAM eviction',
      () async {
        final keyStorage = InMemoryCacheStorage();
        final driver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: keyStorage,
        );
        addTearDown(driver.close);
        final vault = LocalVaultStore(driver: driver);
        const ns = LocalVaultStore.localDeviceNamespace;
        await vault.saveSnapshot(_buildFullSnapshot(ns));

        // 1. Opening with a different 256-bit key fails closed.
        final wrongKey = Uint8List.fromList(List<int>.filled(32, 0xAB));
        final wrongDriver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          masterKey: wrongKey,
        );
        addTearDown(wrongDriver.close);
        await expectLater(
          () => wrongDriver.readBundle(ns, bypassMemoryCache: true),
          throwsA(isA<CacheIntegrityException>()),
        );
        expect(await wrongDriver.checkIntegrity(ns), isFalse);

        // 2. PIN wrap + lockInMemory evicts key and blocks reads until unlocked.
        await driver.protectWithPin('482610', iterations: 1200);
        expect(await driver.hasPinWrappedKey(), isTrue);
        driver.lockInMemory();
        expect(driver.hasUnlockedSession, isFalse);

        await expectLater(
          () => vault.loadBundle(ns),
          throwsA(isA<CacheIntegrityException>()),
        );
        expect(await driver.unlockWithPin('000000'), isFalse);
        expect(driver.hasUnlockedSession, isFalse);

        expect(await driver.unlockWithPin('482610'), isTrue);
        expect(driver.hasUnlockedSession, isTrue);
        expect((await vault.loadSnapshot(ns))?.transactions, hasLength(5));

        // 3. Corrupting the ciphertext on disk breaks integrity checks.
        await driver.close();
        final dbFile = driver.databaseFileForNamespace(ns);
        final bytes = Uint8List.fromList(await dbFile.readAsBytes());
        final targetOffset = bytes.length > 4100 ? 4100 : bytes.length - 1;
        bytes[targetOffset] ^= 0xFF;
        await dbFile.writeAsBytes(bytes, flush: true);

        final tamperedDriver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: keyStorage,
        );
        addTearDown(tamperedDriver.close);
        expect(await tamperedDriver.unlockWithPin('482610'), isTrue);
        expect(await tamperedDriver.checkIntegrity(ns), isFalse);
      },
    );

    test(
      'migrates legacy EncryptedCacheStore atomically into SQLCipher, '
      'rolls back on fault/FK violation, and stays idempotent',
      () async {
        final legacyStorage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final legacyCache = EncryptedCacheStore(
          storage: legacyStorage,
          keyStorage: keyStorage,
        );
        final sqlDriver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: keyStorage,
        );
        addTearDown(sqlDriver.close);
        final targetVault = LocalVaultStore(driver: sqlDriver);
        const migration = VaultMigrationService();
        const ns = LocalVaultStore.localDeviceNamespace;

        final legacySnapshot = _buildFullSnapshot(ns);
        await legacyCache.saveSnapshot(legacySnapshot);

        // 1. Pre-commit fault keeps legacy snapshot intact with no DB file created.
        await expectLater(
          () => migration.migrateNamespace(
            legacyCache: legacyCache,
            targetVault: targetVault,
            onBeforeCommitFault: () =>
                throw StateError('Falha simulada antes do commit'),
          ),
          throwsStateError,
        );
        expect(await targetVault.hasVault(ns), isFalse);
        expect(await legacyCache.hasLocalVault(), isTrue);

        // 2. Clean migration succeeds with verified integrity and counts.
        final first = await migration.migrateNamespace(
          legacyCache: legacyCache,
          targetVault: targetVault,
        );
        expect(first.status, VaultMigrationStatus.migrated);
        expect(first.dbFileKey, 'local_vault.db');
        expect(first.migratedBanks, 1);
        expect(first.migratedAccounts, 2);
        expect(first.migratedTransactions, 5);
        expect(await targetVault.checkIntegrity(ns), isTrue);
        expect(await legacyCache.hasLocalVault(), isTrue);

        // 3. Re-running migration is idempotent and can safely wipe legacy when asked.
        final second = await migration.migrateNamespace(
          legacyCache: legacyCache,
          targetVault: targetVault,
          deleteLegacyOnSuccess: true,
        );
        expect(second.status, VaultMigrationStatus.alreadyMigrated);
        expect(await legacyCache.hasLocalVault(), isFalse);

        // 4. Mid-transaction FK violation rolls back and preserves prior valid DB.
        final invalidSnapshot = CachedSnapshot(
          serverUrl: ns,
          lastSyncedAt: DateTime.utc(2026, 3, 29),
          banks: const [],
          accounts: const [],
          transactions: [legacySnapshot.transactions.first],
        );
        await expectLater(
          () => targetVault.saveSnapshot(invalidSnapshot),
          throwsA(isA<CacheIntegrityException>()),
        );
        final stillIntact = await targetVault.loadSnapshot(ns);
        expect(stillIntact?.transactions, hasLength(5));
        expect(await targetVault.checkIntegrity(ns), isTrue);
      },
    );

    test(
      'keeps safe InMemoryVaultDriver fallback on Web stub and test factory default',
      () async {
        expect(web_stub.isDriftSqlCipherSupported, isFalse);
        final webDriver = web_stub.createPlatformSqlCipherVaultDriver();
        expect(webDriver, isA<InMemoryVaultDriver>());
        expect(webDriver.isPersistent, isFalse);

        final defaultTestVault = LocalVaultStore.sqlCipher();
        expect(defaultTestVault.driver, isA<InMemoryVaultDriver>());
        expect(defaultTestVault.driver.isPersistent, isFalse);

        final explicitNativeVault = LocalVaultStore.sqlCipher(
          baseDirectoryPath: tempDir.path,
          keyStorage: InMemoryCacheStorage(),
        );
        expect(explicitNativeVault.driver, isA<DriftSqlCipherVaultDriver>());
        await (explicitNativeVault.driver as DriftSqlCipherVaultDriver).close();
      },
    );

    test(
      'omits empty splitsByTxId entries consistently and prevents lockInMemory '
      'races from repopulating RAM key or leaving orphan DB files',
      () async {
        // 1. Empty splitsByTxId list does not break integrity digest on readback.
        final driver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: InMemoryCacheStorage(),
        );
        addTearDown(driver.close);
        final vault = LocalVaultStore(driver: driver);
        const ns = LocalVaultStore.localDeviceNamespace;
        final base = _buildFullSnapshot(ns);
        await vault.saveSnapshot(
          CachedSnapshot(
            serverUrl: ns,
            lastSyncedAt: base.lastSyncedAt,
            banks: base.banks,
            accounts: base.accounts,
            transactions: base.transactions,
            splitsByTxId: const {202: [], 203: []},
          ),
        );
        expect(await vault.checkIntegrity(ns), isTrue);
        final readBack = await vault.loadSnapshot(ns);
        expect(readBack?.splitsByTxId, isEmpty);

        // 2. Race: lockInMemory() during async keyStorage read/write never
        //    repopulates _masterKey or leaves an orphan DB file.
        final raceKeyStorage = _HookedKeyStorage();
        final raceDir = Directory('${tempDir.path}${Platform.pathSeparator}race');
        final raceDriver = DriftSqlCipherVaultDriver(
          baseDirectory: raceDir,
          keyStorage: raceKeyStorage,
        );
        addTearDown(raceDriver.close);
        final raceVault = LocalVaultStore(driver: raceDriver);

        // Race during _resolveOrCreateUnwrappedKey (writeBundleAtomic on new ns)
        raceKeyStorage.onNextRead = raceDriver.lockInMemory;
        await expectLater(
          () => raceVault.saveSnapshot(_buildFullSnapshot(ns)),
          throwsA(isA<CacheIntegrityException>()),
        );
        expect(raceDriver.hasUnlockedSession, isFalse);
        expect(await raceVault.hasVault(ns), isFalse);

        // Race during protectWithPin writeBytes (unwrapped key creation)
        raceKeyStorage.onNextRead = null;
        raceKeyStorage.onNextWrite = raceDriver.lockInMemory;
        await expectLater(
          () => raceDriver.protectWithPin('135790', iterations: 1200),
          throwsA(isA<CacheIntegrityException>()),
        );
        expect(raceDriver.hasUnlockedSession, isFalse);

        // Configure PIN cleanly, then race lockInMemory during unlockWithPin
        raceKeyStorage.onNextWrite = null;
        await raceDriver.protectWithPin('135790', iterations: 1200);
        raceDriver.lockInMemory();
        expect(raceDriver.hasUnlockedSession, isFalse);
        raceKeyStorage.onNextRead = raceDriver.lockInMemory;
        expect(await raceDriver.unlockWithPin('135790'), isFalse);
        expect(raceDriver.hasUnlockedSession, isFalse);

        // Subsequent normal unlock still works cleanly.
        expect(await raceDriver.unlockWithPin('135790'), isTrue);
        expect(raceDriver.hasUnlockedSession, isTrue);
      },
    );
  });
}

class _HookedKeyStorage implements CacheStorage {
  final InMemoryCacheStorage _inner = InMemoryCacheStorage();
  void Function()? onNextRead;
  void Function()? onNextWrite;

  @override
  Future<Uint8List?> readBytes(String key) async {
    final value = await _inner.readBytes(key);
    final hook = onNextRead;
    onNextRead = null;
    hook?.call();
    return value;
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    await _inner.writeBytes(key, data);
    final hook = onNextWrite;
    onNextWrite = null;
    hook?.call();
  }

  @override
  Future<void> delete(String key) => _inner.delete(key);

  @override
  Future<void> deleteAll() => _inner.deleteAll();
}
