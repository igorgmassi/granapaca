import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/planning_pacoca_engine.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_motion.dart';
import 'onboarding_screen.dart';

/// Rule management screen for user-created and profile rules (RF-27).
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final userRules = state.rules
        .where((r) => r.layer == RuleLayer.user)
        .toList(growable: false);
    final profileRules = state.rules
        .where((r) => r.layer == RuleLayer.profile)
        .toList(growable: false);
    final ruleSuggestions = state.repeatedCorrectionRuleSuggestions;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Regras de classificação')),
      body: Column(
        children: [
          if (state.isDemoMode)
            const DemoBanner()
          else if (state.isServerMode && state.isOffline)
            OfflineBanner(
              lastSyncedAt: state.lastSyncedAt,
              onRetry: state.syncFromServer,
            ),
          Expanded(
            child: (state.rules.isEmpty && ruleSuggestions.isEmpty)
                ? EmptyStateView(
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
                  )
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
                          if (ruleSuggestions.isNotEmpty) ...[
                            _RepeatedCorrectionSuggestionsCard(
                              suggestions: ruleSuggestions,
                              state: state,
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
    required this.state,
  });

  final List<RuleSuggestionItem> suggestions;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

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
            Text(
              'APRENDIZADO DETERMINÍSTICO',
              style: granaSectionEyebrowStyle(scheme),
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
            for (final item in suggestions)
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
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: GranaSpacing.sm,
                      runSpacing: 4,
                      children: [
                        FilledButton.tonalIcon(
                          key: Key('apply_rule_sugg_${item.suggestionKey}'),
                          onPressed: () {
                            final created = state
                                .applyRepeatedCorrectionRuleSuggestion(item);
                            if (created != null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Regra permanente criada para "${item.suggestedName}".',
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.bolt_rounded, size: 16),
                          label: const Text('Criar regra em 1 toque'),
                        ),
                        TextButton(
                          key: Key('dismiss_rule_sugg_${item.suggestionKey}'),
                          onPressed: () =>
                              state.dismissRepeatedCorrectionRuleSuggestion(
                                item.suggestionKey,
                              ),
                          child: const Text('Agora não'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
