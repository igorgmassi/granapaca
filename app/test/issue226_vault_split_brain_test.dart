import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/shared_expenses.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/vault_and_shared_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/drift_vault_driver_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/gpaca_backup_codec.dart';
import 'package:granapaca/storage/local_vault_store.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('issue226_vault_split_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Issue #226 single source of truth vault (no split-brain)', () {
    test('AppState and VaultAndSharedController share the exact same SQLCipher vault with zero local_vault.enc dual writes', () async {
      final legacyStorage = InMemoryCacheStorage();
      final sharedKeyStorage = InMemoryCacheStorage();
      final sharedPrefs = InMemoryPreferencesStore();
      final legacyCache1 = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      final vault1 = LocalVaultStore.sqlCipher(
        baseDirectoryPath: tempDir.path,
        keyStorage: sharedKeyStorage,
      );
      final state1 = AppState(
        preferencesStore: sharedPrefs,
        encryptedCache: legacyCache1,
        localVaultStore: vault1,
        initialMode: AppMode.localDevice,
      );
      final ctrl1 = VaultAndSharedController(state1);
      expect(identical(ctrl1.localVaultStore, vault1), isTrue);

      await state1.startLocalDeviceMode(
        initialBankName: 'Banco Aurora Fictício',
        initialAccountName: 'Conta Corrente',
        openingBalanceCents: 200000,
      );
      final checking = state1.originalDataset.accounts.firstWhere(
        (a) => a.kind == AccountKind.checking,
      );
      await state1.addManualTransaction(
        description: 'Supermercado Sintético',
        amountCents: -14500,
        date: DateTime(2026, 3, 25),
        accountId: checking.id,
        paymentMethod: PaymentMethod.debit,
        category: SpendingCategory.food,
      );
      await ctrl1.setSharedExpensesEnabled(true);
      await ctrl1.addSharedExpense(
        description: 'Internet Residencial Fictícia',
        amountCents: 12000,
        date: DateTime(2026, 3, 25),
        payerId: sharedParticipantAId,
      );
      await state1.flushLocalPersistence();

      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isFalse,
      );
      expect(
        await vault1.hasVault(LocalVaultStore.localDeviceNamespace),
        isTrue,
      );

      final armoredBackup = await ctrl1.exportGpacaArmored(
        passphrase: 'senha-teste-gpaca-226',
        iterations: GpacaBackupCodec.minTestIterations,
        allowTestIterations: true,
      );
      await ctrl1.disposeAsync();
      state1.dispose();
      await vault1.close();

      final vault2 = LocalVaultStore.sqlCipher(
        baseDirectoryPath: tempDir.path,
        keyStorage: sharedKeyStorage,
      );
      final legacyCache2 = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      final state2 = AppState(
        preferencesStore: sharedPrefs,
        encryptedCache: legacyCache2,
        localVaultStore: vault2,
        initialMode: AppMode.localDevice,
      );
      final ctrl2 = VaultAndSharedController(state2);
      addTearDown(() async {
        await ctrl2.disposeAsync();
        state2.dispose();
        await vault2.close();
      });

      await state2.initialize();
      await ctrl2.ensureHydrated(force: true);
      expect(
        state2.originalDataset.transactions.any(
          (t) => t.description == 'Supermercado Sintético' && t.amountCents == -14500,
        ),
        isTrue,
      );
      expect(ctrl2.sharedExpenses.entries, hasLength(1));
      expect(
        ctrl2.sharedExpenses.entries.single.description,
        'Internet Residencial Fictícia',
      );

      await state2.startLocalDeviceMode();
      expect(state2.originalDataset.transactions, isEmpty);
      await ctrl2.restoreGpacaArmored(
        armoredInput: armoredBackup,
        passphrase: 'senha-teste-gpaca-226',
        allowTestIterations: true,
      );
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isFalse,
      );
      expect(
        state2.originalDataset.transactions.any(
          (t) => t.description == 'Supermercado Sintético',
        ),
        isTrue,
      );
      expect(ctrl2.sharedExpenses.entries, hasLength(1));
    });

    test('migrates PIN-wrapped legacy local_vault.enc before unlock hydration, removes legacy file, and supports PIN rotation/removal/reset', () async {
      final legacyStorage = InMemoryCacheStorage();
      final sharedKeyStorage = InMemoryCacheStorage();
      final legacyCache = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      await legacyCache.saveSnapshot(
        CachedSnapshot(
          serverUrl: LocalVaultStore.localDeviceNamespace,
          lastSyncedAt: DateTime.utc(2026, 3, 28, 12, 0),
          banks: const [Bank('b1', 'Banco Legado')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta Legada',
              kind: AccountKind.checking,
              openingBalanceCents: 90000,
            ),
          ],
          transactions: [
            Transaction(
              id: 77,
              accountId: 'a1',
              date: DateTime(2026, 3, 18),
              description: 'Farmácia Legada Fictícia',
              amountCents: -6500,
              kind: TxKind.expense,
              category: SpendingCategory.health,
            ),
          ],
        ),
      );
      await legacyCache.protectWithPin('135790', iterations: 1200);
      legacyCache.lockInMemory();
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isTrue,
      );

      final prefs = InMemoryPreferencesStore();
      final lock = AppLockController(
        preferencesStore: prefs,
        hashIterations: 1200,
      );
      await lock.configurePin('135790');
      final vault = LocalVaultStore.sqlCipher(
        baseDirectoryPath: tempDir.path,
        keyStorage: sharedKeyStorage,
      );
      final state = AppState(
        preferencesStore: prefs,
        encryptedCache: EncryptedCacheStore(
          storage: legacyStorage,
          keyStorage: sharedKeyStorage,
        ),
        localVaultStore: vault,
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      final ctrl = VaultAndSharedController(state);
      addTearDown(() async {
        await ctrl.disposeAsync();
        state.dispose();
        await vault.close();
      });

      lock.lockNow();
      expect(vault.hasUnlockedSession, isFalse);

      expect(lock.verifyPin('135790'), isTrue);
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while ((state.originalDataset.transactions.isEmpty || !ctrl.isHydrated) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ctrl.isHydrated, isTrue);
      expect(
        state.originalDataset.transactions.any(
          (t) => t.description == 'Farmácia Legada Fictícia',
        ),
        isTrue,
      );
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isFalse,
      );

      await lock.disableLock();
      expect(await vault.hasPinWrappedKey(), isFalse);
      expect(
        await sharedKeyStorage.readBytes(EncryptedCacheStore.wrappedDekKey),
        isNull,
      );
      expect(
        await sharedKeyStorage.readBytes(EncryptedCacheStore.deviceKeyName),
        hasLength(32),
      );

      await lock.configurePin('246810');
      expect(await vault.hasPinWrappedKey(), isTrue);
      expect(
        await sharedKeyStorage.readBytes(EncryptedCacheStore.deviceKeyName),
        isNull,
      );

      await state.resetLocalVaultAfterForgottenPin();
      expect(await vault.hasPinWrappedKey(), isFalse);
      expect(state.originalDataset.transactions, isEmpty);
      expect(
        await vault.hasVault(LocalVaultStore.localDeviceNamespace),
        isTrue,
      );
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isFalse,
      );
    });

    test('persisting extensions before migration never marks migratedFromLegacy true or drops legacy data', () async {
      final legacyStorage = InMemoryCacheStorage();
      final sharedKeyStorage = InMemoryCacheStorage();
      final legacyCache = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      await legacyCache.saveSnapshot(
        CachedSnapshot(
          serverUrl: LocalVaultStore.localDeviceNamespace,
          lastSyncedAt: DateTime.utc(2026, 3, 28, 12, 0),
          banks: const [Bank('b1', 'Banco Legado')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta Legada',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 88,
              accountId: 'a1',
              date: DateTime(2026, 3, 19),
              description: 'Mercado Pré-Migração',
              amountCents: -5100,
              kind: TxKind.expense,
              category: SpendingCategory.food,
            ),
          ],
        ),
      );

      final vault = LocalVaultStore.sqlCipher(
        baseDirectoryPath: tempDir.path,
        keyStorage: sharedKeyStorage,
      );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: legacyCache,
        localVaultStore: vault,
        initialMode: AppMode.localDevice,
      );
      final ctrl = VaultAndSharedController(state);
      addTearDown(() async {
        await ctrl.disposeAsync();
        state.dispose();
        await vault.close();
      });

      await ctrl.setSharedExpensesEnabled(true);
      final preMigrationBundle = await vault.loadBundle(
        LocalVaultStore.localDeviceNamespace,
      );
      expect(preMigrationBundle?.migratedFromLegacy, isFalse);
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isTrue,
      );

      final restored = await state.restoreLocalDeviceFromCache();
      expect(restored, isTrue);
      expect(
        state.originalDataset.transactions.any(
          (t) => t.description == 'Mercado Pré-Migração',
        ),
        isTrue,
      );
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isFalse,
      );
    });

    test('startLocalDeviceMode removes stale legacy enc and attach/detach keeps previous vault open', () async {
      final legacyStorage = InMemoryCacheStorage();
      final sharedKeyStorage = InMemoryCacheStorage();
      final legacyCache = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      await legacyCache.saveSnapshot(
        CachedSnapshot(
          serverUrl: LocalVaultStore.localDeviceNamespace,
          lastSyncedAt: DateTime.utc(2026, 1, 1, 12, 0),
          banks: const [Bank('old', 'Banco Antigo')],
          accounts: const [
            Account(
              id: 'old-a',
              bankId: 'old',
              name: 'Conta Antiga',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 99,
              accountId: 'old-a',
              date: DateTime(2026, 1, 1),
              description: 'Registro Antigo',
              amountCents: -1000,
              kind: TxKind.expense,
              category: SpendingCategory.other,
            ),
          ],
        ),
      );

      final vaultA = LocalVaultStore.sqlCipher(
        baseDirectoryPath: '${tempDir.path}/a',
        keyStorage: sharedKeyStorage,
      );
      final vaultB = LocalVaultStore.sqlCipher(
        baseDirectoryPath: '${tempDir.path}/b',
        keyStorage: sharedKeyStorage,
      );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: legacyCache,
        localVaultStore: vaultA,
        initialMode: AppMode.localDevice,
      );
      addTearDown(() async {
        state.dispose();
        await vaultA.close();
        await vaultB.close();
      });

      final prev = state.attachPrimaryVault(vaultB);
      expect(identical(prev, vaultA), isTrue);
      state.detachPrimaryVault(vaultB, restoreTo: prev);
      expect(identical(state.primaryVault, vaultA), isTrue);

      await state.startLocalDeviceMode();
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isFalse,
      );
      final restored = await state.restoreLocalDeviceFromCache();
      expect(restored, isTrue);
      expect(state.originalDataset.transactions, isEmpty);
    });

    test('removePinProtection rolls back device_cache.key if lockInMemory races before wrapped_dek delete', () async {
      final keyStorage = _LockOnWriteKeyStorage();
      final driver = DriftSqlCipherVaultDriver(
        baseDirectory: Directory('${tempDir.path}/race'),
        keyStorage: keyStorage,
      );
      addTearDown(driver.close);
      await driver.protectWithPin('135790', iterations: 1200);
      expect(await driver.hasPinWrappedKey(), isTrue);
      keyStorage.onDeviceKeyWrite = driver.lockInMemory;

      await expectLater(
        driver.removePinProtection(),
        throwsA(isA<CacheIntegrityException>()),
      );
      expect(
        await keyStorage.readBytes(EncryptedCacheStore.wrappedDekKey),
        isNotNull,
      );
      expect(
        await keyStorage.readBytes(EncryptedCacheStore.deviceKeyName),
        isNull,
      );
    });

    test('Web EncryptedCacheVaultDriver persists extensions without duplicating financial transactions into local_vault.db', () async {
      final webStorage = InMemoryCacheStorage();
      final webKeyStorage = InMemoryCacheStorage();
      final webCache = EncryptedCacheStore(
        storage: webStorage,
        keyStorage: webKeyStorage,
      );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: webCache,
        initialMode: AppMode.localDevice,
      );
      final webCtrl = VaultAndSharedController(
        state,
        nativeSqlCipherSupported: false,
      );
      addTearDown(() async {
        await webCtrl.disposeAsync();
        state.dispose();
      });

      await state.startLocalDeviceMode(
        initialBankName: 'Banco Web Fictício',
        initialAccountName: 'Conta Web',
      );
      final acct = state.originalDataset.accounts.firstWhere(
        (a) => a.kind == AccountKind.checking,
      );
      await state.addManualTransaction(
        description: 'Café Web Sintético',
        amountCents: -1800,
        date: DateTime(2026, 3, 25),
        accountId: acct.id,
        paymentMethod: PaymentMethod.debit,
        category: SpendingCategory.food,
      );
      await webCtrl.setSharedExpensesEnabled(true);
      await webCtrl.addSharedExpense(
        description: 'Água Web',
        amountCents: 9000,
        date: DateTime(2026, 3, 25),
        payerId: sharedParticipantAId,
      );
      await state.flushLocalPersistence();

      expect(
        webStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isTrue,
      );
      final extBundle = await webCtrl.localVaultStore.loadBundle(
        LocalVaultStore.localDeviceNamespace,
      );
      expect(extBundle, isNotNull);
      expect(extBundle!.snapshot.transactions, isEmpty);
      expect(extBundle.extensions.containsKey('sharedExpenses'), isTrue);
    });

    test('server mode migrates offline_snapshot.enc into SQLCipher and deletes legacy file', () async {
      final legacyStorage = InMemoryCacheStorage();
      final sharedKeyStorage = InMemoryCacheStorage();
      const serverUrl = 'https://toca-teste.local';
      final legacyCache = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      await legacyCache.saveSnapshot(
        CachedSnapshot(
          serverUrl: serverUrl,
          lastSyncedAt: DateTime.utc(2026, 3, 27, 10, 0),
          banks: const [Bank('srv-b', 'Banco Servidor')],
          accounts: const [
            Account(
              id: 'srv-a',
              bankId: 'srv-b',
              name: 'Conta Servidor',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 501,
              accountId: 'srv-a',
              date: DateTime(2026, 3, 26),
              description: 'Compra Servidor Sintética',
              amountCents: -4200,
              kind: TxKind.expense,
              category: SpendingCategory.shopping,
            ),
          ],
        ),
      );
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.snapshotKey),
        isTrue,
      );

      final vault = LocalVaultStore.sqlCipher(
        baseDirectoryPath: '${tempDir.path}/srv',
        keyStorage: sharedKeyStorage,
      );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: legacyCache,
        localVaultStore: vault,
        initialMode: AppMode.server,
        initialServerUrl: serverUrl,
      );
      addTearDown(() async {
        state.dispose();
        await vault.close();
      });

      final restored = await state.restoreFromEncryptedCache(markOffline: true);
      expect(restored, isTrue);
      expect(
        state.originalDataset.transactions.any(
          (t) => t.description == 'Compra Servidor Sintética',
        ),
        isTrue,
      );
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.snapshotKey),
        isFalse,
      );
      expect(await vault.hasVault(serverUrl), isTrue);
    });

    test('startLocalDeviceMode preserves legacy local_vault.enc if SQLCipher persist fails', () async {
      final legacyStorage = InMemoryCacheStorage();
      final sharedKeyStorage = InMemoryCacheStorage();
      final legacyCache = EncryptedCacheStore(
        storage: legacyStorage,
        keyStorage: sharedKeyStorage,
      );
      await legacyCache.saveSnapshot(
        CachedSnapshot(
          serverUrl: LocalVaultStore.localDeviceNamespace,
          lastSyncedAt: DateTime.utc(2026, 3, 28, 12, 0),
          banks: const [Bank('b1', 'Banco Protegido')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta Protegida',
              kind: AccountKind.checking,
            ),
          ],
          transactions: const [],
        ),
      );
      await legacyCache.protectWithPin('135790', iterations: 1200);
      legacyCache.lockInMemory();

      final vault = LocalVaultStore.sqlCipher(
        baseDirectoryPath: '${tempDir.path}/fail-persist',
        keyStorage: sharedKeyStorage,
      );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: legacyCache,
        localVaultStore: vault,
        initialMode: AppMode.localDevice,
      );
      addTearDown(() async {
        state.dispose();
        await vault.close();
      });

      await state.startLocalDeviceMode();
      expect(state.lastPersistenceError, isNotNull);
      expect(
        legacyStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
        isTrue,
      );
    });
  });
}

class _LockOnWriteKeyStorage extends InMemoryCacheStorage {
  void Function()? onDeviceKeyWrite;

  @override
  Future<void> writeBytes(String key, data) async {
    await super.writeBytes(key, data);
    if (key == EncryptedCacheStore.deviceKeyName) {
      onDeviceKeyWrite?.call();
    }
  }
}
