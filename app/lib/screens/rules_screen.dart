import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../finance/model.dart';
import '../finance/planning_pacoca_engine.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_motion.dart';
import 'onboarding_screen.dart';

/// Rule management screen for user-created and profile rules (RF-27).
class RulesScreen extends StatefulWidget {
  const RulesScreen({super.key});

  @override
  State<RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<RulesScreen> {
  bool _isLoadingSuggestions = false;
  bool _hasRequestedServerSuggestions = false;
  int _suggestionsRequestId = 0;
  String? _serverSuggestionsFallbackMessage;
  List<RuleSuggestionItem>? _serverSuggestions;
  final Set<String> _dismissedServerKeys = <String>{};
  final Set<String> _applyingSuggestionKeys = <String>{};
  String? _lastServerContextKey;

  bool _isSelfHostedOnline(AppState state) =>
      state.isServerMode && state.isAuthenticated && !state.isOffline;

  String _serverContextKey(AppState state) => _isSelfHostedOnline(state)
      ? '${state.serverUrl ?? ''}|${state.authTokens?.sessionId ?? ''}'
      : 'local';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final canFetch = _isSelfHostedOnline(state);
    final contextKey = _serverContextKey(state);
    if (_lastServerContextKey != contextKey) {
      _lastServerContextKey = contextKey;
      _suggestionsRequestId++;
      _hasRequestedServerSuggestions = false;
      _serverSuggestions = null;
      _serverSuggestionsFallbackMessage = null;
      _isLoadingSuggestions = false;
      _dismissedServerKeys.clear();
    }
    if (canFetch && !_hasRequestedServerSuggestions) {
      _hasRequestedServerSuggestions = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lastServerContextKey == contextKey) {
          _loadServerSuggestions(state, expectedContextKey: contextKey);
        }
      });
    }
  }

  Future<void> _loadServerSuggestions(
    AppState state, {
    required String expectedContextKey,
  }) async {
    if (!_isSelfHostedOnline(state) ||
        _serverContextKey(state) != expectedContextKey) {
      return;
    }
    final requestId = ++_suggestionsRequestId;
    setState(() {
      _isLoadingSuggestions = true;
      _serverSuggestionsFallbackMessage = null;
    });
    bool isStale() =>
        !mounted ||
        requestId != _suggestionsRequestId ||
        _lastServerContextKey != expectedContextKey ||
        !_isSelfHostedOnline(state) ||
        _serverContextKey(state) != expectedContextKey;
    try {
      final fetched = await state.apiClient.fetchRuleSuggestions();
      if (isStale()) return;
      setState(() {
        _serverSuggestions = fetched;
        _serverSuggestionsFallbackMessage = null;
        _isLoadingSuggestions = false;
      });
    } on ApiException catch (error) {
      if (isStale()) return;
      setState(() {
        _serverSuggestions = null;
        _serverSuggestionsFallbackMessage = error.message;
        _isLoadingSuggestions = false;
      });
    } catch (_) {
      if (isStale()) return;
      setState(() {
        _serverSuggestions = null;
        _serverSuggestionsFallbackMessage =
            'Não foi possível consultar as sugestões no servidor.';
        _isLoadingSuggestions = false;
      });
    }
  }

  Future<void> _applySuggestion(
    AppState state,
    RuleSuggestionItem item,
  ) async {
    if (_applyingSuggestionKeys.isNotEmpty) return;
    if (!state.canEditTransactions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }

    final shouldAwaitServer = _isSelfHostedOnline(state);
    setState(() => _applyingSuggestionKeys.add(item.suggestionKey));
    try {
      if (shouldAwaitServer) {
        await state.flushPendingMutations();
        if (!mounted) return;
        state.clearLastMutationError();
      }
      final created = state.applyRepeatedCorrectionRuleSuggestion(item);
      if (created == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Não foi possível criar regra para "${item.suggestedName}".',
            ),
          ),
        );
        return;
      }

      if (shouldAwaitServer) {
        await state.flushPendingMutations();
        if (!mounted) return;
        final mutationError = state.lastMutationError;
        if (mutationError != null && mutationError.isNotEmpty) {
          setState(() => _dismissedServerKeys.remove(item.suggestionKey));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Falha ao salvar "${item.suggestedName}" no servidor: '
                '$mutationError',
              ),
            ),
          );
          return;
        }
      }

      if (!mounted) return;
      setState(() => _dismissedServerKeys.add(item.suggestionKey));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            shouldAwaitServer
                ? 'Regra "${item.suggestedName}" criada e salva no servidor.'
                : 'Regra permanente criada para "${item.suggestedName}".',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _applyingSuggestionKeys.remove(item.suggestionKey));
      }
    }
  }

  void _dismissSuggestion(AppState state, RuleSuggestionItem item) {
    setState(() => _dismissedServerKeys.add(item.suggestionKey));
    state.dismissRepeatedCorrectionRuleSuggestion(item.suggestionKey);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final userRules = state.rules
        .where((r) => r.layer == RuleLayer.user)
        .toList(growable: false);
    final profileRules = state.rules
        .where((r) => r.layer == RuleLayer.profile)
        .toList(growable: false);
    final isSelfHostedOnline = _isSelfHostedOnline(state);
    final contextKey = _serverContextKey(state);
    final showFallbackBanner =
        isSelfHostedOnline && _serverSuggestionsFallbackMessage != null;
    final usingServerSuggestions =
        isSelfHostedOnline && _serverSuggestions != null;
    final ruleSuggestions = usingServerSuggestions
        ? _serverSuggestions!
              .where((s) => !_dismissedServerKeys.contains(s.suggestionKey))
              .toList(growable: false)
        : state.repeatedCorrectionRuleSuggestions;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Regras de classificação'),
        actions: [
          if (isSelfHostedOnline)
            IconButton(
              key: const Key('refresh_rule_suggestions'),
              tooltip: 'Atualizar sugestões do servidor',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: _isLoadingSuggestions
                  ? null
                  : () => _loadServerSuggestions(
                      state,
                      expectedContextKey: contextKey,
                    ),
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: Column(
        children: [
          if (state.isDemoMode)
            const DemoBanner()
          else if (state.isServerMode && state.isOffline)
            OfflineBanner(
              lastSyncedAt: state.lastSyncedAt,
              onRetry: state.syncFromServer,
            ),
          if (_isLoadingSuggestions)
            Semantics(
              label: 'Buscando sugestões de regras no servidor',
              child: const LinearProgressIndicator(
                key: Key('rule_suggestions_loading'),
                minHeight: 2,
              ),
            ),
          Expanded(
            child: (state.rules.isEmpty &&
                    ruleSuggestions.isEmpty &&
                    !showFallbackBanner)
                ? (_isLoadingSuggestions
                      ? Center(
                          child: Semantics(
                            label: 'Carregando sugestões de regras',
                            child: const CircularProgressIndicator(),
                          ),
                        )
                      : EmptyStateView(
                          eyebrow: 'REGRAS AUTOMÁTICAS',
                          icon: Icons.rule_outlined,
                          title: 'Nenhuma regra personalizada ainda',
                          subtitle:
                              'Crie regras ao corrigir uma transação no extrato ou '
                              'execute o guia de perfil para gerar regras iniciais.',
                          actionLabel: 'Abrir guia de perfil',
                          onAction: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const OnboardingScreen(profileOnly: true),
                            ),
                          ),
                        ))
                : TocaScrollFadeEdge(
                    topHeight: 14,
                    bottomHeight: 20,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: GranaSpacing.maxContentWidth,
                        ),
                        child: ListView(
                          padding: const EdgeInsets.all(GranaSpacing.lg),
                          children: [
                            if (showFallbackBanner) ...[
                              _SuggestionsFallbackBanner(
                                message: _serverSuggestionsFallbackMessage!,
                                isRetrying: _isLoadingSuggestions,
                                onRetry: _isLoadingSuggestions
                                    ? null
                                    : () => _loadServerSuggestions(
                                        state,
                                        expectedContextKey: contextKey,
                                      ),
                              ),
                              const SizedBox(height: GranaSpacing.md),
                            ],
                            if (ruleSuggestions.isNotEmpty) ...[
                              _RepeatedCorrectionSuggestionsCard(
                                suggestions: ruleSuggestions,
                                fromServer: usingServerSuggestions,
                                applyingKeys: _applyingSuggestionKeys,
                                onApply: (item) =>
                                    _applySuggestion(state, item),
                                onDismiss: (item) =>
                                    _dismissSuggestion(state, item),
                              ),
                              const SizedBox(height: GranaSpacing.lg),
                            ],
                            if (userRules.isNotEmpty) ...[
                              Text(
                                'CRIADAS POR VOCÊ',
                                style: granaSectionEyebrowStyle(scheme),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Minhas regras',
                                style: textTheme.titleMedium?.copyWith(
                                  fontFamily: granaBrandFontFamily,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.sm),
                              for (final (i, r) in userRules.indexed) ...[
                                TocaEntrance(
                                  delayMs: (i * 40).clamp(0, 200),
                                  child: _RuleCard(rule: r, state: state),
                                ),
                                const SizedBox(height: 10),
                              ],
                              const SizedBox(height: GranaSpacing.lg),
                            ],
                            if (profileRules.isNotEmpty) ...[
                              Text(
                                'PERFIL INICIAL',
                                style: granaSectionEyebrowStyle(scheme),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Regras do perfil',
                                style: textTheme.titleMedium?.copyWith(
                                  fontFamily: granaBrandFontFamily,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.sm),
                              for (final (i, r) in profileRules.indexed) ...[
                                TocaEntrance(
                                  delayMs: (i * 40).clamp(0, 200),
                                  child: _RuleCard(rule: r, state: state),
                                ),
                                const SizedBox(height: 10),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SuggestionsFallbackBanner extends StatelessWidget {
  const _SuggestionsFallbackBanner({
    required this.message,
    required this.isRetrying,
    required this.onRetry,
  });

  final String message;
  final bool isRetrying;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final retryForeground = isDark ? tokens.milho : const Color(0xFF9B2C00);
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        key: const Key('rule_suggestions_fallback_banner'),
        decoration: BoxDecoration(
          color: tokens.milho.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(GranaRadius.card),
          border: Border.all(color: tokens.milho.withValues(alpha: 0.45)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(GranaSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.cloud_off_rounded,
                    size: 18,
                    color: isDark ? tokens.milho : tokens.sobreMilho,
                  ),
                  const SizedBox(width: GranaSpacing.sm),
                  Expanded(
                    child: Text(
                      '$message Exibindo análise local enquanto o servidor não responde.',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('retry_rule_suggestions'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: retryForeground,
                  ),
                  onPressed: onRetry,
                  icon: isRetrying
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: retryForeground,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Tentar novamente'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({required this.rule, required this.state});

  final UserRule rule;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final matchCount = state.ruleMatchCount(rule);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(GranaRadius.card),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.85 : 0.60),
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
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: isDark
                        ? scheme.surfaceContainerHighest
                        : const Color(0xFFF2F2F6),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: () {
                      final clay = clayAssetForMerchantOrCategory(
                        description: '${rule.merchantKey} ${rule.name}',
                        category: rule.category,
                      );
                      if (clay != null) {
                        return Image.asset(
                          clay,
                          width: 28,
                          height: 28,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.rule_outlined,
                            size: 19,
                            color: scheme.primary,
                          ),
                        );
                      }
                      return Icon(
                        Icons.rule_outlined,
                        size: 19,
                        color: scheme.primary,
                      );
                    }(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rule.name,
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        rule.explanation,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: Key('rule_switch_${rule.id}'),
                  value: rule.isActive,
                  onChanged: (v) => state.toggleRuleActive(rule.id, v),
                ),
                IconButton(
                  key: Key('rule_delete_${rule.id}'),
                  tooltip: 'Excluir regra',
                  icon: Icon(Icons.delete_outline, color: scheme.error),
                  onPressed: () => state.deleteRule(rule.id),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (rule.category != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? scheme.surfaceContainerHighest
                          : const Color(0xFFF2F2F6),
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                    ),
                    child: Text(
                      rule.category!.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                if (rule.essentiality != null)
                  EssentialityBadge(essentiality: rule.essentiality!),
                if (rule.kind != null) TxKindBadge(kind: rule.kind!),
                Text(
                  'Aplica-se a $matchCount transação(ões)',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RepeatedCorrectionSuggestionsCard extends StatelessWidget {
  const _RepeatedCorrectionSuggestionsCard({
    required this.suggestions,
    required this.fromServer,
    required this.applyingKeys,
    required this.onApply,
    required this.onDismiss,
  });

  final List<RuleSuggestionItem> suggestions;
  final bool fromServer;
  final Set<String> applyingKeys;
  final ValueChanged<RuleSuggestionItem> onApply;
  final ValueChanged<RuleSuggestionItem> onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final isAnyApplying = applyingKeys.isNotEmpty;
    final badgeForeground = fromServer
        ? (isDark ? tokens.mata : const Color(0xFF0C5E43))
        : (isDark ? scheme.onSurfaceVariant : const Color(0xFF494952));
    final categoryForeground = isDark
        ? scheme.primary
        : const Color(0xFFB53808);

    return Card(
      key: const Key('repeated_correction_rule_suggestions'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: BorderSide(color: tokens.milho.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  fromServer
                      ? 'SUGESTÕES DO SERVIDOR'
                      : 'APRENDIZADO DETERMINÍSTICO',
                  style: granaSectionEyebrowStyle(scheme),
                ),
                Container(
                  key: const Key('rule_suggestions_source_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: fromServer
                        ? tokens.mata.withValues(alpha: 0.14)
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                  ),
                  child: Text(
                    fromServer ? 'Sincronizado' : 'Local',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: badgeForeground,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Sugestões após correções repetidas',
              style: textTheme.titleSmall?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            for (final item in suggestions) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: GranaSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.suggestedName,
                      style: const TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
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
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (item.category != null)
                          Text(
                            item.categoryLabel ?? item.category!.label,
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: categoryForeground,
                            ),
                          ),
                        Text(
                          _formatSuggestionCounts(item),
                          style: TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: GranaSpacing.sm,
                      runSpacing: 6,
                      children: [
                        Semantics(
                          label:
                              'Criar regra em 1 toque para ${item.suggestedName}',
                          button: true,
                          child: FilledButton.tonalIcon(
                            key: Key('apply_rule_sugg_${item.suggestionKey}'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: isAnyApplying
                                ? null
                                : () => onApply(item),
                            icon: applyingKeys.contains(item.suggestionKey)
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.bolt_rounded, size: 16),
                            label: const Text('Criar regra em 1 toque'),
                          ),
                        ),
                        Semantics(
                          label: 'Dispensar sugestão ${item.suggestedName}',
                          button: true,
                          child: TextButton(
                            key: Key('dismiss_rule_sugg_${item.suggestionKey}'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: isAnyApplying
                                ? null
                                : () => onDismiss(item),
                            child: const Text('Agora não'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatSuggestionCounts(RuleSuggestionItem item) {
    final corrections = item.manualCorrectionsCount == 1
        ? '1 correção'
        : '${item.manualCorrectionsCount} correções';
    final matches = item.matchingTransactionsCount == 1
        ? '1 lançamento'
        : '${item.matchingTransactionsCount} lançamentos';
    return '$corrections · $matches';
  }
}
