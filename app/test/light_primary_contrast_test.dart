import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ColorScheme WCAG contrast alignment (#178)', () {
    test('light primary tokens align with #A84C19 and meet WCAG AA >= 4.5:1', () {
      expect(granaLightColorScheme.primary, const Color(0xFFA84C19));
      expect(granaLightColorScheme.surfaceTint, const Color(0xFFA84C19));
      expect(granaDarkColorScheme.inversePrimary, const Color(0xFFA84C19));
      expect(GranaTokens.light.accentPillEnd, const Color(0xFFA84C19));
      expect(GranaTokens.dark.accentPillEnd, const Color(0xFFA84C19));

      expect(
        _contrastRatio(
          granaLightColorScheme.onPrimary,
          granaLightColorScheme.primary,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(Colors.white, GranaTokens.light.accentPillEnd),
        greaterThanOrEqualTo(4.5),
      );
      for (final bg in [
        granaLightColorScheme.surface,
        granaLightColorScheme.surfaceContainerLowest,
        granaLightColorScheme.surfaceContainerLow,
        granaLightColorScheme.surfaceContainer,
        granaLightColorScheme.surfaceContainerHigh,
      ]) {
        expect(
          _contrastRatio(granaLightColorScheme.primary, bg),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    test('light, dark, and high-contrast ColorSchemes pass contrast thresholds', () {
      for (final entry in [
        (name: 'light', scheme: granaLightColorScheme, minText: 4.5),
        (name: 'dark', scheme: granaDarkColorScheme, minText: 4.5),
        (
          name: 'hcLight',
          scheme: granaHighContrastLightColorScheme,
          minText: 7.0,
        ),
        (
          name: 'hcDark',
          scheme: granaHighContrastDarkColorScheme,
          minText: 7.0,
        ),
      ]) {
        final s = entry.scheme;
        final min = entry.minText;
        expect(
          _contrastRatio(s.onPrimary, s.primary),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onPrimary/primary',
        );
        expect(
          _contrastRatio(s.onPrimaryContainer, s.primaryContainer),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onPrimaryContainer/primaryContainer',
        );
        expect(
          _contrastRatio(s.onSecondary, s.secondary),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onSecondary/secondary',
        );
        expect(
          _contrastRatio(s.onTertiary, s.tertiary),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onTertiary/tertiary',
        );
        expect(
          _contrastRatio(s.onError, s.error),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onError/error',
        );
        expect(
          _contrastRatio(s.onSurface, s.surface),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onSurface/surface',
        );
        expect(
          _contrastRatio(s.onSurface, s.surfaceContainerLow),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onSurface/surfaceContainerLow',
        );
        expect(
          _contrastRatio(s.onSurfaceVariant, s.surfaceContainerLow),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} onSurfaceVariant/surfaceContainerLow',
        );
        expect(
          _contrastRatio(s.primary, s.surface),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} primary/surface',
        );
        expect(
          _contrastRatio(s.primary, s.surfaceContainerLow),
          greaterThanOrEqualTo(min),
          reason: '${entry.name} primary/surfaceContainerLow',
        );
        expect(
          _contrastRatio(s.inversePrimary, s.inverseSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.name} inversePrimary/inverseSurface',
        );
      }
    });

    testWidgets(
      'renders light and dark primary controls cleanly and captures evidence PNGs',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(420, 560);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final variant in [
          (name: 'light', theme: granaLightTheme(ambientGlowEnabled: false)),
          (name: 'dark', theme: granaDarkTheme(ambientGlowEnabled: false)),
        ]) {
          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundaryKey,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: variant.theme,
                home: Scaffold(
                  body: Builder(
                    builder: (context) {
                      final scheme = Theme.of(context).colorScheme;
                      final tokens = GranaTokens.of(context);
                      return Padding(
                        padding: const EdgeInsets.all(GranaSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(GranaSpacing.lg),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Contraste Primary (${variant.name})',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: GranaSpacing.sm),
                                    Text(
                                      'Link e destaque em primary (#A84C19 claro)',
                                      style: TextStyle(
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: GranaSpacing.md),
                                    Wrap(
                                      spacing: GranaSpacing.sm,
                                      runSpacing: GranaSpacing.sm,
                                      children: [
                                        FilledButton(
                                          onPressed: () {},
                                          child: const Text('Ação principal'),
                                        ),
                                        OutlinedButton(
                                          onPressed: () {},
                                          child: const Text('Secundária'),
                                        ),
                                        TextButton(
                                          onPressed: () {},
                                          child: const Text('Ver detalhes'),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: GranaSpacing.md),
                                    Container(
                                      decoration: BoxDecoration(
                                        color: tokens.accentPillEnd,
                                        borderRadius: BorderRadius.circular(
                                          GranaRadius.pill,
                                        ),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      child: Text(
                                        'Pílula AA (5,66:1)',
                                        style: TextStyle(
                                          color: granaOnAccentColor(context),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _captureEvidence(
            tester,
            boundaryKey,
            'primary_${variant.name}.png',
          );
        }
      },
    );
  });
}
