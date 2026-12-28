import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/granapaca_api_client.dart';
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

enum _BillStatusFilter { all, open, closed }

/// Bank detail & switcher screen (RF-17) including Credit Cards & Bills (RF-20).
class BankDetailScreen extends StatefulWidget {
  const BankDetailScreen({super.key, this.initialBankId});

  final String? initialBankId;

  @override
  State<BankDetailScreen> createState() => _BankDetailScreenState();
}

class _BankDetailScreenState extends State<BankDetailScreen> {
  String? _selectedBankId;
  bool _isLoadingBills = false;
  int _billsRequestId = 0;
  String? _lastSessionContextKey;
  String? _lastCardSelectionKey;
  String? _billsFallbackMessage;
  final Map<String, List<CardBillSummaryDto>> _serverBillsByCardId = {};
  final Map<String, _BillStatusFilter> _billFilterByCardId = {};

  bool _isSelfHostedOnline(AppState state) =>
      state.isServerMode && state.isAuthenticated && !state.isOffline;

  String _sessionContextKey(AppState state) => _isSelfHostedOnline(state)
      ? '${state.serverUrl ?? ''}|${state.authTokens?.sessionId ?? ''}'
      : 'local';

  List<Account> _cardAccountsForBank(Dataset data, String? bankId) {
    final selectedBank = bankId == null
        ? null
        : data.banks.where((b) => b.id == bankId).firstOrNull;
    final effectiveBankId = selectedBank?.id;
    return data.accounts
        .where(
          (a) =>
              a.kind == AccountKind.creditCard &&
              (effectiveBankId == null || a.bankId == effectiveBankId),
        )
        .toList(growable: false);
  }

  String _cardSelectionKey(List<Account> cardAccounts) {
    final ids = cardAccounts.map((c) => c.id).toList()..sort();
    return ids.join(',');
  }

  @override
  void initState() {
    super.initState();
    _selectedBankId = widget.initialBankId;
  }

  void _syncBillsContext(AppState state, {bool scheduleFetch = true}) {
    final sessionKey = _sessionContextKey(state);
    final cardAccounts = _cardAccountsForBank(
      state.effectiveDataset,
      _selectedBankId,
    );
    final cardKey = _cardSelectionKey(cardAccounts);
    final sessionChanged = _lastSessionContextKey != sessionKey;
    final selectionChanged = _lastCardSelectionKey != cardKey;
    if (!sessionChanged && !selectionChanged) return;

    _lastSessionContextKey = sessionKey;
    _lastCardSelectionKey = cardKey;
    _billsRequestId++;
    _billsFallbackMessage = null;
    _isLoadingBills = false;

    if (sessionChanged) {
      _serverBillsByCardId.clear();
      _billFilterByCardId.clear();
    }

    if (!_isSelfHostedOnline(state) || cardAccounts.isEmpty) return;
    final missingCards = cardAccounts
        .where((c) => !_serverBillsByCardId.containsKey(c.id))
        .toList(growable: false);
    if (missingCards.isEmpty) return;

    if (scheduleFetch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _lastSessionContextKey == sessionKey &&
            _lastCardSelectionKey == cardKey) {
          _loadServerBills(
            state,
            cardAccounts,
            expectedSessionKey: sessionKey,
          );
        }
      });
    } else {
      _loadServerBills(
        state,
        cardAccounts,
        expectedSessionKey: sessionKey,
      );
    }
  }

  void _selectBank(String? bankId, AppState state) {
    if (_selectedBankId == bankId) return;
    setState(() {
      _selectedBankId = bankId;
      _billsFallbackMessage = null;
    });
    _syncBillsContext(state, scheduleFetch: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBillsContext(AppScope.of(context));
  }

  Future<void> _loadServerBills(
    AppState state,
    List<Account> cardAccounts, {
    required String expectedSessionKey,
  }) async {
    if (!_isSelfHostedOnline(state) ||
        _sessionContextKey(state) != expectedSessionKey ||
        cardAccounts.isEmpty) {
      return;
    }
    final requestId = ++_billsRequestId;
    setState(() {
      _isLoadingBills = true;
      _billsFallbackMessage = null;
    });
    bool isStale() =>
        !mounted ||
        requestId != _billsRequestId ||
        _lastSessionContextKey != expectedSessionKey ||
        !_isSelfHostedOnline(state) ||
        _sessionContextKey(state) != expectedSessionKey;

    var succeededCount = 0;
    String? firstError;
    try {
      for (final card in cardAccounts) {
        try {
          final response = await state.apiClient.fetchCardBills(card.id);
          if (isStale()) return;
          _serverBillsByCardId[card.id] = response.items;
          succeededCount++;
        } on ApiException catch (error) {
          if (isStale()) return;
          firstError ??= error.message;
        } catch (_) {
          if (isStale()) return;
          firstError ??= 'Não foi possível carregar as faturas no servidor.';
        }
      }
      if (isStale()) return;
      setState(() {
        if (firstError == null) {
          _billsFallbackMessage = null;
        } else if (succeededCount > 0) {
          _billsFallbackMessage =
              'Algumas faturas não puderam ser carregadas: $firstError';
        } else {
          _billsFallbackMessage = firstError;
        }
      });
    } finally {
      if (mounted && requestId == _billsRequestId) {
        setState(() => _isLoadingBills = false);
      }
    }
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

    final isSelfHostedOnline = _isSelfHostedOnline(state);
    final sessionContextKey = _sessionContextKey(state);
    final showBillsFallbackBanner =
        isSelfHostedOnline &&
        cardAccounts.isNotEmpty &&
        _billsFallbackMessage != null;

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
          if (isSelfHostedOnline && cardAccounts.isNotEmpty)
            IconButton(
              key: const Key('refresh_card_bills'),
              tooltip: 'Atualizar faturas do servidor',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: _isLoadingBills
                  ? null
                  : () => _loadServerBills(
                      state,
                      cardAccounts,
                      expectedSessionKey: sessionContextKey,
                    ),
              icon: const Icon(Icons.refresh_rounded),
            ),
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
          if (_isLoadingBills && isSelfHostedOnline)
            Semantics(
              label: 'Carregando faturas do cartão no servidor',
              child: const LinearProgressIndicator(
                key: Key('card_bills_loading'),
                minHeight: 2,
              ),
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
                                onTap: () => _selectBank(null, state),
                              ),
                              for (final b in banks) ...[
                                const SizedBox(width: GranaSpacing.sm),
                                buildBankPill(
                                  key: Key('bank_switch_${b.id}'),
                                  label: b.name,
                                  selected: effectiveBankId == b.id,
                                  onTap: () => _selectBank(b.id, state),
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
                      if (showBillsFallbackBanner) ...[
                        _CardBillsFallbackBanner(
                          message: _billsFallbackMessage!,
                          isRetrying: _isLoadingBills,
                          onRetry: _isLoadingBills
                              ? null
                              : () => _loadServerBills(
                                  state,
                                  cardAccounts,
                                  expectedSessionKey: sessionContextKey,
                                ),
                        ),
                        const SizedBox(height: GranaSpacing.md),
                      ],
                      for (final card in cardAccounts) ...[
                        () {
                          final apiBills = isSelfHostedOnline
                              ? _serverBillsByCardId[card.id]
                              : null;
                          final filter =
                              _billFilterByCardId[card.id] ??
                              _BillStatusFilter.all;
                          if (apiBills != null) {
                            return _ApiCreditCardSection(
                              card: card,
                              bills: apiBills,
                              filter: filter,
                              hideValues: state.hideValues,
                              onFilterChanged: (next) => setState(
                                () => _billFilterByCardId[card.id] = next,
                              ),
                              onTapBill: (bill) => _showServerCardBillSheet(
                                context,
                                card,
                                apiBills,
                                bill,
                              ),
                            );
                          }
                          return _CreditCardSection(
                            card: card,
                            bills: cardBills(
                              data,
                              card.id,
                              syncedCardBills: serverBills,
                            ),
                            hideValues: state.hideValues,
                            onTapBill: (bill) =>
                                _showCardBillSheet(context, card, bill),
                          );
                        }(),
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

  Future<void> _showServerCardBillSheet(
    BuildContext context,
    Account card,
    List<CardBillSummaryDto> bills,
    CardBillSummaryDto initialBill,
  ) {
    final initialIndex = bills.indexWhere((b) => b.id == initialBill.id);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ServerCardBillDetailSheet(
        card: card,
        bills: bills,
        initialIndex: initialIndex >= 0 ? initialIndex : 0,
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
                  color: sheetScheme.surface,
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

class _CardBillsFallbackBanner extends StatelessWidget {
  const _CardBillsFallbackBanner({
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
        key: const Key('card_bills_fallback_banner'),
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
                      '$message Exibindo resumo local das faturas.',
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
                  key: const Key('retry_card_bills'),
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

class _ApiCreditCardSection extends StatelessWidget {
  const _ApiCreditCardSection({
    required this.card,
    required this.bills,
    required this.filter,
    required this.hideValues,
    required this.onFilterChanged,
    required this.onTapBill,
  });

  final Account card;
  final List<CardBillSummaryDto> bills;
  final _BillStatusFilter filter;
  final bool hideValues;
  final ValueChanged<_BillStatusFilter> onFilterChanged;
  final ValueChanged<CardBillSummaryDto> onTapBill;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final filtered = switch (filter) {
      _BillStatusFilter.all => bills,
      _BillStatusFilter.open =>
        bills.where((b) => b.isOpen).toList(growable: false),
      _BillStatusFilter.closed =>
        bills.where((b) => !b.isOpen).toList(growable: false),
    };
    final openCount = bills.where((b) => b.isOpen).length;
    final closedCount = bills.length - openCount;

    return Card(
      key: Key('api_card_section_${card.id}'),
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
                      Wrap(
                        spacing: GranaSpacing.sm,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            card.name,
                            style: textTheme.titleSmall?.copyWith(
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
                              color: tokens.mata.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(
                                GranaRadius.pill,
                              ),
                            ),
                            child: Text(
                              'Sincronizado',
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? tokens.mata
                                    : Color.lerp(
                                        tokens.mata,
                                        scheme.onSurface,
                                        0.25,
                                      )!,
                              ),
                            ),
                          ),
                        ],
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
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  key: Key('bill_filter_all_${card.id}'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text('Todas (${bills.length})'),
                  selected: filter == _BillStatusFilter.all,
                  onSelected: (_) => onFilterChanged(_BillStatusFilter.all),
                ),
                ChoiceChip(
                  key: Key('bill_filter_open_${card.id}'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text('Abertas ($openCount)'),
                  selected: filter == _BillStatusFilter.open,
                  onSelected: (_) => onFilterChanged(_BillStatusFilter.open),
                ),
                ChoiceChip(
                  key: Key('bill_filter_closed_${card.id}'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text('Fechadas ($closedCount)'),
                  selected: filter == _BillStatusFilter.closed,
                  onSelected: (_) => onFilterChanged(_BillStatusFilter.closed),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            const Divider(height: 1),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: GranaSpacing.md),
                child: Text(
                  switch (filter) {
                    _BillStatusFilter.all =>
                      'Nenhuma fatura registrada para este cartão.',
                    _BillStatusFilter.open =>
                      'Nenhuma fatura aberta no momento.',
                    _BillStatusFilter.closed =>
                      'Nenhuma fatura fechada encontrada.',
                  },
                  style: TextStyle(
                    fontFamily: granaUiFontFamily,
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (final (i, bill) in filtered.indexed) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: Key('api_card_bill_${bill.id}'),
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: GranaSpacing.xs,
                  ),
                  title: Wrap(
                    spacing: GranaSpacing.sm,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        formatMonthYear(
                          DateTime(
                            bill.periodMonth.year,
                            bill.periodMonth.month,
                          ),
                        ),
                        style: const TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      _BillStatusBadge(isOpen: bill.isOpen),
                    ],
                  ),
                  subtitle: Text(
                    'Fecha em ${formatFullDate(bill.closingOn)} · '
                    'Vence em ${formatFullDate(bill.dueOn)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MoneyText(
                        cents: bill.totalCents,
                        hideValues: hideValues,
                        smallCents: true,
                        centsScale: 0.74,
                        centsOpacity: isDark ? 0.62 : 0.76,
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

class _BillStatusBadge extends StatelessWidget {
  const _BillStatusBadge({required this.isOpen});

  final bool isOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isOpen ? scheme.primaryContainer : scheme.surfaceContainerHighest;
    final fg = isOpen ? scheme.onPrimaryContainer : scheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GranaRadius.pill),
      ),
      child: Text(
        isOpen ? 'Aberta' : 'Fechada',
        style: TextStyle(
          fontFamily: granaUiFontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _ServerCardBillDetailSheet extends StatefulWidget {
  const _ServerCardBillDetailSheet({
    required this.card,
    required this.bills,
    required this.initialIndex,
  });

  final Account card;
  final List<CardBillSummaryDto> bills;
  final int initialIndex;

  @override
  State<_ServerCardBillDetailSheet> createState() =>
      _ServerCardBillDetailSheetState();
}

class _ServerCardBillDetailSheetState
    extends State<_ServerCardBillDetailSheet> {
  late int _currentIndex;
  bool _isLoading = false;
  int _detailRequestId = 0;
  String? _errorMessage;
  CardBillDetailResponse? _detail;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadDetail();
    });
  }

  CardBillSummaryDto get _currentSummary => widget.bills[_currentIndex];

  Future<void> _loadDetail() async {
    final state = AppScope.of(context);
    if (!state.isServerMode || !state.isAuthenticated || state.isOffline) {
      setState(() {
        _isLoading = false;
        _errorMessage =
            'Conecte-se ao seu servidor para consultar os lançamentos desta fatura.';
      });
      return;
    }
    final billId = _currentSummary.id;
    final requestId = ++_detailRequestId;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _detail = null;
    });
    try {
      final response = await state.apiClient.fetchCardBillDetail(billId);
      if (!mounted ||
          requestId != _detailRequestId ||
          !state.isServerMode ||
          !state.isAuthenticated ||
          state.isOffline) {
        return;
      }
      setState(() {
        _detail = response;
        _isLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted ||
          requestId != _detailRequestId ||
          !state.isServerMode ||
          !state.isAuthenticated ||
          state.isOffline) {
        return;
      }
      setState(() {
        _errorMessage = error.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted ||
          requestId != _detailRequestId ||
          !state.isServerMode ||
          !state.isAuthenticated ||
          state.isOffline) {
        return;
      }
      setState(() {
        _errorMessage = 'Não foi possível carregar os detalhes desta fatura.';
        _isLoading = false;
      });
    }
  }

  void _selectIndex(int index) {
    if (index < 0 || index >= widget.bills.length || index == _currentIndex) {
      return;
    }
    setState(() => _currentIndex = index);
    _loadDetail();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final tokens = GranaTokens.of(context);
    final sheetScheme = Theme.of(context).colorScheme;
    final isDarkSheet = sheetScheme.brightness == Brightness.dark;
    final textTheme = Theme.of(context).textTheme;
    final summary = _currentSummary;
    final detail = _detail;
    final totalCents = detail?.totalCents ?? summary.totalCents;
    final isOpen = detail?.isOpen ?? summary.isOpen;
    final period = detail?.periodMonth ?? summary.periodMonth;
    final closingOn = detail?.closingOn ?? summary.closingOn;
    final dueOn = detail?.dueOn ?? summary.dueOn;
    final canGoOlder = _currentIndex < widget.bills.length - 1;
    final canGoNewer = _currentIndex > 0;

    final navButtonForeground = isDarkSheet
        ? sheetScheme.onPrimaryContainer
        : (tokens.highContrast ? sheetScheme.primary : tokens.essencial);
    return FractionallySizedBox(
      heightFactor: 0.85,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                0,
                GranaSpacing.sm,
                GranaSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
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
                              'Fatura ${formatMonthYear(DateTime(period.year, period.month))}',
                              style: textTheme.titleLarge?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: GranaSpacing.sm,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${widget.card.name}'
                                  '${widget.card.lastFourDigits != null ? ' •••• ${widget.card.lastFourDigits}' : ''}',
                                  style: TextStyle(
                                    color: sheetScheme.onSurfaceVariant,
                                  ),
                                ),
                                _BillStatusBadge(isOpen: isOpen),
                              ],
                            ),
                            const SizedBox(height: 6),
                            MoneyText(
                              cents: totalCents,
                              hideValues: state.hideValues,
                              smallCents: true,
                              centsScale: 0.68,
                              centsOpacity: isDarkSheet ? 0.65 : 0.78,
                              style: tokens.valorGrande.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Fechamento: ${formatFullDate(closingOn)} · '
                              'Vencimento: ${formatFullDate(dueOn)}',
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
                  if (widget.bills.length > 1) ...[
                    const SizedBox(height: GranaSpacing.sm),
                    Wrap(
                      spacing: GranaSpacing.sm,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('bill_nav_older'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: navButtonForeground,
                          ),
                          onPressed: canGoOlder
                              ? () => _selectIndex(_currentIndex + 1)
                              : null,
                          icon: const Icon(
                            Icons.chevron_left_rounded,
                            size: 18,
                          ),
                          label: const Text('Fatura anterior'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('bill_nav_newer'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: navButtonForeground,
                          ),
                          onPressed: canGoNewer
                              ? () => _selectIndex(_currentIndex - 1)
                              : null,
                          iconAlignment: IconAlignment.end,
                          icon: const Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                          ),
                          label: const Text('Próxima fatura'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 1, color: sheetScheme.outlineVariant),
          Expanded(
            child: _isLoading
                ? Center(
                    child: Semantics(
                      label: 'Carregando lançamentos da fatura',
                      child: const CircularProgressIndicator(
                        key: Key('bill_detail_loading'),
                      ),
                    ),
                  )
                : _errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(GranaSpacing.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 28,
                            color: sheetScheme.error,
                          ),
                          const SizedBox(height: GranaSpacing.sm),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _errorMessage!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                color: sheetScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(height: GranaSpacing.md),
                          FilledButton.tonalIcon(
                            key: const Key('retry_bill_detail'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: _loadDetail,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  )
                : (detail == null || detail.purchases.isEmpty)
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(GranaSpacing.lg),
                      child: Text(
                        'Nenhuma compra lançada nesta fatura.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          color: sheetScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    itemCount: detail.purchases.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (itemContext, index) {
                      final p = detail.purchases[index];
                      final displayDate = p.purchaseOn ?? p.occurredOn;
                      final installmentText =
                          (p.installmentNumber != null &&
                              p.installmentTotal != null &&
                              p.installmentTotal! > 1)
                          ? 'Parcela ${p.installmentNumber}/${p.installmentTotal}'
                          : null;
                      return DecoratedBox(
                        key: Key('api_bill_purchase_${p.id}'),
                        decoration: BoxDecoration(
                          color: isDarkSheet
                              ? sheetScheme.surfaceContainerLow
                              : Colors.white,
                          borderRadius: BorderRadius.circular(GranaRadius.card),
                          border: Border.all(
                            color: sheetScheme.outlineVariant.withValues(
                              alpha: isDarkSheet ? 0.85 : 0.55,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(GranaSpacing.md),
                          child: () {
                            final amountWidget = MoneyText(
                              cents: p.amountCents,
                              hideValues: state.hideValues,
                              useUnicodeMinus: true,
                              smallCents: true,
                              centsScale: 0.74,
                              centsOpacity: isDarkSheet ? 0.62 : 0.76,
                              style: tokens.valorLinha.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            );
                            final infoColumn = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.description,
                                  style: const TextStyle(
                                    fontFamily: granaBrandFontFamily,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      formatFullDate(displayDate),
                                      style: TextStyle(
                                        fontFamily: granaUiFontFamily,
                                        fontSize: 12,
                                        color: sheetScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    if (installmentText != null)
                                      Text(
                                        installmentText,
                                        style: TextStyle(
                                          fontFamily: granaUiFontFamily,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: isDarkSheet || tokens.highContrast
                                              ? sheetScheme.primary
                                              : tokens.essencial,
                                        ),
                                      ),
                                    if (p.category != null)
                                      Text(
                                        p.category!.label,
                                        style: TextStyle(
                                          fontFamily: granaUiFontFamily,
                                          fontSize: 11.5,
                                          color: sheetScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    if (p.hasManualAdjustments)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.mata.withValues(
                                            alpha: 0.14,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                        ),
                                        child: Text(
                                          'Ajustado',
                                          style: TextStyle(
                                            fontFamily: granaUiFontFamily,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: isDarkSheet
                                                ? tokens.mata
                                                : Color.lerp(
                                                    tokens.mata,
                                                    sheetScheme.onSurface,
                                                    0.25,
                                                  )!,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            );
                            final isLargeText =
                                MediaQuery.textScalerOf(itemContext).scale(1) >=
                                1.5;
                            if (isLargeText) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  infoColumn,
                                  const SizedBox(height: GranaSpacing.xs),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: amountWidget,
                                  ),
                                ],
                              );
                            }
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: infoColumn),
                                const SizedBox(width: GranaSpacing.sm),
                                amountWidget,
                              ],
                            );
                          }(),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
