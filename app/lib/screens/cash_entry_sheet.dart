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

class _CashEntrySheetState extends State<CashEntrySheet> {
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
  String? _errorMessage;
  bool _saving = false;
  bool _initialized = false;
  bool _guideHasAmount = false;
  bool _guideHasDesc = false;
  List<String> _autoPhraseTags = const [];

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
    if (_naturalPhraseController.text.trim().isNotEmpty || guideChanged) {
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

  Future<void> _submit(AppState state) async {
    final cents = parseBrlToCents(_amountController.text);
    if (cents == null || cents <= 0) {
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

    setState(() {
      _errorMessage = null;
      _saving = true;
    });

    final tags = decodeTags(_tagsController.text);
    final date = _selectedDate ?? state.originalDataset.today;

    try {
      if (state.isLocalDeviceMode) {
        final accounts = state.originalDataset.accounts;
        final targetAccountId =
            accounts.any((a) => a.id == _selectedAccountId)
            ? _selectedAccountId!
            : (accounts.isNotEmpty
                  ? accounts.first.id
                  : AppState.cashAccountId);
        await state.addManualTransaction(
          description: description,
          amountCents: cents,
          date: date,
          accountId: targetAccountId,
          paymentMethod: _paymentMethod,
          kind: _kind,
          category: _kind == TxKind.expense ? _category : null,
          essentiality: _kind == TxKind.expense ? _essentiality : null,
          tags: tags,
        );
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        final displayAmount = state.hideValues ? r'R$ •••' : formatBrl(cents);
        Navigator.of(context).pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '${_kind == TxKind.income ? 'Receita' : 'Gasto'} de '
              '$displayAmount (${_paymentMethod.label}) salvo cifrado '
              'neste aparelho.',
            ),
          ),
        );
      } else {
        final created = await state.addCashTransaction(
          description: description,
          amountCents: cents,
          date: date,
          category: _category,
          essentiality: _essentiality,
          tags: tags,
        );
        if (!mounted) return;
        final messenger = ScaffoldMessenger.of(context);
        final displayAmount = state.hideValues ? r'R$ •••' : formatBrl(cents);
        Navigator.of(context).pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              created.pendingSync
                  ? 'Gasto de $displayAmount salvo na fila offline e '
                        'será enviado ao servidor quando a conexão voltar.'
                  : 'Gasto em dinheiro de $displayAmount registrado.',
            ),
          ),
        );
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _errorMessage = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
                      : const Color(0xFFF2F2F6)));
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
        : const Color(0xFFF2F2F6);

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
              for (final tag in currentTags) metaPill('#$tag'),
            ],
          ),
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

    return Column(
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
                            : const Color(0xFFF2F2F6)),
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
            color: isDark ? scheme.surface : const Color(0xFFFAF8F5),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.md,
                GranaSpacing.lg,
                GranaSpacing.lg,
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
                              : const Color(0xFFF2F2F6),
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
                  if (_errorMessage != null) ...[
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
                    icon: const Icon(Icons.check_rounded),
                    label: Text(
                      isLocalMode
                          ? 'Salvar lançamento'
                          : isOfflineServer
                          ? 'Salvar na fila offline'
                          : 'Salvar gasto em dinheiro',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
