import 'package:material_ui/material_ui.dart';

import '../demo/demo_data.dart';
import '../finance/model.dart';
import '../finance/planning_pacoca_engine.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_motion.dart';

/// Planejamento tab inside Gastos: End-of-Month Projection (excluding
/// atypical expenses), Monthly Category Budgets, Financial Goals with
/// contribution dialog, Detected Subscriptions, and Natural-Language Custom
/// Spending Alerts.
class SpendingPlanningTab extends StatefulWidget {
  const SpendingPlanningTab({super.key});

  @override
  State<SpendingPlanningTab> createState() => _SpendingPlanningTabState();
}

class _SpendingPlanningTabState extends State<SpendingPlanningTab> {
  final TextEditingController _alertInputController = TextEditingController();
  final Set<String> _pendingDeletedBudgetIds = {};
  final Set<String> _pendingDeletedGoalIds = {};
  final Set<String> _pendingDeletedAlertRuleIds = {};
  String? _alertInputError;

  @override
  void dispose() {
    _alertInputController.dispose();
    super.dispose();
  }

  Future<void> _showAddBudgetDialog(BuildContext context, AppState state) =>
      showDialog<void>(
        context: context,
        builder: (_) => _AddBudgetDialog(state: state),
      );

  Future<void> _showEditBudgetDialog(
    BuildContext context,
    AppState state,
    Budget budget,
  ) {
    if (!state.canEditTransactions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return Future<void>.value();
    }
    return showDialog<void>(
      context: context,
      builder: (_) => _AddBudgetDialog(state: state, existingBudget: budget),
    );
  }

  Future<void> _showAddGoalDialog(BuildContext context, AppState state) =>
      showDialog<void>(
        context: context,
        builder: (_) => _AddGoalDialog(state: state),
      );

  Future<void> _showEditGoalDialog(
    BuildContext context,
    AppState state,
    Goal goal,
  ) {
    if (!state.canEditTransactions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return Future<void>.value();
    }
    return showDialog<void>(
      context: context,
      builder: (_) => _AddGoalDialog(state: state, existingGoal: goal),
    );
  }

  Future<void> _showContributeGoalDialog(
    BuildContext context,
    AppState state,
    Goal goal,
  ) => showDialog<void>(
    context: context,
    builder: (_) => _ContributeGoalDialog(state: state, goal: goal),
  );

  Future<bool> _confirmDeletion(
    BuildContext context, {
    required String title,
    required String message,
    String? messageSemanticsLabel,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('planning_confirm_delete_dialog'),
        title: Text(title),
        content: Text(message, semanticsLabel: messageSemanticsLabel),
        actions: [
          TextButton(
            key: const Key('planning_confirm_delete_cancel'),
            style: TextButton.styleFrom(
              minimumSize: const Size(
                GranaSpacing.alvoDeToque,
                GranaSpacing.alvoDeToque,
              ),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('planning_confirm_delete_confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
              minimumSize: const Size(
                GranaSpacing.alvoDeToque,
                GranaSpacing.alvoDeToque,
              ),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _scheduleDeferredDeletion(
    ScaffoldMessengerState messenger, {
    required String message,
    String? semanticsLabel,
    required Set<String> pendingIds,
    required String entityId,
    required VoidCallback onCommitDelete,
  }) {
    pendingIds.add(entityId);
    setState(() {});
    messenger.hideCurrentSnackBar();
    var undone = false;
    final snackController = messenger.showSnackBar(
      SnackBar(
        content: Text(message, semanticsLabel: semanticsLabel),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            undone = true;
            pendingIds.remove(entityId);
            if (mounted) {
              setState(() {});
            }
          },
        ),
      ),
    );
    snackController.closed.then((reason) {
      final stillPending = pendingIds.remove(entityId);
      if (undone || reason == SnackBarClosedReason.action || !stillPending) {
        return;
      }
      onCommitDelete();
      if (mounted) {
        setState(() {});
      }
    });
  }

  Future<void> _confirmDeleteBudget(
    BuildContext context,
    AppState state,
    Budget budget,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!state.canEditTransactions) {
      messenger.showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    final categoryLabel = budget.category.label;
    final confirmed = await _confirmDeletion(
      context,
      title: 'Excluir orçamento?',
      message:
          'O limite mensal de $categoryLabel será removido. Você poderá '
          'desfazer logo em seguida.',
    );
    if (!confirmed || !mounted) return;
    if (!state.canEditTransactions) {
      messenger.showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    _scheduleDeferredDeletion(
      messenger,
      message: 'Orçamento de $categoryLabel excluído.',
      pendingIds: _pendingDeletedBudgetIds,
      entityId: budget.id,
      onCommitDelete: () => state.deleteBudget(budget.id),
    );
  }

  Future<void> _confirmDeleteGoal(
    BuildContext context,
    AppState state,
    Goal goal,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!state.canEditTransactions) {
      messenger.showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    final maskedName = maskCurrencyText(goal.name, state.hideValues);
    final nameSemantics = maskedSemanticsLabel(goal.name, state.hideValues);
    final confirmed = await _confirmDeletion(
      context,
      title: 'Excluir meta?',
      message:
          'A meta "$maskedName" será removida. Você poderá desfazer logo em '
          'seguida mantendo o valor guardado.',
      messageSemanticsLabel: nameSemantics == null
          ? null
          : 'A meta "$nameSemantics" será removida. Você poderá desfazer logo '
                'em seguida mantendo o valor guardado.',
    );
    if (!confirmed || !mounted) return;
    if (!state.canEditTransactions) {
      messenger.showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    final freshMaskedName = maskCurrencyText(goal.name, state.hideValues);
    final freshNameSemantics = maskedSemanticsLabel(
      goal.name,
      state.hideValues,
    );
    _scheduleDeferredDeletion(
      messenger,
      message: 'Meta "$freshMaskedName" excluída.',
      semanticsLabel: freshNameSemantics == null
          ? null
          : 'Meta "$freshNameSemantics" excluída.',
      pendingIds: _pendingDeletedGoalIds,
      entityId: goal.id,
      onCommitDelete: () => state.deleteGoal(goal.id),
    );
  }

  Future<void> _confirmDeleteAlertRule(
    BuildContext context,
    AppState state,
    SpendingAlertRule rule,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!state.canEditTransactions) {
      messenger.showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    final maskedLabel = maskAlertExpression(rule.label, state.hideValues);
    final labelSemantics = maskedAlertSemanticsLabel(
      rule.label,
      state.hideValues,
    );
    final confirmed = await _confirmDeletion(
      context,
      title: 'Excluir alerta?',
      message:
          'O alerta "$maskedLabel" será removido. Você poderá desfazer logo em '
          'seguida.',
      messageSemanticsLabel: labelSemantics == null
          ? null
          : 'O alerta "$labelSemantics" será removido. Você poderá desfazer '
                'logo em seguida.',
    );
    if (!confirmed || !mounted) return;
    if (!state.canEditTransactions) {
      messenger.showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }
    final freshMaskedLabel = maskAlertExpression(rule.label, state.hideValues);
    final freshLabelSemantics = maskedAlertSemanticsLabel(
      rule.label,
      state.hideValues,
    );
    _scheduleDeferredDeletion(
      messenger,
      message: 'Alerta "$freshMaskedLabel" excluído.',
      semanticsLabel: freshLabelSemantics == null
          ? null
          : 'Alerta "$freshLabelSemantics" excluído.',
      pendingIds: _pendingDeletedAlertRuleIds,
      entityId: rule.id,
      onCommitDelete: () => state.deleteSpendingAlertRule(rule.id),
    );
  }

  void _addCustomAlertRule(AppState state) {
    final created = state.addSpendingAlertRuleFromText(
      _alertInputController.text,
    );
    if (created == null) {
      setState(() {
        _alertInputError =
            'Informe um valor e alvo claros (ex.: "me avise quando delivery '
            'passar de R\$ 300").';
      });
      return;
    }
    setState(() {
      _alertInputError = null;
      _alertInputController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Alerta criado: ${maskCurrencyText(created.label, state.hideValues)}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final data = state.effectiveDataset;
    final month = state.spendingMonth;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final (from, to) = monthRange(month);
    final monthSpendingTxs = data.transactions
        .where(
          (t) =>
              isSpending(t) &&
              !t.date.isBefore(from) &&
              t.date.isBefore(to),
        )
        .toList(growable: false);
    final ranking = categoryRanking(monthSpendingTxs);
    final spentByCat = {for (final c in ranking) c.category: c.cents};

    final projection = projectMonthEndSpending(
      data.transactions,
      month,
      data.today,
    );
    final radar = state.subscriptionsRadar;
    final reserve = state.emergencyReserveReport;
    final horizonByGoalId = {
      for (final plan in state.goalHorizonPlans) plan.goal.id: plan,
    };

    final visibleBudgets = state.budgets
        .where((b) => !_pendingDeletedBudgetIds.contains(b.id))
        .toList(growable: false);
    final visibleGoals = state.goals
        .where((g) => !_pendingDeletedGoalIds.contains(g.id))
        .toList(growable: false);
    final visibleAlertRules = state.spendingAlertRules
        .where((r) => !_pendingDeletedAlertRuleIds.contains(r.id))
        .toList(growable: false);

    final isDark = scheme.brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        GranaSpacing.lg,
        GranaSpacing.md,
        GranaSpacing.lg,
        GranaSpacing.xxl,
      ),
      children: [
        // Month selector
        TocaEntrance(
          delayMs: 0,
          durationMs: 400,
          slideY: 16,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, m) in state.availableMonths.indexed) ...[
                  if (i > 0) const SizedBox(width: GranaSpacing.sm),
                  () {
                    final isSelected =
                        m.year == month.year && m.month == month.month;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: Key('planning_month_${m.year}_${m.month}'),
                        onTap: () => state.setSpendingFilters(month: m),
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        child: AnimatedContainer(
                          duration: GranaMotion.duration(
                            context,
                            GranaMotion.fast,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: granaFlamePillDecoration(
                            context,
                            selected: isSelected,
                          ),
                          child: Text(
                            formatShortMonth(m),
                            style: TextStyle(
                              fontFamily: isSelected
                                  ? granaBrandFontFamily
                                  : granaUiFontFamily,
                              fontSize: 12.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: isSelected
                                  ? Colors.white
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    );
                  }(),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: GranaSpacing.lg),

        // 1. End-of-Month Projection (excluding atypical expenses)
        TocaEntrance(
          delayMs: 70,
          child: Card(
            key: const Key('planning_projection_card'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GranaRadius.bento),
            side: granaLuxuryBorderSide(scheme),
          ),
          child: Padding(
            padding: const EdgeInsets.all(GranaSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: GranaSpacing.sm,
                    runSpacing: GranaSpacing.xs,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'RITMO DO MÊS',
                            style: granaSectionEyebrowStyle(scheme),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Projeção de fim do mês',
                            style: textTheme.titleMedium?.copyWith(
                              fontFamily: granaBrandFontFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? scheme.surfaceContainerHighest
                              : scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(GranaRadius.pill),
                        ),
                        child: Text(
                          'Dia ${projection.elapsedDays} de ${projection.totalDays}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  'Calculada sobre o ritmo diário de gastos regulares, '
                  'sem distorção por despesas atípicas.',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: GranaSpacing.md),
                Wrap(
                  spacing: GranaSpacing.xl,
                  runSpacing: GranaSpacing.md,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Projeção regular (${formatShortMonth(month)})',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        TocaAnimatedMoneyText(
                          key: const Key('planning_projected_regular'),
                          cents: projection.projectedRegularCents,
                          hideValues: state.hideValues,
                          smallCents: true,
                          centsScale: 0.68,
                          centsOpacity: 0.52,
                          animateFromZero: true,
                          duration: const Duration(milliseconds: 520),
                          style: tokens.valorGrande.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gasto regular acumulado',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        TocaAnimatedMoneyText(
                          cents: projection.regularSpentCents,
                          hideValues: state.hideValues,
                          smallCents: true,
                          centsScale: 0.74,
                          centsOpacity: 0.52,
                          animateFromZero: true,
                          duration: const Duration(milliseconds: 520),
                          style: tokens.valorLinha.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (projection.atypicalCount > 0) ...[
                  const SizedBox(height: GranaSpacing.md),
                  Container(
                    key: const Key('planning_atypical_exclusion_note'),
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    decoration: BoxDecoration(
                      color: scheme.tertiaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(GranaRadius.chip),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 18,
                          color: scheme.onTertiaryContainer,
                        ),
                        const SizedBox(width: GranaSpacing.sm),
                        Expanded(
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: GranaSpacing.sm,
                            runSpacing: GranaSpacing.xs,
                            children: [
                              Text(
                                '${projection.atypicalCount} despesa(s) atípica(s) '
                                'excluída(s) da projeção diária.',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onTertiaryContainer,
                                ),
                              ),
                              MoneyText(
                                cents: projection.atypicalSpentCents,
                                hideValues: state.hideValues,
                                style: tokens.valorLinha.copyWith(
                                  fontSize: 13,
                                  color: scheme.onTertiaryContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          ),
        ),
        const SizedBox(height: GranaSpacing.lg),

        // 2. Monthly Category Budgets
        TocaEntrance(
          delayMs: 145,
          child: Card(
            key: const Key('planning_budgets_card'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GranaRadius.bento),
            side: granaLuxuryBorderSide(scheme),
          ),
          child: Padding(
            padding: const EdgeInsets.all(GranaSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: GranaSpacing.sm,
                    runSpacing: GranaSpacing.xs,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LIMITES',
                            style: granaSectionEyebrowStyle(scheme),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Orçamentos mensais',
                            style: textTheme.titleMedium?.copyWith(
                              fontFamily: granaBrandFontFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      TextButton.icon(
                        key: const Key('add_budget_button'),
                        onPressed: () => _showAddBudgetDialog(context, state),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Novo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GranaSpacing.sm),
                if (visibleBudgets.isEmpty)
                  Text(
                    'Nenhum orçamento definido. Crie limites mensais por '
                    'categoria para acompanhar seu ritmo.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  )
                else
                  for (final budget in visibleBudgets) ...[
                    () {
                      final spent = spentByCat[budget.category] ?? 0;
                      final ratio = budget.limitCents <= 0
                          ? 0.0
                          : spent / budget.limitCents;
                      final exceeded = spent > budget.limitCents;
                      final nearAlert =
                          !exceeded && ratio >= budget.alertThreshold;
                      final barColor = exceeded
                          ? scheme.error
                          : (nearAlert
                                ? tokens.milho
                                : tokens.colorForCategory(budget.category));

                      return Padding(
                        padding: const EdgeInsets.only(bottom: GranaSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? scheme.surfaceContainerHighest
                                        : scheme.surfaceContainer,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: CategoryClayIcon(
                                      category: budget.category,
                                      size: 24,
                                      fallbackIconSize: 17,
                                      fallbackColor: tokens.colorForCategory(
                                        budget.category,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    budget.category.label,
                                    style: TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: GranaSpacing.xs,
                              runSpacing: GranaSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.end,
                              children: [
                                if (exceeded || nearAlert)
                                  Container(
                                    margin: const EdgeInsets.only(
                                      right: GranaSpacing.xs,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: exceeded
                                          ? scheme.errorContainer
                                          : tokens.milho.withValues(alpha: 0.3),
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.chip,
                                      ),
                                    ),
                                    child: Text(
                                      exceeded ? 'Acima' : 'Atenção',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: exceeded
                                            ? scheme.onErrorContainer
                                            : tokens.sobreMilho,
                                      ),
                                    ),
                                  ),
                                Text(
                                  formatPercent(ratio, decimals: 0),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: GranaTokens.tabularFeatures,
                                  ),
                                ),
                                IconButton(
                                  key: Key('edit_budget_${budget.id}'),
                                  tooltip:
                                      'Editar orçamento de '
                                      '${budget.category.label}',
                                  constraints: const BoxConstraints(
                                    minWidth: GranaSpacing.alvoDeToque,
                                    minHeight: GranaSpacing.alvoDeToque,
                                  ),
                                  onPressed: () => _showEditBudgetDialog(
                                    context,
                                    state,
                                    budget,
                                  ),
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                  ),
                                ),
                                IconButton(
                                  key: Key('delete_budget_${budget.id}'),
                                  tooltip:
                                      'Excluir orçamento de '
                                      '${budget.category.label}',
                                  constraints: const BoxConstraints(
                                    minWidth: GranaSpacing.alvoDeToque,
                                    minHeight: GranaSpacing.alvoDeToque,
                                  ),
                                  onPressed: () => _confirmDeleteBudget(
                                    context,
                                    state,
                                    budget,
                                  ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                MoneyText(
                                  cents: spent,
                                  hideValues: state.hideValues,
                                  style: tokens.valorLinha.copyWith(
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  ' de ',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                MoneyText(
                                  cents: budget.limitCents,
                                  hideValues: state.hideValues,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: GranaTokens.tabularFeatures,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final alertX =
                                    constraints.maxWidth *
                                    budget.alertThreshold.clamp(0.1, 0.98);
                                return Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
                                      child: Container(
                                        height: 10,
                                        color: scheme.surfaceContainerHighest,
                                        alignment: Alignment.centerLeft,
                                        child: TweenAnimationBuilder<double>(
                                          tween: Tween<double>(
                                            begin: 0.0,
                                            end: ratio.clamp(0.0, 1.0),
                                          ),
                                          duration: GranaMotion.duration(
                                            context,
                                            const Duration(milliseconds: 440),
                                          ),
                                          curve: Curves.easeOutCubic,
                                          builder: (context, factor, _) =>
                                              FractionallySizedBox(
                                                widthFactor: factor,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    gradient: LinearGradient(
                                                      colors: [
                                                        Color.lerp(
                                                              barColor,
                                                              Colors.black,
                                                              0.12,
                                                            ) ??
                                                            barColor,
                                                        barColor,
                                                        Color.lerp(
                                                              barColor,
                                                              Colors.white,
                                                              0.22,
                                                            ) ??
                                                            barColor,
                                                      ],
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          GranaRadius.pill,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: alertX,
                                      child: Container(
                                        width: 2,
                                        height: 14,
                                        color: scheme.onSurface.withValues(
                                          alpha: 0.55,
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      );
                    }(),
                  ],
              ],
            ),
          ),
          ),
        ),
        const SizedBox(height: GranaSpacing.lg),

        // 2b. Guided Emergency Reserve (3 / 6 / 12 months strictly Essential)
        _EmergencyReserveCard(reserve: reserve, state: state),
        const SizedBox(height: GranaSpacing.lg),

        // 3. Financial Goals ("Caixinhas por prazo")
        TocaEntrance(
          delayMs: 40,
          durationMs: 360,
          slideY: 14,
          child: Card(
            key: const Key('planning_goals_card'),
          child: Padding(
            padding: const EdgeInsets.all(GranaSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: GranaSpacing.sm,
                    runSpacing: GranaSpacing.xs,
                    children: [
                      Text(
                        'Metas financeiras',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton.icon(
                        key: const Key('add_goal_button'),
                        onPressed: () => _showAddGoalDialog(context, state),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Nova'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GranaSpacing.sm),
                if (visibleGoals.isEmpty)
                  Text(
                    'Nenhuma meta criada ainda. Cadastre reservas ou objetivos '
                    'para acompanhar cada aporte.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  )
                else
                  for (final goal in visibleGoals) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: GranaSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? scheme.surfaceContainerHighest
                                      : scheme.surfaceContainer,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: GoalClayIcon(
                                    goalName: goal.name,
                                    size: 26,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      goal.name,
                                      style: const TextStyle(
                                        fontFamily: granaBrandFontFamily,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (goal.targetDate != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          'Prazo: ${formatFullDate(goal.targetDate!)}',
                                          style: TextStyle(
                                            fontFamily: granaUiFontFamily,
                                            fontSize: 11,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    if (horizonByGoalId[goal.id] != null)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 2,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 1.5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: scheme
                                                    .surfaceContainerHighest,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      GranaRadius.pill,
                                                    ),
                                              ),
                                              child: Text(
                                                horizonByGoalId[goal.id]!
                                                    .horizon
                                                    .label,
                                                style: TextStyle(
                                                  fontFamily: granaUiFontFamily,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            if (!goal.isCompleted &&
                                                horizonByGoalId[goal.id]!
                                                        .suggestedMonthlyCents >
                                                    0)
                                              Wrap(
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    'Ritmo: ',
                                                    style: TextStyle(
                                                      fontFamily:
                                                          granaUiFontFamily,
                                                      fontSize: 11,
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                  MoneyText(
                                                    cents:
                                                        horizonByGoalId[goal
                                                                .id]!
                                                            .suggestedMonthlyCents,
                                                    hideValues:
                                                        state.hideValues,
                                                    style: TextStyle(
                                                      fontFamily:
                                                          granaUiFontFamily,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                  Text(
                                                    '/mês',
                                                    style: TextStyle(
                                                      fontFamily:
                                                          granaUiFontFamily,
                                                      fontSize: 11,
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: GranaSpacing.xs,
                            runSpacing: GranaSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.end,
                            children: [
                              if (goal.isCompleted)
                                Container(
                                  margin: const EdgeInsets.only(
                                    right: GranaSpacing.xs,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.mata.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.chip,
                                    ),
                                  ),
                                  child: Text(
                                    'Concluída',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.mata,
                                    ),
                                  ),
                                ),
                              TextButton(
                                key: Key('goal_contribute_${goal.id}'),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(
                                    GranaSpacing.alvoDeToque,
                                    GranaSpacing.alvoDeToque,
                                  ),
                                ),
                                onPressed: () => _showContributeGoalDialog(
                                  context,
                                  state,
                                  goal,
                                ),
                                child: const Text('Aportar'),
                              ),
                              IconButton(
                                key: Key('edit_goal_${goal.id}'),
                                tooltip: 'Editar meta ${goal.name}',
                                constraints: const BoxConstraints(
                                  minWidth: GranaSpacing.alvoDeToque,
                                  minHeight: GranaSpacing.alvoDeToque,
                                ),
                                onPressed: () =>
                                    _showEditGoalDialog(context, state, goal),
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                ),
                              ),
                              IconButton(
                                key: Key('delete_goal_${goal.id}'),
                                tooltip:
                                    'Excluir meta '
                                    '${maskedSemanticsLabel(goal.name, state.hideValues) ?? maskCurrencyText(goal.name, state.hideValues)}',
                                constraints: const BoxConstraints(
                                  minWidth: GranaSpacing.alvoDeToque,
                                  minHeight: GranaSpacing.alvoDeToque,
                                ),
                                onPressed: () =>
                                    _confirmDeleteGoal(context, state, goal),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: GranaSpacing.sm,
                              runSpacing: GranaSpacing.xs,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    MoneyText(
                                      cents: goal.currentCents,
                                      hideValues: state.hideValues,
                                      style: tokens.valorLinha.copyWith(
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      ' de ',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                    MoneyText(
                                      cents: goal.targetCents,
                                      hideValues: state.hideValues,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: scheme.onSurfaceVariant,
                                        fontFeatures:
                                            GranaTokens.tabularFeatures,
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  formatPercent(goal.progress, decimals: 0),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.mata,
                                    fontFeatures: GranaTokens.tabularFeatures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                            child: LinearProgressIndicator(
                              value: goal.progress,
                              minHeight: 10,
                              color: tokens.mata,
                              backgroundColor: scheme.surfaceContainerHighest,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
              ],
            ),
          ),
          ),
        ),
        const SizedBox(height: GranaSpacing.lg),

        // 4. Evolved Subscriptions Radar (silent price increases + due calendar)
        TocaEntrance(
          delayMs: 40,
          durationMs: 360,
          slideY: 14,
          child: Card(
            key: const Key('planning_subscriptions_card'),
            child: Padding(
              key: const Key('subscriptions_radar_section'),
              padding: const EdgeInsets.all(GranaSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: GranaSpacing.sm,
                      runSpacing: GranaSpacing.xs,
                      children: [
                        Text(
                          'Assinaturas e recorrências detectadas',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (radar.subscriptions.isNotEmpty)
                          MoneyText(
                            cents: radar.monthlyTotalCents,
                            hideValues: state.hideValues,
                            style: tokens.valorLinha,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Cobranças identificadas automaticamente em 2 ou mais meses, '
                    'com radar de aumentos silenciosos e calendário de vencimentos.',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (radar.priceIncreases.isNotEmpty) ...[
                    const SizedBox(height: GranaSpacing.md),
                    Container(
                      key: const Key('subscriptions_price_increase_banner'),
                      padding: const EdgeInsets.all(GranaSpacing.md),
                      decoration: BoxDecoration(
                        color: tokens.milho.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(GranaRadius.card),
                        border: Border.all(
                          color: tokens.milho.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Aumento silencioso detectado (${radar.priceIncreases.length})',
                            style: TextStyle(
                              fontFamily: granaBrandFontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: scheme.brightness == Brightness.dark
                                  ? tokens.milho
                                  : tokens.sobreMilho,
                            ),
                          ),
                          const SizedBox(height: 4),
                          for (final inc in radar.priceIncreases)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: GranaSpacing.xs,
                                  runSpacing: 2,
                                  children: [
                                    Text(
                                      '${inc.displayName} (+${inc.increasePercent.toStringAsFixed(1)}%)',
                                      style: TextStyle(
                                        fontFamily: granaUiFontFamily,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color:
                                            scheme.brightness == Brightness.dark
                                            ? tokens.milho
                                            : tokens.sobreMilho,
                                      ),
                                    ),
                                    MoneyText(
                                      cents: inc.increaseCents,
                                      hideValues: state.hideValues,
                                      showPlusSign: true,
                                      style: tokens.valorLinha.copyWith(
                                        fontSize: 12.5,
                                        color:
                                            scheme.brightness == Brightness.dark
                                            ? tokens.milho
                                            : tokens.sobreMilho,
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
                  if (radar.dueCalendar.isNotEmpty) ...[
                    const SizedBox(height: GranaSpacing.md),
                    Text(
                      'Próximos vencimentos',
                      style: textTheme.labelLarge?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final cal in radar.dueCalendar.take(4))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(
                                GranaRadius.pill,
                              ),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${cal.displayName} · em ${cal.daysUntilDue}d · ',
                                  style: const TextStyle(
                                    fontFamily: granaUiFontFamily,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                MoneyText(
                                  cents: cal.expectedAmountCents,
                                  hideValues: state.hideValues,
                                  style: tokens.valorLinha.copyWith(
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.md),
                  if (radar.subscriptions.isEmpty)
                    Text(
                      'Nenhuma recorrência detectada ainda.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    )
                  else
                    for (final sub in radar.subscriptions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                iconForOptionalCategory(sub.category),
                                color: tokens.colorForOptionalCategory(
                                  sub.category,
                                ),
                              ),
                              title: Text(
                                sub.displayName,
                                style: const TextStyle(
                                  fontFamily: granaUiFontFamily,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                'Dia típico ${sub.averageDayOfMonth} · '
                                '${sub.monthsDetected} meses detectados'
                                '${sub.preferenceStatus == 'confirmed' ? ' · Confirmada' : ''}',
                              ),
                              trailing: MoneyText(
                                cents: sub.estimatedMonthlyCents,
                                hideValues: state.hideValues,
                                style: tokens.valorLinha.copyWith(fontSize: 14),
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (sub.preferenceStatus != 'confirmed')
                                  TextButton.icon(
                                    key: Key(
                                      'sub_confirm_${sub.merchantNormalized}',
                                    ),
                                    onPressed: () =>
                                        state.setSubscriptionPreference(
                                          merchantNormalized:
                                              sub.merchantNormalized,
                                          status: 'confirmed',
                                          expectedDay: sub.averageDayOfMonth,
                                        ),
                                    icon: const Icon(
                                      Icons.check_circle_outline_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Confirmar uso'),
                                  ),
                                TextButton.icon(
                                  key: Key(
                                    'sub_ignore_${sub.merchantNormalized}',
                                  ),
                                  onPressed: () =>
                                      state.setSubscriptionPreference(
                                        merchantNormalized:
                                            sub.merchantNormalized,
                                        status: 'ignored',
                                      ),
                                  icon: const Icon(
                                    Icons.notifications_off_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('Silenciar'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: GranaSpacing.lg),

        // 5. Custom Natural-Language Spending Alerts
        TocaEntrance(
          delayMs: 40,
          durationMs: 360,
          slideY: 14,
          child: Card(
            key: const Key('planning_alert_rules_card'),
          child: Padding(
            padding: const EdgeInsets.all(GranaSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Alertas de gasto personalizados',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Escreva em português natural — quando o limite for '
                  'ultrapassado no mês, um alerta entra na sua caixa de entrada.',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: GranaSpacing.md),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final alertInput = TextField(
                      key: const Key('spending_alert_input'),
                      controller: _alertInputController,
                      onSubmitted: (_) => _addCustomAlertRule(state),
                      decoration: InputDecoration(
                        labelText: 'Regra em linguagem natural',
                        hintText: 'Ex.: delivery passar de R\$ 300',
                        errorText: _alertInputError,
                      ),
                    );
                    final alertButton = FilledButton(
                      key: const Key('add_spending_alert_button'),
                      onPressed: () => _addCustomAlertRule(state),
                      child: const Text('Criar alerta'),
                    );
                    final isCompact =
                        constraints.maxWidth < 360 ||
                        MediaQuery.textScalerOf(context).scale(14) > 18;
                    if (isCompact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          alertInput,
                          const SizedBox(height: GranaSpacing.sm),
                          Align(
                            alignment: Alignment.centerRight,
                            child: alertButton,
                          ),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: alertInput),
                        const SizedBox(width: GranaSpacing.sm),
                        alertButton,
                      ],
                    );
                  },
                ),
                const SizedBox(height: GranaSpacing.md),
                for (final rule in visibleAlertRules) ...[
                  () {
                    final eval = evaluateSpendingAlertRule(
                      rule,
                      data.transactions,
                      month,
                    );
                    final maskedLabel = maskAlertExpression(
                      rule.label,
                      state.hideValues,
                    );
                    final maskedExpr = maskAlertExpression(
                      rule.rawExpression,
                      state.hideValues,
                    );
                    final labelSemantics = maskedAlertSemanticsLabel(
                      rule.label,
                      state.hideValues,
                    );
                    final exprSemantics = maskedAlertSemanticsLabel(
                      rule.rawExpression,
                      state.hideValues,
                    );
                    return Padding(
                      key: Key('spending_alert_tile_${rule.id}'),
                      padding: const EdgeInsets.symmetric(
                        vertical: GranaSpacing.xs,
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final titleBlock = Wrap(
                            spacing: GranaSpacing.sm,
                            runSpacing: GranaSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                maskedLabel,
                                semanticsLabel: labelSemantics,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (eval.triggered)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(
                                      GranaRadius.chip,
                                    ),
                                  ),
                                  child: Text(
                                    'Disparado',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onErrorContainer,
                                    ),
                                  ),
                                ),
                            ],
                          );
                          final subtitleBlock = Text(
                            '"$maskedExpr" · '
                            '${formatPercent(eval.ratio, decimals: 0)} do limite',
                            semanticsLabel: state.hideValues
                                ? '${exprSemantics ?? maskedExpr} · '
                                      '${formatPercent(eval.ratio, decimals: 0)} do limite'
                                : null,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          );
                          final controls = Wrap(
                            spacing: GranaSpacing.xs,
                            runSpacing: GranaSpacing.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.end,
                            children: [
                              Semantics(
                                container: true,
                                label:
                                    'Ativar alerta '
                                    '${labelSemantics ?? maskedLabel}',
                                child: Switch(
                                  value: rule.isActive,
                                  onChanged: (v) => state
                                      .toggleSpendingAlertRule(rule.id, v),
                                ),
                              ),
                              IconButton(
                                key: Key('delete_spending_alert_${rule.id}'),
                                tooltip:
                                    'Excluir alerta '
                                    '${labelSemantics ?? maskedLabel}',
                                constraints: const BoxConstraints(
                                  minWidth: GranaSpacing.alvoDeToque,
                                  minHeight: GranaSpacing.alvoDeToque,
                                ),
                                onPressed: () => _confirmDeleteAlertRule(
                                  context,
                                  state,
                                  rule,
                                ),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                              ),
                            ],
                          );
                          final isCompact =
                              constraints.maxWidth < 360 ||
                              MediaQuery.textScalerOf(context).scale(14) > 18;
                          if (isCompact) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                titleBlock,
                                const SizedBox(height: 2),
                                subtitleBlock,
                                const SizedBox(height: GranaSpacing.xs),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: controls,
                                ),
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    titleBlock,
                                    const SizedBox(height: 2),
                                    subtitleBlock,
                                  ],
                                ),
                              ),
                              const SizedBox(width: GranaSpacing.sm),
                              controls,
                            ],
                          );
                        },
                      ),
                    );
                  }(),
                ],
              ],
            ),
          ),
          ),
        ),
      ],
    );
  }
}

String _formatCentsInput(int cents) {
  final abs = cents.abs();
  return '${abs ~/ 100},${(abs % 100).toString().padLeft(2, '0')}';
}

class _AddBudgetDialog extends StatefulWidget {
  const _AddBudgetDialog({required this.state, this.existingBudget});

  final AppState state;
  final Budget? existingBudget;

  @override
  State<_AddBudgetDialog> createState() => _AddBudgetDialogState();
}

class _AddBudgetDialogState extends State<_AddBudgetDialog> {
  late SpendingCategory _selectedCategory;
  late final TextEditingController _limitController;
  late double _alertThreshold;
  String? _error;

  bool get _isEditing => widget.existingBudget != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingBudget;
    _selectedCategory = existing?.category ?? SpendingCategory.leisure;
    _alertThreshold = existing?.alertThreshold ?? 0.8;
    _limitController = TextEditingController(
      text: (existing != null && !widget.state.hideValues)
          ? _formatCentsInput(existing.limitCents)
          : '',
    );
  }

  @override
  void dispose() {
    _limitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existingBudget;
    final hideValues = widget.state.hideValues;
    final clampedThreshold = _alertThreshold.clamp(0.5, 1.0);
    return AlertDialog(
      key: const Key('budget_form_dialog'),
      title: Text(
        _isEditing ? 'Editar orçamento mensal' : 'Novo orçamento mensal',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<SpendingCategory>(
              key: const Key('budget_category_dropdown'),
              isExpanded: true,
              initialValue: _selectedCategory,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [
                for (final c in SpendingCategory.values)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: _isEditing
                  ? null
                  : (val) {
                      if (val != null) {
                        setState(() => _selectedCategory = val);
                      }
                    },
            ),
            if (_isEditing) ...[
              const SizedBox(height: 6),
              Text(
                'A categoria é fixa para preservar o histórico.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: GranaSpacing.md),
            TextField(
              key: const Key('budget_limit_field'),
              controller: _limitController,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Limite mensal (R\$)',
                prefixText: 'R\$ ',
                hintText: 'Ex.: 500,00',
                helperMaxLines: 3,
                helperText: _isEditing && hideValues
                    ? 'Em branco mantém o limite atual.'
                    : null,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            Text(
              'Alerta ao atingir ${(clampedThreshold * 100).round()}% do limite',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Slider(
              key: const Key('budget_threshold_slider'),
              min: 0.5,
              max: 1.0,
              divisions: 50,
              label: '${(clampedThreshold * 100).round()}%',
              semanticFormatterCallback: (v) =>
                  '${(v * 100).round()} por cento',
              value: clampedThreshold,
              onChanged: (v) => setState(
                () => _alertThreshold = (v * 100).round() / 100.0,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: GranaSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(
              GranaSpacing.alvoDeToque,
              GranaSpacing.alvoDeToque,
            ),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('budget_save_button'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              GranaSpacing.alvoDeToque,
              GranaSpacing.alvoDeToque,
            ),
          ),
          onPressed: () {
            if (!widget.state.canEditTransactions) {
              setState(() => _error = AppState.offlineEditBlockedMessage);
              return;
            }
            final raw = _limitController.text.trim();
            final cents = (existing != null && hideValues && raw.isEmpty)
                ? existing.limitCents
                : parseBrlToCents(raw);
            if (cents == null || cents <= 0) {
              setState(() {
                _error = 'Informe um limite válido maior que zero.';
              });
              return;
            }
            widget.state.upsertBudget(
              category: _selectedCategory,
              limitCents: cents,
              alertThreshold: clampedThreshold,
            );
            Navigator.of(context).pop();
          },
          child: Text(_isEditing ? 'Salvar alterações' : 'Salvar'),
        ),
      ],
    );
  }
}

class _AddGoalDialog extends StatefulWidget {
  const _AddGoalDialog({required this.state, this.existingGoal});

  final AppState state;
  final Goal? existingGoal;

  @override
  State<_AddGoalDialog> createState() => _AddGoalDialogState();
}

class _AddGoalDialogState extends State<_AddGoalDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _targetController;
  late final TextEditingController _currentController;
  DateTime? _targetDate;
  String? _error;
  bool _saving = false;

  bool get _isEditing => widget.existingGoal != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingGoal;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _targetController = TextEditingController(
      text: (existing != null && !widget.state.hideValues)
          ? _formatCentsInput(existing.targetCents)
          : '',
    );
    _currentController = TextEditingController(text: '0,00');
    _targetDate = existing?.targetDate;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    _currentController.dispose();
    super.dispose();
  }

  Future<void> _pickTargetDate(BuildContext context) async {
    final now = widget.state.effectiveDataset.today;
    final initial = _targetDate ?? DateTime(now.year + 1, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'Prazo da meta',
    );
    if (picked != null && mounted) {
      setState(() => _targetDate = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existingGoal;
    final hideValues = widget.state.hideValues;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const Key('goal_form_dialog'),
      title: Text(
        _isEditing ? 'Editar meta financeira' : 'Nova meta financeira',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('goal_name_field'),
              controller: _nameController,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: const InputDecoration(
                labelText: 'Nome da meta',
                hintText: 'Ex.: Trocar bicicleta',
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            TextField(
              key: const Key('goal_target_field'),
              controller: _targetController,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Valor alvo (R\$)',
                prefixText: 'R\$ ',
                hintText: 'Ex.: 3.000,00',
                helperMaxLines: 3,
                helperText: _isEditing && hideValues
                    ? 'Em branco mantém o valor alvo atual.'
                    : null,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            if (!_isEditing)
              TextField(
                key: const Key('goal_current_field'),
                controller: _currentController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor já guardado (R\$)',
                  prefixText: 'R\$ ',
                ),
              )
            else
              Container(
                key: const Key('goal_current_preserved_note'),
                padding: const EdgeInsets.all(GranaSpacing.md),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(GranaRadius.field),
                ),
                child: Text(
                  'Valor guardado atual: '
                  '${hideValues ? r'R$ •••' : formatBrl(existing!.currentCents)}'
                  ' (mantido)',
                  semanticsLabel: hideValues
                      ? 'Valor guardado atual: valor oculto (mantido)'
                      : null,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: GranaSpacing.xs,
              runSpacing: GranaSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const Key('goal_target_date_button'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  onPressed: () => _pickTargetDate(context),
                  icon: const Icon(Icons.event_outlined, size: 18),
                  label: Text(
                    _targetDate == null
                        ? 'Definir prazo (opcional)'
                        : 'Prazo: ${formatFullDate(_targetDate!)}',
                  ),
                ),
                if (_targetDate != null)
                  IconButton(
                    key: const Key('goal_target_date_clear'),
                    tooltip: 'Remover prazo',
                    constraints: const BoxConstraints(
                      minWidth: GranaSpacing.alvoDeToque,
                      minHeight: GranaSpacing.alvoDeToque,
                    ),
                    onPressed: () => setState(() => _targetDate = null),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: GranaSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(
              GranaSpacing.alvoDeToque,
              GranaSpacing.alvoDeToque,
            ),
          ),
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('goal_save_button'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(
              GranaSpacing.alvoDeToque,
              GranaSpacing.alvoDeToque,
            ),
          ),
          onPressed: _saving
              ? null
              : () async {
                  final navigator = Navigator.of(context);
                  if (!widget.state.canEditTransactions) {
                    setState(
                      () => _error = AppState.offlineEditBlockedMessage,
                    );
                    return;
                  }
                  final name = _nameController.text.trim();
                  final rawTarget = _targetController.text.trim();
                  final targetCents =
                      (existing != null && hideValues && rawTarget.isEmpty)
                      ? existing.targetCents
                      : parseBrlToCents(rawTarget);
                  if (name.isEmpty) {
                    setState(() => _error = 'Informe o nome da meta.');
                    return;
                  }
                  if (targetCents == null || targetCents <= 0) {
                    setState(
                      () => _error = 'Informe um valor alvo maior que zero.',
                    );
                    return;
                  }
                  if (existing != null) {
                    final wasLinkedToReserve =
                        widget.state.emergencyReserveReport.linkedGoalId ==
                        existing.id;
                    final unchanged =
                        name == existing.name &&
                        targetCents == existing.targetCents &&
                        _targetDate == existing.targetDate;
                    if (!unchanged) {
                      if (widget.state.isServerMode) {
                        setState(() {
                          _saving = true;
                          _error = null;
                        });
                        widget.state.clearLastMutationError();
                        final created = widget.state.addGoal(
                          name: name,
                          targetCents: targetCents,
                          currentCents: existing.currentCents,
                          targetDate: _targetDate,
                        );
                        if (created == null) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _error = AppState.offlineEditBlockedMessage;
                            });
                          }
                          return;
                        }
                        await widget.state.flushPendingMutations();
                        if (!mounted) return;
                        final serverError = widget.state.lastMutationError;
                        if (serverError != null) {
                          setState(() {
                            _saving = false;
                            _error = serverError;
                          });
                          return;
                        }
                        final persisted = widget.state.goals
                            .where(
                              (g) =>
                                  g.id != existing.id &&
                                  g.name == name &&
                                  g.targetCents == targetCents &&
                                  g.currentCents == existing.currentCents &&
                                  g.targetDate == _targetDate,
                            )
                            .lastOrNull;
                        if (persisted == null) {
                          setState(() {
                            _saving = false;
                            _error =
                                'Não foi possível confirmar a nova meta no '
                                'servidor.';
                          });
                          return;
                        }
                        widget.state.deleteGoal(existing.id);
                        if (wasLinkedToReserve) {
                          widget.state.configureEmergencyReserve(
                            linkedGoalId: persisted.id,
                          );
                        }
                      } else {
                        final updated = widget.state.addGoal(
                          name: name,
                          targetCents: targetCents,
                          currentCents: existing.currentCents,
                          targetDate: _targetDate,
                        );
                        if (updated == null) return;
                        widget.state.deleteGoal(existing.id);
                        if (wasLinkedToReserve) {
                          widget.state.configureEmergencyReserve(
                            linkedGoalId: updated.id,
                          );
                        }
                      }
                    }
                  } else {
                    final currentCents =
                        parseBrlToCents(_currentController.text) ?? 0;
                    widget.state.addGoal(
                      name: name,
                      targetCents: targetCents,
                      currentCents: currentCents < 0 ? 0 : currentCents,
                      targetDate: _targetDate,
                    );
                  }
                  if (mounted) {
                    navigator.pop();
                  }
                },
          child: Text(_isEditing ? 'Salvar alterações' : 'Criar meta'),
        ),
      ],
    );
  }
}

class _ContributeGoalDialog extends StatefulWidget {
  const _ContributeGoalDialog({required this.state, required this.goal});

  final AppState state;
  final Goal goal;

  @override
  State<_ContributeGoalDialog> createState() => _ContributeGoalDialogState();
}

class _ContributeGoalDialogState extends State<_ContributeGoalDialog> {
  final TextEditingController _amountController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Aportar em "${widget.goal.name}"'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('goal_contribution_field'),
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Valor do aporte (R\$)',
              prefixText: 'R\$ ',
              hintText: 'Ex.: 500,00',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: GranaSpacing.sm),
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('goal_contribution_save_button'),
          onPressed: () {
            final cents = parseBrlToCents(_amountController.text);
            if (cents == null || cents <= 0) {
              setState(() {
                _error = 'Informe um valor válido maior que zero.';
              });
              return;
            }
            widget.state.contributeToGoal(widget.goal.id, cents);
            Navigator.of(context).pop();
          },
          child: const Text('Registrar aporte'),
        ),
      ],
    );
  }
}

class _EmergencyReserveCard extends StatelessWidget {
  const _EmergencyReserveCard({required this.reserve, required this.state});

  final EmergencyReserveReport reserve;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final progressRatio = (reserve.progressPercent / 100.0).clamp(0.0, 1.0);

    return Card(
      key: const Key('emergency_reserve_section'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: granaLuxuryBorderSide(scheme),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'SEGURANÇA DA TOCA',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Reserva de emergência guiada',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Calculada estritamente sobre suas despesas Essenciais '
              '(sem inflar a meta com desejos flexíveis).',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final m in const [3, 6, 12])
                  ChoiceChip(
                    key: Key('reserve_tier_$m'),
                    label: Text(
                      '$m meses',
                      style: const TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: reserve.selectedTargetMonths == m,
                    onSelected: (_) =>
                        state.configureEmergencyReserve(targetMonths: m),
                  ),
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: GranaSpacing.xl,
              runSpacing: GranaSpacing.sm,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Base mensal Essencial',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    MoneyText(
                      cents: reserve.monthlyEssentialBaselineCents,
                      hideValues: state.hideValues,
                      style: tokens.valorLinha.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Guardado / Alvo (${reserve.selectedTargetMonths}m)',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        MoneyText(
                          cents: reserve.currentReserveCents,
                          hideValues: state.hideValues,
                          style: tokens.valorLinha.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                            color: tokens.mata,
                          ),
                        ),
                        Text(
                          ' / ',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        MoneyText(
                          cents: reserve.targetCents,
                          hideValues: state.hideValues,
                          style: tokens.valorLinha.copyWith(fontSize: 13),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              child: LinearProgressIndicator(
                value: progressRatio,
                minHeight: 10,
                color: tokens.mata,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Cobertura atual: ${reserve.coveredMonths.toStringAsFixed(1)} '
              'mês(es) de despesas essenciais '
              '(${reserve.progressPercent.toStringAsFixed(0)}%).',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.xs),
            SwitchListTile.adaptive(
              key: const Key('reserve_include_savings_switch'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Somar saldo positivo de contas poupança',
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              value: reserve.includeSavingsAccounts,
              onChanged: (val) =>
                  state.configureEmergencyReserve(includeSavingsAccounts: val),
            ),
            if (reserve.linkedGoalId == null)
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  key: const Key('reserve_create_goal_button'),
                  onPressed: () => state.configureEmergencyReserve(
                    createGoalIfMissing: true,
                  ),
                  icon: const Icon(Icons.shield_outlined, size: 17),
                  label: const Text('Criar caixinha da reserva'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
