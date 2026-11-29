import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import '../widgets/toca_option_sheet.dart';
import 'review_queue_screen.dart';
import 'transaction_detail_sheet.dart';

/// Unified transaction history with accent-insensitive search, combinable
/// filters (including payment method, tag, and atypical), multi-select bulk
/// editing, incremental pagination, review queue indicator, and adjustment
/// modal (RF-18, RF-19, RF-22..26, RF-31).
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  AppState? _attachedState;
  bool _bulkMode = false;
  final Set<int> _selectedIds = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!identical(_attachedState, state)) {
      _attachedState?.removeListener(_syncSearchFromState);
      _attachedState = state;
      state.addListener(_syncSearchFromState);
      _syncSearchFromState();
    }
  }

  void _syncSearchFromState() {
    final desiredSearch = _attachedState?.historyFilter.search ?? '';
    if (_searchController.text != desiredSearch) {
      _searchController.value = TextEditingValue(
        text: desiredSearch,
        selection: TextSelection.collapsed(offset: desiredSearch.length),
      );
    }
  }

  @override
  void dispose() {
    _attachedState?.removeListener(_syncSearchFromState);
    _searchController.dispose();
    super.dispose();
  }

  void _toggleBulkMode() {
    setState(() {
      _bulkMode = !_bulkMode;
      _selectedIds.clear();
    });
  }

  void _toggleSelected(int txId) {
    setState(() {
      if (_selectedIds.contains(txId)) {
        _selectedIds.remove(txId);
      } else {
        _selectedIds.add(txId);
      }
    });
  }

  Future<void> _openBulkEditDialog(BuildContext context, AppState state) async {
    if (_selectedIds.isEmpty) return;
    if (!state.canEditTransactions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    SpendingCategory? chosenCategory;
    Essentiality? chosenEssentiality;
    PaymentMethod? chosenPaymentMethod;
    bool? chosenAtypical;

    final applied = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Correção em lote (${_selectedIds.length} itens)'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Escolha apenas os campos que deseja atualizar nas '
                    'transações selecionadas.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  DropdownButtonFormField<SpendingCategory?>(
                    key: const Key('bulk_category_dropdown'),
                    initialValue: chosenCategory,
                    decoration: const InputDecoration(
                      labelText: 'Categoria (opcional)',
                    ),
                    items: [
                      const DropdownMenuItem<SpendingCategory?>(
                        value: null,
                        child: Text('Manter atual'),
                      ),
                      for (final c in SpendingCategory.values)
                        DropdownMenuItem<SpendingCategory?>(
                          value: c,
                          child: Text(c.label),
                        ),
                    ],
                    onChanged: (val) =>
                        setDialogState(() => chosenCategory = val),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  DropdownButtonFormField<Essentiality?>(
                    key: const Key('bulk_essentiality_dropdown'),
                    initialValue: chosenEssentiality,
                    decoration: const InputDecoration(
                      labelText: 'Essencialidade (opcional)',
                    ),
                    items: [
                      const DropdownMenuItem<Essentiality?>(
                        value: null,
                        child: Text('Manter atual'),
                      ),
                      for (final e in Essentiality.values)
                        DropdownMenuItem<Essentiality?>(
                          value: e,
                          child: Text(e.label),
                        ),
                    ],
                    onChanged: (val) =>
                        setDialogState(() => chosenEssentiality = val),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  DropdownButtonFormField<PaymentMethod?>(
                    key: const Key('bulk_payment_method_dropdown'),
                    initialValue: chosenPaymentMethod,
                    decoration: const InputDecoration(
                      labelText: 'Meio de pagamento (opcional)',
                    ),
                    items: [
                      const DropdownMenuItem<PaymentMethod?>(
                        value: null,
                        child: Text('Manter atual'),
                      ),
                      for (final pm in PaymentMethod.values)
                        DropdownMenuItem<PaymentMethod?>(
                          value: pm,
                          child: Text(pm.label),
                        ),
                    ],
                    onChanged: (val) =>
                        setDialogState(() => chosenPaymentMethod = val),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  DropdownButtonFormField<bool?>(
                    key: const Key('bulk_atypical_dropdown'),
                    initialValue: chosenAtypical,
                    decoration: const InputDecoration(
                      labelText: 'Despesa atípica (opcional)',
                    ),
                    items: const [
                      DropdownMenuItem<bool?>(
                        value: null,
                        child: Text('Manter atual'),
                      ),
                      DropdownMenuItem<bool?>(
                        value: true,
                        child: Text('Marcar como atípica'),
                      ),
                      DropdownMenuItem<bool?>(
                        value: false,
                        child: Text('Marcar como normal'),
                      ),
                    ],
                    onChanged: (val) =>
                        setDialogState(() => chosenAtypical = val),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('bulk_confirm_button'),
              onPressed:
                  chosenCategory == null &&
                      chosenEssentiality == null &&
                      chosenPaymentMethod == null &&
                      chosenAtypical == null
                  ? null
                  : () {
                      state.applyBulkAdjustments(
                        txIds: Set<int>.from(_selectedIds),
                        category: chosenCategory,
                        changeCategory: chosenCategory != null,
                        essentiality: chosenEssentiality,
                        changeEssentiality: chosenEssentiality != null,
                        paymentMethod: chosenPaymentMethod,
                        changePaymentMethod: chosenPaymentMethod != null,
                        isAtypical: chosenAtypical,
                        changeAtypical: chosenAtypical != null,
                      );
                      Navigator.of(dialogContext).pop(true);
                    },
              child: const Text('Aplicar em lote'),
            ),
          ],
        ),
      ),
    );

    if (applied == true && mounted) {
      final count = _selectedIds.length;
      setState(() {
        _bulkMode = false;
        _selectedIds.clear();
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text('Correção em lote aplicada a $count transação(ões).'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final filter = state.historyFilter;
    final data = state.effectiveDataset;

    final desiredSearch = filter.search ?? '';
    final result = effectiveHistory(
      data,
      state.effectiveTransactions,
      filter,
      limit: state.historyVisibleCount,
    );
    final uncategorizedGroups = reviewQueue([
      for (final t in state.effectiveTransactions) t.toTransaction(),
    ]);

    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final accountsForBank = data.accounts
        .where((a) => filter.bankId == null || a.bankId == filter.bankId)
        .toList(growable: false);

    return Column(
      children: [
        // Minimalist floating search & pill filter header
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GranaSpacing.lg,
            GranaSpacing.md,
            GranaSpacing.lg,
            GranaSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TocaEntrance(
                delayMs: 20,
                durationMs: 420,
                slideY: 22,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark ? scheme.surfaceContainerLow : Colors.white,
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                  ),
                  child: TextField(
                    key: const Key('history_search_field'),
                    controller: _searchController,
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 14,
                      color: scheme.onSurface,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Buscar lançamento ou loja...',
                      hintStyle: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant.withValues(
                          alpha: isDark ? 0.68 : 0.78,
                        ),
                      ),
                      filled: true,
                      fillColor: isDark
                          ? scheme.surfaceContainerLow
                          : Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        borderSide: BorderSide(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.095)
                              : Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        borderSide: BorderSide(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.095)
                              : Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        borderSide: BorderSide(
                          color: scheme.primary,
                          width: 1.6,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(14),
                        child: TocaIcon(
                          TocaIconKind.search,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      suffixIcon: desiredSearch.isNotEmpty
                          ? IconButton(
                              key: const Key('history_search_clear'),
                              tooltip: 'Limpar busca',
                              icon: TocaIcon(
                                TocaIconKind.close,
                                size: 16,
                                color: scheme.onSurfaceVariant,
                              ),
                              onPressed: () {
                                state.updateHistoryFilter(
                                  filter.copyWith(clearSearch: true),
                                );
                              },
                            )
                          : null,
                    ),
                    onChanged: (value) {
                      state.updateHistoryFilter(
                        value.trim().isEmpty
                            ? filter.copyWith(clearSearch: true)
                            : filter.copyWith(search: value),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              TocaEntrance(
                delayMs: 95,
                durationMs: 460,
                slideY: 26,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: [0.0, 0.92, 1.0],
                    colors: [Colors.black, Colors.black, Colors.transparent],
                  ).createShader(bounds),
                  child: SingleChildScrollView(
                    key: const Key('history_filter_row_scroll'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 26),
                    child: Row(
                  children: [
                    _FilterPickerButton(
                      key: const Key('filter_period_button'),
                      label: _periodLabel(filter),
                      active: filter.from != null || filter.to != null,
                      onPressed: () => _pickPeriod(context, state, filter),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_bank_button'),
                      label: filter.bankId == null
                          ? 'Banco'
                          : data.bank(filter.bankId!).name,
                      active: filter.bankId != null,
                      onPressed: () => _pickBank(context, state, filter, data),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_account_button'),
                      label: filter.accountId == null
                          ? 'Conta'
                          : data.account(filter.accountId!).name,
                      active: filter.accountId != null,
                      onPressed: () => _pickAccount(
                        context,
                        state,
                        filter,
                        accountsForBank,
                        data,
                      ),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_kind_button'),
                      label: filter.kind != null
                          ? filter.kind!.label
                          : (filter.spendingOnly ? 'Somente gastos' : 'Tipo'),
                      active: filter.kind != null || filter.spendingOnly,
                      onPressed: () => _pickKind(context, state, filter),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_category_button'),
                      label:
                          filter.uncategorizedOnly &&
                              (filter.categories == null ||
                                  filter.categories!.isEmpty)
                          ? 'Sem categoria'
                          : (filter.category != null
                                ? filter.category!.label
                                : (filter.categories != null &&
                                          filter.categories!.isNotEmpty
                                      ? _categoriesLabel(
                                          filter.categories!,
                                          includeUncategorized:
                                              filter.uncategorizedOnly,
                                        )
                                      : 'Categoria')),
                      active:
                          filter.category != null ||
                          (filter.categories != null &&
                              filter.categories!.isNotEmpty) ||
                          filter.uncategorizedOnly,
                      onPressed: () => _pickCategory(context, state, filter),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_essentiality_button'),
                      label: filter.essentiality?.label ?? 'Essencialidade',
                      active: filter.essentiality != null,
                      onPressed: () =>
                          _pickEssentiality(context, state, filter),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_payment_method_button'),
                      label: filter.paymentMethod?.label ?? 'Pagamento',
                      active: filter.paymentMethod != null,
                      onPressed: () =>
                          _pickPaymentMethod(context, state, filter),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    _FilterPickerButton(
                      key: const Key('filter_tag_button'),
                      label: filter.tag != null ? '#${filter.tag}' : 'Tag',
                      active: filter.tag != null && filter.tag!.isNotEmpty,
                      onPressed: () => _pickTag(context, state, filter),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    FilterChip(
                      key: const Key('filter_atypical_button'),
                      label: const Text('Atípicas'),
                      selected: filter.atypicalOnly,
                      onSelected: (val) => state.updateHistoryFilter(
                        filter.copyWith(atypicalOnly: val),
                      ),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    FilterChip(
                      key: const Key('history_bulk_mode_button'),
                      avatar: Icon(
                        _bulkMode
                            ? Icons.close_rounded
                            : Icons.checklist_rtl_rounded,
                        size: 16,
                      ),
                        label: Text(_bulkMode ? 'Cancelar lote' : 'Lote'),
                        selected: _bulkMode,
                        showCheckmark: false,
                        onSelected: (_) => _toggleBulkMode(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
              if (filter.hasActiveFilters) ...[
                const SizedBox(height: GranaSpacing.sm),
                Wrap(
                  spacing: GranaSpacing.sm,
                  runSpacing: GranaSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (filter.from != null)
                      InputChip(
                        label: Text(_periodLabel(filter)),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearFrom: true, clearTo: true),
                        ),
                      ),
                    if (filter.bankId != null)
                      InputChip(
                        label: Text(data.bank(filter.bankId!).name),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(
                            clearBankId: true,
                            clearAccountId: true,
                          ),
                        ),
                      ),
                    if (filter.accountId != null)
                      InputChip(
                        label: Text(data.account(filter.accountId!).name),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearAccountId: true),
                        ),
                      ),
                    if (filter.spendingOnly && filter.kind == null)
                      InputChip(
                        label: const Text('Somente gastos'),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(spendingOnly: false),
                        ),
                      ),
                    if (filter.kind != null)
                      InputChip(
                        label: Text(filter.kind!.label),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearKind: true),
                        ),
                      ),
                    if (filter.uncategorizedOnly)
                      InputChip(
                        label: const Text('Sem categoria'),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(uncategorizedOnly: false),
                        ),
                      ),
                    if (filter.category != null)
                      InputChip(
                        label: Text(filter.category!.label),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearCategory: true),
                        ),
                      ),
                    if (filter.categories != null &&
                        filter.categories!.isNotEmpty)
                      InputChip(
                        key: const Key('filter_chip_categories'),
                        label: Text(_categoriesLabel(filter.categories!)),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearCategories: true),
                        ),
                      ),
                    if (filter.essentiality != null)
                      InputChip(
                        label: Text(filter.essentiality!.label),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearEssentiality: true),
                        ),
                      ),
                    if (filter.paymentMethod != null)
                      InputChip(
                        label: Text(filter.paymentMethod!.label),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearPaymentMethod: true),
                        ),
                      ),
                    if (filter.tag != null && filter.tag!.isNotEmpty)
                      InputChip(
                        label: Text('#${filter.tag}'),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(clearTag: true),
                        ),
                      ),
                    if (filter.atypicalOnly)
                      InputChip(
                        label: const Text('Somente atípicas'),
                        onDeleted: () => state.updateHistoryFilter(
                          filter.copyWith(atypicalOnly: false),
                        ),
                      ),
                    TextButton(
                      key: const Key('clear_filters_inline'),
                      onPressed: state.clearHistoryFilters,
                      child: const Text('Limpar filtros'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // Floating minimalist filtered summary card
        TocaEntrance(
          delayMs: 170,
          durationMs: 480,
          slideY: 30,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              GranaSpacing.lg,
              0,
              GranaSpacing.lg,
              GranaSpacing.sm,
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: GranaSpacing.lg,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: isDark ? scheme.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.fromBorderSide(granaLuxuryBorderSide(scheme)),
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
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: GranaSpacing.md,
                runSpacing: GranaSpacing.xs,
                children: [
                  Text(
                    '${result.totalCount} '
                    '${result.totalCount == 1 ? 'transação' : 'transações'}',
                    key: const Key('history_count_label'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Total filtrado: ',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    TocaAnimatedMoneyText(
                      key: const Key('history_filtered_total'),
                      cents: result.totalCents,
                      hideValues: state.hideValues,
                      useUnicodeMinus: true,
                      smallCents: true,
                      centsScale: 0.72,
                      centsOpacity: 0.50,
                      colorOverride: result.totalCents > 0
                          ? tokens.mata
                          : (result.totalCents < 0 ? tokens.outflow : null),
                      duration: const Duration(milliseconds: 360),
                      style: tokens.valorLinha.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        ),

        if (state.pendingOutboxCount > 0)
          Material(
            key: const Key('history_outbox_banner'),
            color: tokens.milho.withValues(alpha: 0.25),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GranaSpacing.lg,
                vertical: GranaSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_upload_outlined,
                    size: 18,
                    color: tokens.sobreMilho,
                  ),
                  const SizedBox(width: GranaSpacing.sm),
                  Expanded(
                    child: Text(
                      '${state.pendingOutboxCount} lançamento(s) em dinheiro '
                      'aguardando envio ao servidor.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.sobreMilho,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        if (uncategorizedGroups.isNotEmpty)
          Material(
            color: scheme.secondaryContainer,
            child: InkWell(
              key: const Key('history_open_review_queue'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReviewQueueScreen(),
                ),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: GranaSpacing.alvoDeToque,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GranaSpacing.lg,
                    vertical: GranaSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.pending_actions_outlined,
                        size: 18,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: GranaSpacing.sm),
                      Expanded(
                        child: Text(
                          'A revisar: ${uncategorizedGroups.length} '
                          'estabelecimento(s) sem categoria.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                      Text(
                        'Revisar',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Results list or empty state
        Expanded(
          child: result.items.isEmpty
              ? EmptyStateView(
                  eyebrow: 'SEM RESULTADOS',
                  icon: Icons.filter_list_off_rounded,
                  title: 'Nenhuma transação encontrada',
                  subtitle:
                      'Nenhuma movimentação combina com os filtros ativos. '
                      'Limpe os filtros para ver todo o extrato.',
                  actionLabel: 'Limpar filtros',
                  onAction: state.clearHistoryFilters,
                )
              : TocaScrollFadeEdge(
                  topHeight: 16,
                  bottomHeight: 22,
                  child: ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      GranaSpacing.lg,
                      GranaSpacing.sm,
                      GranaSpacing.lg,
                      MediaQuery.sizeOf(context).width < 600
                          ? GranaSpacing.xxl
                          : GranaSpacing.lg,
                    ),
                  itemCount:
                      result.items.length +
                      (result.totalCount > result.items.length ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    if (index == result.items.length) {
                      final remaining = result.totalCount - result.items.length;
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: GranaSpacing.sm,
                          ),
                          child: OutlinedButton(
                            key: const Key('load_more_history'),
                            onPressed: state.loadMoreHistory,
                            child: Text('Carregar mais ($remaining restantes)'),
                          ),
                        ),
                      );
                    }
                    final tx = result.items[index];
                    final account = data.account(tx.accountId);
                    final bank = data.bank(account.bankId);
                    final isSelected = _selectedIds.contains(tx.id);
                    final card = DecoratedBox(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? scheme.primaryContainer.withValues(alpha: 0.35)
                            : (isDark
                                  ? scheme.surfaceContainerLow
                                  : Colors.white),
                        borderRadius: BorderRadius.circular(GranaRadius.card),
                        border: isSelected
                            ? Border.all(
                                color: scheme.primary.withValues(alpha: 0.55),
                              )
                            : Border.fromBorderSide(
                                granaLuxuryBorderSide(scheme),
                              ),
                        boxShadow: isDark
                            ? null
                            : [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.032),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(GranaRadius.card),
                        child: TransactionRow(
                          tx: tx,
                          account: account,
                          bank: bank,
                          hideValues: state.hideValues,
                          leading: _bulkMode
                              ? Checkbox(
                                  key: Key('bulk_select_${tx.id}'),
                                  value: isSelected,
                                  onChanged: (_) => _toggleSelected(tx.id),
                                )
                              : null,
                          onTap: _bulkMode
                              ? () => _toggleSelected(tx.id)
                              : () => showTransactionDetailSheet(context, tx.id),
                        ),
                      ),
                    );
                    if (index < 8) {
                      return TocaEntrance(
                        delayMs: 225 + index * 55,
                        durationMs: 460,
                        slideY: 28,
                        beginScale: 0.955,
                        child: card,
                      );
                    }
                    return card;
                  },
                ),
                ),
        ),

        if (_bulkMode)
          Material(
            key: const Key('history_bulk_action_bar'),
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: GranaSpacing.lg,
                vertical: GranaSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_selectedIds.length} selecionada(s)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    key: const Key('history_bulk_apply_button'),
                    onPressed: _selectedIds.isEmpty
                        ? null
                        : () => _openBulkEditDialog(context, state),
                    icon: const Icon(Icons.edit_rounded, size: 18),
                    label: const Text('Editar em lote'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _periodLabel(TxFilter filter) {
    if (filter.from == null) return 'Período';
    return formatShortMonth(filter.from!);
  }

  String _categoriesLabel(
    Set<SpendingCategory> categories, {
    bool includeUncategorized = false,
  }) {
    final total = categories.length + (includeUncategorized ? 1 : 0);
    if (total == 1 && !includeUncategorized) return categories.first.label;
    return 'Demais categorias ($total)';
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

  Future<void> _pickPeriod(
    BuildContext context,
    AppState state,
    TxFilter filter,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Período',
      options: [
        TocaSheetOption(
          title: 'Todos os meses',
          subtitle: 'Mostrar histórico completo sem recorte de data',
          icon: Icon(
            Icons.all_inclusive_rounded,
            size: 20,
            color: filter.from == null ? scheme.primary : scheme.onSurface,
          ),
          selected: filter.from == null,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearFrom: true, clearTo: true),
          ),
        ),
        for (final m in state.availableMonths)
          () {
            final isSelected =
                filter.from != null &&
                filter.from!.year == m.year &&
                filter.from!.month == m.month;
            return TocaSheetOption(
              title: formatMonthYear(m),
              subtitle: 'Lançamentos de ${formatShortMonth(m)}',
              icon: Icon(
                Icons.calendar_month_rounded,
                size: 20,
                color: isSelected ? scheme.primary : scheme.onSurface,
              ),
              selected: isSelected,
              onTap: () {
                final (from, to) = monthRange(m);
                state.updateHistoryFilter(filter.copyWith(from: from, to: to));
              },
            );
          }(),
      ],
    );
  }

  Future<void> _pickBank(
    BuildContext context,
    AppState state,
    TxFilter filter,
    Dataset data,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Banco ou instituição',
      options: [
        TocaSheetOption(
          title: 'Todos os bancos',
          subtitle: 'Unir contas e cartões de todas as instituições',
          icon: Icon(
            Icons.layers_outlined,
            size: 20,
            color: filter.bankId == null ? scheme.primary : scheme.onSurface,
          ),
          selected: filter.bankId == null,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearBankId: true, clearAccountId: true),
          ),
        ),
        for (final b in data.banks)
          () {
            final isSelected = filter.bankId == b.id;
            final count = data.accounts.where((a) => a.bankId == b.id).length;
            return TocaSheetOption(
              title: b.name,
              subtitle: count == 1 ? '1 conta vinculada' : '$count contas vinculadas',
              icon: Icon(
                Icons.account_balance_outlined,
                size: 20,
                color: isSelected ? scheme.primary : scheme.onSurface,
              ),
              selected: isSelected,
              onTap: () => state.updateHistoryFilter(
                filter.copyWith(bankId: b.id, clearAccountId: true),
              ),
            );
          }(),
      ],
    );
  }

  Future<void> _pickAccount(
    BuildContext context,
    AppState state,
    TxFilter filter,
    List<Account> accounts,
    Dataset data,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Filtrar por conta',
      options: [
        TocaSheetOption(
          title: 'Todas as contas',
          subtitle: 'Exibir movimentações de todas as contas e cartões',
          icon: TocaIcon(
            TocaIconKind.wallet,
            size: 20,
            color: filter.accountId == null ? scheme.primary : scheme.onSurface,
          ),
          selected: filter.accountId == null,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearAccountId: true),
          ),
        ),
        for (final a in accounts)
          () {
            final isSelected = filter.accountId == a.id;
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
              onTap: () =>
                  state.updateHistoryFilter(filter.copyWith(accountId: a.id)),
            );
          }(),
      ],
    );
  }

  Future<void> _pickKind(
    BuildContext context,
    AppState state,
    TxFilter filter,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final allSelected = filter.kind == null && !filter.spendingOnly;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Tipo de movimento',
      options: [
        TocaSheetOption(
          title: 'Todos os tipos',
          subtitle: 'Gastos, receitas, transferências e faturas',
          icon: Icon(
            Icons.swap_vert_rounded,
            size: 20,
            color: allSelected ? scheme.primary : scheme.onSurface,
          ),
          selected: allSelected,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearKind: true, spendingOnly: false),
          ),
        ),
        for (final k in TxKind.values)
          () {
            final isSelected = filter.kind == k;
            final accent = k == TxKind.income
                ? tokens.mata
                : (k == TxKind.refund
                      ? tokens.rio
                      : (k == TxKind.expense
                            ? tokens.outflow
                            : scheme.onSurface));
            return TocaSheetOption(
              title: k.label,
              icon: Icon(iconForTxKind(k), size: 20, color: accent),
              selected: isSelected,
              onTap: () => state.updateHistoryFilter(
                filter.copyWith(kind: k, spendingOnly: false),
              ),
            );
          }(),
      ],
    );
  }

  Future<void> _pickCategory(
    BuildContext context,
    AppState state,
    TxFilter filter,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final allSelected =
        filter.category == null &&
        (filter.categories == null || filter.categories!.isEmpty) &&
        !filter.uncategorizedOnly;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Categoria',
      options: [
        TocaSheetOption(
          title: 'Todas as categorias',
          subtitle: 'Mostrar lançamentos de qualquer categoria',
          icon: Icon(
            Icons.grid_view_rounded,
            size: 20,
            color: allSelected ? scheme.primary : scheme.onSurface,
          ),
          selected: allSelected,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(
              clearCategory: true,
              clearCategories: true,
              uncategorizedOnly: false,
            ),
          ),
        ),
        for (final c in SpendingCategory.values)
          () {
            final isSelected = !filter.uncategorizedOnly && filter.category == c;
            final catColor = tokens.colorForCategory(c);
            return TocaSheetOption(
              title: c.label,
              iconBackground: catColor.withValues(alpha: 0.14),
              icon: CategoryClayIcon(
                category: c,
                size: 26,
                fallbackIconSize: 19,
                fallbackColor: catColor,
              ),
              selected: isSelected,
              onTap: () => state.updateHistoryFilter(
                filter.copyWith(
                  category: c,
                  clearCategories: true,
                  uncategorizedOnly: false,
                ),
              ),
            );
          }(),
      ],
    );
  }

  Future<void> _pickEssentiality(
    BuildContext context,
    AppState state,
    TxFilter filter,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    String subtitleFor(Essentiality e) => switch (e) {
      Essentiality.essential => 'Contas vitais e compromissos fixos',
      Essentiality.important => 'Qualidade de vida e manutenção do dia a dia',
      Essentiality.flexible => 'Lazer, desejos e gastos opcionais',
    };

    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Essencialidade',
      options: [
        TocaSheetOption(
          title: 'Todas',
          subtitle: 'Exibir todos os níveis de prioridade',
          icon: Icon(
            Icons.tune_rounded,
            size: 20,
            color: filter.essentiality == null
                ? scheme.primary
                : scheme.onSurface,
          ),
          selected: filter.essentiality == null,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearEssentiality: true),
          ),
        ),
        for (final e in Essentiality.values)
          () {
            final isSelected = filter.essentiality == e;
            final color = tokens.colorForEssentiality(e);
            return TocaSheetOption(
              title: e.label,
              subtitle: subtitleFor(e),
              iconBackground: color.withValues(alpha: 0.16),
              icon: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              selected: isSelected,
              onTap: () => state.updateHistoryFilter(
                filter.copyWith(essentiality: e),
              ),
            );
          }(),
      ],
    );
  }

  Future<void> _pickPaymentMethod(
    BuildContext context,
    AppState state,
    TxFilter filter,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Meio de pagamento',
      options: [
        TocaSheetOption(
          title: 'Todos os meios',
          subtitle: 'Pix, cartões, dinheiro, boleto e transferências',
          icon: Icon(
            Icons.payments_outlined,
            size: 20,
            color: filter.paymentMethod == null
                ? scheme.primary
                : scheme.onSurface,
          ),
          selected: filter.paymentMethod == null,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearPaymentMethod: true),
          ),
        ),
        for (final pm in PaymentMethod.values)
          () {
            final isSelected = filter.paymentMethod == pm;
            return TocaSheetOption(
              key: Key('pick_pm_${pm.name}'),
              title: pm.label,
              icon: Icon(
                iconForPaymentMethod(pm),
                size: 20,
                color: isSelected ? scheme.primary : scheme.onSurface,
              ),
              selected: isSelected,
              onTap: () => state.updateHistoryFilter(
                filter.copyWith(paymentMethod: pm),
              ),
            );
          }(),
      ],
    );
  }

  Future<void> _pickTag(
    BuildContext context,
    AppState state,
    TxFilter filter,
  ) {
    final tags = state.allTags;
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    return showTocaOptionSheet(
      context: context,
      eyebrow: 'Filtrar extrato',
      title: 'Filtrar por tag',
      options: [
        TocaSheetOption(
          title: 'Todas as tags',
          subtitle: 'Exibir lançamentos com ou sem tags',
          icon: Icon(
            Icons.sell_outlined,
            size: 20,
            color: filter.tag == null ? scheme.primary : scheme.onSurface,
          ),
          selected: filter.tag == null,
          onTap: () => state.updateHistoryFilter(
            filter.copyWith(clearTag: true),
          ),
        ),
        for (final tag in tags)
          () {
            final isSelected = filter.tag == tag;
            return TocaSheetOption(
              key: Key('pick_tag_$tag'),
              title: '#$tag',
              icon: Icon(
                Icons.label_outline_rounded,
                size: 20,
                color: isSelected ? scheme.primary : scheme.onSurface,
              ),
              selected: isSelected,
              onTap: () =>
                  state.updateHistoryFilter(filter.copyWith(tag: tag)),
            );
          }(),
      ],
      emptyNotice: tags.isEmpty
          ? Container(
              padding: const EdgeInsets.all(GranaSpacing.md),
              decoration: BoxDecoration(
                color: isDark ? scheme.surfaceContainerLow : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.fromBorderSide(granaLuxuryBorderSide(scheme)),
              ),
              child: Text(
                'Nenhuma tag cadastrada ainda. Adicione tags nos detalhes de '
                'uma transação ou ao lançar um gasto em dinheiro.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            )
          : null,
    );
  }
}

class _FilterPickerButton extends StatelessWidget {
  const _FilterPickerButton({
    super.key,
    required this.label,
    required this.active,
    required this.onPressed,
  });

  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? Colors.white : scheme.onSurface;
    return TocaPressScale(
      pressedScale: 0.95,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          child: AnimatedContainer(
            duration: GranaMotion.duration(context, GranaMotion.fast),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(13, 7, 9, 7),
            decoration: granaFlamePillDecoration(context, selected: active),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: active
                        ? granaBrandFontFamily
                        : granaUiFontFamily,
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    color: fg,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 18,
                  color: active ? Colors.white : scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
