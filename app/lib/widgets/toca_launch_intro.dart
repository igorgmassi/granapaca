import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../theme/grana_theme.dart';
import '../theme/pacoca_mascot.dart';
import 'toca_clay_art.dart';
import 'toca_motion.dart';

/// Playful, money-focused "Imã de Grana" (*Grana pra Cá*) cold-launch intro:
/// - Preloads and decodes both 3D Clay Paçoca textures (`welcome` and
///   `celebrate`) into GPU memory before starting the sequence so the central
///   orb never renders empty or flashes mid-swap.
/// - Gold `R$` coins (spinning in 3D) and emerald `R$` banknotes curve inward
///   along magnetic spiral arcs from the edges straight into the 3D Clay
///   Paçoca orb at an unhurried, readable cadence.
/// - Upon absorption, Paçoca smoothly morphs into her celebratory coin pose
///   with a luminous Flame shockwave and golden sparks.
/// - Smoothly dissolves with depth zoom (`1.0 → 1.07` out, Home `0.965 → 1.0`
///   in) and unmounts completely on completion.
///
/// Keeps [child] mounted underneath from frame 0, uses only finite
/// [AnimationController]s (zero timers), plays even when in-app animations are
/// reduced for performance, and skips automatically only when OS accessibility
/// reduced-motion is active.
class TocaLaunchIntroWrapper extends StatefulWidget {
  const TocaLaunchIntroWrapper({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  State<TocaLaunchIntroWrapper> createState() => _TocaLaunchIntroWrapperState();
}

class _TocaLaunchIntroWrapperState extends State<TocaLaunchIntroWrapper>
    with TickerProviderStateMixin {
  /// Safety cap while waiting for the two 3D Clay PNGs to fetch & decode on
  /// cold web loads; on cache hits or fast local bundles the main animation
  /// begins immediately in 0–1 frames.
  static const _preloadTimeout = Duration(milliseconds: 2600);

  /// Balanced ~2.40s choreography: snappy magnetic money pull (~1.1s) into
  /// Paçoca followed by a generous, readable celebratory reveal (~0.74s hold).
  static const _introDuration = Duration(milliseconds: 2400);

  late final AnimationController _preloadTimeoutController;
  late final AnimationController _controller;

  bool _preloadInitiated = false;
  bool _introStarted = false;
  bool _done = false;
  bool _revealTriggered = false;
  int _revealEpoch = 0;

  bool _welcomeResolved = false;
  bool _celebrateResolved = false;

  ImageStream? _welcomeStream;
  ImageStreamListener? _welcomeListener;
  ImageInfo? _welcomeInfo;

  ImageStream? _celebrateStream;
  ImageStreamListener? _celebrateListener;
  ImageInfo? _celebrateInfo;

  static const _tokens = <_MagnetMoneyToken>[
    _MagnetMoneyToken(
      isCoin: true,
      label: r'R$',
      startOffset: Offset(-152, -138),
      curveBias: -36,
      startRotation: -0.42,
      startT: 0.07,
      endT: 0.45,
      size: 42,
    ),
    _MagnetMoneyToken(
      isCoin: false,
      label: r'R$',
      startOffset: Offset(154, -122),
      curveBias: 38,
      startRotation: 0.38,
      startT: 0.10,
      endT: 0.47,
      size: 48,
    ),
    _MagnetMoneyToken(
      isCoin: true,
      label: r'$',
      startOffset: Offset(-168, 42),
      curveBias: 34,
      startRotation: 0.55,
      startT: 0.13,
      endT: 0.49,
      size: 38,
    ),
    _MagnetMoneyToken(
      isCoin: false,
      label: r'R$',
      startOffset: Offset(164, 62),
      curveBias: -34,
      startRotation: -0.32,
      startT: 0.09,
      endT: 0.48,
      size: 46,
    ),
    _MagnetMoneyToken(
      isCoin: true,
      label: r'R$',
      startOffset: Offset(-28, -196),
      curveBias: 28,
      startRotation: 0.25,
      startT: 0.16,
      endT: 0.51,
      size: 40,
    ),
    _MagnetMoneyToken(
      isCoin: true,
      label: r'$',
      startOffset: Offset(136, 106),
      curveBias: -26,
      startRotation: -0.50,
      startT: 0.12,
      endT: 0.50,
      size: 36,
    ),
    _MagnetMoneyToken(
      isCoin: false,
      label: r'R$',
      startOffset: Offset(-138, 102),
      curveBias: 24,
      startRotation: 0.28,
      startT: 0.18,
      endT: 0.52,
      size: 44,
    ),
  ];

  static const _sparks = <_SparkRay>[
    _SparkRay(angle: -2.6, distance: 80, size: 7.5, isGold: true),
    _SparkRay(angle: -1.9, distance: 88, size: 6.0, isGold: false),
    _SparkRay(angle: -1.1, distance: 78, size: 8.0, isGold: true),
    _SparkRay(angle: -0.4, distance: 86, size: 6.5, isGold: false),
    _SparkRay(angle: 0.35, distance: 82, size: 7.5, isGold: true),
    _SparkRay(angle: 1.05, distance: 84, size: 6.0, isGold: false),
    _SparkRay(angle: 1.85, distance: 76, size: 7.5, isGold: true),
    _SparkRay(angle: 2.55, distance: 86, size: 6.0, isGold: false),
    _SparkRay(angle: 3.05, distance: 74, size: 6.5, isGold: true),
    _SparkRay(angle: -0.05, distance: 92, size: 5.5, isGold: true),
  ];

  @override
  void initState() {
    super.initState();
    _preloadTimeoutController = AnimationController(
      vsync: this,
      duration: _preloadTimeout,
    );
    _preloadTimeoutController.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          mounted &&
          !_done &&
          !_introStarted) {
        _beginMainAnimation(fromSyncCallback: false);
      }
    });

    _controller = AnimationController(
      vsync: this,
      duration: _introDuration,
    );
    _controller.addListener(() {
      if (_introStarted &&
          !_revealTriggered &&
          !_done &&
          mounted &&
          _controller.value >= 0.81) {
        _revealTriggered = true;
        setState(() => _revealEpoch += 1);
      }
    });
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && !_done) {
        _detachImageStreams();
        setState(() {
          if (!_revealTriggered) {
            _revealTriggered = true;
            _revealEpoch += 1;
          }
          _done = true;
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_done) return;
    final systemReduced =
        TocaSystemMotionScope.maybeOf(context) ??
        MediaQuery.disableAnimationsOf(context);
    if (!widget.enabled || systemReduced) {
      _done = true;
      return;
    }
    if (!_preloadInitiated) {
      _preloadInitiated = true;
      _startAssetPreload();
    }
  }

  void _startAssetPreload() {
    final config = createLocalImageConfiguration(
      context,
      size: const Size(94, 94),
    );

    final welcomeStream = AssetImage(
      clayAssetForPacocaPose(PacocaClayPose.welcome),
    ).resolve(config);
    final celebrateStream = AssetImage(
      clayAssetForPacocaPose(PacocaClayPose.celebrate),
    ).resolve(config);

    _welcomeStream = welcomeStream;
    _celebrateStream = celebrateStream;

    _welcomeListener = ImageStreamListener(
      (imageInfo, synchronousCall) {
        if (!mounted || _done) return;
        _welcomeInfo?.dispose();
        _welcomeInfo = imageInfo.clone();
        _welcomeResolved = true;
        _checkAssetsReady(fromSyncCallback: synchronousCall);
      },
      onError: (_, _) {
        if (!mounted || _done) return;
        _welcomeResolved = true;
        _checkAssetsReady(fromSyncCallback: false);
      },
    );

    _celebrateListener = ImageStreamListener(
      (imageInfo, synchronousCall) {
        if (!mounted || _done) return;
        _celebrateInfo?.dispose();
        _celebrateInfo = imageInfo.clone();
        _celebrateResolved = true;
        _checkAssetsReady(fromSyncCallback: synchronousCall);
      },
      onError: (_, _) {
        if (!mounted || _done) return;
        _celebrateResolved = true;
        _checkAssetsReady(fromSyncCallback: false);
      },
    );

    welcomeStream.addListener(_welcomeListener!);
    celebrateStream.addListener(_celebrateListener!);

    if (!_introStarted && !_done) {
      _preloadTimeoutController.forward(from: 0.0);
    }
  }

  void _checkAssetsReady({required bool fromSyncCallback}) {
    if (_introStarted || _done) return;
    if (_welcomeResolved && _celebrateResolved) {
      _beginMainAnimation(fromSyncCallback: fromSyncCallback);
    }
  }

  void _beginMainAnimation({required bool fromSyncCallback}) {
    if (_introStarted || _done || !mounted) return;
    _preloadTimeoutController.stop();
    if (fromSyncCallback) {
      _introStarted = true;
      _controller.forward(from: 0.0);
    } else {
      setState(() => _introStarted = true);
      _controller.forward(from: 0.0);
    }
  }

  void _detachImageStreams() {
    if (_welcomeStream != null && _welcomeListener != null) {
      _welcomeStream!.removeListener(_welcomeListener!);
    }
    if (_celebrateStream != null && _celebrateListener != null) {
      _celebrateStream!.removeListener(_celebrateListener!);
    }
    _welcomeStream = null;
    _welcomeListener = null;
    _celebrateStream = null;
    _celebrateListener = null;
  }

  @override
  void didUpdateWidget(covariant TocaLaunchIntroWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && !_done) {
      _preloadTimeoutController.stop();
      _controller.stop();
      _detachImageStreams();
      setState(() => _done = true);
    }
  }

  @override
  void dispose() {
    _detachImageStreams();
    _welcomeInfo?.dispose();
    _celebrateInfo?.dispose();
    _preloadTimeoutController.dispose();
    _controller.dispose();
    super.dispose();
  }

  double _seg(double raw, double start, double end) {
    if (raw <= start) return 0.0;
    if (raw >= end) return 1.0;
    return (raw - start) / (end - start);
  }

  Widget _buildMascotInsideOrb(double celebrateMorph, bool isCelebrating) {
    final welcomeImage = _welcomeInfo?.image;
    final celebrateImage = _celebrateInfo?.image;

    if (welcomeImage != null && celebrateImage != null) {
      final welcomeOpacity = (1.0 - celebrateMorph).clamp(0.0, 1.0);
      final celebrateOpacity = celebrateMorph.clamp(0.0, 1.0);
      final welcomeScale = lerpDouble(1.0, 0.90, celebrateMorph)!;
      final celebrateScale = lerpDouble(
        0.84,
        1.0,
        Curves.easeOutBack.transform(celebrateMorph),
      )!;

      return SizedBox(
        width: 94,
        height: 94,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (welcomeOpacity > 0.01)
              Opacity(
                opacity: welcomeOpacity,
                child: Transform.scale(
                  scale: welcomeScale,
                  child: RawImage(
                    image: welcomeImage,
                    width: 94,
                    height: 94,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
            if (celebrateOpacity > 0.01)
              Opacity(
                opacity: celebrateOpacity,
                child: Transform.scale(
                  scale: celebrateScale,
                  child: RawImage(
                    image: celebrateImage,
                    width: 94,
                    height: 94,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    // Safety fallback if the preload cap expired before network decode:
    // PacocaClayArtwork uses gaplessPlayback + instant vector frameBuilder so
    // the orb is never empty.
    return PacocaClayArtwork(
      size: 94,
      pose: isCelebrating ? PacocaClayPose.celebrate : PacocaClayPose.welcome,
      fallbackMood: isCelebrating ? PacocaMood.celebrating : PacocaMood.welcome,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final showOverlay = !_done && widget.enabled;

    return AnimatedBuilder(
      animation: Listenable.merge([_preloadTimeoutController, _controller]),
      child: TocaRevealEpochScope(
        epoch: _revealEpoch,
        child: widget.child,
      ),
      builder: (context, homeChild) {
        final raw = _introStarted ? _controller.value : 0.0;
        final preloadBreath = math.sin(
          _preloadTimeoutController.value * math.pi * 2,
        );

        // Smooth depth handoff into the live Home screen (0.81 -> 1.00)
        final exitT = showOverlay
            ? GranaMotion.silkyOut.transform(_seg(raw, 0.81, 1.0))
            : 1.0;
        final overlayOpacity = (1.0 - exitT).clamp(0.0, 1.0);
        final overlayScale = lerpDouble(1.0, 1.07, exitT)!;
        final homeScale = lerpDouble(0.965, 1.0, exitT)!;

        // Centerpiece Paçoca entrance & magnetic charge pulse
        final mascotEnter = Curves.easeOutBack.transform(_seg(raw, 0.0, 0.19));
        final chargeT = _seg(raw, 0.46, 0.72);
        final chargePulse =
            math.sin(chargeT * math.pi) * 0.15 -
            math.sin(chargeT * math.pi * 2) * 0.035;
        final orbScale = (lerpDouble(0.60, 1.0, mascotEnter)! + chargePulse)
            .clamp(0.4, 1.3);
        final celebrateMorph = Curves.easeOutCubic.transform(
          _seg(raw, 0.50, 0.58),
        );
        final isCelebrating = raw >= 0.50;

        // Magnetic field rings & explosion burst
        final fieldT = _seg(raw, 0.06, 0.52);
        final burstT = GranaMotion.silkyOut.transform(_seg(raw, 0.49, 0.81));
        final burstOpacity = raw < 0.49
            ? 0.0
            : ((1.0 - _seg(raw, 0.56, 0.81)) * 0.92).clamp(0.0, 1.0);

        // Brand title & playful caption crossfade
        final titleT = GranaMotion.silkyOut.transform(_seg(raw, 0.06, 0.26));
        final captionT = GranaMotion.silkyOut.transform(_seg(raw, 0.11, 0.30));
        final captionSwapT = Curves.easeOutCubic.transform(
          _seg(raw, 0.49, 0.57),
        );

        final glowRadius = _introStarted
            ? lerpDouble(0.46, 0.94, raw)!
            : (0.44 + preloadBreath * 0.04);
        final glowAlpha = _introStarted
            ? (isDark
                  ? (0.28 + burstOpacity * 0.22)
                  : (0.14 + burstOpacity * 0.12))
            : (isDark
                  ? (0.20 + preloadBreath * 0.04)
                  : (0.10 + preloadBreath * 0.02));

        return Stack(
          fit: StackFit.expand,
          children: [
            Transform.scale(
              scale: homeScale,
              child: homeChild,
            ),
            if (showOverlay)
              IgnorePointer(
              ignoring: overlayOpacity < 0.06,
              child: AbsorbPointer(
                key: const Key('toca_launch_intro_overlay'),
                absorbing: overlayOpacity >= 0.06,
                child: Opacity(
                  opacity: overlayOpacity,
                  child: Transform.scale(
                    scale: overlayScale,
                    child: Material(
                      color: scheme.surface,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Atmospheric warm copper volumetric glow
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  center: const Alignment(0.0, -0.08),
                                  radius: glowRadius,
                                  colors: [
                                    tokens.accentPillStart.withValues(
                                      alpha: glowAlpha.clamp(0.0, 1.0),
                                    ),
                                    tokens.accentPillEnd.withValues(
                                      alpha: isDark ? 0.09 : 0.04,
                                    ),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Centered animation stage (revealed once Paçoca
                          // textures are decoded so the orb is never hollow)
                          if (_introStarted)
                            Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 300,
                                    height: 230,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      clipBehavior: Clip.none,
                                      children: [
                                        // Contracting magnetic pull rings
                                        if (fieldT > 0 && fieldT < 1)
                                          CustomPaint(
                                            size: const Size(240, 240),
                                            painter: _MagneticRingsPainter(
                                              progress: fieldT,
                                              color: scheme.primary,
                                              isDark: isDark,
                                            ),
                                          ),

                                        // Absorption shockwave ring
                                        if (burstOpacity > 0.01)
                                          Transform.scale(
                                            scale: lerpDouble(
                                              0.45,
                                              2.38,
                                              burstT,
                                            )!,
                                            child: Container(
                                              width: 112,
                                              height: 112,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: tokens.accentPillStart
                                                      .withValues(
                                                        alpha:
                                                            burstOpacity * 0.85,
                                                      ),
                                                  width: 2.2,
                                                ),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: tokens.accentGlow
                                                        .withValues(
                                                          alpha:
                                                              burstOpacity *
                                                              0.45,
                                                        ),
                                                    blurRadius: 24,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),

                                        // Radiating golden & flame sparks on impact
                                        if (burstOpacity > 0.01)
                                          for (final ray in _sparks)
                                            Transform.translate(
                                              offset: Offset(
                                                math.cos(ray.angle) *
                                                    ray.distance *
                                                    burstT,
                                                math.sin(ray.angle) *
                                                    ray.distance *
                                                    burstT,
                                              ),
                                              child: Opacity(
                                                opacity: burstOpacity,
                                                child: Container(
                                                  width: ray.size,
                                                  height: ray.size,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: ray.isGold
                                                        ? tokens.milho
                                                        : tokens.accentPillStart,
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: (ray.isGold
                                                                ? tokens.milho
                                                                : tokens
                                                                      .accentGlow)
                                                            .withValues(
                                                              alpha: 0.7,
                                                            ),
                                                        blurRadius: 8,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),

                                        // Flying coins & banknotes pulled into Paçoca
                                        for (final token in _tokens)
                                          _buildFlyingToken(token, raw),

                                        // Center 3D Clay Paçoca orb
                                        Opacity(
                                          opacity: _seg(raw, 0.0, 0.10)
                                              .clamp(0.0, 1.0),
                                          child: Transform.scale(
                                            scale: orbScale,
                                            child: Container(
                                              width: 118,
                                              height: 118,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                gradient: RadialGradient(
                                                  center: const Alignment(
                                                    -0.25,
                                                    -0.25,
                                                  ),
                                                  colors: isDark
                                                      ? [
                                                          tokens.ambientMid
                                                              .withValues(
                                                                alpha: 0.55,
                                                              ),
                                                          scheme
                                                              .surfaceContainerLow,
                                                        ]
                                                      : [
                                                          scheme
                                                              .surfaceContainerLowest,
                                                          scheme
                                                              .primaryContainer,
                                                        ],
                                                ),
                                                border: Border.all(
                                                  color: scheme.primary
                                                      .withValues(
                                                        alpha: isCelebrating
                                                            ? 0.95
                                                            : 0.65,
                                                      ),
                                                  width: isCelebrating
                                                      ? 2.4
                                                      : 1.8,
                                                ),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: tokens.accentGlow
                                                        .withValues(
                                                          alpha: isDark
                                                              ? (0.36 +
                                                                    burstOpacity *
                                                                        0.28)
                                                              : (0.20 +
                                                                    burstOpacity *
                                                                        0.18),
                                                        ),
                                                    blurRadius:
                                                        28 + burstOpacity * 18,
                                                    offset: const Offset(0, 8),
                                                  ),
                                                ],
                                              ),
                                              child: Center(
                                                child: _buildMascotInsideOrb(
                                                  celebrateMorph,
                                                  isCelebrating,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Official brand wordmark
                                  Opacity(
                                    opacity: titleT.clamp(0.0, 1.0),
                                    child: Transform.translate(
                                      offset: Offset(0, 14 * (1 - titleT)),
                                      child: const GranaPacaLogo(compact: false),
                                    ),
                                  ),
                                  const SizedBox(height: 8),

                                  // Smoothly crossfading playful caption
                                  Opacity(
                                    opacity: captionT.clamp(0.0, 1.0),
                                    child: Transform.translate(
                                      offset: Offset(0, 10 * (1 - captionT)),
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Opacity(
                                            opacity: (1.0 - captionSwapT)
                                                .clamp(0.0, 1.0),
                                            child: Transform.translate(
                                              offset: Offset(
                                                0,
                                                -6 * captionSwapT,
                                              ),
                                              child: Text(
                                                'trazendo sua grana pra cá',
                                                style: TextStyle(
                                                  fontFamily: granaUiFontFamily,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                  letterSpacing: 0.2,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                          ),
                                          Opacity(
                                            opacity: captionSwapT.clamp(
                                              0.0,
                                              1.0,
                                            ),
                                            child: Transform.translate(
                                              offset: Offset(
                                                0,
                                                6 * (1.0 - captionSwapT),
                                              ),
                                              child: Text(
                                                'tudo pronto na toca!',
                                                style: TextStyle(
                                                  fontFamily: granaUiFontFamily,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.2,
                                                  color: scheme.primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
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
          ],
        );
      },
    );
  }

  Widget _buildFlyingToken(_MagnetMoneyToken token, double raw) {
    final local = _seg(raw, token.startT, token.endT);
    if (local <= 0.0 || local >= 1.0) {
      return const SizedBox.shrink();
    }

    // Smooth entry pop, lingering visibly before accelerating into center (0, 0)
    final fadeIn = _seg(local, 0.0, 0.16);
    final fadeOut = 1.0 - _seg(local, 0.86, 1.0);
    final opacity = (fadeIn * fadeOut).clamp(0.0, 1.0);

    final pull = Curves.easeInCubic.transform(local);
    final basePos = Offset.lerp(token.startOffset, Offset.zero, pull)!;

    // Gentle perpendicular magnetic spiral curvature
    final len = token.startOffset.distance;
    final perp = len > 0
        ? Offset(-token.startOffset.dy / len, token.startOffset.dx / len)
        : Offset.zero;
    final spiral = perp * (math.sin(local * math.pi) * token.curveBias);
    final pos = basePos + spiral;

    final scale =
        lerpDouble(0.76, 1.05, fadeIn)! * lerpDouble(1.0, 0.24, pull)!;
    final spinY = token.isCoin ? local * math.pi * 3.0 : 0.0;
    final tiltZ = lerpDouble(token.startRotation, 0.0, pull)!;

    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.002)
      ..rotateZ(tiltZ)
      ..rotateY(spinY);

    return Transform.translate(
      offset: pos,
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          child: Transform(
            alignment: Alignment.center,
            transform: matrix,
            child: token.isCoin
                ? _GoldCoinBadge(size: token.size, label: token.label)
                : _EmeraldNoteBadge(width: token.size, label: token.label),
          ),
        ),
      ),
    );
  }
}

class _MagnetMoneyToken {
  const _MagnetMoneyToken({
    required this.isCoin,
    required this.label,
    required this.startOffset,
    required this.curveBias,
    required this.startRotation,
    required this.startT,
    required this.endT,
    required this.size,
  });

  final bool isCoin;
  final String label;
  final Offset startOffset;
  final double curveBias;
  final double startRotation;
  final double startT;
  final double endT;
  final double size;
}

class _SparkRay {
  const _SparkRay({
    required this.angle,
    required this.distance,
    required this.size,
    required this.isGold,
  });

  final double angle;
  final double distance;
  final double size;
  final bool isGold;
}

class _GoldCoinBadge extends StatelessWidget {
  const _GoldCoinBadge({required this.size, required this.label});

  final double size;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final coinRimBase = tokens.highContrast
        ? GranaTokens.highContrastLight.essencial
        : GranaTokens.light.essencial;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(-0.32, -0.34),
          radius: 0.85,
          colors: [
            Color.lerp(tokens.milho, Colors.white, 0.58)!,
            tokens.milho,
            Color.lerp(tokens.milho, coinRimBase, 0.40)!,
          ],
        ),
        border: Border.all(
          color: Color.lerp(tokens.milho, Colors.white, 0.48)!,
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.milho.withValues(alpha: 0.45),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: size * 0.34,
            fontWeight: FontWeight.w900,
            color: tokens.sobreMilho,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _EmeraldNoteBadge extends StatelessWidget {
  const _EmeraldNoteBadge({required this.width, required this.label});

  final double width;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final baseEmerald = tokens.highContrast
        ? GranaTokens.highContrastLight.mata
        : GranaTokens.light.mata;
    final deepEmerald = Color.lerp(baseEmerald, Colors.black, 0.26)!;
    final height = width * 0.58;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [baseEmerald, deepEmerald],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.40),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: tokens.mata.withValues(alpha: 0.36),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.26),
            width: 0.8,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontSize: height * 0.44,
              fontWeight: FontWeight.w800,
              color: granaOnAccentColor(context),
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

class _MagneticRingsPainter extends CustomPainter {
  const _MagneticRingsPainter({
    required this.progress,
    required this.color,
    required this.isDark,
  });

  final double progress;
  final Color color;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = size.shortestSide / 2;

    for (final phase in [0.0, 0.48]) {
      final p = ((progress + phase) % 1.0);
      final r = lerpDouble(maxR, 38.0, Curves.easeInCubic.transform(p))!;
      final alpha = (math.sin(p * math.pi) * (isDark ? 0.28 : 0.20))
          .clamp(0.0, 1.0);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = color.withValues(alpha: alpha);
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MagneticRingsPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.isDark != isDark;
}
