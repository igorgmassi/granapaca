import 'package:material_ui/material_ui.dart';

import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import 'toca_icons.dart';

/// Tactile press-scale wrapper giving buttons, cards, and pills a crisp spring
/// depression when touched without interfering with child tap handlers.
class TocaPressScale extends StatefulWidget {
  const TocaPressScale({
    super.key,
    required this.child,
    this.pressedScale = 0.965,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<TocaPressScale> createState() => _TocaPressScaleState();
}

class _TocaPressScaleState extends State<TocaPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: GranaMotion.duration(
          context,
          const Duration(milliseconds: 120),
        ),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Preserves the platform/OS `MediaQuery.disableAnimations` flag above any
/// in-app "reduce animations" override so the cold-launch intro can still play
/// when the user disables in-app transitions for performance, while honoring
/// OS-level accessibility reduced motion.
class TocaSystemMotionScope extends InheritedWidget {
  const TocaSystemMotionScope({
    super.key,
    required this.systemDisableAnimations,
    required super.child,
  });

  final bool systemDisableAnimations;

  static bool? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<TocaSystemMotionScope>()
        ?.systemDisableAnimations;
  }

  @override
  bool updateShouldNotify(covariant TocaSystemMotionScope oldWidget) =>
      oldWidget.systemDisableAnimations != systemDisableAnimations;
}

/// Broadcasts a reveal epoch from cold-launch overlays (like
/// [TocaLaunchIntroWrapper]) so underlying Home sections can replay their
/// staggered [TocaEntrance] cascade right as the intro dissolves into view.
class TocaRevealEpochScope extends InheritedWidget {
  const TocaRevealEpochScope({
    super.key,
    required this.epoch,
    required super.child,
  });

  final int epoch;

  static int of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<TocaRevealEpochScope>()
            ?.epoch ??
        0;
  }

  @override
  bool updateShouldNotify(covariant TocaRevealEpochScope oldWidget) =>
      oldWidget.epoch != epoch;
}

/// Finite staggered entrance animation (crisp fade-in + fluid directional glide
/// + scale settle) implemented with a single [TweenAnimationBuilder] and
/// [Interval] so zero timers remain pending during widget tests.
///
/// Opacity completes in the first ~42% of the block's window while translation
/// and scale decelerate smoothly over the full duration, making the waterfall
/// rise unmistakably perceptible on tab switches and post-intro reveals.
class TocaEntrance extends StatelessWidget {
  const TocaEntrance({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.durationMs = 500,
    this.slideX = 0,
    this.slideY = 30,
    this.beginScale = 0.945,
    this.curve = Curves.easeOutCubic,
    this.alignment = Alignment.center,
  });

  final Widget child;
  final int delayMs;
  final int durationMs;
  final double slideX;
  final double slideY;
  final double beginScale;
  final Curve curve;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final totalMs = delayMs + durationMs;
    final totalDuration = GranaMotion.duration(
      context,
      Duration(milliseconds: totalMs),
    );
    if (totalDuration == Duration.zero) {
      return child;
    }

    final revealEpoch = TocaRevealEpochScope.of(context);
    final startFraction = totalMs <= 0
        ? 0.0
        : (delayMs / totalMs).clamp(0.0, 0.82);
    final motionCurve = Interval(startFraction, 1.0, curve: curve);
    final opacityEnd = (startFraction + (1.0 - startFraction) * 0.42).clamp(
      startFraction + 0.01,
      1.0,
    );
    final opacityCurve = Interval(
      startFraction,
      opacityEnd,
      curve: Curves.easeOut,
    );

    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(revealEpoch),
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: totalDuration,
      builder: (context, raw, builtChild) {
        final t = motionCurve.transform(raw);
        final opacity = opacityCurve.transform(raw).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(slideX * (1 - t), slideY * (1 - t)),
            child: Transform.scale(
              scale: beginScale + (1 - beginScale) * t,
              alignment: alignment,
              child: builtChild,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Smooth rolling monetary counter animating between cent values on initial
/// mount and period/filter updates while preserving exact [MoneyText] tabular
/// small-cents formatting and [hideValues] masking.
class TocaAnimatedMoneyText extends StatelessWidget {
  const TocaAnimatedMoneyText({
    super.key,
    required this.cents,
    required this.hideValues,
    this.style,
    this.showPlusSign = false,
    this.useUnicodeMinus = false,
    this.colorOverride,
    this.textAlign,
    this.smallCents = true,
    this.centsScale = 0.64,
    this.centsOpacity = 0.62,
    this.duration = const Duration(milliseconds: 500),
    this.animateFromZero = false,
  });

  final int cents;
  final bool hideValues;
  final TextStyle? style;
  final bool showPlusSign;
  final bool useUnicodeMinus;
  final Color? colorOverride;
  final TextAlign? textAlign;
  final bool smallCents;
  final double centsScale;
  final double centsOpacity;
  final Duration duration;
  final bool animateFromZero;

  @override
  Widget build(BuildContext context) {
    if (hideValues) {
      return MoneyText(
        cents: cents,
        hideValues: true,
        style: style,
        showPlusSign: showPlusSign,
        useUnicodeMinus: useUnicodeMinus,
        colorOverride: colorOverride,
        textAlign: textAlign,
        smallCents: smallCents,
        centsScale: centsScale,
        centsOpacity: centsOpacity,
      );
    }

    final animDuration = GranaMotion.duration(context, duration);
    if (animDuration == Duration.zero) {
      return MoneyText(
        cents: cents,
        hideValues: false,
        style: style,
        showPlusSign: showPlusSign,
        useUnicodeMinus: useUnicodeMinus,
        colorOverride: colorOverride,
        textAlign: textAlign,
        smallCents: smallCents,
        centsScale: centsScale,
        centsOpacity: centsOpacity,
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: cents.toDouble()),
      duration: animDuration,
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => MoneyText(
        cents: value.round(),
        hideValues: false,
        style: style,
        showPlusSign: showPlusSign,
        useUnicodeMinus: useUnicodeMinus,
        colorOverride: colorOverride,
        textAlign: textAlign,
        smallCents: smallCents,
        centsScale: centsScale,
        centsOpacity: centsOpacity,
      ),
    );
  }
}

/// Minimalist floating circular action button styled after clean fintech UIs
/// (`<`, `×`, eye, bell, `+`), complete with subtle light-mode drop shadow and
/// tactile spring press scale.
class TocaCircleActionButton extends StatelessWidget {
  const TocaCircleActionButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    this.buttonKey,
    this.primaryAccent = false,
    this.size = 40,
  });

  final Key? buttonKey;
  final String tooltip;
  final VoidCallback? onPressed;
  final Widget icon;
  final bool primaryAccent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return TocaPressScale(
      enabled: onPressed != null,
      pressedScale: 0.90,
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: primaryAccent
                ? null
                : (isDark
                      ? Colors.white.withValues(alpha: 0.075)
                      : Colors.white),
            gradient: primaryAccent
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tokens.accentPillStart, tokens.accentPillEnd],
                  )
                : null,
            shape: BoxShape.circle,
            border: primaryAccent
                ? Border.all(color: Colors.white.withValues(alpha: 0.22))
                : Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.11)
                        : Colors.black.withValues(alpha: 0.055),
                  ),
            boxShadow: primaryAccent
                ? [
                    BoxShadow(
                      color: tokens.accentGlow.withValues(
                        alpha: isDark ? 0.42 : 0.34,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : (isDark
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ]),
          ),
          child: IconButton(
            key: buttonKey,
            tooltip: tooltip,
            onPressed: onPressed,
            constraints: BoxConstraints.tightFor(width: size, height: size),
            padding: EdgeInsets.zero,
            icon: icon,
          ),
        ),
      ),
    );
  }
}

/// Convenience circular close button for bottom sheets and modals.
class TocaCloseCircleButton extends StatelessWidget {
  const TocaCloseCircleButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TocaCircleActionButton(
      tooltip: 'Fechar',
      size: 38,
      onPressed: onPressed ?? () => Navigator.of(context).pop(),
      icon: TocaIcon(TocaIconKind.close, size: 17, color: scheme.onSurface),
    );
  }
}

/// Soft alpha fade mask applied to the top and/or bottom edges of a scrollable
/// viewport so cards dissolve seamlessly into ANY background (solid surfaces,
/// Obsidian ambient copper glows, or behind the floating Liquid Glass dock)
/// without clipping along a hard line.
class TocaScrollFadeEdge extends StatelessWidget {
  const TocaScrollFadeEdge({
    super.key,
    required this.child,
    this.topHeight = 18,
    this.bottomHeight = 22,
    this.color,
  });

  final Widget child;
  final double topHeight;
  final double bottomHeight;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (topHeight <= 0 && bottomHeight <= 0) return child;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (Rect bounds) {
        final h = bounds.height;
        if (h <= 2) {
          return const LinearGradient(
            colors: [Colors.black, Colors.black],
          ).createShader(bounds);
        }
        final topStop = (topHeight / h).clamp(0.0, 0.22);
        final bottomStop = (1.0 - (bottomHeight / h)).clamp(0.78, 1.0);
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [
            0.0,
            if (topStop > 0) topStop,
            if (bottomStop < 1.0) bottomStop,
            1.0,
          ],
          colors: [
            if (topStop > 0) Colors.transparent else Colors.black,
            if (topStop > 0) Colors.black,
            if (bottomStop < 1.0) Colors.black,
            if (bottomStop < 1.0) Colors.transparent else Colors.black,
          ],
        ).createShader(bounds);
      },
      child: child,
    );
  }
}

/// Atmospheric Obsidian & Copper Ambient Glow canvas placed behind the root
/// Scaffold (inspired by luxury fintech UIs: deep obsidian black with a soft
/// volumetric ember light spilling gently from the top).
class TocaAmbientBackdrop extends StatelessWidget {
  const TocaAmbientBackdrop({
    super.key,
    required this.child,
    this.glowIntensity = 1.0,
  });

  final Widget child;
  final double glowIntensity;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final k = glowIntensity.clamp(0.0, 1.4);
    final glowOpacity = tokens.ambientGlowEnabled ? 1.0 : 0.0;
    final fadeDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 300),
    );

    return ColoredBox(
      color: scheme.surface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: glowOpacity,
              duration: fadeDur,
              curve: Curves.easeOutCubic,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isDark) ...[
                    // Primary warm volumetric glow bleeding from top-right
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.32, -1.06),
                          radius: 1.02,
                          stops: const [0.0, 0.34, 0.68, 1.0],
                          colors: [
                            tokens.ambientPrimary.withValues(alpha: 0.38 * k),
                            tokens.ambientMid.withValues(alpha: 0.22 * k),
                            tokens.ambientDeep.withValues(alpha: 0.08 * k),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                    // Secondary subtle rim-light on top-left for depth
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.85, -0.95),
                          radius: 0.72,
                          colors: [
                            tokens.ambientRim.withValues(alpha: 0.14 * k),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    // Whisper-clean ambient wash at the top of light alabaster
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.6, -1.1),
                          radius: 1.0,
                          colors: [
                            tokens.ambientPrimary.withValues(alpha: 0.075 * k),
                            tokens.ambientRim.withValues(alpha: 0.025 * k),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Editorial dark-glass / crisp-alabaster luxury card with optional subtle
/// corner ambient ember glow (like flagship bento tiles) and whisper-fine
/// specular hairline instead of heavy boxed outlines.
class TocaLuxurySurface extends StatelessWidget {
  const TocaLuxurySurface({
    super.key,
    required this.child,
    this.padding,
    this.radius = GranaRadius.bento,
    this.cornerGlow = false,
    this.glowAlignment = const Alignment(0.88, -0.82),
    this.glowColor,
    this.onTap,
    this.cardKey,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final bool cornerGlow;
  final Alignment glowAlignment;
  final Color? glowColor;
  final VoidCallback? onTap;
  final Key? cardKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final accent = glowColor ?? scheme.primary;
    final borderRadius = BorderRadius.circular(radius);
    final showCornerGlow = cornerGlow && isDark && tokens.ambientGlowEnabled;

    Widget content = padding != null
        ? Padding(padding: padding!, child: child)
        : child;

    if (showCornerGlow) {
      content = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: glowAlignment,
                    radius: 1.05,
                    colors: [
                      accent.withValues(alpha: 0.22),
                      accent.withValues(alpha: 0.06),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          content,
        ],
      );
    }

    return DecoratedBox(
      key: cardKey,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.36),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.042),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Material(
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: cornerGlow ? 0.11 : 0.075)
                : Colors.black.withValues(alpha: 0.045),
            width: 0.9,
          ),
        ),
        child: onTap != null
            ? InkWell(onTap: onTap, borderRadius: borderRadius, child: content)
            : content,
      ),
    );
  }
}
