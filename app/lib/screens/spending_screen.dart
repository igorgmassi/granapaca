import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import '../widgets/toca_option_sheet.dart';
import 'spending_analytics_widgets.dart';
import 'spending_planning_tab.dart';

export 'spending_analytics_widgets.dart'
    show CalendarHeatmapWidget, FiftyThirtyTwentyCard, MonthComparisonCard;

/// Gastos screen with 2 tabs:
/// - `Análise`: Donut (RF-34), Ranking (RF-35, RF-31), Calendar Heatmap
///   (ADR-006), 50/30/20 Rule Card, and Month-over-Month Comparison Card.
/// - `Planejamento`: End-of-month Projection (excluding atypical expenses),
///   Monthly Category Budgets, Financial Goals, Detected Subscriptions, and
///   Custom Natural-Language Spending Alerts.
class SpendingScreen extends StatefulWidget {
  const SpendingScreen({super.key});

  @override
  State<SpendingScreen> createState() => _SpendingScreenState();
}

class _SpendingScreenState extends State<SpendingScreen> {
  int _selectedSubTab = 0;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    Widget buildSubTabPill({
      required int value,
      required String label,
      required Widget icon,
    }) {
      final selected = _selectedSubTab == value;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _selectedSubTab = value),
            borderRadius: BorderRadius.circular(GranaRadius.pill),
            child: AnimatedContainer(
              duration: GranaMotion.duration(context, GranaMotion.fast),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                gradient: selected
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [tokens.accentPillStart, tokens.accentPillEnd],
                      )
                    : null,
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: tokens.accentGlow.withValues(
                            alpha: isDark ? 0.34 : 0.28,
                          ),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        color: selected
                            ? Colors.white
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        TocaEntrance(
          delayMs: 20,
          durationMs: 420,
          slideY: 20,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              GranaSpacing.lg,
              GranaSpacing.md,
              GranaSpacing.lg,
              GranaSpacing.sm,
            ),
            child: Container(
              key: const Key('spending_subtab_switcher'),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? scheme.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(
                    alpha: isDark ? 0.9 : 0.7,
                  ),
                ),
                boxShadow: isDark
                    ? null
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.035),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
              ),
              child: Row(
                children: [
                  buildSubTabPill(
                    value: 0,
                    label: 'Análise',
                    icon: TocaIcon(
                      TocaIconKind.analytics,
                      size: 17,
                      filled: _selectedSubTab == 0,
                      color: _selectedSubTab == 0
                          ? Colors.white
                          : scheme.onSurfaceVariant,
                      cutoutColor: _selectedSubTab == 0
                          ? tokens.accentPillEnd
                          : scheme.surfaceContainerLow,
                    ),
                  ),
                  buildSubTabPill(
                    value: 1,
                    label: 'Planejamento',
                    icon: Icon(
                      Icons.flag_rounded,
                      size: 17,
                      color: _selectedSubTab == 1
                          ? Colors.white
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: TocaScrollFadeEdge(
            topHeight: 16,
            bottomHeight: 22,
            child: AnimatedSwitcher(
              duration: GranaMotion.duration(
                context,
                const Duration(milliseconds: 105),
              ),
              reverseDuration: GranaMotion.duration(
                context,
                const Duration(milliseconds: 105),
              ),
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) {
                final isIncoming =
                    child.key == ValueKey<int>(_selectedSubTab);
                if (isIncoming) {
                  return child;
                }
                final dir = _selectedSubTab == 1 ? 1.0 : -1.0;
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: Offset(-dir * 0.025, 0.0),
                      end: Offset.zero,
                    ).animate(anim),
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.985,
                        end: 1.0,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey<int>(_selectedSubTab),
                child: _selectedSubTab == 0
                    ? _buildAnalysisTab(context, state)
                    : const SpendingPlanningTab(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnalysisTab(BuildContext context, AppState state) {
    final data = state.effectiveDataset;
    final month = state.spendingMonth;
    final (from, to) = monthRange(month);
    final filter = spendingFilter(
      from,
      to,
      bankId: state.spendingBankId,
      accountId: state.spendingAccountId,
    );
    final h = history(data, filter);
    final ranking = categoryRanking(h.items);
    final donut = categoryDonut(ranking);
    final totalSpentCents = -h.totalCents;

    // Transactions matching bank/account filter across all months (for MoM & 50/30/20).
    final scopedAllMonths = data.transactions
        .where((t) {
          if (state.spendingBankId != null &&
              data.account(t.accountId).bankId != state.spendingBankId) {
            return false;
          }
          if (state.spendingAccountId != null &&
              t.accountId != state.spendingAccountId) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final heatmapCells = dailySpendingHeatmap(h.items, month);
    final rule503020 = fiftyThirtyTwenty(scopedAllMonths, month);
    final comparison = monthComparison(scopedAllMonths, month);

    final availableAccounts = data.accounts
        .where(
          (a) =>
              state.spendingBankId == null || a.bankId == state.spendingBankId,
        )
        .toList(growable: false);

    void openCategoryInHistory({
      SpendingCategory? category,
      bool uncategorizedOnly = false,
    }) {
      final isRemainder = category == null && !uncategorizedOnly;
      final rest = isRemainder
          ? ranking.skip(donutCategories)
          : const <CategoryShare>[];
      final restCategories = isRemainder
          ? rest.map((c) => c.category).whereType<SpendingCategory>().toSet()
          : null;
      final restHasUncategorized =
          isRemainder && rest.any((c) => c.category == null);
      state.openHistoryWithFilter(
        TxFilter(
          from: from,
          to: to,
          bankId: state.spendingBankId,
          accountId: state.spendingAccountId,
          category: uncategorizedOnly ? null : category,
          categories: restCategories != null && restCategories.isNotEmpty
              ? restCategories
              : null,
          uncategorizedOnly: uncategorizedOnly || restHasUncategorized,
          spendingOnly: true,
        ),
      );
    }

    void openDayInHistory(DateTime day) {
      state.openHistoryWithFilter(
        TxFilter(
          from: DateTime(day.year, day.month, day.day),
          to: DateTime(day.year, day.month, day.day + 1),
          bankId: state.spendingBankId,
          accountId: state.spendingAccountId,
          spendingOnly: true,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 840;

        final scheme = Theme.of(context).colorScheme;

        Widget buildFilterPill({
          required Key key,
          required String label,
          required bool selected,
          required VoidCallback onTap,
          bool hasDropdown = false,
        }) {
          return Material(
            color: Colors.transparent,
            child: InkWell(
              key: key,
              onTap: onTap,
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              child: AnimatedContainer(
                duration: GranaMotion.duration(context, GranaMotion.fast),
                padding: EdgeInsets.fromLTRB(
                  14,
                  7,
                  hasDropdown ? 10 : 14,
                  7,
                ),
                decoration: granaFlamePillDecoration(
                  context,
                  selected: selected,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: selected
                            ? granaBrandFontFamily
                            : granaUiFontFamily,
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        color: selected
                            ? Colors.white
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    if (hasDropdown) ...[
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 18,
                        color: selected
                            ? Colors.white
                            : scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        final filterBar = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (i, m) in state.availableMonths.indexed) ...[
                    if (i > 0) const SizedBox(width: GranaSpacing.sm),
                    buildFilterPill(
                      key: Key('spending_month_${m.year}_${m.month}'),
                      label: formatShortMonth(m),
                      selected: m.year == month.year && m.month == month.month,
                      onTap: () => state.setSpendingFilters(month: m),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  buildFilterPill(
                    key: const Key('spending_bank_all'),
                    label: 'Todos os bancos',
                    selected: state.spendingBankId == null,
                    onTap: () => state.setSpendingFilters(
                      clearBank: true,
                      clearAccount: true,
                    ),
                  ),
                  for (final b in data.banks) ...[
                    const SizedBox(width: GranaSpacing.sm),
                    buildFilterPill(
                      key: Key('spending_bank_${b.id}'),
                      label: b.name,
                      selected: state.spendingBankId == b.id,
                      onTap: () => state.setSpendingFilters(bankId: b.id),
                    ),
                  ],
                  const SizedBox(width: GranaSpacing.sm),
                  buildFilterPill(
                    key: const Key('spending_account_picker'),
                    label: state.spendingAccountId == null
                        ? 'Todas as contas'
                        : data.account(state.spendingAccountId!).name,
                    selected: state.spendingAccountId != null,
                    hasDropdown: true,
                    onTap: () => _pickAccount(
                      context,
                      state,
                      availableAccounts,
                      data,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        if (ranking.isEmpty) {
          return ListView(
            padding: const EdgeInsets.all(GranaSpacing.lg),
            children: [
              filterBar,
              const SizedBox(height: GranaSpacing.xl),
              EmptyStateView(
                eyebrow: 'PERÍODO TRANQUILO',
                icon: Icons.pie_chart_outline_rounded,
                title: 'Sem gastos neste período',
                subtitle:
                    'Não há despesas registradas para os filtros selecionados.',
                actionLabel: 'Voltar para ${formatShortMonth(data.today)}',
                onAction: () => state.setSpendingFilters(
                  month: DateTime(data.today.year, data.today.month),
                  clearBank: true,
                  clearAccount: true,
                ),
              ),
            ],
          );
        }

        final donutCard = DonutChartWidget(
          donut: donut,
          totalCents: totalSpentCents,
          hideValues: state.hideValues,
          onSelectSlice: ({category, uncategorizedOnly = false}) =>
              openCategoryInHistory(
                category: category,
                uncategorizedOnly: uncategorizedOnly,
              ),
        );

        final rankingCard = CategoryRankingWidget(
          ranking: ranking,
          hideValues: state.hideValues,
          onSelectCategory: (category) => openCategoryInHistory(
            category: category,
            uncategorizedOnly: category == null,
          ),
        );

        final heatmapCard = CalendarHeatmapWidget(
          month: month,
          cells: heatmapCells,
          hideValues: state.hideValues,
          onOpenDayInHistory: openDayInHistory,
        );

        final ruleCard = FiftyThirtyTwentyCard(
          breakdown: rule503020,
          hideValues: state.hideValues,
        );

        final comparisonCard = MonthComparisonCard(
          comparison: comparison,
          hideValues: state.hideValues,
        );

        return ListView(
          padding: const EdgeInsets.all(GranaSpacing.lg),
          children: [
            TocaEntrance(
              delayMs: 85,
              durationMs: 460,
              slideY: 26,
              child: filterBar,
            ),
            const SizedBox(height: GranaSpacing.lg),
            if (isDesktop) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TocaEntrance(
                      delayMs: 170,
                      durationMs: 520,
                      slideY: 36,
                      beginScale: 0.94,
                      child: donutCard,
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.lg),
                  Expanded(
                    child: TocaEntrance(
                      delayMs: 265,
                      durationMs: 520,
                      slideY: 34,
                      beginScale: 0.945,
                      child: rankingCard,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: GranaSpacing.lg),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TocaEntrance(
                      delayMs: 345,
                      durationMs: 500,
                      slideY: 30,
                      child: heatmapCard,
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TocaEntrance(
                          delayMs: 420,
                          durationMs: 500,
                          slideY: 30,
                          child: ruleCard,
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                        TocaEntrance(
                          delayMs: 495,
                          durationMs: 500,
                          slideY: 30,
                          child: comparisonCard,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ] else ...[
              TocaEntrance(
                delayMs: 170,
                durationMs: 520,
                slideY: 36,
                beginScale: 0.94,
                child: donutCard,
              ),
              const SizedBox(height: GranaSpacing.lg),
              TocaEntrance(
                delayMs: 270,
                durationMs: 520,
                slideY: 34,
                beginScale: 0.945,
                child: rankingCard,
              ),
              const SizedBox(height: GranaSpacing.lg),
              TocaEntrance(
                delayMs: 45,
                durationMs: 420,
                slideY: 22,
                child: heatmapCard,
              ),
              const SizedBox(height: GranaSpacing.lg),
              TocaEntrance(
                delayMs: 45,
                durationMs: 420,
                slideY: 22,
                child: ruleCard,
              ),
              const SizedBox(height: GranaSpacing.lg),
              TocaEntrance(
                delayMs: 45,
                durationMs: 420,
                slideY: 22,
                child: comparisonCard,
              ),
            ],
          ],
        );
      },
    );
  }

  IconData _iconForAccountKind(AccountKind kind) {
    switch (kind) {
      case AccountKind.checking:
        return Icons.account_balance_wallet_outlined;
      case AccountKind.savings:
        return Icons.savings_outlined;
      case AccountKind.creditCard:
        return Icons.credit_card_outlined;
      case AccountKind.cash:
        return Icons.payments_outlined;
    }
  }

  Future<void> _pickAccount(
    BuildContext context,
    AppState state,
    List<Account> accounts,
    Dataset data,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar gastos',
      title: 'Filtrar por conta',
      options: [
        TocaSheetOption(
          title: 'Todas as contas',
          subtitle: 'Somar gastos de todas as contas e cartões',
          icon: TocaIcon(
            TocaIconKind.wallet,
            size: 20,
            color: state.spendingAccountId == null
                ? scheme.primary
                : scheme.onSurface,
          ),
          selected: state.spendingAccountId == null,
          onTap: () => state.setSpendingFilters(clearAccount: true),
        ),
        for (final a in accounts)
          () {
            final isSelected = state.spendingAccountId == a.id;
            final bankName = data.bank(a.bankId).name;
            final subtitle = bankName == a.name
                ? a.kind.label
                : '$bankName · ${a.kind.label}';
            return TocaSheetOption(
              title: a.name,
              subtitle: subtitle,
              icon: Icon(
                _iconForAccountKind(a.kind),
                size: 20,
                color: isSelected ? scheme.primary : scheme.onSurface,
              ),
              selected: isSelected,
              onTap: () => state.setSpendingFilters(accountId: a.id),
            );
          }(),
      ],
    );
  }
}

class _DonutSegment {
  const _DonutSegment({
    required this.label,
    required this.color,
    required this.cents,
    required this.share,
    this.category,
    this.isRemainder = false,
  });

  final String label;
  final Color color;
  final int cents;
  final double share;
  final SpendingCategory? category;
  final bool isRemainder;

  bool get isUncategorized => !isRemainder && category == null;
}

/// Interactive Donut chart (RF-34, RF-31) with hit-testing and accessible
/// legend.
class DonutChartWidget extends StatelessWidget {
  const DonutChartWidget({
    super.key,
    required this.donut,
    required this.totalCents,
    required this.hideValues,
    required this.onSelectSlice,
  });

  final Donut donut;
  final int totalCents;
  final bool hideValues;
  final void Function({SpendingCategory? category, bool uncategorizedOnly})
  onSelectSlice;

  List<_DonutSegment> _segments(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    return [
      for (final s in donut.slices)
        _DonutSegment(
          label: spendingCategoryLabel(s.category),
          color: tokens.colorForOptionalCategory(s.category),
          cents: s.cents,
          share: s.share,
          category: s.category,
        ),
      if (donut.restCents > 0)
        _DonutSegment(
          label: 'Demais categorias',
          color: scheme.outline,
          cents: donut.restCents,
          share: donut.restShare,
          isRemainder: true,
        ),
    ];
  }

  void _handleTap(
    TapUpDetails details,
    double size,
    List<_DonutSegment> segments,
  ) {
    final center = Offset(size / 2, size / 2);
    final dx = details.localPosition.dx - center.dx;
    final dy = details.localPosition.dy - center.dy;
    final distance = math.sqrt(dx * dx + dy * dy);
    final outerRadius = size / 2 - 6;
    final innerRadius = outerRadius - 32;
    if (distance < innerRadius - 8 || distance > outerRadius + 8) {
      return;
    }

    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;

    var start = 0.0;
    for (final seg in segments) {
      final sweep = seg.share * 2 * math.pi;
      if (angle >= start && angle <= start + sweep) {
        onSelectSlice(
          category: seg.category,
          uncategorizedOnly: seg.isUncategorized,
        );
        return;
      }
      start += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final segments = _segments(context);
    const chartSize = 220.0;

    final semanticSummary = segments
        .map((s) => '${s.label}: ${formatPercent(s.share)}')
        .join(', ');

    final isDark = scheme.brightness == Brightness.dark;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'DISTRIBUIÇÃO',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Distribuição por categoria',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Toque em uma fatia ou item da legenda para abrir no extrato',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: GranaSpacing.lg),
            Center(
              child: Semantics(
                label: 'Gráfico de rosca de gastos. $semanticSummary',
                child: GestureDetector(
                  key: const Key('spending_donut_canvas'),
                  onTapUp: (details) =>
                      _handleTap(details, chartSize, segments),
                  child: SizedBox(
                    width: chartSize,
                    height: chartSize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        TweenAnimationBuilder<double>(
                          key: ValueKey<String>(
                            'donut-$totalCents-${segments.length}',
                          ),
                          tween: Tween<double>(begin: 0.0, end: 1.0),
                          duration: GranaMotion.duration(
                            context,
                            const Duration(milliseconds: 460),
                          ),
                          curve: Curves.easeOutCubic,
                          builder: (context, progress, _) => CustomPaint(
                            size: const Size.square(chartSize),
                            painter: _DonutPainter(
                              segments: segments,
                              gapColor: scheme.surfaceContainerLow,
                              progress: progress,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(38),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Total',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: TocaAnimatedMoneyText(
                                  key: const Key('spending_donut_total'),
                                  cents: totalCents,
                                  hideValues: hideValues,
                                  smallCents: true,
                                  centsScale: 0.72,
                                  centsOpacity: 0.55,
                                  animateFromZero: true,
                                  duration: const Duration(milliseconds: 520),
                                  style: tokens.valorGrande.copyWith(
                                    fontFamily: granaBrandFontFamily,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                  ),
                                  textAlign: TextAlign.center,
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
            const SizedBox(height: GranaSpacing.lg),
            for (final seg in segments)
              InkWell(
                key: Key(
                  seg.isRemainder
                      ? 'donut_legend_rest'
                      : (seg.category != null
                            ? 'donut_legend_${seg.category!.name}'
                            : 'donut_legend_uncategorized'),
                ),
                onTap: () => onSelectSlice(
                  category: seg.category,
                  uncategorizedOnly: seg.isUncategorized,
                ),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GranaSpacing.xs,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: isDark
                              ? scheme.surfaceContainerHighest
                              : const Color(0xFFF2F2F6),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: seg.category != null &&
                                  clayAssetForCategory(seg.category) != null
                              ? CategoryClayIcon(
                                  category: seg.category,
                                  size: 24,
                                  fallbackColor: seg.color,
                                )
                              : Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: seg.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: seg.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          seg.label,
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      if (!hideValues) ...[
                        MoneyText(
                          cents: seg.cents,
                          hideValues: false,
                          smallCents: true,
                          centsScale: 0.76,
                          centsOpacity: 0.52,
                          style: tokens.valorLinha.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: GranaSpacing.sm),
                      ],
                      SizedBox(
                        width: 44,
                        child: Text(
                          formatPercent(seg.share),
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: GranaTokens.tabularFeatures,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.segments,
    required this.gapColor,
    this.progress = 1.0,
  });

  final List<_DonutSegment> segments;
  final Color gapColor;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.0) return;

    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 28.0;
    final radius = size.width / 2 - strokeWidth / 2 - 4;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 2px visual gap converted to radians along the midline circumference.
    final gapRadians = segments.length > 1 ? 2.0 / radius : 0.0;
    var startAngle = -math.pi / 2;

    for (final seg in segments) {
      final rawSweep = seg.share * 2 * math.pi * p;
      final effectiveGap = gapRadians * p;
      final sweep = math.max(0.005, rawSweep - effectiveGap);
      final paint = Paint()
        ..color = seg.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        rect,
        startAngle + effectiveGap / 2,
        sweep,
        false,
        paint,
      );
      startAngle += rawSweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.segments != segments ||
      oldDelegate.gapColor != gapColor ||
      oldDelegate.progress != progress;
}

/// Horizontal bar ranking showing ALL categories (including "Sem categoria")
/// in descending order (RF-35, RF-31).
class CategoryRankingWidget extends StatelessWidget {
  const CategoryRankingWidget({
    super.key,
    required this.ranking,
    required this.hideValues,
    required this.onSelectCategory,
  });

  final List<CategoryShare> ranking;
  final bool hideValues;
  final ValueChanged<SpendingCategory?> onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final maxCents = ranking.first.cents;
    final animDuration = GranaMotion.duration(context);

    final isDark = scheme.brightness == Brightness.dark;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'RANKING',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Ranking de categorias',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Todas as categorias com gastos no período, da maior para a menor',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: GranaSpacing.lg),
            for (final item in ranking) ...[
              InkWell(
                key: Key(
                  item.category != null
                      ? 'ranking_row_${item.category!.name}'
                      : 'ranking_row_uncategorized',
                ),
                onTap: () => onSelectCategory(item.category),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GranaSpacing.xs,
                    vertical: 9,
                  ),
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
                                  : const Color(0xFFF2F2F6),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: CategoryClayIcon(
                                category: item.category,
                                size: 24,
                                fallbackIconSize: 17,
                                fallbackColor: tokens.colorForOptionalCategory(
                                  item.category,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              spendingCategoryLabel(item.category),
                              style: TextStyle(
                                fontFamily: granaBrandFontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          if (!hideValues) ...[
                            MoneyText(
                              cents: item.cents,
                              hideValues: false,
                              smallCents: true,
                              centsScale: 0.76,
                              centsOpacity: 0.52,
                              style: tokens.valorLinha.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: GranaSpacing.sm),
                          ],
                          SizedBox(
                            width: 44,
                            child: Text(
                              formatPercent(item.share),
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurfaceVariant,
                                fontFeatures: GranaTokens.tabularFeatures,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        child: Container(
                          height: 8,
                          color: scheme.surfaceContainerHighest,
                          alignment: Alignment.centerLeft,
                          child: TweenAnimationBuilder<double>(
                            duration: animDuration,
                            tween: Tween<double>(
                              begin: 0,
                              end: maxCents > 0 ? item.cents / maxCents : 0,
                            ),
                            builder: (context, value, _) =>
                                FractionallySizedBox(
                                  widthFactor: value.clamp(0.02, 1.0),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: tokens.colorForOptionalCategory(
                                        item.category,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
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
              const SizedBox(height: GranaSpacing.xs),
            ],
          ],
        ),
      ),
    );
  }
}
