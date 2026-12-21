import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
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
  const AddLocalAccountSheet({super.key});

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
  bool _saving = false;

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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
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
                      'NOVA CONTA',
                      style: granaSectionEyebrowStyle(scheme),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Adicionar banco ou cartão',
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
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Adicionar conta'),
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
