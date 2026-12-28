import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/screens/bank_detail_screen.dart';
import 'package:granapaca/screens/rules_screen.dart';
import 'package:granapaca/screens/tags_management_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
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

  await tester.pump();
  await tester.runAsync(() async {
    final dir = Directory(evidenceDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytesSync(byteData!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rules, bank_detail and tags_management screens have zero Color(0x...) literals', () {
    final pattern = RegExp(r'Color\(0x[0-9A-Fa-f]+\)');
    for (final path in const [
      'lib/screens/rules_screen.dart',
      'lib/screens/bank_detail_screen.dart',
      'lib/screens/tags_management_screen.dart',
    ]) {
      final source = File(path).readAsStringSync();
      final matches = pattern.allMatches(source).toList();
      expect(matches, isEmpty, reason: 'Unexpected hex literal in $path');
    }
  });

  test('migrated semantic tokens preserve WCAG AA/AAA contrast across all themes', () {
    final variants = [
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
    ];

    for (final v in variants) {
      final isDark = v.scheme.brightness == Brightness.dark;
      final btnBg = v.tokens.highContrast || isDark
          ? v.scheme.primary
          : v.tokens.essencial;
      final btnFg = v.tokens.highContrast || isDark
          ? v.scheme.onPrimary
          : Colors.white;
      expect(
        _contrastRatio(btnFg, btnBg),
        greaterThanOrEqualTo(v.minText),
        reason: 'Primary button contrast failed in ${v.name}',
      );

      final applyFg = isDark ? v.scheme.onPrimary : Colors.white;
      expect(
        _contrastRatio(applyFg, v.tokens.mata),
        greaterThanOrEqualTo(v.minText),
        reason: 'Apply button contrast failed in ${v.name}',
      );

      expect(
        _contrastRatio(v.scheme.onPrimaryContainer, v.scheme.primaryContainer),
        greaterThanOrEqualTo(v.minText),
        reason: 'Selected chip/open bill badge contrast failed in ${v.name}',
      );
      expect(
        _contrastRatio(v.scheme.onSurface, v.scheme.surfaceContainerHighest),
        greaterThanOrEqualTo(v.minText),
        reason: 'Closed bill/local notice contrast failed in ${v.name}',
      );

      final syncBadgeBg = Color.alphaBlend(
        v.tokens.mata.withValues(alpha: 0.14),
        v.scheme.surfaceContainerLow,
      );
      final syncBadgeFg = isDark
          ? v.tokens.mata
          : Color.lerp(v.tokens.mata, v.scheme.onSurface, 0.25)!;
      expect(
        _contrastRatio(syncBadgeFg, syncBadgeBg),
        greaterThanOrEqualTo(v.minText),
        reason: 'Sync badge contrast failed in ${v.name}',
      );

      final retryBg = Color.alphaBlend(
        v.tokens.milho.withValues(alpha: 0.18),
        v.scheme.surface,
      );
      final retryFg = isDark ? v.tokens.milho : v.scheme.onPrimaryContainer;
      expect(
        _contrastRatio(retryFg, retryBg),
        greaterThanOrEqualTo(v.minText),
        reason: 'Retry banner contrast failed in ${v.name}',
      );

      final actionFg = isDark
          ? v.scheme.onPrimaryContainer
          : (v.tokens.highContrast ? v.scheme.primary : v.tokens.essencial);
      expect(
        _contrastRatio(actionFg, v.scheme.surfaceContainerLow),
        greaterThanOrEqualTo(v.minText),
        reason: 'Action foreground contrast failed in ${v.name}',
      );

      final snackBg = v.tokens.highContrast
          ? v.scheme.inverseSurface
          : (isDark ? const Color(0xFF222228) : const Color(0xFF141417));
      final snackActionFg = isDark && !v.tokens.highContrast
          ? v.scheme.onPrimaryContainer
          : v.scheme.inversePrimary;
      expect(
        _contrastRatio(snackActionFg, snackBg),
        greaterThanOrEqualTo(v.minText),
        reason: 'SnackBar action contrast failed in ${v.name}',
      );

      final disabledBg = v.tokens.highContrast
          ? v.scheme.surfaceContainerHighest
          : Color.alphaBlend(
              (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
              v.scheme.surface,
            );
      expect(
        _contrastRatio(v.scheme.onSurface, disabledBg),
        greaterThanOrEqualTo(v.minText),
        reason: 'Disabled spinner contrast failed in ${v.name}',
      );
    }
  });

  testWidgets('renders RulesScreen, BankDetailScreen and TagsManagementScreen across all 4 theme variants', (tester) async {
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

      for (final screen in const [
        RulesScreen(),
        BankDetailScreen(),
        TagsManagementScreen(),
      ]) {
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: theme,
              home: screen,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('capture real-font evidence PNGs for issue 185', (tester) async {
    final configs = [
      (
        filename: '01_rules_light.png',
        mode: ThemeMode.light,
        hc: false,
        screen: const RulesScreen(),
      ),
      (
        filename: '02_rules_hc_dark.png',
        mode: ThemeMode.dark,
        hc: true,
        screen: const RulesScreen(),
      ),
      (
        filename: '03_bank_detail_hc_light.png',
        mode: ThemeMode.light,
        hc: true,
        screen: const BankDetailScreen(),
      ),
      (
        filename: '04_tags_management_dark.png',
        mode: ThemeMode.dark,
        hc: false,
        screen: const TagsManagementScreen(),
      ),
    ];

    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final cfg in configs) {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);

      final theme = cfg.mode == ThemeMode.dark
          ? granaDarkTheme(highContrast: cfg.hc, ambientGlowEnabled: false)
          : granaLightTheme(highContrast: cfg.hc, ambientGlowEnabled: false);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(
          themeMode: cfg.mode,
          highContrast: cfg.hc,
        ),
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(412, 915),
                disableAnimations: true,
              ),
              child: RepaintBoundary(
                key: key,
                child: cfg.screen,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final ctx = key.currentContext;
        if (ctx != null) {
          for (final asset in const [
            'assets/clay/pacoca_cozy.png',
            'assets/clay/pacoca_clay.png',
          ]) {
            await precacheImage(AssetImage(asset), ctx);
          }
        }
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _captureEvidence(tester, key, cfg.filename);
    }
  });
}
