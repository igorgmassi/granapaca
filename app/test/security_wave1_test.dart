import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/api/http_transport_io.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/main.dart';
import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/screens/app_lock_screen.dart';
import 'package:granapaca/screens/app_shell.dart';
import 'package:granapaca/screens/bank_detail_screen.dart';
import 'package:granapaca/screens/connections_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/preferences_store_io.dart';
import 'package:granapaca/storage/cache_storage_base.dart';
import 'package:granapaca/storage/cache_storage_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/pure_crypto.dart';

class _StubHttpTransport extends HttpTransport {
  _StubHttpTransport(this._handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  _handler;
  final List<HttpTransportRequest> requests = [];

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) {
    requests.add(request);
    return _handler(request);
  }
}

class _FakeBiometricAuth implements BiometricAuthenticator {
  _FakeBiometricAuth({
    this.available = true,
    this.result = BiometricAuthResult.authenticated,
  });

  bool available;
  BiometricAuthResult result;
  int authenticateCalls = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<BiometricAuthResult> authenticate({
    required String localizedReason,
  }) async {
    authenticateCalls++;
    return result;
  }
}

class _FailingWriteCacheStorage extends InMemoryCacheStorage {
  bool failWrites = false;

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    if (failWrites) {
      throw const FileSystemException('Disk full');
    }
    return super.writeBytes(key, data);
  }
}

AuthTokens _sampleTokens({
  String accessToken = 'access-1',
  String refreshToken = 'refresh-1',
}) => AuthTokens(
  accessToken: accessToken,
  refreshToken: refreshToken,
  expiresAt: DateTime(2030, 1, 1),
  sessionId: 'sess-1',
  owner: const OwnerSummary(
    id: 'own-1',
    householdId: 'hh-1',
    email: 'bia@exemplo.local',
    displayName: 'Bia',
  ),
);

CachedSnapshot _sampleServerSnapshot(String serverUrl) => CachedSnapshot(
  serverUrl: serverUrl,
  lastSyncedAt: DateTime(2026, 3, 28, 12, 0),
  syncCursor: 'cur-wave1',
  banks: const [Bank('bank-srv-1', 'Banco Servidor')],
  accounts: const [
    Account(
      id: 'acc-srv-1',
      bankId: 'bank-srv-1',
      name: 'Conta Corrente',
      kind: AccountKind.checking,
      openingBalanceCents: 350000,
    ),
  ],
  transactions: [
    Transaction(
      id: stableTransactionId('11111111-1111-1111-1111-111111111111'),
      accountId: 'acc-srv-1',
      date: DateTime(2026, 3, 25),
      description: 'Supermercado Seguro',
      amountCents: -14500,
      kind: TxKind.expense,
      category: SpendingCategory.food,
      essentiality: Essentiality.essential,
    ),
  ],
  transactionUuidById: {
    stableTransactionId('11111111-1111-1111-1111-111111111111'):
        '11111111-1111-1111-1111-111111111111',
  },
);

Future<void> _enterPinDigits(WidgetTester tester, String pin) async {
  for (final digit in pin.split('')) {
    await tester.tap(find.byKey(Key('pin_key_$digit')));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  group('CRIT-01 AppLock overlay covers pushed routes & modals', () {
    testWidgets(
      'locking after inactivity hides pushed BankDetailScreen above root and '
      'restores it only after valid PIN unlock',
      (tester) async {
        var now = DateTime(2026, 3, 28, 10, 0, 0);
        final prefs = InMemoryPreferencesStore();
        final lock = AppLockController(
          preferencesStore: prefs,
          clock: () => now,
          inactivityTimeout: const Duration(minutes: 2),
          hashIterations: 50,
        );
        await lock.configurePin('135790');

        await tester.pumpWidget(
          GranaPaCaApp(
            preferencesStore: prefs,
            appLock: lock,
            encryptedCache: EncryptedCacheStore(
              storage: InMemoryCacheStorage(),
              keyStorage: InMemoryCacheStorage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Push BankDetailScreen onto the Navigator stack.
        final auroraCard = find.byKey(const Key('bank_card_aurora'));
        await tester.scrollUntilVisible(
          auroraCard,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(auroraCard);
        await tester.pumpAndSettle();
        await tester.tap(auroraCard);
        await tester.pumpAndSettle();

        expect(find.byType(BankDetailScreen), findsOneWidget);
        expect(find.byType(AppLockScreen), findsNothing);

        // Background past inactivity timeout -> lock must cover pushed route!
        lock.handleLifecycleState(AppLifecycleState.paused);
        now = now.add(const Duration(minutes: 3));
        lock.handleLifecycleState(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(find.byType(AppLockScreen), findsOneWidget);
        expect(find.byType(AppShell), findsNothing);
        expect(find.byType(BankDetailScreen), findsNothing);
        expect(find.text('Final •••• 4821'), findsNothing);

        // Unlocking with valid PIN restores the pushed BankDetailScreen.
        await _enterPinDigits(tester, '135790');
        expect(find.byType(AppLockScreen), findsNothing);
        expect(find.byType(BankDetailScreen), findsOneWidget);
      },
    );
  });

  group('CRIT-02 Alerts targetBankId, Connections routing & safe BankDetailScreen', () {
    test('AppAlert preserves targetBankId for /banks/{id} and round-trips', () {
      final item = SyncAlertItem.fromJson(const {
        'id': 'al-bank-1',
        'title': 'Fatura fechando',
        'message': 'Sua fatura fecha amanhã.',
        'actionTarget': '/banks/8f01a2c3-bank-uuid',
        'isRead': false,
        'createdAt': '2026-03-28T10:00:00Z',
      });
      final alert = AppAlert.fromSyncItem(item);
      expect(alert.target, AlertTarget.bankAurora);
      expect(alert.targetBankId, '8f01a2c3-bank-uuid');

      final roundTripped = AppAlert.fromSyncItem(alert.toSyncItem());
      expect(roundTripped.target, AlertTarget.bankAurora);
      expect(roundTripped.targetBankId, '8f01a2c3-bank-uuid');
    });

    testWidgets(
      'AlertsScreen routes AlertTarget.connections to ConnectionsScreen and '
      'BankDetailScreen falls back to Todos os bancos for unknown bankId',
      (tester) async {
        const url = 'https://toca.minha-rede.ts.net';
        final transport = _StubHttpTransport((req) async {
          if (req.uri.path == '/api/v1/sync/changes') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'nextCursor': 'cur-1',
                'serverTime': '2026-03-28T12:00:00Z',
                'isFullSync': true,
                'fullResyncRequired': false,
                'connections': [
                  {
                    'id': 'bank-real-uuid',
                    'institutionName': 'Banco Real Local',
                    'provider': 'pluggy',
                    'status': 'up_to_date',
                  },
                ],
                'accounts': [
                  {
                    'id': 'acc-real-1',
                    'connectionId': 'bank-real-uuid',
                    'name': 'Conta Principal',
                    'kind': 'checking',
                    'openingBalanceCents': 100000,
                  },
                ],
                'transactions': const [],
                'alerts': [
                  {
                    'id': 'alert-conn-1',
                    'title': 'Reconecte seu banco',
                    'message': 'Permissão expirada.',
                    'actionTarget': '/connections',
                    'isRead': false,
                    'createdAt': '2026-03-28T11:00:00Z',
                  },
                  {
                    'id': 'alert-missing-bank',
                    'title': 'Banco antigo',
                    'message': 'Referência a banco removido.',
                    'actionTarget': '/banks/removed-bank-id',
                    'isRead': false,
                    'createdAt': '2026-03-28T11:05:00Z',
                  },
                ],
              }),
            );
          }
          return const HttpTransportResponse(statusCode: 200, body: '{}');
        });

        final state = AppState(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse(url),
            transport: transport,
            initialTokens: _sampleTokens(),
          ),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.server,
          initialServerUrl: url,
        );
        addTearDown(state.dispose);
        expect(await state.syncFromServer(), isTrue);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: const MaterialApp(home: AlertsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // AlertTarget.connections navigates to ConnectionsScreen (not 'aurora').
        await tester.tap(find.byKey(const Key('alert_tile_alert-conn-1')));
        await tester.pumpAndSettle();
        expect(find.byType(ConnectionsScreen), findsOneWidget);
        expect(find.byType(BankDetailScreen), findsNothing);

        await tester.pageBack();
        await tester.pumpAndSettle();

        // Non-existent bankId falls back safely to "Todos os bancos" without StateError.
        await tester.tap(find.byKey(const Key('alert_tile_alert-missing-bank')));
        await tester.pumpAndSettle();
        expect(find.byType(BankDetailScreen), findsOneWidget);
        expect(find.text('Todos os bancos'), findsOneWidget);
      },
    );
  });

  group('APP-H01 & APP-H04 Persisted lockout/cooldown & PBKDF2 hardening', () {
    test(
      'persists failedAttempts across restarts in server mode so attacker '
      'cannot bypass the 5-attempt lockout',
      () async {
        final prefs = InMemoryPreferencesStore();
        var cleared = false;

        final session1 = AppLockController(
          preferencesStore: prefs,
          hashIterations: 50,
        );
        await session1.configurePin('135790');
        session1.lockNow();

        for (var i = 0; i < 4; i++) {
          expect(session1.verifyPin('000000'), isFalse);
        }
        expect(session1.failedAttempts, 4);
        expect(prefs.readAppLockConfig()?.failedAttempts, 4);
        session1.dispose();

        // Simulate app restart with brand-new controller reading same store.
        final session2 = AppLockController(
          preferencesStore: prefs,
          hashIterations: 50,
          onLockoutSessionCleared: () => cleared = true,
        );
        expect(session2.failedAttempts, 4);
        expect(session2.remainingAttempts, 1);

        // 1 more wrong attempt after restart must immediately trigger lockout!
        expect(session2.verifyPin('000000'), isFalse);
        expect(cleared, isTrue);
        expect(prefs.readAppLockConfig(), isNull);
        session2.dispose();
      },
    );

    test(
      'persists progressive cooldown in localDevice mode and clamps clock rollback',
      () async {
        var now = DateTime(2026, 3, 28, 12, 0, 0);
        final prefs = InMemoryPreferencesStore();

        final lock1 = AppLockController(
          preferencesStore: prefs,
          clock: () => now,
          hashIterations: 50,
          isLocalOnlyMode: () => true,
        );
        await lock1.configurePin('246810');
        lock1.lockNow();
        for (var i = 0; i < 5; i++) {
          expect(lock1.verifyPin('000000'), isFalse);
        }
        expect(lock1.isInCooldown, isTrue);
        expect(lock1.lockoutRounds, 1);
        expect(prefs.readAppLockConfig()?.lockoutRounds, 1);
        expect(prefs.readAppLockConfig()?.cooldownUntilEpochMs, isNotNull);
        lock1.dispose();

        // Restart 10 seconds later -> cooldown still active (~20s left).
        now = now.add(const Duration(seconds: 10));
        final lock2 = AppLockController(
          preferencesStore: prefs,
          clock: () => now,
          hashIterations: 50,
          isLocalOnlyMode: () => true,
        );
        expect(lock2.isInCooldown, isTrue);
        expect(lock2.remainingCooldown.inSeconds, 20);
        expect(lock2.verifyPin('246810'), isFalse);
        lock2.dispose();

        // Clock rolled back 1 year -> clamped to maxCooldownDuration (480s).
        final rolledBack = now.subtract(const Duration(days: 365));
        final lock3 = AppLockController(
          preferencesStore: prefs,
          clock: () => rolledBack,
          hashIterations: 50,
          isLocalOnlyMode: () => true,
        );
        expect(lock3.remainingCooldown, AppLockController.maxCooldownDuration);
        lock3.dispose();
      },
    );

    test(
      'uses 100000 default PBKDF2 iterations, versioned v1 hash format, '
      'rejects weak PBKDF2 params, and transparently upgrades legacy salt:hash',
      () async {
        expect(PureCrypto.defaultPbkdf2Iterations, 100000);
        expect(AppLockController.defaultHashIterations, 100000);

        // Reject invalid iterations and short salt.
        expect(
          () => PureCrypto.pbkdf2Sha256(
            password: Uint8List.fromList(utf8.encode('123456')),
            salt: PureCrypto.randomBytes(16),
            iterations: 0,
          ),
          throwsArgumentError,
        );
        expect(
          () => PureCrypto.pbkdf2Sha256(
            password: Uint8List.fromList(utf8.encode('123456')),
            salt: PureCrypto.randomBytes(8),
            iterations: 10,
          ),
          throwsArgumentError,
        );

        // Versioned format on default controller.
        final defaultLock = AppLockController();
        await defaultLock.configurePin('135790');
        expect(defaultLock.storedPinHash, startsWith('v1:100000:'));
        expect(defaultLock.verifyPin('135790'), isTrue);
        defaultLock.dispose();

        // Legacy salt:hash (5000 iterations) compatibility + transparent upgrade.
        final legacySalt = PureCrypto.randomBytes(16);
        final legacyDerived = PureCrypto.pbkdf2Sha256(
          password: Uint8List.fromList(utf8.encode('246810')),
          salt: legacySalt,
          iterations: 5000,
        );
        final legacyHash =
            '${base64Encode(legacySalt)}:${base64Encode(legacyDerived)}';
        final legacyPrefs = InMemoryPreferencesStore(
          appLockConfig: AppLockConfig.fromJson({
            'isEnabled': true,
            'pinHash': legacyHash,
            'biometricEnabled': false,
            'inactivityTimeoutSeconds': 120,
          }),
        );
        final migratedLock = AppLockController(
          preferencesStore: legacyPrefs,
          hashIterations: 100,
        );
        expect(migratedLock.isLocked, isTrue);
        expect(migratedLock.verifyPin('246810'), isTrue);
        expect(migratedLock.storedPinHash, startsWith('v1:100:'));
        expect(legacyPrefs.readAppLockConfig()?.pinHash, startsWith('v1:100:'));
        migratedLock.dispose();
      },
    );
  });

  group('APP-H02, APP-H03 & APP-H05 Vault isolation, biometric cold start & session cleanup', () {
    test(
      'locking evicts DEK even with biometrics enabled, clears server RAM, '
      'blocks biometric cold-start bypass, and restores on PIN unlock',
      () async {
        const url = 'https://toca.minha-rede.ts.net';
        final prefs = InMemoryPreferencesStore(
          serverUrl: url,
          hasActiveServerProfile: true,
        );
        final dataStorage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final cache = EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        );
        await cache.saveSnapshot(_sampleServerSnapshot(url));

        final bio = _FakeBiometricAuth(available: true);
        final lock = AppLockController(
          biometricAuthenticator: bio,
          preferencesStore: prefs,
          hashIterations: 50,
        );
        final state = AppState(
          preferencesStore: prefs,
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse(url),
            transport: _StubHttpTransport(
              (_) async => const HttpTransportResponse(
                statusCode: 200,
                body: '{"content":"Seu saldo atual é R\$ 3.355,00."}',
              ),
            ),
            initialTokens: _sampleTokens(),
          ),
          encryptedCache: cache,
          appLock: lock,
          initialMode: AppMode.server,
          initialServerUrl: url,
        );
        addTearDown(state.dispose);

        await state.restoreFromEncryptedCache(markOffline: false);
        await state.askAssistant('Qual meu saldo?');
        expect(state.originalDataset.transactions, isNotEmpty);
        expect(state.assistantMessages.length, greaterThan(1));

        await lock.configurePin('135790', enableBiometric: true);
        expect(await cache.hasPinWrappedKey(), isTrue);
        expect(cache.hasUnlockedKeyInMemory, isTrue);

        // Lock app: DEK MUST be evicted and server RAM cleared even with biometrics!
        lock.lockNow();
        expect(cache.hasUnlockedKeyInMemory, isFalse);
        expect(state.isAuthenticated, isFalse);
        expect(state.originalDataset.transactions, isEmpty);
        expect(state.assistantMessages, isEmpty);

        // Biometrics MUST NOT bypass into an empty vault when DEK is PIN-wrapped!
        final bioRes = await lock.tryBiometricUnlock();
        expect(bioRes, BiometricAuthResult.unavailable);
        expect(lock.isLocked, isTrue);
        expect(bio.authenticateCalls, 0);

        // Valid PIN unwraps DEK and restores server snapshot from encrypted cache.
        expect(lock.verifyPin('135790'), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(cache.hasUnlockedKeyInMemory, isTrue);
        expect(state.originalDataset.banks.single.name, 'Banco Servidor');
        expect(
          state.originalDataset.transactions.single.description,
          'Supermercado Seguro',
        );
      },
    );

    test(
      'logout disables AppLockController so next snapshot is never written unwrapped silently',
      () async {
        const url = 'https://toca.minha-rede.ts.net';
        final prefs = InMemoryPreferencesStore(
          serverUrl: url,
          hasActiveServerProfile: true,
        );
        final keyStorage = InMemoryCacheStorage();
        final cache = EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: keyStorage,
        );
        final lock = AppLockController(
          preferencesStore: prefs,
          hashIterations: 50,
        );
        final state = AppState(
          preferencesStore: prefs,
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse(url),
            transport: _StubHttpTransport(
              (_) async => const HttpTransportResponse(statusCode: 204, body: ''),
            ),
            initialTokens: _sampleTokens(),
          ),
          encryptedCache: cache,
          appLock: lock,
          initialMode: AppMode.server,
          initialServerUrl: url,
        );
        addTearDown(state.dispose);

        await lock.configurePin('246810');
        expect(lock.isEnabled, isTrue);
        expect(await cache.hasPinWrappedKey(), isTrue);

        await state.logout();
        expect(lock.isEnabled, isFalse);
        expect(prefs.readAppLockConfig(), isNull);
        expect(await cache.hasPinWrappedKey(), isFalse);
        expect(keyStorage.entries, isEmpty);
      },
    );

    test(
      'isolates local_vault.enc from offline_snapshot.enc, protects local vault '
      'during demo lockout, and clears server session on localDevice switch',
      () async {
        final dataStorage = InMemoryCacheStorage();
        final keyStorage = InMemoryCacheStorage();
        final prefs = InMemoryPreferencesStore(
          serverUrl: 'https://toca.minha-rede.ts.net',
          hasActiveServerProfile: true,
        );
        final cache = EncryptedCacheStore(
          storage: dataStorage,
          keyStorage: keyStorage,
        );
        final lock = AppLockController(
          preferencesStore: prefs,
          hashIterations: 50,
        );
        final client = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.minha-rede.ts.net'),
          transport: _StubHttpTransport(
            (_) async => const HttpTransportResponse(statusCode: 204, body: ''),
          ),
          initialTokens: _sampleTokens(),
        );
        final state = AppState(
          preferencesStore: prefs,
          apiClient: client,
          encryptedCache: cache,
          appLock: lock,
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.minha-rede.ts.net',
        );
        addTearDown(state.dispose);

        // Save a server snapshot -> stored in offline_snapshot.enc.
        await cache.saveSnapshot(
          _sampleServerSnapshot('https://toca.minha-rede.ts.net'),
        );
        expect(
          dataStorage.entries.containsKey(EncryptedCacheStore.snapshotKey),
          isTrue,
        );

        // Switch to localDevice -> clears server tokens & writes local_vault.enc.
        await state.startLocalDeviceMode(initialBankName: 'Banco Meu Cofre');
        expect(state.isAuthenticated, isFalse);
        expect(client.isAuthenticated, isFalse);
        expect(prefs.readHasActiveServerProfile(), isFalse);
        expect(
          dataStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
          isTrue,
        );

        await lock.configurePin('135790');

        // Enter Demo Mode temporarily, lock, and enter 5 wrong PINs.
        state.enterDemoMode();
        expect(state.isDemoMode, isTrue);
        lock.lockNow();
        for (var i = 0; i < 5; i++) {
          expect(lock.verifyPin('999999'), isFalse);
        }

        // Local vault MUST survive intact with progressive cooldown!
        expect(lock.isLocked, isTrue);
        expect(lock.isInCooldown, isTrue);
        expect(await cache.hasLocalVault(), isTrue);
        expect(
          dataStorage.entries.containsKey(EncryptedCacheStore.localVaultKey),
          isTrue,
        );
      },
    );
  });

  group('APP-H06 & APP-H07 Atomic preferences, fail-closed init & safe key storage', () {
    test(
      'FilePreferencesStore serializes concurrent writes atomically and '
      'AppState.initialize fails closed if wrapped_dek.enc exists with corrupt prefs',
      () async {
        final dir = Directory.systemTemp.createTempSync('granapaca_wave1_prefs_');
        addTearDown(() => dir.deleteSync(recursive: true));

        final prefsFile = File('${dir.path}/preferences.json');
        final store = FilePreferencesStore(prefsFile);

        // Fire concurrent writes without awaiting individually.
        await Future.wait([
          store.writeHideValues(true),
          store.writeThemeMode(ThemeMode.dark),
          store.writeServerUrl('https://toca.exemplo.local'),
          store.writeHasActiveServerProfile(true),
          store.writeAppMode(AppMode.server.name),
        ]);
        await store.flush();

        final reloaded = FilePreferencesStore(prefsFile);
        expect(reloaded.hasLoadError, isFalse);
        expect(reloaded.readHideValues(), isTrue);
        expect(reloaded.readThemeMode(), ThemeMode.dark);
        expect(reloaded.readServerUrl(), 'https://toca.exemplo.local');
        expect(reloaded.readHasActiveServerProfile(), isTrue);

        // Corrupt preferences.json -> must NOT delete file and must fail closed!
        prefsFile.writeAsStringSync('{corrupted-json');
        final corruptStore = FilePreferencesStore(prefsFile);
        expect(corruptStore.hasLoadError, isTrue);
        expect(prefsFile.existsSync(), isTrue);

        final cache = EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        );
        await cache.protectWithPin('135790', iterations: 50);
        cache.lockInMemory();

        final state = AppState(
          preferencesStore: corruptStore,
          encryptedCache: cache,
          appLock: AppLockController(hashIterations: 50),
        );
        addTearDown(state.dispose);

        await state.initialize();
        expect(state.appLock.isLocked, isTrue);
        expect(state.appLock.pinConfigCorrupted, isTrue);
        expect(state.appLock.verifyPin('135790'), isFalse);
      },
    );

    test(
      'removePinProtection refuses to delete wrapped_dek.enc while locked and '
      'storage dir resolvers refuse silent systemTemp fallback',
      () async {
        final keyStorage = InMemoryCacheStorage();
        final cache = EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: keyStorage,
        );
        await cache.protectWithPin('135790', iterations: 50);
        cache.lockInMemory();

        await expectLater(
          cache.removePinProtection(),
          throwsA(isA<CacheIntegrityException>()),
        );
        expect(await cache.hasPinWrappedKey(), isTrue);

        // Refuses empty environment without Android private container.
        expect(
          () => resolveKeyBaseDir(environment: const {}, isAndroid: false),
          throwsStateError,
        );
        expect(
          () => resolvePreferencesBaseDir(
            environment: const {},
            isAndroid: false,
          ),
          throwsStateError,
        );

        // Derives Android private files dir from /data/user/0/<pkg>/cache.
        expect(
          resolveKeyBaseDir(
            environment: const {},
            isAndroid: true,
            systemTempPath: '/data/user/0/com.example.granapaca/cache',
          ),
          '/data/user/0/com.example.granapaca/files',
        );
      },
    );
  });

  group('APP-H08 Outbox concurrency, fullSync preservation & local persistence errors', () {
    test(
      'flushPendingOutbox preserves concurrent addCashTransaction and '
      'fullSync preserves remaining outbox transactions',
      () async {
        const url = 'https://toca.minha-rede.ts.net';
        final firstCallGate = Completer<void>();
        final firstCallStarted = Completer<void>();
        var cashCalls = 0;

        final transport = _StubHttpTransport((req) async {
          if (req.uri.path == '/api/v1/transactions/cash') {
            cashCalls++;
            if (cashCalls == 1) {
              firstCallStarted.complete();
              await firstCallGate.future;
              return HttpTransportResponse(
                statusCode: 201,
                body: jsonEncode({
                  'id': '22222222-2222-2222-2222-222222222222',
                  'accountId': AppState.cashAccountId,
                  'occurredOn': '2026-03-28',
                  'description': 'Café 1',
                  'amountCents': -1200,
                  'kind': 'expense',
                }),
              );
            }
            // Second concurrent cash call fails offline so it queues into _outbox.
            throw const HttpTransportException(
              kind: HttpTransportErrorKind.network,
              message: 'offline',
            );
          }
          if (req.uri.path == '/api/v1/sync/changes') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'nextCursor': 'cur-full-2',
                'serverTime': '2026-03-28T16:00:00Z',
                'isFullSync': true,
                'fullResyncRequired': false,
                'connections': const [],
                'accounts': const [],
                'transactions': const [],
                'alerts': const [],
              }),
            );
          }
          return const HttpTransportResponse(statusCode: 200, body: '{}');
        });

        final state = AppState(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse(url),
            transport: transport,
            initialTokens: _sampleTokens(),
          ),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.server,
          initialServerUrl: url,
          initialOffline: true,
        );
        addTearDown(state.dispose);

        // Queue first cash entry while offline.
        await state.addCashTransaction(
          description: 'Café 1',
          amountCents: 1200,
          date: DateTime(2026, 3, 28),
        );
        expect(state.pendingOutboxCount, 1);

        // Start flushing the outbox.
        final flushFuture = state.flushPendingOutbox();
        await firstCallStarted.future;

        // While flush is awaiting the network, add a second offline cash entry!
        await state.addCashTransaction(
          description: 'Café 2',
          amountCents: 1800,
          date: DateTime(2026, 3, 28),
        );

        // Let the first flush finish -> must NOT throw ConcurrentModificationError
        // and must preserve Café 2 in pendingOutbox!
        firstCallGate.complete();
        final flushedCount = await flushFuture;
        expect(flushedCount, 1);
        expect(state.pendingOutboxCount, 1);
        expect(
          state.originalDataset.transactions.any(
            (t) => t.description == 'Café 2',
          ),
          isTrue,
        );

        // Now trigger syncFromServer with fullSync where outbox flush fails offline
        // on Café 2 -> Café 2 must survive fullSync!
        final syncResult = await state.syncFromServer();
        expect(syncResult, isTrue);
        expect(state.pendingOutboxCount, 1);
        expect(
          state.originalDataset.transactions.any(
            (t) => t.description == 'Café 2',
          ),
          isTrue,
        );
      },
    );

    test(
      'surfaces localDevice persistence failure via lastPersistenceError instead '
      'of throwing unhandled async error',
      () async {
        final storage = _FailingWriteCacheStorage();
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: storage,
            keyStorage: InMemoryCacheStorage(),
          ),
        );
        addTearDown(state.dispose);

        await state.startLocalDeviceMode();
        expect(state.lastPersistenceError, isNull);

        storage.failWrites = true;
        state.upsertBudget(category: SpendingCategory.food, limitCents: 50000);
        await state.flushLocalPersistence();
        expect(state.lastPersistenceError, isNotNull);

        storage.failWrites = false;
        state.upsertBudget(category: SpendingCategory.food, limitCents: 60000);
        await state.flushLocalPersistence();
        expect(state.lastPersistenceError, isNull);
      },
    );
  });

  group('APP-M02 & APP-M03 HTTP transport hardening, SSRF, 401 refresh race & path escaping', () {
    test('IoHttpTransport disables redirects and enforces maxResponseBytes cap', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/redirect') {
          req.response.statusCode = HttpStatus.found;
          req.response.headers.set(HttpHeaders.locationHeader, '/target');
          await req.response.close();
          return;
        }
        if (req.uri.path == '/large') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('A' * 256);
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.write('ok');
        await req.response.close();
      });

      final transport = IoHttpTransport(maxResponseBytes: 64);

      // Must NOT follow 302 redirect automatically.
      final redirectResp = await transport.send(
        HttpTransportRequest(
          method: 'GET',
          uri: Uri.parse('http://127.0.0.1:${server.port}/redirect'),
          headers: const {},
        ),
      );
      expect(redirectResp.statusCode, HttpStatus.found);

      // Must reject response exceeding maxResponseBytes.
      await expectLater(
        transport.send(
          HttpTransportRequest(
            method: 'GET',
            uri: Uri.parse('http://127.0.0.1:${server.port}/large'),
            headers: const {},
          ),
        ),
        throwsA(isA<HttpTransportException>()),
      );
    });

    test('normalizeServerUrl rejects userInfo credentials', () {
      expect(
        () => GranaPaCaApiClient.normalizeServerUrl(
          'https://user:secret@financas.minha-rede.ts.net',
        ),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'invalid_url'),
        ),
      );
    });

    test('validateAiProviderBaseUrl blocks IPv6 IMDSv2, fe80::/10, unspecified & ::ffff:*', () {
      for (final blocked in const [
        'http://[fd00:ec2::254]/latest/meta-data',
        'http://[fe80::1]:11434/',
        'http://[fe90::1]:11434/',
        'http://[febf::1]:11434/',
        'http://[0:0:0:0:0:0:0:0]:11434/',
        'http://[::ffff:169.254.169.254]/latest/meta-data',
        'http://[::ffff:127.0.0.1]:11434/',
        'http://[::ffff:10.0.0.1]:11434/',
        'http://metadata.azure.internal/metadata/instance',
      ]) {
        expect(
          () => GranaPaCaApiClient.validateAiProviderBaseUrl(
            provider: AiProviderKind.ollama,
            rawUrl: blocked,
          ),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              'blocked_ai_endpoint',
            ),
          ),
          reason: 'Expected $blocked to be blocked',
        );
      }
    });

    test('concurrent 401 responses rotate refresh token once without session revocation', () async {
      final secondRequestGate = Completer<void>();
      var refreshCalls = 0;

      final transport = _StubHttpTransport((req) async {
        if (req.uri.path == '/api/v1/auth/refresh') {
          refreshCalls++;
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          expect(body['refreshToken'], 'refresh-old');
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'accessToken': 'access-new',
              'refreshToken': 'refresh-new',
              'expiresAt': '2030-01-01T00:00:00Z',
              'sessionId': 'sess-1',
              'owner': {
                'id': 'own-1',
                'householdId': 'hh-1',
                'email': 'bia@exemplo.local',
                'displayName': 'Bia',
              },
            }),
          );
        }

        final auth = req.headers['Authorization'];
        if (req.uri.path == '/api/v1/connections' && auth == 'Bearer access-old') {
          return const HttpTransportResponse(statusCode: 401, body: '{}');
        }
        if (req.uri.path == '/api/v1/auth/sessions' && auth == 'Bearer access-old') {
          // Wait until first request finishes its refresh and clears _ongoingRefresh.
          await secondRequestGate.future;
          return const HttpTransportResponse(statusCode: 401, body: '{}');
        }

        if (auth == 'Bearer access-new') {
          if (req.uri.path == '/api/v1/connections' &&
              !secondRequestGate.isCompleted) {
            secondRequestGate.complete();
          }
          return const HttpTransportResponse(statusCode: 200, body: '[]');
        }
        return const HttpTransportResponse(statusCode: 401, body: '{}');
      });

      final client = GranaPaCaApiClient(
        baseUrl: Uri.parse('https://toca.minha-rede.ts.net'),
        transport: transport,
        initialTokens: _sampleTokens(
          accessToken: 'access-old',
          refreshToken: 'refresh-old',
        ),
      );

      final results = await Future.wait([
        client.fetchConnections(),
        client.listSessions(),
      ]);
      expect(results[0], isEmpty);
      expect(results[1], isEmpty);
      expect(refreshCalls, 1);
      expect(client.tokens?.accessToken, 'access-new');
    });

    test('encodes dynamic path segments without double-encoding and rejects dot traversal', () async {
      final transport = _StubHttpTransport(
        (_) async => const HttpTransportResponse(statusCode: 204, body: ''),
      );
      final client = GranaPaCaApiClient(
        baseUrl: Uri.parse('https://toca.minha-rede.ts.net'),
        transport: transport,
        initialTokens: _sampleTokens(),
      );

      await client.deleteRule('../admin?x=1');
      expect(
        transport.requests.last.uri.toString(),
        'https://toca.minha-rede.ts.net/api/v1/rules/..%2Fadmin%3Fx%3D1',
      );
      expect(transport.requests.last.uri.pathSegments, [
        'api',
        'v1',
        'rules',
        '../admin?x=1',
      ]);

      await expectLater(
        client.deleteRule('..'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'invalid_path_segment',
          ),
        ),
      );
    });
  });
}
