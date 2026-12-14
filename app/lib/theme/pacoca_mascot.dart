import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'grana_theme.dart';

/// Interactive animation moods for the refined Paçoca mascot during account
/// creation, security checks, and calm insights (Toca Editorial).
enum PacocaMood {
  /// Welcoming pose perched above a card; tracks directional selection via gaze.
  welcome,

  /// Curious leaning pose tracking email/name/URL text input via [gazeX].
  trackingInput,

  /// Privacy gesture: both paws rise smoothly to cover the eyes on password focus.
  coveringEyes,

  /// Shy one-paw peek when the user reveals the password text.
  peekingPassword,

  /// Holding a glowing emerald-and-gold padlock shield during 2FA / PIN / biometrics.
  securityShield,

  /// Serene horizontal head-shake without drama on validation/code error.
  calmError,

  /// Joyful elastic hop with 3 golden-cream coin dots floating upward on completion.
  celebrating,

  /// Compact framed bust portrait for insight cards and assistant header.
  portrait,
}

/// Official GranaPaCá brand lockup (Option 1 — Geometric "G" Monogram + Paca):
/// Flame Orange squircle badge embracing the negative-space paca profile with
/// its eye and 3 spots, paired with the continuous horizontal `GranaPaCá`
/// wordmark in crisp Light & Dark contrast.
class GranaPacaLogo extends StatelessWidget {
  const GranaPacaLogo({
    super.key,
    this.compact = false,
    this.showTagline = false,
  });

  final bool compact;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brandFamily = GranaTokens.of(context).brandFontFamily;
    final badgeSize = compact ? 30.0 : 46.0;
    final gap = compact ? 9.0 : 13.5;
    final fontSize = compact ? 21.5 : 31.0;

    return Semantics(
      label: showTagline
          ? 'Grana PaCá. Toda a sua grana, pra cá.'
          : 'Grana PaCá',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              RestingPacaMark(size: badgeSize),
              SizedBox(width: gap),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Grana',
                        style: TextStyle(color: scheme.onSurface),
                      ),
                      TextSpan(
                        text: 'PaCá',
                        style: TextStyle(color: scheme.primary),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontFamily: brandFamily,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    letterSpacing: compact ? -0.6 : -0.85,
                    height: 1.05,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (showTagline) ...[
            const SizedBox(height: 6),
            Text(
              'Toda a sua grana, pra cá.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 12 : 14,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Container silhouette modes for rasterizing the GranaPaCá monogram across UI
/// widgets and native platform app icons.
enum GranaPacaIconShape {
  /// Rounded squircle filling the entire square bounds (UI badge & Web icons).
  squircle,

  /// Rounded squircle inset by [GranaPacaMonogramPainter.insetFraction] on a
  /// transparent canvas (Android launcher mipmaps & macOS HIG icons).
  paddedSquircle,

  /// 100% opaque full-bleed square gradient without alpha corners (iOS AppIcon
  /// & Web PWA maskable icons).
  fullBleedOpaque,
}

/// Standalone GranaPaCá squircle badge featuring the geometric "G" monogram
/// embracing the negative-space spotted paca profile.
class RestingPacaMark extends StatelessWidget {
  const RestingPacaMark({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: const CustomPaint(
        painter: GranaPacaMonogramPainter(),
      ),
    );
  }
}

/// Vector painter for the official Option 1 "G + Paca" monogram on a master
/// `256 x 256` coordinate grid, shared identically with `gerar-logo.mjs`.
class GranaPacaMonogramPainter extends CustomPainter {
  const GranaPacaMonogramPainter({
    this.shape = GranaPacaIconShape.squircle,
    this.insetFraction = 0.0,
    this.monogramScale = 1.0,
    this.gradientTopRight = flameTopRight,
    this.gradientBottomLeft = terracotaBottomLeft,
    this.monogramColor = creamAlabaster,
  });

  static const Color flameTopRight = Color(0xFFF25C19);
  static const Color terracotaBottomLeft = Color(0xFFA84C19);
  static const Color creamAlabaster = Color(0xFFFAF8F5);

  final GranaPacaIconShape shape;
  final double insetFraction;
  final double monogramScale;
  final Color gradientTopRight;
  final Color gradientBottomLeft;
  final Color monogramColor;

  /// Builds the positive geometric "G" path (whose inner wall forms the
  /// negative-space paca profile) on the `256 x 256` master grid.
  static Path buildMonogramGPath() {
    return Path()
      ..moveTo(218.95, 125.0)
      // Outer circular arc (R = 91 around 128,128) split into two <180-deg arcs
      // for tight Bezier/conic bounds across Skia and SVG rasterizers.
      ..arcToPoint(
        const Offset(37.0, 128.0),
        radius: const Radius.circular(91.0),
        largeArc: false,
        clockwise: true,
      )
      ..arcToPoint(
        const Offset(198.72, 70.73),
        radius: const Radius.circular(91.0),
        largeArc: false,
        clockwise: true,
      )
      // Clean radial cut inward at -39 deg to inner radius (r = 63.0).
      ..lineTo(176.96, 88.35)
      // Upper-right inner arc counter-clockwise to the back base of the ear.
      ..arcToPoint(
        const Offset(160.45, 74.02),
        radius: const Radius.circular(63.0),
        largeArc: false,
        clockwise: false,
      )
      // Rounded paca ear dome tilted gently up-right directly above the spots.
      ..cubicTo(163.2, 64.5, 158.4, 55.2, 149.8, 55.0)
      ..cubicTo(142.0, 54.8, 137.2, 60.0, 135.6, 65.8)
      // Smooth convex forehead, nasal bridge, and soft rounded snout facing left.
      ..cubicTo(113.5, 65.5, 85.0, 77.5, 67.2, 98.2)
      ..cubicTo(59.6, 107.2, 60.0, 120.2, 69.2, 127.0)
      // Jawline under snout and front neck/chest sweeping down to inner bottom arc.
      ..cubicTo(77.8, 133.0, 91.2, 131.8, 99.4, 137.4)
      ..cubicTo(109.4, 144.4, 109.0, 167.2, 97.5, 183.13)
      // Lower-right inner circular arc (r = 63.0) up to the crossbar underside.
      ..arcToPoint(
        const Offset(187.22, 149.5),
        radius: const Radius.circular(63.0),
        largeArc: false,
        clockwise: false,
      )
      // Horizontal G crossbar underside, left vertical face, and top edge.
      ..lineTo(153.0, 149.5)
      ..lineTo(153.0, 125.0)
      ..close();
  }

  /// Positive circular dots inside the negative-space paca silhouette:
  /// 1 eye `(103.5, 97.5)` + 3 spots `(147.5, 108.5)`, `(132.5, 134.5)`,
  /// `(144.5, 159.0)` on the `256 x 256` master grid.
  static const List<(double, double, double)> pacaEyeAndThreeSpots = [
    (103.5, 97.5, 6.6),
    (147.5, 108.5, 6.3),
    (132.5, 134.5, 6.3),
    (144.5, 159.0, 6.3),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    if (side <= 0) return;

    final dx = (size.width - side) / 2;
    final dy = (size.height - side) / 2;
    final outerRect = Rect.fromLTWH(dx, dy, side, side);

    final inset = shape == GranaPacaIconShape.paddedSquircle
        ? side * insetFraction.clamp(0.0, 0.25)
        : 0.0;
    final badgeRect = outerRect.deflate(inset);

    final bgPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [gradientTopRight, gradientBottomLeft],
      ).createShader(badgeRect);

    if (shape == GranaPacaIconShape.fullBleedOpaque) {
      // Solid base fill guarantees 100% alpha=255 across all edge pixels.
      canvas.drawRect(
        outerRect,
        Paint()
          ..color = gradientBottomLeft
          ..style = PaintingStyle.fill
          ..isAntiAlias = false,
      );
      canvas.drawRect(outerRect, bgPaint..isAntiAlias = false);
    } else {
      final cornerRadius = Radius.circular(badgeRect.width * 0.235);
      canvas.drawRRect(RRect.fromRectAndRadius(badgeRect, cornerRadius), bgPaint);
    }

    final effectiveBox = shape == GranaPacaIconShape.fullBleedOpaque
        ? outerRect
        : badgeRect;
    final glyphSide = effectiveBox.width * monogramScale;
    final scale = glyphSide / 256.0;

    canvas.save();
    canvas.translate(
      effectiveBox.center.dx - glyphSide / 2,
      effectiveBox.center.dy - glyphSide / 2,
    );
    canvas.scale(scale, scale);

    final fgPaint = Paint()
      ..color = monogramColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.drawPath(buildMonogramGPath(), fgPaint);
    for (final (cx, cy, r) in pacaEyeAndThreeSpots) {
      canvas.drawCircle(Offset(cx, cy), r, fgPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant GranaPacaMonogramPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.insetFraction != insetFraction ||
      oldDelegate.monogramScale != monogramScale ||
      oldDelegate.gradientTopRight != gradientTopRight ||
      oldDelegate.gradientBottomLeft != gradientBottomLeft ||
      oldDelegate.monogramColor != monogramColor;
}

/// Interactive animated widget for the 3D Clay Paçoca mascot across onboarding,
/// authentication, security lock, and celebration moments.
///
/// Maps each [PacocaMood] to its dedicated bundled 3D Clay sculpture and
/// drives finite settling animations (directional lean, calm error shake,
/// celebration hop, and security aura) so reduced-motion preferences
/// (`MediaQuery.disableAnimationsOf`) and widget tests (`pumpAndSettle`) work
/// cleanly without infinite tickers.
class AnimatedPacocaMascot extends StatefulWidget {
  const AnimatedPacocaMascot({
    super.key,
    required this.mood,
    this.gazeX = 0.0,
    this.gazeY = 0.0,
    this.securityProgress = 0.0,
    this.errorSignal = 0,
    this.size = 132,
    this.semanticLabel,
  });

  final PacocaMood mood;

  /// Horizontal gaze / lean direction from `-1.0` (left) to `1.0` (right).
  final double gazeX;

  /// Vertical gaze offset from `-1.0` (up) to `1.0` (down).
  final double gazeY;

  /// Progress `0.0..1.0` intensifying the emerald security aura behind the shield.
  final double securityProgress;

  /// Incrementing counter that triggers a calm head-shake pulse when changed.
  final int errorSignal;

  /// Square layout size in logical pixels.
  final double size;

  /// Optional accessibility label; when omitted, defaults to a descriptive
  /// Portuguese state summary for the current [mood].
  final String? semanticLabel;

  @override
  State<AnimatedPacocaMascot> createState() => _AnimatedPacocaMascotState();
}

class _AnimatedPacocaMascotState extends State<AnimatedPacocaMascot>
    with TickerProviderStateMixin {
  late final AnimationController _gazeController;
  late final AnimationController _shakeController;
  late final AnimationController _celebrateController;

  double _fromGazeX = 0;
  double _toGazeX = 0;
  double _fromGazeY = 0;
  double _toGazeY = 0;

  @override
  void initState() {
    super.initState();
    _gazeController = AnimationController(
      vsync: this,
      duration: GranaMotion.lookTrack,
      value: 1,
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: GranaMotion.calmError,
    );
    _celebrateController = AnimationController(
      vsync: this,
      duration: GranaMotion.celebrate,
    );

    _toGazeX = widget.gazeX.clamp(-1.0, 1.0);
    _fromGazeX = _toGazeX;
    _toGazeY = widget.gazeY.clamp(-1.0, 1.0);
    _fromGazeY = _toGazeY;
    if (widget.mood == PacocaMood.celebrating) {
      _celebrateController.value = 1;
    }
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  void didUpdateWidget(covariant AnimatedPacocaMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final clampedX = widget.gazeX.clamp(-1.0, 1.0);
    final clampedY = widget.gazeY.clamp(-1.0, 1.0);
    if (clampedX != _toGazeX || clampedY != _toGazeY) {
      final t = Curves.easeOut.transform(_gazeController.value);
      _fromGazeX = _lerp(_fromGazeX, _toGazeX, t);
      _fromGazeY = _lerp(_fromGazeY, _toGazeY, t);
      _toGazeX = clampedX;
      _toGazeY = clampedY;
      if (disableAnimations) {
        _gazeController.value = 1;
      } else {
        _gazeController.forward(from: 0);
      }
    }

    final shouldShake =
        widget.errorSignal != oldWidget.errorSignal ||
        (widget.mood == PacocaMood.calmError &&
            oldWidget.mood != PacocaMood.calmError);
    if (shouldShake) {
      if (disableAnimations) {
        _shakeController.value = 0;
      } else {
        _shakeController.forward(from: 0);
      }
    }

    if (widget.mood == PacocaMood.celebrating &&
        oldWidget.mood != PacocaMood.celebrating) {
      if (disableAnimations) {
        _celebrateController.value = 1;
      } else {
        _celebrateController.forward(from: 0);
      }
    } else if (widget.mood != PacocaMood.celebrating &&
        oldWidget.mood == PacocaMood.celebrating) {
      _celebrateController.value = 0;
    }
  }

  @override
  void dispose() {
    _gazeController.dispose();
    _shakeController.dispose();
    _celebrateController.dispose();
    super.dispose();
  }

  static String _clayAssetForMood(PacocaMood mood) {
    switch (mood) {
      case PacocaMood.welcome:
      case PacocaMood.portrait:
        return 'assets/clay/pacoca_clay.png';
      case PacocaMood.trackingInput:
      case PacocaMood.calmError:
        return 'assets/clay/pacoca_thinking.png';
      case PacocaMood.coveringEyes:
        return 'assets/clay/pacoca_cover_eyes.png';
      case PacocaMood.peekingPassword:
        return 'assets/clay/pacoca_peek.png';
      case PacocaMood.securityShield:
        return 'assets/clay/pacoca_shield.png';
      case PacocaMood.celebrating:
        return 'assets/clay/pacoca_celebrate.png';
    }
  }

  String get _defaultSemanticLabel {
    if (widget.semanticLabel != null) return widget.semanticLabel!;
    switch (widget.mood) {
      case PacocaMood.welcome:
        return 'Paçoca dando boas-vindas';
      case PacocaMood.trackingInput:
        return 'Paçoca acompanhando o preenchimento';
      case PacocaMood.coveringEyes:
        return 'Paçoca tampando os olhos por privacidade na senha';
      case PacocaMood.peekingPassword:
        return 'Paçoca dando uma espiadinha com uma pata';
      case PacocaMood.securityShield:
        return 'Paçoca segurando um escudo com cadeado';
      case PacocaMood.calmError:
        return 'Paçoca sinalizando calma para revisar os dados';
      case PacocaMood.celebrating:
        return 'Paçoca comemorando com moedinhas';
      case PacocaMood.portrait:
        return 'Retrato da Paçoca';
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final assetPath = _clayAssetForMood(widget.mood);
    final switchDuration = GranaMotion.duration(
      context,
      widget.mood == PacocaMood.peekingPassword
          ? GranaMotion.peek
          : const Duration(milliseconds: 240),
    );
    final secProgress = widget.securityProgress.clamp(0.0, 1.0);

    return Semantics(
      label: _defaultSemanticLabel,
      image: true,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _gazeController,
          _shakeController,
          _celebrateController,
        ]),
        builder: (context, child) {
          final gazeT = Curves.easeOut.transform(_gazeController.value);
          final gx = _lerp(_fromGazeX, _toGazeX, gazeT);
          final gy = _lerp(_fromGazeY, _toGazeY, gazeT);

          final shakeProgress = _shakeController.value;
          final shakeOffset = reducedMotion || shakeProgress == 0
              ? 0.0
              : math.sin(shakeProgress * math.pi * 4) *
                    (1 - shakeProgress) *
                    7.5;

          final celebrateT = widget.mood == PacocaMood.celebrating
              ? _celebrateController.value
              : 0.0;
          final hopCurve = reducedMotion
              ? 0.0
              : math.sin(celebrateT * math.pi);
          final hopY = -9.0 * hopCurve;
          final hopScale = 1.0 + hopCurve * 0.09;

          final leanAngle = reducedMotion
              ? 0.0
              : (gx * 0.085) + (shakeOffset * 0.008);
          final offsetX = reducedMotion ? 0.0 : gx * 4.5 + shakeOffset;
          final offsetY = (reducedMotion ? 0.0 : gy * 2.0) + hopY;

          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                if (widget.mood == PacocaMood.securityShield && secProgress > 0)
                  AnimatedContainer(
                    duration: GranaMotion.duration(
                      context,
                      const Duration(milliseconds: 240),
                    ),
                    width: widget.size * 0.92,
                    height: widget.size * 0.92,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          tokens.mata.withValues(
                            alpha: 0.12 + secProgress * 0.22,
                          ),
                          tokens.mata.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(offsetX, offsetY),
                  child: Transform.rotate(
                    angle: leanAngle,
                    child: Transform.scale(scale: hopScale, child: child),
                  ),
                ),
              ],
            ),
          );
        },
        child: AnimatedSwitcher(
          duration: switchDuration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) {
            final isPeekTransition =
                widget.mood == PacocaMood.coveringEyes ||
                widget.mood == PacocaMood.peekingPassword;
            if (isPeekTransition) {
              return FadeTransition(opacity: anim, child: child);
            }
            return FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                child: child,
              ),
            );
          },
          child: Image.asset(
            assetPath,
            key: ValueKey<String>(assetPath),
            width: widget.size,
            height: widget.size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary.withValues(alpha: 0.14),
              ),
              child: Icon(
                Icons.pets_rounded,
                size: widget.size * 0.42,
                color: scheme.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal 5-dot Toca Editorial step indicator (using the brand's spot motif).
class EditorialStepDots extends StatelessWidget {
  const EditorialStepDots({
    super.key,
    required this.total,
    required this.currentIndex,
  });

  final int total;
  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Etapa ${currentIndex + 1} de $total',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < total; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            AnimatedContainer(
              duration: GranaMotion.duration(context, GranaMotion.fast),
              width: i == currentIndex ? 18 : 7,
              height: 7,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                color: i == currentIndex
                    ? scheme.primary
                    : i < currentIndex
                    ? scheme.onSurfaceVariant.withValues(alpha: 0.55)
                    : scheme.outlineVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
