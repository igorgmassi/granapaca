import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/taxonomy.dart';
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

/// Subtle Obsidian / Alabaster hairline border matching [TocaLuxurySurface]
/// and [ThemeData.cardTheme].
BorderSide granaLuxuryBorderSide(ColorScheme scheme, {double width = 0.9}) {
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
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.07) : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.11)
              : Colors.black.withValues(alpha: 0.06),
        ),
        boxShadow: dark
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
          color: isDark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.black.withValues(alpha: 0.045),
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: pillButtonStyle.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.08);
          }
          return tokens.accentPillEnd;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurfaceVariant.withValues(alpha: 0.5);
          }
          return Colors.white;
        }),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: pillButtonStyle.copyWith(
        side: WidgetStatePropertyAll(BorderSide(color: scheme.outlineVariant)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: pillButtonStyle),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(
          GranaSpacing.alvoDeToque,
          GranaSpacing.alvoDeToque,
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      showCheckmark: false,
      side: BorderSide(
        color: isDark
            ? Colors.white.withValues(alpha: 0.095)
            : Colors.black.withValues(alpha: 0.07),
        width: 0.9,
      ),
      selectedColor: isDark
          ? scheme.primary.withValues(alpha: 0.20)
          : scheme.primaryContainer,
      backgroundColor: isDark ? scheme.surfaceContainerLow : Colors.white,
      labelStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 12.5,
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? scheme.surfaceContainerLow : Colors.white,
      hintStyle: TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: scheme.onSurfaceVariant.withValues(alpha: isDark ? 0.68 : 0.78),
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
          color: isDark
              ? Colors.white.withValues(alpha: 0.095)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.095)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.white;
        return isDark ? scheme.onSurfaceVariant : const Color(0xFF8A8A96);
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return scheme.primary;
        return isDark
            ? scheme.surfaceContainerHighest
            : const Color(0xFFE2E2EA);
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: isDark ? const Color(0xFF111114) : const Color(0xFFF6F6F8),
      dragHandleColor: isDark
          ? Colors.white.withValues(alpha: 0.18)
          : scheme.outlineVariant,
      dragHandleSize: const Size(40, 4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(GranaRadius.sheet),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: isDark ? scheme.surfaceContainerLow : Colors.white,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontFamily: granaBrandFontFamily,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.sheet),
        side: BorderSide(
          color: isDark
              ? Colors.white.withValues(alpha: 0.09)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: isDark
          ? const Color(0xFF222228)
          : const Color(0xFF141417),
      contentTextStyle: const TextStyle(
        fontFamily: granaUiFontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFFFAFAFA),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.secondaryContainer,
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
      indicatorColor: scheme.secondaryContainer,
      selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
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
      thickness: 1,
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

ThemeData granaLightTheme({bool ambientGlowEnabled = true}) => _buildTheme(
  granaLightColorScheme,
  GranaTokens.light.copyWith(ambientGlowEnabled: ambientGlowEnabled),
);

ThemeData granaDarkTheme({bool ambientGlowEnabled = true}) => _buildTheme(
  granaDarkColorScheme,
  GranaTokens.dark.copyWith(ambientGlowEnabled: ambientGlowEnabled),
);
