import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/granapaca_api_client.dart';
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
  bool _isOpeningProfilesSheet = false;
  int _suggestionsRequestId = 0;
  String? _serverSuggestionsFallbackMessage;
  List<RuleSuggestionItem>? _serverSuggestions;
  List<UserRule>? _pendingSyncedProfileRules;
  final Set<String> _dismissedServerKeys = <String>{};
  final Set<String> _applyingSuggestionKeys = <String>{};
  String? _lastServerContextKey;

  bool _isSelfHostedOnline(AppState state) =>
      state.isServerMode && state.isAuthenticated && !state.isOffline;

  String _accountKey(AppState state) => state.isServerMode && state.isAuthenticated
      ? '${state.serverUrl ?? ''}|${state.authTokens?.sessionId ?? ''}'
      : 'local';

  String _serverContextKey(AppState state) =>
      _isSelfHostedOnline(state) ? _accountKey(state) : 'local';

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
      _pendingSyncedProfileRules = null;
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

  Future<void> _openProfilesCatalogSheet(AppState state) async {
    if (_isOpeningProfilesSheet || !_isSelfHostedOnline(state)) return;
    _isOpeningProfilesSheet = true;
    final expectedAccountKey = _accountKey(state);
    List<UserRule>? savedRules;
    try {
      savedRules = await showModalBottomSheet<List<UserRule>>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => const _ProfilesCatalogPreviewSheet(),
      );
    } finally {
      _isOpeningProfilesSheet = false;
    }
    if (savedRules == null ||
        !mounted ||
        _accountKey(state) != expectedAccountKey) {
      return;
    }

    final ruleLabel = savedRules.length == 1
        ? '1 regra'
        : '${savedRules.length} regras';
    var synced = false;
    try {
      synced = await state.syncFromServer();
    } on ApiException {
      synced = false;
    } catch (_) {
      synced = false;
    }
    if (!mounted || _accountKey(state) != expectedAccountKey) return;

    setState(() {
      _pendingSyncedProfileRules = synced ? null : savedRules;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          synced
              ? 'Perfil atualizado com $ruleLabel.'
              : 'Perfil salvo no servidor ($ruleLabel). Sincronize para editar as novas regras.',
        ),
      ),
    );
  }

  Future<void> _retrySyncPendingProfileRules(AppState state) async {
    final expectedAccountKey = _accountKey(state);
    var synced = false;
    try {
      synced = await state.syncFromServer();
    } on ApiException {
      synced = false;
    } catch (_) {
      synced = false;
    }
    if (!mounted || _accountKey(state) != expectedAccountKey) return;
    if (synced) {
      setState(() => _pendingSyncedProfileRules = null);
    }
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
    final pendingProfileRules = _pendingSyncedProfileRules;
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
          if (isSelfHostedOnline) ...[
            IconButton(
              key: const Key('open_profiles_catalog'),
              tooltip: 'Perfis e prévia de regras',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => _openProfilesCatalogSheet(state),
              icon: const Icon(Icons.tune_rounded),
            ),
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
            child: (userRules.isEmpty &&
                    profileRules.isEmpty &&
                    pendingProfileRules == null &&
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
                            if (isSelfHostedOnline) ...[
                              _ProfilesCatalogBannerCard(
                                onOpen: () => _openProfilesCatalogSheet(state),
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
                            if (pendingProfileRules != null) ...[
                              _PendingProfileRulesSection(
                                rules: pendingProfileRules,
                                onSync: () =>
                                    _retrySyncPendingProfileRules(state),
                              ),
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
    final retryForeground = isDark ? tokens.milho : scheme.onPrimaryContainer;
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
                        : scheme.surfaceContainer,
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
                          : scheme.surfaceContainer,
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
        ? (isDark
              ? tokens.mata
              : Color.lerp(tokens.mata, scheme.onSurface, 0.25)!)
        : (isDark ? scheme.onSurfaceVariant : scheme.onSurface);
    final categoryForeground = isDark || tokens.highContrast
        ? scheme.primary
        : tokens.essencial;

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

class _ProfilesCatalogBannerCard extends StatelessWidget {
  const _ProfilesCatalogBannerCard({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final actionFg = isDark
        ? scheme.onPrimaryContainer
        : (tokens.highContrast ? scheme.primary : tokens.essencial);
    return Card(
      key: const Key('profiles_catalog_banner_card'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: granaLuxuryBorderSide(scheme),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PERFIS DE CATEGORIZAÇÃO',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Veja a prévia antes de trocar seu perfil',
              style: textTheme.titleSmall?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Compare o catálogo do servidor e revise quais regras serão '
              'criadas ou substituídas antes de confirmar.',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('profiles_catalog_open_button'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: actionFg,
                ),
                onPressed: onOpen,
                icon: const Icon(Icons.preview_rounded, size: 18),
                label: const Text('Explorar perfis e prévia'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingProfileRulesSection extends StatelessWidget {
  const _PendingProfileRulesSection({
    required this.rules,
    required this.onSync,
  });

  final List<UserRule> rules;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final actionFg = isDark
        ? scheme.onPrimaryContainer
        : (tokens.highContrast ? scheme.primary : tokens.essencial);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PERFIL RECÉM-SALVO',
          style: granaSectionEyebrowStyle(scheme),
        ),
        const SizedBox(height: 2),
        Text(
          'Regras do perfil (aguardando sincronização)',
          key: const Key('pending_profile_rules_heading'),
          style: textTheme.titleMedium?.copyWith(
            fontFamily: granaBrandFontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Estas regras foram salvas no servidor. Sincronize para ativar, '
          'desativar ou excluir por aqui.',
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 12.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: GranaSpacing.xs),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('sync_pending_profile_rules'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: actionFg,
            ),
            onPressed: onSync,
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('Sincronizar agora'),
          ),
        ),
        const SizedBox(height: GranaSpacing.xs),
        for (final r in rules) ...[
          Card(
            key: Key('pending_profile_rule_${r.id}'),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GranaRadius.card),
              side: granaLuxuryBorderSide(scheme),
            ),
            child: ListTile(
              title: Text(
                r.name,
                style: const TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                r.explanation,
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _ProfilesCatalogPreviewSheet extends StatefulWidget {
  const _ProfilesCatalogPreviewSheet();

  @override
  State<_ProfilesCatalogPreviewSheet> createState() =>
      _ProfilesCatalogPreviewSheetState();
}

class _ProfilesCatalogPreviewSheetState
    extends State<_ProfilesCatalogPreviewSheet> {
  bool _isLoadingCatalog = false;
  bool _isLoadingPreview = false;
  bool _isApplying = false;
  int _catalogRequestId = 0;
  int _previewRequestId = 0;
  String? _lastAccountKey;
  String? _lastSessionKey;
  String? _errorMessage;
  ProfileCatalogResponse? _catalog;
  final Set<String> _selectedOccupations = <String>{};
  final Set<String> _selectedHomeTraits = <String>{};
  final Set<String> _selectedTransportModes = <String>{};
  List<ProfileRuleTemplateDto>? _previewRules;
  final Set<String> _acceptedTemplateIds = <String>{};

  bool _isOnline(AppState state) =>
      state.isServerMode && state.isAuthenticated && !state.isOffline;

  String _accountKey(AppState state) => state.isServerMode && state.isAuthenticated
      ? '${state.serverUrl ?? ''}|${state.authTokens?.sessionId ?? ''}'
      : 'local';

  String _sessionKey(AppState state) =>
      _isOnline(state) ? _accountKey(state) : 'local';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final accountKey = _accountKey(state);
    final sessionKey = _sessionKey(state);
    if (_lastAccountKey == null && _lastSessionKey == null) {
      _lastAccountKey = accountKey;
      _lastSessionKey = sessionKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadCatalog();
      });
      return;
    }
    if (_lastAccountKey != accountKey) {
      _lastAccountKey = accountKey;
      _lastSessionKey = sessionKey;
      _catalogRequestId++;
      _previewRequestId++;
      _isLoadingCatalog = false;
      _isLoadingPreview = false;
      _isApplying = false;
      _catalog = null;
      _selectedOccupations.clear();
      _selectedHomeTraits.clear();
      _selectedTransportModes.clear();
      _previewRules = null;
      _acceptedTemplateIds.clear();
      _errorMessage = 'Sessão alterada. Carregue novamente o catálogo.';
      if (_isOnline(state)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadCatalog();
        });
      }
    } else if (_lastSessionKey != sessionKey) {
      _lastSessionKey = sessionKey;
      _catalogRequestId++;
      _previewRequestId++;
      _isLoadingCatalog = false;
      _isLoadingPreview = false;
      _isApplying = false;
      if (!_isOnline(state)) {
        _errorMessage =
            'Sem conexão com o servidor. Conecte-se para gerar prévia ou aplicar o perfil.';
      } else {
        _errorMessage = null;
        if (_catalog == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadCatalog();
          });
        }
      }
    }
  }

  Future<void> _loadCatalog() async {
    final state = AppScope.of(context);
    if (!_isOnline(state)) {
      setState(() {
        _isLoadingCatalog = false;
        _errorMessage =
            'Conecte-se ao seu servidor para consultar o catálogo de perfis.';
      });
      return;
    }
    final expectedAccountKey = _accountKey(state);
    final requestId = ++_catalogRequestId;
    setState(() {
      _isLoadingCatalog = true;
      _errorMessage = null;
    });
    try {
      final response = await state.apiClient.fetchProfileCatalog();
      if (!mounted ||
          requestId != _catalogRequestId ||
          _accountKey(state) != expectedAccountKey) {
        return;
      }
      if (!_isOnline(state)) {
        setState(
          () => _errorMessage =
              'Sem conexão com o servidor. Conecte-se para continuar.',
        );
        return;
      }
      final validOccupations = response.occupations.map((e) => e.id).toSet();
      final validHomeTraits = response.homeTraits.map((e) => e.id).toSet();
      final validTransportModes = response.transportModes
          .map((e) => e.id)
          .toSet();
      setState(() {
        _catalog = response;
        _selectedOccupations
          ..clear()
          ..addAll(
            response.currentSelection.occupations.where(
              validOccupations.contains,
            ),
          );
        _selectedHomeTraits
          ..clear()
          ..addAll(
            response.currentSelection.homeTraits.where(
              validHomeTraits.contains,
            ),
          );
        _selectedTransportModes
          ..clear()
          ..addAll(
            response.currentSelection.transportModes.where(
              validTransportModes.contains,
            ),
          );
        _previewRules = null;
        _acceptedTemplateIds.clear();
      });
    } on ApiException catch (error) {
      if (!mounted ||
          requestId != _catalogRequestId ||
          _accountKey(state) != expectedAccountKey) {
        return;
      }
      setState(() => _errorMessage = error.message);
    } catch (_) {
      if (!mounted ||
          requestId != _catalogRequestId ||
          _accountKey(state) != expectedAccountKey) {
        return;
      }
      setState(
        () => _errorMessage =
            'Não foi possível carregar o catálogo de perfis no servidor.',
      );
    } finally {
      if (mounted && requestId == _catalogRequestId) {
        setState(() => _isLoadingCatalog = false);
      }
    }
  }

  void _toggleEntry(Set<String> target, String id) {
    setState(() {
      if (!target.add(id)) {
        target.remove(id);
      }
      _previewRequestId++;
      _isLoadingPreview = false;
      _previewRules = null;
      _acceptedTemplateIds.clear();
      _errorMessage = null;
    });
  }

  Future<void> _loadPreview() async {
    final state = AppScope.of(context);
    if (_isLoadingPreview || _isApplying) return;
    if (!_isOnline(state)) {
      setState(
        () => _errorMessage =
            'Sem conexão com o servidor. Conecte-se para gerar a prévia.',
      );
      return;
    }
    final expectedAccountKey = _accountKey(state);
    final requestId = ++_previewRequestId;
    setState(() {
      _isLoadingPreview = true;
      _errorMessage = null;
    });
    try {
      final rules = await state.apiClient.previewProfileRules(
        occupations: _selectedOccupations.toList(growable: false),
        homeTraits: _selectedHomeTraits.toList(growable: false),
        transportModes: _selectedTransportModes.toList(growable: false),
      );
      if (!mounted ||
          requestId != _previewRequestId ||
          _accountKey(state) != expectedAccountKey) {
        return;
      }
      if (!_isOnline(state)) {
        setState(() {
          _previewRules = null;
          _acceptedTemplateIds.clear();
          _errorMessage =
              'Sem conexão com o servidor. Conecte-se para gerar a prévia.';
        });
        return;
      }
      setState(() {
        _previewRules = rules;
        _acceptedTemplateIds
          ..clear()
          ..addAll(rules.map((r) => r.templateId));
      });
    } on ApiException catch (error) {
      if (!mounted ||
          requestId != _previewRequestId ||
          _accountKey(state) != expectedAccountKey) {
        return;
      }
      setState(() {
        _previewRules = null;
        _acceptedTemplateIds.clear();
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted ||
          requestId != _previewRequestId ||
          _accountKey(state) != expectedAccountKey) {
        return;
      }
      setState(() {
        _previewRules = null;
        _acceptedTemplateIds.clear();
        _errorMessage =
            'Não foi possível gerar a prévia de regras no servidor.';
      });
    } finally {
      if (mounted && requestId == _previewRequestId) {
        setState(() => _isLoadingPreview = false);
      }
    }
  }

  Future<void> _applySelectedProfile() async {
    final state = AppScope.of(context);
    if (_isApplying || _isLoadingPreview || _previewRules == null) return;
    if (!_isOnline(state)) {
      setState(
        () => _errorMessage =
            'Sem conexão com o servidor. Conecte-se para aplicar o perfil.',
      );
      return;
    }
    final expectedAccountKey = _accountKey(state);
    setState(() {
      _isApplying = true;
      _errorMessage = null;
    });
    try {
      final saved = await state.apiClient.saveProfileSelection(
        occupations: _selectedOccupations.toList(growable: false),
        homeTraits: _selectedHomeTraits.toList(growable: false),
        transportModes: _selectedTransportModes.toList(growable: false),
        acceptedRuleIds: _acceptedTemplateIds.toList(growable: false),
      );
      if (!mounted || _accountKey(state) != expectedAccountKey) return;
      Navigator.of(context).pop(saved);
    } on ApiException catch (error) {
      if (!mounted || _accountKey(state) != expectedAccountKey) return;
      setState(() => _errorMessage = error.message);
    } catch (_) {
      if (!mounted || _accountKey(state) != expectedAccountKey) return;
      setState(
        () => _errorMessage =
            'Não foi possível aplicar o perfil selecionado no servidor.',
      );
    } finally {
      if (mounted) {
        setState(() => _isApplying = false);
      }
    }
  }

  Widget _buildGroup({
    required BuildContext context,
    required String title,
    required List<ProfileCatalogEntryDto> entries,
    required Set<String> selectedIds,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selectedBg = scheme.primaryContainer;
    final selectedFg = scheme.onPrimaryContainer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: granaBrandFontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: GranaSpacing.xs),
        Wrap(
          spacing: GranaSpacing.sm,
          runSpacing: 6,
          children: [
            for (final entry in entries)
              FilterChip(
                key: Key('profile_chip_${entry.id}'),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                showCheckmark: true,
                selected: selectedIds.contains(entry.id),
                selectedColor: selectedBg,
                checkmarkColor: selectedFg,
                labelStyle: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontWeight: selectedIds.contains(entry.id)
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: selectedIds.contains(entry.id)
                      ? selectedFg
                      : scheme.onSurface,
                ),
                label: Text(entry.label),
                onSelected: _isApplying
                    ? null
                    : (_) => _toggleEntry(selectedIds, entry.id),
              ),
          ],
        ),
        const SizedBox(height: GranaSpacing.md),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final accentFg = isDark
        ? scheme.onPrimaryContainer
        : (tokens.highContrast ? scheme.primary : tokens.essencial);
    final primaryBtnBg = tokens.highContrast || isDark
        ? scheme.primary
        : tokens.essencial;
    final primaryBtnFg = tokens.highContrast || isDark
        ? scheme.onPrimary
        : granaOnAccentColor(context);
    final applyBtnFg = isDark
        ? scheme.onPrimary
        : granaOnAccentColor(context);
    final catalog = _catalog;
    final previewRules = _previewRules;

    return FractionallySizedBox(
      heightFactor: 0.90,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GranaSpacing.lg,
              0,
              GranaSpacing.sm,
              GranaSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CATÁLOGO DO SERVIDOR',
                        style: granaSectionEyebrowStyle(scheme),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Perfis e prévia de regras',
                        style: textTheme.titleLarge?.copyWith(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const TocaCloseCircleButton(),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: _isLoadingCatalog
                ? Center(
                    child: Semantics(
                      label: 'Carregando catálogo de perfis',
                      child: const CircularProgressIndicator(
                        key: Key('profiles_catalog_loading'),
                      ),
                    ),
                  )
                : catalog == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(GranaSpacing.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _errorMessage ??
                                  'Catálogo de perfis indisponível no momento.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: GranaSpacing.md),
                          OutlinedButton.icon(
                            key: const Key('retry_profiles_catalog'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: accentFg,
                            ),
                            onPressed: _loadCatalog,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    children: [
                      if (_errorMessage != null) ...[
                        Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.only(
                              bottom: GranaSpacing.md,
                            ),
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                color: scheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (catalog.occupations.isNotEmpty)
                        _buildGroup(
                          context: context,
                          title: 'Ocupação',
                          entries: catalog.occupations,
                          selectedIds: _selectedOccupations,
                        ),
                      if (catalog.homeTraits.isNotEmpty)
                        _buildGroup(
                          context: context,
                          title: 'Casa e rotina',
                          entries: catalog.homeTraits,
                          selectedIds: _selectedHomeTraits,
                        ),
                      if (catalog.transportModes.isNotEmpty)
                        _buildGroup(
                          context: context,
                          title: 'Transporte',
                          entries: catalog.transportModes,
                          selectedIds: _selectedTransportModes,
                        ),
                      const SizedBox(height: GranaSpacing.xs),
                      FilledButton.icon(
                        key: const Key('preview_profile_rules_button'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          backgroundColor: primaryBtnBg,
                          foregroundColor: primaryBtnFg,
                        ),
                        onPressed: _isLoadingPreview || _isApplying
                            ? null
                            : _loadPreview,
                        icon: _isLoadingPreview
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onSurface,
                                ),
                              )
                            : const Icon(Icons.preview_rounded, size: 18),
                        label: const Text('Ver prévia das regras'),
                      ),
                      if (previewRules != null) ...[
                        const SizedBox(height: GranaSpacing.lg),
                        const Divider(height: 1),
                        const SizedBox(height: GranaSpacing.md),
                        Text(
                          'PRÉVIA ANTES DE APLICAR',
                          style: granaSectionEyebrowStyle(scheme),
                        ),
                        const SizedBox(height: 2),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            previewRules.isEmpty
                                ? 'Nenhuma regra gerada para esta seleção.'
                                : '${_acceptedTemplateIds.length} de ${previewRules.length} '
                                      '${previewRules.length == 1 ? 'regra selecionada' : 'regras selecionadas'} '
                                      'para substituir as regras do perfil atual.',
                            key: const Key('profile_preview_summary'),
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        for (final rule in previewRules)
                          Card(
                            key: Key('preview_rule_${rule.templateId}'),
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                GranaRadius.card,
                              ),
                              side: granaLuxuryBorderSide(scheme),
                            ),
                            child: CheckboxListTile(
                              value: _acceptedTemplateIds.contains(
                                rule.templateId,
                              ),
                              activeColor: primaryBtnBg,
                              checkColor: primaryBtnFg,
                              onChanged: _isApplying
                                  ? null
                                  : (checked) => setState(() {
                                      if (checked == true) {
                                        _acceptedTemplateIds.add(
                                          rule.templateId,
                                        );
                                      } else {
                                        _acceptedTemplateIds.remove(
                                          rule.templateId,
                                        );
                                      }
                                    }),
                              title: Text(
                                rule.name,
                                style: const TextStyle(
                                  fontFamily: granaBrandFontFamily,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (rule.explanation.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      rule.explanation,
                                      style: TextStyle(
                                        fontFamily: granaUiFontFamily,
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      if (rule.category != null)
                                        Text(
                                          rule.category!.label,
                                          style: TextStyle(
                                            fontFamily: granaUiFontFamily,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: isDark || tokens.highContrast
                                                ? scheme.primary
                                                : tokens.essencial,
                                          ),
                                        ),
                                      if (rule.essentiality != null)
                                        Text(
                                          rule.essentiality!.label,
                                          style: TextStyle(
                                            fontFamily: granaUiFontFamily,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? tokens.mata
                                                : Color.lerp(
                                                    tokens.mata,
                                                    scheme.onSurface,
                                                    0.25,
                                                  )!,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: GranaSpacing.md),
                        FilledButton.icon(
                          key: const Key('apply_profile_selection_button'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            backgroundColor: tokens.mata,
                            foregroundColor: applyBtnFg,
                          ),
                          onPressed: _isApplying ? null : _applySelectedProfile,
                          icon: _isApplying
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: scheme.onSurface,
                                  ),
                                )
                              : const Icon(Icons.check_rounded, size: 18),
                          label: Text(
                            _acceptedTemplateIds.isEmpty
                                ? 'Aplicar sem regras de perfil'
                                : 'Aplicar perfil',
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
