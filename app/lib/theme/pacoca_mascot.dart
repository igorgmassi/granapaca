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

/// Option B ("Paca Deitada Evoluída") wordmark + lineless resting spotted paca
/// rendered natively in Flutter with crisp Light & Dark contrast.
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
    final fontSize = compact ? 22.0 : 30.0;
    final pacaW = compact ? 42.0 : 58.0;
    final pacaH = compact ? 25.0 : 34.0;
    final pacaFill = scheme.primary;
    final spotCutout = scheme.surface;

    return Semantics(
      label: showTagline
          ? 'Grana PaCá. Toda a sua grana, pra cá.'
          : 'Grana PaCá',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomLeft,
            children: [
              Padding(
                padding: EdgeInsets.only(top: pacaH * 0.62),
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontFamily: brandFamily,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      height: 1.0,
                    ),
                    children: [
                      TextSpan(
                        text: 'Grana ',
                        style: TextStyle(color: scheme.onSurface),
                      ),
                      TextSpan(
                        text: 'PaCá',
                        style: TextStyle(color: scheme.primary),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                right: compact ? 8 : 12,
                top: 0,
                child: SizedBox(
                  width: pacaW,
                  height: pacaH,
                  child: CustomPaint(
                    painter: _RestingPacaPainter(
                      bodyColor: pacaFill,
                      detailColor: spotCutout,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (showTagline) ...[
            const SizedBox(height: 4),
            Text(
              'Toda a sua grana, pra cá.',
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

/// Standalone Option B resting-paca app mark inside a rounded squircle.
class RestingPacaMark extends StatelessWidget {
  const RestingPacaMark({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final bg = isDark ? scheme.surfaceContainerLow : scheme.primary;
    final fg = isDark ? scheme.primary : scheme.surface;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(size * 0.26),
        border: isDark ? Border.all(color: scheme.outlineVariant) : null,
      ),
      padding: EdgeInsets.all(size * 0.14),
      child: CustomPaint(
        painter: _RestingPacaPainter(bodyColor: fg, detailColor: bg),
      ),
    );
  }
}

class _RestingPacaPainter extends CustomPainter {
  const _RestingPacaPainter({
    required this.bodyColor,
    required this.detailColor,
  });

  final Color bodyColor;
  final Color detailColor;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 200;
    final sy = size.height / 132;
    canvas.save();
    canvas.scale(sx, sy);

    final bodyPaint = Paint()
      ..color = bodyColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Lineless curled resting spotted paca matching docs/design/logo/gerar-logo.mjs.
    final path = Path()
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
    canvas.drawPath(path, bodyPaint);

    final spotPaint = Paint()
      ..color = detailColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    const spots = [
      (48.0, 61.0, 7.2, 4.2, -0.31),
      (71.0, 53.0, 7.8, 4.4, -0.21),
      (95.0, 51.0, 7.2, 4.1, -0.10),
      (42.0, 79.0, 7.6, 4.4, -0.24),
      (67.0, 73.0, 8.2, 4.6, -0.17),
    ];
    for (final (x, y, rx, ry, rot) in spots) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        spotPaint,
      );
      canvas.restore();
    }

    final strokePaint = Paint()
      ..color = detailColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    // Peaceful closed eye arc
    final eye = Path()
      ..moveTo(145, 50)
      ..quadraticBezierTo(154, 57, 163, 50);
    canvas.drawPath(eye, strokePaint);

    // Subtle tucked front paw fold
    final pawFold = Path()
      ..moveTo(96, 99)
      ..cubicTo(110, 99, 124, 93, 131, 82);
    canvas.drawPath(pawFold, strokePaint..strokeWidth = 4.5);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RestingPacaPainter oldDelegate) =>
      oldDelegate.bodyColor != bodyColor ||
      oldDelegate.detailColor != detailColor;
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
