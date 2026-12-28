import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/taxonomy.dart';
import '../state/preferences_store.dart'
    show normalizeTextScaleFactor, supportedTextScaleFactors;
import '../widgets/toca_icons.dart';

/// Spacing constants for the GranaPaCá design system ("Toca Editorial").
abstract final class GranaSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double alvoDeToque = 48;
  static const double maxContentWidth = 1200;
}

/// Corner radius constants.
abstract final class GranaRadius {
  static const double chip = 12;
  static const double field = 12;
  static const double card = 20;
  static const double bento = 24;
  static const double sheet = 28;
  static const double dock = 30;
  static const double pill = 999;
}

/// Motion helper aligned with `docs/design/tokens/tokens.json` that respects
/// system reduced-motion preferences.
abstract final class GranaMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration micro = Duration(milliseconds: 200);
  static const Duration microLong = Duration(milliseconds: 250);
  static const Duration standard = Duration(milliseconds: 300);
  static const Duration transitionLong = Duration(milliseconds: 400);
  static const Duration spring = Duration(milliseconds: 420);
  static const Duration lookTrack = Duration(milliseconds: 120);
  static const Duration coverEyes = Duration(milliseconds: 220);
  static const Duration peek = Duration(milliseconds: 180);
  static const Duration calmError = Duration(milliseconds: 320);
  static const Duration celebrate = Duration(milliseconds: 520);

  /// Flagship expo-out curve with energetic takeoff and silky deceleration.
  static const Curve silkyOut = Cubic(0.16, 1.0, 0.30, 1.0);

  /// Subtle organic spring settle with gentle overshoot for pills & orbs.
  static const Curve springSettle = Cubic(0.20, 1.08, 0.32, 1.0);

  static Duration duration(BuildContext context, [Duration normal = standard]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;
}

/// Editorial tracked uppercase section eyebrow style used in Bento headers.
TextStyle granaSectionEyebrowStyle(
  ColorScheme scheme, {
  Color? color,
  String? fontFamily,
}) => TextStyle(
  fontFamily: fontFamily ?? granaUiFontFamily,
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.15,
  height: 16 / 11,
  color: color ?? scheme.onSurfaceVariant,
);

/// Standard Obsidian & Flame pill decoration used consistently across month
/// selectors, filter chips, and category/essentiality pickers in both Light
/// and Dark modes.
BoxDecoration granaFlamePillDecoration(
  BuildContext context, {
  required bool selected,
}) {
  final scheme = Theme.of(context).colorScheme;
  final tokens = GranaTokens.of(context);
  final isDark = scheme.brightness == Brightness.dark;
  if (tokens.highContrast) {
    return BoxDecoration(
      color: selected ? null : scheme.surfaceContainerLow,
      gradient: selected
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [tokens.accentPillStart, tokens.accentPillEnd],
            )
          : null,
      borderRadius: BorderRadius.circular(GranaRadius.pill),
      border: Border.all(
        color: selected
            ? (isDark ? scheme.primary : scheme.onSurface)
            : scheme.outline,
        width: selected ? 2.0 : 1.5,
      ),
    );
  }
  return BoxDecoration(
    color: selected
        ? null
        : (isDark ? Colors.white.withValues(alpha: 0.055) : Colors.white),
    gradient: selected
        ? LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.accentPillStart, tokens.accentPillEnd],
          )
        : null,
    borderRadius: BorderRadius.circular(GranaRadius.pill),
    border: selected
        ? Border.all(color: Colors.white.withValues(alpha: 0.22), width: 0.8)
        : Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.095)
                : Colors.black.withValues(alpha: 0.065),
            width: 0.9,
          ),
    boxShadow: selected
        ? [
            BoxShadow(
              color: tokens.accentGlow.withValues(alpha: isDark ? 0.34 : 0.26),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ]
        : null,
  );
}

/// Foreground color for text/icons rendered on Flame pill gradients
/// ([GranaTokens.accentPillStart]..[GranaTokens.accentPillEnd]).
Color granaOnAccentColor(BuildContext context) => Colors.white;

/// Subtle Obsidian / Alabaster hairline border matching [TocaLuxurySurface]
/// and [ThemeData.cardTheme], automatically reinforced in high contrast.
BorderSide granaLuxuryBorderSide(ColorScheme scheme, {double width = 0.9}) {
  final isHighContrast =
      scheme.outline == granaHighContrastLightColorScheme.outline ||
      scheme.outline == granaHighContrastDarkColorScheme.outline;
  if (isHighContrast) {
    return BorderSide(
      color: scheme.outline,
      width: width < 1.5 ? 1.5 : width,
    );
  }
  final isDark = scheme.brightness == Brightness.dark;
  return BorderSide(
    color: isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.045),
    width: width,
  );
}

/// Brand display font family (headings, brand mark & Paçoca voice).
const String granaBrandFontFamily = 'Outfit';

/// UI & tabular numeric font family.
const String granaUiFontFamily = 'Nunito Sans';

TextStyle _granaTextStyle(
  String family,
  double size,
  double lineHeight,
  FontWeight weight,
) => TextStyle(
  fontFamily: family,
  fontSize: size,
  height: lineHeight / size,
  fontWeight: weight,
);

final TextTheme _granaBaseTextTheme = TextTheme(
  displayMedium: _granaTextStyle(granaBrandFontFamily, 36, 44, FontWeight.w700),
  displaySmall: _granaTextStyle(granaBrandFontFamily, 30, 38, FontWeight.w700),
  headlineLarge: _granaTextStyle(granaBrandFontFamily, 26, 34, FontWeight.w700),
  headlineMedium: _granaTextStyle(
    granaBrandFontFamily,
    22,
    30,
    FontWeight.w700,
  ),
  headlineSmall: _granaTextStyle(granaBrandFontFamily, 18, 26, FontWeight.w600),
  titleLarge: _granaTextStyle(granaUiFontFamily, 20, 28, FontWeight.w600),
  titleMedium: _granaTextStyle(granaUiFontFamily, 16, 24, FontWeight.w600),
  titleSmall: _granaTextStyle(granaUiFontFamily, 14, 20, FontWeight.w600),
  bodyLarge: _granaTextStyle(granaUiFontFamily, 16, 24, FontWeight.w400),
  bodyMedium: _granaTextStyle(granaUiFontFamily, 14, 20, FontWeight.w400),
  bodySmall: _granaTextStyle(granaUiFontFamily, 12, 16, FontWeight.w400),
  labelLarge: _granaTextStyle(granaUiFontFamily, 14, 20, FontWeight.w600),
  labelMedium: _granaTextStyle(granaUiFontFamily, 12, 16, FontWeight.w600),
  labelSmall: _granaTextStyle(granaUiFontFamily, 11, 16, FontWeight.w600),
);

/// Verified "Obsidian & Flame" light ColorScheme (WCAG AA contrast pairs).
const ColorScheme granaLightColorScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFFE84E10),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFFFE6D8),
  onPrimaryContainer: Color(0xFF4A1500),
  secondary: Color(0xFF5C5C66),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFEEEEF2),
  onSecondaryContainer: Color(0xFF18181B),
  tertiary: Color(0xFF6D4AFF),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFECE6FF),
  onTertiaryContainer: Color(0xFF241066),
  error: Color(0xFFD93025),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFFE2DF),
  onErrorContainer: Color(0xFF5C0B06),
  surface: Color(0xFFF6F6F8),
  onSurface: Color(0xFF111114),
  onSurfaceVariant: Color(0xFF686873),
  surfaceDim: Color(0xFFEAEAEF),
  surfaceBright: Color(0xFFFFFFFF),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  surfaceContainerLow: Color(0xFFFFFFFF),
  surfaceContainer: Color(0xFFEFEFF3),
  surfaceContainerHigh: Color(0xFFE7E7EC),
  surfaceContainerHighest: Color(0xFFDFDFE6),
  outline: Color(0xFF8A8A96),
  outlineVariant: Color(0xFFE6E6EC),
  inverseSurface: Color(0xFF141417),
  onInverseSurface: Color(0xFFFAFAFA),
  inversePrimary: Color(0xFFFF6B2B),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  surfaceTint: Color(0xFFE84E10),
);

/// Verified "Obsidian & Flame" dark ColorScheme (WCAG AA contrast pairs).
const ColorScheme granaDarkColorScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFFF6B2B),
  onPrimary: Color(0xFF0B0705),
  primaryContainer: Color(0xFF3B1A0B),
  onPrimaryContainer: Color(0xFFFFD6BE),
  secondary: Color(0xFFB8B8C2),
  onSecondary: Color(0xFF1C1C21),
  secondaryContainer: Color(0xFF232329),
  onSecondaryContainer: Color(0xFFF0F0F5),
  tertiary: Color(0xFFA78BFA),
  onTertiary: Color(0xFF1E1047),
  tertiaryContainer: Color(0xFF342466),
  onTertiaryContainer: Color(0xFFEDE9FE),
  error: Color(0xFFFF6B57),
  onError: Color(0xFF380904),
  errorContainer: Color(0xFF5C160D),
  onErrorContainer: Color(0xFFFFD8D1),
  surface: Color(0xFF09090B),
  onSurface: Color(0xFFFAFAFA),
  onSurfaceVariant: Color(0xFF9E9EA8),
  surfaceDim: Color(0xFF09090B),
  surfaceBright: Color(0xFF2A2A30),
  surfaceContainerLowest: Color(0xFF050506),
  surfaceContainerLow: Color(0xFF141417),
  surfaceContainer: Color(0xFF1B1B1F),
  surfaceContainerHigh: Color(0xFF222227),
  surfaceContainerHighest: Color(0xFF2A2A30),
  outline: Color(0xFF71717A),
  outlineVariant: Color(0xFF26262C),
  inverseSurface: Color(0xFFFAFAFA),
  onInverseSurface: Color(0xFF111114),
  inversePrimary: Color(0xFFE84E10),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  surfaceTint: Color(0xFFFF6B2B),
);

/// High-contrast light ColorScheme (WCAG AAA text & reinforced borders).
const ColorScheme granaHighContrastLightColorScheme = ColorScheme(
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

/// High-contrast dark ColorScheme (WCAG AAA text & reinforced borders).
const ColorScheme granaHighContrastDarkColorScheme = ColorScheme(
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

/// Semantic tokens and tabular monetary styles for GranaPaCá ("Toca Editorial").
@immutable
class GranaTokens extends ThemeExtension<GranaTokens> {
  const GranaTokens({
    required this.mata,
    this.outflow = const Color(0xFFDC2626),
    required this.milho,
    required this.sobreMilho,
    required this.rio,
    required this.essencial,
    required this.importante,
    required this.flexivel,
    required this.uncategorizedColor,
    required this.categoryColors,
    required this.heatmapScale,
    required this.valorDestaque,
    required this.valorGrande,
    required this.valorLinha,
    required this.falaPacoca,
    required this.monospaceStyle,
    this.brandFontFamily = granaBrandFontFamily,
    this.uiFontFamily = granaUiFontFamily,
    this.accentPillStart = const Color(0xFFFF7C38),
    this.accentPillEnd = const Color(0xFFE84E10),
    this.accentGlow = const Color(0xFFFF5A1F),
    this.heroGradientDark = const [
      Color(0xFFFF7830),
      Color(0xFFD6450F),
      Color(0xFF471608),
    ],
    this.heroGradientLight = const [
      Color(0xFFFF823A),
      Color(0xFFF25216),
      Color(0xFFCC3206),
    ],
    this.ambientPrimary = const Color(0xFFE85C1B),
    this.ambientMid = const Color(0xFF99340B),
    this.ambientDeep = const Color(0xFF331105),
    this.ambientRim = const Color(0xFFFF8838),
    this.ambientGlowEnabled = true,
    this.highContrast = false,
  });

  final Color mata;

  /// Semantic red for money outflows (expenses & negative ledger amounts),
  /// paired with [mata] green for inflows while staying distinct from Flame Orange.
  final Color outflow;
  final Color milho;
  final Color sobreMilho;
  final Color rio;
  final Color essencial;
  final Color importante;
  final Color flexivel;
  final Color uncategorizedColor;
  final Map<SpendingCategory, Color> categoryColors;

  /// Sequential 5-shade Caramelo scale for the spending calendar heatmap
  /// (intensity 1..5; intensity 0 uses transparent fill + outlineVariant border).
  final List<Color> heatmapScale;
  final TextStyle valorDestaque;
  final TextStyle valorGrande;
  final TextStyle valorLinha;
  final TextStyle falaPacoca;
  final TextStyle monospaceStyle;
  final String brandFontFamily;
  final String uiFontFamily;
  final Color accentPillStart;
  final Color accentPillEnd;
  final Color accentGlow;
  final List<Color> heroGradientDark;
  final List<Color> heroGradientLight;
  final Color ambientPrimary;
  final Color ambientMid;
  final Color ambientDeep;
  final Color ambientRim;
  final bool ambientGlowEnabled;
  final bool highContrast;

  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  /// Earth-tone palette used for local institutions and wallet badges.
  static const List<int> bankPalette = [
    0xFFA0521A,
    0xFF2E5C4E,
    0xFF3E4E7C,
    0xFF7A4B63,
    0xFF8C6239,
    0xFF3B6E8C,
  ];

  /// Default warm brown badge color for the physical-cash wallet bank.
  static const int cashBankColor = 0xFF7A5A43;

  static const GranaTokens light = GranaTokens(
    mata: Color(0xFF12805C),
    outflow: Color(0xFFDC2626),
    milho: Color(0xFFF59E0B),
    sobreMilho: Color(0xFF111114),
    rio: Color(0xFF2563EB),
    essencial: Color(0xFFC23D0A),
    importante: Color(0xFFE85D1A),
    flexivel: Color(0xFFFF8F4C),
    uncategorizedColor: Color(0xFF7D6E63),
    categoryColors: {
      SpendingCategory.housing: Color(0xFFE84E10),
      SpendingCategory.transport: Color(0xFF2563EB),
      SpendingCategory.food: Color(0xFFD97706),
      SpendingCategory.health: Color(0xFF12805C),
      SpendingCategory.shopping: Color(0xFFFF6B2B),
      SpendingCategory.education: Color(0xFF7C3AED),
      SpendingCategory.leisure: Color(0xFFE11D48),
      SpendingCategory.services: Color(0xFF0891B2),
      SpendingCategory.other: Color(0xFF71717A),
    },
    heatmapScale: [
      Color(0xFFFFD8C2),
      Color(0xFFFFAB7B),
      Color(0xFFFF7D3B),
      Color(0xFFE84E10),
      Color(0xFFB03406),
    ],
    valorDestaque: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 38,
      fontWeight: FontWeight.w700,
      height: 46 / 38,
      color: Color(0xFF111114),
      fontFeatures: tabularFeatures,
    ),
    valorGrande: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 24,
      fontWeight: FontWeight.w600,
      height: 32 / 24,
      color: Color(0xFF111114),
      fontFeatures: tabularFeatures,
    ),
    valorLinha: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 24 / 16,
      color: Color(0xFF111114),
      fontFeatures: tabularFeatures,
    ),
    falaPacoca: TextStyle(
      fontFamily: granaBrandFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 24 / 16,
      color: Color(0xFF111114),
    ),
    monospaceStyle: TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      height: 16 / 12,
      color: Color(0xFF231C16),
    ),
  );

  static const GranaTokens dark = GranaTokens(
    mata: Color(0xFF34D399),
    outflow: Color(0xFFF87171),
    milho: Color(0xFFFBBF24),
    sobreMilho: Color(0xFF111114),
    rio: Color(0xFF60A5FA),
    essencial: Color(0xFFFFD6BE),
    importante: Color(0xFFFF9254),
    flexivel: Color(0xFFFF6B2B),
    uncategorizedColor: Color(0xFFB5A89C),
    categoryColors: {
      SpendingCategory.housing: Color(0xFFFF6B2B),
      SpendingCategory.transport: Color(0xFF60A5FA),
      SpendingCategory.food: Color(0xFFFBBF24),
      SpendingCategory.health: Color(0xFF34D399),
      SpendingCategory.shopping: Color(0xFFFF8F4C),
      SpendingCategory.education: Color(0xFFA78BFA),
      SpendingCategory.leisure: Color(0xFFFB7185),
      SpendingCategory.services: Color(0xFF22D3EE),
      SpendingCategory.other: Color(0xFF9E9EA8),
    },
    heatmapScale: [
      Color(0xFF3D1B0C),
      Color(0xFF6E2D10),
      Color(0xFFA84014),
      Color(0xFFE2561C),
      Color(0xFFFF7A38),
    ],
    valorDestaque: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 38,
      fontWeight: FontWeight.w700,
      height: 46 / 38,
      color: Color(0xFFFAFAFA),
      fontFeatures: tabularFeatures,
    ),
    valorGrande: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 24,
      fontWeight: FontWeight.w600,
      height: 32 / 24,
      color: Color(0xFFFAFAFA),
      fontFeatures: tabularFeatures,
    ),
    valorLinha: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 24 / 16,
      color: Color(0xFFFAFAFA),
      fontFeatures: tabularFeatures,
    ),
    falaPacoca: TextStyle(
      fontFamily: granaBrandFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 24 / 16,
      color: Color(0xFFFAFAFA),
    ),
    monospaceStyle: TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      height: 16 / 12,
      color: Color(0xFFF5F1EC),
    ),
  );

  static const GranaTokens highContrastLight = GranaTokens(
    mata: Color(0xFF0B5D3E),
    outflow: Color(0xFF9E140E),
    milho: Color(0xFFF5C542),
    sobreMilho: Color(0xFF000000),
    rio: Color(0xFF1543A8),
    essencial: Color(0xFF7D2300),
    importante: Color(0xFF9E2F00),
    flexivel: Color(0xFF733700),
    uncategorizedColor: Color(0xFF26262E),
    categoryColors: {
      SpendingCategory.housing: Color(0xFF8F2B00),
      SpendingCategory.transport: Color(0xFF1342A6),
      SpendingCategory.food: Color(0xFF7A4500),
      SpendingCategory.health: Color(0xFF0B5D3E),
      SpendingCategory.shopping: Color(0xFF9E2F00),
      SpendingCategory.education: Color(0xFF4C1D95),
      SpendingCategory.leisure: Color(0xFF9B1037),
      SpendingCategory.services: Color(0xFF075E73),
      SpendingCategory.other: Color(0xFF3F3F48),
    },
    heatmapScale: [
      Color(0xFFF5B895),
      Color(0xFFE6834D),
      Color(0xFFC2460E),
      Color(0xFF9E2F00),
      Color(0xFF6B1E00),
    ],
    valorDestaque: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 38,
      fontWeight: FontWeight.w700,
      height: 46 / 38,
      color: Color(0xFF000000),
      fontFeatures: tabularFeatures,
    ),
    valorGrande: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 24,
      fontWeight: FontWeight.w600,
      height: 32 / 24,
      color: Color(0xFF000000),
      fontFeatures: tabularFeatures,
    ),
    valorLinha: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 24 / 16,
      color: Color(0xFF000000),
      fontFeatures: tabularFeatures,
    ),
    falaPacoca: TextStyle(
      fontFamily: granaBrandFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 24 / 16,
      color: Color(0xFF000000),
    ),
    monospaceStyle: TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      height: 16 / 12,
      color: Color(0xFF000000),
    ),
    accentPillStart: Color(0xFF9E2F00),
    accentPillEnd: Color(0xFF7D2300),
    accentGlow: Color(0xFF9E2F00),
    heroGradientDark: [
      Color(0xFF9E2F00),
      Color(0xFF6B1E00),
      Color(0xFF2B0B00),
    ],
    heroGradientLight: [
      Color(0xFF9E2F00),
      Color(0xFF7D2300),
      Color(0xFF541600),
    ],
    ambientGlowEnabled: false,
    highContrast: true,
  );

  static const GranaTokens highContrastDark = GranaTokens(
    mata: Color(0xFF5EEAB4),
    outflow: Color(0xFFFF8A7A),
    milho: Color(0xFFFCD34D),
    sobreMilho: Color(0xFF000000),
    rio: Color(0xFF93C5FD),
    essencial: Color(0xFFFFE0CC),
    importante: Color(0xFFFFB385),
    flexivel: Color(0xFFFF8E4D),
    uncategorizedColor: Color(0xFFD8D8E4),
    categoryColors: {
      SpendingCategory.housing: Color(0xFFFF9B66),
      SpendingCategory.transport: Color(0xFF93C5FD),
      SpendingCategory.food: Color(0xFFFCD34D),
      SpendingCategory.health: Color(0xFF5EEAB4),
      SpendingCategory.shopping: Color(0xFFFFB085),
      SpendingCategory.education: Color(0xFFD8B4FE),
      SpendingCategory.leisure: Color(0xFFFDA4AF),
      SpendingCategory.services: Color(0xFF67E8F9),
      SpendingCategory.other: Color(0xFFD4D4DC),
    },
    heatmapScale: [
      Color(0xFF5E260A),
      Color(0xFF8C3A10),
      Color(0xFFC4551A),
      Color(0xFFFF8347),
      Color(0xFFFFB48A),
    ],
    valorDestaque: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 38,
      fontWeight: FontWeight.w700,
      height: 46 / 38,
      color: Color(0xFFFFFFFF),
      fontFeatures: tabularFeatures,
    ),
    valorGrande: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 24,
      fontWeight: FontWeight.w600,
      height: 32 / 24,
      color: Color(0xFFFFFFFF),
      fontFeatures: tabularFeatures,
    ),
    valorLinha: TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 24 / 16,
      color: Color(0xFFFFFFFF),
      fontFeatures: tabularFeatures,
    ),
    falaPacoca: TextStyle(
      fontFamily: granaBrandFontFamily,
      fontSize: 16,
      fontWeight: FontWeight.w500,
      height: 24 / 16,
      color: Color(0xFFFFFFFF),
    ),
    monospaceStyle: TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      height: 16 / 12,
      color: Color(0xFFFFFFFF),
    ),
    accentPillStart: Color(0xFFB33300),
    accentPillEnd: Color(0xFF9E2B00),
    accentGlow: Color(0xFFA83000),
    heroGradientDark: [
      Color(0xFF6B2608),
      Color(0xFF3F1604),
      Color(0xFF140702),
    ],
    heroGradientLight: [
      Color(0xFF6B2608),
      Color(0xFF471804),
      Color(0xFF210B02),
    ],
    ambientGlowEnabled: false,
    highContrast: true,
  );

  static GranaTokens of(BuildContext context) =>
      Theme.of(context).extension<GranaTokens>() ?? light;

  Color colorForCategory(SpendingCategory category) =>
      categoryColors[category] ?? uncategorizedColor;

  Color colorForOptionalCategory(SpendingCategory? category) =>
      category != null ? colorForCategory(category) : uncategorizedColor;

  Color colorForEssentiality(Essentiality essentiality) {
    switch (essentiality) {
      case Essentiality.essential:
        return essencial;
      case Essentiality.important:
        return importante;
      case Essentiality.flexible:
        return flexivel;
    }
  }

  /// Returns the Caramelo shade for intensity `1..5`, or `null` for `0`
  /// (empty day).
  Color? colorForHeatmapIntensity(int intensity) {
    if (intensity <= 0 || heatmapScale.isEmpty) return null;
    final idx = (intensity - 1).clamp(0, heatmapScale.length - 1);
    return heatmapScale[idx];
  }

  /// Semantic money amount color: emerald green ([mata]) for inflows, blue
  /// ([rio]) for refunds, crisp red ([outflow]) for expenses and negative
  /// outflows, and neutral foreground otherwise.
  Color colorForTransactionAmount({
    required TxKind kind,
    required int amountCents,
    required ColorScheme scheme,
  }) {
    if (kind == TxKind.income) return mata;
    if (kind == TxKind.refund) return rio;
    if (kind == TxKind.expense || amountCents < 0) return outflow;
    return scheme.onSurface;
  }

  @override
  GranaTokens copyWith({
    Color? mata,
    Color? outflow,
    Color? milho,
    Color? sobreMilho,
    Color? rio,
    Color? essencial,
    Color? importante,
    Color? flexivel,
    Color? uncategorizedColor,
    Map<SpendingCategory, Color>? categoryColors,
    List<Color>? heatmapScale,
    TextStyle? valorDestaque,
    TextStyle? valorGrande,
    TextStyle? valorLinha,
    TextStyle? falaPacoca,
    TextStyle? monospaceStyle,
    String? brandFontFamily,
    String? uiFontFamily,
    Color? accentPillStart,
    Color? accentPillEnd,
    Color? accentGlow,
    List<Color>? heroGradientDark,
    List<Color>? heroGradientLight,
    Color? ambientPrimary,
    Color? ambientMid,
    Color? ambientDeep,
    Color? ambientRim,
    bool? ambientGlowEnabled,
    bool? highContrast,
  }) => GranaTokens(
    mata: mata ?? this.mata,
    outflow: outflow ?? this.outflow,
    milho: milho ?? this.milho,
    sobreMilho: sobreMilho ?? this.sobreMilho,
    rio: rio ?? this.rio,
    essencial: essencial ?? this.essencial,
    importante: importante ?? this.importante,
    flexivel: flexivel ?? this.flexivel,
    uncategorizedColor: uncategorizedColor ?? this.uncategorizedColor,
    categoryColors: categoryColors ?? this.categoryColors,
    heatmapScale: heatmapScale ?? this.heatmapScale,
    valorDestaque: valorDestaque ?? this.valorDestaque,
    valorGrande: valorGrande ?? this.valorGrande,
    valorLinha: valorLinha ?? this.valorLinha,
    falaPacoca: falaPacoca ?? this.falaPacoca,
    monospaceStyle: monospaceStyle ?? this.monospaceStyle,
    brandFontFamily: brandFontFamily ?? this.brandFontFamily,
    uiFontFamily: uiFontFamily ?? this.uiFontFamily,
    accentPillStart: accentPillStart ?? this.accentPillStart,
    accentPillEnd: accentPillEnd ?? this.accentPillEnd,
    accentGlow: accentGlow ?? this.accentGlow,
    heroGradientDark: heroGradientDark ?? this.heroGradientDark,
    heroGradientLight: heroGradientLight ?? this.heroGradientLight,
    ambientPrimary: ambientPrimary ?? this.ambientPrimary,
    ambientMid: ambientMid ?? this.ambientMid,
    ambientDeep: ambientDeep ?? this.ambientDeep,
    ambientRim: ambientRim ?? this.ambientRim,
    ambientGlowEnabled: ambientGlowEnabled ?? this.ambientGlowEnabled,
    highContrast: highContrast ?? this.highContrast,
  );

  static List<Color> _lerpColorList(List<Color> a, List<Color> b, double t) => [
    for (var i = 0; i < a.length; i++)
      Color.lerp(a[i], i < b.length ? b[i] : a[i], t) ?? a[i],
  ];

  @override
  GranaTokens lerp(ThemeExtension<GranaTokens>? other, double t) {
    if (other is! GranaTokens) return this;
    return GranaTokens(
      mata: Color.lerp(mata, other.mata, t) ?? mata,
      outflow: Color.lerp(outflow, other.outflow, t) ?? outflow,
      milho: Color.lerp(milho, other.milho, t) ?? milho,
      sobreMilho: Color.lerp(sobreMilho, other.sobreMilho, t) ?? sobreMilho,
      rio: Color.lerp(rio, other.rio, t) ?? rio,
      essencial: Color.lerp(essencial, other.essencial, t) ?? essencial,
      importante: Color.lerp(importante, other.importante, t) ?? importante,
      flexivel: Color.lerp(flexivel, other.flexivel, t) ?? flexivel,
      uncategorizedColor:
          Color.lerp(uncategorizedColor, other.uncategorizedColor, t) ??
          uncategorizedColor,
      categoryColors: {
        for (final c in SpendingCategory.values)
          c:
              Color.lerp(categoryColors[c], other.categoryColors[c], t) ??
              categoryColors[c]!,
      },
      heatmapScale: _lerpColorList(heatmapScale, other.heatmapScale, t),
      valorDestaque:
          TextStyle.lerp(valorDestaque, other.valorDestaque, t) ??
          valorDestaque,
      valorGrande:
          TextStyle.lerp(valorGrande, other.valorGrande, t) ?? valorGrande,
      valorLinha: TextStyle.lerp(valorLinha, other.valorLinha, t) ?? valorLinha,
      falaPacoca:
          TextStyle.lerp(falaPacoca, other.falaPacoca, t) ?? falaPacoca,
      monospaceStyle:
          TextStyle.lerp(monospaceStyle, other.monospaceStyle, t) ??
          monospaceStyle,
      brandFontFamily: t < 0.5 ? brandFontFamily : other.brandFontFamily,
      uiFontFamily: t < 0.5 ? uiFontFamily : other.uiFontFamily,
      accentPillStart:
          Color.lerp(accentPillStart, other.accentPillStart, t) ??
          accentPillStart,
      accentPillEnd:
          Color.lerp(accentPillEnd, other.accentPillEnd, t) ?? accentPillEnd,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t) ?? accentGlow,
      heroGradientDark: _lerpColorList(
        heroGradientDark,
        other.heroGradientDark,
        t,
      ),
      heroGradientLight: _lerpColorList(
        heroGradientLight,
        other.heroGradientLight,
        t,
      ),
      ambientPrimary:
          Color.lerp(ambientPrimary, other.ambientPrimary, t) ?? ambientPrimary,
      ambientMid: Color.lerp(ambientMid, other.ambientMid, t) ?? ambientMid,
      ambientDeep: Color.lerp(ambientDeep, other.ambientDeep, t) ?? ambientDeep,
      ambientRim: Color.lerp(ambientRim, other.ambientRim, t) ?? ambientRim,
      ambientGlowEnabled: t < 0.5
          ? ambientGlowEnabled
          : other.ambientGlowEnabled,
      highContrast: t < 0.5 ? highContrast : other.highContrast,
    );
  }
}

IconData iconForCategory(SpendingCategory category) {
  switch (category) {
    case SpendingCategory.housing:
      return Icons.home_outlined;
    case SpendingCategory.food:
      return Icons.restaurant_outlined;
    case SpendingCategory.transport:
      return Icons.directions_car_outlined;
    case SpendingCategory.health:
      return Icons.favorite_outline;
    case SpendingCategory.education:
      return Icons.menu_book_outlined;
    case SpendingCategory.leisure:
      return Icons.local_activity_outlined;
    case SpendingCategory.shopping:
      return Icons.shopping_bag_outlined;
    case SpendingCategory.services:
      return Icons.subscriptions_outlined;
    case SpendingCategory.other:
      return Icons.category_outlined;
  }
}

IconData iconForOptionalCategory(SpendingCategory? category) =>
    category != null ? iconForCategory(category) : Icons.help_outline_rounded;

IconData iconForPaymentMethod(PaymentMethod method) {
  switch (method) {
    case PaymentMethod.pix:
      return Icons.bolt_rounded;
    case PaymentMethod.debit:
      return Icons.account_balance_wallet_outlined;
    case PaymentMethod.credit:
      return Icons.credit_card_outlined;
    case PaymentMethod.cash:
      return Icons.payments_outlined;
    case PaymentMethod.boleto:
      return Icons.qr_code_2_outlined;
    case PaymentMethod.transfer:
      return Icons.swap_horiz_rounded;
    case PaymentMethod.other:
      return Icons.more_horiz_rounded;
  }
}

IconData iconForTxKind(TxKind kind) {
  switch (kind) {
    case TxKind.expense:
      return Icons.arrow_upward_rounded;
    case TxKind.income:
      return Icons.arrow_downward_rounded;
    case TxKind.ownTransfer:
      return Icons.swap_horiz_rounded;
    case TxKind.billPayment:
      return Icons.credit_card_outlined;
    case TxKind.refund:
      return Icons.replay_rounded;
    case TxKind.investment:
      return Icons.trending_up_rounded;
    case TxKind.redemption:
      return Icons.savings_outlined;
    case TxKind.cashWithdrawal:
      return Icons.payments_outlined;
  }
}

ThemeData _buildTheme(ColorScheme scheme, GranaTokens tokens) {
  final isDark = scheme.brightness == Brightness.dark;
  final isHighContrast = tokens.highContrast;
  final textTheme = _granaBaseTextTheme.apply(
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );
  final pillButtonStyle = ButtonStyle(
    shape: const WidgetStatePropertyAll(StadiumBorder()),
    minimumSize: const WidgetStatePropertyAll(
      Size(GranaSpacing.alvoDeToque, GranaSpacing.alvoDeToque),
    ),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    ),
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.focused)) {
        return scheme.primary.withValues(alpha: isHighContrast ? 0.28 : 0.16);
      }
      return null;
    }),
    textStyle: WidgetStatePropertyAll(
      TextStyle(
        fontFamily: granaBrandFontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget buildCircleNavIcon(BuildContext context, TocaIconKind kind) {
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final hc = GranaTokens.of(context).highContrast;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: hc
            ? cs.surfaceContainerLow
            : (dark ? Colors.white.withValues(alpha: 0.07) : Colors.white),
        shape: BoxShape.circle,
        border: Border.all(
          color: hc
              ? cs.outline
              : (dark
                    ? Colors.white.withValues(alpha: 0.11)
                    : Colors.black.withValues(alpha: 0.06)),
          width: hc ? 1.5 : 1.0,
        ),
        boxShadow: dark || hc
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: Center(
        child: TocaIcon(kind, size: 18, color: cs.onSurface),
      ),
    );
  }

  return ThemeData(
    useMaterial3: true,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: granaUiFontFamily,
    textTheme: textTheme,
    extensions: [tokens],
    focusColor: scheme.primary.withValues(alpha: isHighContrast ? 0.30 : 0.18),
    hoverColor: scheme.primary.withValues(alpha: isHighContrast ? 0.14 : 0.08),
    highlightColor: scheme.primary.withValues(
      alpha: isHighContrast ? 0.22 : 0.12,
    ),
    listTileTheme: ListTileThemeData(
      minTileHeight: GranaSpacing.alvoDeToque,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) =>
          buildCircleNavIcon(context, TocaIconKind.chevronLeft),
      closeButtonIconBuilder: (context) =>
          buildCircleNavIcon(context, TocaIconKind.close),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _TocaPageTransitionsBuilder(),
        TargetPlatform.iOS: _TocaPageTransitionsBuilder(),
        TargetPlatform.macOS: _TocaPageTransitionsBuilder(),
        TargetPlatform.windows: _TocaPageTransitionsBuilder(),
        TargetPlatform.linux: _TocaPageTransitionsBuilder(),
        TargetPlatform.fuchsia: _TocaPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 62,
      backgroundColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontFamily: granaBrandFontFamily,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.card),
        side: BorderSide(
          color: isHighContrast
              ? scheme.outline
              : (isDark
                    ? Colors.white.withValues(alpha: 0.07)
                    : Colors.black.withValues(alpha: 0.045)),
          width: isHighContrast ? 1.6 : 1.0,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: pillButtonStyle.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return isHighContrast
                ? scheme.surfaceContainerHighest
                : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.08));
          }
          return isHighContrast ? scheme.primary : tokens.accentPillEnd;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurfaceVariant.withValues(
              alpha: isHighContrast ? 0.72 : 0.5,
            );
          }
          return isHighContrast ? scheme.onPrimary : Colors.white;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.onSurface, width: 2.5);
          }
          if (isHighContrast) {
            return BorderSide(color: scheme.outline, width: 1.5);
          }
          return BorderSide.none;
        }),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return (isHighContrast ? scheme.onPrimary : Colors.white)
                .withValues(alpha: 0.22);
          }
          return null;
        }),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: pillButtonStyle.copyWith(
        foregroundColor: isHighContrast
            ? WidgetStatePropertyAll(scheme.onSurface)
            : null,
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.primary, width: 2.4);
          }
          return BorderSide(
            color: isHighContrast ? scheme.outline : scheme.outlineVariant,
            width: isHighContrast ? 1.6 : 1.0,
          );
        }),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: pillButtonStyle.copyWith(
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.primary, width: 2.2);
          }
          if (isHighContrast) {
            return BorderSide(color: scheme.outlineVariant, width: 1.0);
          }
          return BorderSide.none;
        }),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(
          GranaSpacing.alvoDeToque,
          GranaSpacing.alvoDeToque,
        ),
        focusColor: scheme.primary.withValues(
          alpha: isHighContrast ? 0.30 : 0.18,
        ),
      ).copyWith(
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.primary, width: 2.2);
          }
          return BorderSide.none;
        }),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      showCheckmark: false,
      side: BorderSide(
        color: isHighContrast
            ? scheme.outline
            : (isDark
                  ? Colors.white.withValues(alpha: 0.095)
                  : Colors.black.withValues(alpha: 0.07)),
        width: isHighContrast ? 1.5 : 0.9,
      ),
      selectedColor: isHighContrast
          ? scheme.primaryContainer
          : (isDark
                ? scheme.primary.withValues(alpha: 0.20)
                : scheme.primaryContainer),
      backgroundColor: isHighContrast
          ? scheme.surfaceContainerLow
          : (isDark ? scheme.surfaceContainerLow : Colors.white),
      labelStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 12.5,
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isHighContrast
          ? scheme.surfaceContainerLow
          : (isDark ? scheme.surfaceContainerLow : Colors.white),
      hintStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: isHighContrast
            ? scheme.onSurfaceVariant
            : scheme.onSurfaceVariant.withValues(alpha: isDark ? 0.68 : 0.78),
      ),
      labelStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: scheme.onSurfaceVariant,
      ),
      floatingLabelStyle: TextStyle(
        fontFamily: granaBrandFontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: scheme.primary,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: isHighContrast
              ? scheme.outline
              : (isDark
                    ? Colors.white.withValues(alpha: 0.095)
                    : Colors.black.withValues(alpha: 0.08)),
          width: isHighContrast ? 1.6 : 1.0,
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: isHighContrast
              ? scheme.outline
              : (isDark
                    ? Colors.white.withValues(alpha: 0.095)
                    : Colors.black.withValues(alpha: 0.08)),
          width: isHighContrast ? 1.6 : 1.0,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: scheme.primary,
          width: isHighContrast ? 2.4 : 1.8,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return isHighContrast ? scheme.onPrimary : Colors.white;
        }
        if (isHighContrast) return scheme.onSurface;
        return isDark ? scheme.onSurfaceVariant : const Color(0xFF8A8A96);
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return scheme.primary;
        return isDark
            ? scheme.surfaceContainerHighest
            : (isHighContrast
                  ? scheme.surfaceContainerHigh
                  : const Color(0xFFE2E2EA));
      }),
      trackOutlineColor: WidgetStatePropertyAll(
        isHighContrast ? scheme.outline : Colors.transparent,
      ),
      trackOutlineWidth: WidgetStatePropertyAll(isHighContrast ? 1.6 : 0.0),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return scheme.primary.withValues(alpha: isHighContrast ? 0.30 : 0.20);
        }
        return null;
      }),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: isHighContrast
          ? scheme.surfaceContainerLow
          : (isDark ? const Color(0xFF111114) : const Color(0xFFF6F6F8)),
      dragHandleColor: isHighContrast
          ? scheme.outline
          : (isDark
                ? Colors.white.withValues(alpha: 0.18)
                : scheme.outlineVariant),
      dragHandleSize: const Size(40, 4),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(GranaRadius.sheet),
        ),
        side: isHighContrast
            ? BorderSide(color: scheme.outline, width: 1.6)
            : BorderSide.none,
      ),
    ),
    dialogTheme: DialogThemeData(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: isHighContrast
          ? scheme.surfaceContainerLow
          : (isDark ? scheme.surfaceContainerLow : Colors.white),
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontFamily: granaBrandFontFamily,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.sheet),
        side: BorderSide(
          color: isHighContrast
              ? scheme.outline
              : (isDark
                    ? Colors.white.withValues(alpha: 0.09)
                    : Colors.black.withValues(alpha: 0.06)),
          width: isHighContrast ? 1.8 : 1.0,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: isHighContrast
          ? scheme.inverseSurface
          : (isDark ? const Color(0xFF222228) : const Color(0xFF141417)),
      contentTextStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: isHighContrast
            ? scheme.onInverseSurface
            : const Color(0xFFFAFAFA),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: isHighContrast
          ? tokens.accentPillEnd
          : scheme.secondaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: granaUiFontFamily,
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: isHighContrast
          ? tokens.accentPillEnd
          : scheme.secondaryContainer,
      selectedIconTheme: IconThemeData(
        color: isHighContrast ? Colors.white : scheme.onSecondaryContainer,
      ),
      unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      selectedLabelTextStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        color: scheme.onSurface,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: isHighContrast ? 1.4 : 1,
      space: 1,
    ),
  );
}

class _TocaPageTransitionsBuilder extends PageTransitionsBuilder {
  const _TocaPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final enterCurve = CurvedAnimation(
      parent: animation,
      curve: GranaMotion.silkyOut,
      reverseCurve: Curves.easeInCubic,
    );
    final fadeCurve = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );
    final exitCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: GranaMotion.silkyOut,
      reverseCurve: Curves.easeInCubic,
    );

    return FadeTransition(
      opacity: fadeCurve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.075, 0.012),
          end: Offset.zero,
        ).animate(enterCurve),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(enterCurve),
          child: ScaleTransition(
            scale: Tween<double>(begin: 1.0, end: 0.975).animate(exitCurve),
            child: child,
          ),
        ),
      ),
    );
  }
}

ThemeData granaLightTheme({
  bool ambientGlowEnabled = true,
  bool highContrast = false,
}) => highContrast
    ? _buildTheme(
        granaHighContrastLightColorScheme,
        GranaTokens.highContrastLight.copyWith(ambientGlowEnabled: false),
      )
    : _buildTheme(
        granaLightColorScheme,
        GranaTokens.light.copyWith(ambientGlowEnabled: ambientGlowEnabled),
      );

ThemeData granaDarkTheme({
  bool ambientGlowEnabled = true,
  bool highContrast = false,
}) => highContrast
    ? _buildTheme(
        granaHighContrastDarkColorScheme,
        GranaTokens.highContrastDark.copyWith(ambientGlowEnabled: false),
      )
    : _buildTheme(
        granaDarkColorScheme,
        GranaTokens.dark.copyWith(ambientGlowEnabled: ambientGlowEnabled),
      );

/// Wraps an interactive widget with a visible high-contrast keyboard focus ring
/// for desktop and web navigation.
class GranaFocusRing extends StatefulWidget {
  const GranaFocusRing({
    super.key,
    required this.borderRadius,
    required this.builder,
    this.onPrimary = false,
  });

  final BorderRadius borderRadius;
  final bool onPrimary;
  final Widget Function(
    BuildContext context,
    bool focused,
    ValueChanged<bool> onFocusChange,
  )
  builder;

  @override
  State<GranaFocusRing> createState() => _GranaFocusRingState();
}

class _GranaFocusRingState extends State<GranaFocusRing> {
  bool _focused = false;

  void _handleFocusChange(bool focused) {
    if (_focused == focused) return;
    setState(() => _focused = focused);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final focusRingColor = widget.onPrimary && tokens.highContrast
        ? scheme.tertiary
        : (widget.onPrimary ? scheme.onSurface : scheme.primary);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: widget.borderRadius,
        border: _focused
            ? Border.all(color: focusRingColor, width: 2.2)
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: widget.builder(context, _focused, _handleFocusChange),
      ),
    );
  }
}

/// Reusable accessibility controls panel shared by [SettingsScreen] and the
/// [OnboardingScreen] quick sheet.
class AccessibilityControlsPanel extends StatelessWidget {
  const AccessibilityControlsPanel({
    super.key,
    required this.highContrast,
    required this.textScaleFactor,
    required this.reduceAnimations,
    required this.onHighContrastChanged,
    required this.onTextScaleChanged,
    required this.onReduceAnimationsChanged,
  });

  final bool highContrast;
  final double textScaleFactor;
  final bool reduceAnimations;
  final ValueChanged<bool> onHighContrastChanged;
  final ValueChanged<double> onTextScaleChanged;
  final ValueChanged<bool> onReduceAnimationsChanged;

  static Key keyForTextScale(double scale) {
    final normalized = normalizeTextScaleFactor(scale);
    if (normalized == 1.25) return const Key('settings_text_scale_1_25');
    if (normalized == 1.5) return const Key('settings_text_scale_1_5');
    if (normalized == 2.0) return const Key('settings_text_scale_2_0');
    return const Key('settings_text_scale_1_0');
  }

  static String _scaleLabel(double scale) => switch (scale) {
    1.25 => '1.25x',
    1.5 => '1.5x',
    2.0 => '2.0x',
    _ => '1.0x',
  };

  static String _scaleDescription(double scale) => switch (scale) {
    1.25 => 'Grande (1.25x) · somado à escala do aparelho.',
    1.5 => 'Maior (1.5x) · somado à escala do aparelho.',
    2.0 => 'Máximo (2.0x) · leitura ampliada sem cortar textos.',
    _ => 'Padrão (1.0x) · acompanha a escala configurada no aparelho.',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final normalizedScale = normalizeTextScaleFactor(textScaleFactor);
    final systemHighContrast = MediaQuery.highContrastOf(context);
    final systemReduceAnimations = MediaQuery.disableAnimationsOf(context);
    final discBg = tokens.highContrast
        ? scheme.surfaceContainerHigh
        : (isDark
              ? Colors.white.withValues(alpha: 0.065)
              : const Color(0xFFF2F2F6));

    Widget iconDisc(IconData icon, {bool active = false}) => Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: discBg,
        shape: BoxShape.circle,
        border: tokens.highContrast
            ? Border.all(color: scheme.outline, width: 1.2)
            : null,
      ),
      child: Center(
        child: Icon(
          icon,
          size: 19,
          color: active ? scheme.primary : scheme.onSurface,
        ),
      ),
    );

    Widget panelDivider() => Divider(
      height: 1,
      indent: 66,
      endIndent: 16,
      color: tokens.highContrast
          ? scheme.outlineVariant
          : scheme.outlineVariant.withValues(alpha: isDark ? 0.85 : 0.65),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          toggled: highContrast,
          label: 'Alto contraste',
          child: SwitchListTile(
            key: const Key('settings_high_contrast_switch'),
            secondary: iconDisc(Icons.contrast_rounded, active: highContrast),
            title: Text(
              'Alto contraste',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              highContrast
                  ? 'Temas claro e escuro com contraste reforçado para textos, '
                        'bordas e botões (WCAG AAA).'
                  : systemHighContrast
                  ? 'Ativado automaticamente pelo aparelho. Ative aqui para '
                        'manter sempre no app.'
                  : 'Reforça contraste de textos, bordas e botões nos modos '
                        'claro e escuro.',
            ),
            value: highContrast,
            onChanged: onHighContrastChanged,
          ),
        ),
        panelDivider(),
        Padding(
          padding: const EdgeInsets.all(GranaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  iconDisc(
                    Icons.text_fields_rounded,
                    active: normalizedScale > 1.0,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tamanho do texto',
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _scaleDescription(normalizedScale),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: GranaSpacing.md),
              Semantics(
                container: true,
                label: 'Opções de tamanho do texto',
                child: Wrap(
                  spacing: GranaSpacing.sm,
                  runSpacing: GranaSpacing.sm,
                  children: [
                    for (final option in supportedTextScaleFactors)
                      () {
                        final selected = normalizedScale == option;
                        final label = _scaleLabel(option);
                        return Semantics(
                          button: true,
                          selected: selected,
                          excludeSemantics: true,
                          label: 'Tamanho do texto $label',
                          child: GranaFocusRing(
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                            onPrimary: selected,
                            builder: (context, focused, onFocusChange) =>
                                Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    key: keyForTextScale(option),
                                    onTap: () => onTextScaleChanged(option),
                                    onFocusChange: onFocusChange,
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.pill,
                                    ),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 68,
                                        minHeight: GranaSpacing.alvoDeToque,
                                      ),
                                      child: AnimatedContainer(
                                        duration: GranaMotion.duration(
                                          context,
                                          GranaMotion.fast,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        decoration: granaFlamePillDecoration(
                                          context,
                                          selected: selected,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                label,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontFamily: selected
                                                      ? granaBrandFontFamily
                                                      : granaUiFontFamily,
                                                  fontSize: 13.5,
                                                  fontWeight: selected
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  color: selected
                                                      ? granaOnAccentColor(
                                                          context,
                                                        )
                                                      : scheme.onSurface,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                          ),
                        );
                      }(),
                  ],
                ),
              ),
            ],
          ),
        ),
        panelDivider(),
        Semantics(
          toggled: reduceAnimations,
          label: 'Reduzir animações',
          child: SwitchListTile(
            key: const Key('settings_reduce_animations_switch'),
            secondary: iconDisc(
              reduceAnimations ? Icons.bolt_rounded : Icons.animation_rounded,
              active: reduceAnimations,
            ),
            title: Text(
              'Reduzir animações',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              reduceAnimations
                  ? 'Transições e efeitos internos reduzidos no app '
                        '(somado à preferência do aparelho).'
                  : systemReduceAnimations
                  ? 'Ativado automaticamente pela preferência do aparelho. '
                        'Você também pode fixar aqui.'
                  : 'Reduz transições e efeitos visuais do app '
                        '(somado à preferência do aparelho).',
            ),
            value: reduceAnimations,
            onChanged: onReduceAnimationsChanged,
          ),
        ),
      ],
    );
  }
}
