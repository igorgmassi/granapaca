import 'package:material_ui/material_ui.dart';

import '../finance/cards_transfers_engine.dart';
import '../finance/model.dart';
import '../finance/queries.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import 'onboarding_screen.dart';
import 'transaction_detail_sheet.dart';

/// Bank detail & switcher screen (RF-17) including Credit Cards & Bills (RF-20).
class BankDetailScreen extends StatefulWidget {
  const BankDetailScreen({super.key, this.initialBankId});

  final String? initialBankId;

  @override
  State<BankDetailScreen> createState() => _BankDetailScreenState();
}

class _BankDetailScreenState extends State<BankDetailScreen> {
  String? _selectedBankId;

  @override
  void initState() {
    super.initState();
    _selectedBankId = widget.initialBankId;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final data = state.effectiveDataset;
    final banks = data.banks;
    final selectedBank = _selectedBankId == null
        ? null
        : banks.where((b) => b.id == _selectedBankId).firstOrNull;
    final effectiveBankId = selectedBank?.id;
    final serverBills = state.syncedCardBillsAsCardBills;
    final s = summary(
      data,
      state.selectedMonth,
      bankId: effectiveBankId,
      syncedCardBills: serverBills,
    );

    final accounts = data.accounts
        .where((a) => effectiveBankId == null || a.bankId == effectiveBankId)
        .toList(growable: false);
    final regularAccounts = accounts
        .where((a) => a.kind != AccountKind.creditCard)
        .toList(growable: false);
    final cardAccounts = accounts
        .where((a) => a.kind == AccountKind.creditCard)
        .toList(growable: false);

    final txResult = effectiveHistory(
      data,
      state.effectiveTransactions,
      TxFilter(bankId: effectiveBankId),
      limit: 30,
    );

    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;

    Widget buildBankPill({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          child: AnimatedContainer(
            duration: GranaMotion.duration(context, GranaMotion.fast),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: granaFlamePillDecoration(
              context,
              selected: selected,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: selected
                    ? granaBrandFontFamily
                    : granaUiFontFamily,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? Colors.white : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 62,
        title: Text(
          selectedBank?.name ?? 'Todos os bancos',
          style: textTheme.titleLarge?.copyWith(
            fontFamily: granaBrandFontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          TocaCircleActionButton(
            tooltip: state.hideValues ? 'Mostrar valores' : 'Esconder valores',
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
          Expanded(
            child: TocaScrollFadeEdge(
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
                      // Bank switcher pills (RF-17)
                      TocaEntrance(
                        delayMs: 0,
                        durationMs: 260,
                        slideY: 8,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              buildBankPill(
                                key: const Key('bank_switch_all'),
                                label: 'Todos',
                                selected: effectiveBankId == null,
                                onTap: () =>
                                    setState(() => _selectedBankId = null),
                              ),
                              for (final b in banks) ...[
                                const SizedBox(width: GranaSpacing.sm),
                                buildBankPill(
                                  key: Key('bank_switch_${b.id}'),
                                  label: b.name,
                                  selected: effectiveBankId == b.id,
                                  onTap: () =>
                                      setState(() => _selectedBankId = b.id),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: GranaSpacing.lg),

                      // Summary Bento card
                      TocaEntrance(
                        delayMs: 55,
                        durationMs: 320,
                        child: Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(GranaRadius.bento),
                        side: granaLuxuryBorderSide(scheme),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(GranaSpacing.xl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'RESUMO DO MÊS',
                                        style: granaSectionEyebrowStyle(scheme),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        selectedBank == null
                                            ? 'Resumo consolidado · ${formatShortMonth(state.selectedMonth)}'
                                            : '${selectedBank.name} · ${formatShortMonth(state.selectedMonth)}',
                                        style: textTheme.titleMedium?.copyWith(
                                          fontFamily: granaBrandFontFamily,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selectedBank != null)
                                  () {
                                    final (statusBg, statusFg) = switch (selectedBank
                                        .connectionStatus) {
                                      ConnectionStatus.needsReconnect => (
                                        scheme.errorContainer,
                                        scheme.onErrorContainer,
                                      ),
                                      ConnectionStatus.expiringSoon => (
                                        tokens.milho.withValues(alpha: 0.25),
                                        tokens.sobreMilho,
                                      ),
                                      ConnectionStatus.connected => (
                                        tokens.mata.withValues(alpha: 0.14),
                                        tokens.mata,
                                      ),
                                    };
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusBg,
                                        borderRadius: BorderRadius.circular(
                                          GranaRadius.pill,
                                        ),
                                      ),
                                      child: Text(
                                        selectedBank.connectionStatus.label,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: statusFg,
                                        ),
                                      ),
                                    );
                                  }(),
                              ],
                            ),
                            if (selectedBank != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                selectedBank.lastSyncedLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const SizedBox(height: GranaSpacing.lg),
                            Wrap(
                              spacing: GranaSpacing.xl,
                              runSpacing: GranaSpacing.md,
                              children: [
                                _SummaryMetric(
                                  label: 'Saldo em contas',
                                  cents: s.balanceCents,
                                  hideValues: state.hideValues,
                                ),
                                _SummaryMetric(
                                  label: 'Fatura aberta',
                                  cents: s.cardBillCents,
                                  hideValues: state.hideValues,
                                ),
                                _SummaryMetric(
                                  label: 'Receitas do mês',
                                  cents: s.receivedCents,
                                  hideValues: state.hideValues,
                                  showPlusSign: true,
                                  colorOverride: tokens.mata,
                                ),
                                _SummaryMetric(
                                  label: 'Gastos do mês',
                                  cents: -s.spentCents,
                                  hideValues: state.hideValues,
                                  useUnicodeMinus: true,
                                  colorOverride: s.spentCents > 0
                                      ? tokens.outflow
                                      : null,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    ),
                    const SizedBox(height: GranaSpacing.xl),

                    // Accounts section
                    if (accounts.isEmpty)
                      const EmptyStateView(
                        icon: Icons.account_balance_outlined,
                        title: 'Nenhuma conta cadastrada',
                        subtitle:
                            'As contas e cartões vinculados a esta instituição '
                            'aparecerão aqui após a próxima sincronização.',
                      )
                    else if (regularAccounts.isNotEmpty) ...[
                      Text(
                        'CONTAS',
                        style: granaSectionEyebrowStyle(scheme),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Contas',
                        style: textTheme.titleMedium?.copyWith(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: GranaSpacing.sm),
                      for (final a in regularAccounts) ...[
                        Card(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(GranaRadius.card),
                            side: granaLuxuryBorderSide(scheme),
                          ),
                          child: ListTile(
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: Color(
                                  data.bank(a.bankId).colorValue,
                                ).withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                a.kind == AccountKind.savings
                                    ? Icons.savings_outlined
                                    : Icons.account_balance_outlined,
                                size: 20,
                                color: Color(data.bank(a.bankId).colorValue),
                              ),
                            ),
                            title: Text(
                              a.name,
                              style: TextStyle(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${a.kind.label} · ${data.bank(a.bankId).name}',
                            ),
                            trailing: MoneyText(
                              cents: accountBalanceCents(data, a),
                              hideValues: state.hideValues,
                              smallCents: true,
                              centsScale: 0.74,
                              centsOpacity: 0.52,
                              style: tokens.valorLinha.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                      ],
                    ],

                    // Credit cards & bills section (RF-20)
                    if (cardAccounts.isNotEmpty) ...[
                      const SizedBox(height: GranaSpacing.lg),
                      Text(
                        'CRÉDITO',
                        style: granaSectionEyebrowStyle(scheme),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Cartões e faturas',
                        style: textTheme.titleMedium?.copyWith(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: GranaSpacing.sm),
                      for (final card in cardAccounts) ...[
                        _CreditCardSection(
                          card: card,
                          bills: cardBills(
                            data,
                            card.id,
                            syncedCardBills: serverBills,
                          ),
                          hideValues: state.hideValues,
                          onTapBill: (bill) =>
                              _showCardBillSheet(context, card, bill),
                        ),
                        const SizedBox(height: GranaSpacing.md),
                      ],
                      _CardProjectionSection(
                        report: state.cardProjectionFor(
                          months: state.cardProjectionMonths,
                          accountId: cardAccounts.length == 1
                              ? cardAccounts.first.id
                              : null,
                        ),
                        selectedMonths: state.cardProjectionMonths,
                        hideValues: state.hideValues,
                        onSelectMonths: state.setCardProjectionMonths,
                      ),
                    ],

                    // Floating transactions for this bank / all banks
                    const SizedBox(height: GranaSpacing.lg),
                    Text(
                      'MOVIMENTAÇÕES',
                      style: granaSectionEyebrowStyle(scheme),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selectedBank == null
                          ? 'Movimentações recentes'
                          : 'Movimentações de ${selectedBank.name}',
                      style: textTheme.titleMedium?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: GranaSpacing.sm),
                    if (txResult.items.isEmpty)
                      const EmptyStateView(
                        icon: Icons.receipt_long_outlined,
                        title: 'Nenhuma movimentação encontrada',
                        subtitle:
                            'Quando houver lançamentos neste banco, eles '
                            'aparecerão aqui.',
                      )
                    else
                      for (final (i, tx) in txResult.items.indexed) ...[
                        if (i > 0) const SizedBox(height: 8),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: isDark
                                ? scheme.surfaceContainerLow
                                : Colors.white,
                            borderRadius: BorderRadius.circular(GranaRadius.card),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: isDark ? 0.85 : 0.55,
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
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(GranaRadius.card),
                            child: TransactionRow(
                              tx: tx,
                              account: data.account(tx.accountId),
                              bank: data.bank(
                                data.account(tx.accountId).bankId,
                              ),
                              hideValues: state.hideValues,
                              onTap: () =>
                                  showTransactionDetailSheet(context, tx.id),
                            ),
                          ),
                        ),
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

  Future<void> _showCardBillSheet(
    BuildContext context,
    Account card,
    CardBill initialBill,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final state = AppScope.of(sheetContext);
        final data = state.effectiveDataset;
        final bank = data.bank(card.bankId);
        final bill = cardBills(
          data,
          card.id,
          syncedCardBills: state.syncedCardBillsAsCardBills,
        ).firstWhere(
          (b) => b.year == initialBill.year && b.month == initialBill.month,
          orElse: () => CardBill(
            accountId: initialBill.accountId,
            year: initialBill.year,
            month: initialBill.month,
            closingDate: initialBill.closingDate,
            dueDate: initialBill.dueDate,
            totalCents: 0,
            isOpen: initialBill.isOpen,
            purchases: const [],
          ),
        );
        final billTxs = [
          for (final p in bill.purchases) state.effectiveById(p.id),
        ];
        final tokens = GranaTokens.of(sheetContext);
        final sheetScheme = Theme.of(sheetContext).colorScheme;
        final isDarkSheet = sheetScheme.brightness == Brightness.dark;
        final textTheme = Theme.of(sheetContext).textTheme;

        return FractionallySizedBox(
          heightFactor: 0.85,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  GranaSpacing.lg,
                  0,
                  GranaSpacing.sm,
                  GranaSpacing.md,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DETALHE DA FATURA',
                            style: granaSectionEyebrowStyle(sheetScheme),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Fatura ${formatMonthYear(DateTime(bill.year, bill.month))}',
                            style: textTheme.titleLarge?.copyWith(
                              fontFamily: granaBrandFontFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${card.name} ${card.lastFourDigits != null ? '•••• ${card.lastFourDigits}' : ''} · '
                            '${bill.isOpen ? 'Aberta' : 'Fechada'}',
                            style: TextStyle(
                              color: sheetScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          MoneyText(
                            cents: bill.totalCents,
                            hideValues: state.hideValues,
                            smallCents: true,
                            centsScale: 0.68,
                            centsOpacity: 0.55,
                            style: tokens.valorGrande.copyWith(
                              fontFamily: granaBrandFontFamily,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Fechamento: ${formatFullDate(bill.closingDate)} · '
                            'Vencimento: ${formatFullDate(bill.dueDate)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: sheetScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const TocaCloseCircleButton(),
                  ],
                ),
              ),
              Divider(height: 1, color: sheetScheme.outlineVariant),
              Expanded(
                child: TocaScrollFadeEdge(
                  topHeight: 14,
                  bottomHeight: 18,
                  color: isDarkSheet
                      ? sheetScheme.surface
                      : const Color(0xFFFAF8F5),
                  child: ListView.separated(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    itemCount: billTxs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (itemContext, index) {
                      final tx = billTxs[index];
                      return TocaEntrance(
                        delayMs: (index * 30).clamp(0, 180),
                        durationMs: 260,
                        slideY: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: isDarkSheet
                                ? sheetScheme.surfaceContainerLow
                                : Colors.white,
                            borderRadius: BorderRadius.circular(
                              GranaRadius.card,
                            ),
                            border: Border.all(
                              color: sheetScheme.outlineVariant.withValues(
                                alpha: isDarkSheet ? 0.85 : 0.55,
                              ),
                            ),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              GranaRadius.card,
                            ),
                            child: TransactionRow(
                              tx: tx,
                              account: card,
                              bank: bank,
                              hideValues: state.hideValues,
                              onTap: () => showTransactionDetailSheet(
                                sheetContext,
                                tx.id,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.cents,
    required this.hideValues,
    this.showPlusSign = false,
    this.useUnicodeMinus = false,
    this.colorOverride,
  });

  final String label;
  final int cents;
  final bool hideValues;
  final bool showPlusSign;
  final bool useUnicodeMinus;
  final Color? colorOverride;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        MoneyText(
          cents: cents,
          hideValues: hideValues,
          showPlusSign: showPlusSign,
          useUnicodeMinus: useUnicodeMinus,
          smallCents: true,
          centsScale: 0.68,
          centsOpacity: 0.52,
          colorOverride: colorOverride,
          style: tokens.valorGrande.copyWith(
            fontFamily: granaBrandFontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _CreditCardSection extends StatelessWidget {
  const _CreditCardSection({
    required this.card,
    required this.bills,
    required this.hideValues,
    required this.onTapBill,
  });

  final Account card;
  final List<CardBill> bills;
  final bool hideValues;
  final void Function(CardBill bill) onTapBill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: granaLuxuryBorderSide(scheme),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.credit_card_rounded,
                    size: 20,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.name,
                        style: textTheme.titleSmall?.copyWith(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (card.lastFourDigits != null)
                        Text(
                          'Final •••• ${card.lastFourDigits}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (card.closingDay != null && card.dueDay != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Fecha dia ${card.closingDay} · Vence dia ${card.dueDay}',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            const Divider(height: 1),
            for (final (i, bill) in bills.indexed) ...[
              if (i > 0) const Divider(height: 1),
              ListTile(
                key: Key('card_bill_${bill.year}_${bill.month}'),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: GranaSpacing.xs,
                ),
                title: Wrap(
                  spacing: GranaSpacing.sm,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      formatMonthYear(DateTime(bill.year, bill.month)),
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: bill.isOpen
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                      ),
                      child: Text(
                        bill.isOpen ? 'Aberta' : 'Fechada',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: bill.isOpen
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '${bill.purchases.length} compras · '
                  'Vence em ${formatFullDate(bill.dueDate)}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MoneyText(
                      cents: bill.totalCents,
                      hideValues: hideValues,
                      smallCents: true,
                      centsScale: 0.74,
                      centsOpacity: 0.52,
                      style: tokens.valorLinha.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
                onTap: () => onTapBill(bill),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardProjectionSection extends StatelessWidget {
  const _CardProjectionSection({
    required this.report,
    required this.selectedMonths,
    required this.hideValues,
    required this.onSelectMonths,
  });

  final CardProjectionReport report;
  final int selectedMonths;
  final bool hideValues;
  final ValueChanged<int> onSelectMonths;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('card_projection_section'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: granaLuxuryBorderSide(scheme),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PROJEÇÃO E PARCELAS',
                        style: granaSectionEyebrowStyle(scheme),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Faturas futuras e melhor dia',
                        style: textTheme.titleSmall?.copyWith(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in const [6, 12])
                      ChoiceChip(
                        key: Key('card_projection_toggle_$m'),
                        label: Text(
                          '${m}m',
                          style: const TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        selected: selectedMonths == m,
                        onSelected: (_) => onSelectMonths(m),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            for (final cardInfo in report.cards)
              Container(
                margin: const EdgeInsets.only(bottom: GranaSpacing.sm),
                padding: const EdgeInsets.all(GranaSpacing.md),
                decoration: BoxDecoration(
                  color: cardInfo.isBestPurchaseWindow
                      ? tokens.mata.withValues(alpha: 0.12)
                      : scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(GranaRadius.card),
                  border: Border.all(
                    color: cardInfo.isBestPurchaseWindow
                        ? tokens.mata.withValues(alpha: 0.35)
                        : scheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          cardInfo.accountName,
                          style: textTheme.labelLarge?.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.mata.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                          ),
                          child: Text(
                            'Melhor dia: ${cardInfo.bestPurchaseDay}',
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tokens.mata,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      cardInfo.purchaseWindowAdvice,
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: GranaSpacing.xs),
            Text(
              'Linha do tempo ($selectedMonths meses)',
              style: textTheme.labelLarge?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: GranaSpacing.xs),
            for (final row in report.timeline)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 68,
                      child: Text(
                        row.month,
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                          fontFeatures: GranaTokens.tabularFeatures,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: switch (row.commitmentStatus) {
                              'high' => scheme.errorContainer,
                              'attention' => tokens.milho.withValues(
                                alpha: 0.28,
                              ),
                              'healthy' => tokens.mata.withValues(alpha: 0.14),
                              _ => scheme.surfaceContainerHighest,
                            },
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                          ),
                          child: Text(
                            '${row.statusLabel} · ${row.incomeCommitmentPercent.toStringAsFixed(0)}%',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: switch (row.commitmentStatus) {
                                'high' => scheme.onErrorContainer,
                                'attention' =>
                                  scheme.brightness == Brightness.dark
                                      ? tokens.milho
                                      : tokens.sobreMilho,
                                'healthy' => tokens.mata,
                                _ => scheme.onSurfaceVariant,
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MoneyText(
                      cents: row.projectedTotalCents,
                      hideValues: hideValues,
                      style: tokens.valorLinha.copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
            if (report.activeInstallments.isNotEmpty) ...[
              const Divider(height: 20),
              Text(
                'Parcelamentos ativos (${report.activeInstallments.length})',
                style: textTheme.labelLarge?.copyWith(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final plan in report.activeInstallments)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plan.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Faltam ${plan.remainingInstallments} de '
                              '${plan.installmentTotal} parcelas · até ${plan.lastInstallmentMonth}',
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      MoneyText(
                        cents: plan.remainingTotalCents,
                        hideValues: hideValues,
                        style: tokens.valorLinha.copyWith(fontSize: 13),
                      ),
                    ],
                  ),
                ),
            ],
            const Divider(height: 20),
            Row(
              children: [
                Icon(
                  Icons.verified_outlined,
                  size: 16,
                  color: tokens.mata,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Conciliação sem dupla contagem: pagamentos de fatura '
                    '(${report.reconciliation.pairedPaymentsCount + report.reconciliation.unpairedBankPaymentsCount}) '
                    'não inflam seus gastos.',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (report.reconciliation.excludedCardPaymentsCents > 0) ...[
                  const SizedBox(width: 6),
                  MoneyText(
                    cents: report.reconciliation.excludedCardPaymentsCents,
                    hideValues: hideValues,
                    style: tokens.valorLinha.copyWith(
                      fontSize: 12,
                      color: tokens.mata,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
