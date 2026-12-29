import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/shared_expenses.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/vault_and_shared_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/drift_vault_driver_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/local_vault_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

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

Dataset _sampleDataset() => Dataset(
  banks: const [Bank('bank-exemplo', 'Banco Aurora Fictício')],
  accounts: const [
    Account(
      id: 'acc-main',
      bankId: 'bank-exemplo',
      name: 'Conta Principal',
      kind: AccountKind.checking,
      openingBalanceCents: 250000,
    ),
  ],
  transactions: [
    Transaction(
      id: 1,
      accountId: 'acc-main',
      date: DateTime(2026, 3, 20),
      description: 'Padaria Bairro Exemplo',
      amountCents: -2800,
      kind: TxKind.expense,
      category: SpendingCategory.food,
    ),
  ],
  today: DateTime(2026, 3, 28),
);

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('issue179_sqlcipher_default_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Issue #179 default SQLCipher driver and truthful Web label', () {
    test('selects native SQLCipher vs Web EncryptedCache fallback and migrates idempotently', () async {
      final cacheStorage = InMemoryCacheStorage();
      final keyStorage = InMemoryCacheStorage();
      final legacyCache = EncryptedCacheStore(
        storage: cacheStorage,
        keyStorage: keyStorage,
      );
      await legacyCache.saveSnapshot(
        CachedSnapshot(
          serverUrl: LocalVaultStore.localDeviceNamespace,
          lastSyncedAt: DateTime.utc(2026, 3, 28, 12, 0),
          banks: _sampleDataset().banks,
          accounts: _sampleDataset().accounts,
          transactions: _sampleDataset().transactions,
        ),
      );

      final nativeVault = LocalVaultStore.defaultForPlatform(
        legacyCache,
        nativeSqlCipherSupported: true,
        baseDirectoryPath: tempDir.path,
        keyStorage: keyStorage,
      );
      expect(nativeVault.driver, isA<DriftSqlCipherVaultDriver>());
      addTearDown(nativeVault.driver.close);

      final webVault = LocalVaultStore.defaultForPlatform(
        legacyCache,
        nativeSqlCipherSupported: false,
      );
      expect(webVault.driver, isA<EncryptedCacheVaultDriver>());

      final state = AppState(
        dataset: _sampleDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: legacyCache,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      final defaultController = VaultAndSharedController(state);
      addTearDown(defaultController.disposeAsync);
      expect(
        defaultController.localVaultStore.driver,
        isNot(isA<EncryptedCacheVaultDriver>()),
      );
      expect(defaultController.localVaultStore.driver, isA<InMemoryVaultDriver>());
      expect(defaultController.usesNativeSqlCipher, isFalse);
      expect(defaultController.vaultStorageTitle, 'Cofre local em memória');

      final firstNativeController = VaultAndSharedController(
        state,
        nativeSqlCipherSupported: true,
        baseDirectoryPath: tempDir.path,
        keyStorage: keyStorage,
      );
      await firstNativeController.ensureHydrated();
      expect(
        firstNativeController.lastMigrationResult?.status,
        VaultMigrationStatus.migrated,
      );
      expect(
        firstNativeController.vaultStorageTitle,
        'Cofre local indexado (SQLCipher)',
      );
      expect(
        firstNativeController.vaultStorageSubtitlePrefix,
        contains('temp_store = MEMORY'),
      );
      await firstNativeController.disposeAsync();

      final secondNativeController = VaultAndSharedController(
        state,
        nativeSqlCipherSupported: true,
        baseDirectoryPath: tempDir.path,
        keyStorage: keyStorage,
      );
      await secondNativeController.ensureHydrated();
      expect(
        secondNativeController.lastMigrationResult?.status,
        VaultMigrationStatus.alreadyMigrated,
      );
      await secondNativeController.disposeAsync();

      final webController = VaultAndSharedController(
        state,
        nativeSqlCipherSupported: false,
      );
      addTearDown(webController.disposeAsync);
      expect(webController.localVaultStore.driver, isA<EncryptedCacheVaultDriver>());
      expect(webController.usesNativeSqlCipher, isFalse);
      expect(
        webController.vaultStorageTitle,
        'Armazenamento cifrado no navegador',
      );
      expect(
        webController.vaultStorageTitle.toLowerCase(),
        isNot(contains('sqlcipher')),
      );
      expect(
        webController.vaultStorageSubtitlePrefix,
        isNot(contains('temp_store = MEMORY')),
      );
      expect(
        webController.vaultStorageSubtitlePrefix,
        isNot(contains('.db')),
      );
    });

    test('integrates AppLock PIN lock/unlock and forgotten-PIN wipe on real DriftSqlCipherVaultDriver', () async {
      final cacheStorage = InMemoryCacheStorage();
      final keyStorage = InMemoryCacheStorage();
      final lock = AppLockController(hashIterations: 1200);
      final state = AppState(
        dataset: _sampleDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: cacheStorage,
          keyStorage: keyStorage,
        ),
        appLock: lock,
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      final ctrl = VaultAndSharedController(
        state,
        nativeSqlCipherSupported: true,
        baseDirectoryPath: tempDir.path,
        keyStorage: keyStorage,
      );
      addTearDown(ctrl.disposeAsync);
      expect(ctrl.localVaultStore.driver, isA<DriftSqlCipherVaultDriver>());
      expect(ctrl.usesNativeSqlCipher, isTrue);

      await ctrl.ensureHydrated();
      await ctrl.setSharedExpensesEnabled(true);
      await ctrl.addSharedExpense(
        description: 'Luz Fictícia',
        amountCents: 15000,
        date: DateTime(2026, 3, 21),
        payerId: sharedParticipantAId,
      );
      expect(ctrl.sharedExpenses.entries, hasLength(1));

      await lock.configurePin('135790');
      lock.lockNow();
      expect(lock.isLocked, isTrue);
      expect(ctrl.localVaultStore.hasUnlockedSession, isFalse);
      expect(ctrl.sharedExpenses.entries, isEmpty);

      expect(lock.verifyPin('000000'), isFalse);
      expect(lock.isLocked, isTrue);
      expect(ctrl.localVaultStore.hasUnlockedSession, isFalse);

      expect(lock.verifyPin('135790'), isTrue);
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while ((!ctrl.localVaultStore.hasUnlockedSession ||
              ctrl.sharedExpenses.entries.isEmpty) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(ctrl.localVaultStore.hasUnlockedSession, isTrue);
      expect(ctrl.sharedExpenses.entries, hasLength(1));

      final sqlDriver = ctrl.localVaultStore.driver as DriftSqlCipherVaultDriver;
      final dbFile = sqlDriver.databaseFileForNamespace(
        LocalVaultStore.localDeviceNamespace,
      );
      expect(await dbFile.exists(), isTrue);

      await state.resetLocalVaultAfterForgottenPin();
      expect(await dbFile.exists(), isTrue);
      expect(await state.encryptedCache.hasLocalVault(), isFalse);
      expect(await ctrl.localVaultStore.hasPinWrappedKey(), isFalse);
      expect(state.originalDataset.transactions, isEmpty);
      expect(ctrl.sharedExpenses.entries, isEmpty);

      await ctrl.addSharedExpense(
        description: 'Água Fictícia',
        amountCents: 8000,
        date: DateTime(2026, 3, 22),
        payerId: sharedParticipantAId,
      );
      expect(ctrl.sharedExpenses.entries, hasLength(1));
      expect(await dbFile.exists(), isTrue);
    });

    testWidgets('SettingsScreen renders SQLCipher on native and truthful label on Web', (tester) async {
      await tester.runAsync(_loadRealFontsIfCapturing);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> scrollToVault() async {
        final scrollable = find.byType(Scrollable).first;
        final target = find.byKey(const Key('settings_local_vault_status'));
        await tester.scrollUntilVisible(target, 320, scrollable: scrollable);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
      }

      final nativeState = AppState(
        dataset: _sampleDataset(),
        preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      addTearDown(nativeState.dispose);
      final nativeCtrl = VaultAndSharedController(
        nativeState,
        nativeSqlCipherSupported: true,
        baseDirectoryPath: tempDir.path,
        keyStorage: InMemoryCacheStorage(),
      );
      addTearDown(nativeCtrl.disposeAsync);
      expect(nativeCtrl.localVaultStore.driver, isA<DriftSqlCipherVaultDriver>());
      VaultAndSharedScope.attach(nativeState, nativeCtrl);

      final nativeKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: nativeKey,
          child: AppScope(
            state: nativeState,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await scrollToVault();

      expect(find.text('Cofre local indexado (SQLCipher)'), findsOneWidget);
      expect(find.textContaining('temp_store = MEMORY'), findsOneWidget);
      expect(find.text('Armazenamento cifrado no navegador'), findsNothing);
      await _capturePng(tester, nativeKey, '01_settings_vault_native_sqlcipher.png');

      final webState = AppState(
        dataset: _sampleDataset(),
        preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      addTearDown(webState.dispose);
      final webCtrl = VaultAndSharedController(
        webState,
        nativeSqlCipherSupported: false,
      );
      addTearDown(webCtrl.disposeAsync);
      VaultAndSharedScope.attach(webState, webCtrl);

      final webKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: webKey,
          child: AppScope(
            state: webState,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await scrollToVault();

      expect(find.text('Armazenamento cifrado no navegador'), findsOneWidget);
      expect(find.textContaining('SQLCipher'), findsNothing);
      expect(find.textContaining('temp_store = MEMORY'), findsNothing);
      expect(find.textContaining('.db'), findsNothing);
      await _capturePng(tester, webKey, '02_settings_vault_web_label.png');
    });
  });
}
