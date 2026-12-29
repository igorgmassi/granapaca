import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/app_lock_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

class _ThrowingReadKeyStorage extends InMemoryCacheStorage {
  bool throwOnWrappedRead = false;
  Completer<void>? readGate;

  @override
  Future<Uint8List?> readBytes(String key) async {
    if (readGate != null && key == EncryptedCacheStore.wrappedDekKey) {
      await readGate!.future;
    }
    if (throwOnWrappedRead && key == EncryptedCacheStore.wrappedDekKey) {
      throw StateError('Simulated keystore read error');
    }
    return super.readBytes(key);
  }
}

void main() {
  group('Issue #241 fail-closed PIN unlock & localDevice RAM wipe on lock', () {
    test('lockNow in localDevice clears sensitive state from RAM and valid PIN restores it intact', () async {
      final dataStorage = InMemoryCacheStorage();
      final keyStorage = InMemoryCacheStorage();
      final lock = AppLockController(hashIterations: 1200);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        ),
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      await state.startLocalDeviceMode(
        initialBankName: 'Banco Aurora Fictício',
        initialAccountName: 'Conta Principal',
        openingBalanceCents: 150000,
      );
      final checking = state.originalDataset.accounts.firstWhere(
        (a) => a.name == 'Conta Principal',
      );
      await state.addManualTransaction(
        description: 'Supermercado Local Sensível',
        amountCents: -23000,
        date: DateTime(2026, 3, 20),
        accountId: checking.id,
        paymentMethod: PaymentMethod.debit,
        category: SpendingCategory.food,
      );
      state.upsertBudget(
        category: SpendingCategory.food,
        limitCents: 100000,
      );
      state.addGoal(
        name: 'Reserva de Emergência',
        targetCents: 500000,
        currentCents: 120000,
      );
      await state.flushLocalPersistence();

      await lock.configurePin('135790');
      expect(state.effectiveTransactions, hasLength(1));
      expect(state.budgets, hasLength(1));
      expect(state.goals, hasLength(1));

      lock.lockNow();
      expect(lock.isLocked, isTrue);
      expect(state.encryptedCache.hasUnlockedKeyInMemory, isFalse);
      expect(state.effectiveTransactions, isEmpty);
      expect(state.budgets, isEmpty);
      expect(state.goals, isEmpty);

      expect(lock.verifyPin('135790'), isTrue);
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (state.effectiveTransactions.isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(lock.isLocked, isFalse);
      expect(state.effectiveTransactions, hasLength(1));
      expect(
        state.effectiveTransactions.single.original.description,
        'Supermercado Local Sensível',
      );
      expect(state.budgets, hasLength(1));
      expect(state.goals, hasLength(1));
    });

    test('corrupted wrapped_dek.enc fails closed and keeps AppLock locked with pt-BR notice', () async {
      final dataStorage = InMemoryCacheStorage();
      final keyStorage = InMemoryCacheStorage();
      final lock = AppLockController(hashIterations: 1200);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        ),
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      await state.startLocalDeviceMode();
      await lock.configurePin('246810');
      lock.lockNow();

      await keyStorage.writeBytes(
        EncryptedCacheStore.wrappedDekKey,
        Uint8List.fromList([1, 2, 3, 4, 5]),
      );

      lock.verifyPin('246810');
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (!lock.isLocked && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(lock.isLocked, isTrue);
      expect(lock.requiresPinToUnlock, isTrue);
      expect(lock.unlockErrorNotice, isNotNull);
      expect(lock.unlockErrorNotice, contains('bloqueado por segurança'));
      expect(state.encryptedCache.hasUnlockedKeyInMemory, isFalse);
      expect(state.effectiveTransactions, isEmpty);
    });

    testWidgets('throwing unlockWithPin fails closed and renders notice in AppLockScreen', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dataStorage = InMemoryCacheStorage();
      final keyStorage = _ThrowingReadKeyStorage();
      late AppLockController lock;
      late AppState state;

      await tester.runAsync(() async {
        lock = AppLockController(hashIterations: 1200);
        state = AppState(
          preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
          encryptedCache: EncryptedCacheStore(
            storage: dataStorage,
            keyStorage: keyStorage,
          ),
          appLock: lock,
          initialMode: AppMode.localDevice,
        );
        await state.startLocalDeviceMode();
        await lock.configurePin('112233');
        lock.lockNow();
        keyStorage.throwOnWrappedRead = true;

        lock.verifyPin('112233');
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (!lock.isLocked && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      addTearDown(state.dispose);

      expect(lock.isLocked, isTrue);
      expect(lock.unlockErrorNotice, isNotNull);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: AppLockScreen(controller: lock),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('app_lock_error')), findsOneWidget);
      expect(find.textContaining('bloqueado por segurança'), findsOneWidget);
    });

    test('verifyPinAsync keeps isLocked true on missing wrapped_dek.enc and vault handler false', () async {
      final dataStorage = InMemoryCacheStorage();
      final keyStorage = InMemoryCacheStorage();
      final lock = AppLockController(hashIterations: 1200);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        ),
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      await state.startLocalDeviceMode();
      await lock.configurePin('334455');
      lock.lockNow();
      await keyStorage.delete(EncryptedCacheStore.wrappedDekKey);

      final lockedTransitions = <bool>[];
      lock.addListener(() => lockedTransitions.add(lock.isLocked));

      final missingOk = await lock.verifyPinAsync('334455');
      expect(missingOk, isFalse);
      expect(lock.isLocked, isTrue);
      expect(lockedTransitions.contains(false), isFalse);
      expect(lock.unlockErrorNotice, contains('ausente'));

      await lock.configurePin('334455');
      state.registerVaultLifecycle(
        onPinUnlock: (_) async => false,
        onWipe: ({required serverOnly}) async {},
      );
      lock.lockNow();
      lockedTransitions.clear();

      final handlerFalseOk = await lock.verifyPinAsync('334455');
      expect(handlerFalseOk, isFalse);
      expect(lock.isLocked, isTrue);
      expect(lockedTransitions.contains(false), isFalse);
    });

    test('resetAndDisable during in-flight unlock prevents stale failure from re-locking', () async {
      final dataStorage = InMemoryCacheStorage();
      final keyStorage = _ThrowingReadKeyStorage();
      final lock = AppLockController(hashIterations: 1200);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        ),
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      await state.startLocalDeviceMode();
      await lock.configurePin('556677');
      lock.lockNow();

      keyStorage.readGate = Completer<void>();
      keyStorage.throwOnWrappedRead = true;
      final unlockFuture = lock.verifyPinAsync('556677');
      await lock.resetAndDisable();
      keyStorage.readGate!.complete();

      expect(await unlockFuture, isFalse);
      expect(lock.isEnabled, isFalse);
      expect(lock.isLocked, isFalse);
    });

    test('lockNow during in-flight loadSnapshot aborts restore and leaves RAM empty', () async {
      final dataStorage = _GatedReadDataStorage();
      final keyStorage = InMemoryCacheStorage();
      final lock = AppLockController(hashIterations: 1200);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        ),
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      await state.startLocalDeviceMode(
        initialBankName: 'Banco Aurora Fictício',
        initialAccountName: 'Conta Corrente',
      );
      final acct = state.originalDataset.accounts.firstWhere(
        (a) => a.name == 'Conta Corrente',
      );
      await state.addManualTransaction(
        description: 'Compra Em Trânsito',
        amountCents: -9900,
        date: DateTime(2026, 3, 25),
        accountId: acct.id,
        paymentMethod: PaymentMethod.debit,
        category: SpendingCategory.food,
      );
      await state.flushLocalPersistence();
      await lock.configurePin('667788');
      lock.lockNow();
      expect(state.effectiveTransactions, isEmpty);

      dataStorage.readGate = Completer<void>();
      final unlockFuture = lock.verifyPinAsync('667788');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      lock.lockNow();
      dataStorage.readGate!.complete();

      expect(await unlockFuture, isFalse);
      expect(lock.isLocked, isTrue);
      expect(state.effectiveTransactions, isEmpty);
    });
  });
}

class _GatedReadDataStorage extends InMemoryCacheStorage {
  Completer<void>? readGate;

  @override
  Future<Uint8List?> readBytes(String key) async {
    if (readGate != null && key == EncryptedCacheStore.localVaultKey) {
      await readGate!.future;
    }
    return super.readBytes(key);
  }
}
