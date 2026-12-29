import 'package:material_ui/material_ui.dart';

import '../demo/demo_data.dart';
import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_motion.dart';
import 'receipts_export_screen.dart';

/// Opens the transaction detail & manual adjustment bottom sheet
/// (RF-22, RF-23, RF-24, RF-25, RF-26, RN-24).
Future<void> showTransactionDetailSheet(BuildContext context, int txId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.9,
      child: _TransactionDetailSheet(txId: txId),
    ),
  );
}

class _TransactionDetailSheet extends StatefulWidget {
  const _TransactionDetailSheet({required this.txId});

  final int txId;

  @override
  State<_TransactionDetailSheet> createState() =>
      _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends State<_TransactionDetailSheet> {
  late TextEditingController _descriptionController;
  late TextEditingController _amountController;
  late TextEditingController _reasonController;
  late TextEditingController _tagController;
  late DateTime _selectedDate;
  late String _selectedAccountId;
  late TxKind _kind;
  SpendingCategory? _category;
  Essentiality? _essentiality;
  late PaymentMethod _paymentMethod;
  late List<String> _tags;
  late bool _isAtypical;
  String? _manualErrorMessage;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _descriptionController = TextEditingController();
    _amountController = TextEditingController();
    _reasonController = TextEditingController();
    _tagController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = _syncFromState(AppScope.of(context));
    }
  }

  bool _syncFromState(AppState state) {
    final tx = state.effectiveTransactions
        .where((t) => t.id == widget.txId)
        .firstOrNull;
    if (tx == null) return false;
    _descriptionController.text = tx.description;
    _amountController.text = _centsToEditableBrl(tx.amountCents.abs());
    _selectedDate = tx.date;
    _selectedAccountId = tx.accountId;
    _kind = tx.kind;
    _category = tx.category;
    _essentiality = tx.essentiality;
    _paymentMethod = tx.paymentMethod;
    _tags = List<String>.from(tx.tags);
    _isAtypical = tx.isAtypical;
    _manualErrorMessage = null;
    return true;
  }

  static String _centsToEditableBrl(int cents) {
    final abs = cents.abs();
    return '${abs ~/ 100},${(abs % 100).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _amountController.dispose();
    _reasonController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  bool _hasPendingChanges(
    EffectiveTransaction tx, {
    required bool isManualEntry,
  }) {
    final descChanged =
        _descriptionController.text.trim().isNotEmpty &&
        _descriptionController.text.trim() != tx.description;
    final kindChanged = _kind != tx.kind;
    final isSpend = isSpendingKind(_kind);
    final catChanged = isSpend && _category != tx.category;
    final essChanged = isSpend && _essentiality != tx.essentiality;
    final pmChanged = _paymentMethod != tx.paymentMethod;
    final tagsChanged = encodeTags(_tags) != encodeTags(tx.tags);
    final atypicalChanged = _isAtypical != tx.isAtypical;
    final manualChanged =
        isManualEntry &&
        (_amountController.text.trim() !=
                _centsToEditableBrl(tx.amountCents.abs()) ||
            _selectedDate != tx.date ||
            _selectedAccountId != tx.accountId);
    return descChanged ||
        kindChanged ||
        catChanged ||
        essChanged ||
        pmChanged ||
        tagsChanged ||
        atypicalChanged ||
        manualChanged;
  }

  Future<void> _pickManualDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _saveManualTransaction(
    AppState state,
    EffectiveTransaction tx,
  ) async {
    final rawAmount = _amountController.text.trim();
    final parsedCents = parseBrlToCents(rawAmount);
    if (parsedCents == null || parsedCents <= 0) {
      setState(() {
        _manualErrorMessage =
            'Informe um valor válido maior que zero (ex.: 45,90).';
      });
      return;
    }

    final previous = state.manualTransactionSnapshot(tx.id);
    if (previous == null) return;

    final updated = await state.editManualTransaction(
      txId: tx.id,
      description: _descriptionController.text,
      amountCents: parsedCents.abs(),
      date: _selectedDate,
      accountId: _selectedAccountId,
      paymentMethod: _paymentMethod,
      kind: _kind,
      category: _category,
      essentiality: _essentiality,
      tags: _tags,
      isAtypical: _isAtypical,
    );
    if (updated == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Lançamento manual atualizado.'),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            state.restoreManualTransactionSnapshot(previous);
          },
        ),
      ),
    );
  }

  Future<void> _confirmAndDeleteManualTransaction(
    AppState state,
    EffectiveTransaction tx,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir lançamento manual?'),
        content: Text(
          'O lançamento "${tx.description}" será removido do seu extrato local. '
          'Você poderá desfazer logo em seguida.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('manual_tx_confirm_delete_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              minimumSize: const Size(
                GranaSpacing.alvoDeToque,
                GranaSpacing.alvoDeToque,
              ),
            ),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final snapshot = await state.deleteManualTransaction(tx.id);
    if (snapshot == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text('"${snapshot.transaction.description}" excluído.'),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            state.restoreManualTransactionSnapshot(snapshot);
          },
        ),
      ),
    );
  }

  Future<void> _confirmAndDeleteManualSeries(
    AppState state,
    EffectiveTransaction tx,
    int seriesCount,
  ) async {
    final remaining = seriesCount - 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir este e os próximos?'),
        content: Text(
          'O lançamento "${tx.description}" e mais $remaining próximo(s) da '
          'mesma série serão removidos do seu extrato local. Você poderá '
          'desfazer logo em seguida.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('manual_tx_confirm_delete_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              minimumSize: const Size(
                GranaSpacing.alvoDeToque,
                GranaSpacing.alvoDeToque,
              ),
            ),
            child: Text('Excluir $seriesCount lançamento(s)'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final snapshots = await state.deleteManualTransactionSeriesFrom(tx.id);
    if (snapshots.isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${snapshots.length} lançamento(s) da série excluído(s).',
        ),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            state.restoreManualTransactionSnapshots(snapshots);
          },
        ),
      ),
    );
  }

  void _addTagFromInput() {
    final parsed = decodeTags(_tagController.text);
    if (parsed.isEmpty) return;
    setState(() {
      _tags = decodeTags(encodeTags([..._tags, ...parsed]));
      _tagController.clear();
    });
  }

  Future<void> _saveCorrection(AppState state, EffectiveTransaction tx) async {
    if (!state.canEditTransactions) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
        );
      }
      return;
    }

    final descTrimmed = _descriptionController.text.trim();
    final descChanged =
        descTrimmed.isNotEmpty && descTrimmed != tx.description;
    final kindChanged = _kind != tx.kind;
    final isSpend = isSpendingKind(_kind);
    final catChanged = isSpend && _category != tx.category;
    final essChanged = isSpend && _essentiality != tx.essentiality;
    final pmChanged = _paymentMethod != tx.paymentMethod;
    final tagsChanged = encodeTags(_tags) != encodeTags(tx.tags);
    final atypicalChanged = _isAtypical != tx.isAtypical;

    final created = state.adjustTransaction(
      txId: tx.id,
      description: descTrimmed,
      changeDescription: descChanged,
      kind: _kind,
      changeKind: kindChanged,
      category: _category,
      changeCategory: catChanged,
      essentiality: _essentiality,
      changeEssentiality: essChanged,
      paymentMethod: _paymentMethod,
      changePaymentMethod: pmChanged,
      tags: _tags,
      changeTags: tagsChanged,
      isAtypical: _isAtypical,
      changeAtypical: atypicalChanged,
      reason: _reasonController.text,
    );
    if (created.isEmpty) return;

    _reasonController.clear();

    if ((catChanged || essChanged || kindChanged) && mounted) {
      final similarCount = state.similarTransactionsCount(
        tx.id,
        checkCategory: catChanged,
        checkEssentiality: essChanged,
        checkKind: kindChanged,
      );
      if (similarCount > 0) {
        final applyAll = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Aplicar às transações semelhantes?'),
            content: Text(
              'Encontramos $similarCount outra(s) transação(ões) de '
              '"${tx.original.description}". Deseja criar uma regra para '
              'aplicar essa classificação a elas também? Ajustes manuais '
              'já feitos não serão alterados.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Só esta'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Aplicar a todas'),
              ),
            ],
          ),
        );
        if (applyAll == true && mounted) {
          state.createUserRuleFromTransaction(
            txId: tx.id,
            category: catChanged ? _category : null,
            essentiality: essChanged ? _essentiality : null,
            kind: kindChanged ? _kind : null,
          );
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Regra criada e aplicada às transações semelhantes.',
              ),
            ),
          );
        }
      }
    }
  }

  Future<void> _openSplitEditor(
    BuildContext context,
    AppState state,
    EffectiveTransaction tx,
  ) {
    if (!state.canEditTransactions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppState.offlineEditBlockedMessage)),
      );
      return Future<void>.value();
    }
    return showDialog<void>(
      context: context,
      builder: (_) => _SplitEditorDialog(state: state, tx: tx),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final tx = state.effectiveTransactions
        .where((t) => t.id == widget.txId)
        .firstOrNull;
    if (tx == null) return const SizedBox.shrink();
    final isManualEntry = state.isManualTransaction(tx.id);
    final seriesAll = isManualEntry
        ? state.manualSeriesTransactions(tx.id)
        : const <EffectiveTransaction>[];
    final seriesFromHere = isManualEntry
        ? state.manualSeriesTransactions(tx.id, fromCurrentOnward: true)
        : const <EffectiveTransaction>[];
    final hasSeriesDeleteOptions = seriesFromHere.length > 1;
    final account = state.originalDataset.account(tx.accountId);
    final bank = state.originalDataset.bank(account.bankId);
    final historyEntries = state.adjustmentsFor(tx.id);
    final undone = state.undoneIds;
    final activeUndoableIds = latestActiveAdjustmentIdsFor(
      tx.id,
      state.adjustments,
    );
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final canSave = _hasPendingChanges(tx, isManualEntry: isManualEntry);
    final showSpendingFields = isSpendingKind(_kind);
    final availableAccounts = state.originalDataset.accounts;
    final resolvedDropdownAccountId =
        availableAccounts.any((a) => a.id == _selectedAccountId)
        ? _selectedAccountId
        : account.id;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GranaSpacing.lg,
            0,
            GranaSpacing.sm,
            GranaSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isDark
                            ? scheme.surfaceContainerHighest
                            : scheme.surfaceContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: TransactionClayIcon(
                          description: tx.description,
                          kind: tx.kind,
                          category: tx.category,
                          size: 34,
                        ),
                      ),
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: Color(bank.colorValue),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark ? scheme.surface : Colors.white,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    MoneyText(
                      cents: tx.amountCents,
                      hideValues: state.hideValues,
                      showPlusSign: tx.kind == TxKind.income,
                      useUnicodeMinus: true,
                      smallCents: true,
                      centsScale: 0.68,
                      centsOpacity: 0.52,
                      style: tokens.valorGrande.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w800,
                      ),
                      colorOverride: tokens.colorForTransactionAmount(
                        kind: tx.kind,
                        amountCents: tx.amountCents,
                        scheme: scheme,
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
          child: TocaScrollFadeEdge(
            topHeight: 14,
            bottomHeight: 18,
            color: scheme.surface,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.lg,
                GranaSpacing.lg,
                GranaSpacing.lg + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
              // Immutable bank data section
              Card(
                color: scheme.surfaceContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(GranaRadius.bento),
                  side: BorderSide(color: scheme.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(GranaSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isManualEntry
                            ? 'LANÇAMENTO MANUAL'
                            : 'REGISTRO ORIGINAL',
                        style: granaSectionEyebrowStyle(scheme),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            isManualEntry
                                ? Icons.edit_note_rounded
                                : Icons.lock_outline,
                            size: 17,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isManualEntry
                                  ? 'Dados do lançamento manual'
                                  : 'Dados originais do banco',
                              style: textTheme.titleSmall?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: GranaSpacing.md),
                      _InfoLine(
                        label: 'Descrição original',
                        value: tx.original.description,
                      ),
                      _InfoLine(
                        label: 'Data',
                        value: formatFullDate(tx.original.date),
                      ),
                      _InfoLine(
                        label: 'Conta',
                        value: '${account.name} · ${bank.name}',
                      ),
                      _InfoLine(
                        label: 'Meio de pagamento',
                        value: inferPaymentMethod(tx.original, account).label,
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: GranaSpacing.md,
                          runSpacing: 2,
                          children: [
                            Text(
                              isManualEntry
                                  ? 'Valor registrado'
                                  : 'Valor original',
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            MoneyText(
                              cents: tx.original.amountCents,
                              hideValues: state.hideValues,
                              style: tokens.valorLinha,
                            ),
                          ],
                        ),
                      ),
                      if (tx.installment != null &&
                          tx.installmentCount != null) ...[
                        const SizedBox(height: 6),
                        _InfoLine(
                          label: 'Parcela',
                          value:
                              'Parcela ${tx.installment} de ${tx.installmentCount}',
                        ),
                      ],
                      if (seriesAll.length > 1) ...[
                        const SizedBox(height: GranaSpacing.sm),
                        _InfoLine(
                          label: 'Série',
                          value: '${seriesAll.length} lançamento(s) vinculado(s)',
                        ),
                      ],
                      const SizedBox(height: GranaSpacing.sm),
                      Text(
                        isManualEntry
                            ? 'Lançamento criado neste aparelho. Você pode editar valor, data e conta ou excluir com opção de desfazer.'
                            : 'O registro original do banco é imutável e nunca é apagado.',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: GranaSpacing.lg),

              // Classification provenance
              if (isSpendingKind(tx.kind)) ...[
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(GranaRadius.bento),
                    side: BorderSide(color: scheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ORIGEM',
                          style: granaSectionEyebrowStyle(scheme),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Origem da classificação',
                          style: textTheme.titleSmall?.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        _ProvenanceLine(
                          field: 'Categoria',
                          source: tx.categorySource,
                          ruleExplanation: tx.categoryRuleExplanation,
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        _ProvenanceLine(
                          field: 'Essencialidade',
                          source: tx.essentialitySource,
                          ruleExplanation: tx.essentialityRuleExplanation,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: GranaSpacing.lg),
              ],

              // Manual correction form (RF-22, RF-23, RF-24)
              Text(
                isManualEntry ? 'EDIÇÃO' : 'AJUSTE MANUAL',
                style: granaSectionEyebrowStyle(scheme),
              ),
              const SizedBox(height: 2),
              Text(
                isManualEntry ? 'Editar lançamento' : 'Corrigir transação',
                style: textTheme.titleMedium?.copyWith(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!state.canEditTransactions) ...[
                const SizedBox(height: GranaSpacing.sm),
                Card(
                  key: const Key('tx_offline_edit_warning'),
                  color: tokens.milho.withValues(alpha: 0.25),
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    child: Row(
                      children: [
                        Icon(Icons.cloud_off_outlined, color: tokens.sobreMilho),
                        const SizedBox(width: GranaSpacing.sm),
                        Expanded(
                          child: Text(
                            AppState.offlineEditBlockedMessage,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.sobreMilho,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: GranaSpacing.md),
              TextField(
                key: const Key('tx_description_field'),
                controller: _descriptionController,
                decoration: InputDecoration(
                  labelText: isManualEntry
                      ? 'Descrição do lançamento'
                      : 'Descrição corrigida',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (isManualEntry) ...[
                const SizedBox(height: GranaSpacing.md),
                TextField(
                  key: const Key('manual_tx_amount_field'),
                  controller: _amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Valor (R\$)',
                    prefixText: 'R\$ ',
                    hintText: 'Ex.: 45,90',
                  ),
                  onChanged: (_) => setState(() {
                    if (_manualErrorMessage != null) {
                      _manualErrorMessage = null;
                    }
                  }),
                ),
                const SizedBox(height: GranaSpacing.md),
                Semantics(
                  button: true,
                  label:
                      'Alterar data do lançamento. Data atual: ${formatFullDate(_selectedDate)}.',
                  child: OutlinedButton.icon(
                    key: const Key('manual_tx_date_button'),
                    onPressed: _pickManualDate,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(
                        GranaSpacing.alvoDeToque,
                        GranaSpacing.alvoDeToque,
                      ),
                      alignment: Alignment.centerLeft,
                    ),
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(
                      'Data: ${formatFullDate(_selectedDate)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (availableAccounts.isNotEmpty) ...[
                  const SizedBox(height: GranaSpacing.md),
                  DropdownButtonFormField<String>(
                    key: const Key('manual_tx_account_dropdown'),
                    initialValue: resolvedDropdownAccountId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Conta'),
                    items: [
                      for (final acct in availableAccounts)
                        DropdownMenuItem<String>(
                          value: acct.id,
                          child: Text(
                            '${acct.name} · ${state.originalDataset.bank(acct.bankId).name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedAccountId = value);
                      }
                    },
                  ),
                ],
                if (_manualErrorMessage != null) ...[
                  const SizedBox(height: GranaSpacing.sm),
                  Semantics(
                    liveRegion: true,
                    container: true,
                    child: Container(
                      key: const Key('manual_tx_error_message'),
                      padding: const EdgeInsets.all(GranaSpacing.md),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(GranaRadius.field),
                        border: Border.all(color: scheme.error),
                      ),
                      child: Text(
                        _manualErrorMessage!,
                        style: TextStyle(
                          color: scheme.onErrorContainer,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: GranaSpacing.lg),

              Text(
                'Tipo de movimento',
                style: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              Wrap(
                spacing: GranaSpacing.sm,
                runSpacing: GranaSpacing.sm,
                children: [
                  for (final k in TxKind.values)
                    ChoiceChip(
                      label: Text(k.label),
                      selected: _kind == k,
                      onSelected: (_) {
                        setState(() {
                          _kind = k;
                          if (isSpendingKind(k)) {
                            _category ??= SpendingCategory.other;
                            _essentiality ??= Essentiality.important;
                          }
                        });
                      },
                    ),
                ],
              ),

              if (showSpendingFields) ...[
                const SizedBox(height: GranaSpacing.lg),
                Text(
                  'Categoria',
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
                        final selected = _category == c;
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: Key('cat_choice_${c.name}'),
                            onTap: () => setState(() => _category = c),
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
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
                  'Essencialidade (independente da categoria)',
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
                        final selected = _essentiality == e;
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: Key('ess_choice_${e.name}'),
                            onTap: () => setState(() => _essentiality = e),
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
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
              ],

              // Payment method (RF-22)
              const SizedBox(height: GranaSpacing.lg),
              Text(
                'Meio de pagamento',
                style: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              Wrap(
                spacing: GranaSpacing.sm,
                runSpacing: GranaSpacing.sm,
                children: [
                  for (final pm in PaymentMethod.values)
                    ChoiceChip(
                      key: Key('pm_choice_${pm.name}'),
                      avatar: Icon(iconForPaymentMethod(pm), size: 16),
                      label: Text(pm.label),
                      selected: _paymentMethod == pm,
                      onSelected: (_) => setState(() => _paymentMethod = pm),
                    ),
                ],
              ),

              // Atypical expense switch
              if (showSpendingFields) ...[
                const SizedBox(height: GranaSpacing.md),
                SwitchListTile(
                  key: const Key('tx_atypical_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Despesa atípica'),
                  subtitle: const Text(
                    'Exclui este gasto pontual do ritmo diário na projeção do mês.',
                  ),
                  value: _isAtypical,
                  onChanged: (val) => setState(() => _isAtypical = val),
                ),
              ],

              // Tags editor (RF-23)
              const SizedBox(height: GranaSpacing.md),
              Text(
                'Tags',
                style: textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              if (_tags.isNotEmpty) ...[
                Wrap(
                  spacing: GranaSpacing.sm,
                  runSpacing: GranaSpacing.xs,
                  children: [
                    for (final tag in _tags)
                      InputChip(
                        key: Key('tx_tag_chip_$tag'),
                        label: Text('#$tag'),
                        onDeleted: () => setState(() {
                          _tags = _tags
                              .where((t) => t != tag)
                              .toList(growable: false);
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: GranaSpacing.sm),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('tx_tag_input'),
                      controller: _tagController,
                      decoration: const InputDecoration(
                        labelText: 'Adicionar tag',
                        hintText: 'Ex.: viagem, reembolso',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addTagFromInput(),
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.sm),
                  OutlinedButton(
                    key: const Key('tx_tag_add_button'),
                    onPressed: _addTagFromInput,
                    child: const Text('Adicionar'),
                  ),
                ],
              ),

              if (isManualEntry) ...[
                const SizedBox(height: GranaSpacing.lg),
                FilledButton.icon(
                  key: const Key('manual_tx_save_button'),
                  onPressed: canSave
                      ? () => _saveManualTransaction(state, tx)
                      : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Salvar lançamento'),
                ),
                const SizedBox(height: GranaSpacing.sm),
                if (hasSeriesDeleteOptions) ...[
                  Semantics(
                    button: true,
                    label:
                        'Excluir só este lançamento ${tx.description}. Pede confirmação antes de remover.',
                    child: OutlinedButton.icon(
                      key: const Key('manual_tx_delete_single_button'),
                      onPressed: () =>
                          _confirmAndDeleteManualTransaction(state, tx),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          GranaSpacing.alvoDeToque,
                          GranaSpacing.alvoDeToque,
                        ),
                        foregroundColor: scheme.error,
                        side: BorderSide(color: scheme.error),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Excluir só este'),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  Semantics(
                    button: true,
                    label:
                        'Excluir este e os próximos ${seriesFromHere.length} lançamentos da série. Pede confirmação antes de remover.',
                    child: OutlinedButton.icon(
                      key: const Key('manual_tx_delete_series_button'),
                      onPressed: () => _confirmAndDeleteManualSeries(
                        state,
                        tx,
                        seriesFromHere.length,
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          GranaSpacing.alvoDeToque,
                          GranaSpacing.alvoDeToque,
                        ),
                        foregroundColor: scheme.error,
                        side: BorderSide(color: scheme.error),
                      ),
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: Text(
                        'Excluir este e os próximos (${seriesFromHere.length})',
                      ),
                    ),
                  ),
                ] else
                  Semantics(
                    button: true,
                    label:
                        'Excluir lançamento manual ${tx.description}. Pede confirmação antes de remover.',
                    child: OutlinedButton.icon(
                      key: const Key('manual_tx_delete_button'),
                      onPressed: () =>
                          _confirmAndDeleteManualTransaction(state, tx),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          GranaSpacing.alvoDeToque,
                          GranaSpacing.alvoDeToque,
                        ),
                        foregroundColor: scheme.error,
                        side: BorderSide(color: scheme.error),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Excluir lançamento'),
                    ),
                  ),
              ] else ...[
                const SizedBox(height: GranaSpacing.lg),
                TextField(
                  key: const Key('tx_reason_field'),
                  controller: _reasonController,
                  decoration: const InputDecoration(
                    labelText: 'Justificativa (opcional)',
                    hintText: 'Ex.: almoço ou compra dividida',
                  ),
                ),
                const SizedBox(height: GranaSpacing.lg),
                FilledButton.icon(
                  key: const Key('save_correction_button'),
                  onPressed: canSave ? () => _saveCorrection(state, tx) : null,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Salvar correção'),
                ),
              ],

              // Splits & NFC-e section (RN-24)
              if (showSpendingFields) ...[
                const SizedBox(height: GranaSpacing.xl),
                Card(
                  key: const Key('tx_splits_section'),
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Divisão em partes e nota fiscal',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.xs),
                        Text(
                          tx.splits.isEmpty
                              ? 'Divida uma compra mista em categorias diferentes '
                                    '(soma exata em centavos) ou anexe uma NFC-e.'
                              : '${tx.splits.length} parte(s) registrada(s) com '
                                    'soma exata de '
                                    '${state.hideValues ? r'R$ •••' : formatBrl(tx.amountCents.abs())}.',
                          semanticsLabel: tx.splits.isNotEmpty && state.hideValues
                              ? '${tx.splits.length} parte(s) registrada(s) com '
                                    'soma exata de valor oculto.'
                              : null,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (tx.splits.isNotEmpty) ...[
                          const SizedBox(height: GranaSpacing.sm),
                          for (final s in tx.splits)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${s.description} · '
                                      '${spendingCategoryLabel(s.category)}',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                  MoneyText(
                                    cents: s.amountCents,
                                    hideValues: state.hideValues,
                                    style: tokens.valorLinha.copyWith(
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        const SizedBox(height: GranaSpacing.md),
                        Wrap(
                          spacing: GranaSpacing.sm,
                          runSpacing: GranaSpacing.sm,
                          children: [
                            OutlinedButton.icon(
                              key: const Key('tx_edit_splits_button'),
                              onPressed: () =>
                                  _openSplitEditor(context, state, tx),
                              icon: const Icon(Icons.call_split_rounded),
                              label: Text(
                                tx.splits.isEmpty
                                    ? 'Dividir em partes'
                                    : 'Editar divisão',
                              ),
                            ),
                            OutlinedButton.icon(
                              key: const Key('tx_attach_nfce_button'),
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ReceiptsExportScreen(
                                      targetTransactionId: tx.id,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: const Text('Anexar nota / NFC-e'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: GranaSpacing.xl),
              // Adjustment history (RF-25)
              Text(
                'Histórico de ajustes',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              if (historyEntries.isEmpty)
                Text(
                  'Nenhum ajuste manual registrado nesta transação.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                for (final entry in historyEntries) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(GranaSpacing.md),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      entry.field.label,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (entry.isUndo)
                                      Text(
                                        '· Desfazer',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.tertiary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    else if (undone.contains(entry.id))
                                      Text(
                                        '· Desfeito',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${formatAdjustmentValue(entry.field, entry.oldValue)} '
                                  '→ ${formatAdjustmentValue(entry.field, entry.newValue)}',
                                ),
                                if (entry.reason != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Motivo: ${entry.reason}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 2),
                                Text(
                                  formatFullDate(entry.timestamp),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (activeUndoableIds.contains(entry.id))
                            OutlinedButton(
                              key: Key('undo_${entry.id}'),
                              onPressed: () {
                                if (!state.canEditTransactions) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        AppState.offlineEditBlockedMessage,
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                state.undoAdjustment(entry.id);
                                setState(() => _syncFromState(state));
                              },
                              child: const Text('Desfazer'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                ],
            ],
          ),
          ),
        ),
      ],
      ),
    );
  }
}

class _SplitDraftRow {
  _SplitDraftRow({
    required this.descriptionController,
    required this.amountController,
    required this.category,
    required this.essentiality,
  });

  final TextEditingController descriptionController;
  final TextEditingController amountController;
  SpendingCategory category;
  Essentiality essentiality;

  void dispose() {
    descriptionController.dispose();
    amountController.dispose();
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: GranaSpacing.md,
          runSpacing: 2,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProvenanceLine extends StatelessWidget {
  const _ProvenanceLine({
    required this.field,
    required this.source,
    this.ruleExplanation,
  });

  final String field;
  final ClassificationSource source;
  final String? ruleExplanation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          runSpacing: 2,
          children: [
            Text(
              '$field:',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            Text(
              source.label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        if (ruleExplanation != null) ...[
          const SizedBox(height: 2),
          Text(
            ruleExplanation!,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _SplitEditorDialog extends StatefulWidget {
  const _SplitEditorDialog({required this.state, required this.tx});

  final AppState state;
  final EffectiveTransaction tx;

  @override
  State<_SplitEditorDialog> createState() => _SplitEditorDialogState();
}

class _SplitEditorDialogState extends State<_SplitEditorDialog> {
  late final List<_SplitDraftRow> _rows;
  bool _revealAmounts = false;

  @override
  void initState() {
    super.initState();
    final tx = widget.tx;
    final totalAbs = tx.amountCents.abs();
    final initialSplits = tx.splits.isNotEmpty
        ? tx.splits
        : [
            TxSplit(
              id: 'draft-1',
              description: '${tx.description} (parte 1)',
              amountCents: totalAbs ~/ 2,
              category: tx.category ?? SpendingCategory.food,
              essentiality: tx.essentiality ?? Essentiality.essential,
            ),
            TxSplit(
              id: 'draft-2',
              description: '${tx.description} (parte 2)',
              amountCents: totalAbs - (totalAbs ~/ 2),
              category: SpendingCategory.other,
              essentiality: Essentiality.flexible,
            ),
          ];

    _rows = [
      for (final s in initialSplits)
        _SplitDraftRow(
          descriptionController: TextEditingController(text: s.description),
          amountController: TextEditingController(
            text:
                '${s.amountCents ~/ 100},${(s.amountCents % 100).toString().padLeft(2, '0')}',
          ),
          category: s.category ?? SpendingCategory.other,
          essentiality: s.essentiality ?? Essentiality.important,
        ),
    ];
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  List<TxSplit> _buildCurrentSplits() {
    final list = <TxSplit>[];
    for (var i = 0; i < _rows.length; i++) {
      final cents = parseBrlToCents(_rows[i].amountController.text) ?? 0;
      list.add(
        TxSplit(
          id: 'split-${widget.tx.id}-${i + 1}',
          description: _rows[i].descriptionController.text.trim().isEmpty
              ? 'Parte ${i + 1}'
              : _rows[i].descriptionController.text.trim(),
          amountCents: cents,
          category: _rows[i].category,
          essentiality: _rows[i].essentiality,
        ),
      );
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.tx;
    final state = widget.state;
    final totalAbs = tx.amountCents.abs();
    final currentSplits = _buildCurrentSplits();
    final remaining = splitRemainingCents(tx.amountCents, currentSplits);
    final isValid = validateSplitTotal(tx.amountCents, currentSplits);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    final hideAmounts = state.hideValues && !_revealAmounts;
    final remainingLabel = remaining == 0
        ? 'Soma exata fechada'
        : (remaining > 0
              ? 'Faltam ${hideAmounts ? r'R$ •••' : formatBrl(remaining)}'
              : 'Excede ${hideAmounts ? r'R$ •••' : formatBrl(remaining.abs())}');
    final remainingSemantics = remaining == 0 || !hideAmounts
        ? null
        : (remaining > 0 ? 'Faltam valor oculto' : 'Excede valor oculto');

    return AlertDialog(
      title: const Text('Dividir transação (RN-24)'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: GranaSpacing.sm,
                runSpacing: GranaSpacing.xs,
                children: [
                  Text(
                    'Total da transação: '
                    '${hideAmounts ? r'R$ •••' : formatBrl(totalAbs)}',
                    semanticsLabel: hideAmounts
                        ? 'Total da transação: valor oculto'
                        : null,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    remainingLabel,
                    key: const Key('splits_remaining_label'),
                    semanticsLabel: remainingSemantics,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: remaining == 0 ? tokens.mata : scheme.error,
                    ),
                  ),
                ],
              ),
              if (state.hideValues) ...[
                const SizedBox(height: GranaSpacing.xs),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('splits_toggle_reveal_amounts'),
                    onPressed: () =>
                        setState(() => _revealAmounts = !_revealAmounts),
                    icon: Icon(
                      _revealAmounts
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    label: Text(
                      _revealAmounts
                          ? 'Ocultar valores'
                          : 'Mostrar valores para editar',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: GranaSpacing.md),
              for (var i = 0; i < _rows.length; i++) ...[
                Card(
                  color: scheme.surfaceContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Parte ${i + 1}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_rows.length > 1)
                              IconButton(
                                tooltip: 'Remover parte',
                                onPressed: () {
                                  final removed = _rows.removeAt(i);
                                  removed.dispose();
                                  setState(() {});
                                },
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                ),
                              ),
                          ],
                        ),
                        TextField(
                          key: Key('split_desc_$i'),
                          controller: _rows[i].descriptionController,
                          decoration: const InputDecoration(
                            labelText: 'Descrição da parte',
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        TextField(
                          key: Key('split_amount_$i'),
                          controller: _rows[i].amountController,
                          obscureText: hideAmounts,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Valor (R\$)',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        DropdownButtonFormField<SpendingCategory>(
                          initialValue: _rows[i].category,
                          decoration: const InputDecoration(
                            labelText: 'Categoria',
                            isDense: true,
                          ),
                          items: [
                            for (final c in SpendingCategory.values)
                              DropdownMenuItem(value: c, child: Text(c.label)),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _rows[i].category = val);
                            }
                          },
                        ),
                        const SizedBox(height: GranaSpacing.sm),
                        DropdownButtonFormField<Essentiality>(
                          initialValue: _rows[i].essentiality,
                          decoration: const InputDecoration(
                            labelText: 'Essencialidade',
                            isDense: true,
                          ),
                          items: [
                            for (final e in Essentiality.values)
                              DropdownMenuItem(value: e, child: Text(e.label)),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setState(() => _rows[i].essentiality = val);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: GranaSpacing.sm),
              ],
              OutlinedButton.icon(
                key: const Key('splits_add_row_button'),
                onPressed: () {
                  final rem = remaining > 0 ? remaining : 0;
                  _rows.add(
                    _SplitDraftRow(
                      descriptionController: TextEditingController(
                        text: 'Parte ${_rows.length + 1}',
                      ),
                      amountController: TextEditingController(
                        text:
                            '${rem ~/ 100},${(rem % 100).toString().padLeft(2, '0')}',
                      ),
                      category: SpendingCategory.other,
                      essentiality: Essentiality.important,
                    ),
                  );
                  setState(() {});
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Adicionar parte'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (tx.splits.isNotEmpty)
          TextButton(
            key: const Key('splits_clear_button'),
            onPressed: () {
              state.replaceSplits(tx.id, const []);
              Navigator.of(context).pop();
            },
            child: const Text('Remover divisão'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('splits_save_button'),
          onPressed: isValid
              ? () {
                  state.replaceSplits(tx.id, currentSplits);
                  Navigator.of(context).pop();
                }
              : null,
          child: const Text('Salvar divisão'),
        ),
      ],
    );
  }
}
