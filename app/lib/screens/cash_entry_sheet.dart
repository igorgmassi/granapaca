import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../demo/demo_data.dart';
import '../finance/model.dart';
import '../finance/natural_entry_parser.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import 'local_account_sheet.dart';

/// Opens the quick manual entry sheet (physical cash in demo/server mode per
/// RF-44, or ANY payment method and local account in [AppMode.localDevice]).
Future<void> showCashEntrySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => const FractionallySizedBox(
      heightFactor: 0.88,
      child: CashEntrySheet(),
    ),
  );
}

class CashEntrySheet extends StatefulWidget {
  const CashEntrySheet({super.key});

  @override
  State<CashEntrySheet> createState() => _CashEntrySheetState();
}

enum _EntryScheduleMode { single, monthlyRecurring, installments }

class _ScheduledEntryItem {
  const _ScheduledEntryItem({
    required this.index,
    required this.date,
    required this.amountCents,
    required this.description,
    required this.tags,
  });

  final int index;
  final DateTime date;
  final int amountCents;
  final String description;
  final List<String> tags;
}

DateTime _addMonthsClamped(DateTime anchor, int monthsToAdd) {
  final totalMonths = (anchor.year * 12 + (anchor.month - 1)) + monthsToAdd;
  final year = totalMonths ~/ 12;
  final month = (totalMonths % 12) + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  final day = anchor.day > lastDay ? lastDay : anchor.day;
  return DateTime(year, month, day);
}

List<_ScheduledEntryItem> _buildSchedulePlan({
  required _EntryScheduleMode mode,
  required int monthlyCount,
  required int installmentCount,
  required DateTime baseDate,
  required int amountCents,
  required String description,
  required List<String> baseTags,
}) {
  switch (mode) {
    case _EntryScheduleMode.single:
      return [
        _ScheduledEntryItem(
          index: 1,
          date: baseDate,
          amountCents: amountCents,
          description: description,
          tags: baseTags,
        ),
      ];
    case _EntryScheduleMode.monthlyRecurring:
      final count = monthlyCount.clamp(2, 24);
      final tags = decodeTags(encodeTags([...baseTags, 'recorrente']));
      return [
        for (var i = 0; i < count; i++)
          _ScheduledEntryItem(
            index: i + 1,
            date: _addMonthsClamped(baseDate, i),
            amountCents: amountCents,
            description: description,
            tags: tags,
          ),
      ];
    case _EntryScheduleMode.installments:
      final count = installmentCount.clamp(2, 48);
      final basePart = amountCents ~/ count;
      final remainder = amountCents % count;
      final firstPart = basePart + remainder;
      final tags = decodeTags(
        encodeTags([...baseTags, 'parcelado', '${count}x']),
      );
      return [
        for (var i = 0; i < count; i++)
          _ScheduledEntryItem(
            index: i + 1,
            date: _addMonthsClamped(baseDate, i),
            amountCents: i == 0 ? firstPart : basePart,
            description: '$description (${i + 1}/$count)',
            tags: tags,
          ),
      ];
  }
}

class _PendingScheduleBatch {
  _PendingScheduleBatch({
    required this.signature,
    required this.batchKey,
    required this.plan,
  });

  final String signature;
  final String batchKey;
  final List<_ScheduledEntryItem> plan;
  final Set<int> savedIndices = <int>{};
  int pendingSyncCount = 0;

  int get savedCount => savedIndices.length;
  int get remainingCount => plan.length - savedIndices.length;
  bool get hasPartialProgress => savedIndices.isNotEmpty && remainingCount > 0;

  List<int> get savedOrderedIndices => [
    for (final item in plan)
      if (savedIndices.contains(item.index)) item.index,
  ];

  List<int> get pendingOrderedIndices => [
    for (final item in plan)
      if (!savedIndices.contains(item.index)) item.index,
  ];

  String clientMutationIdFor(int itemIndex) =>
      'cash-$batchKey-$itemIndex-of-${plan.length}';
}

String _formatScheduleIndices(List<int> indices) {
  if (indices.isEmpty) return '';
  if (indices.length == 1) return '${indices.first}';
  final ranges = <String>[];
  var start = indices.first;
  var prev = indices.first;
  for (var i = 1; i < indices.length; i++) {
    final current = indices[i];
    if (current == prev + 1) {
      prev = current;
      continue;
    }
    ranges.add(_formatRange(start, prev));
    start = current;
    prev = current;
  }
  ranges.add(_formatRange(start, prev));
  if (ranges.length == 1) return ranges.first;
  return '${ranges.sublist(0, ranges.length - 1).join(', ')} e ${ranges.last}';
}

String _formatRange(int start, int end) {
  if (start == end) return '$start';
  if (end == start + 1) return '$start, $end';
  return '$start a $end';
}

String _buildScheduleBatchKey({
  required DateTime baseDate,
  required _EntryScheduleMode mode,
  required int count,
  required int attemptSeq,
}) {
  final datePart =
      '${baseDate.year}${baseDate.month.toString().padLeft(2, '0')}${baseDate.day.toString().padLeft(2, '0')}';
  final modePart = switch (mode) {
    _EntryScheduleMode.single => 'one',
    _EntryScheduleMode.monthlyRecurring => 'rec',
    _EntryScheduleMode.installments => 'inst',
  };
  final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  return 's-$datePart-$modePart-$count-$stamp-$attemptSeq';
}

class _CashEntrySheetState extends State<CashEntrySheet> {
  static const List<int> _monthlyPresets = [3, 6, 12];
  static const List<int> _installmentPresets = [2, 3, 6, 10, 12];
  static const List<PaymentMethod> _localPaymentMethods = [
    PaymentMethod.cash,
    PaymentMethod.pix,
    PaymentMethod.debit,
    PaymentMethod.credit,
    PaymentMethod.boleto,
  ];

  static const List<({String phrase, String display})> _localPhraseExamples = [
    (phrase: 'mercado 85 pix', display: 'mercado 85 pix'),
    (phrase: 'farmacia 42 debito', display: 'farmacia 42 debito'),
    (phrase: '38 uber crédito 2x', display: '38 uber crédito 2x'),
    (phrase: '150 freela +', display: '150 freela +'),
  ];

  static const List<({String phrase, String display})> _cashPhraseExamples = [
    (phrase: '24,50 padaria dinheiro', display: r'R$ 24,50 · padaria'),
    (phrase: '42,50 feira dinheiro', display: r'R$ 42,50 · feira'),
    (phrase: '14,00 café na padaria', display: r'R$ 14,00 · café'),
  ];

  final TextEditingController _naturalPhraseController =
      TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _tagsController = TextEditingController();

  TxKind _kind = TxKind.expense;
  String? _selectedAccountId;
  PaymentMethod _paymentMethod = PaymentMethod.cash;
  SpendingCategory _category = SpendingCategory.food;
  Essentiality _essentiality = Essentiality.essential;
  DateTime? _selectedDate;
  _EntryScheduleMode _scheduleMode = _EntryScheduleMode.single;
  int _monthlyCount = 6;
  int _installmentCount = 3;
  String? _errorMessage;
  bool _saving = false;
  bool _initialized = false;
  bool _guideHasAmount = false;
  bool _guideHasDesc = false;
  List<String> _autoPhraseTags = const [];
  _PendingScheduleBatch? _pendingBatch;
  int _batchAttemptSeq = 0;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(_refreshPreviewOnManualEdit);
    _descriptionController.addListener(_refreshPreviewOnManualEdit);
    _tagsController.addListener(_refreshPreviewOnManualEdit);
  }

  void _refreshPreviewOnManualEdit() {
    if (!mounted) return;
    final parsedCents = parseBrlToCents(_amountController.text);
    final nextHasAmount = parsedCents != null && parsedCents > 0;
    final nextHasDesc = _descriptionController.text.trim().isNotEmpty;
    final guideChanged =
        nextHasAmount != _guideHasAmount || nextHasDesc != _guideHasDesc;
    if (_naturalPhraseController.text.trim().isNotEmpty ||
        _scheduleMode != _EntryScheduleMode.single ||
        guideChanged) {
      setState(() {
        _guideHasAmount = nextHasAmount;
        _guideHasDesc = nextHasDesc;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final state = AppScope.of(context);
      final accounts = state.originalDataset.accounts;
      if (accounts.isNotEmpty) {
        final first = accounts.first;
        _selectedAccountId = first.id;
        _paymentMethod = _defaultPaymentFor(first.kind);
      }
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _amountController.removeListener(_refreshPreviewOnManualEdit);
    _descriptionController.removeListener(_refreshPreviewOnManualEdit);
    _tagsController.removeListener(_refreshPreviewOnManualEdit);
    _naturalPhraseController.dispose();
    _amountController.dispose();
    _descriptionController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  static PaymentMethod _defaultPaymentFor(AccountKind kind) {
    switch (kind) {
      case AccountKind.cash:
        return PaymentMethod.cash;
      case AccountKind.creditCard:
        return PaymentMethod.credit;
      case AccountKind.checking:
      case AccountKind.savings:
        return PaymentMethod.pix;
    }
  }

  void _setControllerText(TextEditingController controller, String next) {
    if (controller.text == next) return;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _applyNaturalPhrase(String raw, AppState state) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      final remainingManualTags = decodeTags(_tagsController.text)
          .where(
            (t) => !_autoPhraseTags.any(
              (auto) => normalizeText(auto) == normalizeText(t),
            ),
          )
          .toList(growable: false);
      setState(() {
        _errorMessage = null;
        _autoPhraseTags = const [];
        _setControllerText(_tagsController, remainingManualTags.join(', '));
      });
      return;
    }

    final parsed = parseNaturalEntryPhrase(
      trimmed,
      rules: state.rules,
      recentTransactions: state.originalDataset.transactions,
    );

    final manualTags = decodeTags(_tagsController.text)
        .where(
          (t) => !_autoPhraseTags.any(
            (auto) => normalizeText(auto) == normalizeText(t),
          ),
        )
        .toList(growable: false);
    final mergedTags = decodeTags(
      encodeTags([...manualTags, ...parsed.tags]),
    );

    setState(() {
      _errorMessage = null;
      if (parsed.hasAmount) {
        _setControllerText(
          _amountController,
          formatCentsForInput(parsed.amountCents!),
        );
      }
      if (parsed.hasDescription) {
        _setControllerText(_descriptionController, parsed.description);
      }
      if (state.isLocalDeviceMode) {
        _kind = parsed.kind;
        if (parsed.paymentMethod != null) {
          _paymentMethod = parsed.paymentMethod!;
          final matchedAcct = suggestAccountForPaymentMethod(
            state.originalDataset.accounts,
            _paymentMethod,
            currentAccountId: _selectedAccountId,
          );
          if (matchedAcct != null) {
            _selectedAccountId = matchedAcct;
          }
        }
      }
      if (!state.isLocalDeviceMode || _kind == TxKind.expense) {
        if (parsed.category != null) {
          _category = parsed.category!;
        }
        if (parsed.essentiality != null) {
          _essentiality = parsed.essentiality!;
        }
      }
      _autoPhraseTags = parsed.tags;
      _setControllerText(_tagsController, mergedTags.join(', '));
    });
  }

  void _applyRecentSuggestion(
    RecentEntrySuggestion suggestion,
    AppState state,
  ) {
    final currentCents = parseBrlToCents(_amountController.text);
    setState(() {
      _errorMessage = null;
      _setControllerText(_descriptionController, suggestion.description);
      if (currentCents == null || currentCents <= 0) {
        _setControllerText(
          _amountController,
          formatCentsForInput(suggestion.lastAmountCents),
        );
      }
      if (state.isLocalDeviceMode) {
        _kind = suggestion.kind;
        _paymentMethod = suggestion.paymentMethod;
        final accounts = state.originalDataset.accounts;
        if (accounts.any((a) => a.id == suggestion.accountId)) {
          _selectedAccountId = suggestion.accountId;
        } else {
          final fallbackAcct = suggestAccountForPaymentMethod(
            accounts,
            suggestion.paymentMethod,
            currentAccountId: _selectedAccountId,
          );
          if (fallbackAcct != null) {
            _selectedAccountId = fallbackAcct;
          }
        }
      }
      if (suggestion.category != null) {
        _category = suggestion.category!;
      }
      if (suggestion.essentiality != null) {
        _essentiality = suggestion.essentiality!;
      }
      if (_tagsController.text.trim().isEmpty && suggestion.tags.isNotEmpty) {
        _setControllerText(_tagsController, suggestion.tags.join(', '));
      }
    });
  }

  String _buildBatchSignature({
    required bool isLocalMode,
    required DateTime date,
    required int amountCents,
    required String description,
    required List<String> tags,
    required String? targetAccountId,
  }) {
    return [
      isLocalMode ? 'local' : 'server',
      _scheduleMode.name,
      '$_monthlyCount',
      '$_installmentCount',
      formatTransactionDate(date),
      '$amountCents',
      description,
      encodeTags(tags),
      targetAccountId ?? '',
      _paymentMethod.name,
      _kind.name,
      _category.name,
      _essentiality.name,
    ].join('|');
  }

  Future<void> _submit(AppState state) async {
    if (_saving) return;

    final existingResume =
        (_pendingBatch?.hasPartialProgress ?? false) ? _pendingBatch : null;

    final _PendingScheduleBatch batch;
    final int cents;
    final String? targetAccountId;

    if (existingResume != null) {
      batch = existingResume;
      cents = parseBrlToCents(_amountController.text) ?? 0;
      if (state.isLocalDeviceMode) {
        final accounts = state.originalDataset.accounts;
        targetAccountId = accounts.any((a) => a.id == _selectedAccountId)
            ? _selectedAccountId!
            : (accounts.isNotEmpty
                  ? accounts.first.id
                  : AppState.cashAccountId);
      } else {
        targetAccountId = null;
      }
    } else {
      final parsedCents = parseBrlToCents(_amountController.text);
      if (parsedCents == null || parsedCents <= 0) {
        setState(() {
          _errorMessage = 'Informe um valor válido maior que zero (ex.: 25,50).';
        });
        return;
      }
      final description = _descriptionController.text.trim();
      if (description.isEmpty) {
        setState(() {
          _errorMessage = state.isLocalDeviceMode
              ? 'Informe uma descrição para o lançamento.'
              : 'Informe uma descrição para o gasto em dinheiro.';
        });
        return;
      }

      if (_scheduleMode == _EntryScheduleMode.installments &&
          parsedCents < _installmentCount) {
        setState(() {
          _errorMessage =
              'Para parcelar em ${_installmentCount}x, informe pelo menos '
              '${formatBrl(_installmentCount)} (mínimo R\$ 0,01 por parcela).';
        });
        return;
      }

      cents = parsedCents;
      final tags = decodeTags(_tagsController.text);
      final date = _selectedDate ?? state.originalDataset.today;
      if (state.isLocalDeviceMode) {
        final accounts = state.originalDataset.accounts;
        targetAccountId = accounts.any((a) => a.id == _selectedAccountId)
            ? _selectedAccountId!
            : (accounts.isNotEmpty
                  ? accounts.first.id
                  : AppState.cashAccountId);
      } else {
        targetAccountId = null;
      }
      final signature = _buildBatchSignature(
        isLocalMode: state.isLocalDeviceMode,
        date: date,
        amountCents: cents,
        description: description,
        tags: tags,
        targetAccountId: targetAccountId,
      );
      if (_pendingBatch != null && _pendingBatch!.signature == signature) {
        batch = _pendingBatch!;
      } else {
        final plan = _buildSchedulePlan(
          mode: _scheduleMode,
          monthlyCount: _monthlyCount,
          installmentCount: _installmentCount,
          baseDate: date,
          amountCents: cents,
          description: description,
          baseTags: tags,
        );
        batch = _PendingScheduleBatch(
          signature: signature,
          batchKey: _buildScheduleBatchKey(
            baseDate: date,
            mode: _scheduleMode,
            count: plan.length,
            attemptSeq: ++_batchAttemptSeq,
          ),
          plan: plan,
        );
        _pendingBatch = batch;
      }
    }

    setState(() {
      _errorMessage = null;
      _saving = true;
    });

    try {
      if (state.isLocalDeviceMode) {
        final seriesId = batch.plan.length > 1 ? batch.batchKey : null;
        for (final item in batch.plan) {
          if (batch.savedIndices.contains(item.index)) continue;
          await state.addManualTransaction(
            description: item.description,
            amountCents: item.amountCents,
            date: item.date,
            accountId: targetAccountId!,
            paymentMethod: _paymentMethod,
            kind: _kind,
            category: _kind == TxKind.expense ? _category : null,
            essentiality: _kind == TxKind.expense ? _essentiality : null,
            tags: item.tags,
            seriesId: seriesId,
          );
          batch.savedIndices.add(item.index);
        }
        _pendingBatch = null;
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        final displayAmount = state.hideValues ? r'R$ •••' : formatBrl(cents);
        final snackText = switch (_scheduleMode) {
          _EntryScheduleMode.single =>
            '${_kind == TxKind.income ? 'Receita' : 'Gasto'} de '
                '$displayAmount (${_paymentMethod.label}) salvo cifrado '
                'neste aparelho.',
          _EntryScheduleMode.monthlyRecurring =>
            '${batch.plan.length} lançamentos mensais de $displayAmount '
                '(${_paymentMethod.label}) salvos cifrados neste aparelho.',
          _EntryScheduleMode.installments =>
            '${_kind == TxKind.income ? 'Receita' : 'Gasto'} de '
                '$displayAmount parcelado em ${batch.plan.length}x '
                '(${_paymentMethod.label}) salvo cifrado neste aparelho.',
        };
        Navigator.of(context).pop();
        messenger.showSnackBar(SnackBar(content: Text(snackText)));
      } else {
        for (final item in batch.plan) {
          if (batch.savedIndices.contains(item.index)) continue;
          final created = await state.addCashTransaction(
            description: item.description,
            amountCents: item.amountCents,
            date: item.date,
            category: _category,
            essentiality: _essentiality,
            tags: item.tags,
            clientMutationId: batch.clientMutationIdFor(item.index),
          );
          batch.savedIndices.add(item.index);
          if (created.pendingSync) batch.pendingSyncCount++;
        }
        final pendingSyncCount = batch.pendingSyncCount;
        _pendingBatch = null;
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        final displayAmount = state.hideValues ? r'R$ •••' : formatBrl(cents);
        final snackText = switch (_scheduleMode) {
          _EntryScheduleMode.single =>
            pendingSyncCount > 0
                ? 'Gasto de $displayAmount salvo na fila offline e '
                      'será enviado ao servidor quando a conexão voltar.'
                : 'Gasto em dinheiro de $displayAmount registrado.',
          _EntryScheduleMode.monthlyRecurring =>
            pendingSyncCount > 0
                ? '${batch.plan.length} lançamentos mensais de $displayAmount salvos '
                      'na fila offline e serão enviados quando a conexão voltar.'
                : '${batch.plan.length} lançamentos mensais de $displayAmount '
                      'registrados.',
          _EntryScheduleMode.installments =>
            pendingSyncCount > 0
                ? 'Gasto de $displayAmount em ${batch.plan.length}x salvo na fila '
                      'offline e será enviado quando a conexão voltar.'
                : 'Gasto de $displayAmount parcelado em ${batch.plan.length}x '
                      'registrado.',
        };
        Navigator.of(context).pop();
        messenger.showSnackBar(SnackBar(content: Text(snackText)));
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
        });
      }
    } catch (error) {
      if (mounted) {
        final detail = error.toString().replaceFirst('Exception: ', '').trim();
        final message = detail.isEmpty
            ? 'Não foi possível salvar os lançamentos.'
            : detail;
        setState(() {
          _errorMessage = message;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _buildPartialFailureBanner({
    required BuildContext context,
    required _PendingScheduleBatch batch,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final savedText = _formatScheduleIndices(batch.savedOrderedIndices);
    final pendingText = _formatScheduleIndices(batch.pendingOrderedIndices);

    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const Key('cash_partial_failure_banner'),
        padding: const EdgeInsets.all(GranaSpacing.md),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(GranaRadius.field),
          border: Border.all(color: scheme.error),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 20,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: GranaSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${batch.savedCount} de ${batch.plan.length} lançamento(s) salvo(s)',
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Salvos: $savedText · Faltam: $pendingText',
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onErrorContainer,
                          fontFeatures: GranaTokens.tabularFeatures,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: GranaSpacing.xs),
              Text(
                _errorMessage!,
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12.5,
                  color: scheme.onErrorContainer,
                ),
              ),
            ],
            const SizedBox(height: GranaSpacing.xs),
            Text(
              'Os itens confirmados não serão reenviados. Os campos ficam bloqueados até retomar ou descartar.',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12,
                color: scheme.onErrorContainer.withValues(alpha: 0.9),
              ),
            ),
            const SizedBox(height: GranaSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('cash_discard_resume_button'),
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onErrorContainer,
                  minimumSize: const Size(
                    GranaSpacing.alvoDeToque,
                    GranaSpacing.alvoDeToque,
                  ),
                ),
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _pendingBatch = null;
                        _errorMessage = null;
                      }),
                icon: Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: scheme.onErrorContainer,
                ),
                label: const Text('Descartar retomada'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGuidedEntryBanner({
    required BuildContext context,
    required bool isLocalMode,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final parsedCents = parseBrlToCents(_amountController.text);
    final hasAmount = parsedCents != null && parsedCents > 0;
    final hasDesc = _descriptionController.text.trim().isNotEmpty;
    final step2Ready = hasAmount && hasDesc;
    final step2Label = isLocalMode ? 'Conta/categ.' : 'Categoria';
    final stepsSemanticLabel = isLocalMode
        ? 'Fluxo em até 3 toques: passo 1 valor, passo 2 categoria e conta, passo 3 salvar.'
        : 'Fluxo em até 3 toques: passo 1 valor, passo 2 categoria, passo 3 salvar.';

    Widget buildStepChip({
      required String number,
      required String label,
      required bool done,
      required bool active,
    }) {
      final bg = done
          ? tokens.mata.withValues(alpha: isDark ? 0.22 : 0.14)
          : (active
                ? scheme.primary.withValues(alpha: isDark ? 0.22 : 0.12)
                : (isDark
                      ? scheme.surfaceContainerHighest
                      : scheme.surfaceContainer));
      final fg = done
          ? tokens.mata
          : (active ? scheme.primary : scheme.onSurfaceVariant);

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          border: Border.all(
            color: done
                ? tokens.mata.withValues(alpha: 0.45)
                : (active
                      ? scheme.primary.withValues(alpha: 0.45)
                      : scheme.outlineVariant),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done ? Icons.check_circle_rounded : Icons.circle,
              size: done ? 13 : 7,
              color: fg,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '$number. $label',
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const Key('cash_guided_entry_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: scheme.primary.withValues(alpha: isDark ? 0.34 : 0.24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const ExcludeSemantics(
                child: PacocaClayArtwork(
                  pose: PacocaClayPose.chat,
                  size: 36,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GUIA DA PAÇOCA · ATÉ 3 TOQUES',
                      style: granaSectionEyebrowStyle(
                        scheme,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isLocalMode
                          ? 'Toque num exemplo ou digite abaixo: valor, categoria e conta na hora.'
                          : 'Toque num exemplo ou digite abaixo: valor e categoria na hora.',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        height: 1.3,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Semantics(
            container: true,
            label: stepsSemanticLabel,
            child: ExcludeSemantics(
              child: Wrap(
                key: const Key('cash_guided_steps_row'),
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  buildStepChip(
                    number: '1',
                    label: 'Valor',
                    done: hasAmount,
                    active: !hasAmount,
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  buildStepChip(
                    number: '2',
                    label: step2Label,
                    done: step2Ready,
                    active: hasAmount && !hasDesc,
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  buildStepChip(
                    number: '3',
                    label: 'Salvar',
                    done: false,
                    active: step2Ready,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard({
    required BuildContext context,
    required AppState state,
    required bool isLocalMode,
    required String? effectiveAccountId,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final currentCents = parseBrlToCents(_amountController.text);
    final currentDesc = _descriptionController.text.trim();
    final currentTags = decodeTags(_tagsController.text);
    final effectiveKind = isLocalMode ? _kind : TxKind.expense;
    final effectivePm = isLocalMode ? _paymentMethod : PaymentMethod.cash;
    final selectedAcct =
        isLocalMode &&
            effectiveAccountId != null &&
            state.originalDataset.accounts.any(
              (a) => a.id == effectiveAccountId,
            )
        ? state.originalDataset.account(effectiveAccountId)
        : null;
    final selectedAcctLabel = selectedAcct == null
        ? null
        : '${state.originalDataset.bank(selectedAcct.bankId).name} · ${selectedAcct.name}';

    final pillBg = isDark
        ? scheme.surfaceContainerHighest
        : scheme.surfaceContainer;

    Widget metaPill(String label, {Color? bg, Color? fg}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg ?? pillBg,
          borderRadius: BorderRadius.circular(GranaRadius.pill),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: fg ?? scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Container(
      key: const Key('cash_natural_phrase_preview'),
      margin: const EdgeInsets.only(top: GranaSpacing.sm),
      padding: const EdgeInsets.all(GranaSpacing.md),
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: scheme.primary.withValues(alpha: isDark ? 0.36 : 0.26),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 15,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'PRÉVIA SINCRONIZADA · EDITÁVEL ABAIXO',
                  style: granaSectionEyebrowStyle(
                    scheme,
                    color: scheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  currentDesc.isEmpty ? 'Informe a descrição' : currentDesc,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: granaBrandFontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: currentDesc.isEmpty
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: GranaSpacing.sm),
              if (currentCents != null && currentCents > 0)
                Flexible(
                  child: MoneyText(
                    cents: effectiveKind == TxKind.income
                        ? currentCents
                        : -currentCents,
                    hideValues: state.hideValues,
                    showPlusSign: effectiveKind == TxKind.income,
                    useUnicodeMinus: effectiveKind != TxKind.income,
                    smallCents: true,
                    centsScale: 0.74,
                    centsOpacity: 0.62,
                    colorOverride: effectiveKind == TxKind.income
                        ? tokens.mata
                        : tokens.outflow,
                    style: tokens.valorLinha.copyWith(
                      fontFamily: granaBrandFontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                )
              else
                Flexible(
                  child: Text(
                    'Valor pendente',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TxKindBadge(kind: effectiveKind),
              metaPill(effectivePm.label),
              if (selectedAcctLabel != null) metaPill(selectedAcctLabel),
              if (!isLocalMode || effectiveKind == TxKind.expense) ...[
                metaPill(_category.label),
                EssentialityBadge(essentiality: _essentiality),
              ],
              if (_scheduleMode == _EntryScheduleMode.monthlyRecurring)
                metaPill('Mensal · ${_monthlyCount}x'),
              if (_scheduleMode == _EntryScheduleMode.installments)
                metaPill('Parcelado · ${_installmentCount}x'),
              for (final tag in currentTags) metaPill('#$tag'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildScheduleSection({
    required BuildContext context,
    required AppState state,
    required DateTime activeDate,
    required Widget Function({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Widget? leading,
    })
    buildChoicePill,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final parsedCents = parseBrlToCents(_amountController.text);
    final hasValidAmount = parsedCents != null && parsedCents > 0;
    final isMonthly = _scheduleMode == _EntryScheduleMode.monthlyRecurring;
    final isInstallments = _scheduleMode == _EntryScheduleMode.installments;
    final activeCount = isMonthly ? _monthlyCount : _installmentCount;
    final minCount = 2;
    final maxCount = isMonthly ? 24 : 48;

    String displayMoney(int cents) =>
        state.hideValues ? r'R$ •••' : formatBrl(cents);

    final Widget? configCard;
    if (_scheduleMode == _EntryScheduleMode.single) {
      configCard = null;
    } else {
      final canDecrease = activeCount > minCount;
      final canIncrease = activeCount < maxCount;
      final presets = isMonthly ? _monthlyPresets : _installmentPresets;
      final basePart = hasValidAmount ? parsedCents ~/ activeCount : 0;
      final remainder = hasValidAmount ? parsedCents % activeCount : 0;
      final firstPart = basePart + remainder;
      final schedulePreviewItems = hasValidAmount
          ? _buildSchedulePlan(
              mode: _scheduleMode,
              monthlyCount: _monthlyCount,
              installmentCount: _installmentCount,
              baseDate: activeDate,
              amountCents: parsedCents,
              description: _descriptionController.text.trim().isEmpty
                  ? 'Lançamento'
                  : _descriptionController.text.trim(),
              baseTags: const [],
            )
          : const <_ScheduledEntryItem>[];
      final previewIndices = schedulePreviewItems.length <= 4
          ? [for (var i = 0; i < schedulePreviewItems.length; i++) i]
          : [0, 1, 2, schedulePreviewItems.length - 1];
      final hasClampedDay = activeDate.day >= 29;
      final installmentTooSmall = isInstallments && hasValidAmount && parsedCents < activeCount;

      configCard = Container(
        key: const Key('cash_schedule_config_card'),
        margin: const EdgeInsets.only(top: GranaSpacing.sm),
        padding: const EdgeInsets.all(GranaSpacing.md),
        decoration: BoxDecoration(
          color: isDark ? scheme.surfaceContainerLow : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.xs,
              children: [
                Text(
                  isMonthly ? 'Meses de repetição' : 'Número de parcelas',
                  style: textTheme.labelLarge?.copyWith(
                    fontFamily: granaBrandFontFamily,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const Key('cash_schedule_count_dec'),
                      tooltip: isMonthly
                          ? 'Diminuir meses'
                          : 'Diminuir parcelas',
                      constraints: const BoxConstraints(
                        minWidth: GranaSpacing.alvoDeToque,
                        minHeight: GranaSpacing.alvoDeToque,
                      ),
                      onPressed: canDecrease
                          ? () => setState(() {
                              _errorMessage = null;
                              if (isMonthly) {
                                _monthlyCount--;
                              } else {
                                _installmentCount--;
                              }
                            })
                          : null,
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        isMonthly ? '$activeCount meses' : '${activeCount}x',
                        key: const Key('cash_schedule_count_label'),
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                          fontFeatures: GranaTokens.tabularFeatures,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('cash_schedule_count_inc'),
                      tooltip: isMonthly
                          ? 'Aumentar meses'
                          : 'Aumentar parcelas',
                      constraints: const BoxConstraints(
                        minWidth: GranaSpacing.alvoDeToque,
                        minHeight: GranaSpacing.alvoDeToque,
                      ),
                      onPressed: canIncrease
                          ? () => setState(() {
                              _errorMessage = null;
                              if (isMonthly) {
                                _monthlyCount++;
                              } else {
                                _installmentCount++;
                              }
                            })
                          : null,
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                for (final preset in presets)
                  buildChoicePill(
                    key: Key(
                      isMonthly
                          ? 'cash_monthly_preset_$preset'
                          : 'cash_installment_preset_$preset',
                    ),
                    label: isMonthly ? '$preset meses' : '${preset}x',
                    selected: activeCount == preset,
                    onTap: () => setState(() {
                      _errorMessage = null;
                      if (isMonthly) {
                        _monthlyCount = preset;
                      } else {
                        _installmentCount = preset;
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            Container(
              key: const Key('cash_schedule_preview'),
              padding: const EdgeInsets.all(GranaSpacing.md),
              decoration: BoxDecoration(
                color: isDark
                    ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
                    : scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(GranaRadius.field),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: isDark ? 0.34 : 0.24),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isMonthly ? 'PRÉVIA DA RECORRÊNCIA' : 'PRÉVIA DAS PARCELAS',
                    style: granaSectionEyebrowStyle(
                      scheme,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (!hasValidAmount)
                    Text(
                      isMonthly
                          ? 'Informe um valor acima para visualizar as $activeCount '
                                'datas mensais e o total acumulado.'
                          : 'Informe um valor acima para calcular as '
                                '${activeCount}x e eventuais centavos residuais.',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  else if (installmentTooSmall)
                    Text(
                      'Para parcelar em ${activeCount}x, informe pelo menos '
                      '${formatBrl(activeCount)} (mínimo R\$ 0,01 por parcela).',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.error,
                      ),
                    )
                  else ...[
                    if (isMonthly) ...[
                      Text(
                        '$activeCount lançamentos de ${displayMoney(parsedCents)} · '
                        'total ${displayMoney(parsedCents * activeCount)}',
                        semanticsLabel:
                            maskedSemanticsLabel(
                              '$activeCount lançamentos de '
                              '${formatBrl(parsedCents)}, total '
                              '${formatBrl(parsedCents * activeCount)}',
                              state.hideValues,
                            ) ??
                            '$activeCount lançamentos de '
                                '${formatBrl(parsedCents)}, total '
                                '${formatBrl(parsedCents * activeCount)}',
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Período: ${formatFullDate(schedulePreviewItems.first.date)} '
                        'até ${formatFullDate(schedulePreviewItems.last.date)}',
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ] else ...[
                      Text(
                        remainder > 0
                            ? '1ª parcela de ${displayMoney(firstPart)} e '
                                  '${activeCount - 1} '
                                  '${activeCount - 1 == 1 ? 'parcela' : 'parcelas'} de '
                                  '${displayMoney(basePart)}'
                            : '$activeCount parcelas iguais de '
                                  '${displayMoney(basePart)}',
                        semanticsLabel:
                            maskedSemanticsLabel(
                              remainder > 0
                                  ? '1ª parcela de ${formatBrl(firstPart)} e '
                                        '${activeCount - 1} '
                                        '${activeCount - 1 == 1 ? 'parcela' : 'parcelas'} de '
                                        '${formatBrl(basePart)}'
                                  : '$activeCount parcelas iguais de '
                                        '${formatBrl(basePart)}',
                              state.hideValues,
                            ) ??
                            (remainder > 0
                                ? '1ª parcela de ${formatBrl(firstPart)} e '
                                      '${activeCount - 1} '
                                      '${activeCount - 1 == 1 ? 'parcela' : 'parcelas'} de '
                                      '${formatBrl(basePart)}'
                                : '$activeCount parcelas iguais de '
                                      '${formatBrl(basePart)}'),
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Total exato: ${displayMoney(parsedCents)} (${activeCount}x)',
                        semanticsLabel:
                            maskedSemanticsLabel(
                              'Total exato: ${formatBrl(parsedCents)} em '
                              '$activeCount parcelas',
                              state.hideValues,
                            ) ??
                            'Total exato: ${formatBrl(parsedCents)} em '
                                '$activeCount parcelas',
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (remainder > 0) ...[
                        const SizedBox(height: GranaSpacing.xs),
                        Container(
                          key: const Key('cash_schedule_residual_notice'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.milho.withValues(
                              alpha: isDark ? 0.16 : 0.24,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: isDark
                                ? Border.all(
                                    color: tokens.milho.withValues(alpha: 0.45),
                                  )
                                : (tokens.highContrast
                                      ? Border.all(color: tokens.sobreMilho)
                                      : null),
                          ),
                          child: Text(
                            'Centavos residuais: ${displayMoney(remainder)} '
                            'somados na 1ª parcela para fechar o total exato.',
                            semanticsLabel:
                                maskedSemanticsLabel(
                                  'Centavos residuais: ${formatBrl(remainder)} '
                                  'somados na primeira parcela para fechar o '
                                  'total exato.',
                                  state.hideValues,
                                ) ??
                                'Centavos residuais: ${formatBrl(remainder)} '
                                    'somados na primeira parcela para fechar o '
                                    'total exato.',
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isDark ? tokens.milho : tokens.sobreMilho,
                            ),
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: GranaSpacing.sm),
                    for (final (pos, idx) in previewIndices.indexed) ...[
                      if (schedulePreviewItems.length > 4 &&
                          pos == previewIndices.length - 1)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '… mais ${schedulePreviewItems.length - 4} mês(es)',
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${schedulePreviewItems[idx].index}/$activeCount · '
                                '${formatFullDate(schedulePreviewItems[idx].date)}',
                                style: TextStyle(
                                  fontFamily: granaUiFontFamily,
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                  fontFeatures: GranaTokens.tabularFeatures,
                                ),
                              ),
                            ),
                            const SizedBox(width: GranaSpacing.sm),
                            Flexible(
                              child: MoneyText(
                                cents: schedulePreviewItems[idx].amountCents,
                                hideValues: state.hideValues,
                                style: tokens.valorLinha.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (hasClampedDay) ...[
                      const SizedBox(height: GranaSpacing.xs),
                      Text(
                        'Meses mais curtos ajustam automaticamente para o último dia do mês.',
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const Key('cash_schedule_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Frequência',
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
              buildChoicePill(
                key: const Key('cash_schedule_single'),
                label: 'Único',
                selected: _scheduleMode == _EntryScheduleMode.single,
                onTap: () => setState(() {
                  _errorMessage = null;
                  _scheduleMode = _EntryScheduleMode.single;
                }),
              ),
              buildChoicePill(
                key: const Key('cash_schedule_monthly'),
                label: 'Repetir mensalmente',
                selected:
                    _scheduleMode == _EntryScheduleMode.monthlyRecurring,
                onTap: () => setState(() {
                  _errorMessage = null;
                  _scheduleMode = _EntryScheduleMode.monthlyRecurring;
                }),
              ),
              buildChoicePill(
                key: const Key('cash_schedule_installments'),
                label: 'Parcelar em Nx',
                selected: _scheduleMode == _EntryScheduleMode.installments,
                onTap: () => setState(() {
                  _errorMessage = null;
                  _scheduleMode = _EntryScheduleMode.installments;
                }),
              ),
            ],
          ),
          ?configCard,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final activeDate = _selectedDate ?? state.originalDataset.today;
    final isOfflineServer = state.isServerMode && state.isOffline;
    final isLocalMode = state.isLocalDeviceMode;
    final accounts = state.originalDataset.accounts;
    final effectiveAccountId = accounts.any((a) => a.id == _selectedAccountId)
        ? _selectedAccountId
        : (accounts.isNotEmpty ? accounts.first.id : null);

    final recentSuggestions = buildRecentEntrySuggestions(
      state.originalDataset,
      effectiveTransactions: state.effectiveTransactions,
      includeIncome: isLocalMode,
      maxSuggestions: 5,
    );
    final phraseExamples = isLocalMode
        ? _localPhraseExamples
        : _cashPhraseExamples;
    final hasNaturalPhrase = _naturalPhraseController.text.trim().isNotEmpty;
    final hasPendingResume = _pendingBatch?.hasPartialProgress ?? false;

    Widget buildChoicePill({
      required Key key,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Widget? leading,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(GranaRadius.pill),
            child: AnimatedContainer(
              duration: GranaMotion.duration(context, GranaMotion.fast),
              constraints: const BoxConstraints(
                minWidth: GranaSpacing.alvoDeToque,
                minHeight: GranaSpacing.alvoDeToque,
              ),
              padding: EdgeInsets.fromLTRB(
                leading != null ? 10 : 14,
                10,
                14,
                10,
              ),
              decoration: granaFlamePillDecoration(context, selected: selected),
              child: Center(
                widthFactor: 1.0,
                heightFactor: 1.0,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (leading != null) ...[
                      leading,
                      const SizedBox(width: 7),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontFamily: selected
                              ? granaBrandFontFamily
                              : granaUiFontFamily,
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: selected ? Colors.white : scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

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
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: isLocalMode && _kind == TxKind.income
                      ? tokens.mata.withValues(alpha: 0.16)
                      : (isDark
                            ? scheme.surfaceContainerHighest
                            : scheme.surfaceContainer),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: isLocalMode && _kind == TxKind.income
                      ? TocaIcon(
                          TocaIconKind.arrowDown,
                          size: 20,
                          color: tokens.mata,
                        )
                      : CategoryClayIcon(
                          category: _category,
                          size: 32,
                          fallbackIconSize: 20,
                          fallbackColor: scheme.primary,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NOVO REGISTRO',
                      style: granaSectionEyebrowStyle(scheme),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isLocalMode
                          ? 'Lançar movimentação'
                          : 'Lançar gasto em dinheiro',
                      style: textTheme.titleMedium?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      isLocalMode
                          ? 'Frase rápida, 1 toque em recentes ou ajuste manual'
                          : 'Dinheiro físico · Carteira local',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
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
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.md,
                GranaSpacing.lg,
                GranaSpacing.lg + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isOfflineServer) ...[
                    Card(
                      key: const Key('cash_offline_outbox_notice'),
                      color: tokens.milho.withValues(alpha: 0.25),
                      child: Padding(
                        padding: const EdgeInsets.all(GranaSpacing.md),
                        child: Row(
                          children: [
                            Icon(
                              Icons.cloud_upload_outlined,
                              color: tokens.sobreMilho,
                            ),
                            const SizedBox(width: GranaSpacing.sm),
                            Expanded(
                              child: Text(
                                'Você está sem conexão. Este lançamento em dinheiro '
                                'será salvo localmente na fila de envio e '
                                'sincronizado automaticamente ao reconectar.',
                                style: TextStyle(
                                  fontFamily: granaUiFontFamily,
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
                    const SizedBox(height: GranaSpacing.sm),
                  ],

                  _buildGuidedEntryBanner(
                    context: context,
                    isLocalMode: isLocalMode,
                  ),
                  const SizedBox(height: GranaSpacing.lg + 4),

                  IgnorePointer(
                    ignoring: hasPendingResume,
                    child: ExcludeFocus(
                      excluding: hasPendingResume,
                      child: Opacity(
                        opacity: hasPendingResume ? 0.65 : 1.0,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              key: const Key('cash_natural_phrase_field'),
                    controller: _naturalPhraseController,
                    textInputAction: TextInputAction.done,
                    onChanged: (val) => _applyNaturalPhrase(val, state),
                    onSubmitted: (_) {
                      if (!_saving) _submit(state);
                    },
                    decoration: InputDecoration(
                      labelText: 'Frase rápida offline (opcional)',
                      hintText: isLocalMode
                          ? 'Ex.: mercado 85 pix · farmacia 42 debito'
                          : 'Ex.: 24,50 padaria · 42,50 feira',
                      prefixIcon: Icon(
                        Icons.bolt_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      suffixIcon: hasNaturalPhrase
                          ? IconButton(
                              key: const Key('cash_natural_phrase_clear'),
                              tooltip: 'Limpar frase rápida',
                              constraints: const BoxConstraints(
                                minWidth: GranaSpacing.alvoDeToque,
                                minHeight: GranaSpacing.alvoDeToque,
                              ),
                              onPressed: () {
                                _naturalPhraseController.clear();
                                _applyNaturalPhrase('', state);
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  Container(
                    key: const Key('cash_pacoca_examples_section'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EXEMPLOS DA PAÇOCA · TOQUE PARA USAR',
                          style: granaSectionEyebrowStyle(scheme),
                        ),
                        const SizedBox(height: 6),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final (idx, ex) in phraseExamples.indexed) ...[
                                if (idx > 0) const SizedBox(width: 8),
                                () {
                                  final maskedLabel = maskCurrencyText(
                                    ex.display,
                                    state.hideValues,
                                  );
                                  final semLabel =
                                      maskedSemanticsLabel(
                                        'Exemplo ${ex.display}',
                                        state.hideValues,
                                      ) ??
                                      'Exemplo da Paçoca: ${ex.display}. Toque para preencher.';
                                  return Semantics(
                                    button: true,
                                    label: semLabel,
                                    excludeSemantics: true,
                                    child: Material(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.05)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
                                      child: InkWell(
                                        key: Key('cash_phrase_example_$idx'),
                                        borderRadius: BorderRadius.circular(
                                          GranaRadius.pill,
                                        ),
                                        onTap: () {
                                          _setControllerText(
                                            _naturalPhraseController,
                                            ex.phrase,
                                          );
                                          _applyNaturalPhrase(ex.phrase, state);
                                        },
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            minWidth: GranaSpacing.alvoDeToque,
                                            minHeight: GranaSpacing.alvoDeToque,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              GranaRadius.pill,
                                            ),
                                            border: Border.all(
                                              color: isDark
                                                  ? Colors.white.withValues(
                                                      alpha: 0.12,
                                                    )
                                                  : Colors.black.withValues(
                                                      alpha: 0.09,
                                                    ),
                                            ),
                                          ),
                                          child: Center(
                                            widthFactor: 1.0,
                                            heightFactor: 1.0,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.auto_awesome_rounded,
                                                  size: 14,
                                                  color: scheme.primary,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  maskedLabel,
                                                  style: TextStyle(
                                                    fontFamily:
                                                        granaUiFontFamily,
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: scheme.onSurface,
                                                  ),
                                                ),
                                              ],
                                            ),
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
                      ],
                    ),
                  ),
                  if (hasNaturalPhrase)
                    _buildPreviewCard(
                      context: context,
                      state: state,
                      isLocalMode: isLocalMode,
                      effectiveAccountId: effectiveAccountId,
                    ),

                  // 2. 1-Tap Recent Suggestions strip (<= 3 taps total flow)
                  if (recentSuggestions.isNotEmpty) ...[
                    const SizedBox(height: GranaSpacing.md),
                    Container(
                      key: const Key('cash_recent_suggestions'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SUGESTÕES RECENTES · 1 TOQUE',
                            style: granaSectionEyebrowStyle(scheme),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final (idx, item)
                                  in recentSuggestions.indexed)
                                () {
                                  final rawAmountText = formatBrl(
                                    item.lastAmountCents,
                                  );
                                  final visibleAmount = state.hideValues
                                      ? r'R$ •••'
                                      : rawAmountText;
                                  final fullLabel =
                                      '${item.description} · $rawAmountText';
                                  final semLabel =
                                      maskedSemanticsLabel(
                                        'Sugestão recente $fullLabel',
                                        state.hideValues,
                                      ) ??
                                      'Sugestão recente $fullLabel';
                                  return Semantics(
                                    button: true,
                                    label: semLabel,
                                    excludeSemantics: true,
                                    child: Material(
                                      color: isDark
                                          ? scheme.surfaceContainerLow
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
                                      child: InkWell(
                                        key: Key(
                                          'cash_recent_suggestion_$idx',
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          GranaRadius.pill,
                                        ),
                                        onTap: () => _applyRecentSuggestion(
                                          item,
                                          state,
                                        ),
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            minWidth: GranaSpacing.alvoDeToque,
                                            minHeight: GranaSpacing.alvoDeToque,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              GranaRadius.pill,
                                            ),
                                            border: Border.fromBorderSide(
                                              granaLuxuryBorderSide(scheme),
                                            ),
                                          ),
                                          child: Center(
                                            widthFactor: 1.0,
                                            heightFactor: 1.0,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.history_rounded,
                                                  size: 14,
                                                  color: scheme.primary,
                                                ),
                                                const SizedBox(width: 5),
                                                Flexible(
                                                  child: Text(
                                                    item.description,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontFamily:
                                                          granaBrandFontFamily,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: scheme.onSurface,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 5),
                                                Text(
                                                  visibleAmount,
                                                  style: TextStyle(
                                                    fontFamily:
                                                        granaUiFontFamily,
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                    fontFeatures: GranaTokens
                                                        .tabularFeatures,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }(),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: GranaSpacing.md),
                  if (isLocalMode) ...[
                    Wrap(
                      spacing: GranaSpacing.sm,
                      runSpacing: GranaSpacing.sm,
                      children: [
                        buildChoicePill(
                          key: const Key('entry_kind_expense'),
                          label: 'Gasto',
                          selected: _kind == TxKind.expense,
                          onTap: () => setState(() => _kind = TxKind.expense),
                        ),
                        buildChoicePill(
                          key: const Key('entry_kind_income'),
                          label: 'Receita',
                          selected: _kind == TxKind.income,
                          onTap: () => setState(() => _kind = TxKind.income),
                        ),
                      ],
                    ),
                    const SizedBox(height: GranaSpacing.md),
                  ],
                  TextField(
                    key: const Key('cash_amount_field'),
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Valor (R\$)',
                      prefixText: 'R\$ ',
                      hintText: 'Ex.: 32,50',
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  TextField(
                    key: const Key('cash_description_field'),
                    controller: _descriptionController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Descrição',
                      hintText: isLocalMode
                          ? 'Ex.: Mercado, Pix ou salário'
                          : 'Ex.: Feira ou café na padaria',
                    ),
                  ),
                  if (isLocalMode) ...[
                    const SizedBox(height: GranaSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: KeyedSubtree(
                            key: ValueKey<String?>(effectiveAccountId),
                            child: DropdownButtonFormField<String>(
                              key: const Key('entry_account_dropdown'),
                              initialValue: effectiveAccountId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Conta ou carteira',
                              ),
                              items: [
                                for (final acct in accounts)
                                  DropdownMenuItem(
                                    value: acct.id,
                                    child: Text(
                                      '${state.originalDataset.bank(acct.bankId).name} · ${acct.name}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: (val) {
                                if (val == null) return;
                                final acct = state.originalDataset.account(val);
                                setState(() {
                                  _selectedAccountId = val;
                                  _paymentMethod = _defaultPaymentFor(
                                    acct.kind,
                                  );
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: GranaSpacing.xs),
                        IconButton(
                          key: const Key('entry_add_account_shortcut'),
                          tooltip: 'Nova conta',
                          constraints: const BoxConstraints(
                            minWidth: GranaSpacing.alvoDeToque,
                            minHeight: GranaSpacing.alvoDeToque,
                          ),
                          onPressed: () async {
                            final added = await showAddLocalAccountSheet(
                              context,
                            );
                            if (added != null && mounted) {
                              setState(() {
                                _selectedAccountId = added.id;
                                _paymentMethod = _defaultPaymentFor(added.kind);
                              });
                            }
                          },
                          icon: const Icon(Icons.add_card_outlined),
                        ),
                      ],
                    ),
                    const SizedBox(height: GranaSpacing.md),
                    Text(
                      'Meio de pagamento',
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
                        for (final pm in _localPaymentMethods)
                          buildChoicePill(
                            key: Key('entry_pm_${pm.name}'),
                            label: pm.label,
                            selected: _paymentMethod == pm,
                            onTap: () => setState(() => _paymentMethod = pm),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.md),
                  Material(
                    color: isDark ? scheme.surfaceContainerLow : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: isDark
                              ? scheme.surfaceContainerHighest
                              : scheme.surfaceContainer,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                          color: scheme.onSurface,
                        ),
                      ),
                      title: Text(
                        isLocalMode ? 'Data do lançamento' : 'Data do gasto',
                        style: const TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(formatFullDate(activeDate)),
                      trailing: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(
                            GranaSpacing.alvoDeToque,
                            GranaSpacing.alvoDeToque,
                          ),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: activeDate,
                            firstDate: DateTime(2020, 1, 1),
                            lastDate: DateTime(2030, 12, 31),
                          );
                          if (picked != null && mounted) {
                            setState(() => _selectedDate = picked);
                          }
                        },
                        child: const Text('Alterar'),
                      ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.lg),
                  _buildScheduleSection(
                    context: context,
                    state: state,
                    activeDate: activeDate,
                    buildChoicePill: buildChoicePill,
                  ),
                  if (!isLocalMode || _kind == TxKind.expense) ...[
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
                          buildChoicePill(
                            key: Key('cash_cat_${c.name}'),
                            label: c.label,
                            selected: _category == c,
                            leading: CategoryClayIcon(
                              category: c,
                              size: 22,
                              fallbackIconSize: 16,
                              fallbackColor: _category == c
                                  ? Colors.white
                                  : tokens.colorForCategory(c),
                            ),
                            onTap: () => setState(() => _category = c),
                          ),
                      ],
                    ),
                    const SizedBox(height: GranaSpacing.lg),
                    Text(
                      'Essencialidade',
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
                          buildChoicePill(
                            key: Key('cash_ess_${e.name}'),
                            label: e.label,
                            selected: _essentiality == e,
                            onTap: () => setState(() => _essentiality = e),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.lg),
                  TextField(
                    key: const Key('cash_tags_field'),
                    controller: _tagsController,
                    decoration: const InputDecoration(
                      labelText: 'Tags (opcional, separadas por vírgula)',
                      hintText: 'Ex.: feira, semana',
                    ),
                  ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_pendingBatch?.hasPartialProgress ?? false) ...[
                    const SizedBox(height: GranaSpacing.md),
                    _buildPartialFailureBanner(
                      context: context,
                      batch: _pendingBatch!,
                    ),
                  ] else if (_errorMessage != null) ...[
                    const SizedBox(height: GranaSpacing.md),
                    Text(
                      _errorMessage!,
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.xl),
                  FilledButton.icon(
                    key: const Key('cash_save_button'),
                    onPressed: _saving ? null : () => _submit(state),
                    icon: Icon(
                      (_pendingBatch?.hasPartialProgress ?? false)
                          ? Icons.replay_rounded
                          : Icons.check_rounded,
                    ),
                    label: Text(
                      (_pendingBatch?.hasPartialProgress ?? false)
                          ? 'Retomar pendentes (${_pendingBatch!.remainingCount})'
                          : switch (_scheduleMode) {
                              _EntryScheduleMode.single =>
                                isLocalMode
                                    ? 'Salvar lançamento'
                                    : isOfflineServer
                                    ? 'Salvar na fila offline'
                                    : 'Salvar gasto em dinheiro',
                              _EntryScheduleMode.monthlyRecurring =>
                                isOfflineServer
                                    ? 'Salvar $_monthlyCount na fila offline'
                                    : 'Salvar $_monthlyCount lançamentos mensais',
                              _EntryScheduleMode.installments =>
                                isOfflineServer
                                    ? 'Salvar ${_installmentCount}x na fila offline'
                                    : 'Salvar em ${_installmentCount}x',
                            },
                      softWrap: true,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
      ),
    );
  }
}
