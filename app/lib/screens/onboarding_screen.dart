import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../services/apk_installer.dart';
import '../state/app_state.dart';
import '../state/demo_profiles.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../theme/pacoca_mascot.dart';
import '../widgets/app_update_card.dart';
import '../widgets/toca_motion.dart';

enum _OnboardingStep {
  welcome,
  server,
  login,
  authenticator,
  occupation,
  home,
  transport,
  reviewRules,
  connectBanks,
}

/// Clean, spacious first-access trail ("Trilha até a toca") and reusable
/// profile guide styled in Obsidian & Flame Orange:
/// - Ultra-minimal top bar with back arrow and thick rounded progress pill
/// - Hero moments with free-standing unified 3D Clay Paçoca & speech bubble
/// - Uncluttered full-canvas choice steps where daily-routine options have
///   generous breathing room and right-aligned checkboxes
/// - Bold full-width primary CTA pill anchored at the bottom (RF-08, RF-63).
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    this.profileOnly = false,
    this.apkInstaller,
    this.isWebOverride,
  });

  final bool profileOnly;
  final ApkInstaller? apkInstaller;
  final bool? isWebOverride;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const List<_OnboardingStep> _profileOnlySteps = [
    _OnboardingStep.occupation,
    _OnboardingStep.home,
    _OnboardingStep.transport,
    _OnboardingStep.reviewRules,
  ];

  static const List<_OnboardingStep> _localFirstSteps = [
    _OnboardingStep.welcome,
    _OnboardingStep.occupation,
    _OnboardingStep.home,
    _OnboardingStep.transport,
    _OnboardingStep.reviewRules,
    _OnboardingStep.connectBanks,
  ];

  bool _isLocalFirstMode = true;
  int _index = 0;
  int _direction = 1;

  late Set<ProfileOccupation> _occupations;
  late Set<HomeTrait> _homeTraits;
  late Set<TransportMode> _transportModes;
  final Set<String> _deselectedRuleIds = {};
  bool _demoPasswordPeek = false;
  bool _initialized = false;

  List<_OnboardingStep> get _steps {
    if (widget.profileOnly) return _profileOnlySteps;
    if (_isLocalFirstMode) return _localFirstSteps;
    return _OnboardingStep.values;
  }

  void _selectTrailMode({required bool localFirst}) {
    if (_isLocalFirstMode == localFirst) return;
    setState(() {
      _isLocalFirstMode = localFirst;
      if (_index >= _steps.length) {
        _index = _steps.length - 1;
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final existing = AppScope.of(context).profileAnswers;
      _occupations = {...existing.occupations};
      _homeTraits = {...existing.homeTraits};
      _transportModes = {...existing.transportModes};
      _initialized = true;
      for (final asset in const [
        'assets/clay/pacoca_clay.png',
        'assets/clay/pacoca_thinking.png',
        'assets/clay/pacoca_cover_eyes.png',
        'assets/clay/pacoca_peek.png',
        'assets/clay/pacoca_shield.png',
        'assets/clay/pacoca_celebrate.png',
        'assets/clay/clay_laptop.png',
        'assets/clay/clay_fuel.png',
        'assets/clay/clay_education.png',
        'assets/clay/clay_food.png',
        'assets/clay/clay_no_spend.png',
        'assets/clay/clay_shopping.png',
        'assets/clay/clay_housing.png',
        'assets/clay/clay_health.png',
        'assets/clay/clay_pet.png',
        'assets/clay/clay_gym.png',
        'assets/clay/clay_transport.png',
        'assets/clay/clay_rideshare.png',
        'assets/clay/clay_bus.png',
      ]) {
        precacheImage(AssetImage(asset), context, onError: (_, _) {});
      }
    }
  }

  _OnboardingStep get _currentStep =>
      _steps[_index.clamp(0, _steps.length - 1)];

  ProfileAnswers get _answers => ProfileAnswers(
    occupations: _occupations,
    homeTraits: _homeTraits,
    transportModes: _transportModes,
  );

  List<UserRule> get _candidateRules => buildRulesFromProfile(_answers);

  void _next() {
    if (_index < _steps.length - 1) {
      setState(() {
        _direction = 1;
        _index++;
      });
    }
  }

  void _back() {
    if (_index > 0) {
      setState(() {
        _direction = -1;
        _index--;
      });
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _showAccessibilitySheet(BuildContext context) {
    final state = AppScope.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final scheme = Theme.of(context).colorScheme;
          final tokens = GranaTokens.of(context);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.85,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  GranaSpacing.lg,
                  0,
                  GranaSpacing.lg,
                  GranaSpacing.xl,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Acessibilidade',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontFamily: granaBrandFontFamily,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key(
                            'onboarding_accessibility_close_button',
                          ),
                          tooltip: 'Fechar acessibilidade',
                          constraints: const BoxConstraints(
                            minWidth: GranaSpacing.alvoDeToque,
                            minHeight: GranaSpacing.alvoDeToque,
                          ),
                          onPressed: () => Navigator.of(sheetContext).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: GranaSpacing.sm),
                    Flexible(
                      child: SingleChildScrollView(
                        key: const Key('onboarding_accessibility_sheet'),
                        child: Material(
                          color: scheme.surfaceContainerLow,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              GranaRadius.bento,
                            ),
                            side: BorderSide(
                              color: tokens.highContrast
                                  ? scheme.outline
                                  : scheme.outlineVariant,
                              width: tokens.highContrast ? 1.6 : 1.0,
                            ),
                          ),
                          child: AccessibilityControlsPanel(
                            highContrast: state.highContrast,
                            textScaleFactor: state.textScaleFactor,
                            reduceAnimations: state.reduceAnimations,
                            onHighContrastChanged: state.setHighContrast,
                            onTextScaleChanged: state.setTextScaleFactor,
                            onReduceAnimationsChanged:
                                state.setReduceAnimations,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _skipReviewRules() {
    if (widget.profileOnly) {
      Navigator.of(context).pop();
    } else {
      _next();
    }
  }

  void _applyRulesAndContinue(AppState state) {
    final selected = _candidateRules
        .where((r) => !_deselectedRuleIds.contains(r.id))
        .toList(growable: false);
    state.applyProfileRules(_answers, selected);

    if (widget.profileOnly) {
      Navigator.of(context).pop();
    } else {
      _next();
    }
  }

  static String _occupationClayAsset(ProfileOccupation occ) {
    switch (occ) {
      case ProfileOccupation.remoteWork:
      case ProfileOccupation.developer:
      case ProfileOccupation.designer:
        return 'assets/clay/clay_laptop.png';
      case ProfileOccupation.workVehicle:
      case ProfileOccupation.rideshareDriver:
        return 'assets/clay/clay_fuel.png';
      case ProfileOccupation.studiesAndCourses:
      case ProfileOccupation.student:
      case ProfileOccupation.teacher:
        return 'assets/clay/clay_education.png';
      case ProfileOccupation.mealsAtWork:
        return 'assets/clay/clay_food.png';
      case ProfileOccupation.noWorkExpenses:
        return 'assets/clay/clay_no_spend.png';
    }
  }

  static String _homeTraitClayAsset(HomeTrait trait) {
    switch (trait) {
      case HomeTrait.familyGroceries:
      case HomeTrait.withFamily:
        return 'assets/clay/clay_shopping.png';
      case HomeTrait.quickSoloMeals:
      case HomeTrait.livesAlone:
        return 'assets/clay/clay_housing.png';
      case HomeTrait.continuousHealth:
      case HomeTrait.hasChildren:
        return 'assets/clay/clay_health.png';
      case HomeTrait.petsCare:
      case HomeTrait.hasPets:
        return 'assets/clay/clay_pet.png';
      case HomeTrait.gymAndWellness:
        return 'assets/clay/clay_gym.png';
    }
  }

  static String _transportClayAsset(TransportMode mode) {
    switch (mode) {
      case TransportMode.ownVehicle:
      case TransportMode.carOrMotorcycle:
        return 'assets/clay/clay_transport.png';
      case TransportMode.rideshareApps:
      case TransportMode.rideshare:
        return 'assets/clay/clay_rideshare.png';
      case TransportMode.publicTransit:
        return 'assets/clay/clay_bus.png';
      case TransportMode.noTransportSpend:
      case TransportMode.bikeOrWalk:
        return 'assets/clay/clay_no_spend.png';
    }
  }

  static IconData _occupationIcon(ProfileOccupation occ) {
    switch (occ) {
      case ProfileOccupation.remoteWork:
      case ProfileOccupation.developer:
      case ProfileOccupation.designer:
        return Icons.laptop_mac_rounded;
      case ProfileOccupation.workVehicle:
      case ProfileOccupation.rideshareDriver:
        return Icons.local_gas_station_rounded;
      case ProfileOccupation.studiesAndCourses:
      case ProfileOccupation.student:
      case ProfileOccupation.teacher:
        return Icons.menu_book_rounded;
      case ProfileOccupation.mealsAtWork:
        return Icons.restaurant_rounded;
      case ProfileOccupation.noWorkExpenses:
        return Icons.check_circle_outline_rounded;
    }
  }

  static IconData _homeTraitIcon(HomeTrait trait) {
    switch (trait) {
      case HomeTrait.familyGroceries:
      case HomeTrait.withFamily:
        return Icons.shopping_cart_outlined;
      case HomeTrait.quickSoloMeals:
      case HomeTrait.livesAlone:
        return Icons.bakery_dining_outlined;
      case HomeTrait.continuousHealth:
      case HomeTrait.hasChildren:
        return Icons.medical_services_outlined;
      case HomeTrait.petsCare:
      case HomeTrait.hasPets:
        return Icons.pets_rounded;
      case HomeTrait.gymAndWellness:
        return Icons.fitness_center_rounded;
    }
  }

  static IconData _transportIcon(TransportMode mode) {
    switch (mode) {
      case TransportMode.ownVehicle:
      case TransportMode.carOrMotorcycle:
        return Icons.directions_car_outlined;
      case TransportMode.rideshareApps:
      case TransportMode.rideshare:
        return Icons.local_taxi_outlined;
      case TransportMode.publicTransit:
        return Icons.directions_bus_outlined;
      case TransportMode.noTransportSpend:
      case TransportMode.bikeOrWalk:
        return Icons.home_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final stepNumber = _index + 1;
    final totalSteps = _steps.length;
    final progress = stepNumber / totalSteps;
    final isShortViewport = MediaQuery.sizeOf(context).height < 680;
    final transitionDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 280),
    );
    final reverseDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 130),
    );

    return TocaAmbientBackdrop(
      glowIntensity: _currentStep == _OnboardingStep.welcome ||
              _currentStep == _OnboardingStep.connectBanks
          ? 1.05
          : 0.55,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              // Ultra-minimal top bar: back/close icon + thick rounded glowing
              // Flame Orange progress bar + subtle step counter.
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      10,
                      isShortViewport ? 4 : 10,
                      14,
                      isShortViewport ? 4 : 8,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _back,
                          tooltip: _index == 0 ? 'Fechar' : 'Voltar',
                          constraints: const BoxConstraints(
                            minWidth: GranaSpacing.alvoDeToque,
                            minHeight: GranaSpacing.alvoDeToque,
                          ),
                          icon: Icon(
                            _index == 0
                                ? Icons.close_rounded
                                : Icons.arrow_back_rounded,
                            size: 23,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Semantics(
                            container: true,
                            excludeSemantics: true,
                            label: 'Etapa $stepNumber de $totalSteps',
                            child: Row(
                              children: [
                                Expanded(
                                  child: _ThickProgressBar(
                                    progress: progress,
                                    isDark: isDark,
                                    startColor: tokens.accentPillStart,
                                    endColor: scheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    'Etapa $stepNumber de $totalSteps',
                                    key: const Key('onboarding_step_label'),
                                    maxLines: 2,
                                    style: TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Semantics(
                          button: true,
                          label: 'Controles de acessibilidade',
                          child: IconButton(
                            key: const Key('onboarding_accessibility_button'),
                            onPressed: () => _showAccessibilitySheet(context),
                            tooltip: 'Acessibilidade',
                            constraints: const BoxConstraints(
                              minWidth: GranaSpacing.alvoDeToque,
                              minHeight: GranaSpacing.alvoDeToque,
                            ),
                            icon: Icon(
                              Icons.accessibility_new_rounded,
                              size: 22,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Main breathable canvas — zero heavy outer box or header chrome
              // crowding the alternatives.
              Expanded(
                child: TocaScrollFadeEdge(
                  topHeight: 6,
                  bottomHeight: 16,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          isShortViewport ? 6 : 12,
                          20,
                          20,
                        ),
                        children: [
                          AnimatedSwitcher(
                            duration: transitionDur,
                            reverseDuration: reverseDur,
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            layoutBuilder: (currentChild, previousChildren) =>
                                Stack(
                                  alignment: Alignment.topCenter,
                                  children: [
                                    ...previousChildren,
                                    ?currentChild,
                                  ],
                                ),
                            transitionBuilder: (child, anim) {
                              final isIncoming =
                                  child.key ==
                                  ValueKey<_OnboardingStep>(_currentStep);
                              if (!isIncoming) {
                                return FadeTransition(
                                  opacity: anim,
                                  child: child,
                                );
                              }
                              final slideTween = Tween<Offset>(
                                begin: Offset(_direction * 0.05, 0.01),
                                end: Offset.zero,
                              );
                              return FadeTransition(
                                opacity: CurvedAnimation(
                                  parent: anim,
                                  curve: const Interval(
                                    0.0,
                                    0.65,
                                    curve: Curves.easeOut,
                                  ),
                                ),
                                child: SlideTransition(
                                  position: slideTween.animate(anim),
                                  child: child,
                                ),
                              );
                            },
                            child: KeyedSubtree(
                              key: ValueKey<_OnboardingStep>(_currentStep),
                              child: _buildStepBody(
                                context,
                                state,
                                isDark: isDark,
                                compact: isShortViewport,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Clean full-width bottom CTA bar (Yazio-inspired thumb reach)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      isShortViewport ? 6 : 10,
                      20,
                      isShortViewport ? 10 : 16,
                    ),
                    child: _buildFooter(context, state, compact: isShortViewport),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepBody(
    BuildContext context,
    AppState state, {
    required bool isDark,
    required bool compact,
  }) {
    switch (_currentStep) {
      case _OnboardingStep.welcome:
        return _buildWelcomeStep(context, isDark: isDark, compact: compact);
      case _OnboardingStep.server:
        return _buildServerStep(context, isDark: isDark, compact: compact);
      case _OnboardingStep.login:
        return _buildLoginStep(context, isDark: isDark, compact: compact);
      case _OnboardingStep.authenticator:
        return _buildAuthenticatorStep(
          context,
          isDark: isDark,
          compact: compact,
        );
      case _OnboardingStep.occupation:
        return _buildChoiceStep<ProfileOccupation>(
          context: context,
          title: 'Quais gastos entram na sua rotina de trabalho ou estudo?',
          subtitle: 'Marque só o que faz parte do seu mês.',
          items: ProfileOccupation.quizOptions,
          selected: _occupations,
          labelOf: (item) => item.label,
          descriptionOf: (item) => item.description,
          clayAssetOf: _occupationClayAsset,
          iconOf: _occupationIcon,
          compact: compact,
          onToggle: (item) {
            setState(() {
              if (!_occupations.remove(item)) {
                if (item == ProfileOccupation.noWorkExpenses) {
                  _occupations
                    ..clear()
                    ..add(item);
                } else {
                  _occupations
                    ..remove(ProfileOccupation.noWorkExpenses)
                    ..add(item);
                }
              }
            });
          },
        );
      case _OnboardingStep.home:
        return _buildChoiceStep<HomeTrait>(
          context: context,
          title: 'O que pesa todo mês na rotina da sua casa?',
          subtitle: 'Ajuda o app a reconhecer seus gastos recorrentes.',
          items: HomeTrait.quizOptions,
          selected: _homeTraits,
          labelOf: (item) => item.label,
          descriptionOf: (item) => item.description,
          clayAssetOf: _homeTraitClayAsset,
          iconOf: _homeTraitIcon,
          compact: compact,
          onToggle: (item) {
            setState(() {
              if (!_homeTraits.remove(item)) {
                _homeTraits.add(item);
              }
            });
          },
        );
      case _OnboardingStep.transport:
        return _buildChoiceStep<TransportMode>(
          context: context,
          title: 'Como você gasta com transporte no mês?',
          subtitle:
              'Separa o deslocamento da rotina de corridas ou abastecimentos pontuais.',
          items: TransportMode.quizOptions,
          selected: _transportModes,
          labelOf: (item) => item.label,
          descriptionOf: (item) => item.description,
          clayAssetOf: _transportClayAsset,
          iconOf: _transportIcon,
          compact: compact,
          onToggle: (item) {
            setState(() {
              if (!_transportModes.remove(item)) {
                if (item == TransportMode.noTransportSpend) {
                  _transportModes
                    ..clear()
                    ..add(item);
                } else {
                  _transportModes
                    ..remove(TransportMode.noTransportSpend)
                    ..add(item);
                }
              }
            });
          },
        );
      case _OnboardingStep.reviewRules:
        return _buildReviewRulesStep(
          context,
          state,
          isDark: isDark,
          compact: compact,
        );
      case _OnboardingStep.connectBanks:
        return _buildConnectBanksStep(
          context,
          isDark: isDark,
          compact: compact,
        );
    }
  }

  Widget _buildWelcomeStep(
    BuildContext context, {
    required bool isDark,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    Widget highlightRow({
      required IconData icon,
      required Color accent,
      required String title,
      required String subtitle,
      required int delayMs,
    }) {
      return TocaEntrance(
        delayMs: delayMs,
        durationMs: 360,
        slideY: 14,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 7 : 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : accent.withValues(alpha: 0.12),
                ),
                child: Icon(icon, size: 20, color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                     const SizedBox(height: 1),
                     Text(
                       subtitle,
                       style: TextStyle(
                         fontFamily: granaUiFontFamily,
                         fontSize: 13,
                         color: scheme.onSurfaceVariant,
                         height: 1.32,
                       ),
                     ),
                   ],
                 ),
               ),
             ],
           ),
         ),
       );
     }

    Widget modeOptionCard({
      required Key optionKey,
      required bool selected,
      required IconData icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      String? badgeLabel,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        label: '$title. $subtitle',
        child: TocaPressScale(
          pressedScale: 0.985,
          child: GranaFocusRing(
            borderRadius: BorderRadius.circular(18),
            builder: (context, focused, onFocusChange) => Material(
              color: Colors.transparent,
              child: InkWell(
                key: optionKey,
                onTap: onTap,
                onFocusChange: onFocusChange,
                borderRadius: BorderRadius.circular(18),
                child: AnimatedContainer(
                  duration: GranaMotion.duration(context, GranaMotion.fast),
                  constraints: const BoxConstraints(
                    minHeight: GranaSpacing.alvoDeToque,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primary.withValues(
                            alpha: tokens.highContrast
                                ? 0.16
                                : (isDark ? 0.14 : 0.08),
                          )
                        : scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected
                          ? scheme.primary
                          : (tokens.highContrast
                                ? scheme.outline
                                : (isDark
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.black.withValues(alpha: 0.09))),
                      width: selected
                          ? (tokens.highContrast ? 2.4 : 1.6)
                          : (tokens.highContrast ? 1.6 : 1.0),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected
                              ? scheme.primary.withValues(
                                  alpha: isDark ? 0.22 : 0.14,
                                )
                              : (isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05)),
                        ),
                        child: Icon(
                          icon,
                          size: 19,
                          color: selected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  title,
                                  style: TextStyle(
                                    fontFamily: granaBrandFontFamily,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                if (badgeLabel != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.mata.withValues(
                                        alpha: isDark ? 0.18 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
                                    ),
                                    child: Text(
                                      badgeLabel,
                                      style: TextStyle(
                                        fontFamily: granaBrandFontFamily,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.mata,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 12.8,
                                color: scheme.onSurfaceVariant,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: AnimatedContainer(
                          duration: GranaMotion.duration(
                            context,
                            GranaMotion.fast,
                          ),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected
                                ? scheme.primary
                                : Colors.transparent,
                            border: Border.all(
                              color: selected
                                  ? scheme.primary
                                  : (tokens.highContrast
                                        ? scheme.outline
                                        : (isDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.34,
                                                )
                                              : Colors.black.withValues(
                                                  alpha: 0.28,
                                                ))),
                              width: 1.8,
                            ),
                          ),
                          child: selected
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 14,
                                  color: tokens.highContrast
                                      ? scheme.onPrimary
                                      : Colors.white,
                                )
                              : null,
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

     return Column(
       crossAxisAlignment: CrossAxisAlignment.center,
       children: [
         SizedBox(height: compact ? 2 : 10),
         _FreeStandingPacoca(
           mascotKey: const Key('onboarding_pacoca_mascot'),
           mood: PacocaMood.welcome,
           size: compact ? 104 : 148,
           glowColor: scheme.primary,
         ),
         SizedBox(height: compact ? 6 : 12),
         const GranaPacaLogo(compact: true),
         SizedBox(height: compact ? 10 : 16),
         Text(
           'Boas-vindas ao GranaPaCá',
           textAlign: TextAlign.center,
           style: TextStyle(
             fontFamily: granaBrandFontFamily,
             fontSize: compact ? 23 : 27,
             fontWeight: FontWeight.w800,
             letterSpacing: -0.5,
             height: 1.15,
             color: scheme.onSurface,
           ),
         ),
         const SizedBox(height: 8),
         Text(
           'Sua grana organizada no seu controle, na sua própria máquina e sem julgamentos.',
           textAlign: TextAlign.center,
           style: TextStyle(
             fontFamily: granaUiFontFamily,
             fontSize: 14,
             color: scheme.onSurfaceVariant,
             height: 1.45,
           ),
         ),
         if (!widget.profileOnly) ...[
           SizedBox(height: compact ? 14 : 20),
           Align(
             alignment: Alignment.centerLeft,
             child: Text(
               'COMO VOCÊ QUER COMEÇAR?',
               style: granaSectionEyebrowStyle(
                 scheme,
                 fontFamily: granaUiFontFamily,
               ),
             ),
           ),
           const SizedBox(height: 8),
           modeOptionCard(
             optionKey: const Key('onboarding_mode_local'),
             selected: _isLocalFirstMode,
             icon: Icons.smartphone_rounded,
             title: 'Só neste celular',
             badgeLabel: 'Recomendado',
             subtitle:
                 'Sem servidor, sem Docker, sem login remoto nem 2FA. Seus dados ficam cifrados só neste aparelho.',
             onTap: () => _selectTrailMode(localFirst: true),
           ),
           const SizedBox(height: 10),
           modeOptionCard(
             optionKey: const Key('onboarding_mode_self_hosted'),
             selected: !_isLocalFirstMode,
             icon: Icons.dns_outlined,
             title: 'Conectar a uma instância própria',
             subtitle:
                 'Configure endereço do servidor, login e 2FA para sincronizar com sua própria instância.',
             onTap: () => _selectTrailMode(localFirst: false),
           ),
         ],
         SizedBox(height: compact ? 14 : 22),
         highlightRow(
          icon: Icons.visibility_outlined,
          accent: tokens.mata,
          title: '100% somente leitura',
          subtitle: 'Acompanha gastos e faturas sem nunca movimentar seu saldo.',
          delayMs: 50,
        ),
        highlightRow(
          icon: Icons.auto_awesome_rounded,
          accent: scheme.primary,
          title: 'Calibrado para a sua rotina',
          subtitle:
              'Em 3 perguntas rápidas, o app aprende quais gastos são essenciais.',
          delayMs: 110,
        ),
        highlightRow(
          icon: Icons.science_outlined,
          accent: tokens.milho,
          title: 'Modo demonstração seguro',
          subtitle:
              'Explore livremente com dados fictícios antes de conectar sua instância.',
          delayMs: 170,
        ),
      ],
    );
  }

  Widget _buildServerStep(
    BuildContext context, {
    required bool isDark,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(height: compact ? 4 : 14),
        _PacocaSpeechBubble(
          text: 'Sua instância, suas regras. Nada sai da sua máquina.',
          isDark: isDark,
        ),
        const SizedBox(height: 10),
        _FreeStandingPacoca(
          mascotKey: const Key('onboarding_pacoca_mascot'),
          mood: PacocaMood.trackingInput,
          gazeX: 0.18,
          size: compact ? 98 : 138,
          glowColor: tokens.mata,
        ),
        SizedBox(height: compact ? 12 : 20),
        Text(
          'Endereço do servidor',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: compact ? 22 : 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Na sua instância própria, o app se conecta direto ao seu endereço privado (como Tailscale) sem intermediários.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: scheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
        SizedBox(height: compact ? 16 : 24),
        _MinimalValueTile(
          label: 'URL da instância (modo demo)',
          value: 'https://demo.granapaca.local',
          icon: Icons.dns_outlined,
          monospace: true,
          badgeText: 'TLS seguro',
          badgeColor: tokens.mata,
        ),
      ],
    );
  }

  Widget _buildLoginStep(
    BuildContext context, {
    required bool isDark,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(height: compact ? 2 : 10),
        _PacocaSpeechBubble(
          text: _demoPasswordPeek
              ? 'Ops... só uma espiadinha rápida!'
              : 'Olhos fechados! Sua senha fica só com você.',
          isDark: isDark,
          reserveText: 'Olhos fechados! Sua senha fica só com você.',
        ),
        const SizedBox(height: 10),
        _FreeStandingPacoca(
          mascotKey: const Key('onboarding_pacoca_mascot'),
          mood: _demoPasswordPeek
              ? PacocaMood.peekingPassword
              : PacocaMood.coveringEyes,
          size: compact ? 98 : 138,
          glowColor: scheme.primary,
        ),
        SizedBox(height: compact ? 10 : 18),
        Text(
          'Entrar na instância',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: compact ? 22 : 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Acesso fictício travado para demonstração. Na sua conta real, a senha nunca sai do seu dispositivo.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            color: scheme.onSurfaceVariant,
            height: 1.42,
          ),
        ),
        SizedBox(height: compact ? 14 : 20),
        const _MinimalValueTile(
          label: 'E-mail',
          value: 'bia@demo.local',
          icon: Icons.person_outline_rounded,
        ),
        const SizedBox(height: 10),
        _MinimalValueTile(
          label: 'Senha',
          value: _demoPasswordPeek ? 'demo-ficticia' : '••••••••••••',
          icon: Icons.lock_outline_rounded,
          monospace: true,
          highlighted: _demoPasswordPeek,
        ),
        const SizedBox(height: 14),
        TocaPressScale(
          child: GranaFocusRing(
            borderRadius: BorderRadius.circular(GranaRadius.pill),
            builder: (context, focused, onFocusChange) => Material(
              color: Colors.transparent,
              child: InkWell(
                key: const Key('demo_password_peek_toggle'),
                onTap: () =>
                    setState(() => _demoPasswordPeek = !_demoPasswordPeek),
                onFocusChange: onFocusChange,
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: GranaSpacing.alvoDeToque,
                  ),
                  child: AnimatedContainer(
                    duration: GranaMotion.duration(context, GranaMotion.fast),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _demoPasswordPeek
                          ? scheme.primary.withValues(
                              alpha: isDark ? 0.20 : 0.12,
                            )
                          : (isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.black.withValues(alpha: 0.04)),
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      border: Border.all(
                        color: _demoPasswordPeek
                            ? scheme.primary
                            : (GranaTokens.of(context).highContrast
                                  ? scheme.outline
                                  : scheme.outlineVariant),
                        width: GranaTokens.of(context).highContrast ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _demoPasswordPeek
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 17,
                          color: _demoPasswordPeek
                              ? scheme.primary
                              : scheme.onSurface,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _demoPasswordPeek
                                ? 'Voltar a cobrir os olhos'
                                : 'Ver a espiadinha da Paçoca',
                            style: TextStyle(
                              fontFamily: granaBrandFontFamily,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: _demoPasswordPeek
                                  ? scheme.primary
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
        ),
      ],
    );
  }

  Widget _buildAuthenticatorStep(
    BuildContext context, {
    required bool isDark,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    const digits = ['1', '2', '3', '4', '5', '6'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(height: compact ? 4 : 12),
        _PacocaSpeechBubble(
          text: 'Escudo duplo ativado para proteger sua toca.',
          isDark: isDark,
        ),
        const SizedBox(height: 10),
        _FreeStandingPacoca(
          mascotKey: const Key('onboarding_pacoca_mascot'),
          mood: PacocaMood.securityShield,
          securityProgress: 0.85,
          size: compact ? 98 : 138,
          glowColor: tokens.mata,
        ),
        SizedBox(height: compact ? 12 : 18),
        Text(
          'Autenticador (2FA)',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: compact ? 22 : 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Um código temporário de 6 dígitos garante que só você abre seus dados financeiros.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: scheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
        SizedBox(height: compact ? 18 : 26),
        Row(
          children: [
            for (var i = 0; i < digits.length; i++) ...[
              if (i == 3) const SizedBox(width: 12),
              Expanded(
                child: TocaEntrance(
                  delayMs: i * 40,
                  durationMs: 340,
                  slideY: 12,
                  beginScale: 0.92,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 58),
                    margin: EdgeInsets.only(right: i == 2 || i == 5 ? 0 : 6),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark
                          ? tokens.mata.withValues(alpha: 0.11)
                          : tokens.mata.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tokens.highContrast
                            ? tokens.mata
                            : tokens.mata.withValues(alpha: 0.50),
                        width: tokens.highContrast ? 1.8 : 1.4,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        digits[i],
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.verified_user_rounded, size: 16, color: tokens.mata),
            Text(
              'Código simulado:',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            Text(
              '123 456',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: tokens.mata,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Yazio-inspired spacious choice step: zero mascot crowding the top,
  /// crisp centered question, generous tactile rows with 3D Clay miniatures
  /// on the left and rounded-square checkboxes on the right!
  Widget _buildChoiceStep<T>({
    required BuildContext context,
    required String title,
    required String subtitle,
    required List<T> items,
    required Set<T> selected,
    required String Function(T) labelOf,
    required String Function(T) descriptionOf,
    required String Function(T) clayAssetOf,
    required IconData Function(T) iconOf,
    required bool compact,
    required ValueChanged<T> onToggle,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final ruleCount = _candidateRules.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: compact ? 4 : 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: compact ? 21 : 25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.45,
            height: 1.18,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            color: scheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        SizedBox(height: compact ? 12 : 18),
        for (final (i, item) in items.indexed) ...[
          () {
            final isSelected = selected.contains(item);
            return Semantics(
              button: true,
              checked: isSelected,
              label: '${labelOf(item)}. ${descriptionOf(item)}',
              child: TocaEntrance(
                delayMs: math.min(i * 35, 160),
                durationMs: 320,
                slideY: 12,
                child: TocaPressScale(
                  pressedScale: 0.985,
                  child: GranaFocusRing(
                    borderRadius: BorderRadius.circular(16),
                    builder: (context, focused, onFocusChange) => Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => onToggle(item),
                        onFocusChange: onFocusChange,
                        borderRadius: BorderRadius.circular(16),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: GranaSpacing.alvoDeToque,
                          ),
                          child: AnimatedContainer(
                            duration: GranaMotion.duration(
                              context,
                              GranaMotion.fast,
                            ),
                            curve: Curves.easeOutCubic,
                            padding: EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: compact ? 10 : 12.5,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? scheme.primary.withValues(
                                      alpha: tokens.highContrast
                                          ? 0.16
                                          : (isDark ? 0.16 : 0.09),
                                    )
                                  : scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? scheme.primary
                                    : (tokens.highContrast
                                          ? scheme.outline
                                          : (isDark
                                                ? Colors.white.withValues(
                                                    alpha: 0.14,
                                                  )
                                                : Colors.black.withValues(
                                                    alpha: 0.10,
                                                  ))),
                                width: isSelected
                                    ? (tokens.highContrast ? 2.2 : 1.8)
                                    : (tokens.highContrast ? 1.6 : 1.1),
                              ),
                            ),
                            child: Row(
                              children: [
                                AnimatedContainer(
                                  duration: GranaMotion.duration(
                                    context,
                                    GranaMotion.fast,
                                  ),
                                  width: compact ? 38 : 42,
                                  height: compact ? 38 : 42,
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? scheme.primary.withValues(
                                            alpha: isDark ? 0.20 : 0.12,
                                          )
                                        : (isDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.055,
                                                )
                                              : Colors.black.withValues(
                                                  alpha: 0.04,
                                                )),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Center(
                                    child: Image.asset(
                                      clayAssetOf(item),
                                      width: compact ? 30 : 34,
                                      height: compact ? 30 : 34,
                                      fit: BoxFit.contain,
                                      filterQuality: FilterQuality.medium,
                                      gaplessPlayback: true,
                                      errorBuilder: (_, _, _) => Icon(
                                        iconOf(item),
                                        size: 20,
                                        color: isSelected
                                            ? scheme.primary
                                            : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 13),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        labelOf(item),
                                        style: TextStyle(
                                          fontFamily: granaBrandFontFamily,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurface,
                                          height: 1.22,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        descriptionOf(item),
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: scheme.onSurfaceVariant,
                                          height: 1.32,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                _SquareCheckbox(selected: isSelected),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }(),
          const SizedBox(height: 10),
        ],
        AnimatedSize(
          duration: GranaMotion.duration(context, GranaMotion.fast),
          curve: Curves.easeOutCubic,
          child: ruleCount > 0
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.mata.withValues(
                          alpha: isDark ? 0.15 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: tokens.mata,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '$ruleCount regra(s) inteligente(s) pronta(s)',
                              style: TextStyle(
                                fontFamily: granaBrandFontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: tokens.mata,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildReviewRulesStep(
    BuildContext context,
    AppState state, {
    required bool isDark,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final rules = _candidateRules;
    final activeCount = rules
        .where((r) => !_deselectedRuleIds.contains(r.id))
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: compact ? 4 : 10),
        Text(
          'Revisão das regras',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: compact ? 22 : 26,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Desmarque o que não fizer sentido. Ajustes manuais nas transações nunca são alterados.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            color: scheme.onSurfaceVariant,
            height: 1.42,
          ),
        ),
        if (rules.isNotEmpty) ...[
          const SizedBox(height: 12),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.mata.withValues(alpha: isDark ? 0.16 : 0.10),
                borderRadius: BorderRadius.circular(GranaRadius.pill),
              ),
              child: Text(
                '$activeCount de ${rules.length} ativa(s)',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: tokens.mata,
                ),
              ),
            ),
          ),
        ],
        SizedBox(height: compact ? 14 : 20),
        if (rules.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Nenhuma opção marcada. O app continuará usando as classificações padrão e você pode criar regras quando quiser.',
                  ),
                ),
              ],
            ),
          )
        else
          for (final (i, rule) in rules.indexed) ...[
            () {
              final isChecked = !_deselectedRuleIds.contains(rule.id);
              final matches = state.ruleMatchCount(rule);
              return TocaEntrance(
                delayMs: math.min(i * 40, 200),
                durationMs: 320,
                slideY: 12,
                child: TocaPressScale(
                  pressedScale: 0.985,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: Key('review_rule_${rule.id}'),
                      onTap: () {
                        setState(() {
                          if (isChecked) {
                            _deselectedRuleIds.add(rule.id);
                          } else {
                            _deselectedRuleIds.remove(rule.id);
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: AnimatedOpacity(
                        opacity: isChecked ? 1.0 : 0.55,
                        duration: GranaMotion.duration(
                          context,
                          GranaMotion.fast,
                        ),
                        child: AnimatedContainer(
                          duration: GranaMotion.duration(
                            context,
                            GranaMotion.fast,
                          ),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isChecked
                                ? scheme.primary.withValues(
                                    alpha: isDark ? 0.13 : 0.07,
                                  )
                                : scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isChecked
                                  ? scheme.primary.withValues(alpha: 0.80)
                                  : (isDark
                                        ? Colors.white.withValues(alpha: 0.12)
                                        : Colors.black.withValues(alpha: 0.09)),
                              width: isChecked ? 1.6 : 1.0,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: GranaSpacing.sm,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          rule.name,
                                          style: TextStyle(
                                            fontFamily: granaBrandFontFamily,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                        if (rule.essentiality != null)
                                          EssentialityBadge(
                                            essentiality: rule.essentiality!,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      rule.explanation,
                                      style: TextStyle(
                                        fontSize: 12.8,
                                        color: scheme.onSurfaceVariant,
                                        height: 1.36,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      'Corresponde a $matches '
                                      '${state.isDemoMode ? 'transação(ões) na demo' : 'transação(ões) nos seus dados'}',
                                      style: TextStyle(
                                        fontFamily: granaBrandFontFamily,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: isChecked
                                            ? tokens.mata
                                            : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: _SquareCheckbox(selected: isChecked),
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
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildConnectBanksStep(
    BuildContext context, {
    required bool isDark,
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final activeRulesCount = _candidateRules
        .where((r) => !_deselectedRuleIds.contains(r.id))
        .length;

    Widget bankTile({
      Key? tileKey,
      IconData icon = Icons.account_balance_rounded,
      required String name,
      required String accounts,
      String badgeLabel = 'Pronto',
      required Color accent,
      required int delayMs,
    }) {
      return TocaEntrance(
        delayMs: delayMs,
        durationMs: 360,
        slideY: 14,
        child: Container(
          key: tileKey,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: accent.withValues(alpha: isDark ? 0.35 : 0.25),
              width: 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [accent, accent.withValues(alpha: 0.65)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      accounts,
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.mata.withValues(alpha: isDark ? 0.16 : 0.11),
                  borderRadius: BorderRadius.circular(GranaRadius.pill),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    fontFamily: granaBrandFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.mata,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_isLocalFirstMode) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(height: compact ? 2 : 10),
          _PacocaSpeechBubble(
            text: 'Toca pronta neste celular! Seus dados ficam cifrados só com você.',
            isDark: isDark,
          ),
          const SizedBox(height: 10),
          _FreeStandingPacoca(
            mascotKey: const Key('onboarding_pacoca_mascot'),
            mood: PacocaMood.celebrating,
            securityProgress: 1.0,
            size: compact ? 102 : 144,
            glowColor: tokens.mata,
          ),
          SizedBox(height: compact ? 10 : 16),
          Text(
            'Começar neste celular',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontSize: compact ? 23 : 27,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.45,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Cadastre contas e cartões ou importe extratos CSV e OFX dos bancos brasileiros. Tudo fica salvo com criptografia só neste aparelho.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: granaUiFontFamily,
              fontSize: 13.5,
              color: scheme.onSurfaceVariant,
              height: 1.42,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.mata.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(GranaRadius.pill),
                ),
                child: Text(
                  'Cifrado só neste celular',
                  style: TextStyle(
                    fontFamily: granaBrandFontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.mata,
                  ),
                ),
              ),
              if (activeRulesCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(
                      alpha: isDark ? 0.16 : 0.10,
                    ),
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                  ),
                  child: Text(
                    '$activeRulesCount regra(s) ativa(s)',
                    style: TextStyle(
                      fontFamily: granaBrandFontFamily,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: compact ? 14 : 20),
          bankTile(
            tileKey: const Key('onboarding_local_import_card'),
            icon: Icons.upload_file_rounded,
            name: 'Extratos CSV / OFX e contas locais',
            accounts:
                'Importe extratos de bancos brasileiros ou lance gastos em segundos',
            badgeLabel: 'Local',
            accent: scheme.primary,
            delayMs: 60,
          ),
          const SizedBox(height: 10),
          bankTile(
            tileKey: const Key('onboarding_local_migration_notice'),
            icon: Icons.dns_outlined,
            name: 'Instância própria opcional',
            accounts:
                'Conecte ou migre quando quiser em Configurações > Instância e bancos',
            badgeLabel: 'Opcional',
            accent: tokens.mata,
            delayMs: 120,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(height: compact ? 2 : 10),
        _PacocaSpeechBubble(
          text: 'Toca pronta e aquecida! Bora ver sua grana de perto?',
          isDark: isDark,
        ),
        const SizedBox(height: 10),
        _FreeStandingPacoca(
          mascotKey: const Key('onboarding_pacoca_mascot'),
          mood: PacocaMood.celebrating,
          securityProgress: 1.0,
          size: compact ? 102 : 144,
          glowColor: tokens.mata,
        ),
        SizedBox(height: compact ? 10 : 16),
        Text(
          'Conectar bancos',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: compact ? 23 : 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.45,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Na demonstração, dois bancos fictícios já chegam conectados. Na sua instância, você conecta via Open Finance somente leitura.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 13.5,
            color: scheme.onSurfaceVariant,
            height: 1.42,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.mata.withValues(alpha: isDark ? 0.16 : 0.10),
                borderRadius: BorderRadius.circular(GranaRadius.pill),
              ),
              child: Text(
                'Open Finance · somente leitura',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.mata,
                ),
              ),
            ),
            if (activeRulesCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(GranaRadius.pill),
                ),
                child: Text(
                  '$activeRulesCount regra(s) ativa(s)',
                  style: TextStyle(
                    fontFamily: granaBrandFontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: compact ? 14 : 20),
        bankTile(
          name: 'Banco Aurora',
          accounts: 'Conta corrente, Poupança e Cartão •••• 4821',
          accent: scheme.primary,
          delayMs: 60,
        ),
        const SizedBox(height: 10),
        bankTile(
          name: 'Banco Siriema',
          accounts: 'Conta corrente',
          accent: tokens.mata,
          delayMs: 120,
        ),
      ],
    );
  }

  Widget _buildFullWidthCta({
    required BuildContext context,
    required Key buttonKey,
    required String label,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      label: label,
      child: TocaPressScale(
        pressedScale: 0.975,
        child: GranaFocusRing(
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          onPrimary: true,
          builder: (context, focused, onFocusChange) => DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [tokens.accentPillStart, tokens.accentPillEnd],
              ),
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              border: tokens.highContrast
                  ? Border.all(
                      color: isDark ? scheme.primary : scheme.onSurface,
                      width: 2.0,
                    )
                  : null,
              boxShadow: tokens.highContrast
                  ? null
                  : [
                      BoxShadow(
                        color: tokens.accentGlow.withValues(
                          alpha: isDark ? 0.36 : 0.28,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: buttonKey,
                onTap: onPressed,
                onFocusChange: onFocusChange,
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: double.infinity,
                    minHeight: 52,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    child: Center(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.1,
                          color: granaOnAccentColor(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showLocalMigrationInfoDialog(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Instância própria quando quiser',
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        content: Text(
          'Você pode começar agora 100% neste celular sem servidor nem Docker. '
          'Se decidir subir uma instância própria depois, basta abrir '
          'Configurações > Instância e bancos > Migrar para servidor próprio.',
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 14,
            height: 1.42,
            color: scheme.onSurfaceVariant,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text(
              'Entendi',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(
    BuildContext context,
    AppState state, {
    required bool compact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final step = _currentStep;
    final canSkip =
        step == _OnboardingStep.occupation ||
        step == _OnboardingStep.home ||
        step == _OnboardingStep.transport;

    Widget secondaryLink({
      Key? key,
      required String label,
      required VoidCallback onPressed,
    }) {
      return Padding(
        padding: EdgeInsets.only(top: compact ? 2 : 6),
        child: TextButton(
          key: key,
          onPressed: onPressed,
          style: TextButton.styleFrom(
            minimumSize: const Size(
              GranaSpacing.alvoDeToque,
              GranaSpacing.alvoDeToque,
            ),
            tapTargetSize: MaterialTapTargetSize.padded,
            foregroundColor: scheme.onSurfaceVariant,
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: granaBrandFontFamily,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }

    if (step == _OnboardingStep.reviewRules) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFullWidthCta(
            context: context,
            buttonKey: const Key('onboarding_apply_rules'),
            label: 'Aplicar regras',
            onPressed: () => _applyRulesAndContinue(state),
          ),
          secondaryLink(
            key: const Key('onboarding_skip_button'),
            label: 'Pular por agora',
            onPressed: _skipReviewRules,
          ),
        ],
      );
    }

    if (step == _OnboardingStep.connectBanks) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFullWidthCta(
            context: context,
            buttonKey: const Key('onboarding_finish_button'),
            label: 'Entrar no app',
            onPressed: () => Navigator.of(context).pop(),
          ),
          if (_isLocalFirstMode)
            secondaryLink(
              key: const Key('onboarding_local_migration_link'),
              label: 'Como conectar instância própria depois',
              onPressed: () => _showLocalMigrationInfoDialog(context),
            )
          else
            secondaryLink(
              label: 'Como conectar meus bancos reais',
              onPressed: () =>
                  showServerOnlyDialog(context, 'Conectar banco via Meu Pluggy'),
            ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildFullWidthCta(
          context: context,
          buttonKey: const Key('onboarding_continue_button'),
          label: step == _OnboardingStep.welcome ? 'Vamos lá' : 'Continuar',
          onPressed: _next,
        ),
        if (canSkip)
          secondaryLink(
            key: const Key('onboarding_skip_button'),
            label: 'Pular por agora',
            onPressed: _next,
          ),
        if (step == _OnboardingStep.welcome && (widget.isWebOverride ?? kIsWeb))
          Padding(
            padding: EdgeInsets.only(top: compact ? 2 : 6),
            child: WebApkDownloadShortcut(
              key: const Key('onboarding_web_apk_shortcut'),
              apkInstaller: widget.apkInstaller,
              isWebOverride: true,
            ),
          ),
      ],
    );
  }
}

/// Thick rounded glowing progress pill inspired by modern quiz onboarding
/// headers (single clean bar with subtle top highlight sheen).
class _ThickProgressBar extends StatelessWidget {
  const _ThickProgressBar({
    required this.progress,
    required this.isDark,
    required this.startColor,
    required this.endColor,
  });

  final double progress;
  final bool isDark;
  final Color startColor;
  final Color endColor;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(GranaRadius.pill),
      child: Container(
        height: 11,
        color: isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.09),
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: progress.clamp(0.08, 1.0)),
          duration: GranaMotion.duration(
            context,
            const Duration(milliseconds: 340),
          ),
          curve: Curves.easeOutCubic,
          builder: (context, factor, _) => FractionallySizedBox(
            widthFactor: factor,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [startColor, endColor]),
                borderRadius: BorderRadius.circular(GranaRadius.pill),
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  height: 3.5,
                  margin: const EdgeInsets.fromLTRB(5, 2, 5, 0),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.30),
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Free-standing unified 3D Clay Paçoca resting directly on the canvas with a
/// soft ambient ground shadow (no cramped medallion ring).
class _FreeStandingPacoca extends StatelessWidget {
  const _FreeStandingPacoca({
    required this.mascotKey,
    required this.mood,
    required this.size,
    required this.glowColor,
    this.gazeX = 0.0,
    this.securityProgress = 0.0,
  });

  final Key mascotKey;
  final PacocaMood mood;
  final double size;
  final Color glowColor;
  final double gazeX;
  final double securityProgress;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: size + 24,
      height: size + 8,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            bottom: 0,
            child: Container(
              width: size * 0.72,
              height: 16,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                boxShadow: [
                  BoxShadow(
                    color: (isDark ? Colors.black : glowColor).withValues(
                      alpha: isDark ? 0.55 : 0.16,
                    ),
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
          ),
          AnimatedPacocaMascot(
            key: mascotKey,
            mood: mood,
            gazeX: gazeX,
            securityProgress: securityProgress,
            size: size,
          ),
        ],
      ),
    );
  }
}

/// Clean Yazio-style centered speech bubble with a gentle downward pointer
/// directed at Paçoca. When [reserveText] is set, an invisible sizing ghost
/// reserves the exact height of the longest string so the bubble tail stays
/// locked to the same vertical baseline at any font size or text scale.
class _PacocaSpeechBubble extends StatelessWidget {
  const _PacocaSpeechBubble({
    required this.text,
    required this.isDark,
    this.reserveText,
  });

  final String text;
  final bool isDark;
  final String? reserveText;

  Widget _buildBubbleContent(
    BuildContext context,
    String copy, {
    Key? key,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final bubbleColor = isDark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);

    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor),
          ),
          child: Text(
            copy,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              height: 1.3,
              color: scheme.onSurface,
            ),
          ),
        ),
        CustomPaint(
          size: const Size(16, 8),
          painter: _BubbleTailPainter(color: bubbleColor),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final switcher = AnimatedSwitcher(
      duration: GranaMotion.duration(context, const Duration(milliseconds: 200)),
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.bottomCenter,
        children: [...previousChildren, ?currentChild],
      ),
      transitionBuilder: (child, anim) =>
          FadeTransition(opacity: anim, child: child),
      child: _buildBubbleContent(context, text, key: ValueKey<String>(text)),
    );

    if (reserveText != null) {
      return Stack(
        alignment: Alignment.bottomCenter,
        children: [
          IgnorePointer(
            child: ExcludeSemantics(
              child: Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: _buildBubbleContent(context, reserveText!),
              ),
            ),
          ),
          switcher,
        ],
      );
    }
    return switcher;
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * 0.5, size.height)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter old) => old.color != color;
}

/// Clean single-row value display for locked demo server/login credentials.
class _MinimalValueTile extends StatelessWidget {
  const _MinimalValueTile({
    required this.label,
    required this.value,
    required this.icon,
    this.monospace = false,
    this.badgeText,
    this.badgeColor,
    this.highlighted = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool monospace;
  final String? badgeText;
  final Color? badgeColor;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    return AnimatedContainer(
      duration: GranaMotion.duration(context, GranaMotion.fast),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlighted
              ? scheme.primary.withValues(alpha: 0.70)
              : (isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.09)),
          width: highlighted ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 19,
            color: highlighted ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontFamily: monospace ? 'monospace' : granaBrandFontFamily,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          if (badgeText != null && badgeColor != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
              decoration: BoxDecoration(
                color: badgeColor!.withValues(alpha: isDark ? 0.18 : 0.12),
                borderRadius: BorderRadius.circular(GranaRadius.pill),
              ),
              child: Text(
                badgeText!,
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: badgeColor,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Crisp Yazio-style rounded-square checkbox on the trailing edge of option
/// rows.
class _SquareCheckbox extends StatelessWidget {
  const _SquareCheckbox({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return AnimatedContainer(
      duration: GranaMotion.duration(context, GranaMotion.fast),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: selected ? scheme.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: selected
              ? scheme.primary
              : (tokens.highContrast
                    ? scheme.outline
                    : (isDark
                          ? Colors.white.withValues(alpha: 0.34)
                          : Colors.black.withValues(alpha: 0.28))),
          width: 1.8,
        ),
      ),
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.0,
        duration: GranaMotion.duration(context, const Duration(milliseconds: 160)),
        curve: Curves.easeOutBack,
        child: Icon(
          Icons.check_rounded,
          size: 16,
          color: tokens.highContrast ? scheme.onPrimary : Colors.white,
        ),
      ),
    );
  }
}
