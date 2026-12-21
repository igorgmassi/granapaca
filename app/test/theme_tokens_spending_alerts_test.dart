import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/screens/spending_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/theme/grana_widgets.dart';
import 'package:granapaca/widgets/toca_icons.dart';

const ColorScheme _hcLightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF9E2F00),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFFFE2D1),
  onPrimaryContainer: Color(0xFF380E00),
  secondary: Color(0xFF2C2C34),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFE2E2EA),
  onSecondaryContainer: Color(0xFF000000),
  tertiary: Color(0xFF4324B8),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFE5DEFF),
  onTertiaryContainer: Color(0xFF160552),
  error: Color(0xFF9E140E),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFFDAD6),
  onErrorContainer: Color(0xFF3D0301),
  surface: Color(0xFFFFFFFF),
  onSurface: Color(0xFF000000),
  onSurfaceVariant: Color(0xFF26262E),
  surfaceDim: Color(0xFFE8E8EE),
  surfaceBright: Color(0xFFFFFFFF),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFFFFFFF),
  surfaceContainer: Color(0xFFF2F2F5),
  surfaceContainerHigh: Color(0xFFE4E4EA),
  surfaceContainerHighest: Color(0xFFD4D4DC),
  outline: Color(0xFF2E2E38),
  outlineVariant: Color(0xFF4A4A57),
  inverseSurface: Color(0xFF000000),
  onInverseSurface: Color(0xFFFFFFFF),
  inversePrimary: Color(0xFFFF9F6E),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  surfaceTint: Color(0xFF9E2F00),
);

const ColorScheme _hcDarkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFFF9B66),
  onPrimary: Color(0xFF000000),
  primaryContainer: Color(0xFF4D1D06),
  onPrimaryContainer: Color(0xFFFFE6D6),
  secondary: Color(0xFFD8D8E4),
  onSecondary: Color(0xFF000000),
  secondaryContainer: Color(0xFF262630),
  onSecondaryContainer: Color(0xFFFFFFFF),
  tertiary: Color(0xFFC8B5FF),
  onTertiary: Color(0xFF000000),
  tertiaryContainer: Color(0xFF382375),
  onTertiaryContainer: Color(0xFFF4F0FF),
  error: Color(0xFFFF8A7A),
  onError: Color(0xFF000000),
  errorContainer: Color(0xFF5C1108),
  onErrorContainer: Color(0xFFFFE4E0),
  surface: Color(0xFF000000),
  onSurface: Color(0xFFFFFFFF),
  onSurfaceVariant: Color(0xFFE4E4EC),
  surfaceDim: Color(0xFF000000),
  surfaceBright: Color(0xFF2A2A32),
  surfaceContainerLowest: Color(0xFF000000),
  surfaceContainerLow: Color(0xFF0D0D10),
  surfaceContainer: Color(0xFF141418),
  surfaceContainerHigh: Color(0xFF1C1C22),
  surfaceContainerHighest: Color(0xFF26262E),
  outline: Color(0xFFB8B8C6),
  outlineVariant: Color(0xFF8C8C9C),
  inverseSurface: Color(0xFFFFFFFF),
  onInverseSurface: Color(0xFF000000),
  inversePrimary: Color(0xFF9E2F00),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  surfaceTint: Color(0xFFFF9B66),
);

ThemeData _buildHcLightTheme() => granaLightTheme(ambientGlowEnabled: false)
    .copyWith(
      colorScheme: _hcLightScheme,
      scaffoldBackgroundColor: _hcLightScheme.surface,
      extensions: [
        GranaTokens.light.copyWith(
          accentPillStart: const Color(0xFFB53800),
          accentPillEnd: const Color(0xFF8F2A00),
          ambientGlowEnabled: false,
        ),
      ],
    );

ThemeData _buildHcDarkTheme() => granaDarkTheme(ambientGlowEnabled: false)
    .copyWith(
      colorScheme: _hcDarkScheme,
      scaffoldBackgroundColor: _hcDarkScheme.surface,
      extensions: [
        GranaTokens.dark.copyWith(
          accentPillStart: const Color(0xFFC44008),
          accentPillEnd: const Color(0xFF9E2F00),
          ambientGlowEnabled: false,
        ),
      ],
    );

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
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

  final themeVariants = [
    (name: 'high-contrast light', theme: _buildHcLightTheme()),
    (name: 'high-contrast dark', theme: _buildHcDarkTheme()),
    (
      name: 'default light',
      theme: granaLightTheme(ambientGlowEnabled: false),
    ),
    (
      name: 'default dark',
      theme: granaDarkTheme(ambientGlowEnabled: false),
    ),
  ];

  for (final variant in themeVariants) {
    testWidgets(
      'DemoBanner, SpendingScreen cutout, and AlertsScreen surfaces use theme tokens in ${variant.name}',
      (tester) async {
        final theme = variant.theme;
        final scheme = theme.colorScheme;
        final tokens = theme.extension<GranaTokens>()!;
        final isDark = scheme.brightness == Brightness.dark;

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: DemoBanner(onExploreGuide: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bannerContainer = tester.widget<Container>(
          find.descendant(
            of: find.byType(DemoBanner),
            matching: find.byType(Container),
          ).first,
        );
        final bannerDecoration = bannerContainer.decoration! as BoxDecoration;
        expect(bannerDecoration.color, scheme.surfaceContainer);
        expect(
          (bannerDecoration.border! as Border).top.color,
          scheme.outlineVariant,
        );

        final bannerText = tester.widget<Text>(
          find.text('Modo demonstração: todos os dados são fictícios.'),
        );
        expect(bannerText.style?.color, scheme.onSurface);
        expect(
          _contrastRatio(scheme.onSurface, scheme.surfaceContainer),
          greaterThanOrEqualTo(7.0),
        );

        final guideButton = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Primeiro acesso'),
        );
        expect(
          guideButton.style?.backgroundColor?.resolve({}),
          scheme.primaryContainer,
        );
        expect(
          guideButton.style?.foregroundColor?.resolve({}),
          scheme.onPrimaryContainer,
        );
        expect(
          _contrastRatio(scheme.onPrimaryContainer, scheme.primaryContainer),
          greaterThanOrEqualTo(7.0),
        );

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          ),
        );
        tester.view.physicalSize = const Size(800, 900);
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: theme,
              home: const Scaffold(body: SpendingScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        TocaIcon findAnalyticsIcon() => tester.widget<TocaIcon>(
          find.byWidgetPredicate(
            (w) => w is TocaIcon && w.kind == TocaIconKind.analytics,
          ),
        );

        expect(findAnalyticsIcon().cutoutColor, tokens.accentPillEnd);

        await tester.tap(find.text('Planejamento'));
        await tester.pumpAndSettle();
        expect(findAnalyticsIcon().cutoutColor, scheme.surfaceContainerLow);

        tester.view.physicalSize = const Size(390, 2200);
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: theme,
              home: const AlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final expectedUnreadBg = Color.alphaBlend(
          scheme.primaryContainer.withValues(alpha: isDark ? 0.45 : 0.42),
          scheme.surfaceContainerLow,
        );
        final firstUnread = state.alerts.firstWhere((a) => !a.isRead);
        final unreadMaterial = tester.widget<Material>(
          find.ancestor(
            of: find.byKey(Key('alert_tile_${firstUnread.id}')),
            matching: find.byType(Material),
          ).first,
        );
        expect(unreadMaterial.color, expectedUnreadBg);
        expect(
          _contrastRatio(scheme.onSurface, expectedUnreadBg),
          greaterThanOrEqualTo(7.0),
        );

        final rulesContainer = tester.widget<Container>(
          find.ancestor(
            of: find.byIcon(Icons.notifications_active_outlined).first,
            matching: find.byType(Container),
          ).at(1),
        );
        expect(
          (rulesContainer.decoration! as BoxDecoration).color,
          scheme.surfaceContainerLow,
        );

        await tester.tap(find.byKey(const Key('alerts_mark_all_read')));
        await tester.pumpAndSettle();

        final readMaterial = tester.widget<Material>(
          find.ancestor(
            of: find.byKey(Key('alert_tile_${firstUnread.id}')),
            matching: find.byType(Material),
          ).first,
        );
        expect(readMaterial.color, scheme.surfaceContainerLow);

        await tester.tap(find.textContaining('Não lidos'));
        await tester.pumpAndSettle();

        final emptyContainer = tester.widget<Container>(
          find.ancestor(
            of: find.text('Nenhum aviso não lido'),
            matching: find.byType(Container),
          ).first,
        );
        expect(
          (emptyContainer.decoration! as BoxDecoration).color,
          scheme.surfaceContainerLow,
        );
      },
    );
  }

  testWidgets('capture real-font evidence PNGs for issue 120', (tester) async {
    final configs = [
      (
        filename: '01_alerts_banner_hc_light.png',
        theme: _buildHcLightTheme(),
        isSpending: false,
      ),
      (
        filename: '02_alerts_banner_hc_dark.png',
        theme: _buildHcDarkTheme(),
        isSpending: false,
      ),
      (
        filename: '03_spending_banner_hc_light.png',
        theme: _buildHcLightTheme(),
        isSpending: true,
      ),
      (
        filename: '04_spending_banner_hc_dark.png',
        theme: _buildHcDarkTheme(),
        isSpending: true,
      ),
    ];

    for (final cfg in configs) {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(
          themeMode: cfg.theme.brightness == Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light,
        ),
      );

      final key = GlobalKey();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: cfg.theme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: RepaintBoundary(
                key: key,
                child: Scaffold(
                  body: Column(
                    children: [
                      SafeArea(
                        bottom: false,
                        child: DemoBanner(onExploreGuide: () {}),
                      ),
                      Expanded(
                        child: cfg.isSpending
                            ? const SpendingScreen()
                            : const AlertsScreen(),
                      ),
                    ],
                  ),
                ),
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
