import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/config/app_build_info.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/services/apk_installer.dart';
import 'package:granapaca/services/app_update_service.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/file_transfer_helper.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/app_update_card.dart';
import 'package:granapaca/widgets/nfce_qr_scanner.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

class _FakeScanner extends NfceQrScanner {
  _FakeScanner(this._handler);

  final Future<NfceQrScanResult> Function(BuildContext context) _handler;
  int scanCalls = 0;

  @override
  bool get isSupported => true;

  @override
  String get unsupportedReason => '';

  @override
  void cancelActiveScan() {}

  @override
  Future<NfceQrScanResult> scan(BuildContext context) {
    scanCalls++;
    return _handler(context);
  }
}

class _FakeFileDriver extends FileTransferDriver {
  _FakeFileDriver({this.onPick, this.onSave});

  final Future<PickedFilePayload?> Function()? onPick;
  final Future<FileSaveResult> Function(String fileName, Uint8List bytes)? onSave;

  @override
  bool get supportsNativePick => true;

  @override
  bool get supportsNativeSave => true;

  @override
  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async {
    if (onPick != null) return onPick!();
    return null;
  }

  @override
  Future<FileSaveResult> saveBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    if (onSave != null) return onSave!(fileName, bytes);
    return FileSaveResult(fileName: fileName, savedPath: '/tmp/$fileName');
  }
}

class _FakeUpdateService extends AppUpdateService {
  _FakeUpdateService(this._result)
    : super(
        currentBuild: const AppBuildInfo(
          version: '1.0.0',
          buildNumber: 1,
          commitSha: '1111111222222233333334444444555555566666',
        ),
      );

  final AppUpdateCheckResult _result;

  @override
  Future<AppUpdateCheckResult> checkForUpdate() async => _result;
}

class _FakeApkInstaller implements ApkInstaller {
  _FakeApkInstaller({this.onDownload, this.onOpenPermissions});

  final Future<ApkInstallResult> Function()? onDownload;
  final Future<bool> Function()? onOpenPermissions;

  @override
  bool get canInstallDirectly => true;

  @override
  bool get canOpenOfficialLink => true;

  @override
  void dispose() {}

  @override
  Future<ApkInstallResult> downloadAndInstall(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    if (onDownload != null) return onDownload!();
    return const ApkInstallResult(
      status: ApkInstallStatus.installerLaunched,
      message: 'Instalador iniciado.',
    );
  }

  @override
  Future<ApkInstallResult> openOfficialDownload(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  }) async => const ApkInstallResult(
    status: ApkInstallStatus.openedExternalLink,
    message: 'Aberto.',
  );

  @override
  Future<bool> openInstallPermissionSettings() async {
    if (onOpenPermissions != null) return onOpenPermissions!();
    return true;
  }
}

void main() {
  group('Issue #269 AppLockController external activity suspension', () {
    test('normal return within window suppresses auto-lock for both lifecycle orders and resumes locking afterwards', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      await lock.runWithExternalActivity(
        ExternalActivityScope.nfceCamera,
        () async {
          expect(lock.isAutoLockSuspended, isTrue);
          lock.handleLifecycleState(AppLifecycleState.paused);
          now = now.add(const Duration(minutes: 3));
          lock.handleLifecycleState(AppLifecycleState.resumed);
          expect(lock.isLocked, isFalse);
        },
      );
      expect(lock.isAutoLockSuspended, isFalse);

      await lock.runWithExternalActivity(
        ExternalActivityScope.filePicker,
        () async {
          lock.handleLifecycleState(AppLifecycleState.paused);
          now = now.add(const Duration(minutes: 3));
        },
      );
      now = now.add(const Duration(milliseconds: 500));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isFalse);
      expect(lock.isAutoLockSuspended, isFalse);

      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 2));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isTrue);
    });

    test('return grace expires quickly if resumed does not arrive', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      await lock.runWithExternalActivity(
        ExternalActivityScope.filePicker,
        () async {
          lock.handleLifecycleState(AppLifecycleState.paused);
          now = now.add(const Duration(minutes: 3));
        },
      );
      now = now.add(AppLockController.defaultReturnGraceDuration);
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isTrue);
    });

    test('cancellation or MethodChannel exception releases token immediately and fails closed', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      await expectLater(
        () => lock.runWithExternalActivity(
          ExternalActivityScope.nfceCamera,
          () async {
            lock.handleLifecycleState(AppLifecycleState.paused);
            now = now.add(const Duration(minutes: 3));
            throw PlatformException(code: 'camera_error', message: 'fail');
          },
        ),
        throwsA(isA<PlatformException>()),
      );
      expect(lock.isAutoLockSuspended, isFalse);
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isTrue);

      lock.verifyPin('123456');
      await expectLater(
        () => lock.runWithExternalActivity(
          ExternalActivityScope.fileSave,
          () async {
            lock.handleLifecycleState(AppLifecycleState.paused);
            now = now.add(const Duration(minutes: 3));
            throw const FileTransferException(
              code: 'save_cancelled',
              message: 'Cancelado.',
            );
          },
          preserveReturnGraceOnError: (error) =>
              error is FileTransferException && error.code == 'save_cancelled',
        ),
        throwsA(isA<FileTransferException>()),
      );
      now = now.add(const Duration(milliseconds: 500));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isFalse);
      expect(lock.isAutoLockSuspended, isFalse);
    });

    test('max duration expiration and ceiling enforcement fail closed', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      final longToken = lock.acquireExternalActivity(
        ExternalActivityScope.filePicker,
        maxDuration: const Duration(hours: 2),
      );
      expect(
        longToken.expiresAt,
        now.add(AppLockController.maxExternalActivityDurationCeiling),
      );
      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(AppLockController.maxExternalActivityDurationCeiling);
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isTrue);
      expect(lock.isAutoLockSuspended, isFalse);
      longToken.release();

      lock.verifyPin('123456');
      await lock.runWithExternalActivity(
        ExternalActivityScope.nfceCamera,
        () async {
          lock.handleLifecycleState(AppLifecycleState.paused);
          now = now.add(
            AppLockController.defaultMaxExternalActivityDuration +
                const Duration(seconds: 1),
          );
          lock.handleLifecycleState(AppLifecycleState.resumed);
        },
      );
      expect(lock.isLocked, isTrue);
    });

    test('nested tokens stay active until all release or expire and manual minimize before token still locks', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      final outer = lock.acquireExternalActivity(ExternalActivityScope.filePicker);
      final inner = lock.acquireExternalActivity(
        ExternalActivityScope.nfceCamera,
        maxDuration: const Duration(minutes: 3),
      );
      expect(lock.activeExternalActivityCount, 2);

      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 2, seconds: 30));
      inner.release(revokeGrace: true);
      expect(lock.isAutoLockSuspended, isTrue);
      expect(lock.activeExternalActivityCount, 1);

      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isFalse);
      outer.release();
      outer.release();
      expect(lock.isAutoLockSuspended, isFalse);

      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 3));
      final lateToken = lock.acquireExternalActivity(
        ExternalActivityScope.filePicker,
      );
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isTrue);
      lateToken.release();
    });

    test('retained launch grace covers apkInstaller launch pause and expires if no pause arrives', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      final launchToken = lock.acquireExternalActivity(
        ExternalActivityScope.apkInstaller,
      );
      launchToken.retainForExternalLaunch();
      expect(lock.isAutoLockSuspended, isTrue);
      now = now.add(const Duration(seconds: 1));
      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 3));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isFalse);
      expect(lock.isAutoLockSuspended, isFalse);

      final unusedLaunch = lock.acquireExternalActivity(
        ExternalActivityScope.installPermissionSettings,
      );
      unusedLaunch.retainForExternalLaunch();
      now = now.add(AppLockController.defaultLaunchPendingWindow);
      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 2));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isTrue);
    });

    test('lockNow, resetAndDisable and dispose clear all external activity state', () async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');

      final t1 = lock.acquireExternalActivity(ExternalActivityScope.filePicker);
      lock.lockNow();
      expect(lock.activeExternalActivityCount, 0);
      expect(lock.isAutoLockSuspended, isFalse);
      t1.release();

      lock.verifyPin('123456');
      final t2 = lock.acquireExternalActivity(ExternalActivityScope.fileSave);
      await lock.resetAndDisable();
      expect(lock.activeExternalActivityCount, 0);
      expect(lock.isAutoLockSuspended, isFalse);
      t2.release();

      await lock.configurePin('654321');
      final t3 = lock.acquireExternalActivity(ExternalActivityScope.nfceCamera);
      lock.dispose();
      expect(lock.activeExternalActivityCount, 0);
      expect(lock.isAutoLockSuspended, isFalse);
      t3.release();
    });

    testWidgets('ReceiptsExportScreen wraps nfceQrScanner and fileTransferDriver calls', (tester) async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
        encryptedCache: EncryptedCacheStore(),
        appLock: lock,
      );
      addTearDown(state.dispose);

      var sawSuspendedInScan = false;
      registerNfceQrScanner(
        _FakeScanner((_) async {
          sawSuspendedInScan = lock.isAutoLockSuspended;
          return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
        }),
      );
      addTearDown(() => registerNfceQrScanner(null));

      var sawSuspendedInSave = false;
      debugSetFileTransferDriver(
        _FakeFileDriver(
          onSave: (fileName, bytes) async {
            sawSuspendedInSave = lock.isAutoLockSuspended;
            return FileSaveResult(fileName: fileName, savedPath: '/tmp/$fileName');
          },
        ),
      );
      addTearDown(() => debugSetFileTransferDriver(null));

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const Scaffold(body: ReceiptsExportScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('nfce_scan_qr_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('nfce_scan_qr_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nfce_scan_qr_button')));
      await tester.pumpAndSettle();
      expect(sawSuspendedInScan, isTrue);
      expect(lock.isAutoLockSuspended, isFalse);

      await tester.scrollUntilVisible(
        find.byKey(const Key('export_json_button')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('export_json_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export_json_button')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('export_download_button')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byKey(const Key('export_download_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export_download_button')));
      await tester.pumpAndSettle();
      expect(sawSuspendedInSave, isTrue);
      expect(lock.isAutoLockSuspended, isFalse);
    });

    testWidgets('AppUpdateCard retains launch grace on installerLaunched and revokes on failure', (tester) async {
      var now = DateTime(2026, 12, 29, 12, 0);
      final lock = AppLockController(clock: () => now, hashIterations: 1200);
      await lock.configurePin('123456');
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
        encryptedCache: EncryptedCacheStore(),
        appLock: lock,
      );
      addTearDown(state.dispose);

      final release = AppUpdateRelease(
        version: '1.2.0',
        buildNumber: 2,
        commitSha: 'aaaaaaa222222233333334444444555555566666',
        apkUrl: Uri.parse(
          'https://github.com/igorgmassi/granapaca/releases/download/v1.2.0/granapaca-v1.2.0.apk',
        ),
        releaseUrl: Uri.parse(
          'https://github.com/igorgmassi/granapaca/releases/tag/v1.2.0',
        ),
        sha256: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        releaseNotes: 'Teste',
        source: AppUpdateSource.manifest,
      );
      final updateService = _FakeUpdateService(
        AppUpdateCheckResult(
          status: AppUpdateStatus.updateAvailable,
          currentBuild: const AppBuildInfo(),
          checkedAtUtc: DateTime.utc(2026, 12, 29),
          release: release,
          message: 'Atualização disponível',
        ),
      );
      var returnPermissionRequired = false;
      final installer = _FakeApkInstaller(
        onDownload: () async {
          expect(lock.isAutoLockSuspended, isTrue);
          return ApkInstallResult(
            status: returnPermissionRequired
                ? ApkInstallStatus.permissionRequired
                : ApkInstallStatus.installerLaunched,
            message: 'ok',
          );
        },
        onOpenPermissions: () async {
          expect(lock.isAutoLockSuspended, isTrue);
          return true;
        },
      );

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AppUpdateCard(
                  updateService: updateService,
                  apkInstaller: installer,
                  isWebOverride: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pumpAndSettle();
      expect(lock.isAutoLockSuspended, isTrue);
      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 3));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isFalse);
      expect(lock.isAutoLockSuspended, isFalse);

      returnPermissionRequired = true;
      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pumpAndSettle();
      expect(lock.isAutoLockSuspended, isFalse);

      await tester.tap(find.byKey(const Key('updates_open_permissions_button')));
      await tester.pumpAndSettle();
      expect(lock.isAutoLockSuspended, isTrue);
      lock.handleLifecycleState(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 3));
      lock.handleLifecycleState(AppLifecycleState.resumed);
      expect(lock.isLocked, isFalse);
      expect(lock.isAutoLockSuspended, isFalse);
    });

    testWidgets('SettingsScreen backup restore picker wraps fileTransferDriver', (tester) async {
      final lock = AppLockController(hashIterations: 1200);
      await lock.configurePin('123456');
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.light),
        encryptedCache: EncryptedCacheStore(),
        appLock: lock,
      );
      addTearDown(state.dispose);

      var sawSuspendedInPick = false;
      debugSetFileTransferDriver(
        _FakeFileDriver(
          onPick: () async {
            sawSuspendedInPick = lock.isAutoLockSuspended;
            return null;
          },
        ),
      );
      addTearDown(() => debugSetFileTransferDriver(null));

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_restore_gpaca_button')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(
        find.byKey(const Key('settings_restore_gpaca_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings_restore_gpaca_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gpaca_pick_file_button')));
      await tester.pumpAndSettle();
      expect(sawSuspendedInPick, isTrue);
      expect(lock.isAutoLockSuspended, isFalse);
    });
  });
}
