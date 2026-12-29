import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/screens/local_account_sheet.dart';
import 'package:granapaca/screens/review_queue_screen.dart';
import 'package:granapaca/screens/server_auth_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/screens/spending_screen.dart';
import 'package:granapaca/screens/transaction_detail_sheet.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/toca_guide_widgets.dart';
import 'package:material_ui/material_ui.dart';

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

Future<void> _captureEvidence(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final dir = Directory(evidenceDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytesSync(byteData.buffer.asUint8List(), flush: true);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('app/lib has zero UI Color(0x...) literals outside grana_theme.dart and the 4 whitelisted brand/QR constants', () {
    final pattern = RegExp(r'Color\s*\(\s*0x[0-9A-Fa-f]+', multiLine: true);
    final whitelist = <String, List<String>>{
      'lib/theme/pacoca_mascot.dart': [
        'Color(0xFFF25C19',
        'Color(0xFFA84C19',
        'Color(0xFFFAF8F5',
      ],
      'lib/widgets/totp_qr_code.dart': ['Color(0xFF14110F'],
    };

    final found = <String, List<String>>{};
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      if (normalized == 'lib/theme/grana_theme.dart') continue;
      final matches = pattern
          .allMatches(entity.readAsStringSync())
          .map((m) => m.group(0)!)
          .toList();
      if (matches.isNotEmpty) {
        found[normalized] = matches;
      }
    }

    expect(found, equals(whitelist));
  });

  test('replaced tokens satisfy WCAG AA contrast across light, dark, and high-contrast themes', () {
    for (final entry in [
      (
        name: 'light',
        scheme: granaLightColorScheme,
        tokens: GranaTokens.light,
        minText: 4.5,
      ),
      (
        name: 'dark',
        scheme: granaDarkColorScheme,
        tokens: GranaTokens.dark,
        minText: 4.5,
      ),
      (
        name: 'hcLight',
        scheme: granaHighContrastLightColorScheme,
        tokens: GranaTokens.highContrastLight,
        minText: 7.0,
      ),
      (
        name: 'hcDark',
        scheme: granaHighContrastDarkColorScheme,
        tokens: GranaTokens.highContrastDark,
        minText: 7.0,
      ),
    ]) {
      final s = entry.scheme;
      final t = entry.tokens;
      final min = entry.minText;

      expect(
        _contrastRatio(s.primary, s.surfaceContainerLow),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} tour indicator primary on surfaceContainerLow',
      );
      expect(
        _contrastRatio(s.onSurface, s.surfaceContainerHigh),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} speech bubble onSurface on surfaceContainerHigh',
      );
      expect(
        _contrastRatio(s.onSurface, s.surfaceContainerLowest),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} speech bubble onSurface on surfaceContainerLowest',
      );
      expect(
        _contrastRatio(s.onSurface, s.surfaceContainer),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} onSurface on surfaceContainer',
      );
      expect(
        _contrastRatio(s.onSurfaceVariant, s.surfaceContainer),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} onSurfaceVariant on surfaceContainer',
      );

      final isDark = s.brightness == Brightness.dark;
      final summaryBg = isDark ? s.surfaceContainer : s.surface;
      expect(
        _contrastRatio(t.mata, summaryBg),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} mata on shared summary background',
      );
      expect(
        _contrastRatio(s.primary, summaryBg),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} primary on shared summary background',
      );

      final badgeBg = t.highContrast
          ? s.surfaceContainer
          : Color.alphaBlend(
              t.mata.withValues(alpha: 0.16),
              s.surfaceContainerLow,
            );
      final badgeFg = t.highContrast
          ? t.mata
          : (isDark ? t.mata : GranaTokens.highContrastLight.mata);
      expect(
        _contrastRatio(badgeFg, badgeBg),
        greaterThanOrEqualTo(min),
        reason: '${entry.name} checklist done badge contrast',
      );
    }
  });

  testWidgets('renders migrated screens and guide widgets cleanly across all 4 themes', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final scenario in [
      (mode: ThemeMode.light, hc: false),
      (mode: ThemeMode.dark, hc: false),
      (mode: ThemeMode.light, hc: true),
      (mode: ThemeMode.dark, hc: true),
    ]) {
      final theme = scenario.mode == ThemeMode.dark
          ? granaDarkTheme(
              highContrast: scenario.hc,
              ambientGlowEnabled: false,
            )
          : granaLightTheme(
              highContrast: scenario.hc,
              ambientGlowEnabled: false,
            );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(
          themeMode: scenario.mode,
          highContrast: scenario.hc,
        ),
      );
      addTearDown(state.dispose);

      for (final widget in [
        const ServerAuthScreen(),
        const Scaffold(body: SpendingScreen()),
        const Scaffold(body: SettingsScreen()),
        const ReviewQueueScreen(),
        const Scaffold(body: AddLocalAccountSheet()),
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TocaFirstStepsChecklistCard(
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
      ]) {
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              key: ValueKey('${scenario.mode.name}-${scenario.hc}-${widget.runtimeType}'),
              theme: theme,
              home: widget,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      final txId = state.effectiveTransactions.first.id;
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(
                      onPressed: () => showTransactionDetailSheet(ctx, txId),
                      child: const Text('Detalhe'),
                    ),
                    FilledButton(
                      onPressed: () => showTocaPacocaTourDialog(
                        context: ctx,
                        onSelectTab: (_) {},
                        onFinishOrSkip: () async {},
                      ),
                      child: const Text('Tour'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Detalhe'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(ListView).first)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tour'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tour_step_indicator')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('captures real-font PNG evidence for issue 205', (tester) async {
    final configs = [
      (
        filename: '01_server_auth_light.png',
        mode: ThemeMode.light,
        hc: false,
        builder: (AppState _) => const ServerAuthScreen(),
      ),
      (
        filename: '02_spending_dark.png',
        mode: ThemeMode.dark,
        hc: false,
        builder: (AppState _) => const Scaffold(body: SpendingScreen()),
      ),
      (
        filename: '03_settings_hc_light.png',
        mode: ThemeMode.light,
        hc: true,
        builder: (AppState _) => const Scaffold(body: SettingsScreen()),
      ),
      (
        filename: '04_guide_checklist_done_light.png',
        mode: ThemeMode.light,
        hc: false,
        builder: (AppState _) => Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TocaFirstStepsChecklistCard(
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
      ),
    ];

    for (final cfg in configs) {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final theme = cfg.mode == ThemeMode.dark
          ? granaDarkTheme(highContrast: cfg.hc, ambientGlowEnabled: false)
          : granaLightTheme(highContrast: cfg.hc, ambientGlowEnabled: false);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(
          themeMode: cfg.mode,
          highContrast: cfg.hc,
        ),
      );
      addTearDown(state.dispose);

      final key = GlobalKey();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(412, 915),
                disableAnimations: true,
              ),
              child: RepaintBoundary(
                key: key,
                child: cfg.builder(state),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _captureEvidence(tester, key, cfg.filename);
    }
  });
}
