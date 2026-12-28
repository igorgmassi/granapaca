import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/main.dart';
import 'package:granapaca/screens/onboarding_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/state/preferences_store_io.dart';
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

Future<void> _scrollToWidget(
  WidgetTester tester,
  Finder finder, {
  double delta = 240,
  Finder? scrollable,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: scrollable ?? find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Accessibility persistence (PreferencesStore & AppState)', () {
    test(
      'FilePreferencesStore persists highContrast, textScaleFactor and reduceAnimations across restarts',
      () async {
        final dir = Directory.systemTemp.createTempSync(
          'granapaca_a11y_prefs_',
        );
        addTearDown(() => dir.deleteSync(recursive: true));

        final file = File('${dir.path}/prefs.json');
        final store1 = FilePreferencesStore(file);
        expect(store1.readHighContrast(), isFalse);
        expect(store1.readTextScaleFactor(), 1.0);
        expect(store1.readReduceAnimations(), isFalse);

        await store1.writeHighContrast(true);
        await store1.writeTextScaleFactor(1.5);
        await store1.writeReduceAnimations(true);

        final store2 = FilePreferencesStore(file);
        expect(store2.readHighContrast(), isTrue);
        expect(store2.readTextScaleFactor(), 1.5);
        expect(store2.readReduceAnimations(), isTrue);

        await store2.writeTextScaleFactor(2.0);
        final store3 = FilePreferencesStore(file);
        expect(store3.readTextScaleFactor(), 2.0);
      },
    );

    test(
      'normalizeTextScaleFactor snaps supported values and guards invalid inputs',
      () {
        expect(normalizeTextScaleFactor(1.0), 1.0);
        expect(normalizeTextScaleFactor(1.25), 1.25);
        expect(normalizeTextScaleFactor(1.5), 1.5);
        expect(normalizeTextScaleFactor(2.0), 2.0);
        expect(normalizeTextScaleFactor(99.0), 2.0);
        expect(normalizeTextScaleFactor(0.2), 1.0);
        expect(normalizeTextScaleFactor(double.nan), 1.0);
        expect(normalizeTextScaleFactor(double.infinity), 1.0);
        expect(normalizeTextScaleFactor(null), 1.0);
      },
    );

    test('AppState exposes, notifies and persists accessibility settings', () async {
      final prefs = InMemoryPreferencesStore();
      final state = AppState(preferencesStore: prefs);
      addTearDown(state.dispose);

      var notifications = 0;
      state.addListener(() => notifications++);

      expect(state.highContrast, isFalse);
      expect(state.textScaleFactor, 1.0);
      expect(state.reduceAnimations, isFalse);

      await state.setHighContrast(true);
      await state.setTextScaleFactor(2.0);
      await state.setReduceAnimations(true);

      expect(notifications, 3);
      expect(state.highContrast, isTrue);
      expect(state.textScaleFactor, 2.0);
      expect(state.reduceAnimations, isTrue);
      expect(prefs.readHighContrast(), isTrue);
      expect(prefs.readTextScaleFactor(), 2.0);
      expect(prefs.readReduceAnimations(), isTrue);
    });
  });

  group('High Contrast WCAG AA/AAA Theme & Tokens', () {
    test(
      'granaHighContrastLight and granaHighContrastDark pass WCAG AAA for text/buttons and >= 4.5:1 for borders',
      () {
        for (final pair in [
          (
            name: 'HC Light',
            scheme: granaHighContrastLightColorScheme,
            tokens: GranaTokens.highContrastLight,
          ),
          (
            name: 'HC Dark',
            scheme: granaHighContrastDarkColorScheme,
            tokens: GranaTokens.highContrastDark,
          ),
        ]) {
          final s = pair.scheme;
          final t = pair.tokens;
          expect(t.highContrast, isTrue, reason: pair.name);
          expect(
            _contrastRatio(s.onSurface, s.surface),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} onSurface/surface',
          );
          expect(
            _contrastRatio(s.onSurface, s.surfaceContainerLow),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} onSurface/card',
          );
          expect(
            _contrastRatio(s.onSurfaceVariant, s.surfaceContainerLow),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} onSurfaceVariant/card',
          );
          expect(
            _contrastRatio(s.onPrimary, s.primary),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} onPrimary/primary',
          );
          expect(
            _contrastRatio(s.primary, s.surfaceContainerLow),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} primary/card',
          );
          expect(
            _contrastRatio(s.error, s.surfaceContainerLow),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} error/card',
          );
          expect(
            _contrastRatio(t.mata, s.surfaceContainerLow),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} mata/card',
          );
          expect(
            _contrastRatio(t.rio, s.surfaceContainerLow),
            greaterThanOrEqualTo(7.0),
            reason: '${pair.name} rio/card',
          );
          expect(
            _contrastRatio(s.outline, s.surfaceContainerLow),
            greaterThanOrEqualTo(4.5),
            reason: '${pair.name} outline/card',
          );
          expect(
            _contrastRatio(s.outlineVariant, s.surfaceContainerLow),
            greaterThanOrEqualTo(4.5),
            reason: '${pair.name} outlineVariant/card',
          );
        }
      },
    );

    testWidgets(
      'Widget-level HC theme enforces >= 4.5:1 on flame pills, NavigationRail, NavigationBar, and FilledButton',
      (tester) async {
        for (final entry in <(String, ThemeData)>[
          ('HC Light', granaLightTheme(highContrast: true)),
          ('HC Dark', granaDarkTheme(highContrast: true)),
        ]) {
          final theme = entry.$2;
          late BuildContext capturedCtx;
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    capturedCtx = context;
                    final tokens = GranaTokens.of(context);
                    return Row(
                      children: [
                        NavigationRail(
                          selectedIndex: 0,
                          onDestinationSelected: (_) {},
                          destinations: const [
                            NavigationRailDestination(
                              icon: Icon(Icons.home_outlined),
                              selectedIcon: Icon(Icons.home),
                              label: Text('Início'),
                            ),
                            NavigationRailDestination(
                              icon: Icon(Icons.settings_outlined),
                              selectedIcon: Icon(Icons.settings),
                              label: Text('Ajustes'),
                            ),
                          ],
                        ),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                decoration: granaFlamePillDecoration(
                                  context,
                                  selected: true,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Text(
                                  'Ativo',
                                  style: TextStyle(
                                    color: granaOnAccentColor(context),
                                  ),
                                ),
                              ),
                              FilledButton(
                                onPressed: () {},
                                child: const Text('Continuar'),
                              ),
                              Text('Token HC: ${tokens.highContrast}'),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final scheme = Theme.of(capturedCtx).colorScheme;
          final tokens = GranaTokens.of(capturedCtx);
          final onAccent = granaOnAccentColor(capturedCtx);
          final pillDeco = granaFlamePillDecoration(
            capturedCtx,
            selected: true,
          );
          final gradientColors =
              (pillDeco.gradient! as LinearGradient).colors;
          for (final stop in gradientColors) {
            expect(
              _contrastRatio(onAccent, stop),
              greaterThanOrEqualTo(4.5),
              reason: '${entry.$1} flame pill stop $stop contrast',
            );
          }
          expect(
            _contrastRatio(Colors.white, tokens.accentPillStart),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.$1} white on accentPillStart',
          );
          expect(
            _contrastRatio(Colors.white, tokens.accentPillEnd),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.$1} white on accentPillEnd',
          );

          final railTheme = Theme.of(capturedCtx).navigationRailTheme;
          expect(
            _contrastRatio(
              railTheme.selectedIconTheme!.color!,
              railTheme.indicatorColor!,
            ),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.$1} NavigationRail indicator vs selectedIcon',
          );

          final barTheme = Theme.of(capturedCtx).navigationBarTheme;
          expect(
            _contrastRatio(Colors.white, barTheme.indicatorColor!),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.$1} NavigationBar indicator vs white',
          );
          expect(
            _contrastRatio(scheme.onPrimary, scheme.primary),
            greaterThanOrEqualTo(7.0),
            reason: '${entry.$1} FilledButton onPrimary/primary',
          );
        }
      },
    );

    testWidgets(
      'App automatically applies high contrast theme when OS MediaQuery.highContrast is true',
      (tester) async {
        final prefs = InMemoryPreferencesStore(themeMode: ThemeMode.light);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(412, 900),
              highContrast: true,
            ),
            child: GranaPaCaApp(preferencesStore: prefs),
          ),
        );
        await tester.pumpAndSettle();

        final ctx = tester.element(find.text('Saldo do mês'));
        expect(GranaTokens.of(ctx).highContrast, isTrue);
        expect(
          Theme.of(ctx).colorScheme.primary,
          granaHighContrastLightColorScheme.primary,
        );
      },
    );
  });

  group('SettingsScreen Accessibility controls, 2.0x composition, keyboard focus & 48dp targets', () {
    testWidgets(
      'SettingsScreen toggles High Contrast, Text Scale (1.0x..2.0x) and Reduce Animations, composes with OS TextScaler, meets 48dp targets and captures PNGs',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(430, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final store = InMemoryPreferencesStore(themeMode: ThemeMode.light);

          final appKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: appKey,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(430, 1280),
                  textScaler: TextScaler.linear(1.25),
                ),
                child: GranaPaCaApp(
                  preferencesStore: store,
                  initialMode: AppMode.localDevice,
                  simulateNoConnections: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Navigate to Settings tab.
          await tester.tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Ajustes'),
            ),
          );
          await tester.pumpAndSettle();

          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_accessibility_section')),
          );
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_reduce_animations_switch')),
          );

          // Verify 48dp touch targets on all new accessibility controls.
          for (final key in const [
            Key('settings_high_contrast_switch'),
            Key('settings_text_scale_1_0'),
            Key('settings_text_scale_1_25'),
            Key('settings_text_scale_1_5'),
            Key('settings_text_scale_2_0'),
            Key('settings_reduce_animations_switch'),
          ]) {
            final size = tester.getSize(find.byKey(key));
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
          }

          // Toggle High Contrast ON (Light mode).
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_high_contrast_switch')),
          );
          await tester.tap(
            find.byKey(const Key('settings_high_contrast_switch')),
          );
          await tester.pumpAndSettle();

          expect(store.readHighContrast(), isTrue);
          var settingsCtx = tester.element(
            find.byKey(const Key('settings_high_contrast_switch')),
          );
          expect(GranaTokens.of(settingsCtx).highContrast, isTrue);
          expect(
            Theme.of(settingsCtx).colorScheme.primary,
            granaHighContrastLightColorScheme.primary,
          );
          await _captureEvidenceIfRequested(
            tester,
            appKey,
            '01_settings_high_contrast_light.png',
          );

          // Switch to Dark theme in Settings and capture High Contrast Dark.
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_theme_dark_pill')),
            delta: -240,
          );
          await tester.tap(find.byKey(const Key('settings_theme_dark_pill')));
          await tester.pumpAndSettle();
          expect(store.readThemeMode(), ThemeMode.dark);
          settingsCtx = tester.element(
            find.byKey(const Key('settings_high_contrast_switch')),
          );
          expect(
            Theme.of(settingsCtx).colorScheme.primary,
            granaHighContrastDarkColorScheme.primary,
          );

          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_accessibility_section')),
          );
          await _captureEvidenceIfRequested(
            tester,
            appKey,
            '02_settings_high_contrast_dark.png',
          );

          // Select 1.5x and verify composition with OS 1.25x -> 1.875x.
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_text_scale_1_5')),
          );
          await tester.tap(find.byKey(const Key('settings_text_scale_1_5')));
          await tester.pumpAndSettle();
          expect(store.readTextScaleFactor(), 1.5);
          settingsCtx = tester.element(
            find.byKey(const Key('settings_text_scale_1_5')),
          );
          expect(
            MediaQuery.textScalerOf(settingsCtx).scale(16.0),
            closeTo(30.0, 0.05),
          );

          // Select 2.0x and switch back to High Contrast Light on narrow 390px viewport.
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_text_scale_2_0')),
          );
          await tester.tap(find.byKey(const Key('settings_text_scale_2_0')));
          await tester.pumpAndSettle();
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_theme_light_pill')),
            delta: -240,
          );
          await tester.tap(find.byKey(const Key('settings_theme_light_pill')));
          await tester.pumpAndSettle();

          // Toggle Reduce Animations ON.
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_reduce_animations_switch')),
            delta: 240,
          );
          await tester.tap(
            find.byKey(const Key('settings_reduce_animations_switch')),
          );
          await tester.pumpAndSettle();
          expect(store.readReduceAnimations(), isTrue);
          expect(
            MediaQuery.disableAnimationsOf(
              tester.element(
                find.byKey(const Key('settings_reduce_animations_switch')),
              ),
            ),
            isTrue,
          );

          // Verify cold restart with 2.0x + High Contrast + Reduce Animations on desktop NavigationRail,
          // and narrow 390px High Contrast Light + 2.0x without overflow.
          tester.view.physicalSize = const Size(1280, 900);
          await tester.pumpWidget(
            GranaPaCaApp(
              key: const ValueKey('restarted_reduce_anim_desktop'),
              preferencesStore: store,
              initialMode: AppMode.localDevice,
              simulateNoConnections: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final railCtx = tester.element(
            find.text('Conecte seus bancos para começar'),
          );
          expect(MediaQuery.disableAnimationsOf(railCtx), isTrue);
          expect(MediaQuery.textScalerOf(railCtx).scale(16.0), 32.0);
          expect(GranaTokens.of(railCtx).highContrast, isTrue);

          await store.writeReduceAnimations(false);
          tester.view.physicalSize = const Size(390, 1280);
          final scale2xKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: scale2xKey,
              child: GranaPaCaApp(
                key: const ValueKey('restarted_2x'),
                preferencesStore: store,
                initialMode: AppMode.localDevice,
                simulateNoConnections: true,
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Ajustes'),
            ),
          );
          await tester.pumpAndSettle();

          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_accessibility_section')),
          );
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_text_scale_2_0')),
          );
          expect(tester.takeException(), isNull);

          final restartedCtx = tester.element(
            find.byKey(const Key('settings_text_scale_2_0')),
          );
          expect(MediaQuery.textScalerOf(restartedCtx).scale(16.0), 32.0);
          expect(GranaTokens.of(restartedCtx).highContrast, isTrue);

          // Verify descriptive Semantics on accessibility controls.
          expect(
            find.bySemanticsLabel(RegExp('Alto contraste')),
            findsWidgets,
          );
          expect(
            find.bySemanticsLabel('Tamanho do texto 2.0x'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('Reduzir animações')),
            findsWidgets,
          );

          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_high_contrast_switch')),
            delta: -240,
          );
          await _captureEvidenceIfRequested(
            tester,
            scale2xKey,
            '03_settings_a11y_scale_2x_light.png',
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Desktop keyboard navigation reaches accessibility controls with visible GranaFocusRing',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = AppState(preferencesStore: InMemoryPreferencesStore());
        addTearDown(state.dispose);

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

        await _scrollToWidget(
          tester,
          find.byKey(const Key('settings_text_scale_1_5')),
        );

        final scale15Finder = find.byKey(const Key('settings_text_scale_1_5'));
        final inkWell = tester.widget<InkWell>(scale15Finder);
        expect(inkWell.onFocusChange, isNotNull);

        // InkWell attaches its Focus widget above its child; query Focus.of on
        // the ConstrainedBox child inside InkWell and test Tab/Enter navigation.
        final child15Finder = find
            .descendant(of: scale15Finder, matching: find.byType(ConstrainedBox))
            .first;
        final node = Focus.of(tester.element(child15Finder));
        node.requestFocus();
        await tester.pumpAndSettle();
        expect(node.hasFocus, isTrue);

        // Verify GranaFocusRing draws a 2.5px primary focus ring around the focused pill.
        final ringDecorated = find.ancestor(
          of: scale15Finder,
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.position == DecorationPosition.foreground &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).border != null,
          ),
        );
        expect(ringDecorated, findsWidgets);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(state.textScaleFactor, 1.5);

        // Tab moves keyboard focus to the next control (2.0x pill).
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final scale20Finder = find.byKey(const Key('settings_text_scale_2_0'));
        final child20Finder = find
            .descendant(of: scale20Finder, matching: find.byType(ConstrainedBox))
            .first;
        final node20 = Focus.of(tester.element(child20Finder));
        expect(node20.hasFocus, isTrue);
      },
    );

    testWidgets(
      'GranaFocusRing uses scheme.tertiary with >= 7.0:1 outer border contrast when onPrimary in high contrast',
      (tester) async {
        for (final theme in [
          granaLightTheme(highContrast: true),
          granaDarkTheme(highContrast: true),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Center(
                  child: GranaFocusRing(
                    borderRadius: BorderRadius.circular(20),
                    onPrimary: true,
                    builder: (context, focused, onFocusChange) => InkWell(
                      key: const Key('hc_focus_target'),
                      onTap: () {},
                      onFocusChange: onFocusChange,
                      child: const SizedBox(width: 48, height: 48),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final target = find.byKey(const Key('hc_focus_target'));
          final focusNode = Focus.of(
            tester.element(
              find.descendant(of: target, matching: find.byType(SizedBox)).first,
            ),
          );
          focusNode.requestFocus();
          await tester.pumpAndSettle();

          final ringBox = tester.widget<DecoratedBox>(
            find.ancestor(
              of: target,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is DecoratedBox &&
                    w.position == DecorationPosition.foreground &&
                    w.decoration is BoxDecoration &&
                    (w.decoration as BoxDecoration).border != null,
              ),
            ).first,
          );
          final border =
              ((ringBox.decoration as BoxDecoration).border! as Border).top;
          expect(border.color, theme.colorScheme.tertiary);
          expect(border.width, 2.2);
          expect(
            _contrastRatio(
              border.color,
              theme.colorScheme.surfaceContainerLow,
            ),
            greaterThanOrEqualTo(7.0),
          );
        }
      },
    );

    testWidgets(
      'TocaLaunchIntroWrapper preserves launch intro under in-app reduceAnimations while OS disableAnimations skips it',
      (tester) async {
        final inAppReducedStore = InMemoryPreferencesStore(
          reduceAnimations: true,
        );
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(412, 900),
              disableAnimations: false,
            ),
            child: GranaPaCaApp(
              preferencesStore: inAppReducedStore,
              initialMode: AppMode.localDevice,
              simulateNoConnections: true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          find.byKey(const Key('toca_launch_intro_overlay')),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 4));

        final osDefaultStore = InMemoryPreferencesStore(
          reduceAnimations: false,
        );
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(412, 900),
              disableAnimations: true,
            ),
            child: GranaPaCaApp(
              preferencesStore: osDefaultStore,
              initialMode: AppMode.localDevice,
              simulateNoConnections: true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          find.byKey(const Key('toca_launch_intro_overlay')),
          findsNothing,
        );
        await tester.pump(const Duration(seconds: 4));
      },
    );
  });

  group('OnboardingScreen accessibility shortcut & 2.0x layout', () {
    testWidgets(
      'OnboardingScreen exposes discreet 48dp accessibility shortcut, updates theme/scale live without overflow at 2.0x, and captures PNG',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(410, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final store = InMemoryPreferencesStore(themeMode: ThemeMode.dark);
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundaryKey,
              child: GranaPaCaApp(
                preferencesStore: store,
                startInOnboarding: true,
              ),
            ),
          );
          await tester.pumpAndSettle();

          final shortcutFinder = find.byKey(
            const Key('onboarding_accessibility_button'),
          );
          expect(shortcutFinder, findsOneWidget);
          final shortcutSize = tester.getSize(shortcutFinder);
          expect(shortcutSize.width, greaterThanOrEqualTo(48));
          expect(shortcutSize.height, greaterThanOrEqualTo(48));
          expect(
            find.bySemanticsLabel('Controles de acessibilidade'),
            findsOneWidget,
          );

          await tester.tap(shortcutFinder);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('onboarding_accessibility_sheet')),
            findsOneWidget,
          );

          await tester.tap(
            find.byKey(const Key('settings_high_contrast_switch')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('settings_text_scale_2_0')));
          await tester.pumpAndSettle();
          await _scrollToWidget(
            tester,
            find.byKey(const Key('settings_reduce_animations_switch')),
            scrollable: find.descendant(
              of: find.byKey(const Key('onboarding_accessibility_sheet')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.tap(
            find.byKey(const Key('settings_reduce_animations_switch')),
          );
          await tester.pumpAndSettle();

          expect(store.readHighContrast(), isTrue);
          expect(store.readTextScaleFactor(), 2.0);
          expect(store.readReduceAnimations(), isTrue);
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            boundaryKey,
            '04_onboarding_shortcut_high_contrast_dark_2x.png',
          );

          await tester.tap(
            find.byKey(const Key('onboarding_accessibility_close_button')),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('onboarding_accessibility_sheet')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
          final onboardingCtx = tester.element(
            find.byType(OnboardingScreen),
          );
          expect(GranaTokens.of(onboardingCtx).highContrast, isTrue);
          expect(MediaQuery.textScalerOf(onboardingCtx).scale(16.0), 32.0);
          expect(MediaQuery.disableAnimationsOf(onboardingCtx), isTrue);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
