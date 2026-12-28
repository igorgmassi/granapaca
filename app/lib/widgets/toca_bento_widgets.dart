import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../theme/pacoca_mascot.dart';
import 'toca_clay_art.dart';
import 'toca_icons.dart';
import 'toca_motion.dart';

/// Editorial hero Bento card combining the monthly balance with small cents,
/// a playful tilted status pill, the Paçoca mascot, income/expense glass pills,
/// and the animated essentiality bar.
class TocaHeroBalanceCard extends StatelessWidget {
  const TocaHeroBalanceCard({
    super.key,
    required this.summaryData,
    required this.essentialityShares,
    required this.monthLabel,
    required this.hideValues,
  });

  final Summary summaryData;
  final List<EssentialityShare> essentialityShares;
  final String monthLabel;
  final bool hideValues;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final isPositive = summaryData.leftoverCents >= 0;

    final negativeDarkBase = tokens.highContrast
        ? granaHighContrastLightColorScheme.error
        : granaLightColorScheme.error;
    final gradientColors = isDark
        ? (isPositive
              ? tokens.heroGradientDark
              : [
                  negativeDarkBase,
                  Color.lerp(negativeDarkBase, Colors.black, 0.28) ??
                      negativeDarkBase,
                  scheme.errorContainer,
                ])
        : (isPositive
              ? tokens.heroGradientLight
              : [
                  scheme.error,
                  Color.lerp(scheme.error, Colors.black, 0.16) ?? scheme.error,
                  Color.lerp(scheme.error, Colors.black, 0.36) ?? scheme.error,
                ]);

    final statusPillText = hideValues
        ? 'MODO PRIVADO · ${monthLabel.toUpperCase()}'
        : isPositive
        ? 'NO AZUL · ${monthLabel.toUpperCase()}'
        : 'ATENÇÃO · ${monthLabel.toUpperCase()}';

    final heroInk = granaOnAccentColor(context);
    final heroMutedInk = heroInk.withValues(
      alpha: tokens.highContrast ? 0.94 : 0.80,
    );
    final statusDotColor = isPositive
        ? GranaTokens.highContrastDark.mata
        : GranaTokens.highContrastDark.milho;
    final incomeAccentColor = Color.lerp(
          GranaTokens.dark.mata,
          Colors.white,
          tokens.highContrast ? 0.56 : 0.48,
        ) ??
        GranaTokens.dark.mata;
    final incomeValueColor = Color.lerp(
          GranaTokens.dark.mata,
          Colors.white,
          tokens.highContrast ? 0.72 : 0.68,
        ) ??
        GranaTokens.dark.mata;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 380;
        final mascotSize = compact ? 84.0 : 102.0;

        return Container(
          key: const Key('home_hero_bento_card'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [0.0, 0.54, 1.0],
              colors: gradientColors,
            ),
            border: Border.all(
              color: Colors.white.withValues(
                alpha: tokens.highContrast ? 0.75 : (isDark ? 0.22 : 0.28),
              ),
              width: tokens.highContrast ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: (isPositive ? tokens.accentGlow : scheme.error)
                    .withValues(alpha: isDark ? 0.30 : 0.28),
                blurRadius: 34,
                offset: const Offset(0, 16),
              ),
              if (isDark)
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                // Delicate silk contour waves & balance sparkline glow
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _HeroFlameAuraPainter(
                        positive: isPositive,
                        rimColor: tokens.ambientRim,
                        ratio: summaryData.receivedCents > 0
                            ? (summaryData.leftoverCents /
                                      summaryData.receivedCents)
                                  .clamp(-0.5, 1.0)
                            : 0.35,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(
                    compact ? GranaSpacing.lg : GranaSpacing.xl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.24),
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.pill,
                                ),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6.5,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: hideValues
                                          ? Colors.white70
                                          : statusDotColor,
                                      boxShadow: [
                                        BoxShadow(
                                          color: statusDotColor.withValues(
                                            alpha: 0.75,
                                          ),
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      statusPillText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: tokens.uiFontFamily,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.9,
                                        color: heroInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: GranaSpacing.sm),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(
                                GranaRadius.pill,
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.24),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              hideValues
                                  ? 'Privado'
                                  : summaryData.receivedCents > 0
                                  ? '${isPositive ? '+' : ''}${((summaryData.leftoverCents / summaryData.receivedCents) * 100).round()}% livre'
                                  : (isPositive ? 'No azul' : 'No vermelho'),
                              style: TextStyle(
                                fontFamily: tokens.uiFontFamily,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: heroInk,
                                fontFeatures: GranaTokens.tabularFeatures,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: GranaSpacing.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saldo do mês',
                                  style: TextStyle(
                                    fontFamily: tokens.uiFontFamily,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: heroMutedInk,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: TocaAnimatedMoneyText(
                                    cents: summaryData.leftoverCents,
                                    hideValues: hideValues,
                                    smallCents: true,
                                    centsScale: 0.56,
                                    centsOpacity: 0.78,
                                    animateFromZero: true,
                                    duration: const Duration(milliseconds: 520),
                                    style: tokens.valorDestaque.copyWith(
                                      fontFamily: tokens.brandFontFamily,
                                      fontSize: compact ? 36 : 42,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.2,
                                    ),
                                    colorOverride: heroInk,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isPositive
                                      ? 'Sobrou este mês'
                                      : 'Saiu mais do que entrou este mês',
                                  style: TextStyle(
                                    fontFamily: tokens.uiFontFamily,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: heroMutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: GranaSpacing.sm),
                          _InteractiveHeroPacoca(
                            size: mascotSize + 10,
                            fallbackMood: isPositive
                                ? PacocaMood.welcome
                                : PacocaMood.calmError,
                          ),
                        ],
                      ),
                      const SizedBox(height: GranaSpacing.lg),
                      Row(
                        children: [
                          Expanded(
                            child: _HeroMetricGlassTile(
                              label: 'Receitas',
                              iconKind: TocaIconKind.arrowDown,
                              iconBg: GranaTokens.dark.mata.withValues(
                                alpha: 0.22,
                              ),
                              iconColor: incomeAccentColor,
                              child: TocaAnimatedMoneyText(
                                cents: summaryData.receivedCents,
                                hideValues: hideValues,
                                showPlusSign: summaryData.receivedCents > 0,
                                smallCents: true,
                                centsScale: 0.72,
                                centsOpacity: 0.76,
                                animateFromZero: true,
                                duration: const Duration(milliseconds: 520),
                                colorOverride: incomeValueColor,
                                style: tokens.valorLinha.copyWith(
                                  fontFamily: tokens.brandFontFamily,
                                  fontSize: compact ? 14.5 : 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: GranaSpacing.sm),
                          Expanded(
                            child: _HeroMetricGlassTile(
                              label: 'Gastos',
                              iconKind: TocaIconKind.arrowUp,
                              iconBg: heroInk.withValues(alpha: 0.18),
                              iconColor: heroInk,
                              child: TocaAnimatedMoneyText(
                                cents: -summaryData.spentCents,
                                hideValues: hideValues,
                                useUnicodeMinus: true,
                                smallCents: true,
                                centsScale: 0.72,
                                centsOpacity: 0.72,
                                animateFromZero: true,
                                duration: const Duration(milliseconds: 520),
                                colorOverride: heroInk,
                                style: tokens.valorLinha.copyWith(
                                  fontFamily: tokens.brandFontFamily,
                                  fontSize: compact ? 14.5 : 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (essentialityShares.isNotEmpty) ...[
                        const SizedBox(height: GranaSpacing.lg),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            spacing: GranaSpacing.sm,
                            runSpacing: 2,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Essencialidade dos gastos',
                                style: TextStyle(
                                  fontFamily: tokens.uiFontFamily,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: heroMutedInk,
                                ),
                              ),
                              Text(
                                'sem julgamento',
                                style: TextStyle(
                                  fontFamily: tokens.uiFontFamily,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: heroInk.withValues(alpha: 0.62),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(GranaRadius.pill),
                          child: Container(
                            height: 8,
                            color: Colors.black.withValues(alpha: 0.24),
                            alignment: Alignment.centerLeft,
                            child: TweenAnimationBuilder<double>(
                              key: ValueKey<String>(
                                'ess-bar-$monthLabel-${summaryData.spentCents}',
                              ),
                              tween: Tween<double>(begin: 0.04, end: 1.0),
                              duration: GranaMotion.duration(
                                context,
                                const Duration(milliseconds: 420),
                              ),
                              curve: Curves.easeOutCubic,
                              builder: (context, factor, child) =>
                                  FractionallySizedBox(
                                    widthFactor: factor.clamp(0.04, 1.0),
                                    alignment: Alignment.centerLeft,
                                    child: child,
                                  ),
                              child: Row(
                                children: [
                                  for (final (i, item)
                                      in essentialityShares.indexed) ...[
                                    if (i > 0) const SizedBox(width: 2.5),
                                    Expanded(
                                      flex: (item.share * 1000)
                                          .round()
                                          .clamp(1, 1000),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: _heroEssentialityColor(
                                            item.essentiality,
                                            tokens,
                                            heroInk,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          children: [
                            for (final item in essentialityShares)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: _heroEssentialityColor(
                                        item.essentiality,
                                        tokens,
                                        heroInk,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    item.essentiality.label,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: heroInk.withValues(alpha: 0.88),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    formatPercent(item.share, decimals: 0),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: heroInk,
                                      fontFeatures: GranaTokens.tabularFeatures,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static Color _heroEssentialityColor(
    Essentiality essentiality,
    GranaTokens tokens,
    Color heroInk,
  ) {
    switch (essentiality) {
      case Essentiality.essential:
        return heroInk;
      case Essentiality.important:
        return Color.lerp(
              heroInk,
              tokens.highContrast
                  ? GranaTokens.highContrastDark.milho
                  : tokens.ambientRim,
              0.42,
            ) ??
            heroInk;
      case Essentiality.flexible:
        return Color.lerp(
              heroInk,
              tokens.highContrast
                  ? GranaTokens.dark.accentPillStart
                  : tokens.accentPillStart,
              0.56,
            ) ??
            heroInk;
    }
  }
}

/// Paints delicate silk wave contours and a glowing luminous balance sparkline
/// inside the Flame Hero Card (inspired by flagship fintech hero surfaces).
class _HeroFlameAuraPainter extends CustomPainter {
  const _HeroFlameAuraPainter({
    required this.positive,
    required this.rimColor,
    required this.ratio,
  });

  final bool positive;
  final Color rimColor;
  final double ratio;

  @override
  void paint(Canvas canvas, Size size) {
    // Top-right radial warm spotlight
    final bloomPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.82, -0.78),
        radius: 0.95,
        colors: [
          (Color.lerp(rimColor, Colors.white, 0.55) ?? rimColor)
              .withValues(alpha: 0.34),
          (Color.lerp(rimColor, Colors.white, 0.12) ?? rimColor)
              .withValues(alpha: 0.12),
          Colors.transparent,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bloomPaint);

    // Subtle curved topographic contour lines (like luxury fintech hero cards)
    final contourPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (var i = 0; i < 4; i++) {
      final r = size.width * (0.34 + i * 0.12);
      canvas.drawCircle(
        Offset(size.width * 0.92, size.height * 0.16),
        r,
        contourPaint,
      );
    }

    // Soft glowing rhythm sparkline curve drifting behind the center band
    final baseY = size.height * 0.56;
    final lift = ratio.clamp(-0.3, 0.8) * 26;
    final path = Path()
      ..moveTo(0, baseY + 14)
      ..cubicTo(
        size.width * 0.22,
        baseY + 22,
        size.width * 0.34,
        baseY - 12,
        size.width * 0.54,
        baseY + 2,
      )
      ..cubicTo(
        size.width * 0.72,
        baseY + 14,
        size.width * 0.82,
        baseY - 18 - lift * 0.4,
        size.width,
        baseY - 24 - lift * 0.5,
      );

    final areaPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.10),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, baseY - 36, size.width, 96));
    canvas.drawPath(areaPath, areaPaint);

    final strokePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _HeroFlameAuraPainter oldDelegate) =>
      oldDelegate.positive != positive ||
      oldDelegate.rimColor != rimColor ||
      oldDelegate.ratio != ratio;
}

class _HeroMetricGlassTile extends StatelessWidget {
  const _HeroMetricGlassTile({
    required this.label,
    required this.iconKind,
    required this.iconBg,
    required this.iconColor,
    required this.child,
  });

  final String label;
  final TocaIconKind iconKind;
  final Color iconBg;
  final Color iconColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final heroInk = granaOnAccentColor(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 2.5, sigmaY: 2.5),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: GranaSpacing.md,
            vertical: 11,
          ),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: heroInk.withValues(
                alpha: tokens.highContrast ? 0.55 : 0.15,
              ),
              width: tokens.highContrast ? 1.2 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: iconBg,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: TocaIcon(iconKind, size: 13, color: iconColor),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: heroInk.withValues(
                        alpha: tokens.highContrast ? 0.96 : 0.84,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tactile stitched leather wallet with animated card fan-out, debossed resting
/// paca emblem, leather finish swatches, and consolidated accounts/bill summary.
class TocaLeatherWalletCard extends StatefulWidget {
  const TocaLeatherWalletCard({
    super.key,
    required this.summaryData,
    required this.hideValues,
    required this.cardSubtitle,
    required this.cardAccounts,
    required this.bankNameById,
    required this.onOpenCard,
  });

  final Summary summaryData;
  final bool hideValues;
  final String cardSubtitle;
  final List<Account> cardAccounts;
  final Map<String, String> bankNameById;
  final VoidCallback? onOpenCard;

  @override
  State<TocaLeatherWalletCard> createState() => _TocaLeatherWalletCardState();
}

class _LeatherFinish {
  const _LeatherFinish({
    required this.id,
    required this.name,
    required this.top,
    required this.bottom,
    required this.stitch,
    required this.swatch,
  });

  final String id;
  final String name;
  final Color top;
  final Color bottom;
  final Color stitch;
  final Color swatch;
}

class _TocaLeatherWalletCardState extends State<TocaLeatherWalletCard>
    with SingleTickerProviderStateMixin {
  List<_LeatherFinish> _finishesFor(GranaTokens tokens) {
    final terracotaTop = Color.lerp(
      GranaTokens.light.essencial,
      tokens.accentPillEnd,
      tokens.highContrast ? 0.15 : 0.25,
    )!;
    final cacauBase = Color(GranaTokens.cashBankColor);
    final cacauTop = Color.lerp(cacauBase, Colors.black, 0.12)!;
    final mataBase = tokens.highContrast
        ? GranaTokens.highContrastLight.mata
        : GranaTokens.light.mata;
    final mataTop = Color.lerp(mataBase, Colors.black, 0.14)!;
    final carameloBase = Color(GranaTokens.bankPalette.first);
    return [
      _LeatherFinish(
        id: 'terracota',
        name: 'Couro Terracota',
        top: terracotaTop,
        bottom: Color.lerp(terracotaTop, Colors.black, 0.45)!,
        stitch: granaDarkColorScheme.onPrimaryContainer,
        swatch: terracotaTop,
      ),
      _LeatherFinish(
        id: 'cacau',
        name: 'Couro Cacau',
        top: cacauTop,
        bottom: Color.lerp(cacauBase, Colors.black, 0.52)!,
        stitch: Color.lerp(
          granaLightColorScheme.primaryContainer,
          cacauBase,
          0.22,
        )!,
        swatch: cacauTop,
      ),
      _LeatherFinish(
        id: 'obsidiana',
        name: 'Couro Obsidiana',
        top: granaDarkColorScheme.surfaceContainerHigh,
        bottom: granaDarkColorScheme.surface,
        stitch: granaDarkColorScheme.onSurfaceVariant,
        swatch: granaDarkColorScheme.surfaceContainer,
      ),
      _LeatherFinish(
        id: 'mata',
        name: 'Couro Mata',
        top: mataTop,
        bottom: Color.lerp(mataBase, Colors.black, 0.52)!,
        stitch: GranaTokens.highContrastDark.mata,
        swatch: mataTop,
      ),
      _LeatherFinish(
        id: 'caramelo',
        name: 'Couro Caramelo',
        top: carameloBase,
        bottom: Color.lerp(carameloBase, Colors.black, 0.36)!,
        stitch: granaLightColorScheme.primaryContainer,
        swatch: carameloBase,
      ),
    ];
  }

  late final AnimationController _controller;
  late final Animation<double> _openAnim;
  bool _isOpen = false;
  int _selectedFinish = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: GranaMotion.spring,
    );
    _openAnim = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleWallet() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() => _isOpen = !_isOpen);
    if (reduced) {
      _controller.value = _isOpen ? 1.0 : 0.0;
    } else if (_isOpen) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final finishes = _finishesFor(tokens);
    final finish = finishes[_selectedFinish];
    final primaryCard = widget.cardAccounts.firstOrNull;
    final primaryCardTitle = primaryCard?.name ?? 'Cartão da Toca';
    final primaryDigits = primaryCard?.lastFourDigits != null
        ? '•••• ${primaryCard!.lastFourDigits}'
        : 'Carteira';
    final primaryBankLabel = primaryCard != null
        ? (widget.bankNameById[primaryCard.bankId] ?? 'GranaPaCá')
        : 'GranaPaCá';

    final isDark = scheme.brightness == Brightness.dark;
    return TocaLuxurySurface(
      cardKey: const Key('home_leather_wallet_card'),
      cornerGlow: true,
      glowAlignment: const Alignment(-0.85, -0.78),
      padding: const EdgeInsets.all(GranaSpacing.lg),
      child: LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= 500;

            final walletVisual = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  key: const Key('toca_wallet_toggle'),
                  onTap: _toggleWallet,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: AnimatedBuilder(
                      animation: _openAnim,
                      builder: (context, _) {
                        final t = _openAnim.value;
                        final clampedT = t.clamp(0.0, 1.0);
                        return SizedBox(
                          width: 236,
                          height: 176 + (clampedT * 26),
                          child: Stack(
                            alignment: Alignment.bottomCenter,
                            clipBehavior: Clip.none,
                            children: [
                              // Interior dark lining
                              Positioned(
                                bottom: 6,
                                child: Container(
                                  width: 214,
                                  height: 124,
                                  decoration: BoxDecoration(
                                    color: Color.lerp(
                                      finish.bottom,
                                      Colors.black,
                                      0.45,
                                    ),
                                    borderRadius: BorderRadius.circular(24),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.28,
                                        ),
                                        blurRadius: 18,
                                        offset: const Offset(0, 10),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              // Back obsidian card (sliding higher + fanning left)
                              Positioned(
                                bottom: 66 + (t * 48),
                                child: Transform.rotate(
                                  angle: -0.035 * t,
                                  child: _MiniWalletCardFace(
                                    width: 184,
                                    height: 98,
                                    gradientColors: [
                                      granaDarkColorScheme
                                          .surfaceContainerHigh,
                                      granaDarkColorScheme.surfaceContainerLow,
                                    ],
                                    inkColor: granaDarkColorScheme.onSurface,
                                    title: primaryBankLabel,
                                    subtitle: 'Conta & débito',
                                    trailing: 'PIX',
                                    hasBorder: true,
                                    borderColor: Colors.white.withValues(
                                      alpha: 0.14,
                                    ),
                                  ),
                                ),
                              ),
                              // Front metallic copper-amber card (Alvero/Your Cards inspired)
                              Positioned(
                                bottom: 48 + (t * 24),
                                child: Transform.rotate(
                                  angle: 0.022 * t,
                                  child: _MiniWalletCardFace(
                                    width: 196,
                                    height: 102,
                                    gradientColors: [
                                      tokens.heroGradientDark[0],
                                      Color.lerp(
                                            tokens.heroGradientDark[1],
                                            Colors.black,
                                            tokens.highContrast ? 0.0 : 0.22,
                                          ) ??
                                          tokens.heroGradientDark[1],
                                      tokens.heroGradientDark[2],
                                    ],
                                    inkColor: granaOnAccentColor(context),
                                    title: primaryCardTitle,
                                    subtitle: primaryDigits,
                                    trailing: primaryCard?.dueDay != null
                                        ? 'Dia ${primaryCard!.dueDay}'
                                        : 'Crédito',
                                    hasBorder: true,
                                    borderColor: Colors.white.withValues(
                                      alpha: 0.24,
                                    ),
                                  ),
                                ),
                              ),
                              // Front stitched leather pocket with curved thumb notch
                              Positioned(
                                bottom: 0,
                                child: CustomPaint(
                                  size: const Size(220, 114),
                                  painter: _LeatherWalletPocketPainter(
                                    topColor: finish.top,
                                    bottomColor: finish.bottom,
                                    stitchColor: finish.stitch,
                                  ),
                                ),
                              ),
                              // Floating tactile "abrir ↗" / "fechar ↙" pill button
                              Positioned(
                                bottom: 36,
                                right: 22,
                                child: AnimatedContainer(
                                  duration: GranaMotion.duration(
                                    context,
                                    GranaMotion.fast,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color.lerp(
                                              finish.top,
                                              Colors.white,
                                              0.04,
                                            ) ??
                                            finish.top,
                                        finish.bottom,
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.pill,
                                    ),
                                    border: Border.all(
                                      color: finish.stitch.withValues(
                                        alpha: 0.55,
                                      ),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.32,
                                        ),
                                        blurRadius: 10,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _isOpen ? 'fechar' : 'abrir',
                                        style: TextStyle(
                                          fontFamily: tokens.uiFontFamily,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: granaOnAccentColor(context),
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      Icon(
                                        _isOpen
                                            ? Icons.south_west_rounded
                                            : Icons.north_east_rounded,
                                        size: 13,
                                        color: granaOnAccentColor(
                                          context,
                                        ).withValues(alpha: 0.88),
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
                const SizedBox(height: GranaSpacing.md),
                // Leather finish swatches (inspired by "Select Leather")
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (idx, item) in finishes.indexed) ...[
                      if (idx > 0) const SizedBox(width: 8),
                      Semantics(
                        button: true,
                        selected: idx == _selectedFinish,
                        label: item.name,
                        child: InkWell(
                          key: Key('wallet_swatch_${item.id}'),
                          onTap: () => setState(() => _selectedFinish = idx),
                          borderRadius: BorderRadius.circular(GranaRadius.pill),
                          child: AnimatedContainer(
                            duration: GranaMotion.duration(
                              context,
                              GranaMotion.fast,
                            ),
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: item.swatch,
                              border: Border.all(
                                color: idx == _selectedFinish
                                    ? scheme.primary
                                    : item.stitch.withValues(alpha: 0.50),
                                width: idx == _selectedFinish ? 2.4 : 1.2,
                              ),
                              boxShadow: idx == _selectedFinish
                                  ? [
                                      BoxShadow(
                                        color: item.swatch.withValues(
                                          alpha: 0.40,
                                        ),
                                        blurRadius: 8,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: idx == _selectedFinish
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 15,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            );

            final summaryColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'CARTEIRA DA TOCA',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: granaSectionEyebrowStyle(
                          scheme,
                          fontFamily: tokens.uiFontFamily,
                        ),
                      ),
                    ),
                    if (widget.onOpenCard != null)
                      Flexible(
                        flex: 0,
                        child: TextButton(
                          onPressed: widget.onOpenCard,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(
                              GranaSpacing.alvoDeToque,
                              GranaSpacing.alvoDeToque,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            tapTargetSize: MaterialTapTargetSize.padded,
                            textStyle: TextStyle(
                              fontFamily: tokens.uiFontFamily,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: Text(
                            'Gerenciar',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: tokens.uiFontFamily,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: GranaSpacing.sm),
                Container(
                  key: const Key('wallet_summary_accounts_card'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(GranaSpacing.md),
                  decoration: BoxDecoration(
                    color: tokens.highContrast
                        ? scheme.surfaceContainer
                        : (isDark
                              ? Colors.white.withValues(alpha: 0.045)
                              : scheme.surfaceContainer),
                    borderRadius: BorderRadius.circular(18),
                    border: tokens.highContrast
                        ? Border.all(color: scheme.outline, width: 1.4)
                        : (isDark
                              ? Border.all(
                                  color: Colors.white.withValues(alpha: 0.06),
                                  width: 0.8,
                                )
                              : null),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Saldo em contas',
                        style: TextStyle(
                          fontFamily: tokens.uiFontFamily,
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      MoneyText(
                        cents: widget.summaryData.balanceCents,
                        hideValues: widget.hideValues,
                        smallCents: true,
                        centsScale: 0.64,
                        centsOpacity: 0.50,
                        style: tokens.valorGrande.copyWith(
                          fontFamily: tokens.brandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Corrente + poupança (fatura separada)',
                        style: TextStyle(
                          fontFamily: tokens.uiFontFamily,
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GranaSpacing.sm),
                Material(
                  color: tokens.highContrast
                      ? scheme.surfaceContainer
                      : (isDark
                            ? Colors.white.withValues(alpha: 0.045)
                            : scheme.surfaceContainer),
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    onTap: widget.onOpenCard,
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      key: const Key('wallet_summary_card_bill_card'),
                      width: double.infinity,
                      constraints: const BoxConstraints(
                        minHeight: GranaSpacing.alvoDeToque,
                      ),
                      padding: const EdgeInsets.all(GranaSpacing.md),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: tokens.highContrast
                            ? Border.all(color: scheme.outline, width: 1.4)
                            : (isDark
                                  ? Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.06,
                                      ),
                                      width: 0.8,
                                    )
                                  : null),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Fatura aberta do cartão',
                                        style: TextStyle(
                                          fontFamily: tokens.uiFontFamily,
                                          fontSize: 12.5,
                                          color: scheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: scheme.primary,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                MoneyText(
                                  cents: widget.summaryData.cardBillCents,
                                  hideValues: widget.hideValues,
                                  smallCents: true,
                                  centsScale: 0.64,
                                  centsOpacity: 0.50,
                                  style: tokens.valorGrande.copyWith(
                                    fontFamily: tokens.brandFontFamily,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.cardSubtitle,
                                  style: TextStyle(
                                    fontFamily: tokens.uiFontFamily,
                                    fontSize: 11.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );

            if (sideBySide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  walletVisual,
                  const SizedBox(width: GranaSpacing.xl),
                  Expanded(child: summaryColumn),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: walletVisual),
                const SizedBox(height: GranaSpacing.lg),
                summaryColumn,
              ],
            );
          },
        ),
    );
  }
}

class _MiniWalletCardFace extends StatelessWidget {
  const _MiniWalletCardFace({
    required this.width,
    required this.height,
    required this.gradientColors,
    required this.inkColor,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.hasBorder = false,
    this.borderColor,
  });

  final double width;
  final double height;
  final List<Color> gradientColors;
  final Color inkColor;
  final String title;
  final String subtitle;
  final String trailing;
  final bool hasBorder;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        border: hasBorder
            ? Border.all(
                color: borderColor ?? scheme.outlineVariant,
                width: 1,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.20),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: tokens.brandFontFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: inkColor,
                  ),
                ),
              ),
              Icon(
                Icons.wifi_rounded,
                size: 14,
                color: inkColor.withValues(alpha: 0.55),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: tokens.uiFontFamily,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: inkColor.withValues(alpha: 0.62),
                    fontFeatures: GranaTokens.tabularFeatures,
                  ),
                ),
              ),
              Text(
                trailing,
                style: TextStyle(
                  fontFamily: tokens.uiFontFamily,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: inkColor.withValues(alpha: 0.52),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LeatherWalletPocketPainter extends CustomPainter {
  const _LeatherWalletPocketPainter({
    required this.topColor,
    required this.bottomColor,
    required this.stitchColor,
  });

  final Color topColor;
  final Color bottomColor;
  final Color stitchColor;

  Path _pocketPath(Size size, {double inset = 0}) {
    final w = size.width;
    final h = size.height;
    final r = 22.0 - inset * 0.6;
    final topY = 14.0 + inset;
    final dipTopY = inset;
    final cx = w / 2;

    return Path()
      ..moveTo(inset, topY + r)
      ..quadraticBezierTo(inset, topY, inset + r, topY)
      ..lineTo(cx - 48, topY)
      ..cubicTo(cx - 34, topY, cx - 32, dipTopY, cx - 18, dipTopY)
      ..lineTo(cx + 18, dipTopY)
      ..cubicTo(cx + 32, dipTopY, cx + 34, topY, cx + 48, topY)
      ..lineTo(w - inset - r, topY)
      ..quadraticBezierTo(w - inset, topY, w - inset, topY + r)
      ..lineTo(w - inset, h - inset - r)
      ..quadraticBezierTo(w - inset, h - inset, w - inset - r, h - inset)
      ..lineTo(inset + r, h - inset)
      ..quadraticBezierTo(inset, h - inset, inset, h - inset - r)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final outer = _pocketPath(size);

    // Leather body fill with warm lighting gradient
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, bottomColor],
      ).createShader(Offset.zero & size);
    canvas.drawPath(outer, bodyPaint);

    // Subtle top edge highlight for tactile leather bevel
    final rimPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawPath(outer, rimPaint);

    // Dashed saddle stitching following the curved leather contour
    final stitchPath = _pocketPath(size, inset: 7.5);
    final stitchPaint = Paint()
      ..color = stitchColor.withValues(alpha: 0.68)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round;

    const dashLen = 5.0;
    const gapLen = 4.5;
    for (final metric in stitchPath.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), stitchPaint);
        distance += dashLen + gapLen;
      }
    }

    // Debossed resting-paca emblem in the center of the leather pocket
    canvas.save();
    canvas.translate(size.width * 0.29, size.height * 0.34);
    final scale = (size.width * 0.29) / 200.0;
    canvas.scale(scale, scale);

    final paca = Path()
      ..moveTo(14, 96)
      ..cubicTo(9, 66, 30, 36, 76, 32)
      ..cubicTo(93, 30, 107, 29, 116, 22)
      ..cubicTo(114, 11, 121, 4, 129, 7)
      ..cubicTo(133, 9, 135, 13, 136, 17)
      ..cubicTo(141, 10, 148, 8, 154, 14)
      ..cubicTo(157, 18, 156, 24, 153, 28)
      ..cubicTo(172, 32, 191, 44, 192, 59)
      ..cubicTo(193, 73, 181, 81, 165, 81)
      ..cubicTo(154, 81, 146, 78, 137, 76)
      ..cubicTo(142, 84, 142, 95, 133, 103)
      ..cubicTo(122, 113, 101, 116, 74, 116)
      ..cubicTo(39, 116, 18, 109, 14, 96)
      ..close();

    // Subtle bottom-edge light catch for debossed effect
    canvas.save();
    canvas.translate(0, 3.5);
    canvas.drawPath(
      paca,
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );
    canvas.restore();

    // Pressed inner cavity
    canvas.drawPath(
      paca,
      Paint()..color = Colors.black.withValues(alpha: 0.24),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LeatherWalletPocketPainter oldDelegate) =>
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor ||
      oldDelegate.stitchColor != stitchColor;
}

/// 2-column visual Bank Cards grid inspired by modern multi-bank card decks.
class BankVisualCardsGrid extends StatelessWidget {
  const BankVisualCardsGrid({
    super.key,
    required this.data,
    required this.month,
    this.syncedCardBills = const [],
    required this.hideValues,
    required this.onSelectBank,
    this.onAddLocalAccount,
  });

  final Dataset data;
  final DateTime month;
  final List<CardBill> syncedCardBills;
  final bool hideValues;
  final ValueChanged<String> onSelectBank;
  final VoidCallback? onAddLocalAccount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final headerTitle = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PATRIMÔNIO POR BANCO',
          style: granaSectionEyebrowStyle(
            scheme,
            fontFamily: tokens.uiFontFamily,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Seus bancos',
          style: textTheme.titleMedium?.copyWith(
            fontFamily: tokens.brandFontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, headerConstraints) {
            return SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: GranaSpacing.sm,
                runSpacing: GranaSpacing.xs,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: headerConstraints.maxWidth,
                    ),
                    child: headerTitle,
                  ),
                  if (onAddLocalAccount != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: headerConstraints.maxWidth,
                      ),
                      child: TextButton.icon(
                        key: const Key('home_add_local_account_button'),
                        onPressed: onAddLocalAccount,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(
                            GranaSpacing.alvoDeToque,
                            GranaSpacing.alvoDeToque,
                          ),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text(
                          'Adicionar conta',
                          softWrap: true,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: GranaSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final twoColumns = constraints.maxWidth >= 320 && textScale < 1.4;
            final spacing = GranaSpacing.md;
            final cardWidth = twoColumns
                ? (constraints.maxWidth - spacing) / 2
                : constraints.maxWidth;

            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final bank in data.banks)
                  SizedBox(
                    width: cardWidth,
                    child: _InteractiveBankVisualCard(
                      bank: bank,
                      bankSummary: summary(
                        data,
                        month,
                        bankId: bank.id,
                        syncedCardBills: syncedCardBills,
                      ),
                      accountCount: data.accounts
                          .where((a) => a.bankId == bank.id)
                          .length,
                      hideValues: hideValues,
                      onTap: () => onSelectBank(bank.id),
                    ),
                  ),
                if (onAddLocalAccount != null)
                  SizedBox(
                    width: twoColumns && data.banks.length.isEven
                        ? constraints.maxWidth
                        : cardWidth,
                    child: _AddBankDashedCard(onTap: onAddLocalAccount!),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _InteractiveBankVisualCard extends StatefulWidget {
  const _InteractiveBankVisualCard({
    required this.bank,
    required this.bankSummary,
    required this.accountCount,
    required this.hideValues,
    required this.onTap,
  });

  final Bank bank;
  final Summary bankSummary;
  final int accountCount;
  final bool hideValues;
  final VoidCallback onTap;

  @override
  State<_InteractiveBankVisualCard> createState() =>
      _InteractiveBankVisualCardState();
}

class _InteractiveBankVisualCardState
    extends State<_InteractiveBankVisualCard> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final base = Color(widget.bank.colorValue);
    final hsl = HSLColor.fromColor(base);
    final lightStop = hsl
        .withLightness((hsl.lightness + 0.10).clamp(0.24, 0.56))
        .withSaturation((hsl.saturation + 0.08).clamp(0.35, 0.85))
        .toColor();
    final darkStop = hsl
        .withLightness((hsl.lightness - 0.14).clamp(0.10, 0.34))
        .toColor();
    final accentGlow = hsl
        .withHue((hsl.hue + 24) % 360)
        .withLightness((hsl.lightness + 0.22).clamp(0.38, 0.72))
        .toColor();

    final needsReconnect =
        widget.bank.connectionStatus == ConnectionStatus.needsReconnect;
    final isExpiring =
        widget.bank.connectionStatus == ConnectionStatus.expiringSoon;
    final compactAccountLabel = widget.accountCount == 1
        ? '1 conta'
        : '${widget.accountCount} contas';

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        duration: GranaMotion.duration(context, GranaMotion.fast),
        scale: _pressed ? 0.97 : (_hovered ? 1.015 : 1.0),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            key: Key('bank_card_${widget.bank.id}'),
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            borderRadius: BorderRadius.circular(20),
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [lightStop, base, darkStop],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: _hovered ? 0.32 : 0.18),
                ),
                boxShadow: [
                  BoxShadow(
                    color: darkStop.withValues(alpha: _hovered ? 0.42 : 0.28),
                    blurRadius: _hovered ? 20 : 12,
                    offset: Offset(0, _hovered ? 10 : 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _BankCardPatternPainter(
                          accentColor: accentGlow,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  widget.bank.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: tokens.brandFontFamily,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.wifi_rounded,
                                size: 15,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          LayoutBuilder(
                            builder: (context, chipRowConstraints) {
                              return SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    CustomPaint(
                                      size: const Size(28, 20),
                                      painter: _EmvChipPainter(
                                        milho: tokens.milho,
                                        brownBase: Color(
                                          GranaTokens.cashBankColor,
                                        ),
                                      ),
                                    ),
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: chipRowConstraints.maxWidth,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: needsReconnect
                                              ? scheme.errorContainer
                                              : (isExpiring
                                                    ? tokens.milho
                                                    : Colors.black.withValues(
                                                        alpha: 0.26,
                                                      )),
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                        ),
                                        child: Text(
                                          needsReconnect
                                              ? 'Reconectar'
                                              : (isExpiring
                                                    ? 'Renovar'
                                                    : compactAccountLabel),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: needsReconnect
                                                ? scheme.onErrorContainer
                                                : (isExpiring
                                                      ? tokens.sobreMilho
                                                      : Colors.white.withValues(
                                                          alpha: 0.92,
                                                        )),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: MoneyText(
                              cents: widget.bankSummary.balanceCents,
                              hideValues: widget.hideValues,
                              smallCents: true,
                              centsScale: 0.68,
                              centsOpacity: 0.84,
                              colorOverride: Colors.white,
                              style: TextStyle(
                                fontFamily: tokens.uiFontFamily,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                fontFeatures: GranaTokens.tabularFeatures,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (widget.bankSummary.cardBillCents > 0)
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 2,
                              runSpacing: 1,
                              children: [
                                Text(
                                  'Fatura',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withValues(alpha: 0.74),
                                  ),
                                ),
                                MoneyText(
                                  cents: widget.bankSummary.cardBillCents,
                                  hideValues: widget.hideValues,
                                  colorOverride: Colors.white.withValues(
                                    alpha: 0.90,
                                  ),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: GranaTokens.tabularFeatures,
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              widget.bank.connectionStatus.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.74),
                              ),
                            ),
                        ],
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
  }
}

class _BankCardPatternPainter extends CustomPainter {
  const _BankCardPatternPainter({required this.accentColor});

  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final glowPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.85, -0.75),
        radius: 1.1,
        colors: [accentColor.withValues(alpha: 0.42), Colors.transparent],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glowPaint);

    final arcPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.09)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14;
    canvas.drawCircle(
      Offset(size.width * 0.95, size.height * 0.85),
      size.width * 0.48,
      arcPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.95, size.height * 0.85),
      size.width * 0.30,
      arcPaint..strokeWidth = 8,
    );
  }

  @override
  bool shouldRepaint(covariant _BankCardPatternPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor;
}

class _EmvChipPainter extends CustomPainter {
  const _EmvChipPainter({
    required this.milho,
    required this.brownBase,
  });

  final Color milho;
  final Color brownBase;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(4.5),
    );
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color.lerp(milho, Colors.white, 0.72)!,
          Color.lerp(milho, Colors.white, 0.42)!,
          Color.lerp(milho, brownBase, 0.48)!,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, fill);

    final line = Paint()
      ..color = Color.lerp(brownBase, Colors.black, 0.25)!.withValues(
        alpha: 0.55,
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    canvas.drawRRect(rrect, line);
    canvas.drawLine(
      Offset(size.width * 0.36, 0),
      Offset(size.width * 0.36, size.height),
      line,
    );
    canvas.drawLine(
      Offset(size.width * 0.64, 0),
      Offset(size.width * 0.64, size.height),
      line,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width * 0.36, size.height * 0.5),
      line,
    );
    canvas.drawLine(
      Offset(size.width * 0.64, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      line,
    );
  }

  @override
  bool shouldRepaint(covariant _EmvChipPainter oldDelegate) =>
      oldDelegate.milho != milho || oldDelegate.brownBase != brownBase;
}

class _AddBankDashedCard extends StatelessWidget {
  const _AddBankDashedCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          constraints: const BoxConstraints(minHeight: 112),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: scheme.outline.withValues(alpha: 0.55),
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.add_rounded,
                  size: 20,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Adicionar uma conta',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 4-tile Bento categories strip (inspired by the "Cômodos" strip in reference 1).
class BentoCategoriesCard extends StatelessWidget {
  const BentoCategoriesCard({
    super.key,
    required this.ranking,
    required this.hideValues,
    required this.onOpenSpending,
    this.onSelectCategory,
  });

  final List<CategoryShare> ranking;
  final bool hideValues;
  final VoidCallback onOpenSpending;
  final ValueChanged<SpendingCategory?>? onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final top = ranking.take(4).toList(growable: false);

    return TocaLuxurySurface(
      padding: const EdgeInsets.all(GranaSpacing.lg),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CATEGORIAS',
                        style: granaSectionEyebrowStyle(
                          scheme,
                          fontFamily: tokens.uiFontFamily,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Onde foi o dinheiro',
                        style: textTheme.titleSmall?.copyWith(
                          fontFamily: tokens.brandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: onOpenSpending,
                  child: const Text('Ver gráficos'),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            if (top.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: GranaSpacing.sm),
                child: Text(
                  'Sem gastos registrados neste mês.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 420 ? 4 : 2;
                  const gap = 10.0;
                  final tileWidth =
                      (constraints.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final item in top)
                        SizedBox(
                          width: tileWidth,
                          child: _BentoCategoryMiniTile(
                            item: item,
                            color: tokens.colorForOptionalCategory(
                              item.category,
                            ),
                            hideValues: hideValues,
                            onTap: onSelectCategory != null
                                ? () => onSelectCategory!(item.category)
                                : onOpenSpending,
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
    );
  }
}

class _BentoCategoryMiniTile extends StatelessWidget {
  const _BentoCategoryMiniTile({
    required this.item,
    required this.color,
    required this.hideValues,
    required this.onTap,
  });

  final CategoryShare item;
  final Color color;
  final bool hideValues;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final label = spendingCategoryLabel(item.category);

    return TocaPressScale(
      pressedScale: 0.955,
      child: Material(
        color: tokens.highContrast
            ? scheme.surfaceContainer
            : (isDark
                  ? Colors.white.withValues(alpha: 0.045)
                  : scheme.surfaceContainer),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: tokens.highContrast
                  ? Border.all(color: scheme.outline, width: 1.4)
                  : (isDark
                        ? Border.all(
                            color: Colors.white.withValues(alpha: 0.06),
                            width: 0.8,
                          )
                        : null),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  height: 54,
                  child: Center(
                    child: CategoryClayIcon(
                      category: item.category,
                      size: 52,
                      fallbackIconSize: 24,
                      fallbackColor: color,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: granaBrandFontFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  formatPercent(item.share, decimals: 0),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: GranaTokens.tabularFeatures,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(GranaRadius.pill),
                  child: SizedBox(
                    height: 4,
                    child: Stack(
                      children: [
                        Container(color: scheme.surfaceContainerHighest),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: 0.08,
                            end: item.share.clamp(0.08, 1.0),
                          ),
                          duration: GranaMotion.duration(
                            context,
                            const Duration(milliseconds: 420),
                          ),
                          curve: Curves.easeOutCubic,
                          builder: (context, factor, _) => FractionallySizedBox(
                            widthFactor: factor,
                            child: Container(color: color),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!hideValues) ...[
                  const SizedBox(height: 6),
                  MoneyText(
                    cents: item.cents,
                    hideValues: false,
                    smallCents: true,
                    centsScale: 0.78,
                    centsOpacity: 0.55,
                    colorOverride: scheme.onSurfaceVariant,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      fontFeatures: GranaTokens.tabularFeatures,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asymmetric Bento row inspired by reference 1: left tall review/organization
/// tile with progress squares + right stacked Paçoca insight & due-date
/// mini-calendar card.
/// Lightweight upcoming credit-card bill summary displayed inside the Home
/// Bento calendar card (supports 0, 1, or 2+ upcoming bills cleanly).
class HomeUpcomingBill {
  const HomeUpcomingBill({
    required this.bankId,
    required this.cardName,
    this.lastFourDigits,
    required this.dueDay,
    this.closingDay,
    required this.totalCents,
    required this.isOpen,
  });

  final String bankId;
  final String cardName;
  final String? lastFourDigits;
  final int dueDay;
  final int? closingDay;
  final int totalCents;
  final bool isOpen;

  String get displayLabel => lastFourDigits != null
      ? '$cardName •••• $lastFourDigits'
      : cardName;
}

class BentoAsymmetricHubRow extends StatelessWidget {
  const BentoAsymmetricHubRow({
    super.key,
    required this.pendingReviewGroups,
    required this.totalMonthTransactions,
    required this.summaryData,
    required this.hideValues,
    required this.nextDueDay,
    required this.cardLabel,
    this.upcomingBills = const [],
    required this.onOpenReviewQueue,
    required this.onOpenAssistant,
    required this.onOpenCard,
    this.onOpenBillBank,
  });

  final int pendingReviewGroups;
  final int totalMonthTransactions;
  final Summary summaryData;
  final bool hideValues;
  final int? nextDueDay;
  final String cardLabel;
  final List<HomeUpcomingBill> upcomingBills;
  final VoidCallback onOpenReviewQueue;
  final VoidCallback onOpenAssistant;
  final VoidCallback? onOpenCard;
  final ValueChanged<String>? onOpenBillBank;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    final pacocaMessage = hideValues
        ? 'Seus valores estão ocultos. Toque aqui para conversar com a Paçoca.'
        : summaryData.leftoverCents >= 0
        ? 'O mês segue no azul. Bom ritmo — quer revisar algum gasto com a Paçoca?'
        : 'As saídas passaram das entradas neste mês. Bora ver o que pesou com calma?';

    final filledDots = pendingReviewGroups == 0
        ? 6
        : (6 - pendingReviewGroups).clamp(1, 5);

    final reviewCard = TocaLuxurySurface(
      cardKey: const Key('home_bento_review_card'),
      cornerGlow: true,
      glowAlignment: const Alignment(0.88, -0.82),
      glowColor: pendingReviewGroups == 0 ? tokens.mata : scheme.primary,
      onTap: onOpenReviewQueue,
      padding: const EdgeInsets.all(GranaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A REVISAR',
                style: granaSectionEyebrowStyle(
                  scheme,
                  color: scheme.primary,
                  fontFamily: tokens.uiFontFamily,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              Text(
                pendingReviewGroups == 0
                    ? 'Tudo em dia'
                    : '$pendingReviewGroups pendências',
                style: TextStyle(
                  fontFamily: tokens.brandFontFamily,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                pendingReviewGroups == 0
                    ? '$totalMonthTransactions lançamentos organizados no mês'
                    : 'Estabelecimentos aguardando categoria',
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 152),
                child: Row(
                  children: [
                    for (var i = 0; i < 6; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: Container(
                            decoration: BoxDecoration(
                              color: i < filledDots
                                  ? (pendingReviewGroups == 0
                                        ? tokens.mata.withValues(alpha: 0.24)
                                        : scheme.primary.withValues(
                                            alpha: 0.24,
                                          ))
                                  : scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: i < filledDots
                                    ? (pendingReviewGroups == 0
                                          ? tokens.mata.withValues(alpha: 0.45)
                                          : scheme.primary.withValues(
                                              alpha: 0.45,
                                            ))
                                    : scheme.outlineVariant,
                              ),
                            ),
                            child: i < filledDots
                                ? Center(
                                    child: Icon(
                                      Icons.check_rounded,
                                      size: 11.5,
                                      color: pendingReviewGroups == 0
                                          ? tokens.mata
                                          : scheme.primary,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: GranaSpacing.md),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Abrir fila',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: scheme.primary,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final pacocaCard = TocaLuxurySurface(
      cardKey: const Key('home_pacoca_insight_card'),
      cornerGlow: true,
      glowAlignment: const Alignment(-0.85, -0.78),
      onTap: onOpenAssistant,
      padding: const EdgeInsets.all(GranaSpacing.md),
      child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.primary.withValues(alpha: 0.14),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: const Center(
                      child: PacocaClayArtwork(
                        size: 38,
                        pose: PacocaClayPose.chat,
                        fallbackMood: PacocaMood.portrait,
                      ),
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PAÇOCA',
                          style: granaSectionEyebrowStyle(
                            scheme,
                            fontFamily: tokens.uiFontFamily,
                          ),
                        ),
                        Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: tokens.mata,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                'pronta pra ajudar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.mata,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: GranaSpacing.sm),
              Text(
                pacocaMessage,
                key: const Key('home_pacoca_insight_text'),
                style: tokens.falaPacoca,
              ),
            ],
          ),
    );

    final calendarDueCard = _MiniBinderCalendarCard(
      nextDueDay: nextDueDay,
      cardLabel: cardLabel,
      upcomingBills: upcomingBills,
      hideValues: hideValues,
      onTap: onOpenCard,
      onTapBillBank: onOpenBillBank,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final stackAllVertically =
            (constraints.maxWidth < 460 &&
                (constraints.maxWidth < 340 || textScale >= 1.35)) ||
            (constraints.maxWidth < 680 && textScale >= 1.5);

        if (stackAllVertically) {
          final stackedCalendarDueCard = _MiniBinderCalendarCard(
            nextDueDay: nextDueDay,
            cardLabel: cardLabel,
            upcomingBills: upcomingBills,
            hideValues: hideValues,
            onTap: onOpenCard,
            onTapBillBank: onOpenBillBank,
            expandBody: false,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pacocaCard,
              const SizedBox(height: GranaSpacing.md),
              reviewCard,
              const SizedBox(height: GranaSpacing.md),
              stackedCalendarDueCard,
            ],
          );
        }

        if (constraints.maxWidth < 460) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              pacocaCard,
              const SizedBox(height: GranaSpacing.md),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: reviewCard),
                    const SizedBox(width: GranaSpacing.md),
                    Expanded(child: calendarDueCard),
                  ],
                ),
              ),
            ],
          );
        }

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: reviewCard),
              const SizedBox(width: GranaSpacing.md),
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    pacocaCard,
                    const SizedBox(height: GranaSpacing.md),
                    Expanded(child: calendarDueCard),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MiniBinderCalendarCard extends StatelessWidget {
  const _MiniBinderCalendarCard({
    required this.nextDueDay,
    required this.cardLabel,
    required this.upcomingBills,
    required this.hideValues,
    required this.onTap,
    this.onTapBillBank,
    this.expandBody = true,
  });

  final int? nextDueDay;
  final String cardLabel;
  final List<HomeUpcomingBill> upcomingBills;
  final bool hideValues;
  final VoidCallback? onTap;
  final ValueChanged<String>? onTapBillBank;
  final bool expandBody;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    final hasBills = upcomingBills.isNotEmpty;
    final primaryBill = hasBills ? upcomingBills.first : null;
    final secondaryBill = upcomingBills.length > 1 ? upcomingBills[1] : null;
    final extraBillCount = upcomingBills.length > 2
        ? upcomingBills.length - 2
        : 0;
    final effectiveDueDay = primaryBill?.dueDay ?? nextDueDay;
    final headerText = upcomingBills.length > 1
        ? 'PRÓXIMAS FATURAS'
        : (effectiveDueDay != null ? 'PRÓXIMA FATURA' : 'SEM FATURAS');

    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.055);

    Widget buildBody() {
      if (effectiveDueDay == null) {
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.bedtime_outlined,
                        size: 20,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sem pressa',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: tokens.brandFontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tudo calmo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: GranaSpacing.md),
                child: Text(
                  'Nenhum vencimento previsto',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      // 2+ upcoming bills: show the 2 soonest bills clearly so user stays ahead
      if (primaryBill != null && secondaryBill != null) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1st upcoming bill
                  Row(
                    children: [
                      Container(
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Center(
                          child: Text(
                            'Dia ${primaryBill.dueDay}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: tokens.brandFontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              primaryBill.cardName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: tokens.brandFontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 1),
                            MoneyText(
                              cents: primaryBill.totalCents,
                              hideValues: hideValues,
                              smallCents: true,
                              centsScale: 0.72,
                              centsOpacity: 0.62,
                              style: tokens.valorLinha.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Divider(height: 1, color: dividerColor),
                  const SizedBox(height: 9),
                  // 2nd upcoming bill
                  InkWell(
                    onTap: onTapBillBank != null
                        ? () => onTapBillBank!(secondaryBill.bankId)
                        : onTap,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.07)
                                  : scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Dia ${secondaryBill.dueDay}',
                              style: TextStyle(
                                fontFamily: tokens.brandFontFamily,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  secondaryBill.cardName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                MoneyText(
                                  cents: secondaryBill.totalCents,
                                  hideValues: hideValues,
                                  smallCents: true,
                                  centsScale: 0.74,
                                  centsOpacity: 0.60,
                                  style: tokens.valorLinha.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (extraBillCount > 0) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.065)
                            : scheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                      ),
                      child: Text(
                        extraBillCount == 1
                            ? '+1 fatura no mês'
                            : '+$extraBillCount faturas no mês',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: GranaSpacing.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Ver ${upcomingBills.length} faturas',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }

      // Single upcoming bill: rich due date + real amount + status + aligned CTA
      final billStatus = primaryBill == null
          ? null
          : (primaryBill.isOpen
                ? (primaryBill.closingDay != null
                      ? 'Aberta · fecha dia ${primaryBill.closingDay}'
                      : 'Fatura aberta')
                : 'Fatura fechada');

      return Padding(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 42,
                        minHeight: 42,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Center(
                        child: Text(
                          'Dia $effectiveDueDay',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: tokens.brandFontFamily,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vencimento',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: tokens.brandFontFamily,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            primaryBill?.displayLabel ?? cardLabel,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.25,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (primaryBill != null) ...[
                  const SizedBox(height: 11),
                  Divider(height: 1, color: dividerColor),
                  const SizedBox(height: 9),
                  MoneyText(
                    key: const Key('home_bento_bill_amount'),
                    cents: primaryBill.totalCents,
                    hideValues: hideValues,
                    smallCents: true,
                    centsScale: 0.68,
                    centsOpacity: 0.58,
                    style: tokens.valorGrande.copyWith(
                      fontFamily: tokens.brandFontFamily,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (billStatus != null) ...[
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(
                          alpha: isDark ? 0.14 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 5.5,
                            height: 5.5,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              billStatus,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: isDark && !tokens.highContrast
                                    ? (Color.lerp(
                                            scheme.primary,
                                            Colors.white,
                                            0.28,
                                          ) ??
                                          scheme.primary)
                                    : scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ],
            ),
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(top: GranaSpacing.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Ver fatura',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        TocaLuxurySurface(
          cardKey: const Key('home_bento_bills_card'),
          cornerGlow: true,
          glowAlignment: const Alignment(0.85, 0.85),
          onTap: onTap,
          child: Column(
            mainAxisSize: expandBody ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : scheme.surfaceContainer,
                  border: Border(bottom: BorderSide(color: dividerColor)),
                ),
                child: Center(
                  child: Text(
                    headerText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: granaSectionEyebrowStyle(
                      scheme,
                      fontFamily: tokens.uiFontFamily,
                    ),
                  ),
                ),
              ),
              if (expandBody) Expanded(child: buildBody()) else buildBody(),
            ],
          ),
        ),
        // Two playful calendar binder pins at top edge
        Positioned(
          top: -5,
          left: 24,
          child: _CalendarPin(color: scheme.outline),
        ),
        Positioned(
          top: -5,
          right: 24,
          child: _CalendarPin(color: scheme.outline),
        ),
      ],
    );
  }
}

class _CalendarPin extends StatelessWidget {
  const _CalendarPin({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(GranaRadius.pill),
      ),
    );
  }
}

/// Ultra-clean circular quick actions bar inspired by minimalist fintech
/// surfaces (4 soft circular pill buttons with thin Iconsax icons).
class TocaQuickActionsCard extends StatelessWidget {
  const TocaQuickActionsCard({
    super.key,
    required this.onAddEntry,
    required this.onScanReceipt,
    required this.onOpenReview,
    required this.onOpenConnections,
  });

  final VoidCallback onAddEntry;
  final VoidCallback onScanReceipt;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenConnections;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('home_quick_actions_card'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          Expanded(
            child: _QuickCircleAction(
              actionKey: const Key('home_quick_launch_button'),
              kind: TocaIconKind.plus,
              label: 'Lançar',
              primaryAccent: true,
              onTap: onAddEntry,
            ),
          ),
          Expanded(
            child: _QuickCircleAction(
              kind: TocaIconKind.scan,
              label: 'NFC-e',
              onTap: onScanReceipt,
            ),
          ),
          Expanded(
            child: _QuickCircleAction(
              kind: TocaIconKind.checklist,
              label: 'Revisar',
              onTap: onOpenReview,
            ),
          ),
          Expanded(
            child: _QuickCircleAction(
              kind: TocaIconKind.wallet,
              label: 'Contas',
              onTap: onOpenConnections,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickCircleAction extends StatelessWidget {
  const _QuickCircleAction({
    this.actionKey,
    required this.kind,
    required this.label,
    required this.onTap,
    this.primaryAccent = false,
  });

  final Key? actionKey;
  final TocaIconKind kind;
  final String label;
  final VoidCallback onTap;
  final bool primaryAccent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return TocaPressScale(
      pressedScale: 0.90,
      child: InkWell(
        key: actionKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: primaryAccent
                      ? null
                      : (tokens.highContrast
                            ? scheme.surfaceContainerLow
                            : (isDark
                                  ? Colors.white.withValues(alpha: 0.065)
                                  : scheme.surfaceContainerLowest)),
                  gradient: primaryAccent
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            tokens.accentPillStart,
                            tokens.accentPillEnd,
                          ],
                        )
                      : null,
                  shape: BoxShape.circle,
                  border: primaryAccent
                      ? Border.all(
                          color: Colors.white.withValues(
                            alpha: tokens.highContrast ? 0.72 : 0.24,
                          ),
                          width: tokens.highContrast ? 1.5 : 1.0,
                        )
                      : Border.all(
                          color: tokens.highContrast
                              ? scheme.outline
                              : (isDark
                                    ? Colors.white.withValues(alpha: 0.11)
                                    : Colors.black.withValues(alpha: 0.05)),
                          width: tokens.highContrast ? 1.5 : 0.9,
                        ),
                  boxShadow: primaryAccent
                      ? [
                          BoxShadow(
                            color: tokens.accentGlow.withValues(
                              alpha: isDark ? 0.36 : 0.30,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : (isDark
                            ? null
                            : [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.055),
                                  blurRadius: 16,
                                  offset: const Offset(0, 5),
                                ),
                              ]),
                ),
                child: Center(
                  child: TocaIcon(
                    kind,
                    size: 21,
                    color: primaryAccent
                        ? granaOnAccentColor(context)
                        : (isDark
                              ? (Color.lerp(
                                      scheme.primary,
                                      Colors.white,
                                      tokens.highContrast ? 0.25 : 0.35,
                                    ) ??
                                    scheme.primary)
                              : scheme.onSurface),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12,
                  fontWeight: primaryAccent ? FontWeight.w700 : FontWeight.w600,
                  color: primaryAccent
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interactive 3D Clay Paçoca inside the Home Hero card: gently pops in on
/// mount and performs a joyful spring hop + tilt whenever tapped.
class _InteractiveHeroPacoca extends StatefulWidget {
  const _InteractiveHeroPacoca({
    required this.size,
    required this.fallbackMood,
  });

  final double size;
  final PacocaMood fallbackMood;

  @override
  State<_InteractiveHeroPacoca> createState() => _InteractiveHeroPacocaState();
}

class _InteractiveHeroPacocaState extends State<_InteractiveHeroPacoca>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hopController;

  @override
  void initState() {
    super.initState();
    _hopController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void dispose() {
    _hopController.dispose();
    super.dispose();
  }

  void _triggerHop() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _hopController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final entranceDuration = GranaMotion.duration(
      context,
      const Duration(milliseconds: 520),
    );

    final artwork = GestureDetector(
      onTap: _triggerHop,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _hopController,
        builder: (context, child) {
          final v = _hopController.value;
          final hop = math.sin(v * math.pi);
          final tilt = math.sin(v * math.pi * 2) * 0.08 * (1 - v);
          final scale = 1.0 + hop * 0.09;
          return Transform.translate(
            offset: Offset(0, -10.0 * hop),
            child: Transform.rotate(
              angle: tilt,
              child: Transform.scale(scale: scale, child: child),
            ),
          );
        },
        child: SizedBox(
          width: widget.size + 2,
          height: widget.size + 2,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: widget.size * 0.88,
                height: widget.size * 0.88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      tokens.ambientRim.withValues(alpha: 0.28),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              PacocaClayArtwork(
                size: widget.size,
                fallbackMood: widget.fallbackMood,
              ),
            ],
          ),
        ),
      ),
    );

    if (entranceDuration == Duration.zero) return artwork;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.84, end: 1.0),
      duration: entranceDuration,
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: artwork,
    );
  }
}
