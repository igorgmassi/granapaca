import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../theme/pacoca_mascot.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';

/// Opens a guided bottom sheet to register a local bank, savings account,
/// digital wallet, physical cash wallet, or credit card in [AppMode.localDevice].
Future<Account?> showAddLocalAccountSheet(BuildContext context) {
  return showModalBottomSheet<Account>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => const FractionallySizedBox(
      heightFactor: 0.9,
      child: AddLocalAccountSheet(),
    ),
  );
}

class _LocalAccountUndoFeedback {
  const _LocalAccountUndoFeedback({
    required this.message,
    required this.onUndo,
  });

  final String message;
  final Future<void> Function() onUndo;
}

Future<Account?> showEditLocalAccountSheet(
  BuildContext context,
  Account account,
) {
  return showModalBottomSheet<Account>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.9,
      child: AddLocalAccountSheet(
        key: ValueKey(account.id),
        editingAccount: account,
      ),
    ),
  );
}

Future<_LocalAccountUndoFeedback?> _showStackedEditLocalAccountSheet(
  BuildContext context,
  Account account,
) {
  return showModalBottomSheet<_LocalAccountUndoFeedback>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.9,
      child: AddLocalAccountSheet(
        key: ValueKey(account.id),
        editingAccount: account,
        returnUndoFeedbackOnPop: true,
      ),
    ),
  );
}

String _centsToEditableAccountBrl(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign${abs ~/ 100},${(abs % 100).toString().padLeft(2, '0')}';
}

class _BrAccountShortcut {
  const _BrAccountShortcut({
    required this.id,
    required this.label,
    required this.institutionName,
    required this.colorValue,
    required this.aliases,
    this.isDigitalWallet = false,
  });

  final String id;
  final String label;
  final String institutionName;
  final int colorValue;
  final List<String> aliases;
  final bool isDigitalWallet;

  String suggestedAccountName(AccountKind kind) {
    switch (kind) {
      case AccountKind.checking:
        return isDigitalWallet
            ? 'Carteira $institutionName'
            : 'Conta $institutionName';
      case AccountKind.savings:
        return isDigitalWallet
            ? 'Reserva $institutionName'
            : 'Poupança $institutionName';
      case AccountKind.creditCard:
        return 'Cartão $institutionName';
      case AccountKind.cash:
        return 'Carteira $institutionName';
    }
  }
}

const List<_BrAccountShortcut> _brAccountShortcuts = [
  _BrAccountShortcut(
    id: 'nubank',
    label: 'Nubank',
    institutionName: 'Nubank',
    colorValue: 0xFF820AD1,
    aliases: ['nubank', 'nu pagamentos', 'nu'],
  ),
  _BrAccountShortcut(
    id: 'itau',
    label: 'Itaú',
    institutionName: 'Itaú',
    colorValue: 0xFFEC7000,
    aliases: ['itau', 'banco itau', 'itau unibanco'],
  ),
  _BrAccountShortcut(
    id: 'inter',
    label: 'Inter',
    institutionName: 'Inter',
    colorValue: 0xFFFF7A00,
    aliases: ['inter', 'banco inter'],
  ),
  _BrAccountShortcut(
    id: 'caixa',
    label: 'Caixa',
    institutionName: 'Caixa',
    colorValue: 0xFF005CA9,
    aliases: ['caixa', 'caixa economica', 'caixa economica federal', 'cef'],
  ),
  _BrAccountShortcut(
    id: 'bradesco',
    label: 'Bradesco',
    institutionName: 'Bradesco',
    colorValue: 0xFFCC092F,
    aliases: ['bradesco', 'banco bradesco'],
  ),
  _BrAccountShortcut(
    id: 'banco_do_brasil',
    label: 'Banco do Brasil',
    institutionName: 'Banco do Brasil',
    colorValue: 0xFF0038A8,
    aliases: ['banco do brasil', 'bb'],
  ),
  _BrAccountShortcut(
    id: 'santander',
    label: 'Santander',
    institutionName: 'Santander',
    colorValue: 0xFFEC0000,
    aliases: ['santander', 'banco santander'],
  ),
  _BrAccountShortcut(
    id: 'mercado_pago',
    label: 'Mercado Pago',
    institutionName: 'Mercado Pago',
    colorValue: 0xFF009EE3,
    aliases: ['mercado pago', 'mercadopago'],
    isDigitalWallet: true,
  ),
];

class _AccountKindGuide {
  const _AccountKindGuide({
    required this.eyebrow,
    required this.shortTitle,
    required this.pacocaHeadline,
    required this.pacocaBody,
    required this.accountNameHint,
    required this.accountNameHelper,
    required this.balanceHint,
    required this.balanceHelper,
    required this.icon,
    required this.pose,
  });

  final String eyebrow;
  final String shortTitle;
  final String pacocaHeadline;
  final String pacocaBody;
  final String accountNameHint;
  final String accountNameHelper;
  final String balanceHint;
  final String balanceHelper;
  final IconData icon;
  final PacocaClayPose pose;
}

_AccountKindGuide _guideForKind(AccountKind kind) {
  switch (kind) {
    case AccountKind.checking:
      return const _AccountKindGuide(
        eyebrow: 'CONTA DO DIA A DIA',
        shortTitle: 'Para salário, Pix, boletos e carteiras digitais',
        pacocaHeadline: 'Conta corrente é para o movimento do dia a dia.',
        pacocaBody:
            'Use para o banco onde entra salário, saem contas, Pix e compras no débito, ou para carteiras digitais como Mercado Pago.',
        accountNameHint: 'Conta do salário',
        accountNameHelper:
            'Dica: escolha um apelido fácil (ex.: Conta do salário, Conta conjunta). Se deixar vazio, vira "Conta corrente".',
        balanceHint: 'Ex.: 1.250,00',
        balanceHelper:
            'Exemplo: se hoje há R\$ 1.250,00 livres, digite 1.250,00 (ou -150,00 se estiver no negativo). Deixe vazio para iniciar com R\$ 0,00.',
        icon: Icons.account_balance_outlined,
        pose: PacocaClayPose.chat,
      );
    case AccountKind.savings:
      return const _AccountKindGuide(
        eyebrow: 'RESERVA E OBJETIVOS',
        shortTitle: 'Para guardar dinheiro separado dos gastos da semana',
        pacocaHeadline: 'Poupança guarda sua reserva longe dos gastos do mês.',
        pacocaBody:
            'Ideal para poupança, caixinha ou reserva de emergência. Assim você vê o valor guardado sem misturar com o saldo da semana.',
        accountNameHint: 'Reserva de emergência',
        accountNameHelper:
            'Dica: nomeie seu objetivo (ex.: Reserva de emergência, Caixinha viagem). Se deixar vazio, vira "Poupança".',
        balanceHint: 'Ex.: 3.500,00',
        balanceHelper:
            'Exemplo: se já tem R\$ 3.500,00 guardados nessa reserva, digite 3.500,00. Se estiver começando do zero, deixe vazio.',
        icon: Icons.savings_outlined,
        pose: PacocaClayPose.cozy,
      );
    case AccountKind.creditCard:
      return const _AccountKindGuide(
        eyebrow: 'FATURA E PARCELAS',
        shortTitle: 'Para acompanhar compras no crédito e vencimento',
        pacocaHeadline: 'Cartão de crédito junta compras na fatura do mês.',
        pacocaBody:
            'Cadastre o cartão separado da conta corrente para acompanhar sua fatura e parcelamentos sem confundir com dinheiro disponível.',
        accountNameHint: 'Cartão principal',
        accountNameHelper:
            'Dica: identifique o cartão (ex.: Cartão principal, Cartão da casa). Se deixar vazio, vira "Cartão de crédito".',
        balanceHint: 'Ex.: 0,00',
        balanceHelper: '',
        icon: Icons.credit_card_outlined,
        pose: PacocaClayPose.welcome,
      );
    case AccountKind.cash:
      return const _AccountKindGuide(
        eyebrow: 'CARTEIRA EM ESPÉCIE',
        shortTitle: 'Para notas, moedas e troco fora do extrato',
        pacocaHeadline: 'Dinheiro físico é a grana viva na carteira ou gaveta.',
        pacocaBody:
            'Ajuda a anotar feira, padaria e troco que não passam pelo banco. Para conta ou carteira digital no celular, prefira Conta corrente.',
        accountNameHint: 'Carteira do bolso',
        accountNameHelper:
            'Dica: diga onde fica esse dinheiro (ex.: Carteira do bolso, Troco de casa). Se deixar vazio, vira "Dinheiro físico".',
        balanceHint: 'Ex.: 85,00',
        balanceHelper:
            'Exemplo: se há R\$ 85,00 em notas com você agora, digite 85,00. Se preferir começar zerado, deixe vazio.',
        icon: Icons.payments_outlined,
        pose: PacocaClayPose.thinking,
      );
  }
}

class AddLocalAccountSheet extends StatefulWidget {
  const AddLocalAccountSheet({
    super.key,
    this.editingAccount,
    this.returnUndoFeedbackOnPop = false,
  });

  final Account? editingAccount;
  final bool returnUndoFeedbackOnPop;

  @override
  State<AddLocalAccountSheet> createState() => _AddLocalAccountSheetState();
}

class _AddLocalAccountSheetState extends State<AddLocalAccountSheet> {
  final TextEditingController _bankController = TextEditingController();
  final TextEditingController _accountController = TextEditingController();
  final TextEditingController _balanceController = TextEditingController();
  final TextEditingController _lastFourController = TextEditingController();

  AccountKind _kind = AccountKind.checking;
  String? _errorMessage;
  _LocalAccountUndoFeedback? _undoFeedback;
  bool _saving = false;
  bool _initialized = false;

  bool get _isEditing => widget.editingAccount != null;

  void _syncFormFromWidget(AppState state) {
    final editing = widget.editingAccount;
    _errorMessage = null;
    _undoFeedback = null;
    if (editing == null) {
      _bankController.clear();
      _accountController.clear();
      _balanceController.clear();
      _lastFourController.clear();
      _kind = AccountKind.checking;
      return;
    }
    final bank = state.originalDataset.banks
        .where((b) => b.id == editing.bankId)
        .firstOrNull;
    _bankController.text = bank?.name ?? '';
    _accountController.text = editing.name;
    _kind = editing.kind;
    if (editing.kind == AccountKind.creditCard) {
      _balanceController.clear();
      _lastFourController.text = editing.lastFourDigits ?? '';
    } else {
      _lastFourController.clear();
      _balanceController.text = editing.openingBalanceCents == 0
          ? ''
          : _centsToEditableAccountBrl(editing.openingBalanceCents);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _syncFormFromWidget(AppScope.of(context));
      _initialized = true;
    }
  }

  @override
  void didUpdateWidget(covariant AddLocalAccountSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editingAccount?.id != widget.editingAccount?.id) {
      _syncFormFromWidget(AppScope.of(context));
    }
  }

  @override
  void dispose() {
    _bankController.dispose();
    _accountController.dispose();
    _balanceController.dispose();
    _lastFourController.dispose();
    super.dispose();
  }

  _BrAccountShortcut? get _matchedShortcut {
    final normalized = merchantKeyFor(_bankController.text);
    if (normalized.isEmpty) return null;
    for (final shortcut in _brAccountShortcuts) {
      if (merchantKeyFor(shortcut.label) == normalized ||
          merchantKeyFor(shortcut.institutionName) == normalized) {
        return shortcut;
      }
      for (final alias in shortcut.aliases) {
        if (alias == normalized) {
          return shortcut;
        }
      }
    }
    return null;
  }

  String _suggestedAccountName(_AccountKindGuide guide) {
    final shortcut = _matchedShortcut;
    if (shortcut != null) {
      return shortcut.suggestedAccountName(_kind);
    }
    return guide.accountNameHint;
  }

  void _selectBankShortcut(_BrAccountShortcut shortcut) {
    setState(() {
      _bankController.value = TextEditingValue(
        text: shortcut.institutionName,
        selection: TextSelection.collapsed(
          offset: shortcut.institutionName.length,
        ),
      );
      _errorMessage = null;
    });
  }

  void _applySuggestedAccountName(String suggestion) {
    setState(() {
      _accountController.value = TextEditingValue(
        text: suggestion,
        selection: TextSelection.collapsed(offset: suggestion.length),
      );
    });
  }

  Future<void> _submit(AppState state) async {
    final bankName = _bankController.text.trim();
    if (bankName.isEmpty) {
      setState(() {
        _errorMessage =
            'Informe o nome do banco, carteira ou toque em um atalho acima.';
      });
      return;
    }

    int openingBalanceCents = 0;
    if (_kind != AccountKind.creditCard) {
      final rawBalance = _balanceController.text.trim();
      if (rawBalance.isNotEmpty) {
        final parsed = parseBrlToCents(rawBalance);
        if (parsed == null) {
          setState(() {
            _errorMessage =
                'Informe um saldo inicial válido (ex.: 1.250,00 ou -150,00).';
          });
          return;
        }
        openingBalanceCents = parsed;
      }
    } else {
      final rawDigits = _lastFourController.text.replaceAll(
        RegExp(r'[^0-9]'),
        '',
      );
      if (rawDigits.isNotEmpty && rawDigits.length != 4) {
        setState(() {
          _errorMessage =
              'Informe exatamente os 4 últimos dígitos do cartão (ex.: 4821) '
              'ou deixe este campo em branco.';
        });
        return;
      }
    }

    final matched = _matchedShortcut;

    setState(() {
      _errorMessage = null;
      _saving = true;
    });

    try {
      final editing = widget.editingAccount;
      if (editing != null) {
        final previous = state.localAccountEditSnapshot(editing.id);
        final updated = await state.updateLocalBankAccount(
          accountId: editing.id,
          bankName: bankName,
          accountName: _accountController.text.trim().isEmpty
              ? _kind.label
              : _accountController.text.trim(),
          kind: _kind,
          openingBalanceCents: openingBalanceCents,
          lastFourDigits: _kind == AccountKind.creditCard
              ? _lastFourController.text.trim()
              : null,
          colorValue: matched?.colorValue,
        );
        if (!mounted || updated == null) return;
        final feedback = _LocalAccountUndoFeedback(
          message: '${updated.name} ($bankName) atualizada.',
          onUndo: () async {
            if (previous != null) {
              await state.restoreLocalAccountEditSnapshot(previous);
            }
          },
        );
        if (widget.returnUndoFeedbackOnPop) {
          Navigator.of(context).pop(feedback);
          return;
        }
        final messenger = ScaffoldMessenger.of(context);
        Navigator.of(context).pop(updated);
        messenger.showSnackBar(
          SnackBar(
            content: Text(feedback.message),
            action: previous == null
                ? null
                : SnackBarAction(
                    label: 'Desfazer',
                    onPressed: () {
                      state.restoreLocalAccountEditSnapshot(previous);
                    },
                  ),
          ),
        );
        return;
      }

      final created = await state.addLocalBankAccount(
        bankName: bankName,
        accountName: _accountController.text.trim().isEmpty
            ? _kind.label
            : _accountController.text.trim(),
        kind: _kind,
        openingBalanceCents: openingBalanceCents,
        lastFourDigits: _kind == AccountKind.creditCard
            ? _lastFourController.text.trim()
            : null,
        colorValue: matched?.colorValue,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(created);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${created.name} ($bankName) adicionada e salva cifrada neste '
            'aparelho.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _confirmAndDeleteAccount(
    AppState state,
    Account account, {
    required bool popOnDelete,
  }) async {
    final linkedCount = state.originalDataset.transactions
        .where((t) => t.accountId == account.id)
        .length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Excluir "${account.name}"?'),
        content: Text(
          linkedCount > 0
              ? 'Esta conta possui $linkedCount lançamento(s) vinculado(s) que '
                    'também serão removidos. Você poderá desfazer logo em seguida.'
              : 'A conta será removida deste aparelho. Você poderá desfazer '
                    'logo em seguida.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('local_account_confirm_delete_button'),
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

    final snapshot = await state.deleteLocalBankAccount(account.id);
    if (snapshot == null || !mounted) return;
    final feedback = _LocalAccountUndoFeedback(
      message: '"${snapshot.account.name}" excluída.',
      onUndo: () async {
        await state.restoreDeletedLocalAccount(snapshot);
      },
    );
    if (popOnDelete) {
      if (widget.returnUndoFeedbackOnPop) {
        Navigator.of(context).pop(feedback);
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(feedback.message),
          action: SnackBarAction(
            label: 'Desfazer',
            onPressed: () {
              state.restoreDeletedLocalAccount(snapshot);
            },
          ),
        ),
      );
      return;
    }
    setState(() => _undoFeedback = feedback);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final editing = widget.editingAccount;
    if (editing != null &&
        !state.originalDataset.accounts.any((a) => a.id == editing.id)) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final guide = _guideForKind(_kind);
    final matchedShortcut = _matchedShortcut;
    final suggestedName = _suggestedAccountName(guide);
    final suggestionApplied =
        _accountController.text.trim().toLowerCase() ==
        suggestedName.toLowerCase();
    final managedAccounts = _isEditing
        ? const <Account>[]
        : state.editableLocalAccounts;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GranaSpacing.lg,
            0,
            GranaSpacing.sm,
            GranaSpacing.sm,
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: TocaIcon(
                      TocaIconKind.wallet,
                      size: 20,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isEditing ? 'EDITAR CONTA' : 'NOVA CONTA',
                      style: granaSectionEyebrowStyle(scheme),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _isEditing
                          ? 'Editar banco ou cartão'
                          : 'Adicionar banco ou cartão',
                      style: textTheme.titleMedium?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Salvo cifrado só neste aparelho · sem senha do banco',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _SheetCloseButton(onPressed: () => Navigator.of(context).pop()),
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
              padding: EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.lg,
                GranaSpacing.lg,
                GranaSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PacocaAccountGuideCard(guide: guide),
                  const SizedBox(height: GranaSpacing.lg),
                  Text(
                    'Atalhos de bancos e carteiras BR',
                    style: textTheme.titleSmall?.copyWith(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Toque para preencher o nome do banco rapidamente ou digite outro abaixo.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  Wrap(
                    spacing: GranaSpacing.sm,
                    runSpacing: GranaSpacing.sm,
                    children: [
                      for (final shortcut in _brAccountShortcuts)
                        _BankShortcutChip(
                          shortcut: shortcut,
                          selected: matchedShortcut?.id == shortcut.id,
                          onTap: () => _selectBankShortcut(shortcut),
                        ),
                    ],
                  ),
                  if (matchedShortcut != null) ...[
                    const SizedBox(height: GranaSpacing.sm),
                    _SuggestionBanner(
                      bankLabel: matchedShortcut.label,
                      suggestedName: suggestedName,
                      isApplied: suggestionApplied,
                      onApply: () => _applySuggestedAccountName(suggestedName),
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.lg),
                  TextField(
                    key: const Key('local_bank_name_field'),
                    controller: _bankController,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (_) => setState(() {
                      if (_errorMessage != null) _errorMessage = null;
                    }),
                    decoration: InputDecoration(
                      labelText: 'Nome do banco ou instituição',
                      hintText: 'Ex.: Nubank, Mercado Pago ou Banco do Bairro',
                      helperText:
                          'Aceita qualquer banco, cooperativa ou carteira digital.',
                      helperMaxLines: 3,
                      prefixIcon: const Icon(Icons.account_balance_outlined),
                      suffixIcon: _bankController.text.isEmpty
                          ? null
                          : IconButton(
                              key: const Key('local_bank_name_clear'),
                              tooltip: 'Limpar nome do banco',
                              constraints: const BoxConstraints(
                                minWidth: GranaSpacing.alvoDeToque,
                                minHeight: GranaSpacing.alvoDeToque,
                              ),
                              onPressed: () => setState(() {
                                _bankController.clear();
                              }),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.lg),
                  Text(
                    'Tipo de conta',
                    style: textTheme.titleSmall?.copyWith(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Toque em um tipo para a Paçoca explicar a diferença.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  Wrap(
                    spacing: GranaSpacing.sm,
                    runSpacing: GranaSpacing.sm,
                    children: [
                      for (final kind in AccountKind.values)
                        _AccountKindChip(
                          kind: kind,
                          guide: _guideForKind(kind),
                          selected: _kind == kind,
                          onTap: () => setState(() {
                            _kind = kind;
                            _errorMessage = null;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: GranaSpacing.lg),
                  TextField(
                    key: const Key('local_account_name_field'),
                    controller: _accountController,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Nome da conta ou cartão (opcional)',
                      hintText: 'Ex.: $suggestedName',
                      helperText: guide.accountNameHelper,
                      helperMaxLines: 4,
                      prefixIcon: const Icon(Icons.label_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  if (_kind == AccountKind.creditCard) ...[
                    TextField(
                      key: const Key('local_last_four_field'),
                      controller: _lastFourController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      maxLength: 4,
                      onChanged: (_) {
                        if (_errorMessage != null) {
                          setState(() => _errorMessage = null);
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Últimos 4 dígitos do cartão (opcional)',
                        hintText: 'Ex.: 4821',
                        helperText:
                            'Exemplo: digite apenas os 4 números finais (ex.: 4821) '
                            'para diferenciar cartões do mesmo banco. Nunca informe '
                            'os 16 dígitos nem o código de segurança.',
                        helperMaxLines: 4,
                        prefixIcon: Icon(Icons.credit_card_outlined),
                      ),
                    ),
                    const SizedBox(height: GranaSpacing.sm),
                  ] else ...[
                    TextField(
                      key: const Key('local_opening_balance_field'),
                      controller: _balanceController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      onChanged: (_) {
                        if (_errorMessage != null) {
                          setState(() => _errorMessage = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Saldo inicial (opcional, R\$)',
                        prefixText: 'R\$ ',
                        hintText: guide.balanceHint,
                        helperText: guide.balanceHelper,
                        helperMaxLines: 4,
                        prefixIcon: const Icon(Icons.savings_outlined),
                      ),
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.lg),
                  _PrivacyGuaranteeBanner(tokens: tokens),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: GranaSpacing.md),
                    Semantics(
                      liveRegion: true,
                      container: true,
                      child: Container(
                        key: const Key('local_account_error_message'),
                        padding: const EdgeInsets.all(GranaSpacing.md),
                        decoration: BoxDecoration(
                          color: scheme.errorContainer,
                          borderRadius: BorderRadius.circular(
                            GranaRadius.field,
                          ),
                          border: Border.all(color: scheme.error),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(
                            color: scheme.onErrorContainer,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.xl),
                  FilledButton.icon(
                    key: const Key('local_account_save_button'),
                    onPressed: _saving ? null : () => _submit(state),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(
                        GranaSpacing.alvoDeToque,
                        GranaSpacing.alvoDeToque,
                      ),
                    ),
                    icon: const Icon(Icons.check_rounded),
                    label: Text(
                      _isEditing ? 'Salvar alterações' : 'Adicionar conta',
                    ),
                  ),
                  if (_isEditing && editing != null) ...[
                    const SizedBox(height: GranaSpacing.sm),
                    Semantics(
                      button: true,
                      label:
                          'Excluir conta ${editing.name}. Pede confirmação antes de remover.',
                      child: OutlinedButton.icon(
                        key: const Key('local_account_delete_button'),
                        onPressed: _saving
                            ? null
                            : () => _confirmAndDeleteAccount(
                                state,
                                editing,
                                popOnDelete: true,
                              ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            GranaSpacing.alvoDeToque,
                            GranaSpacing.alvoDeToque,
                          ),
                          foregroundColor: scheme.error,
                          side: BorderSide(color: scheme.error),
                        ),
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Excluir conta'),
                      ),
                    ),
                  ],
                  if (_undoFeedback != null) ...[
                    const SizedBox(height: GranaSpacing.lg),
                    Semantics(
                      liveRegion: true,
                      container: true,
                      child: Container(
                        key: const Key('local_account_undo_banner'),
                        padding: const EdgeInsets.all(GranaSpacing.md),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(
                            GranaRadius.bento,
                          ),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Wrap(
                          spacing: GranaSpacing.sm,
                          runSpacing: GranaSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              _undoFeedback!.message,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            OutlinedButton(
                              key: const Key('local_account_undo_delete_button'),
                              onPressed: () async {
                                final action = _undoFeedback;
                                if (action == null) return;
                                await action.onUndo();
                                if (mounted) {
                                  setState(() => _undoFeedback = null);
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(
                                  GranaSpacing.alvoDeToque,
                                  GranaSpacing.alvoDeToque,
                                ),
                              ),
                              child: const Text('Desfazer'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (managedAccounts.isNotEmpty) ...[
                    const SizedBox(height: GranaSpacing.xl),
                    Divider(height: 1, color: scheme.outlineVariant),
                    const SizedBox(height: GranaSpacing.lg),
                    Text(
                      'CONTAS E CARTÕES CADASTRADOS',
                      style: granaSectionEyebrowStyle(scheme),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Editar ou excluir contas locais',
                      style: textTheme.titleSmall?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: GranaSpacing.sm),
                    for (final acct in managedAccounts)
                      _ManagedLocalAccountCard(
                        account: acct,
                        bank: state.originalDataset.bank(acct.bankId),
                        hideValues: state.hideValues,
                        onEdit: () async {
                          final feedback =
                              await _showStackedEditLocalAccountSheet(
                                context,
                                acct,
                              );
                          if (feedback != null && mounted) {
                            setState(() => _undoFeedback = feedback);
                          }
                        },
                        onDelete: () => _confirmAndDeleteAccount(
                          state,
                          acct,
                          popOnDelete: false,
                        ),
                      ),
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

class _SheetCloseButton extends StatelessWidget {
  const _SheetCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    return IconButton(
      key: const Key('local_account_close_button'),
      tooltip: 'Fechar',
      onPressed: onPressed,
      constraints: const BoxConstraints(
        minWidth: GranaSpacing.alvoDeToque,
        minHeight: GranaSpacing.alvoDeToque,
      ),
      padding: EdgeInsets.zero,
      icon: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withValues(alpha: 0.075) : Colors.white,
          shape: BoxShape.circle,
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.14)
                : scheme.outlineVariant,
          ),
        ),
        child: Center(
          child: TocaIcon(
            TocaIconKind.close,
            size: 17,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }
}

class _PacocaAccountGuideCard extends StatelessWidget {
  const _PacocaAccountGuideCard({required this.guide});

  final _AccountKindGuide guide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return Semantics(
      container: true,
      child: Container(
        key: const Key('local_account_pacoca_guide'),
        padding: const EdgeInsets.all(GranaSpacing.md + 2),
        decoration: BoxDecoration(
          color: isDark ? scheme.surfaceContainerLow : Colors.white,
          borderRadius: BorderRadius.circular(GranaRadius.card),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.primary.withValues(alpha: 0.14),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Center(
                      child: PacocaClayArtwork(
                        size: 38,
                        pose: guide.pose,
                        fallbackMood: PacocaMood.portrait,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: GranaSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PAÇOCA EXPLICA · ${guide.eyebrow}',
                        style: granaSectionEyebrowStyle(
                          scheme,
                          fontFamily: tokens.uiFontFamily,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        guide.pacocaHeadline,
                        style: tokens.falaPacoca.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        guide.pacocaBody,
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 12.5,
                          height: 1.38,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: GranaSpacing.sm),
            Text(
              'Diferença rápida: Corrente (Pix e dia a dia) · Poupança (reserva) '
              '· Cartão (fatura mensal) · Dinheiro físico (carteira em espécie).',
              key: const Key('local_account_kinds_overview'),
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12,
                height: 1.35,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuidePillButton extends StatelessWidget {
  const _GuidePillButton({
    required this.buttonKey,
    required this.label,
    required this.semanticsLabel,
    required this.selected,
    required this.leadingBuilder,
    required this.onTap,
    this.showCheckWhenSelected = false,
  });

  final Key buttonKey;
  final String label;
  final String semanticsLabel;
  final bool selected;
  final Widget Function(Color fgColor) leadingBuilder;
  final VoidCallback onTap;
  final bool showCheckWhenSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final bgColor = selected
        ? scheme.primaryContainer
        : (isDark ? scheme.surfaceContainerLow : Colors.white);
    final fgColor = selected ? scheme.onPrimaryContainer : scheme.onSurface;
    final borderColor = selected ? scheme.primary : scheme.outlineVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranaRadius.bento),
          side: BorderSide(
            color: borderColor,
            width: selected ? 1.6 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: buttonKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(GranaRadius.bento),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: GranaSpacing.alvoDeToque,
                minHeight: GranaSpacing.alvoDeToque,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    leadingBuilder(fgColor),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontFamily: selected
                              ? granaBrandFontFamily
                              : granaUiFontFamily,
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: fgColor,
                        ),
                      ),
                    ),
                    if (selected && showCheckWhenSelected) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.check_rounded, size: 16, color: fgColor),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BankShortcutChip extends StatelessWidget {
  const _BankShortcutChip({
    required this.shortcut,
    required this.selected,
    required this.onTap,
  });

  final _BrAccountShortcut shortcut;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final kindLabel = shortcut.isDigitalWallet
        ? 'carteira digital'
        : 'banco brasileiro';

    return _GuidePillButton(
      buttonKey: Key('local_bank_shortcut_${shortcut.id}'),
      label: shortcut.label,
      semanticsLabel:
          '${shortcut.label}, $kindLabel. Toque para preencher o banco.',
      selected: selected,
      showCheckWhenSelected: true,
      onTap: onTap,
      leadingBuilder: (fgColor) => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: Color(shortcut.colorValue),
          shape: BoxShape.circle,
          border: Border.all(
            color: fgColor.withValues(alpha: 0.35),
            width: 0.8,
          ),
        ),
      ),
    );
  }
}

class _SuggestionBanner extends StatelessWidget {
  const _SuggestionBanner({
    required this.bankLabel,
    required this.suggestedName,
    required this.isApplied,
    required this.onApply,
  });

  final String bankLabel;
  final String suggestedName;
  final bool isApplied;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      container: true,
      child: Container(
        key: const Key('local_bank_suggestion_banner'),
        padding: const EdgeInsets.all(GranaSpacing.md),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(GranaRadius.field),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.45)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Banco preenchido: $bankLabel · Sugestão de apelido: "$suggestedName"',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            OutlinedButton.icon(
              key: const Key('local_apply_account_suggestion_button'),
              onPressed: isApplied ? null : onApply,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(
                  GranaSpacing.alvoDeToque,
                  GranaSpacing.alvoDeToque,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                foregroundColor: scheme.onSurface,
                side: BorderSide(color: scheme.primary),
              ),
              icon: Icon(
                isApplied ? Icons.check_rounded : Icons.auto_fix_high_outlined,
                size: 18,
              ),
              label: Text(
                isApplied
                    ? 'Apelido "$suggestedName" aplicado'
                    : 'Usar apelido "$suggestedName"',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountKindChip extends StatelessWidget {
  const _AccountKindChip({
    required this.kind,
    required this.guide,
    required this.selected,
    required this.onTap,
  });

  final AccountKind kind;
  final _AccountKindGuide guide;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _GuidePillButton(
      buttonKey: Key('local_account_kind_${kind.name}'),
      label: kind.label,
      semanticsLabel: '${kind.label}. ${guide.shortTitle}.',
      selected: selected,
      onTap: onTap,
      leadingBuilder: (fgColor) => Icon(guide.icon, size: 18, color: fgColor),
    );
  }
}

class _PrivacyGuaranteeBanner extends StatelessWidget {
  const _PrivacyGuaranteeBanner({required this.tokens});

  final GranaTokens tokens;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    return Semantics(
      container: true,
      child: Container(
        key: const Key('local_account_privacy_notice'),
        padding: const EdgeInsets.all(GranaSpacing.md + 2),
        decoration: BoxDecoration(
          color: tokens.mata.withValues(alpha: isDark ? 0.14 : 0.08),
          borderRadius: BorderRadius.circular(GranaRadius.card),
          border: Border.all(
            color: tokens.mata.withValues(alpha: isDark ? 0.55 : 0.45),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.mata.withValues(alpha: 0.16),
                ),
                child: const Center(
                  child: PacocaClayArtwork(
                    size: 36,
                    pose: PacocaClayPose.shield,
                    fallbackMood: PacocaMood.securityShield,
                  ),
                ),
              ),
            ),
            const SizedBox(width: GranaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: tokens.mata,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Privacidade garantida',
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'O GranaPaCá nunca pede senha bancária nem número completo '
                    'do cartão. Tudo fica salvo cifrado somente neste aparelho.',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 12.5,
                      height: 1.38,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _ManagedLocalAccountCard extends StatelessWidget {
  const _ManagedLocalAccountCard({
    required this.account,
    required this.bank,
    required this.hideValues,
    required this.onEdit,
    required this.onDelete,
  });

  final Account account;
  final Bank bank;
  final bool hideValues;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final digitsSuffix =
        account.lastFourDigits != null && account.lastFourDigits!.isNotEmpty
        ? ' · •••• ${account.lastFourDigits}'
        : '';

    return Card(
      key: Key('managed_local_account_${account.id}'),
      margin: const EdgeInsets.only(bottom: GranaSpacing.sm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(top: 5),
                    decoration: BoxDecoration(
                      color: Color(bank.colorValue),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: GranaSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.name,
                        style: const TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${bank.name} · ${account.kind.label}$digitsSuffix',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (account.kind != AccountKind.creditCard) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Saldo inicial:',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            MoneyText(
                              cents: account.openingBalanceCents,
                              hideValues: hideValues,
                              style: tokens.valorLinha.copyWith(fontSize: 12.5),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                Semantics(
                  button: true,
                  label: 'Editar conta ${account.name}',
                  child: OutlinedButton.icon(
                    key: Key('manage_local_account_edit_${account.id}'),
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(
                        GranaSpacing.alvoDeToque,
                        GranaSpacing.alvoDeToque,
                      ),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Editar'),
                  ),
                ),
                Semantics(
                  button: true,
                  label:
                      'Excluir conta ${account.name}. Pede confirmação antes de remover.',
                  child: OutlinedButton.icon(
                    key: Key('manage_local_account_delete_${account.id}'),
                    onPressed: onDelete,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(
                        GranaSpacing.alvoDeToque,
                        GranaSpacing.alvoDeToque,
                      ),
                      foregroundColor: scheme.error,
                      side: BorderSide(color: scheme.error),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Excluir'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
