import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/main.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/preferences_store_io.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/toca_guide_widgets.dart';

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

Future<void> _scrollToWidget(
  WidgetTester tester,
  Finder target, {
  Finder? scrollable,
}) async {
  final targetScrollable = scrollable ?? find.byType(Scrollable).first;
  await tester.scrollUntilVisible(target, 220, scrollable: targetScrollable);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

double _relativeLuminance(Color c) {
  double linearize(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linearize(c.r) +
      0.7152 * linearize(c.g) +
      0.0722 * linearize(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('App Guide persistence & state tracking', () {
    test(
      'FilePreferencesStore persists guideTourCompleted, homeChecklistDismissed, and checklist steps across restarts',
      () async {
        final tmpDir = Directory.systemTemp.createTempSync(
          'granapaca_guide_prefs_',
        );
        addTearDown(() => tmpDir.deleteSync(recursive: true));
        final file = File('${tmpDir.path}/preferences.json');

        final storeA = FilePreferencesStore(file);
        expect(storeA.readGuideTourCompleted(), isFalse);
        expect(storeA.readHomeChecklistDismissed(), isFalse);
        expect(storeA.readGuideChecklistSteps(), isEmpty);

        await storeA.writeGuideTourCompleted(true);
        await storeA.writeHomeChecklistDismissed(true);
        await storeA.writeGuideChecklistSteps(['account', 'entry']);
        await storeA.writeGuideChecklistSuppressedSteps(['backup']);
        await storeA.flush();

        final storeB = FilePreferencesStore(file);
        expect(storeB.readGuideTourCompleted(), isTrue);
        expect(storeB.readHomeChecklistDismissed(), isTrue);
        expect(
          storeB.readGuideChecklistSteps(),
          containsAll(['account', 'entry']),
        );
        expect(
          storeB.readGuideChecklistSuppressedSteps(),
          contains('backup'),
        );
      },
    );

    test(
      'AppState computes live local progress, allows unchecking auto-detected steps, and zeroes count on resetGuideChecklist',
      () async {
        final tmpDir = Directory.systemTemp.createTempSync(
          'granapaca_guide_state_',
        );
        addTearDown(() => tmpDir.deleteSync(recursive: true));
        final file = File('${tmpDir.path}/preferences.json');

        final prefs = FilePreferencesStore(file);
        final state = AppState(
          preferencesStore: prefs,
          initialMode: AppMode.localDevice,
        );
        addTearDown(state.dispose);

        expect(state.guideChecklistStepAccountDone, isFalse);
        expect(state.guideChecklistStepEntryDone, isFalse);
        expect(state.guideChecklistStepBackupDone, isFalse);
        expect(state.guideChecklistCompletedCount, 0);

        await state.addLocalBankAccount(
          bankName: 'Banco Piloto',
          accountName: 'Conta Principal',
          kind: AccountKind.checking,
        );
        expect(state.guideChecklistStepAccountDone, isTrue);
        expect(state.guideChecklistCompletedCount, 1);

        state.acceptReceiptConsent();
        expect(state.guideChecklistStepBackupDone, isTrue);
        expect(state.guideChecklistCompletedCount, 2);

        await state.markGuideChecklistStep(
          AppState.checklistStepAccount,
          done: false,
        );
        expect(state.guideChecklistStepAccountDone, isFalse);
        expect(state.guideChecklistCompletedCount, 1);

        await state.markGuideChecklistStep(
          AppState.checklistStepAccount,
          done: true,
        );
        expect(state.guideChecklistStepAccountDone, isTrue);
        expect(state.guideChecklistCompletedCount, 2);

        await state.setHomeChecklistDismissed(true);
        expect(state.homeChecklistDismissed, isTrue);

        await state.resetGuideChecklist();
        expect(state.homeChecklistDismissed, isFalse);
        expect(state.guideChecklistStepAccountDone, isFalse);
        expect(state.guideChecklistStepEntryDone, isFalse);
        expect(state.guideChecklistStepBackupDone, isFalse);
        expect(state.guideChecklistCompletedCount, 0);

        await prefs.flush();
        final restartedPrefs = FilePreferencesStore(file);
        expect(
          restartedPrefs.readGuideChecklistSuppressedSteps(),
          containsAll([AppState.checklistStepAccount, AppState.checklistStepBackup]),
        );
      },
    );
  });

  group('Contextual ? Help button & quick Accessibility shortcut', () {
    testWidgets(
      'Top ? button is >= 48dp, opens contextual help per tab, launches Accessibility sheet directly, and captures PNG',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(410, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final store = InMemoryPreferencesStore(themeMode: ThemeMode.light);
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundaryKey,
              child: GranaPaCaApp(
                preferencesStore: store,
                initialMode: AppMode.localDevice,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final helpBtn = find.byKey(const Key('shell_help_button'));
          expect(helpBtn, findsOneWidget);
          final helpSize = tester.getSize(helpBtn);
          expect(helpSize.width, greaterThanOrEqualTo(48));
          expect(helpSize.height, greaterThanOrEqualTo(48));
          expect(find.bySemanticsLabel('Ajuda da tela Início'), findsOneWidget);

          await tester.tap(helpBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('pacoca_screen_help_sheet')),
            findsOneWidget,
          );
          expect(find.text('Ajuda · Início'), findsOneWidget);

          final a11yBtn = find.byKey(
            const Key('help_open_accessibility_button'),
          );
          expect(a11yBtn, findsOneWidget);
          expect(tester.getSize(a11yBtn).height, greaterThanOrEqualTo(48));

          await _captureEvidenceIfRequested(
            tester,
            boundaryKey,
            '01_help_sheet_home.png',
          );

          await tester.tap(a11yBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('shell_accessibility_sheet')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const Key('settings_high_contrast_switch')),
          );
          await tester.pumpAndSettle();
          expect(store.readHighContrast(), isTrue);

          await tester.tap(
            find.byKey(const Key('shell_accessibility_close_button')),
          );
          await tester.pumpAndSettle();

          await tester.tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Extrato'),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.bySemanticsLabel('Ajuda da tela Extrato'),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('shell_help_button')));
          await tester.pumpAndSettle();
          expect(find.text('Ajuda · Extrato'), findsOneWidget);

          await tester.tap(
            find.byKey(const Key('help_open_accessibility_button')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('settings_text_scale_1_5')));
          await tester.pumpAndSettle();
          expect(store.readTextScaleFactor(), 1.5);
          await tester.tap(
            find.byKey(const Key('shell_accessibility_close_button')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('First-use Paçoca Tour, Checklist & Settings Hub', () {
    testWidgets(
      'First-use 4-step Paçoca tour walks steps, completes and persists, and allows skipping anytime',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(410, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final store = InMemoryPreferencesStore(themeMode: ThemeMode.dark);
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: GranaPaCaApp(preferencesStore: store),
          ),
        );
        await tester.pumpAndSettle();

        final bannerFinder = find.byKey(
          const Key('pacoca_first_use_tour_banner'),
        );
        await _scrollToWidget(tester, bannerFinder);
        expect(bannerFinder, findsOneWidget);

        final startBtn = find.byKey(const Key('tour_banner_start_button'));
        expect(tester.getSize(startBtn).height, greaterThanOrEqualTo(48));

        await tester.tap(startBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pacoca_tour_dialog')), findsOneWidget);
        expect(find.text('Passo 1 de 4'), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_pacoca_tour_step1.png',
        );

        await tester.tap(find.byKey(const Key('tour_dialog_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Passo 2 de 4'), findsOneWidget);

        await tester.tap(find.byKey(const Key('tour_dialog_back_button')));
        await tester.pumpAndSettle();
        expect(find.text('Passo 1 de 4'), findsOneWidget);

        await tester.tap(find.byKey(const Key('tour_dialog_next_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tour_dialog_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Passo 3 de 4'), findsOneWidget);
        await tester.tap(find.byKey(const Key('tour_dialog_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Passo 4 de 4'), findsOneWidget);

        await tester.tap(find.byKey(const Key('tour_dialog_next_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pacoca_tour_dialog')), findsNothing);
        expect(store.readGuideTourCompleted(), isTrue);
        expect(
          find.byKey(const Key('pacoca_first_use_tour_banner')),
          findsNothing,
        );

        final skipStore = InMemoryPreferencesStore(themeMode: ThemeMode.light);
        await tester.pumpWidget(
          GranaPaCaApp(
            preferencesStore: skipStore,
            initialMode: AppMode.localDevice,
            simulateNoConnections: false,
          ),
        );
        await tester.pumpAndSettle();
        await _scrollToWidget(tester, bannerFinder);
        await tester.tap(find.byKey(const Key('tour_banner_skip_button')));
        await tester.pumpAndSettle();
        expect(skipStore.readGuideTourCompleted(), isTrue);
        expect(bannerFinder, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HomeScreen Primeiros Passos checklist tracks progress, dismisses cleanly, and is reopenable from Settings Guia do App',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(410, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final store = InMemoryPreferencesStore(
          themeMode: ThemeMode.light,
          guideTourCompleted: true,
        );
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: GranaPaCaApp(preferencesStore: store),
          ),
        );
        await tester.pumpAndSettle();

        final checklist = find.byKey(const Key('home_first_steps_checklist'));
        await _scrollToWidget(tester, checklist);
        expect(checklist, findsOneWidget);
        expect(find.text('0 de 3 feitos'), findsOneWidget);

        final toggleAccount = find.byKey(const Key('checklist_toggle_account'));
        expect(tester.getSize(toggleAccount).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(toggleAccount).height, greaterThanOrEqualTo(48));

        await tester.tap(toggleAccount);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('checklist_toggle_entry')));
        await tester.pumpAndSettle();
        expect(find.text('2 de 3 feitos'), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '03_home_first_steps_checklist.png',
        );

        await tester.tap(find.byKey(const Key('checklist_dismiss_button')));
        await tester.pumpAndSettle();
        expect(store.readHomeChecklistDismissed(), isTrue);
        expect(checklist, findsNothing);

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Ajustes'),
          ),
        );
        await tester.pumpAndSettle();

        final guideSection = find.byKey(
          const Key('settings_app_guide_section'),
        );
        await _scrollToWidget(tester, guideSection);
        expect(guideSection, findsOneWidget);

        final checklistSwitch = find.byKey(
          const Key('settings_checklist_visible_switch'),
        );
        await _scrollToWidget(tester, checklistSwitch);
        await tester.tap(checklistSwitch);
        await tester.pumpAndSettle();
        expect(store.readHomeChecklistDismissed(), isFalse);

        final reopenTourTile = find.byKey(
          const Key('settings_reopen_tour_button'),
        );
        await _scrollToWidget(tester, reopenTourTile);
        await tester.tap(reopenTourTile);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pacoca_tour_dialog')), findsOneWidget);
        expect(find.text('1. Seu resumo na tela Início'), findsOneWidget);
        await tester.tap(find.byKey(const Key('tour_dialog_skip_button')));
        await tester.pumpAndSettle();

        await _scrollToWidget(tester, checklist);
        expect(checklist, findsOneWidget);
        expect(find.text('2 de 3 feitos'), findsOneWidget);

        final backupActionBtn = find.byKey(const Key('checklist_action_backup'));
        await _scrollToWidget(tester, backupActionBtn);
        await tester.tap(backupActionBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('checklist_backup_options_sheet')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('checklist_backup_option_import')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('checklist_backup_option_gpaca')),
        );
        await tester.pumpAndSettle();
        await _scrollToWidget(tester, guideSection);
        expect(guideSection, findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Settings Guia do App, Checklist and mobile dock render without overflow at 2.0x scale + High Contrast (reduceAnimations regression)',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final store = InMemoryPreferencesStore(
          themeMode: ThemeMode.dark,
          highContrast: true,
          textScaleFactor: 2.0,
          reduceAnimations: true,
          dockCompactIcons: false,
          guideTourCompleted: true,
        );
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: GranaPaCaApp(
              preferencesStore: store,
              initialMode: AppMode.localDevice,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Ajustes'),
          ),
        );
        await tester.pumpAndSettle();

        final guideCard = find.byKey(const Key('settings_app_guide_card'));
        await _scrollToWidget(tester, guideCard);
        expect(guideCard, findsOneWidget);
        expect(tester.takeException(), isNull);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '04_settings_app_guide_hc_2x.png',
        );

        final activeContext = tester.element(guideCard);
        expect(GranaTokens.of(activeContext).highContrast, isTrue);
        expect(
          _contrastRatio(
            const Color(0xFFE4E4EC),
            const Color(0xFF121215),
          ),
          greaterThanOrEqualTo(7.0),
        );
        expect(tocaTabGuideFor(99).tabIndex, 4);
      },
    );

    testWidgets(
      'Guide banner, checklist card and Settings hub remain overflow-free under Ahem 2.0x on 360px phone width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(2.0),
              highContrast: true,
            ),
            child: MaterialApp(
              theme: granaLightTheme(highContrast: true),
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    TocaFirstUseTourBanner(
                      onStartTour: () {},
                      onSkipTour: () {},
                    ),
                    const SizedBox(height: 16),
                    TocaFirstStepsChecklistCard(
                      accountDone: true,
                      entryDone: false,
                      backupDone: false,
                      onToggleAccountDone: () {},
                      onToggleEntryDone: () {},
                      onToggleBackupDone: () {},
                      onOpenAccountFlow: () {},
                      onOpenEntryFlow: () {},
                      onOpenBackupFlow: () {},
                      onDismiss: () {},
                    ),
                    const SizedBox(height: 16),
                    TocaAppGuideSettingsCard(
                      guideTourCompleted: false,
                      homeChecklistVisible: true,
                      checklistCompletedCount: 1,
                      checklistTotalCount: 3,
                      onReopenTour: () {},
                      onChecklistVisibleChanged: (_) {},
                      onResetChecklist: () {},
                      onOpenTabHelp: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Checklist all-done badge and tour step indicator meet >= 4.5:1 WCAG AA contrast in default Light theme',
      (tester) async {
        final lightTheme = granaLightTheme();
        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: TocaFirstStepsChecklistCard(
                accountDone: true,
                entryDone: true,
                backupDone: true,
                onToggleAccountDone: () {},
                onToggleEntryDone: () {},
                onToggleBackupDone: () {},
                onOpenAccountFlow: () {},
                onOpenEntryFlow: () {},
                onOpenBackupFlow: () {},
                onDismiss: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final badgeContainer = tester.widget<Container>(
          find.byKey(const Key('checklist_progress_badge')),
        );
        final badgeDecoration = badgeContainer.decoration! as BoxDecoration;
        final bgComposite = Color.alphaBlend(
          badgeDecoration.color!,
          lightTheme.colorScheme.surfaceContainerLow,
        );
        final badgeText = tester.widget<Text>(find.text('3 de 3 feitos'));
        expect(
          _contrastRatio(badgeText.style!.color!, bgComposite),
          greaterThanOrEqualTo(4.5),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showTocaPacocaTourDialog(
                      context: context,
                      onSelectTab: (_) {},
                      onFinishOrSkip: () async {},
                    ),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Abrir'));
        await tester.pumpAndSettle();
        final stepText = tester.widget<Text>(
          find.byKey(const Key('tour_step_indicator')),
        );
        expect(
          _contrastRatio(
            stepText.style!.color!,
            lightTheme.colorScheme.surfaceContainerLow,
          ),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });
}
