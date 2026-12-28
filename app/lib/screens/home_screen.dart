import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../finance/model.dart';
import '../finance/queries.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_bento_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_guide_widgets.dart';
import '../widgets/toca_motion.dart';
import 'assistant_screen.dart';
import 'bank_detail_screen.dart';
import 'cash_entry_sheet.dart';
import 'connections_screen.dart';
import 'local_account_sheet.dart';
import 'receipts_export_screen.dart';
import 'review_queue_screen.dart';
import 'transaction_detail_sheet.dart';

/// Main overview screen (RF-13, RF-16, RF-17, RF-05) with Bento Grid layout,
/// tactile leather wallet, and visual bank cards deck.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _handleRefresh(BuildContext context, AppState state) async {
    if (state.isDemoMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Modo demonstração: na sua instância, arrastar sincroniza os '
            'bancos conectados (que costumam atualizar uma vez por dia).',
          ),
        ),
      );
      return;
    }
    if (state.isLocalDeviceMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Modo local: seus dados ficam cifrados só neste aparelho. Use "+" '
            'para lançar gastos ou importe um extrato OFX/CSV.',
          ),
        ),
      );
      return;
    }
    try {
      final synced = await state.syncFromServer(triggerBankSync: false);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            synced
                ? 'Dados sincronizados com o seu servidor.'
                : 'Sem conexão com o servidor. Exibindo últimos dados salvos.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.simulateNoConnections ||
        (state.isServerMode && state.effectiveDataset.banks.isEmpty)) {
      return EmptyStateView(
        eyebrow: 'PRIMEIRO PASSO',
        pacocaPose: PacocaClayPose.welcome,
        icon: Icons.account_balance_outlined,
        title: 'Conecte seus bancos para começar',
        subtitle:
            'Reúna contas, cartões e faturas num só lugar, somente leitura '
            'e na sua própria instância — ou use só neste aparelho sem servidor.',
        actionLabel: 'Conectar primeiro banco',
        onAction: state.isServerMode
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ConnectionsScreen(),
                ),
              )
            : () =>
                  showServerOnlyDialog(context, 'Conectar banco via Meu Pluggy'),
        secondaryActionLabel: state.isDemoMode
            ? 'Voltar aos dados da demo'
            : null,
        onSecondaryAction: state.isDemoMode
            ? () => state.setSimulateNoConnections(false)
            : null,
        tertiaryActionKey: const Key('empty_home_use_local_device'),
        tertiaryActionLabel: 'Usar só neste aparelho (sem servidor)',
        onTertiaryAction: () => state.startLocalDeviceMode(),
      );
    }

    final data = state.effectiveDataset;
    final month = state.selectedMonth;
    final (from, to) = monthRange(month);
    final serverBills = state.syncedCardBillsAsCardBills;
    final s = summary(data, month, syncedCardBills: serverBills);
    final monthHistory = effectiveHistory(
      data,
      state.effectiveTransactions,
      TxFilter(from: from, to: to),
    );
    final monthPlainTxs = [for (final t in monthHistory.items) t.toTransaction()];
    final essShares = essentialityBreakdown(monthPlainTxs);
    final ranking = categoryRanking(monthPlainTxs);
    final recentTxs = monthHistory.items.take(5).toList(growable: false);

    final cardAccounts = data.accounts
        .where((a) => a.kind == AccountKind.creditCard)
        .toList(growable: false);
    final upcomingBills = <HomeUpcomingBill>[
      for (final card in cardAccounts)
        () {
          final bills = cardBills(data, card.id, syncedCardBills: serverBills);
          final activeBill =
              bills
                  .where((b) => b.year == month.year && b.month == month.month)
                  .firstOrNull ??
              bills.where((b) => b.isOpen).firstOrNull ??
              bills.firstOrNull;
          return HomeUpcomingBill(
            bankId: card.bankId,
            cardName: card.name,
            lastFourDigits: card.lastFourDigits,
            dueDay: card.dueDay ?? 10,
            closingDay: card.closingDay,
            totalCents: activeBill?.totalCents ?? 0,
            isOpen: activeBill?.isOpen ?? true,
          );
        }(),
    ]..sort((a, b) {
        final todayDay = data.today.day;
        final aDist = (a.dueDay - todayDay + 31) % 31;
        final bDist = (b.dueDay - todayDay + 31) % 31;
        return aDist.compareTo(bDist);
      });
    final firstCardAccount = cardAccounts.firstOrNull;
    final defaultCardBankId =
        upcomingBills.firstOrNull?.bankId ??
        firstCardAccount?.bankId ??
        (data.banks.isNotEmpty ? data.banks.first.id : null);
    final bankNameById = {for (final b in data.banks) b.id: b.name};
    final cardSubtitle = firstCardAccount == null
        ? 'Sem cartão cadastrado'
        : '${firstCardAccount.name}'
              '${firstCardAccount.lastFourDigits != null ? ' •••• ${firstCardAccount.lastFourDigits}' : ''}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 840;

        final monthBar = _MonthSelectorBar(
          months: state.availableMonths,
          selected: month,
          onSelect: state.selectMonth,
        );

        final quickActionsCard = TocaQuickActionsCard(
          onAddEntry: () => showCashEntrySheet(context),
          onScanReceipt: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ReceiptsExportScreen(),
            ),
          ),
          onOpenReview: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ReviewQueueScreen(),
            ),
          ),
          onOpenConnections: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const ConnectionsScreen(),
            ),
          ),
        );

        final localQuickStart =
            state.isLocalDeviceMode && data.transactions.isEmpty
            ? _LocalDeviceQuickStartCard(
                onAddAccount: () => showAddLocalAccountSheet(context),
                onAddEntry: () => showCashEntrySheet(context),
                onImportStatement: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ReceiptsExportScreen(),
                  ),
                ),
              )
            : null;

        final firstUseTourBanner = !state.guideTourCompleted
            ? TocaFirstUseTourBanner(
                onStartTour: () => showTocaPacocaTourDialog(
                  context: context,
                  onSelectTab: state.selectTab,
                  onFinishOrSkip: () => state.setGuideTourCompleted(true),
                ),
                onSkipTour: () => state.setGuideTourCompleted(true),
              )
            : null;

        final heroCard = TocaHeroBalanceCard(
          summaryData: s,
          essentialityShares: essShares,
          monthLabel: formatShortMonth(month),
          hideValues: state.hideValues,
        );

        final firstStepsChecklist = !state.homeChecklistDismissed
            ? TocaFirstStepsChecklistCard(
                accountDone: state.guideChecklistStepAccountDone,
                entryDone: state.guideChecklistStepEntryDone,
                backupDone: state.guideChecklistStepBackupDone,
                onToggleAccountDone: () => state.markGuideChecklistStep(
                  AppState.checklistStepAccount,
                  done: !state.guideChecklistStepAccountDone,
                ),
                onToggleEntryDone: () => state.markGuideChecklistStep(
                  AppState.checklistStepEntry,
                  done: !state.guideChecklistStepEntryDone,
                ),
                onToggleBackupDone: () => state.markGuideChecklistStep(
                  AppState.checklistStepBackup,
                  done: !state.guideChecklistStepBackupDone,
                ),
                onOpenAccountFlow: () {
                  if (state.isLocalDeviceMode) {
                    showAddLocalAccountSheet(context);
                  } else {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ConnectionsScreen(),
                      ),
                    );
                  }
                },
                onOpenEntryFlow: () => showCashEntrySheet(context),
                onOpenBackupFlow: () => showTocaChecklistBackupActionSheet(
                  context: context,
                  onOpenImportReceipts: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReceiptsExportScreen(),
                    ),
                  ),
                  onOpenGpacaSettings: () => state.selectTab(4),
                ),
                onDismiss: () => state.setHomeChecklistDismissed(true),
              )
            : null;

        final bentoHubRow = monthPlainTxs.isEmpty
            ? null
            : BentoAsymmetricHubRow(
                pendingReviewGroups: state.reviewQueueGroups.length,
                totalMonthTransactions: monthPlainTxs.length,
                summaryData: s,
                hideValues: state.hideValues,
                nextDueDay:
                    upcomingBills.firstOrNull?.dueDay ??
                    firstCardAccount?.dueDay,
                cardLabel: cardSubtitle,
                upcomingBills: upcomingBills,
                onOpenReviewQueue: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ReviewQueueScreen(),
                  ),
                ),
                onOpenAssistant: () => openPacocaAssistant(context, state),
                onOpenCard: defaultCardBankId == null
                    ? null
                    : () => _openBank(context, defaultCardBankId),
                onOpenBillBank: (bankId) => _openBank(context, bankId),
              );

        final walletCard = TocaLeatherWalletCard(
          summaryData: s,
          hideValues: state.hideValues,
          cardSubtitle: cardSubtitle,
          cardAccounts: cardAccounts,
          bankNameById: bankNameById,
          onOpenCard: defaultCardBankId == null
              ? null
              : () => _openBank(context, defaultCardBankId),
        );

        final categoriesCard = BentoCategoriesCard(
          ranking: ranking,
          hideValues: state.hideValues,
          onOpenSpending: () {
            state.setSpendingFilters(month: month);
            state.selectTab(2);
          },
          onSelectCategory: (category) {
            state.openHistoryWithFilter(
              TxFilter(
                from: from,
                to: to,
                category: category,
                uncategorizedOnly: category == null,
                spendingOnly: true,
              ),
            );
          },
        );

        final banksSection = BankVisualCardsGrid(
          data: data,
          month: month,
          syncedCardBills: serverBills,
          hideValues: state.hideValues,
          onSelectBank: (bankId) => _openBank(context, bankId),
          onAddLocalAccount: state.isLocalDeviceMode
              ? () => showAddLocalAccountSheet(context)
              : null,
        );

        final recentSection = _RecentTransactionsSection(
          data: data,
          transactions: recentTxs,
          hideValues: state.hideValues,
          onViewAll: () => state.openHistoryWithFilter(
            TxFilter(from: from, to: to),
          ),
          onTapTransaction: (txId) => showTransactionDetailSheet(context, txId),
        );

        if (isDesktop) {
          return TocaScrollFadeEdge(
            topHeight: 14,
            bottomHeight: 20,
            child: RefreshIndicator(
              onRefresh: () => _handleRefresh(context, state),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(GranaSpacing.lg),
                children: [
                  TocaEntrance(
                    delayMs: 20,
                    durationMs: 440,
                    slideY: 20,
                    child: monthBar,
                  ),
                  if (localQuickStart != null) ...[
                    const SizedBox(height: GranaSpacing.lg),
                    TocaEntrance(
                      delayMs: 85,
                      durationMs: 480,
                      slideY: 28,
                      child: localQuickStart,
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.lg),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TocaEntrance(
                              delayMs: 100,
                              durationMs: 540,
                              slideY: 36,
                              beginScale: 0.94,
                              child: heroCard,
                            ),
                            if (bentoHubRow != null) ...[
                              const SizedBox(height: GranaSpacing.lg),
                              TocaEntrance(
                                delayMs: 205,
                                durationMs: 520,
                                slideY: 34,
                                beginScale: 0.945,
                                child: bentoHubRow,
                              ),
                            ],
                            const SizedBox(height: GranaSpacing.xl),
                            TocaEntrance(
                              delayMs: 300,
                              durationMs: 500,
                              slideY: 30,
                              child: banksSection,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: GranaSpacing.xl),
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (firstUseTourBanner != null) ...[
                              firstUseTourBanner,
                              const SizedBox(height: GranaSpacing.md),
                            ],
                            TocaEntrance(
                              delayMs: 135,
                              durationMs: 500,
                              slideY: 32,
                              child: quickActionsCard,
                            ),
                            if (firstStepsChecklist != null) ...[
                              const SizedBox(height: GranaSpacing.md),
                              TocaEntrance(
                                delayMs: 145,
                                durationMs: 360,
                                slideY: 0,
                                beginScale: 1.0,
                                child: firstStepsChecklist,
                              ),
                            ],
                            const SizedBox(height: GranaSpacing.md),
                            TocaEntrance(
                              delayMs: 230,
                              durationMs: 500,
                              slideY: 32,
                              child: walletCard,
                            ),
                            const SizedBox(height: GranaSpacing.lg),
                            TocaEntrance(
                              delayMs: 325,
                              durationMs: 500,
                              slideY: 30,
                              child: categoriesCard,
                            ),
                            const SizedBox(height: GranaSpacing.lg),
                            TocaEntrance(
                              delayMs: 410,
                              durationMs: 500,
                              slideY: 30,
                              child: recentSection,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }

        return TocaScrollFadeEdge(
          topHeight: 14,
          bottomHeight: 24,
          child: RefreshIndicator(
            onRefresh: () => _handleRefresh(context, state),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.md,
                GranaSpacing.lg,
                GranaSpacing.xxl,
              ),
              children: [
                TocaEntrance(
                  delayMs: 20,
                  durationMs: 440,
                  slideY: 20,
                  child: monthBar,
                ),
                if (localQuickStart != null) ...[
                  const SizedBox(height: GranaSpacing.lg),
                  TocaEntrance(
                    delayMs: 85,
                    durationMs: 480,
                    slideY: 28,
                    child: localQuickStart,
                  ),
                ],
                const SizedBox(height: GranaSpacing.lg),
                TocaEntrance(
                  delayMs: 100,
                  durationMs: 540,
                  slideY: 36,
                  beginScale: 0.94,
                  child: heroCard,
                ),
                if (bentoHubRow != null) ...[
                  const SizedBox(height: GranaSpacing.lg),
                  TocaEntrance(
                    delayMs: 205,
                    durationMs: 520,
                    slideY: 34,
                    beginScale: 0.945,
                    child: bentoHubRow,
                  ),
                ],
                const SizedBox(height: GranaSpacing.md),
                TocaEntrance(
                  delayMs: 300,
                  durationMs: 500,
                  slideY: 30,
                  child: quickActionsCard,
                ),
                if (firstUseTourBanner != null) ...[
                  const SizedBox(height: GranaSpacing.md),
                  firstUseTourBanner,
                ],
                if (firstStepsChecklist != null) ...[
                  const SizedBox(height: GranaSpacing.md),
                  TocaEntrance(
                    delayMs: 320,
                    durationMs: 360,
                    slideY: 0,
                    beginScale: 1.0,
                    child: firstStepsChecklist,
                  ),
                ],
                const SizedBox(height: GranaSpacing.md),
                TocaEntrance(
                  delayMs: 45,
                  durationMs: 420,
                  slideY: 22,
                  child: walletCard,
                ),
                const SizedBox(height: GranaSpacing.xl),
                TocaEntrance(
                  delayMs: 45,
                  durationMs: 420,
                  slideY: 22,
                  child: banksSection,
                ),
                const SizedBox(height: GranaSpacing.lg),
                TocaEntrance(
                  delayMs: 45,
                  durationMs: 420,
                  slideY: 22,
                  child: categoriesCard,
                ),
                const SizedBox(height: GranaSpacing.xl),
                TocaEntrance(
                  delayMs: 45,
                  durationMs: 420,
                  slideY: 22,
                  child: recentSection,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openBank(BuildContext context, String bankId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BankDetailScreen(initialBankId: bankId),
      ),
    );
  }
}

class _MonthSelectorBar extends StatelessWidget {
  const _MonthSelectorBar({
    required this.months,
    required this.selected,
    required this.onSelect,
  });

  final List<DateTime> months;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, m) in months.indexed) ...[
            if (i > 0) const SizedBox(width: GranaSpacing.sm),
            () {
              final isSelected =
                  m.year == selected.year && m.month == selected.month;
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  key: Key('home_month_${m.year}_${m.month}'),
                  onTap: () => onSelect(m),
                  borderRadius: BorderRadius.circular(GranaRadius.pill),
                  child: AnimatedContainer(
                    duration: GranaMotion.duration(context, GranaMotion.fast),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? null
                          : (isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.white),
                      gradient: isSelected
                          ? LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                tokens.accentPillStart,
                                tokens.accentPillEnd,
                              ],
                            )
                          : null,
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      border: Border.all(
                        color: isSelected
                            ? Colors.white.withValues(alpha: 0.22)
                            : (isDark
                                  ? Colors.white.withValues(alpha: 0.10)
                                  : Colors.black.withValues(alpha: 0.055)),
                        width: 0.85,
                      ),
                      boxShadow: isSelected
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
                    child: Text(
                      formatShortMonth(m),
                      style: TextStyle(
                        fontFamily: isSelected
                            ? tokens.brandFontFamily
                            : tokens.uiFontFamily,
                        fontSize: 13,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w600,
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
    );
  }
}

class _LocalDeviceQuickStartCard extends StatelessWidget {
  const _LocalDeviceQuickStartCard({
    required this.onAddAccount,
    required this.onAddEntry,
    required this.onImportStatement,
  });

  final VoidCallback onAddAccount;
  final VoidCallback onAddEntry;
  final VoidCallback onImportStatement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('local_mode_quickstart_card'),
      color: scheme.primaryContainer.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: tokens.mata),
                const SizedBox(width: GranaSpacing.sm),
                Expanded(
                  child: Text(
                    'Seu espaço local está pronto (dados cifrados neste aparelho)',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.xs),
            Text(
              'Adicione seus bancos ou cartões, lance gastos na hora ou '
              'importe extratos OFX/CSV sem precisar de servidor.',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                FilledButton.icon(
                  key: const Key('quickstart_add_account_button'),
                  onPressed: onAddAccount,
                  icon: const Icon(Icons.add_card_outlined, size: 18),
                  label: const Text('Adicionar banco/conta'),
                ),
                FilledButton.tonalIcon(
                  key: const Key('quickstart_add_entry_button'),
                  onPressed: onAddEntry,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: const Text('Lançar gasto'),
                ),
                OutlinedButton.icon(
                  key: const Key('quickstart_import_button'),
                  onPressed: onImportStatement,
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: const Text('Importar OFX / CSV'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentTransactionsSection extends StatelessWidget {
  const _RecentTransactionsSection({
    required this.data,
    required this.transactions,
    required this.hideValues,
    required this.onViewAll,
    required this.onTapTransaction,
  });

  final Dataset data;
  final List<EffectiveTransaction> transactions;
  final bool hideValues;
  final VoidCallback onViewAll;
  final ValueChanged<int> onTapTransaction;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MOVIMENTAÇÕES',
                    style: granaSectionEyebrowStyle(
                      scheme,
                      fontFamily: tokens.uiFontFamily,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Últimas transações',
                    style: textTheme.titleMedium?.copyWith(
                      fontFamily: tokens.brandFontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onViewAll,
              style: TextButton.styleFrom(
                backgroundColor: scheme.brightness == Brightness.dark
                    ? Colors.white.withValues(alpha: 0.065)
                    : Colors.white,
                foregroundColor: scheme.onSurface,
                shape: const StadiumBorder(),
                side: BorderSide(
                  color: scheme.brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.055),
                  width: 0.85,
                ),
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
              ),
              child: const Text(
                'Ver tudo',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: GranaSpacing.md),
        if (transactions.isEmpty)
          TocaLuxurySurface(
            padding: const EdgeInsets.all(GranaSpacing.xl),
            child: Center(
              child: Text(
                'Sem movimentações neste mês.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          )
        else
          Column(
            children: [
              for (final (i, tx) in transactions.indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                TocaLuxurySurface(
                  radius: GranaRadius.card,
                  child: TransactionRow(
                    tx: tx,
                    account: data.account(tx.accountId),
                    bank: data.bank(data.account(tx.accountId).bankId),
                    hideValues: hideValues,
                    onTap: () => onTapTransaction(tx.id),
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}
