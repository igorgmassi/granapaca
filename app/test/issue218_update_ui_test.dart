import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/config/app_build_info.dart';
import 'package:granapaca/screens/onboarding_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/services/apk_installer.dart';
import 'package:granapaca/services/app_update_service.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/app_update_card.dart';
import 'package:material_ui/material_ui.dart';

const AppBuildInfo _sampleBuild = AppBuildInfo(
  version: '1.2.3',
  buildNumber: 45,
  commitSha: 'abcdef1234567890abcdef1234567890abcdef12',
);

final AppUpdateRelease _sampleRelease = AppUpdateRelease(
  version: '1.3.0',
  buildNumber: 50,
  commitSha: '1234567890abcdef1234567890abcdef12345678',
  publishedAtUtc: DateTime.utc(2026, 12, 29, 13, 0),
  apkUrl: Uri.parse(
    'https://github.com/igorgmassi/granapaca/releases/download/v1.3.0/granapaca-v1.3.0.apk',
  ),
  releaseUrl: Uri.parse(
    'https://github.com/igorgmassi/granapaca/releases/tag/v1.3.0',
  ),
  sha256: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  releaseNotes:
      'Auto-update com verificação SHA-256 e melhorias de acessibilidade no tema escuro.',
  source: AppUpdateSource.manifest,
);

class _FakeAppUpdateService extends AppUpdateService {
  _FakeAppUpdateService(this._handler) : super(currentBuild: _sampleBuild);

  final Future<AppUpdateCheckResult> Function() _handler;
  int checkCalls = 0;

  @override
  Future<AppUpdateCheckResult> checkForUpdate() {
    checkCalls++;
    return _handler();
  }
}

class _FakeApkInstaller implements ApkInstaller {
  _FakeApkInstaller({
    this.canInstallDirectly = true,
    this.onDownload,
  });

  @override
  final bool canInstallDirectly;

  @override
  bool get canOpenOfficialLink => true;

  final Future<ApkInstallResult> Function(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  })?
  onDownload;

  int openLinkCalls = 0;
  int openPermissionsCalls = 0;
  bool lastPreferReleasePage = false;
  Uri? lastOpenedUrl;

  @override
  Future<ApkInstallResult> downloadAndInstall(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    if (onDownload != null) {
      return onDownload!(
        release,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }
    return const ApkInstallResult(
      status: ApkInstallStatus.installerLaunched,
      message:
          'Integridade SHA-256 confirmada. Siga as instruções do instalador do Android.',
    );
  }

  @override
  Future<ApkInstallResult> openOfficialDownload(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  }) async {
    openLinkCalls++;
    lastPreferReleasePage = preferReleasePage;
    lastOpenedUrl = preferReleasePage ? release.releaseUrl : release.apkUrl;
    return ApkInstallResult(
      status: ApkInstallStatus.openedExternalLink,
      openedUrl: lastOpenedUrl,
      message: 'Página oficial do APK aberta em nova aba.',
    );
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    openPermissionsCalls++;
    return true;
  }

  @override
  void dispose() {}
}

bool _fontsLoaded = false;

File? _findMaterialIconsFontFile() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final candidates = <String>[
    if (flutterRoot != null && flutterRoot.isNotEmpty)
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/opt/homebrew/share/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  for (final candidate in candidates) {
    final file = File(candidate);
    if (file.existsSync()) return file;
  }
  return null;
}

Future<void> _ensureEvidenceFontsLoaded() async {
  if (_fontsLoaded) return;
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var added = 0;
    for (final p in paths) {
      final f = File(p);
      if (!f.existsSync()) continue;
      final bytes = f.readAsBytesSync();
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(bytes)),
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
    final bytes = iconFont.readAsBytesSync();
    final loader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(bytes)),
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
  final dirPath = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (dirPath == null || dirPath.isEmpty) return;

  await tester.pump();
  await tester.runAsync(() async {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytesSync(byteData!.buffer.asUint8List());
  });
}

Widget _wrapCard({
  required Widget child,
  required ThemeData theme,
  required GlobalKey boundaryKey,
  double textScale = 1.0,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(420, 840),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: SingleChildScrollView(
          child: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: theme.colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 388),
                    child: Material(
                      color: theme.colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(GranaRadius.bento),
                        side: BorderSide(color: theme.colorScheme.outlineVariant),
                      ),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if ((Platform.environment['GRANAPACA_EVIDENCE_DIR'] ?? '').isNotEmpty) {
      await _ensureEvidenceFontsLoaded();
    }
  });

  group('AppUpdateCard states & accessibility', () {
    testWidgets('covers idle, checking, upToDate, error and updateAvailable (Android/Web)', (tester) async {
      final checkCompleter = Completer<AppUpdateCheckResult>();
      var nextResult = AppUpdateCheckResult(
        status: AppUpdateStatus.upToDate,
        currentBuild: _sampleBuild,
        checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 0),
        message: 'Você já está usando a versão mais recente.',
      );
      var callIndex = 0;

      final service = _FakeAppUpdateService(() async {
        callIndex++;
        if (callIndex == 1) return checkCompleter.future;
        return nextResult;
      });
      final androidInstaller = _FakeApkInstaller(canInstallDirectly: true);
      final hcDarkKey = GlobalKey();

      await tester.pumpWidget(
        _wrapCard(
          theme: granaDarkTheme(highContrast: true),
          boundaryKey: hcDarkKey,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: androidInstaller,
            isWebOverride: false,
          ),
        ),
      );

      expect(find.text('Atualizações e APK'), findsOneWidget);
      expect(find.text('Versão atual: v1.2.3+45 (abcdef1)'), findsOneWidget);
      expect(find.text('Verificar atualizações'), findsOneWidget);
      expect(find.text('Baixar app Android (.apk)'), findsNothing);

      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pump();
      expect(find.text('Consultando última release oficial no GitHub...'), findsOneWidget);

      checkCompleter.complete(nextResult);
      await tester.pumpAndSettle();
      expect(find.text('Atualizado'), findsOneWidget);
      await _capturePng(tester, hcDarkKey, 'updates_card_hc_dark_uptodate.png');

      nextResult = AppUpdateCheckResult(
        status: AppUpdateStatus.error,
        currentBuild: _sampleBuild,
        checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 1),
        errorKind: AppUpdateErrorKind.offline,
        message: 'Sem conexão com a internet para verificar atualizações.',
      );
      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();
      expect(find.text('Erro na consulta'), findsOneWidget);
      expect(
        find.text('Sem conexão com a internet para verificar atualizações.'),
        findsOneWidget,
      );

      nextResult = AppUpdateCheckResult(
        status: AppUpdateStatus.updateAvailable,
        currentBuild: _sampleBuild,
        checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 2),
        release: _sampleRelease,
        reason: AppUpdateReason.newerVersion,
        message: 'Nova versão v1.3.0 disponível.',
      );
      final lightKey = GlobalKey();
      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(),
          boundaryKey: lightKey,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: androidInstaller,
            isWebOverride: false,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();

      expect(find.text('Nova versão disponível'), findsOneWidget);
      expect(find.textContaining('Auto-update com verificação SHA-256'), findsOneWidget);
      expect(find.text('Baixar e atualizar'), findsOneWidget);
      expect(find.text('Baixar APK Android'), findsNothing);
      await _capturePng(tester, lightKey, 'updates_card_light_available.png');
    });

    testWidgets('covers downloading progress, cancel, sha256 mismatch and permissionRequired', (tester) async {
      final downloadCompleter = Completer<ApkInstallResult>();
      ApkDownloadProgressCallback? emitProgress;
      ApkDownloadCancelToken? activeToken;

      final service = _FakeAppUpdateService(() async {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.updateAvailable,
          currentBuild: _sampleBuild,
          checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 5),
          release: _sampleRelease,
          reason: AppUpdateReason.newerVersion,
          message: 'Nova versão v1.3.0 disponível.',
        );
      });

      final installer = _FakeApkInstaller(
        canInstallDirectly: true,
        onDownload: (release, {onProgress, cancelToken}) {
          emitProgress = onProgress;
          activeToken = cancelToken;
          return downloadCompleter.future;
        },
      );

      final darkKey = GlobalKey();
      await tester.pumpWidget(
        _wrapCard(
          theme: granaDarkTheme(),
          boundaryKey: darkKey,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: installer,
            isWebOverride: false,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pump();

      emitProgress?.call(
        const ApkDownloadProgress(
          receivedBytes: 12 * 1024 * 1024,
          totalBytes: 24 * 1024 * 1024,
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('updates_download_progress')), findsOneWidget);
      expect(find.textContaining('50%'), findsOneWidget);
      await _capturePng(tester, darkKey, 'updates_card_dark_downloading.png');

      await tester.tap(find.byKey(const Key('updates_cancel_download_button')));
      expect(activeToken?.isCancelled, isTrue);
      downloadCompleter.complete(
        const ApkInstallResult(
          status: ApkInstallStatus.cancelled,
          message: 'Download cancelado.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Download cancelado.'), findsOneWidget);

      final mismatchInstaller = _FakeApkInstaller(
        canInstallDirectly: true,
        onDownload: (_, {onProgress, cancelToken}) async =>
            const ApkInstallResult(
              status: ApkInstallStatus.sha256Mismatch,
              message:
                  'Verificação de integridade SHA-256 falhou. O arquivo foi descartado por segurança.',
            ),
      );
      final hcLightKey = GlobalKey();
      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(highContrast: true),
          boundaryKey: hcLightKey,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: mismatchInstaller,
            isWebOverride: false,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('SHA-256 falhou'), findsOneWidget);
      await _capturePng(tester, hcLightKey, 'updates_card_hc_light_error.png');

      final permInstaller = _FakeApkInstaller(
        canInstallDirectly: true,
        onDownload: (_, {onProgress, cancelToken}) async =>
            const ApkInstallResult(
              status: ApkInstallStatus.permissionRequired,
              message:
                  'Autorize a instalação de apps desconhecidos para concluir a atualização.',
            ),
      );
      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(),
          boundaryKey: GlobalKey(),
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: permInstaller,
            isWebOverride: false,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pumpAndSettle();

      expect(find.text('Abrir permissões'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('updates_open_permissions_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('updates_open_permissions_button')));
      await tester.pumpAndSettle();
      expect(permInstaller.openPermissionsCalls, 1);
    });

    testWidgets('renders cleanly at 2.0x text scale with Web APK button and shortcut', (tester) async {
      final service = _FakeAppUpdateService(() async {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.updateAvailable,
          currentBuild: _sampleBuild,
          checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 10),
          release: _sampleRelease,
          reason: AppUpdateReason.newerVersion,
          message: 'Nova versão v1.3.0 disponível.',
        );
      });
      final webInstaller = _FakeApkInstaller(canInstallDirectly: false);
      final scaleKey = GlobalKey();

      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(),
          boundaryKey: scaleKey,
          textScale: 2.0,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: webInstaller,
            isWebOverride: true,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Baixar APK Android'), findsOneWidget);
      expect(find.byKey(const Key('settings_web_apk_shortcut')), findsNothing);
      final openApkSize = tester.getSize(
        find.byKey(const Key('updates_open_apk_button')),
      );
      expect(openApkSize.height, greaterThanOrEqualTo(48));
      expect(openApkSize.width, greaterThanOrEqualTo(48));
      await _capturePng(tester, scaleKey, 'updates_card_2x_scale.png');

      await tester.ensureVisible(find.byKey(const Key('updates_open_apk_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('updates_open_apk_button')));
      await tester.pumpAndSettle();
      expect(webInstaller.openLinkCalls, 1);
      expect(webInstaller.lastOpenedUrl, _sampleRelease.apkUrl);
    });

    testWidgets('hides stale release while rechecking, handles didUpdateWidget swap, unsupportedPlatform and untrustedUrl', (tester) async {
      final firstCheck = Completer<AppUpdateCheckResult>();
      final secondCheck = Completer<AppUpdateCheckResult>();
      var checkCount = 0;
      final service = _FakeAppUpdateService(() {
        checkCount++;
        if (checkCount == 1) return firstCheck.future;
        return secondCheck.future;
      });
      final staleDownload = Completer<ApkInstallResult>();
      ApkDownloadCancelToken? oldToken;
      final oldInstaller = _FakeApkInstaller(
        canInstallDirectly: true,
        onDownload: (_, {onProgress, cancelToken}) {
          oldToken = cancelToken;
          return staleDownload.future;
        },
      );
      final replacementInstaller = _FakeApkInstaller(
        canInstallDirectly: true,
        onDownload: (_, {onProgress, cancelToken}) async =>
            const ApkInstallResult(
              status: ApkInstallStatus.untrustedUrl,
              message: 'URL do APK fora dos hosts oficiais permitidos.',
            ),
      );

      final sharedBoundaryKey = GlobalKey();
      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(),
          boundaryKey: sharedBoundaryKey,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: oldInstaller,
            isWebOverride: false,
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pump();
      firstCheck.complete(
        AppUpdateCheckResult(
          status: AppUpdateStatus.updateAvailable,
          currentBuild: _sampleBuild,
          checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 20),
          release: _sampleRelease,
          reason: AppUpdateReason.newerVersion,
          message: 'Nova versão v1.3.0 disponível.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('updates_release_notes_box')), findsOneWidget);

      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pump();
      expect(find.byKey(const Key('updates_release_notes_box')), findsNothing);
      expect(find.byKey(const Key('updates_download_install_button')), findsNothing);

      secondCheck.complete(
        AppUpdateCheckResult(
          status: AppUpdateStatus.updateAvailable,
          currentBuild: _sampleBuild,
          checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 21),
          release: _sampleRelease,
          reason: AppUpdateReason.newerVersion,
          message: 'Nova versão v1.3.0 disponível.',
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pump();
      expect(find.byKey(const Key('updates_download_progress')), findsOneWidget);

      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(),
          boundaryKey: sharedBoundaryKey,
          child: AppUpdateCard(
            updateService: service,
            apkInstaller: replacementInstaller,
            isWebOverride: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(oldToken?.isCancelled, isTrue);
      expect(find.byKey(const Key('updates_download_progress')), findsNothing);

      staleDownload.complete(
        const ApkInstallResult(
          status: ApkInstallStatus.installerLaunched,
          message: 'Resultado antigo ignorado.',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Resultado antigo ignorado.'), findsNothing);

      await tester.tap(find.byKey(const Key('updates_download_install_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('URL do APK fora dos hosts oficiais permitidos.'),
        findsOneWidget,
      );

      final unsupportedService = _FakeAppUpdateService(() async {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.unsupportedPlatform,
          currentBuild: _sampleBuild,
          checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 22),
          message: 'A verificação automática não está disponível nesta plataforma.',
        );
      });
      await tester.pumpWidget(
        _wrapCard(
          theme: granaLightTheme(),
          boundaryKey: GlobalKey(),
          child: AppUpdateCard(
            updateService: unsupportedService,
            apkInstaller: replacementInstaller,
            isWebOverride: false,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('updates_check_button')));
      await tester.pumpAndSettle();
      expect(find.text('Link oficial'), findsOneWidget);
      expect(
        find.byKey(const Key('updates_open_official_link_button')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('updates_open_official_link_button')),
      );
      await tester.pumpAndSettle();
      expect(replacementInstaller.openLinkCalls, 1);
      expect(replacementInstaller.lastPreferReleasePage, isTrue);
    });

    testWidgets('integrates with SettingsScreen and OnboardingScreen Web shortcut', (tester) async {
      final state = AppState();
      final service = _FakeAppUpdateService(() async {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.upToDate,
          currentBuild: _sampleBuild,
          checkedAtUtc: DateTime.utc(2026, 12, 29, 13, 15),
          message: 'Você já está usando a versão mais recente.',
        );
      });
      final webInstaller = _FakeApkInstaller(canInstallDirectly: false);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: Scaffold(
              body: SettingsScreen(
                updateService: service,
                apkInstaller: webInstaller,
                isWebOverride: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('settings_updates_card')),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings_updates_card')), findsOneWidget);
      expect(find.byKey(const Key('settings_web_apk_shortcut')), findsOneWidget);

      final onboardingKey = GlobalKey();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: granaLightTheme(),
            home: RepaintBoundary(
              key: onboardingKey,
              child: OnboardingScreen(
                profileOnly: false,
                apkInstaller: webInstaller,
                isWebOverride: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('onboarding_web_apk_shortcut')), findsOneWidget);
      final shortcutSize = tester.getSize(
        find.byKey(const Key('onboarding_web_apk_shortcut')),
      );
      expect(shortcutSize.height, greaterThanOrEqualTo(48));
      expect(find.text('Baixar app Android (.apk)'), findsOneWidget);
      await _capturePng(tester, onboardingKey, 'onboarding_web_apk_light.png');

      await tester.tap(find.text('Baixar app Android (.apk)'));
      await tester.pumpAndSettle();
      expect(webInstaller.openLinkCalls, 1);
      expect(webInstaller.lastPreferReleasePage, isTrue);
      expect(webInstaller.lastOpenedUrl, AppUpdateService.defaultReleasesPageUri);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(2.0),
              ),
              child: OnboardingScreen(
                profileOnly: false,
                apkInstaller: webInstaller,
                isWebOverride: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Baixar app Android (.apk)'), findsOneWidget);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: OnboardingScreen(
              profileOnly: false,
              apkInstaller: webInstaller,
              isWebOverride: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Baixar app Android (.apk)'), findsNothing);
    });
  });
}
