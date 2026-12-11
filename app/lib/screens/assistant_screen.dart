import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../finance/model.dart';
import '../finance/planning_pacoca_engine.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../theme/pacoca_mascot.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import 'onboarding_screen.dart';

/// Opens the Paçoca assistant cleanly for the current viewport:
/// - Compact/mobile (`< 760px`): pushes [PacocaAssistantPage] full-screen so
///   the chat gets maximum vertical breathing room above the composer.
/// - Desktop (`>= 760px`): switches to the dedicated NavigationRail tab (`3`).
Future<void> openPacocaAssistant(BuildContext context, AppState state) {
  if (MediaQuery.sizeOf(context).width >= 760) {
    state.selectTab(3);
    return Future<void>.value();
  }
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => const PacocaAssistantPage()),
  );
}

/// Dedicated full-screen Obsidian & Flame page hosting [AssistantScreen] when
/// launched from the draggable floating Paçoca companion orb or header button.
class PacocaAssistantPage extends StatelessWidget {
  const PacocaAssistantPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    return TocaAmbientBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          toolbarHeight: 62,
          title: Text(
            'Paçoca',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontFamily: granaBrandFontFamily,
              fontWeight: FontWeight.w700,
            ),
          ),
          actions: [
            TocaCircleActionButton(
              tooltip: state.hideValues
                  ? 'Mostrar valores'
                  : 'Esconder valores',
              onPressed: state.toggleHideValues,
              icon: AnimatedSwitcher(
                duration: GranaMotion.duration(context, GranaMotion.fast),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: TocaIcon(
                  state.hideValues ? TocaIconKind.eyeOff : TocaIconKind.eye,
                  key: ValueKey<bool>(state.hideValues),
                  size: 19,
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(width: GranaSpacing.md),
          ],
        ),
        body: Column(
          children: [
            if (state.isDemoMode)
              DemoBanner(
                onExploreGuide: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const OnboardingScreen(profileOnly: false),
                  ),
                ),
              )
            else if (state.isServerMode && state.isOffline)
              OfflineBanner(
                lastSyncedAt: state.lastSyncedAt,
                onRetry: state.syncFromServer,
              ),
            const Expanded(child: AssistantScreen()),
          ],
        ),
      ),
    );
  }
}

/// Paçoca (Assistente) 4th navigation tab: read-only financial chat citing
/// exact periods & numbers, low-confidence suggestion confirmation cards, and
/// BYOK AI provider configuration sheet.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key});

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isTyping = false;
  int _inputLen = 0;
  bool _justReplied = false;
  int _pacocaHopSignal = 0;

  static const _quickPrompts = [
    (key: 'assistant_quick_leftover', text: 'Quanto sobrou este mês?'),
    (key: 'assistant_quick_top_category', text: 'Qual categoria pesou mais?'),
    (key: 'assistant_quick_biggest', text: 'Quais foram meus maiores gastos?'),
    (key: 'assistant_quick_503020', text: 'Como está meu 50/30/20?'),
    (key: 'assistant_quick_subscriptions', text: 'Quais assinaturas tenho?'),
    (
      key: 'assistant_quick_budgets_goals',
      text: 'Como estão meus orçamentos e metas?',
    ),
  ];

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send(AppState state, String rawQuestion) async {
    final question = rawQuestion.trim();
    if (question.isEmpty || state.isAssistantLoading) return;
    setState(() {
      _isTyping = false;
      _inputLen = 0;
      _justReplied = false;
    });
    _inputController.clear();
    await state.askAssistant(question, month: state.selectedMonth);
    if (!mounted) return;
    setState(() {
      _justReplied = true;
      _pacocaHopSignal++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: GranaMotion.duration(context),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _showProviderConfigSheet(
    BuildContext context,
    AppState state,
  ) {
    final messenger = ScaffoldMessenger.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          _AiProviderConfigSheet(state: state, messenger: messenger),
    );
  }

  Future<void> _triggerMonthlyClosing(AppState state) async {
    if (state.isAssistantLoading) return;
    await state.sendMonthlyClosingToPacoca(month: state.selectedMonth);
    if (!mounted) return;
    setState(() {
      _justReplied = true;
      _pacocaHopSignal++;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: GranaMotion.duration(context),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _showPurchaseSimulatorSheet(
    BuildContext context,
    AppState state,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PurchaseSimulatorSheet(state: state),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final pendingSuggestions = state.pendingAssistantSuggestions;

    final isDark = scheme.brightness == Brightness.dark;
    final PacocaClayPose activePose = state.isAssistantLoading || _isTyping
        ? PacocaClayPose.thinking
        : (_justReplied ? PacocaClayPose.celebrate : PacocaClayPose.chat);
    final double tiltBias = _isTyping
        ? ((_inputLen % 8) - 3.5) * 0.015
        : 0.0;
    final String statusSubtitle = state.isAssistantLoading
        ? 'Analisando seus números...'
        : (_isTyping
              ? 'Ouvindo atenta...'
              : (_justReplied
                    ? '${formatMonthYear(state.selectedMonth)} · respondido'
                    : '${formatMonthYear(state.selectedMonth)} · somente leitura'));

    return Column(
      children: [
        // Floating editorial Paçoca header bar with live reactive mascot stage
        TocaEntrance(
          delayMs: 0,
          durationMs: 420,
          slideY: 16,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              GranaSpacing.lg,
              GranaSpacing.md,
              GranaSpacing.lg,
              GranaSpacing.xs,
            ),
            child: TocaLuxurySurface(
              radius: 24,
              cornerGlow: true,
              glowAlignment: const Alignment(-0.88, -0.5),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Tooltip(
                    message: 'Toque na Paçoca!',
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            scheme.primary.withValues(
                              alpha: isDark ? 0.24 : 0.16,
                            ),
                            scheme.primary.withValues(
                              alpha: isDark ? 0.09 : 0.05,
                            ),
                          ],
                        ),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.26),
                        ),
                      ),
                      child: Center(
                        child: AnimatedPacocaClayStage(
                          key: const Key('assistant_pacoca_stage'),
                          pose: activePose,
                          size: 42,
                          hopSignal: _pacocaHopSignal,
                          tiltBias: tiltBias,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pergunte à Paçoca',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelLarge?.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        AnimatedSwitcher(
                          duration: GranaMotion.duration(
                            context,
                            const Duration(milliseconds: 220),
                          ),
                          layoutBuilder: (currentChild, previousChildren) =>
                              Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  ...previousChildren,
                                  ?currentChild,
                                ],
                              ),
                          child: Text(
                            statusSubtitle,
                            key: ValueKey<String>(statusSubtitle),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: (_isTyping || state.isAssistantLoading)
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: (_isTyping || state.isAssistantLoading)
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.xs),
                  TocaPressScale(
                    pressedScale: 0.94,
                    child: TextButton.icon(
                      key: const Key('assistant_provider_config_button'),
                      onPressed: () => _showProviderConfigSheet(context, state),
                      style: TextButton.styleFrom(
                        backgroundColor: isDark
                            ? Colors.white.withValues(alpha: 0.075)
                            : const Color(0xFFF2F2F6),
                        foregroundColor: scheme.onSurface,
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 16),
                      label: Text(
                        state.isServerMode &&
                                state.aiProviderConfig.provider !=
                                    AiProviderKind.none
                            ? state.aiProviderConfig.provider.label
                            : 'Configurar IA',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Chat & suggestions list with smooth top & bottom dissolve edges
        Expanded(
          child: TocaScrollFadeEdge(
            topHeight: 28,
            bottomHeight: 28,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                18,
                GranaSpacing.lg,
                26,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                if (state.isLocalDeviceMode || state.isDemoMode) ...[
                  TocaEntrance(
                    delayMs: 65,
                    durationMs: 440,
                    slideY: 18,
                    child: Container(
                      key: const Key('assistant_local_free_banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.mata.withValues(
                          alpha: isDark ? 0.14 : 0.10,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: tokens.mata.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: tokens.mata.withValues(alpha: 0.18),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.offline_bolt_outlined,
                              size: 15,
                              color: tokens.mata,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Paçoca local ativa · Grátis, sem conta e 100% '
                              'offline. Responde agora mesmo sem precisar pagar '
                              'nem conectar nenhuma conta de IA.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                ],

                // Deterministic Paçoca tools: Monthly Closing & "Cabe no bolso?" Simulator
                Wrap(
                  spacing: GranaSpacing.sm,
                  runSpacing: GranaSpacing.xs,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('pacoca_monthly_closing_button'),
                      onPressed: state.isAssistantLoading
                          ? null
                          : () => _triggerMonthlyClosing(state),
                      icon: const Icon(Icons.summarize_outlined, size: 17),
                      label: const Text('Resumo da Toca (Fechamento)'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('pacoca_purchase_simulator_button'),
                      onPressed: () =>
                          _showPurchaseSimulatorSheet(context, state),
                      icon: const Icon(Icons.calculate_outlined, size: 17),
                      label: const Text('Cabe no bolso?'),
                    ),
                  ],
                ),
                const SizedBox(height: GranaSpacing.md),

                if (state.repeatedCorrectionRuleSuggestions.isNotEmpty) ...[
                  Container(
                    key: const Key('repeated_correction_rule_suggestions'),
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    decoration: BoxDecoration(
                      color: isDark
                          ? scheme.surfaceContainerLow
                          : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: tokens.milho.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Aprendizado da Toca · Regra sugerida',
                          style: textTheme.labelLarge?.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        for (final item
                            in state.repeatedCorrectionRuleSuggestions.take(2))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.explanation,
                                  style: TextStyle(
                                    fontFamily: granaUiFontFamily,
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    FilledButton.tonalIcon(
                                      key: Key(
                                        'assistant_apply_rule_sugg_${item.suggestionKey}',
                                      ),
                                      onPressed: () {
                                        final created = state
                                            .applyRepeatedCorrectionRuleSuggestion(
                                              item,
                                            );
                                        if (created != null && mounted) {
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Regra criada para "${item.suggestedName}".',
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                        Icons.bolt_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Criar regra em 1 toque',
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => state
                                          .dismissRepeatedCorrectionRuleSuggestion(
                                            item.suggestionKey,
                                          ),
                                      child: const Text('Dispensar'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                ],

                // Low-confidence AI categorization suggestions requiring confirmation
                if (pendingSuggestions.isNotEmpty) ...[
                  TocaEntrance(
                    delayMs: 120,
                    durationMs: 420,
                    slideY: 16,
                    child: Row(
                      children: [
                        const PacocaClayArtwork(
                          size: 24,
                          pose: PacocaClayPose.thinking,
                          fallbackMood: PacocaMood.portrait,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Sugestões aguardando sua confirmação',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  for (final (idx, sugg) in pendingSuggestions.indexed) ...[
                    TocaEntrance(
                      delayMs: 165 + idx * 65,
                      durationMs: 460,
                      slideY: 22,
                      child: Container(
                        key: Key('suggestion_card_${sugg.id}'),
                        padding: const EdgeInsets.all(GranaSpacing.md),
                        decoration: BoxDecoration(
                          color: isDark
                              ? scheme.surfaceContainerLow
                              : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: tokens.milho.withValues(
                              alpha: isDark ? 0.34 : 0.42,
                            ),
                          ),
                          boxShadow: isDark
                              ? null
                              : [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.03),
                                    blurRadius: 14,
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
                                    sugg.merchantDisplay,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.milho.withValues(alpha: 0.24),
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    'Confiança ${formatPercent(sugg.confidence, decimals: 0)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.sobreMilho,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${sugg.suggestedCategory.label} · '
                              '${sugg.suggestedEssentiality.label}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              sugg.explanation,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: GranaSpacing.sm),
                            Wrap(
                              spacing: GranaSpacing.sm,
                              runSpacing: GranaSpacing.xs,
                              children: [
                                TocaPressScale(
                                  pressedScale: 0.96,
                                  child: FilledButton.tonalIcon(
                                    key: Key('confirm_suggestion_${sugg.id}'),
                                    onPressed: () {
                                      final created = state
                                          .confirmAssistantSuggestion(sugg.id);
                                      if (created != null && mounted) {
                                        setState(() {
                                          _justReplied = true;
                                          _pacocaHopSignal++;
                                        });
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Regra criada para '
                                              '"${sugg.merchantDisplay}".',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                    ),
                                    label: const Text(
                                      'Confirmar e criar regra',
                                    ),
                                  ),
                                ),
                                TextButton(
                                  key: Key('dismiss_suggestion_${sugg.id}'),
                                  onPressed: () =>
                                      state.dismissAssistantSuggestion(sugg.id),
                                  child: const Text('Descartar'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: GranaSpacing.sm),
                  ],
                  const SizedBox(height: GranaSpacing.md),
                ],

                // Chat messages
                for (final msg in state.assistantMessages) ...[
                  TocaEntrance(
                    key: ValueKey<String>('anim_msg_${msg.id}'),
                    durationMs: 280,
                    slideY: 10,
                    beginScale: 0.96,
                    child: Align(
                      alignment: msg.isUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Container(
                          key: Key('assistant_msg_${msg.id}'),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: msg.isUser
                                ? null
                                : (isDark
                                      ? scheme.surfaceContainerLow
                                      : Colors.white),
                            gradient: msg.isUser
                                ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      tokens.accentPillStart,
                                      tokens.accentPillEnd,
                                    ],
                                  )
                                : null,
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(20),
                              topRight: const Radius.circular(20),
                              bottomLeft: Radius.circular(msg.isUser ? 20 : 6),
                              bottomRight: Radius.circular(msg.isUser ? 6 : 20),
                            ),
                            border: msg.isUser
                                ? Border.all(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    width: 0.8,
                                  )
                                : Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.black.withValues(alpha: 0.05),
                                    width: 0.85,
                                  ),
                            boxShadow: msg.isUser
                                ? [
                                    BoxShadow(
                                      color: const Color(0xFFFF5A1F).withValues(
                                        alpha: isDark ? 0.30 : 0.24,
                                      ),
                                      blurRadius: 18,
                                      offset: const Offset(0, 6),
                                    ),
                                  ]
                                : (isDark
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.04,
                                            ),
                                            blurRadius: 18,
                                            offset: const Offset(0, 6),
                                          ),
                                        ]),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!msg.isUser) ...[
                                Wrap(
                                  spacing: GranaSpacing.xs,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const PacocaClayArtwork(
                                      size: 24,
                                      pose: PacocaClayPose.chat,
                                      fallbackMood: PacocaMood.portrait,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      'Paçoca',
                                      style: TextStyle(
                                        fontFamily: granaBrandFontFamily,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.primary,
                                      ),
                                    ),
                                    if (msg.periodLabel != null) ...[
                                      const SizedBox(width: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.075,
                                                )
                                              : const Color(0xFFF2F2F6),
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                        ),
                                        child: Text(
                                          'Período: ${msg.periodLabel}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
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
                                const SizedBox(height: 6),
                              ],
                              Text(
                                maskCurrencyText(msg.text, state.hideValues),
                                semanticsLabel: maskedSemanticsLabel(
                                  msg.text,
                                  state.hideValues,
                                ),
                                style: TextStyle(
                                  height: 1.4,
                                  fontWeight: msg.isUser
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: msg.isUser
                                      ? Colors.white
                                      : scheme.onSurface,
                                ),
                              ),
                              if (msg.citedFigures.isNotEmpty) ...[
                                const SizedBox(height: GranaSpacing.sm),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final fig in msg.citedFigures)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.065,
                                                )
                                              : const Color(0xFFF2F2F6),
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                          border: Border.all(
                                            color: isDark
                                                ? Colors.white.withValues(
                                                    alpha: 0.09,
                                                  )
                                                : Colors.black.withValues(
                                                    alpha: 0.05,
                                                  ),
                                          ),
                                        ),
                                        child: Text(
                                          maskCurrencyText(fig, state.hideValues),
                                          semanticsLabel: maskedSemanticsLabel(
                                            fig,
                                            state.hideValues,
                                          ),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: scheme.onSurface,
                                            fontFeatures:
                                                GranaTokens.tabularFeatures,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                if (state.isAssistantLoading)
                  TocaEntrance(
                    key: const ValueKey<String>('assistant_thinking_bubble'),
                    durationMs: 220,
                    slideY: 8,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? scheme.surfaceContainerLow
                              : Colors.white,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(20),
                            topRight: Radius.circular(20),
                            bottomLeft: Radius.circular(6),
                            bottomRight: Radius.circular(20),
                          ),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(
                              alpha: isDark ? 0.85 : 0.65,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const PacocaClayArtwork(
                              size: 26,
                              pose: PacocaClayPose.thinking,
                              fallbackMood: PacocaMood.portrait,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Paçoca está conferindo seus números...',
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
                  ),
                ],
              ),
            ),
          ),
        ),

        // Docked quick suggestions + floating capsule bottom composer
        TocaEntrance(
          delayMs: 90,
          durationMs: 460,
          slideY: 24,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Quick question pills docked directly above the text input
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GranaSpacing.lg,
                    2,
                    GranaSpacing.lg,
                    GranaSpacing.sm,
                  ),
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      stops: [0.0, 0.91, 1.0],
                      colors: [Colors.black, Colors.black, Colors.transparent],
                    ).createShader(bounds),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(right: 26),
                      child: Row(
                        children: [
                          for (final (i, prompt) in _quickPrompts.indexed) ...[
                            if (i > 0) const SizedBox(width: GranaSpacing.sm),
                            TocaPressScale(
                              pressedScale: 0.94,
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  key: Key(prompt.key),
                                  onTap: () => _send(state, prompt.text),
                                  borderRadius: BorderRadius.circular(
                                    GranaRadius.pill,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.06)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
                                      border: Border.all(
                                        color: isDark
                                            ? Colors.white.withValues(
                                                alpha: 0.10,
                                              )
                                            : Colors.black.withValues(
                                                alpha: 0.055,
                                              ),
                                        width: 0.85,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TocaIcon(
                                          TocaIconKind.sparkle,
                                          size: 13.5,
                                          color: scheme.primary,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          prompt.text,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ],
                                    ),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    GranaSpacing.lg,
                    0,
                    GranaSpacing.lg,
                    GranaSpacing.md,
                  ),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF141418) : Colors.white,
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      border: Border.all(
                        color: _isTyping
                            ? scheme.primary.withValues(alpha: 0.65)
                            : (isDark
                                  ? Colors.white.withValues(alpha: 0.11)
                                  : Colors.black.withValues(alpha: 0.06)),
                        width: 0.9,
                      ),
                      boxShadow: isDark
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.35),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ]
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.055),
                                blurRadius: 18,
                                offset: const Offset(0, 5),
                              ),
                            ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('assistant_input_field'),
                            controller: _inputController,
                            textInputAction: TextInputAction.send,
                            style: TextStyle(
                              fontSize: 14,
                              color: scheme.onSurface,
                            ),
                            onChanged: (value) {
                              setState(() {
                                _isTyping = value.trim().isNotEmpty;
                                _inputLen = value.length;
                                if (_isTyping) _justReplied = false;
                              });
                            },
                            onSubmitted: (value) => _send(state, value),
                            decoration: InputDecoration(
                              hintText: 'Pergunte algo à Paçoca...',
                              hintStyle: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.76,
                                ),
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 10,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: GranaSpacing.xs),
                        TocaPressScale(
                          pressedScale: 0.90,
                          child: Semantics(
                            button: true,
                            label: 'Enviar pergunta',
                            child: IconButton(
                              key: const Key('assistant_send_button'),
                              tooltip: 'Enviar pergunta',
                              onPressed: state.isAssistantLoading
                                  ? null
                                  : () => _send(state, _inputController.text),
                              constraints: const BoxConstraints(
                                minWidth: GranaSpacing.alvoDeToque,
                                minHeight: GranaSpacing.alvoDeToque,
                              ),
                              padding: EdgeInsets.zero,
                              icon: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: state.isAssistantLoading
                                      ? null
                                      : LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            tokens.accentPillStart,
                                            tokens.accentPillEnd,
                                          ],
                                        ),
                                  color: state.isAssistantLoading
                                      ? scheme.surfaceContainerHighest
                                      : null,
                                ),
                                child: const SizedBox(
                                  width: 38,
                                  height: 38,
                                  child: Icon(
                                    Icons.arrow_upward_rounded,
                                    size: 19,
                                    color: Colors.white,
                                  ),
                                ),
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
        ),
      ],
    );
  }
}

class _AiProviderConfigSheet extends StatefulWidget {
  const _AiProviderConfigSheet({required this.state, required this.messenger});

  final AppState state;
  final ScaffoldMessengerState messenger;

  @override
  State<_AiProviderConfigSheet> createState() => _AiProviderConfigSheetState();
}

class _AiProviderConfigSheetState extends State<_AiProviderConfigSheet> {
  late AiProviderKind _selectedProvider;
  late TextEditingController _modelController;
  late TextEditingController _endpointController;
  late TextEditingController _apiKeyController;
  late bool _privacyConsentAccepted;

  @override
  void initState() {
    super.initState();
    _selectedProvider = widget.state.aiProviderConfig.provider;
    _privacyConsentAccepted =
        widget.state.aiProviderConfig.privacyConsentAccepted;
    _modelController = TextEditingController(
      text: widget.state.aiProviderConfig.model.isEmpty
          ? _selectedProvider.defaultModel
          : widget.state.aiProviderConfig.model,
    );
    _endpointController = TextEditingController(
      text: widget.state.aiProviderConfig.endpointUrl.isEmpty
          ? _selectedProvider.defaultEndpoint
          : widget.state.aiProviderConfig.endpointUrl,
    );
    _apiKeyController = TextEditingController();
  }

  @override
  void dispose() {
    _modelController.dispose();
    _endpointController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  void _selectPreset(AiProviderKind kind) {
    setState(() {
      final changed = _selectedProvider != kind;
      _selectedProvider = kind;
      _modelController.text = kind.defaultModel;
      _endpointController.text = kind.defaultEndpoint;
      if (changed) {
        _apiKeyController.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final tokens = GranaTokens.of(context);
    final state = widget.state;
    final isLocalOnlyOrDemo = state.isDemoMode || state.isLocalDeviceMode;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        GranaSpacing.lg,
        0,
        GranaSpacing.lg,
        MediaQuery.viewInsetsOf(context).bottom + GranaSpacing.xl,
      ),
      child: SingleChildScrollView(
        key: const Key('assistant_provider_sheet_scroll'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Configurar IA da Paçoca',
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: GranaSpacing.xs),
            Text(
              'Você nunca precisa pagar por uma conta de IA. A Paçoca local '
              'já funciona de graça e 100% offline, e é sempre somente leitura '
              '(nunca movimenta dinheiro nem altera classificações sem você confirmar).',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: GranaSpacing.md),
            if (isLocalOnlyOrDemo) ...[
              Card(
                key: const Key('assistant_byok_demo_notice'),
                color: tokens.mata.withValues(alpha: 0.14),
                child: Padding(
                  padding: const EdgeInsets.all(GranaSpacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.offline_bolt_outlined, color: tokens.mata),
                      const SizedBox(width: GranaSpacing.sm),
                      Expanded(
                        child: Text(
                          state.isLocalDeviceMode
                              ? 'A Paçoca local está ativa neste aparelho '
                                    '(Grátis · sem conta · 100% offline): '
                                    'responde direto com cálculos exatos sem '
                                    'enviar nada para fora. Provedores '
                                    'opcionais abaixo ficam disponíveis se '
                                    'você migrar para um servidor próprio.'
                              : 'No modo demonstração, a Paçoca local já '
                                    'funciona 100% grátis e offline sobre os '
                                    'dados fictícios, sem enviar nada para '
                                    'fora. Na sua instância própria, você '
                                    'também pode escolher um dos planos '
                                    'gratuitos ou locais abaixo.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              for (final kind in AiProviderKind.values) ...[
                Card(
                  key: Key('ai_preset_card_${kind.name}'),
                  color: kind == AiProviderKind.none
                      ? scheme.primaryContainer.withValues(alpha: 0.35)
                      : scheme.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              kind == AiProviderKind.none
                                  ? Icons.check_circle_rounded
                                  : kind.isFree
                                  ? Icons.auto_awesome_outlined
                                  : Icons.key_outlined,
                              size: 18,
                              color: kind == AiProviderKind.none
                                  ? tokens.mata
                                  : scheme.primary,
                            ),
                            const SizedBox(width: GranaSpacing.sm),
                            Expanded(
                              child: Text(
                                '${kind.label} (${kind.badge})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (kind.defaultModel.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Modelo sugerido: ${kind.defaultModel}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          kind.description,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: GranaSpacing.xs),
              ],
              const SizedBox(height: GranaSpacing.md),
              FilledButton(
                key: const Key('assistant_byok_close_button'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Entendi'),
              ),
            ] else ...[
              for (final kind in AiProviderKind.values) ...[
                Card(
                  key: Key('ai_preset_card_${kind.name}'),
                  color: _selectedProvider == kind
                      ? scheme.primaryContainer.withValues(alpha: 0.45)
                      : scheme.surfaceContainerLow,
                  child: InkWell(
                    key: Key('ai_provider_${kind.name}'),
                    borderRadius: BorderRadius.circular(GranaRadius.card),
                    onTap: () => _selectPreset(kind),
                    child: Padding(
                      padding: const EdgeInsets.all(GranaSpacing.md),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            _selectedProvider == kind
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: _selectedProvider == kind
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: GranaSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${kind.label} (${kind.badge})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                if (kind.defaultModel.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Modelo sugerido: ${kind.defaultModel}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                Text(
                                  kind.description,
                                  style: TextStyle(
                                    fontSize: 12,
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
                const SizedBox(height: GranaSpacing.xs),
              ],
              if (_selectedProvider.isExternalCloud) ...[
                const SizedBox(height: GranaSpacing.sm),
                Card(
                  key: const Key('ai_cloud_privacy_notice'),
                  color: tokens.milho.withValues(alpha: 0.24),
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.privacy_tip_outlined,
                          size: 18,
                          color: scheme.brightness == Brightness.dark
                              ? tokens.milho
                              : tokens.sobreMilho,
                        ),
                        const SizedBox(width: GranaSpacing.sm),
                        Expanded(
                          child: Text(
                            'Privacidade e política de retenção: antes de '
                            'enviar qualquer pergunta a provedores externos, '
                            'sua instância aplica minimização e '
                            'pseudonimização (sem CPF, números de conta ou '
                            'credenciais). Atenção: camadas gratuitas '
                            'externas podem reter ou usar prompts conforme '
                            'os termos do provedor escolhido — revise a '
                            'política de retenção antes de ativar.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.brightness == Brightness.dark
                                  ? tokens.milho
                                  : tokens.sobreMilho,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_selectedProvider != AiProviderKind.none) ...[
                const SizedBox(height: GranaSpacing.md),
                TextField(
                  key: const Key('ai_provider_model_field'),
                  controller: _modelController,
                  decoration: InputDecoration(
                    labelText: 'Modelo',
                    hintText: _selectedProvider.defaultModel,
                  ),
                ),
                if (_selectedProvider.supportsCustomEndpoint) ...[
                  const SizedBox(height: GranaSpacing.md),
                  TextField(
                    key: const Key('ai_provider_endpoint_field'),
                    controller: _endpointController,
                    decoration: InputDecoration(
                      labelText: _selectedProvider == AiProviderKind.ollama
                          ? 'Endereço do servidor Ollama'
                          : 'Endpoint da API (HTTPS fora da rede local)',
                      hintText: _selectedProvider.defaultEndpoint,
                    ),
                  ),
                ],
                if (_selectedProvider != AiProviderKind.ollama) ...[
                  const SizedBox(height: GranaSpacing.md),
                  TextField(
                    key: const Key('ai_provider_key_field'),
                    controller: _apiKeyController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText:
                          _selectedProvider == state.aiProviderConfig.provider &&
                              state.aiProviderConfig.hasApiKey
                          ? 'Nova chave de API (opcional, já salva)'
                          : _selectedProvider == AiProviderKind.openaiCompatible
                          ? 'Chave de API (opcional para servidor local)'
                          : 'Chave de API (cifrada no servidor)',
                    ),
                  ),
                ],
                const SizedBox(height: GranaSpacing.sm),
                CheckboxListTile(
                  key: const Key('ai_provider_privacy_consent_checkbox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _privacyConsentAccepted,
                  onChanged: (v) =>
                      setState(() => _privacyConsentAccepted = v ?? false),
                  title: const Text(
                    'Li e autorizo o envio de resumos minimizados e '
                    'pseudonimizados para o provedor escolhido.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
              const SizedBox(height: GranaSpacing.lg),
              FilledButton.icon(
                key: const Key('ai_provider_save_button'),
                onPressed:
                    _selectedProvider != AiProviderKind.none &&
                        !_privacyConsentAccepted
                    ? null
                    : () async {
                        final sameProvider =
                            _selectedProvider ==
                            state.aiProviderConfig.provider;
                        final endpointText =
                            _selectedProvider.supportsCustomEndpoint
                            ? _endpointController.text.trim()
                            : '';
                        final endpointChanged =
                            endpointText !=
                            state.aiProviderConfig.endpointUrl.trim();
                        final enteredKey = _apiKeyController.text.trim();
                        final shouldClearKey =
                            _selectedProvider == AiProviderKind.none ||
                            ((!sameProvider || endpointChanged) &&
                                enteredKey.isEmpty);
                        try {
                          await state.updateAiProviderConfig(
                            AiProviderConfig(
                              provider: _selectedProvider,
                              model: _selectedProvider == AiProviderKind.none
                                  ? ''
                                  : _modelController.text.trim(),
                              endpointUrl: endpointText,
                              hasApiKey:
                                  sameProvider &&
                                  !endpointChanged &&
                                  state.aiProviderConfig.hasApiKey &&
                                  !shouldClearKey,
                              privacyConsentAccepted:
                                  _selectedProvider == AiProviderKind.none
                                  ? false
                                  : _privacyConsentAccepted,
                            ),
                            apiKey: enteredKey.isEmpty ? null : enteredKey,
                            clearApiKey: shouldClearKey,
                            privacyConsentAccepted:
                                _selectedProvider == AiProviderKind.none
                                ? false
                                : _privacyConsentAccepted,
                          );
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          widget.messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Configuração da Paçoca atualizada.',
                              ),
                            ),
                          );
                        } on ApiException catch (error) {
                          widget.messenger.showSnackBar(
                            SnackBar(content: Text(error.message)),
                          );
                        }
                      },
                icon: const Icon(Icons.check_rounded),
                label: const Text('Salvar configuração'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PurchaseSimulatorSheet extends StatefulWidget {
  const _PurchaseSimulatorSheet({required this.state});

  final AppState state;

  @override
  State<_PurchaseSimulatorSheet> createState() =>
      _PurchaseSimulatorSheetState();
}

class _PurchaseSimulatorSheetState extends State<_PurchaseSimulatorSheet> {
  final TextEditingController _descController = TextEditingController(
    text: 'Geladeira nova',
  );
  final TextEditingController _amountController = TextEditingController(
    text: '2.400,00',
  );
  int _installments = 6;
  SpendingCategory _category = SpendingCategory.shopping;
  PurchaseSimulationReport? _preview;
  String? _error;

  @override
  void initState() {
    super.initState();
    _recomputePreview();
  }

  @override
  void dispose() {
    _descController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _recomputePreview() {
    final cents = parseBrlToCents(_amountController.text);
    if (cents == null || cents <= 0) {
      setState(() {
        _preview = null;
        _error = 'Informe um valor maior que zero.';
      });
      return;
    }
    final report = simulateInstallmentPurchase(
      description: _descController.text,
      totalAmountCents: cents,
      installments: _installments,
      dataset: widget.state.originalDataset,
      effectiveTransactions: widget.state.effectiveTransactions,
      goals: widget.state.goals,
      budgets: widget.state.budgets,
      syncedCardBills: widget.state.syncedCardBillsAsCardBills,
      firstChargeMonth: widget.state.selectedMonth,
      category: _category,
    );
    setState(() {
      _preview = report;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final hideValues = widget.state.hideValues;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        GranaSpacing.lg,
        0,
        GranaSpacing.lg,
        MediaQuery.viewInsetsOf(context).bottom + GranaSpacing.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'SIMULADOR DETERMINÍSTICO',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Cabe no bolso?',
              style: textTheme.titleLarge?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            TextField(
              key: const Key('pacoca_sim_desc_field'),
              controller: _descController,
              onChanged: (_) => _recomputePreview(),
              decoration: const InputDecoration(
                labelText: 'O que você planeja comprar?',
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            TextField(
              key: const Key('pacoca_sim_amount_field'),
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => _recomputePreview(),
              decoration: InputDecoration(
                labelText: 'Valor total (R\$)',
                prefixText: 'R\$ ',
                errorText: _error,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            Text(
              'Parcelamento ($_installments x)',
              style: textTheme.labelLarge?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final n in const [1, 3, 6, 10, 12, 24, 48])
                  ChoiceChip(
                    key: Key('pacoca_sim_inst_$n'),
                    label: Text(
                      '${n}x',
                      style: const TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: _installments == n,
                    onSelected: (_) {
                      _installments = n;
                      _recomputePreview();
                    },
                  ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            DropdownButtonFormField<SpendingCategory>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Categoria para checar orçamento',
                isDense: true,
              ),
              items: [
                for (final c in SpendingCategory.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (val) {
                if (val != null) {
                  _category = val;
                  _recomputePreview();
                }
              },
            ),
            if (_preview != null) ...[
              const SizedBox(height: GranaSpacing.md),
              Container(
                key: const Key('pacoca_sim_verdict_card'),
                padding: const EdgeInsets.all(GranaSpacing.md),
                decoration: BoxDecoration(
                  color: switch (_preview!.verdict) {
                    'fits' => tokens.mata.withValues(alpha: 0.14),
                    'tight' => tokens.milho.withValues(alpha: 0.24),
                    _ => scheme.errorContainer,
                  },
                  borderRadius: BorderRadius.circular(GranaRadius.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _preview!.verdictLabel,
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: switch (_preview!.verdict) {
                          'fits' => tokens.mata,
                          'tight' =>
                            scheme.brightness == Brightness.dark
                                ? tokens.milho
                                : tokens.sobreMilho,
                          _ => scheme.onErrorContainer,
                        },
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      maskCurrencyText(_preview!.summaryText, hideValues),
                      semanticsLabel: maskedSemanticsLabel(
                        _preview!.summaryText,
                        hideValues,
                      ),
                      style: const TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: GranaSpacing.lg),
            FilledButton.icon(
              key: const Key('pacoca_simulator_submit_button'),
              onPressed: _preview == null
                  ? null
                  : () async {
                      final cents = parseBrlToCents(_amountController.text)!;
                      await widget.state.simulatePurchaseInPacoca(
                        description: _descController.text,
                        totalAmountCents: cents,
                        installments: _installments,
                        category: _category,
                      );
                      if (context.mounted) Navigator.of(context).pop();
                    },
              icon: const Icon(Icons.send_rounded, size: 18),
              label: const Text('Registrar simulação na Paçoca'),
            ),
          ],
        ),
      ),
    );
  }
}
