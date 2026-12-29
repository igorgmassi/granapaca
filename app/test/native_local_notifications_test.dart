import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/services/local_notifications_io.dart';
import 'package:granapaca/services/local_reminders.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/vault_and_shared_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/local_vault_store.dart';
import 'package:granapaca/theme/grana_theme.dart';

class _FakeLocalNotificationService implements LocalNotificationService {
  _FakeLocalNotificationService({
    this.supported = true,
    this.permissionStatus = LocalNotificationPermissionStatus.notDetermined,
    this.requestResult = LocalNotificationPermissionStatus.granted,
  });

  bool supported;
  LocalNotificationPermissionStatus permissionStatus;
  LocalNotificationPermissionStatus requestResult;
  LocalNotificationScheduleStatus scheduleResult =
      LocalNotificationScheduleStatus.scheduled;
  int requestPermissionCalls = 0;
  int cancelAllCalls = 0;
  int disposeCalls = 0;
  final List<LocalNotificationPayload> scheduled = [];
  final List<String> cancelledIds = [];

  @override
  bool get isSupported => supported;

  @override
  Future<LocalNotificationPermissionStatus> getPermissionStatus() async =>
      supported
      ? permissionStatus
      : LocalNotificationPermissionStatus.unavailable;

  @override
  Future<LocalNotificationPermissionStatus> requestPermission() async {
    requestPermissionCalls++;
    if (!supported) return LocalNotificationPermissionStatus.unavailable;
    permissionStatus = requestResult;
    return requestResult;
  }

  @override
  Future<LocalNotificationScheduleStatus> schedule(
    LocalNotificationPayload payload,
  ) async {
    if (!supported) return LocalNotificationScheduleStatus.unavailable;
    if (permissionStatus != LocalNotificationPermissionStatus.granted) {
      return LocalNotificationScheduleStatus.denied;
    }
    scheduled.add(payload);
    return scheduleResult;
  }

  @override
  Future<void> cancel(String id) async {
    cancelledIds.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    scheduled.clear();
  }

  @override
  void dispose() {
    disposeCalls++;
  }
}

Dataset _sampleDataset() => Dataset(
  banks: const [Bank('aurora', 'Banco Aurora')],
  accounts: const [
    Account(
      id: 'card-aurora',
      bankId: 'aurora',
      name: 'Cartão Horizonte',
      kind: AccountKind.creditCard,
      openingBalanceCents: 0,
      closingDay: 22,
      dueDay: 30,
    ),
  ],
  transactions: [
    Transaction(
      id: 1,
      accountId: 'card-aurora',
      date: DateTime(2026, 3, 20),
      description: 'Supermercado Alfa',
      amountCents: -98500,
      kind: TxKind.expense,
      category: SpendingCategory.food,
    ),
    Transaction(
      id: 2,
      accountId: 'card-aurora',
      date: DateTime(2026, 2, 28),
      description: 'CineClube Mensal',
      amountCents: -3990,
      kind: TxKind.expense,
      category: SpendingCategory.services,
    ),
    Transaction(
      id: 3,
      accountId: 'card-aurora',
      date: DateTime(2026, 1, 29),
      description: 'CineClube Mensal',
      amountCents: -3990,
      kind: TxKind.expense,
      category: SpendingCategory.services,
    ),
  ],
  today: DateTime(2026, 3, 28),
);

bool _fontsLoaded = false;

Future<void> _loadRealFontsIfCapturing() async {
  if (_fontsLoaded) return;
  final dir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (dir == null || dir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var count = 0;
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(file.readAsBytesSync())),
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

  File? findMaterialIcons() {
    var cursor = File(Platform.resolvedExecutable).parent;
    for (var depth = 0; depth < 7; depth++) {
      for (final rel in const [
        'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        'cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ]) {
        final candidate = File('${cursor.path}/$rel');
        if (candidate.existsSync()) return candidate;
      }
      final parent = cursor.parent;
      if (parent.path == cursor.path) break;
      cursor = parent;
    }
    return null;
  }

  final iconFile = findMaterialIcons();
  if (iconFile != null) {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconFile.readAsBytesSync())),
        ),
      );
    await iconLoader.load();
  }
  _fontsLoaded = true;
}

Future<void> _saveEvidencePng(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  final dirPath = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (dirPath == null || dirPath.isEmpty) return;
  final dir = Directory(dirPath);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  File('${dir.path}/$fileName').writeAsBytesSync(bytes!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(localNotificationsChannelName);

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('NativeLocalNotificationService MethodChannel', () {
    test('falls back silently without calling channel on desktop/non-mobile', () async {
      var calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
            calls++;
            return 'granted';
          });

      final service = NativeLocalNotificationService(
        channel: channel,
        isMobilePlatform: () => false,
      );

      expect(service.isSupported, isFalse);
      expect(
        await service.getPermissionStatus(),
        LocalNotificationPermissionStatus.unavailable,
      );
      expect(
        await service.requestPermission(),
        LocalNotificationPermissionStatus.unavailable,
      );
      expect(
        await service.schedule(
          const LocalNotificationPayload(
            id: 'r1',
            title: 'Título',
            body: 'Corpo',
          ),
        ),
        LocalNotificationScheduleStatus.unavailable,
      );
      await service.cancel('r1');
      await service.cancelAll();
      service.dispose();
      expect(calls, 0);
    });

    test('maps permission, schedule, cancel, errors, and dispose safely', () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'getPermissionStatus':
                return 'not_determined';
              case 'requestPermission':
                return 'granted';
              case 'schedule':
                final args = Map<Object?, Object?>.from(call.arguments as Map);
                expect(args['id'], 'rem-1');
                expect(args['title'], 'Aviso');
                expect(args['body'], 'Sem valor');
                return 'scheduled';
              default:
                return null;
            }
          });

      final service = NativeLocalNotificationService(
        channel: channel,
        isMobilePlatform: () => true,
      );

      expect(
        await service.getPermissionStatus(),
        LocalNotificationPermissionStatus.notDetermined,
      );
      expect(
        await service.requestPermission(),
        LocalNotificationPermissionStatus.granted,
      );
      expect(
        await service.schedule(
          LocalNotificationPayload(
            id: 'rem-1',
            title: 'Aviso',
            body: 'Sem valor',
            scheduledAt: DateTime(2026, 3, 30, 9),
          ),
        ),
        LocalNotificationScheduleStatus.scheduled,
      );
      await service.cancel('rem-1');
      await service.cancelAll();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw PlatformException(code: 'denied'),
          );
      expect(
        await service.schedule(
          const LocalNotificationPayload(id: 'r2', title: 'T', body: 'B'),
        ),
        LocalNotificationScheduleStatus.denied,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (_) async => throw MissingPluginException(),
          );
      expect(
        await service.requestPermission(),
        LocalNotificationPermissionStatus.unavailable,
      );

      service.dispose();
      expect(
        await service.schedule(
          const LocalNotificationPayload(id: 'r3', title: 'T', body: 'B'),
        ),
        LocalNotificationScheduleStatus.unavailable,
      );
      expect(
        calls,
        containsAll(<String>[
          'getPermissionStatus',
          'requestPermission',
          'schedule',
          'cancel',
          'cancelAll',
        ]),
      );
    });
  });

  group('Privacy-safe reminder payloads and sync', () {
    test('never exposes monetary amounts, merchant names, or account names', () {
      final ds = _sampleDataset();
      final reminders = evaluateLocalReminders(
        dataset: ds,
        referenceMonth: DateTime(2026, 3),
        syncedCardBills: [
          CardBill(
            accountId: 'card-aurora',
            year: 2026,
            month: 3,
            closingDate: DateTime(2026, 3, 22),
            dueDate: DateTime(2026, 3, 30),
            totalCents: 98500,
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

      expect(reminders, hasLength(4));
      for (final reminder in reminders) {
        final payload = reminder.toPrivateNotificationPayload();
        final combined = '${payload.title} ${payload.body}';
        expect(combined, isNot(contains(r'R$')));
        expect(combined, isNot(contains('985')));
        expect(combined, isNot(contains('1.000')));
        expect(combined, isNot(contains('39,90')));
        expect(combined, isNot(contains('Horizonte')));
        expect(combined, isNot(contains('CineClube')));
        expect(combined, isNot(contains('Supermercado')));
      }
    });

    test('opt-in schedules only card bill and overdue backup and cancels cleanly', () async {
      final prefs = InMemoryPreferencesStore();
      final state = AppState(
        dataset: _sampleDataset(),
        preferencesStore: prefs,
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      state.upsertBudget(
        category: SpendingCategory.food,
        limitCents: 100000,
        alertThreshold: 0.8,
      );
      final fakeNotifications = _FakeLocalNotificationService(
        supported: true,
        permissionStatus: LocalNotificationPermissionStatus.notDetermined,
        requestResult: LocalNotificationPermissionStatus.granted,
      );
      final ctrl = VaultAndSharedController(
        state,
        localVaultStore: LocalVaultStore(
          driver: InMemoryVaultDriver(),
        ),
        notificationService: fakeNotifications,
        clock: () => DateTime(2026, 3, 28, 10),
      );
      addTearDown(state.dispose);
      addTearDown(ctrl.dispose);

      expect(ctrl.osNotificationsEnabled, isFalse);
      expect(fakeNotifications.requestPermissionCalls, 0);

      final granted = await ctrl.setOsNotificationsEnabled(
        true,
        todayOverride: DateTime(2026, 3, 28),
      );
      expect(granted, LocalNotificationPermissionStatus.granted);
      expect(ctrl.osNotificationsEnabled, isTrue);
      expect(prefs.readOsRemindersEnabled(), isTrue);
      expect(fakeNotifications.requestPermissionCalls, 1);

      expect(fakeNotifications.scheduled, hasLength(2));
      for (final item in fakeNotifications.scheduled) {
        expect(
          item.id == 'local-rem-backup-gpaca' ||
              item.id.startsWith('local-rem-bill-'),
          isTrue,
        );
        expect(item.title, isNot(contains(r'R$')));
        expect(item.body, isNot(contains(r'R$')));
      }

      ctrl.dismissLocalReminder('local-rem-backup-gpaca');
      await Future<void>.delayed(Duration.zero);
      expect(
        fakeNotifications.cancelledIds,
        contains('local-rem-backup-gpaca'),
      );

      await ctrl.setOsNotificationsEnabled(false);
      expect(ctrl.osNotificationsEnabled, isFalse);
      expect(prefs.readOsRemindersEnabled(), isFalse);
      expect(fakeNotifications.cancelAllCalls, 1);
    });

    test('denied permission keeps opt-in off and exposes notice', () async {
      final prefs = InMemoryPreferencesStore();
      final state = AppState(
        dataset: _sampleDataset(),
        preferencesStore: prefs,
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      final fakeNotifications = _FakeLocalNotificationService(
        supported: true,
        permissionStatus: LocalNotificationPermissionStatus.notDetermined,
        requestResult: LocalNotificationPermissionStatus.denied,
      );
      final ctrl = VaultAndSharedController(
        state,
        localVaultStore: LocalVaultStore(
          driver: InMemoryVaultDriver(),
        ),
        notificationService: fakeNotifications,
      );
      addTearDown(state.dispose);
      addTearDown(ctrl.dispose);

      final result = await ctrl.setOsNotificationsEnabled(true);
      expect(result, LocalNotificationPermissionStatus.denied);
      expect(ctrl.osNotificationsEnabled, isFalse);
      expect(prefs.readOsRemindersEnabled(), isFalse);
      expect(ctrl.osNotificationsNotice, contains('Permissão negada'));
      expect(fakeNotifications.scheduled, isEmpty);
    });

    test('reverts opt-in on denied sync, reports failure, cancels on revoke and backup export', () async {
      final prefs = InMemoryPreferencesStore();
      final state = AppState(
        dataset: _sampleDataset(),
        preferencesStore: prefs,
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      final fakeNotifications = _FakeLocalNotificationService(
        supported: true,
        permissionStatus: LocalNotificationPermissionStatus.notDetermined,
        requestResult: LocalNotificationPermissionStatus.granted,
      )..scheduleResult = LocalNotificationScheduleStatus.failed;
      final ctrl = VaultAndSharedController(
        state,
        localVaultStore: LocalVaultStore(driver: InMemoryVaultDriver()),
        notificationService: fakeNotifications,
        clock: () => DateTime(2026, 3, 28, 10),
      );
      addTearDown(state.dispose);
      addTearDown(ctrl.dispose);

      await ctrl.setOsNotificationsEnabled(true);
      expect(
        ctrl.osNotificationsNotice,
        contains('Não foi possível agendar'),
      );

      fakeNotifications.permissionStatus = LocalNotificationPermissionStatus.denied;
      await ctrl.refreshOsNotificationStatus();
      expect(ctrl.osNotificationsEnabled, isFalse);
      expect(prefs.readOsRemindersEnabled(), isFalse);
      expect(fakeNotifications.cancelAllCalls, 1);

      fakeNotifications.scheduleResult = LocalNotificationScheduleStatus.scheduled;
      fakeNotifications.requestResult = LocalNotificationPermissionStatus.granted;
      await ctrl.setOsNotificationsEnabled(true);
      expect(ctrl.osNotificationsEnabled, isTrue);

      await ctrl.exportGpacaArmored(
        passphrase: 'frase-segura-de-teste-123',
        iterations: 1000,
        allowTestIterations: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(fakeNotifications.cancelledIds, contains('local-rem-backup-gpaca'));
    });
  });

  group('AlertsScreen OS notification opt-in UI', () {
    testWidgets(
      'renders opt-in toggle in Light/Dark, handles denied and desktop fallback, '
      'and has zero overflow at 2.0x scale',
      (tester) async {
        await tester.runAsync(_loadRealFontsIfCapturing);
        tester.view.physicalSize = const Size(430, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final prefs = InMemoryPreferencesStore();
        final state = AppState(
          dataset: _sampleDataset(),
          preferencesStore: prefs,
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.localDevice,
        );
        final fakeNotifications = _FakeLocalNotificationService(
          supported: true,
          permissionStatus: LocalNotificationPermissionStatus.notDetermined,
          requestResult: LocalNotificationPermissionStatus.granted,
        );
        final ctrl = VaultAndSharedController(
          state,
          localVaultStore: LocalVaultStore(
            driver: InMemoryVaultDriver(),
          ),
          notificationService: fakeNotifications,
        );
        VaultAndSharedScope.attach(state, ctrl);
        addTearDown(state.dispose);
        addTearDown(ctrl.dispose);

        final lightKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: lightKey,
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
        await tester.runAsync(() async {
          final ctx = tester.element(find.byType(AlertsScreen));
          await precacheImage(
            const AssetImage('assets/clay/clay_credit_card.png'),
            ctx,
          );
          await precacheImage(
            const AssetImage('assets/clay/clay_piggy_bank.png'),
            ctx,
          );
          await precacheImage(
            const AssetImage('assets/clay/clay_no_spend.png'),
            ctx,
          );
        });
        await tester.pumpAndSettle();

        Future<void> scrollToOptIn() async {
          final card = find.byKey(const Key('alerts_os_notifications_card'));
          await tester.scrollUntilVisible(
            card,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(card);
          await tester.pumpAndSettle();
        }

        await scrollToOptIn();
        expect(
          find.byKey(const Key('alerts_os_notifications_card')),
          findsOneWidget,
        );
        expect(find.textContaining('tela bloqueada'), findsOneWidget);
        expect(fakeNotifications.requestPermissionCalls, 0);
        await _saveEvidencePng(tester, lightKey, '01_alerts_optin_light.png');

        final switchFinder = find.byKey(
          const Key('alerts_os_notifications_switch'),
        );
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(ctrl.osNotificationsEnabled, isTrue);
        expect(fakeNotifications.requestPermissionCalls, 1);
        expect(
          find.byKey(const Key('alerts_os_notifications_notice')),
          findsOneWidget,
        );
        await _saveEvidencePng(
          tester,
          lightKey,
          '02_alerts_optin_enabled_light.png',
        );

        final darkKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: darkKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaDarkTheme(),
                home: const AlertsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await scrollToOptIn();
        expect(tester.takeException(), isNull);
        await _saveEvidencePng(
          tester,
          darkKey,
          '03_alerts_optin_enabled_dark.png',
        );

        tester.view.physicalSize = const Size(390, 1280);
        final scale2xKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: scale2xKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: const AlertsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await scrollToOptIn();
        expect(tester.takeException(), isNull);
        await _saveEvidencePng(
          tester,
          scale2xKey,
          '04_alerts_optin_scale_2x.png',
        );
      },
    );

    testWidgets('shows denied notice and safe unsupported fallback', (
      tester,
    ) async {
      final state = AppState(
        dataset: _sampleDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      final deniedNotifications = _FakeLocalNotificationService(
        supported: true,
        permissionStatus: LocalNotificationPermissionStatus.notDetermined,
        requestResult: LocalNotificationPermissionStatus.denied,
      );
      final ctrl = VaultAndSharedController(
        state,
        localVaultStore: LocalVaultStore(
          driver: InMemoryVaultDriver(),
        ),
        notificationService: deniedNotifications,
      );
      VaultAndSharedScope.attach(state, ctrl);
      addTearDown(state.dispose);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const AlertsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final deniedCard = find.byKey(const Key('alerts_os_notifications_card'));
      await tester.scrollUntilVisible(
        deniedCard,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(deniedCard);
      await tester.pumpAndSettle();

      final deniedSwitch = find.byKey(
        const Key('alerts_os_notifications_switch'),
      );
      await tester.tap(deniedSwitch);
      await tester.pumpAndSettle();
      expect(ctrl.osNotificationsEnabled, isFalse);
      expect(find.textContaining('Permissão negada'), findsOneWidget);

      final unsupportedState = AppState(
        dataset: _sampleDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      final unsupportedCtrl = VaultAndSharedController(
        unsupportedState,
        localVaultStore: LocalVaultStore(
          driver: InMemoryVaultDriver(),
        ),
        notificationService: const UnavailableLocalNotificationService(),
      );
      VaultAndSharedScope.attach(unsupportedState, unsupportedCtrl);
      addTearDown(unsupportedState.dispose);
      addTearDown(unsupportedCtrl.dispose);

      await tester.pumpWidget(
        AppScope(
          state: unsupportedState,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const AlertsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final unsupportedCard = find.byKey(
        const Key('alerts_os_notifications_card'),
      );
      await tester.scrollUntilVisible(
        unsupportedCard,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(unsupportedCard);
      await tester.pumpAndSettle();
      expect(find.textContaining('Disponível no Android e iOS'), findsOneWidget);
      final sw = tester.widget<SwitchListTile>(
        find.byKey(const Key('alerts_os_notifications_switch')),
      );
      expect(sw.onChanged, isNull);
    });
  });
}
