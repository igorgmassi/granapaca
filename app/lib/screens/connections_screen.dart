import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../finance/cards_transfers_engine.dart';
import '../finance/queries.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import 'bank_detail_screen.dart';
import 'local_account_sheet.dart';
import 'receipts_export_screen.dart';

/// Bank connections screen showing connection health (`Em dia`, `Atrasada`,
/// `Com erro`, `Vencida`), consent expiry warnings (`<= 30 days`), preserved
/// data notices, pull-to-refresh sync, and guided 3-step Meu Pluggy connection
/// flow (RF-12, RF-13, RF-14).
class ConnectionsScreen extends StatefulWidget {
  const ConnectionsScreen({super.key, this.clock});

  /// Injectable reference clock for deterministic expiry-warning tests.
  final DateTime Function()? clock;

  @override
  State<ConnectionsScreen> createState() => _ConnectionsScreenState();
}

class _ConnectionsScreenState extends State<ConnectionsScreen> {
  final _itemIdController = TextEditingController();
  final _institutionController = TextEditingController();
  final _scrollController = ScrollController();
  final GlobalKey _emptyChecklistAnchorKey = GlobalKey();
  bool _syncing = false;
  bool _showEmptyChecklist = false;
  String? _feedbackMessage;

  @override
  void dispose() {
    _itemIdController.dispose();
    _institutionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  DateTime get _now => widget.clock?.call() ?? DateTime.now();

  Future<void> _handleRefresh(AppState state) async {
    if (state.isDemoMode) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Modo demonstração: na sua instância, arrastar atualiza os bancos '
            'conectados (que costumam atualizar 1x por dia).',
          ),
        ),
      );
      return;
    }
    if (state.isLocalDeviceMode) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Modo local: suas contas ficam salvas cifradas só neste aparelho. '
            'Adicione novas contas ou importe extratos OFX/CSV.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _syncing = true;
      _feedbackMessage = null;
    });
    try {
      await state.syncFromServer(triggerBankSync: true);
      await state.refreshConnections();
      if (!mounted) return;
      setState(() {
        _feedbackMessage = state.isOffline
            ? 'Sem conexão com o servidor. Mantendo os últimos dados salvos.'
            : 'Conexões atualizadas com sucesso.';
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _feedbackMessage = error.message);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _handleAlreadyConnected(AppState state) async {
    if (state.isDemoMode || state.isLocalDeviceMode) {
      await showServerOnlyDialog(context, 'Conectar bancos pelo Meu Pluggy');
      return;
    }

    setState(() {
      _syncing = true;
      _feedbackMessage = null;
      _showEmptyChecklist = false;
    });
    try {
      final result = await state.connectPluggyAndSync(
        externalItemId: _itemIdController.text.trim().isEmpty
            ? null
            : _itemIdController.text.trim(),
        institutionName: _institutionController.text.trim().isEmpty
            ? null
            : _institutionController.text.trim(),
      );
      await state.syncFromServer();
      if (!mounted) return;
      if (result.foundNoConnections && state.connections.isEmpty) {
        setState(() {
          _showEmptyChecklist = true;
          _feedbackMessage = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final ctx = _emptyChecklistAnchorKey.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(ctx, alignment: 0.5);
          } else if (_scrollController.hasClients) {
            _scrollController.jumpTo(
              _scrollController.position.maxScrollExtent.clamp(0.0, 240.0),
            );
          }
        });
      } else {
        _itemIdController.clear();
        _institutionController.clear();
        setState(() {
          _showEmptyChecklist = false;
          _feedbackMessage = result.message;
        });
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _feedbackMessage = error.message);
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final connections = state.connections;
    final now = _now;
    final expiring = connections
        .where((c) => c.needsRenewalWarning(now))
        .toList(growable: false);
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          state.isLocalDeviceMode
              ? 'Contas locais e Open Finance'
              : 'Conexões bancárias',
        ),
        actions: [
          if (state.isLocalDeviceMode)
            TocaCircleActionButton(
              tooltip: 'Adicionar conta local',
              primaryAccent: true,
              onPressed: () => showAddLocalAccountSheet(context),
              icon: TocaIcon(
                TocaIconKind.plus,
                size: 19,
                color: scheme.onPrimary,
              ),
            )
          else
            TocaCircleActionButton(
              buttonKey: const Key('connections_sync_button'),
              tooltip: 'Sincronizar agora',
              onPressed: _syncing ? null : () => _handleRefresh(state),
              icon: _syncing
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.sync_rounded,
                      size: 19,
                      color: scheme.onSurface,
                    ),
            ),
          const SizedBox(width: GranaSpacing.md),
        ],
      ),
      body: Column(
        children: [
          if (state.isDemoMode)
            const DemoBanner()
          else if (state.isServerMode && state.isOffline)
            OfflineBanner(
              lastSyncedAt: state.lastSyncedAt,
              onRetry: () => _handleRefresh(state),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _handleRefresh(state),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: GranaSpacing.maxContentWidth,
                  ),
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                      // Prominent renewal warning when any consent expires <= 30d or is expired (RF-14)
                      if (expiring.isNotEmpty) ...[
                        Card(
                          key: const Key('connections_expiry_warning_banner'),
                          color: tokens.milho.withValues(alpha: 0.24),
                          child: Padding(
                            padding: const EdgeInsets.all(GranaSpacing.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      color: tokens.sobreMilho,
                                    ),
                                    const SizedBox(width: GranaSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        'Atenção à validade das autorizações',
                                        style: textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: tokens.sobreMilho,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: GranaSpacing.sm),
                                for (final conn in expiring)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 4),
                                    child: Text(
                                      _expiryWarningLine(conn, now),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.sobreMilho,
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: GranaSpacing.xs),
                                Text(
                                  'Os dados já sincronizados continuam '
                                  'visíveis com a data da última atualização. '
                                  'Renove a permissão somente leitura pelo '
                                  'Meu Pluggy para manter o extrato em dia.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: tokens.sobreMilho,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                      ],

                      if (_feedbackMessage != null) ...[
                        Card(
                          color: scheme.secondaryContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(GranaSpacing.md),
                            child: Text(
                              _feedbackMessage!,
                              style: TextStyle(
                                color: scheme.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                      ],

                      if (state.isLocalDeviceMode) ...[
                        Card(
                          key: const Key('connections_local_mode_card'),
                          color: scheme.primaryContainer.withValues(
                            alpha: 0.35,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(GranaSpacing.lg),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Contas salvas neste aparelho',
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'No modo local você não precisa de servidor '
                                  'nem Open Finance: cadastre seus bancos ou '
                                  'importe extratos OFX/CSV.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: GranaSpacing.md),
                                for (final bank in state.originalDataset.banks)
                                  ListTile(
                                    minTileHeight: GranaSpacing.alvoDeToque,
                                    contentPadding: EdgeInsets.zero,
                                    leading: CircleAvatar(
                                      radius: 14,
                                      backgroundColor: Color(bank.colorValue),
                                      child: Icon(
                                        Icons.account_balance_outlined,
                                        size: 16,
                                        color: scheme.onPrimary,
                                      ),
                                    ),
                                    title: Text(
                                      bank.name,
                                      style: const TextStyle(
                                        fontFamily: granaBrandFontFamily,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${state.originalDataset.accounts.where((a) => a.bankId == bank.id).length} conta(s) · ${bank.lastSyncedLabel}',
                                      style: const TextStyle(
                                        fontFamily: granaUiFontFamily,
                                      ),
                                    ),
                                    trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                    ),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => BankDetailScreen(
                                          initialBankId: bank.id,
                                        ),
                                      ),
                                    ),
                                  ),
                                const SizedBox(height: GranaSpacing.md),
                                Wrap(
                                  spacing: GranaSpacing.sm,
                                  runSpacing: GranaSpacing.sm,
                                  children: [
                                    FilledButton.icon(
                                      key: const Key(
                                        'connections_add_local_account_button',
                                      ),
                                      onPressed: () =>
                                          showAddLocalAccountSheet(context),
                                      icon: const Icon(
                                        Icons.add_card_outlined,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'Adicionar banco ou cartão',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  const ReceiptsExportScreen(),
                                            ),
                                          ),
                                      icon: const Icon(
                                        Icons.file_upload_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Importar OFX / CSV'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.xl),
                        _StatementAndNfceGuideCard(
                          onOpenReceipts: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ReceiptsExportScreen(),
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                        _BrBankPresetsCard(
                          state: state,
                          onImported: (msg) =>
                              setState(() => _feedbackMessage = msg),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                        _InternalTransfersCard(state: state),
                        const SizedBox(height: GranaSpacing.xl),
                      ],

                      Text(
                        'Bancos conectados',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'A sincronização automática acontece diariamente; '
                        'arraste para baixo para atualizar manualmente.',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: GranaSpacing.md),

                      if (connections.isEmpty)
                        state.isLocalDeviceMode
                            ? _LocalEmptyConnectionsCard(
                                hasLocalAccounts:
                                    state.originalDataset.accounts.isNotEmpty,
                                onAddLocalAccount: () =>
                                    showAddLocalAccountSheet(context),
                                onImportStatement: () =>
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const ReceiptsExportScreen(),
                                      ),
                                    ),
                              )
                            : Card(
                                color: scheme.surfaceContainer,
                                child: const Padding(
                                  padding: EdgeInsets.all(GranaSpacing.lg),
                                  child: Text(
                                    'Nenhum banco conectado ainda. Siga os 3 '
                                    'passos abaixo para conectar suas '
                                    'contas pelo Meu Pluggy.',
                                  ),
                                ),
                              )
                      else
                        for (final conn in connections) ...[
                          _ConnectionCard(
                            connection: conn,
                            now: now,
                            onTap: () {
                              final existsInDataset = state
                                  .originalDataset
                                  .banks
                                  .any((b) => b.id == conn.id);
                              if (!existsInDataset) return;
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      BankDetailScreen(initialBankId: conn.id),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: GranaSpacing.sm),
                        ],

                      const SizedBox(height: GranaSpacing.xl),

                      // Guided 3-step Meu Pluggy flow (RF-12)
                      Card(
                        key: const Key('meu_pluggy_guided_card'),
                        child: Padding(
                          padding: const EdgeInsets.all(GranaSpacing.lg),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.account_balance_outlined,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: GranaSpacing.sm),
                                  Expanded(
                                    child: Text(
                                      'Conectar bancos pelo Meu Pluggy',
                                      style: textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: GranaSpacing.sm),
                              Text(
                                'Conexão 100% somente leitura via Open Finance. '
                                'O GranaPaCá nunca pede a senha do seu banco '
                                'nem tokens bancários.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.lg),
                              const _GuidedStepTile(
                                number: '1',
                                title: 'Conecte seus bancos em meu.pluggy.ai',
                                description:
                                    'Acesse meu.pluggy.ai no navegador e '
                                    'selecione os bancos que deseja acompanhar '
                                    'em modo somente leitura.',
                              ),
                              const SizedBox(height: GranaSpacing.md),
                              const _GuidedStepTile(
                                number: '2',
                                title:
                                    'Autorize a sua instância a ler o Meu Pluggy',
                                description:
                                    'Garanta que a sua instância tenha acesso '
                                    'de leitura ao Meu Pluggy. Se quiser, '
                                    'informe abaixo o ID do item para vincular '
                                    'na hora.',
                              ),
                              const SizedBox(height: GranaSpacing.md),
                              TextField(
                                key: const Key('pluggy_item_id_field'),
                                controller: _itemIdController,
                                decoration: const InputDecoration(
                                  labelText: 'ID do item Pluggy (opcional)',
                                  hintText: 'Ex.: item-aurora-001',
                                  prefixIcon: Icon(Icons.tag_rounded),
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.sm),
                              TextField(
                                key: const Key('pluggy_institution_field'),
                                controller: _institutionController,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Nome da instituição (opcional)',
                                  hintText: 'Ex.: Banco Aurora',
                                  prefixIcon: Icon(
                                    Icons.account_balance_outlined,
                                  ),
                                ),
                              ),
                              const SizedBox(height: GranaSpacing.md),
                              const _GuidedStepTile(
                                number: '3',
                                title: 'Volte aqui e toque em "Já conectei"',
                                description:
                                    'O servidor busca as contas, saldos e '
                                    'transações automaticamente.',
                              ),
                              const SizedBox(height: GranaSpacing.lg),
                              if (_showEmptyChecklist) ...[
                                Card(
                                  key: const Key('empty_sync_checklist'),
                                  color: scheme.surfaceContainer,
                                  child: Padding(
                                    key: _emptyChecklistAnchorKey,
                                    padding: const EdgeInsets.all(
                                      GranaSpacing.lg,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Ainda não encontramos bancos novos',
                                          style: textTheme.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: GranaSpacing.sm),
                                        const Text(
                                          '• Confira se você concluiu a autorização no '
                                          'site meu.pluggy.ai.\n'
                                          '• Verifique se a permissão de leitura da '
                                          'sua instância está ativa no Meu Pluggy.\n'
                                          '• Alguns bancos levam alguns minutos após a '
                                          'primeira conexão — tente tocar em '
                                          '"Já conectei" novamente.',
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: GranaSpacing.md),
                              ],
                              FilledButton.icon(
                                key: const Key(
                                  'connections_already_connected_button',
                                ),
                                onPressed: _syncing
                                    ? null
                                    : () => _handleAlreadyConnected(state),
                                icon: const Icon(Icons.check_rounded),
                                label: Text(
                                  _syncing
                                      ? 'Verificando conexões...'
                                      : 'Já conectei',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (!state.isLocalDeviceMode) ...[
                        const SizedBox(height: GranaSpacing.xl),
                        _StatementAndNfceGuideCard(
                          onOpenReceipts: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ReceiptsExportScreen(),
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                        _BrBankPresetsCard(
                          state: state,
                          onImported: (msg) =>
                              setState(() => _feedbackMessage = msg),
                        ),
                        const SizedBox(height: GranaSpacing.lg),
                        _InternalTransfersCard(state: state),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          ),
        ],
      ),
    );
  }

  String _expiryWarningLine(BankConnectionInfo conn, DateTime now) {
    final days = conn.daysUntilExpiry(now);
    if (conn.status == BankConnectionStatus.expired ||
        (days != null && days <= 0)) {
      return '• ${conn.institutionName}: autorização vencida — renove no Meu Pluggy.';
    }
    if (days != null) {
      return '• ${conn.institutionName}: autorização vence em $days '
          '${days == 1 ? 'dia' : 'dias'}.';
    }
    return '• ${conn.institutionName}: autorização próxima do vencimento.';
  }
}

class _LocalEmptyConnectionsCard extends StatelessWidget {
  const _LocalEmptyConnectionsCard({
    required this.hasLocalAccounts,
    required this.onAddLocalAccount,
    required this.onImportStatement,
  });

  final bool hasLocalAccounts;
  final VoidCallback onAddLocalAccount;
  final VoidCallback onImportStatement;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final title = hasLocalAccounts
        ? 'Sem conexões Open Finance neste aparelho'
        : 'Nenhuma conta cadastrada neste aparelho';
    final description = hasLocalAccounts
        ? 'Você está no modo local. Adicione outra conta local ou importe um '
              'extrato CSV/OFX para manter seus dados em dia. Se quiser '
              'sincronização automática via Open Finance no futuro, basta '
              'migrar para um servidor próprio em Ajustes.'
        : 'Comece adicionando uma conta local ou importando um extrato '
              'CSV/OFX — tudo fica salvo e cifrado só neste celular. Se '
              'quiser sincronização automática via Open Finance no futuro, '
              'migre para um servidor próprio em Ajustes.';

    final addAccountButton = FilledButton.icon(
      key: const Key('connections_empty_add_local_account_button'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(
          GranaSpacing.alvoDeToque,
          GranaSpacing.alvoDeToque,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      onPressed: onAddLocalAccount,
      icon: const Icon(Icons.add_card_outlined, size: 18),
      label: Semantics(
        hint:
            'Abre o formulário para cadastrar uma conta ou cartão salvo neste '
            'aparelho.',
        child: const Text(
          'Adicionar conta local',
          softWrap: true,
          textAlign: TextAlign.center,
        ),
      ),
    );

    final importStatementButton = OutlinedButton.icon(
      key: const Key('connections_empty_import_statement_button'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(
          GranaSpacing.alvoDeToque,
          GranaSpacing.alvoDeToque,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        foregroundColor: scheme.onSurface,
      ).copyWith(
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return BorderSide(color: scheme.primary, width: 2.4);
          }
          return BorderSide(
            color: scheme.outline,
            width: tokens.highContrast ? 1.6 : 1.0,
          );
        }),
      ),
      onPressed: onImportStatement,
      icon: const Icon(Icons.file_upload_outlined, size: 18),
      label: Semantics(
        hint: 'Abre a tela para importar extratos bancários em CSV ou OFX.',
        child: const Text(
          'Importar extrato CSV/OFX',
          softWrap: true,
          textAlign: TextAlign.center,
        ),
      ),
    );

    return Card(
      key: const Key('connections_local_empty_cta_card'),
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 22,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(width: GranaSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PRIMEIRO PASSO · MODO LOCAL',
                        style: granaSectionEyebrowStyle(scheme),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        style: textTheme.titleSmall?.copyWith(
                          fontFamily: granaBrandFontFamily,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: GranaSpacing.sm),
            Text(
              description,
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 13,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            LayoutBuilder(
              builder: (context, constraints) {
                final scaledFont = MediaQuery.textScalerOf(context).scale(14);
                final stackVertically =
                    constraints.maxWidth < 460 || scaledFont > 20;
                if (stackVertically) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      addAccountButton,
                      const SizedBox(height: GranaSpacing.sm),
                      importStatementButton,
                    ],
                  );
                }
                return Wrap(
                  spacing: GranaSpacing.sm,
                  runSpacing: GranaSpacing.sm,
                  children: [addAccountButton, importStatementButton],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.connection,
    required this.now,
    required this.onTap,
  });

  final BankConnectionInfo connection;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final (Color badgeBg, Color badgeFg, IconData badgeIcon) =
        switch (connection.status) {
          BankConnectionStatus.upToDate => (
            tokens.mata.withValues(alpha: 0.14),
            tokens.mata,
            Icons.check_circle_outline_rounded,
          ),
          BankConnectionStatus.delayed => (
            tokens.milho.withValues(alpha: 0.25),
            tokens.sobreMilho,
            Icons.schedule_rounded,
          ),
          BankConnectionStatus.error => (
            scheme.errorContainer,
            scheme.onErrorContainer,
            Icons.error_outline_rounded,
          ),
          BankConnectionStatus.expired => (
            scheme.errorContainer,
            scheme.onErrorContainer,
            Icons.event_busy_outlined,
          ),
        };

    final syncText = connection.lastSyncedAt == null
        ? 'Ainda não sincronizado'
        : 'Última sincronização: ${formatFullDateTime(connection.lastSyncedAt!)}';

    final days = connection.daysUntilExpiry(now);
    final String? consentText;
    if (connection.consentExpiresAt == null) {
      consentText = null;
    } else if (connection.status == BankConnectionStatus.expired ||
        (days != null && days <= 0)) {
      consentText =
          'Autorização vencida em ${formatFullDate(connection.consentExpiresAt!)} '
          '· dados anteriores preservados';
    } else if (days != null && days <= 30) {
      consentText =
          'Autorização vence em $days ${days == 1 ? 'dia' : 'dias'} '
          '(${formatFullDate(connection.consentExpiresAt!)})';
    } else {
      consentText =
          'Autorização válida até ${formatFullDate(connection.consentExpiresAt!)}';
    }

    return Card(
      key: Key('connection_card_${connection.id}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(GranaRadius.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(GranaSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 6,
                height: 54,
                decoration: BoxDecoration(
                  color: Color(connection.colorValue),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: GranaSpacing.md),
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
                          connection.institutionName,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(
                              GranaRadius.chip,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(badgeIcon, size: 14, color: badgeFg),
                              const SizedBox(width: 4),
                              Text(
                                connection.status.label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: badgeFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      syncText,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (consentText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        consentText,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: connection.needsRenewalWarning(now)
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: connection.needsRenewalWarning(now)
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (connection.status == BankConnectionStatus.error) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Os dados sincronizados anteriormente continuam '
                        'disponíveis. Tente sincronizar novamente ou reconectar '
                        'pelo Meu Pluggy.',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatementAndNfceGuideCard extends StatelessWidget {
  const _StatementAndNfceGuideCard({required this.onOpenReceipts});

  final VoidCallback onOpenReceipts;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;

    return Card(
      key: const Key('connections_statement_download_guide'),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'GUIA PASSO A PASSO · EXTRATO DO BANCO',
              style: granaSectionEyebrowStyle(scheme, color: scheme.primary),
            ),
            const SizedBox(height: 2),
            Text(
              'Como baixar o extrato (CSV ou OFX) no app do banco',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Você traz seus gastos sem passar a senha do seu banco. '
              'Baixe o arquivo no aplicativo ou site do banco e cole aqui.',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 13,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.lg),
            const _GuidedStepTile(
              number: '1',
              title: 'Abra o extrato ou a fatura no app do banco',
              description:
                  'Entre no aplicativo ou site do seu banco e vá em Conta > '
                  'Extrato ou Cartão > Fatura do mês.',
            ),
            const SizedBox(height: GranaSpacing.md),
            const _GuidedStepTile(
              number: '2',
              title: 'Toque em Exportar, Baixar ou Compartilhar',
              description:
                  'Escolha o período desejado (por exemplo, este mês ou os '
                  'últimos 30 dias) e toque na opção de exportar o extrato.',
            ),
            const SizedBox(height: GranaSpacing.md),
            const _GuidedStepTile(
              number: '3',
              title: 'Prefira o formato OFX (ou CSV)',
              description:
                  'Se o banco oferecer OFX, escolha OFX — ele já traz datas e '
                  'valores prontos. Se só existir CSV, baixe o CSV mesmo.',
            ),
            const SizedBox(height: GranaSpacing.md),
            const _GuidedStepTile(
              number: '4',
              title: 'Copie o texto e cole no banco abaixo',
              description:
                  'Abra o arquivo salvo no celular, copie o conteúdo e toque em '
                  '"Colar extrato" nos presets brasileiros logo abaixo.',
            ),
            const Divider(height: 28),
            Container(
              key: const Key('connections_nfce_qr_mini_guide'),
              padding: const EdgeInsets.all(GranaSpacing.md),
              decoration: BoxDecoration(
                color: isDark
                    ? scheme.surfaceContainerHighest.withValues(alpha: 0.45)
                    : scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(GranaRadius.field),
                border: Border.fromBorderSide(granaLuxuryBorderSide(scheme)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: GranaSpacing.sm),
                      Expanded(
                        child: Text(
                          'Como ler QR Code de NFC-e (cupom fiscal)',
                          style: textTheme.titleSmall?.copyWith(
                            fontFamily: granaBrandFontFamily,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '1. Aponte a câmera do celular para o QR Code no rodapé da '
                    'notinha e copie o endereço (URL) que aparecer.\n'
                    '2. Toque no botão abaixo para abrir Comprovantes e NFC-e, '
                    'cole o link (ou XML) e divida os itens por categoria em '
                    'segundos.',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 12.5,
                      height: 1.42,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.md),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      key: const Key('connections_open_import_nfce_button'),
                      onPressed: onOpenReceipts,
                      icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                      label: const Text('Abrir guia e leitor de NFC-e'),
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

class _GuidedStepTile extends StatelessWidget {
  const _GuidedStepTile({
    required this.number,
    required this.title,
    required this.description,
  });

  final String number;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: 'Passo $number: $title. $description',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: scheme.primaryContainer,
              child: Text(
                number,
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(width: GranaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 13,
                      height: 1.38,
                      color: scheme.onSurfaceVariant,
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

class _BrBankPresetsCard extends StatefulWidget {
  const _BrBankPresetsCard({
    required this.state,
    required this.onImported,
  });

  final AppState state;
  final ValueChanged<String> onImported;

  @override
  State<_BrBankPresetsCard> createState() => _BrBankPresetsCardState();
}

class _BrBankPresetsCardState extends State<_BrBankPresetsCard> {
  BrBankPreset _selectedPreset = brBankPresets.first;

  Future<void> _openPresetImportDialog({bool preloadSample = false}) {
    final messenger = ScaffoldMessenger.of(context);
    return showDialog<void>(
      context: context,
      builder: (_) => _BrPresetImportDialog(
        state: widget.state,
        preset: _selectedPreset,
        initialText: preloadSample ? _selectedPreset.sampleCsv : '',
        messenger: messenger,
        onImported: widget.onImported,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('br_bank_presets_section'),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'IMPORTAÇÃO RÁPIDA · 9 BANCOS BR',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Presets brasileiros (CSV e OFX)',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Escolha seu banco para importar extratos CSV (";" ou ",", '
              'cabeçalhos institucionais, Crédito/Débito separados ou faturas) '
              'e arquivos OFX sem configurar colunas manualmente.',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in brBankPresets)
                  ChoiceChip(
                    key: Key('br_preset_chip_${preset.bankCode}'),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 10,
                    ),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 20,
                      ),
                      child: Center(
                        widthFactor: 1.0,
                        heightFactor: 1.0,
                        child: Semantics(
                          label:
                              'Selecionar formato de extrato ${preset.institutionName}',
                          excludeSemantics: true,
                          child: Text(
                            preset.shortLabel,
                            style: const TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    selected: _selectedPreset.bankCode == preset.bankCode,
                    onSelected: (_) => setState(() => _selectedPreset = preset),
                  ),
              ],
            ),
            const SizedBox(height: GranaSpacing.md),
            Text(
              '${_selectedPreset.institutionName} (cód. ${_selectedPreset.bankCode}) · '
              '${_selectedPreset.supportedFormatsLabel}',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            Wrap(
              spacing: GranaSpacing.sm,
              runSpacing: GranaSpacing.sm,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('br_preset_open_dialog_button'),
                  onPressed: () => _openPresetImportDialog(),
                  icon: const Icon(Icons.file_upload_outlined, size: 18),
                  label: Text('Colar extrato ${_selectedPreset.shortLabel}'),
                ),
                OutlinedButton.icon(
                  key: const Key('br_preset_load_sample_button'),
                  onPressed: () =>
                      _openPresetImportDialog(preloadSample: true),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Carregar exemplo'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BrPresetImportDialog extends StatefulWidget {
  const _BrPresetImportDialog({
    required this.state,
    required this.preset,
    required this.initialText,
    required this.messenger,
    required this.onImported,
  });

  final AppState state;
  final BrBankPreset preset;
  final String initialText;
  final ScaffoldMessengerState messenger;
  final ValueChanged<String> onImported;

  @override
  State<_BrPresetImportDialog> createState() => _BrPresetImportDialogState();
}

class _BrPresetImportDialogState extends State<_BrPresetImportDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  bool _importing = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final payload = _controller.text.trim();
    if (payload.isEmpty) {
      setState(() {
        _error =
            'Cole o conteúdo CSV ou OFX do ${widget.preset.institutionName}.';
      });
      return;
    }
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final outcome = await widget.state.importBrBankPresetStatement(
        preset: widget.preset,
        content: payload,
      );
      if (!mounted) return;
      if (outcome.parsed.transactions.isEmpty) {
        setState(() {
          _error =
              'Nenhuma linha reconhecida no formato '
              '${widget.preset.supportedFormatsLabel}.';
        });
        return;
      }
      final msg =
          '${outcome.importedCount} lançamento(s) importado(s) em '
          '${outcome.account.name} (${widget.preset.institutionName}).';
      Navigator.of(context).pop();
      widget.onImported(msg);
      widget.messenger.showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Importar ${widget.preset.institutionName}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Formato suportado: ${widget.preset.supportedFormatsLabel}',
                style: const TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: GranaSpacing.xs),
              Text(
                'Dica: no app ou site do ${widget.preset.institutionName}, '
                'exporte o extrato em OFX ou CSV, abra o arquivo, copie todo '
                'o conteúdo e cole abaixo.',
                style: TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('br_preset_statement_field'),
                controller: _controller,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: 'Conteúdo CSV ou OFX',
                  errorText: _error,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _importing ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          key: const Key('br_preset_import_button'),
          onPressed: _importing ? null : _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text(_importing ? 'Importando...' : 'Importar agora'),
        ),
      ],
    );
  }
}

class _InternalTransfersCard extends StatelessWidget {
  const _InternalTransfersCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final overview = state.internalTransfersOverview;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('internal_transfers_section'),
      child: Padding(
        padding: const EdgeInsets.all(GranaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'NEUTRALIZAÇÃO AUTOMÁTICA',
              style: granaSectionEyebrowStyle(scheme),
            ),
            const SizedBox(height: 2),
            Text(
              'Transferências entre contas próprias',
              style: textTheme.titleMedium?.copyWith(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Movimentações entre suas próprias contas (janela de ±3 dias e '
              'sinais opostos) ficam neutras e não inflam receitas nem gastos.',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 12.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: GranaSpacing.md),
            Wrap(
              spacing: GranaSpacing.lg,
              runSpacing: GranaSpacing.sm,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pares vinculados: ${overview.linkedCount}',
                      style: const TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 2,
                      children: [
                        Text(
                          'Saídas neutras: ',
                          style: TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        MoneyText(
                          cents: overview.neutralizedOutflowCents,
                          hideValues: state.hideValues,
                          style: tokens.valorLinha.copyWith(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sugestões (±3 dias): ${overview.candidatesCount}',
                      style: const TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 2,
                      children: [
                        Text(
                          'Entradas neutras: ',
                          style: TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        MoneyText(
                          cents: overview.neutralizedInflowCents,
                          hideValues: state.hideValues,
                          style: tokens.valorLinha.copyWith(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            if (overview.candidates.isNotEmpty) ...[
              const Divider(height: 22),
              Text(
                'Possíveis transferências detectadas',
                style: textTheme.labelLarge?.copyWith(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final cand in overview.candidates)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(GranaSpacing.md),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(GranaRadius.card),
                    border: Border.all(
                      color: tokens.milho.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              cand.inflow != null
                                  ? '${cand.outflow.accountName} · ${cand.inflow!.accountName}'
                                  : cand.outflow.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          MoneyText(
                            cents: cand.amountCents,
                            hideValues: state.hideValues,
                            style: tokens.valorLinha.copyWith(fontSize: 13),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        maskCurrencyText(cand.reason, state.hideValues),
                        semanticsLabel: maskedSemanticsLabel(
                          cand.reason,
                          state.hideValues,
                        ),
                        style: TextStyle(
                          fontFamily: granaUiFontFamily,
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          key: Key('link_transfer_${cand.candidateKey}'),
                          onPressed: () {
                            state.linkTransferCandidate(cand);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Transferência entre contas próprias vinculada e neutralizada.',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.link_rounded, size: 16),
                          label: Text(
                            cand.isPair
                                ? 'Vincular par neutro'
                                : 'Marcar conta própria',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (overview.linkedPairs.isNotEmpty) ...[
              const Divider(height: 22),
              Text(
                'Pares já neutralizados',
                style: textTheme.labelLarge?.copyWith(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              for (final pair in overview.linkedPairs.take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${pair.outflow.accountName} · ${pair.inflow.accountName} '
                          '(${pair.linkedAt})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      MoneyText(
                        cents: pair.amountCents,
                        hideValues: state.hideValues,
                        style: tokens.valorLinha.copyWith(fontSize: 12.5),
                      ),
                      IconButton(
                        key: Key('unlink_transfer_${pair.linkId}'),
                        tooltip: 'Desvincular par',
                        constraints: const BoxConstraints(
                          minWidth: GranaSpacing.alvoDeToque,
                          minHeight: GranaSpacing.alvoDeToque,
                        ),
                        onPressed: () => state.unlinkTransferPair(pair.linkId),
                        icon: const Icon(Icons.link_off_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
