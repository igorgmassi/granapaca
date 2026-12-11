import 'package:material_ui/material_ui.dart';

import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';

/// Dedicated Review Queue ("A revisar") screen grouping uncategorized expenses
/// by normalized merchant name with count, quick categorization, and
/// "Aplicar às semelhantes" rule creation (RF-31, RF-26).
class ReviewQueueScreen extends StatelessWidget {
  const ReviewQueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final groups = state.reviewQueueGroups;
    final totalTxs = state.reviewQueueTransactionCount;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 62,
        title: Text(
          'A revisar',
          style: textTheme.titleLarge?.copyWith(
            fontFamily: granaBrandFontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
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
          if (state.repeatedCorrectionRuleSuggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.md,
                GranaSpacing.lg,
                0,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: GranaSpacing.maxContentWidth,
                ),
                child: Card(
                  key: const Key('repeated_correction_rule_suggestions'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(GranaRadius.card),
                    side: BorderSide(
                      color: tokens.milho.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Você já corrigiu ${state.repeatedCorrectionRuleSuggestions.first.suggestedName} '
                          '${state.repeatedCorrectionRuleSuggestions.first.manualCorrectionsCount}x manualmente',
                          style: textTheme.labelLarge?.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          state.repeatedCorrectionRuleSuggestions.first.explanation,
                          style: TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              key: Key(
                                'review_apply_rule_sugg_${state.repeatedCorrectionRuleSuggestions.first.suggestionKey}',
                              ),
                              onPressed: () {
                                final item = state
                                    .repeatedCorrectionRuleSuggestions
                                    .first;
                                state.applyRepeatedCorrectionRuleSuggestion(
                                  item,
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Regra permanente criada para "${item.suggestedName}".',
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.bolt_rounded, size: 16),
                              label: const Text('Criar regra em 1 toque'),
                            ),
                            TextButton(
                              onPressed: () => state
                                  .dismissRepeatedCorrectionRuleSuggestion(
                                    state
                                        .repeatedCorrectionRuleSuggestions
                                        .first
                                        .suggestionKey,
                                  ),
                              child: const Text('Dispensar'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: groups.isEmpty
                ? const TocaEntrance(
                    delayMs: 30,
                    durationMs: 360,
                    slideY: 14,
                    beginScale: 0.96,
                    child: EmptyStateView(
                      eyebrow: 'TUDO EM DIA',
                      positive: true,
                      icon: Icons.check_rounded,
                      title: 'Tudo classificado por aqui!',
                      subtitle:
                          'Todas as suas despesas já possuem categoria. Quando '
                          'aparecerem compras sem categoria, elas serão '
                          'agrupadas aqui por estabelecimento.',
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
                            TocaEntrance(
                              delayMs: 0,
                              durationMs: 280,
                              child: Container(
                            padding: const EdgeInsets.all(GranaSpacing.lg),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? scheme.surfaceContainerLow
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(
                                GranaRadius.bento,
                              ),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(
                                  alpha: isDark ? 0.9 : 0.65,
                                ),
                              ),
                              boxShadow: isDark
                                  ? null
                                  : [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.032,
                                        ),
                                        blurRadius: 16,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(
                                      alpha: 0.14,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: TocaIcon(
                                      TocaIconKind.checklist,
                                      size: 20,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'FILA DE REVISÃO',
                                        style: granaSectionEyebrowStyle(scheme),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${groups.length} '
                                        '${groups.length == 1 ? 'estabelecimento' : 'estabelecimentos'} '
                                        '· $totalTxs '
                                        '${totalTxs == 1 ? 'transação' : 'transações'} '
                                        'sem categoria',
                                        key: const Key('review_queue_summary'),
                                        style: textTheme.titleSmall?.copyWith(
                                          fontFamily: granaBrandFontFamily,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                          for (final (idx, group) in groups.indexed) ...[
                            TocaEntrance(
                              delayMs: (55 + idx * 40).clamp(0, 220),
                              durationMs: 300,
                              child: TocaPressScale(
                                pressedScale: 0.985,
                                child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: isDark
                                    ? scheme.surfaceContainerLow
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.card,
                                ),
                                border: Border.all(
                                  color: scheme.outlineVariant.withValues(
                                    alpha: isDark ? 0.85 : 0.55,
                                  ),
                                ),
                                boxShadow: isDark
                                    ? null
                                    : [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.03,
                                          ),
                                          blurRadius: 14,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.card,
                                ),
                                child: InkWell(
                                  key: Key('review_group_${group.merchantKey}'),
                                  borderRadius: BorderRadius.circular(
                                    GranaRadius.card,
                                  ),
                                  onTap: () => _openQuickClassifySheet(
                                    context,
                                    state,
                                    group,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: tokens.milho.withValues(
                                              alpha: 0.20,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.help_outline_rounded,
                                            color: tokens.sobreMilho,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                group.displayName,
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                      fontFamily:
                                                          granaBrandFontFamily,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              const SizedBox(height: 5),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? scheme
                                                                .surfaceContainerHighest
                                                          : const Color(
                                                              0xFFF2F2F6,
                                                            ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            GranaRadius.pill,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      '${group.count} '
                                                      '${group.count == 1 ? 'transação' : 'transações'}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: scheme
                                                            .onSurfaceVariant,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    'Sem categoria',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: GranaSpacing.md),
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            MoneyText(
                                              cents: group.totalCents,
                                              hideValues: state.hideValues,
                                              smallCents: true,
                                              centsScale: 0.74,
                                              centsOpacity: 0.52,
                                              style: tokens.valorLinha.copyWith(
                                                fontFamily:
                                                    granaBrandFontFamily,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: scheme.primary
                                                    .withValues(alpha: 0.14),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      GranaRadius.pill,
                                                    ),
                                              ),
                                              child: Text(
                                                'Classificar',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: scheme.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            ),
                            ),
                            const SizedBox(height: 10),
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

  Future<void> _openQuickClassifySheet(
    BuildContext context,
    AppState state,
    ReviewQueueGroup group,
  ) {
    if (!state.canEditTransactions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return Future<void>.value();
    }

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _QuickClassifySheet(group: group),
    );
  }
}

class _QuickClassifySheet extends StatefulWidget {
  const _QuickClassifySheet({required this.group});

  final ReviewQueueGroup group;

  @override
  State<_QuickClassifySheet> createState() => _QuickClassifySheetState();
}

class _QuickClassifySheetState extends State<_QuickClassifySheet> {
  SpendingCategory? _selectedCategory;
  Essentiality? _selectedEssentiality;

  Future<void> _save(AppState state) async {
    if (!state.canEditTransactions) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    final category = _selectedCategory;
    if (category == null) return;

    final leadTx = widget.group.transactions.first;
    final created = state.adjustTransaction(
      txId: leadTx.id,
      category: category,
      changeCategory: true,
      essentiality: _selectedEssentiality,
      changeEssentiality: _selectedEssentiality != null,
    );
    if (created.isEmpty) return;

    if (!mounted) return;
    final otherCount = widget.group.count - 1;
    final applySimilar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Aplicar às semelhantes?'),
        content: Text(
          otherCount > 0
              ? 'Existem mais $otherCount transação(ões) de '
                    '"${widget.group.displayName}". Deseja criar uma regra '
                    'para aplicar ${category.label} a todas elas e às próximas '
                    'compras semelhantes?'
              : 'Deseja criar uma regra para aplicar ${category.label} '
                    'automaticamente às próximas compras de '
                    '"${widget.group.displayName}"?',
        ),
        actions: [
          TextButton(
            key: const Key('review_only_this_button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Só esta'),
          ),
          FilledButton(
            key: const Key('review_apply_similar_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Aplicar às semelhantes'),
          ),
        ],
      ),
    );

    if (applySimilar == true) {
      state.createUserRuleFromTransaction(
        txId: leadTx.id,
        category: category,
        essentiality: _selectedEssentiality,
      );
    }

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          applySimilar == true
              ? 'Classificação salva e regra criada para "${widget.group.displayName}".'
              : 'Transação classificada em ${category.label}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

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
              'CLASSIFICAÇÃO RÁPIDA',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              widget.group.displayName,
              style: textTheme.titleLarge?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.group.count} '
              '${widget.group.count == 1 ? 'transação' : 'transações'} sem categoria',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.lg),
            Text(
              'Escolha uma categoria',
              style: textTheme.labelLarge?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                for (final c in SpendingCategory.values)
                  () {
                    final selected = _selectedCategory == c;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('review_cat_${c.name}'),
                        onTap: () => setState(() => _selectedCategory = c),
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        child: AnimatedContainer(
                          duration: GranaMotion.duration(
                            context,
                            GranaMotion.fast,
                          ),
                          padding: const EdgeInsets.fromLTRB(8, 6, 13, 6),
                          decoration: granaFlamePillDecoration(
                            context,
                            selected: selected,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CategoryClayIcon(
                                category: c,
                                size: 22,
                                fallbackIconSize: 16,
                                fallbackColor: selected
                                    ? Colors.white
                                    : tokens.colorForCategory(c),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                c.label,
                                style: TextStyle(
                                  fontFamily: selected
                                      ? granaBrandFontFamily
                                      : granaUiFontFamily,
                                  fontSize: 12.5,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: selected
                                      ? Colors.white
                                      : scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }(),
              ],
            ),
            const SizedBox(height: GranaSpacing.lg),
            Text(
              'Essencialidade (opcional e independente)',
              style: textTheme.labelLarge?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                for (final e in Essentiality.values)
                  () {
                    final selected = _selectedEssentiality == e;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('review_ess_${e.name}'),
                        onTap: () => setState(() {
                          _selectedEssentiality =
                              _selectedEssentiality == e ? null : e;
                        }),
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        child: AnimatedContainer(
                          duration: GranaMotion.duration(
                            context,
                            GranaMotion.fast,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: granaFlamePillDecoration(
                            context,
                            selected: selected,
                          ),
                          child: Text(
                            e.label,
                            style: TextStyle(
                              fontFamily: selected
                                  ? granaBrandFontFamily
                                  : granaUiFontFamily,
                              fontSize: 12.5,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: selected
                                  ? Colors.white
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
              ],
            ),
            const SizedBox(height: GranaSpacing.xl),
            FilledButton.icon(
              key: const Key('review_save_button'),
              onPressed: _selectedCategory == null ? null : () => _save(state),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Salvar classificação'),
            ),
          ],
        ),
      ),
    );
  }
}
