import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../theme/pacoca_mascot.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_guide_widgets.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import 'alerts_screen.dart';
import 'assistant_screen.dart';
import 'cash_entry_sheet.dart';
import 'connections_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'local_account_sheet.dart';
import 'onboarding_screen.dart';
import 'receipts_export_screen.dart';
import 'review_queue_screen.dart';
import 'rules_screen.dart';
import 'settings_screen.dart';
import 'spending_screen.dart';

typedef _PacocaDragState = ({bool dragging, bool overDismiss});

class _SelectTabIntent extends Intent {
  const _SelectTabIntent(this.index);

  final int index;
}

class _FocusExtratoSearchIntent extends Intent {
  const _FocusExtratoSearchIntent();
}

class _NewEntryIntent extends Intent {
  const _NewEntryIntent();
}

class _EscapeOverlayIntent extends Intent {
  const _EscapeOverlayIntent();
}

class _GuardedCallbackAction<T extends Intent> extends Action<T> {
  _GuardedCallbackAction({
    required this.isEnabledCallback,
    required this.onInvokeCallback,
  });

  final bool Function() isEnabledCallback;
  final void Function(T intent) onInvokeCallback;

  @override
  bool isEnabled(T intent) => isEnabledCallback();

  @override
  Object? invoke(T intent) {
    onInvokeCallback(intent);
    return null;
  }
}

/// Responsive application shell with DemoBanner / OfflineBanner,
/// MeuKanto-inspired floating pill dock (mobile) / NavigationRail (desktop),
/// Iconsax-styled Linear/Bold icons, hide-values toggle, quick actions sheet,
/// and alerts badge.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final GlobalKey _centerActionOrbKey = GlobalKey();
  final FocusNode _shellFocusNode = FocusNode(
    debugLabel: 'app_shell_shortcuts',
    skipTraversal: true,
  );
  final ValueNotifier<_PacocaDragState> _pacocaDragNotifier =
      ValueNotifier<_PacocaDragState>((dragging: false, overDismiss: false));

  @override
  void dispose() {
    _shellFocusNode.dispose();
    _pacocaDragNotifier.dispose();
    super.dispose();
  }

  static const _titles = [
    'GranaPaCá',
    'Extrato',
    'Gastos',
    'Paçoca',
    'Configurações',
  ];

  static const _navItems = [
    (kind: TocaIconKind.home, label: 'Início'),
    (kind: TocaIconKind.wallet, label: 'Extrato'),
    (kind: TocaIconKind.analytics, label: 'Gastos'),
    (kind: TocaIconKind.sparkle, label: 'Paçoca'),
    (kind: TocaIconKind.settings, label: 'Ajustes'),
  ];

  Widget _tabBody(int index) {
    switch (index) {
      case 0:
        return const HomeScreen();
      case 1:
        return const HistoryScreen();
      case 2:
        return const SpendingScreen();
      case 3:
        return const AssistantScreen();
      case 4:
        return const SettingsScreen();
      default:
        return const HomeScreen();
    }
  }

  Future<void> _showQuickActions(BuildContext context, AppState state) {
    final pendingGroups = state.reviewQueueGroups.length;
    final pendingOutbox = state.pendingOutboxCount;
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

    Widget buildActionTile({
      Key? key,
      required Widget icon,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
      bool accent = false,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: GranaSpacing.lg,
          vertical: 4,
        ),
        child: Material(
          color: isDark ? scheme.surfaceContainerLow : Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: accent
                      ? scheme.primary.withValues(alpha: 0.35)
                      : scheme.outlineVariant.withValues(
                          alpha: isDark ? 0.85 : 0.65,
                        ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: accent
                          ? scheme.primary.withValues(alpha: 0.14)
                          : (isDark
                                ? scheme.surfaceContainerHighest
                                : scheme.surfaceContainer),
                      shape: BoxShape.circle,
                    ),
                    child: Center(child: icon),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: isDark ? scheme.surfaceContainerLow : scheme.surface,
      builder: (sheetContext) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: GranaSpacing.xl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GranaSpacing.lg,
              0,
              GranaSpacing.lg,
              GranaSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ATALHOS',
                  style: granaSectionEyebrowStyle(scheme),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ações rápidas',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontFamily: granaBrandFontFamily,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          buildActionTile(
            key: const Key('quick_action_cash_entry'),
            accent: true,
            icon: TocaIcon(
              TocaIconKind.plus,
              size: 20,
              color: scheme.primary,
            ),
            title: state.isLocalDeviceMode
                ? 'Lançar gasto ou receita'
                : 'Lançar gasto em dinheiro',
            subtitle: state.isLocalDeviceMode
                ? 'Dinheiro, Pix, débito, crédito ou boleto em qualquer conta local'
                : pendingOutbox > 0
                ? '$pendingOutbox lançamento(s) na fila offline'
                : 'Registro rápido em dinheiro físico (funciona offline)',
            onTap: () {
              Navigator.of(sheetContext).pop();
              showCashEntrySheet(context);
            },
          ),
          if (state.isLocalDeviceMode)
            buildActionTile(
              key: const Key('quick_action_add_local_account'),
              icon: TocaIcon(
                TocaIconKind.wallet,
                size: 20,
                color: scheme.onSurface,
              ),
              title: 'Adicionar banco, conta ou cartão',
              subtitle: 'Cadastre bancos e cartões em 2 toques (salvo cifrado)',
              onTap: () {
                Navigator.of(sheetContext).pop();
                showAddLocalAccountSheet(context);
              },
            ),
          buildActionTile(
            key: const Key('quick_action_nfce'),
            icon: TocaIcon(
              TocaIconKind.scan,
              size: 20,
              color: scheme.onSurface,
            ),
            title: 'Ler nota fiscal (NFC-e)',
            subtitle: 'Colar XML ou QR Code da SEFAZ para dividir itens',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReceiptsExportScreen(),
                ),
              );
            },
          ),
          buildActionTile(
            key: const Key('quick_action_review_queue'),
            icon: TocaIcon(
              TocaIconKind.checklist,
              size: 20,
              color: scheme.onSurface,
            ),
            title: 'A revisar',
            subtitle: pendingGroups == 0
                ? 'Tudo classificado'
                : '$pendingGroups estabelecimento(s) sem categoria',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReviewQueueScreen(),
                ),
              );
            },
          ),
          buildActionTile(
            icon: TocaIcon(
              TocaIconKind.settings,
              size: 20,
              color: scheme.onSurface,
            ),
            title: 'Configurar perfil e regras iniciais',
            subtitle: 'Ocupação, casa e transporte',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OnboardingScreen(profileOnly: true),
                ),
              );
            },
          ),
          buildActionTile(
            icon: Icon(
              Icons.rule_outlined,
              size: 20,
              color: scheme.onSurface,
            ),
            title: 'Gerenciar regras',
            subtitle: 'Ativar, desativar ou excluir regras',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const RulesScreen()),
              );
            },
          ),
          buildActionTile(
            key: const Key('quick_action_connections'),
            icon: TocaIcon(
              TocaIconKind.wallet,
              size: 20,
              color: scheme.onSurface,
            ),
            title: state.isLocalDeviceMode
                ? 'Contas locais e Open Finance'
                : 'Conexões bancárias (Meu Pluggy)',
            subtitle: state.isDemoMode
                ? 'Ver status e passo a passo de conexão'
                : state.isLocalDeviceMode
                ? 'Gerenciar contas locais ou importar extratos'
                : 'Gerenciar bancos, status e sincronização',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ConnectionsScreen(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  static const Map<ShortcutActivator, Intent> _shellShortcuts = {
    SingleActivator(LogicalKeyboardKey.digit1, includeRepeats: false):
        _SelectTabIntent(0),
    SingleActivator(LogicalKeyboardKey.numpad1, includeRepeats: false):
        _SelectTabIntent(0),
    SingleActivator(LogicalKeyboardKey.digit2, includeRepeats: false):
        _SelectTabIntent(1),
    SingleActivator(LogicalKeyboardKey.numpad2, includeRepeats: false):
        _SelectTabIntent(1),
    SingleActivator(LogicalKeyboardKey.digit3, includeRepeats: false):
        _SelectTabIntent(2),
    SingleActivator(LogicalKeyboardKey.numpad3, includeRepeats: false):
        _SelectTabIntent(2),
    SingleActivator(LogicalKeyboardKey.digit4, includeRepeats: false):
        _SelectTabIntent(3),
    SingleActivator(LogicalKeyboardKey.numpad4, includeRepeats: false):
        _SelectTabIntent(3),
    SingleActivator(LogicalKeyboardKey.digit5, includeRepeats: false):
        _SelectTabIntent(4),
    SingleActivator(LogicalKeyboardKey.numpad5, includeRepeats: false):
        _SelectTabIntent(4),
    SingleActivator(LogicalKeyboardKey.slash, includeRepeats: false):
        _FocusExtratoSearchIntent(),
    SingleActivator(LogicalKeyboardKey.numpadDivide, includeRepeats: false):
        _FocusExtratoSearchIntent(),
    CharacterActivator('/', includeRepeats: false):
        _FocusExtratoSearchIntent(),
    SingleActivator(LogicalKeyboardKey.keyN, includeRepeats: false):
        _NewEntryIntent(),
    SingleActivator(
      LogicalKeyboardKey.keyN,
      shift: true,
      includeRepeats: false,
    ): _NewEntryIntent(),
    SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
        _EscapeOverlayIntent(),
  };

  bool get _isTextInputFocused {
    final primaryContext = FocusManager.instance.primaryFocus?.context;
    if (primaryContext == null || !primaryContext.mounted) return false;
    if (primaryContext.widget is EditableText) return true;
    return primaryContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool get _isCurrentRouteActive =>
      mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  bool _canRunNavigationShortcut(AppState state) =>
      _isCurrentRouteActive && !state.appLock.isLocked && !_isTextInputFocused;

  static FocusNode? _findEditableFocusNode(Element root) {
    FocusNode? found;
    void visit(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if (widget is EditableText) {
        found = widget.focusNode;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  static bool _requestHistorySearchFocus(Element root) {
    FocusNode? targetNode;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is TextField &&
          widget.key == const Key('history_search_field')) {
        final node = widget.focusNode ?? _findEditableFocusNode(element);
        if (node != null && node.canRequestFocus) {
          targetNode = node;
        }
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    if (targetNode == null) return false;
    targetNode!.requestFocus();
    return true;
  }

  void _focusHistorySearch(AppState state) {
    if (state.selectedTab == 1) {
      final root = context;
      if (root is Element) {
        _requestHistorySearchFocus(root);
      }
      return;
    }
    state.selectTab(1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isCurrentRouteActive || state.appLock.isLocked) return;
      final root = context;
      if (root is Element) {
        _requestHistorySearchFocus(root);
      }
    });
  }

  void _handleEscape() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.maybePop();
      return;
    }
    if (_isTextInputFocused) {
      _shellFocusNode.requestFocus();
    }
  }

  Future<void> _openScreenHelp(BuildContext context, AppState state) =>
      showTocaScreenHelpSheet(
        context: context,
        currentTabIndex: state.selectedTab,
        highContrast: state.highContrast,
        textScaleFactor: state.textScaleFactor,
        reduceAnimations: state.reduceAnimations,
        onHighContrastChanged: state.setHighContrast,
        onTextScaleChanged: state.setTextScaleFactor,
        onReduceAnimationsChanged: state.setReduceAnimations,
        onSelectTab: state.selectTab,
        onCompleteOrSkipTour: () => state.setGuideTourCompleted(true),
      );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final selected = state.selectedTab.clamp(0, _titles.length - 1);
    final unread = state.unreadAlertCount;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;
        final isWide = constraints.maxWidth >= 1000;

        final bodyContent = Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: GranaSpacing.maxContentWidth,
            ),
            child: _TabTransitionSwitcher(
              selectedIndex: selected,
              child: KeyedSubtree(
                key: ValueKey<int>(selected),
                child: _tabBody(selected),
              ),
            ),
          ),
        );

        final railDestinations = [
          for (final item in _navItems)
            NavigationRailDestination(
              icon: TocaIcon(
                item.kind,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
              selectedIcon: TocaIcon(
                item.kind,
                size: 22,
                filled: true,
                color: granaOnAccentColor(context),
                cutoutColor: tokens.accentPillEnd,
              ),
              label: Text(
                item.label,
                style: const TextStyle(
                  fontFamily: granaUiFontFamily,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ];

        final mediaPadding = MediaQuery.paddingOf(context);
        final topParkingClearance = mediaPadding.top + 62.0;
        final bottomParkingClearance =
            mediaPadding.bottom + (state.dockCompactIcons ? 80.0 : 90.0);

        final scaffold = Scaffold(
          backgroundColor: Colors.transparent,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(62),
            child: _MagneticFocusBlur(
              listenable: _pacocaDragNotifier,
              maxSigma: 2.2,
              fadeTo: 0.90,
              child: AppBar(
                backgroundColor: Colors.transparent,
                toolbarHeight: 62,
            title: TocaEntrance(
              delayMs: 0,
              durationMs: 420,
              slideY: -10,
              beginScale: 0.94,
              child: AnimatedSwitcher(
                duration: GranaMotion.duration(
                  context,
                  const Duration(milliseconds: 260),
                ),
                reverseDuration: GranaMotion.duration(
                  context,
                  const Duration(milliseconds: 110),
                ),
                switchInCurve: GranaMotion.silkyOut,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.16),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: selected == 0
                    ? const Align(
                        key: ValueKey<String>('shell_title_logo'),
                        alignment: Alignment.centerLeft,
                        child: GranaPacaLogo(compact: true),
                      )
                    : Align(
                        key: ValueKey<String>(_titles[selected]),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _titles[selected],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
              ),
            ),
            actions: [
              TocaEntrance(
                delayMs: 55,
                durationMs: 420,
                slideY: -8,
                beginScale: 0.82,
                curve: GranaMotion.springSettle,
                child: TocaCircleActionButton(
                  buttonKey: const Key('toggle_hide_values'),
                  tooltip: state.hideValues
                      ? 'Mostrar valores'
                      : 'Esconder valores',
                  onPressed: state.toggleHideValues,
                  icon: AnimatedSwitcher(
                    duration: GranaMotion.duration(context, GranaMotion.fast),
                    transitionBuilder: (child, anim) =>
                        ScaleTransition(scale: anim, child: child),
                    child: TocaIcon(
                      state.hideValues
                          ? TocaIconKind.eyeOff
                          : TocaIconKind.eye,
                      key: ValueKey<bool>(state.hideValues),
                      size: 19,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: GranaSpacing.xs + 2),
              TocaEntrance(
                delayMs: 110,
                durationMs: 420,
                slideY: -8,
                beginScale: 0.82,
                curve: GranaMotion.springSettle,
                child: TocaCircleActionButton(
                  buttonKey: const Key('alerts_button'),
                  tooltip: unread > 0
                      ? 'Alertas ($unread não lidos)'
                      : 'Alertas',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AlertsScreen(),
                    ),
                  ),
                  icon: Badge.count(
                    count: unread,
                    isLabelVisible: unread > 0,
                    child: TocaIcon(
                      TocaIconKind.bell,
                      size: 19,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: GranaSpacing.xs),
              TocaEntrance(
                delayMs: 135,
                durationMs: 420,
                slideY: -8,
                beginScale: 0.82,
                curve: GranaMotion.springSettle,
                child: Semantics(
                  button: true,
                  label: 'Ajuda da tela ${_navItems[selected].label}',
                  onTap: () => _openScreenHelp(context, state),
                  child: ExcludeSemantics(
                    child: GranaFocusRing(
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      builder: (context, _, onFocusChange) => Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onFocusChange: onFocusChange,
                        child: IconButton(
                          key: const Key('shell_help_button'),
                          tooltip: 'Ajuda da tela',
                          onPressed: () => _openScreenHelp(context, state),
                          constraints: const BoxConstraints.tightFor(
                            width: GranaSpacing.alvoDeToque,
                            height: GranaSpacing.alvoDeToque,
                          ),
                          padding: EdgeInsets.zero,
                          icon: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: tokens.highContrast
                                  ? scheme.surfaceContainerLow
                                  : (isDark
                                        ? Colors.white.withValues(alpha: 0.075)
                                        : Colors.white),
                              border: Border.all(
                                color: tokens.highContrast
                                    ? scheme.outline
                                    : (isDark
                                          ? Colors.white.withValues(alpha: 0.11)
                                          : Colors.black.withValues(
                                              alpha: 0.055,
                                            )),
                                width: tokens.highContrast ? 1.5 : 1.0,
                              ),
                            ),
                            child: Icon(
                              Icons.help_outline_rounded,
                              size: 19,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (isCompact && !state.floatingPacocaEnabled) ...[
                const SizedBox(width: GranaSpacing.xs + 2),
                TocaEntrance(
                  delayMs: 155,
                  durationMs: 440,
                  slideY: -8,
                  beginScale: 0.76,
                  curve: Curves.easeOutBack,
                  child: _HeaderPacocaButton(
                    pendingCount: state.pendingAssistantSuggestions.length,
                    onPressed: () => openPacocaAssistant(context, state),
                  ),
                ),
              ],
              const SizedBox(width: GranaSpacing.md),
            ],
          ),
            ),
          ),
          body: _MagneticFocusBlur(
            blurKey: const Key('pacoca_magnetic_blur_layer'),
            listenable: _pacocaDragNotifier,
            maxSigma: 2.2,
            fadeTo: 0.90,
            child: Column(
            children: [
              if (state.isDemoMode)
                TocaEntrance(
                  delayMs: 40,
                  durationMs: 400,
                  slideY: -10,
                  beginScale: 0.97,
                  child: DemoBanner(
                    onExploreGuide: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const OnboardingScreen(profileOnly: false),
                      ),
                    ),
                  ),
                )
              else if (state.isServerMode && state.isOffline)
                TocaEntrance(
                  delayMs: 40,
                  durationMs: 400,
                  slideY: -10,
                  beginScale: 0.97,
                  child: OfflineBanner(
                    lastSyncedAt: state.lastSyncedAt,
                    onRetry: state.syncFromServer,
                  ),
                ),
              if (state.sessionClearedNotice != null)
                Material(
                  key: const Key('shell_lockout_notice'),
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GranaSpacing.lg,
                      vertical: GranaSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: GranaSpacing.sm),
                        Expanded(
                          child: Text(
                            state.sessionClearedNotice!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Fechar aviso',
                          onPressed: state.clearSessionClearedNotice,
                          icon: Icon(
                            Icons.close,
                            size: 18,
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (state.lastMutationError != null)
                Material(
                  key: const Key('shell_mutation_error_banner'),
                  color: scheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GranaSpacing.lg,
                      vertical: GranaSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: scheme.onErrorContainer,
                        ),
                        const SizedBox(width: GranaSpacing.sm),
                        Expanded(
                          child: Text(
                            state.lastMutationError!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('shell_mutation_error_dismiss'),
                          tooltip: 'Fechar erro',
                          onPressed: state.clearLastMutationError,
                          icon: Icon(
                            Icons.close,
                            size: 18,
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: isCompact
                    ? bodyContent
                    : Row(
                        children: [
                          NavigationRail(
                            extended: isWide && !state.dockCompactIcons,
                            backgroundColor: isDark
                                ? scheme.surfaceContainerLow
                                : scheme.surfaceContainerLowest,
                            indicatorColor: tokens.accentPillEnd,
                            indicatorShape: const StadiumBorder(),
                            selectedLabelTextStyle: TextStyle(
                              fontFamily: granaUiFontFamily,
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                            unselectedLabelTextStyle: TextStyle(
                              fontFamily: granaUiFontFamily,
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                            labelType: state.dockCompactIcons
                                ? NavigationRailLabelType.none
                                : (isWide
                                      ? NavigationRailLabelType.none
                                      : NavigationRailLabelType.all),
                            selectedIndex: selected,
                            onDestinationSelected: state.selectTab,
                            leading: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: GranaSpacing.sm,
                              ),
                              child: FloatingActionButton(
                                heroTag: 'rail_quick_actions',
                                backgroundColor: tokens.accentPillEnd,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: const CircleBorder(),
                                tooltip: 'Ações rápidas',
                                onPressed: () =>
                                    _showQuickActions(context, state),
                                child: const TocaIcon(
                                  TocaIconKind.plus,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            destinations: railDestinations,
                          ),
                          VerticalDivider(
                            width: 1,
                            color: scheme.outlineVariant,
                          ),
                          Expanded(child: bodyContent),
                        ],
                      ),
              ),
            ],
          ),
          ),
          bottomNavigationBar: isCompact
              ? _MeuKantoFloatingDock(
                  selectedTabIndex: selected,
                  dockActionStyle: state.dockActionStyle,
                  compactIcons: state.dockCompactIcons,
                  centerOrbKey: _centerActionOrbKey,
                  dragStateListenable: _pacocaDragNotifier,
                  onSelectedTab: state.selectTab,
                  onQuickActions: () => _showQuickActions(context, state),
                )
              : null,
        );

        final shellContent = TocaAmbientBackdrop(
          child: isCompact
              ? _DraggablePacocaOverlay(
                  selectedTabIndex: selected,
                  showFloatingPacoca:
                      state.floatingPacocaEnabled &&
                      selected != 3 &&
                      selected != 4,
                  pendingCount: state.pendingAssistantSuggestions.length,
                  topParkingClearance: topParkingClearance,
                  bottomParkingClearance: bottomParkingClearance,
                  dismissTargetKey: _centerActionOrbKey,
                  dragStateNotifier: _pacocaDragNotifier,
                  onOpenPacoca: () => openPacocaAssistant(context, state),
                  onDismissFloatingPacoca: () {
                    state.setFloatingPacocaEnabled(false);
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: const Text(
                            'Paçoca flutuante desativada · atalho fixado no topo.',
                          ),
                          action: SnackBarAction(
                            label: 'Desfazer',
                            onPressed: () =>
                                state.setFloatingPacocaEnabled(true),
                          ),
                        ),
                      );
                  },
                  child: scaffold,
                )
              : scaffold,
        );

        final isLocked = state.appLock.isLocked;
        return PopScope(
          canPop: selected == 0,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            if (state.appLock.isLocked) return;
            if (state.selectedTab != 0) {
              state.selectTab(0);
            }
          },
          child: Shortcuts(
            shortcuts: _shellShortcuts,
            child: Actions(
              actions: <Type, Action<Intent>>{
                _SelectTabIntent: _GuardedCallbackAction<_SelectTabIntent>(
                  isEnabledCallback: () => _canRunNavigationShortcut(state),
                  onInvokeCallback: (intent) => state.selectTab(intent.index),
                ),
                _FocusExtratoSearchIntent:
                    _GuardedCallbackAction<_FocusExtratoSearchIntent>(
                      isEnabledCallback: () => _canRunNavigationShortcut(state),
                      onInvokeCallback: (_) => _focusHistorySearch(state),
                    ),
                _NewEntryIntent: _GuardedCallbackAction<_NewEntryIntent>(
                  isEnabledCallback: () => _canRunNavigationShortcut(state),
                  onInvokeCallback: (_) => showCashEntrySheet(context),
                ),
                _EscapeOverlayIntent:
                    _GuardedCallbackAction<_EscapeOverlayIntent>(
                      isEnabledCallback: () =>
                          mounted &&
                          !state.appLock.isLocked &&
                          (Navigator.of(context).canPop() ||
                              _isTextInputFocused),
                      onInvokeCallback: (_) => _handleEscape(),
                    ),
              },
              child: Focus(
                focusNode: _shellFocusNode,
                autofocus: !isLocked,
                canRequestFocus: !isLocked,
                skipTraversal: true,
                child: shellContent,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tab transition switcher: clears the outgoing tab quickly (105ms) and hands
/// full visibility immediately to the incoming tab so every individual
/// [TocaEntrance] section block cascades visibly into place without being
/// hidden behind an outer whole-page fade.
class _TabTransitionSwitcher extends StatefulWidget {
  const _TabTransitionSwitcher({
    required this.selectedIndex,
    required this.child,
  });

  final int selectedIndex;
  final Widget child;

  @override
  State<_TabTransitionSwitcher> createState() => _TabTransitionSwitcherState();
}

class _TabTransitionSwitcherState extends State<_TabTransitionSwitcher> {
  int _direction = 1;

  @override
  void didUpdateWidget(covariant _TabTransitionSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex) {
      _direction = widget.selectedIndex > oldWidget.selectedIndex ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final clearDuration = GranaMotion.duration(
      context,
      const Duration(milliseconds: 105),
    );

    return AnimatedSwitcher(
      duration: clearDuration,
      reverseDuration: clearDuration,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == ValueKey<int>(widget.selectedIndex);
        if (isIncoming) {
          // Let each section's staggered TocaEntrance own the reveal cleanly.
          return child;
        }

        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(-_direction * 0.028, 0.0),
              end: Offset.zero,
            ).animate(animation),
            child: ScaleTransition(
              scale: Tween<double>(
                begin: 0.985,
                end: 1.0,
              ).animate(animation),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Circular 3D Clay Paçoca shortcut displayed in the top AppBar whenever the
/// user disables the draggable floating Paçoca orb in Settings.
class _HeaderPacocaButton extends StatelessWidget {
  const _HeaderPacocaButton({
    required this.pendingCount,
    required this.onPressed,
  });

  final int pendingCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return TocaPressScale(
      pressedScale: 0.90,
      child: Center(
        child: Tooltip(
          message: 'Paçoca',
          child: Semantics(
            button: true,
            label: 'Paçoca',
            child: InkWell(
              key: const Key('header_pacoca_button'),
              onTap: onPressed,
              customBorder: const CircleBorder(),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: isDark
                            ? [
                                scheme.primaryContainer,
                                scheme.surfaceContainerLow,
                              ]
                            : [
                                scheme.surfaceContainerLowest,
                                scheme.primaryContainer,
                              ],
                      ),
                      border: Border.all(
                        color: scheme.primary.withValues(
                          alpha: tokens.highContrast
                              ? 1.0
                              : (isDark ? 0.65 : 0.55),
                        ),
                        width: tokens.highContrast ? 1.8 : 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: tokens.accentGlow.withValues(
                            alpha: isDark ? 0.28 : 0.18,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Center(
                      child: PacocaClayArtwork(
                        size: 31,
                        pose: PacocaClayPose.chat,
                        fallbackMood: PacocaMood.portrait,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: pendingCount > 0
                            ? scheme.primary
                            : tokens.mata,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark
                              ? scheme.surface
                              : scheme.surfaceContainerLowest,
                          width: 2,
                        ),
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
}

/// Subtle depth-of-field blur and gentle dimming applied to background chrome
/// when the dragged Floating Paçoca enters the magnetic attraction radius of
/// the morphed dock `"×"` button, using a reversible [AnimationController] so
/// transitions between blurred and sharp states always glide continuously from
/// the exact current value without snapping.
class _MagneticFocusBlur extends StatefulWidget {
  const _MagneticFocusBlur({
    this.blurKey,
    required this.listenable,
    required this.child,
    this.maxSigma = 2.2,
    this.fadeTo = 0.90,
  });

  final Key? blurKey;
  final ValueListenable<_PacocaDragState> listenable;
  final Widget child;
  final double maxSigma;
  final double fadeTo;

  @override
  State<_MagneticFocusBlur> createState() => _MagneticFocusBlurState();
}

class _MagneticFocusBlurState extends State<_MagneticFocusBlur>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;
  bool _targetActive = false;

  @override
  void initState() {
    super.initState();
    _targetActive = widget.listenable.value.overDismiss;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 420),
      value: _targetActive ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    widget.listenable.addListener(_syncFromListenable);
  }

  @override
  void didUpdateWidget(covariant _MagneticFocusBlur oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_syncFromListenable);
      widget.listenable.addListener(_syncFromListenable);
      _syncFromListenable();
    }
  }

  void _syncFromListenable() {
    final next = widget.listenable.value.overDismiss;
    if (next == _targetActive) return;
    _targetActive = next;
    final reduceMotion =
        mounted && MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduceMotion) {
      _controller.value = next ? 1.0 : 0.0;
    } else if (next) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_syncFromListenable);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (context, innerChild) {
        final t = _curved.value;
        final sigma = t * widget.maxSigma;
        final active = sigma > 0.005;
        Widget result = ImageFiltered(
          key: widget.blurKey,
          enabled: active,
          imageFilter: ImageFilter.blur(
            sigmaX: active ? sigma : 0.0,
            sigmaY: active ? sigma : 0.0,
          ),
          child: innerChild,
        );
        if (widget.fadeTo < 1.0) {
          result = Opacity(
            opacity: lerpDouble(1.0, widget.fadeTo, t) ?? 1.0,
            child: result,
          );
        }
        return result;
      },
    );
  }
}

/// Overlay hosting the draggable 3D Clay Paçoca companion orb that snaps
/// magnetically to the left or right viewport edge while coordinating with the
/// floating dock so the center `"+"` quick-action button morphs smoothly into a
/// glowing `"×"` drop target during drag.
class _DraggablePacocaOverlay extends StatefulWidget {
  const _DraggablePacocaOverlay({
    required this.selectedTabIndex,
    required this.showFloatingPacoca,
    required this.pendingCount,
    required this.topParkingClearance,
    required this.bottomParkingClearance,
    required this.dismissTargetKey,
    required this.dragStateNotifier,
    required this.onOpenPacoca,
    required this.onDismissFloatingPacoca,
    required this.child,
  });

  final int selectedTabIndex;
  final bool showFloatingPacoca;
  final int pendingCount;
  final double topParkingClearance;
  final double bottomParkingClearance;
  final GlobalKey dismissTargetKey;
  final ValueNotifier<_PacocaDragState> dragStateNotifier;
  final VoidCallback onOpenPacoca;
  final VoidCallback onDismissFloatingPacoca;
  final Widget child;

  @override
  State<_DraggablePacocaOverlay> createState() =>
      _DraggablePacocaOverlayState();
}

class _DraggablePacocaOverlayState extends State<_DraggablePacocaOverlay>
    with SingleTickerProviderStateMixin {
  static const double _orbSize = 58.0;
  static const double _edgeMargin = 14.0;
  static const double _dismissHitRadius = 68.0;

  final GlobalKey _overlayKey = GlobalKey();
  late final AnimationController _magnetController;
  late final Animation<double> _magnetCurved;
  bool _onRight = true;
  bool _userPinnedSide = false;
  double _yFraction = 0.86;
  bool _dragging = false;
  bool _overDismissZone = false;
  Offset? _dragPos;
  Offset _grabOffset = const Offset(_orbSize / 2, _orbSize / 2);

  bool get _effectiveOnRight =>
      _userPinnedSide ? _onRight : widget.selectedTabIndex != 1;

  @override
  void initState() {
    super.initState();
    _magnetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 360),
    );
    _magnetCurved = CurvedAnimation(
      parent: _magnetController,
      curve: Curves.easeInOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _magnetController.dispose();
    super.dispose();
  }

  void _syncMagnetPull(bool active) {
    final reduceMotion =
        mounted && MediaQuery.maybeDisableAnimationsOf(context) == true;
    if (reduceMotion) {
      _magnetController.value = active ? 1.0 : 0.0;
    } else if (active) {
      _magnetController.forward();
    } else {
      _magnetController.reverse();
    }
  }

  void _publishDragState(bool dragging, bool overDismiss) {
    final current = widget.dragStateNotifier.value;
    if (current.dragging == dragging && current.overDismiss == overDismiss) {
      return;
    }
    widget.dragStateNotifier.value = (
      dragging: dragging,
      overDismiss: overDismiss,
    );
  }

  @override
  void didUpdateWidget(covariant _DraggablePacocaOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.showFloatingPacoca && (_dragging || _overDismissZone)) {
      _dragging = false;
      _overDismissZone = false;
      _dragPos = null;
      _magnetController.value = 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _publishDragState(false, false);
      });
    }
  }

  Offset _resolveDismissCenter(double maxW, double maxH) {
    final targetContext = widget.dismissTargetKey.currentContext;
    final overlayContext = _overlayKey.currentContext;
    final targetBox = targetContext != null && targetContext.mounted
        ? targetContext.findRenderObject() as RenderBox?
        : null;
    final overlayBox = overlayContext != null && overlayContext.mounted
        ? overlayContext.findRenderObject() as RenderBox?
        : null;
    if (targetBox != null &&
        targetBox.hasSize &&
        overlayBox != null &&
        overlayBox.hasSize) {
      final globalCenter = targetBox.localToGlobal(
        targetBox.size.center(Offset.zero),
      );
      return overlayBox.globalToLocal(globalCenter);
    }
    return Offset(
      maxW / 2,
      (maxH - widget.bottomParkingClearance * 0.52).clamp(64.0, maxH - 32.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (!widget.showFloatingPacoca) {
          return Stack(
            key: _overlayKey,
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [widget.child],
          );
        }
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        final minX = _edgeMargin;
        final maxX = (maxW - _orbSize - _edgeMargin).clamp(
          minX,
          double.infinity,
        );
        final minY = (widget.topParkingClearance + _edgeMargin)
            .clamp(
              _edgeMargin,
              math.max(_edgeMargin, maxH - _orbSize - _edgeMargin),
            )
            .toDouble();
        final maxY =
            (maxH - widget.bottomParkingClearance - _orbSize - _edgeMargin)
                .clamp(minY, double.infinity)
                .toDouble();

        final snappedX = _effectiveOnRight ? maxX : minX;
        final snappedY = (minY + (maxY - minY) * _yFraction)
            .clamp(minY, maxY)
            .toDouble();

        final dismissCenter = _resolveDismissCenter(maxW, maxH);

        final rawLeft = _dragging && _dragPos != null
            ? _dragPos!.dx.clamp(
                8.0,
                (maxW - _orbSize - 8.0).clamp(8.0, double.infinity),
              )
            : snappedX;
        final rawTop = _dragging && _dragPos != null
            ? _dragPos!.dy.clamp(
                8.0,
                (maxH - _orbSize - 4.0).clamp(8.0, double.infinity),
              )
            : snappedY;

        // Smooth animated magnetic pull toward the morphed center "×" when
        // hovering inside the dismiss radius.
        final targetTopLeft = Offset(
          dismissCenter.dx - _orbSize / 2,
          dismissCenter.dy - _orbSize / 2,
        );

        final snapDuration = _dragging
            ? Duration.zero
            : GranaMotion.duration(context, const Duration(milliseconds: 340));
        final orbMorphDur = GranaMotion.duration(
          context,
          const Duration(milliseconds: 340),
        );

        return Stack(
          key: _overlayKey,
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            widget.child,

            AnimatedPositioned(
              duration: snapDuration,
              curve: Curves.easeOutBack,
              left: rawLeft,
              top: rawTop,
              width: _orbSize,
              height: _orbSize,
              child: AnimatedBuilder(
                animation: _magnetCurved,
                builder: (context, child) {
                  final pull = _dragging ? 0.32 * _magnetCurved.value : 0.0;
                  final dx = (targetTopLeft.dx - rawLeft) * pull;
                  final dy = (targetTopLeft.dy - rawTop) * pull;
                  return Transform.translate(
                    offset: Offset(dx, dy),
                    child: child,
                  );
                },
                child: GestureDetector(
                key: const Key('floating_pacoca_button'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenPacoca,
                onPanDown: (details) {
                  _grabOffset = details.localPosition;
                },
                onPanStart: (details) {
                  final overlayBox =
                      _overlayKey.currentContext?.findRenderObject()
                          as RenderBox?;
                  final startPos = overlayBox != null
                      ? overlayBox.globalToLocal(details.globalPosition) -
                            _grabOffset
                      : Offset(snappedX, snappedY);
                  _syncMagnetPull(false);
                  _publishDragState(true, false);
                  setState(() {
                    _dragging = true;
                    _overDismissZone = false;
                    _dragPos = startPos;
                  });
                },
                onPanUpdate: (details) {
                  final overlayBox =
                      _overlayKey.currentContext?.findRenderObject()
                          as RenderBox?;
                  final cur = overlayBox != null
                      ? overlayBox.globalToLocal(details.globalPosition) -
                            _grabOffset
                      : (_dragPos ?? Offset(snappedX, snappedY)) +
                            details.delta;
                  final currentDismissCenter = _resolveDismissCenter(
                    maxW,
                    maxH,
                  );
                  final clampedCenter = Offset(
                    cur.dx.clamp(
                          8.0,
                          (maxW - _orbSize - 8.0).clamp(8.0, double.infinity),
                        ) +
                        _orbSize / 2,
                    cur.dy.clamp(
                          8.0,
                          (maxH - _orbSize - 4.0).clamp(8.0, double.infinity),
                        ) +
                        _orbSize / 2,
                  );
                  final rawCenter = Offset(
                    cur.dx + _orbSize / 2,
                    cur.dy + _orbSize / 2,
                  );
                  final insideZone =
                      (clampedCenter - currentDismissCenter).distance <=
                          _dismissHitRadius ||
                      (rawCenter - currentDismissCenter).distance <=
                          _dismissHitRadius;
                  if (insideZone != _overDismissZone) {
                    _syncMagnetPull(insideZone);
                    if (insideZone) {
                      HapticFeedback.mediumImpact();
                    }
                  }
                  _publishDragState(true, insideZone);
                  setState(() {
                    _dragPos = cur;
                    _overDismissZone = insideZone;
                  });
                },
                onPanEnd: (_) {
                  _syncMagnetPull(false);
                  if (_overDismissZone) {
                    _publishDragState(false, false);
                    setState(() {
                      _dragging = false;
                      _overDismissZone = false;
                      _dragPos = null;
                    });
                    widget.onDismissFloatingPacoca();
                    return;
                  }
                  final cur = _dragPos ?? Offset(snappedX, snappedY);
                  final centerX = cur.dx + _orbSize / 2;
                  final clampedY = cur.dy.clamp(minY, maxY);
                  final spanY = maxY - minY;
                  _publishDragState(false, false);
                  setState(() {
                    _userPinnedSide = true;
                    _onRight = centerX >= maxW / 2;
                    _yFraction = spanY > 0
                        ? ((clampedY - minY) / spanY).clamp(0.0, 1.0)
                        : 0.86;
                    _dragging = false;
                    _overDismissZone = false;
                    _dragPos = null;
                  });
                },
                onPanCancel: () {
                  _syncMagnetPull(false);
                  _publishDragState(false, false);
                  setState(() {
                    _dragging = false;
                    _overDismissZone = false;
                    _dragPos = null;
                  });
                },
                child: TocaEntrance(
                  delayMs: 240,
                  durationMs: 500,
                  slideY: 20,
                  beginScale: 0.62,
                  curve: Curves.easeOutBack,
                  child: Tooltip(
                    message: _dragging ? '' : 'Conversar com a Paçoca',
                    child: Semantics(
                      button: true,
                      label: 'Paçoca',
                      child: AnimatedOpacity(
                        opacity: _overDismissZone ? 0.82 : 1.0,
                        duration: orbMorphDur,
                        curve: Curves.easeInOutCubic,
                        child: AnimatedScale(
                          scale: _overDismissZone
                              ? 0.78
                              : (_dragging ? 1.08 : 1.0),
                          duration: orbMorphDur,
                          curve: Curves.easeInOutCubic,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedContainer(
                                duration: orbMorphDur,
                                curve: Curves.easeInOutCubic,
                                width: _orbSize,
                                height: _orbSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    center: const Alignment(-0.2, -0.25),
                                    colors: isDark
                                        ? [
                                            Color.lerp(
                                                  scheme.primaryContainer,
                                                  tokens.accentPillStart,
                                                  0.12,
                                                ) ??
                                                scheme.primaryContainer,
                                            scheme.surfaceContainerLow,
                                          ]
                                        : [
                                            scheme.surfaceContainerLowest,
                                            scheme.primaryContainer,
                                          ],
                                  ),
                                  border: Border.all(
                                    color: _overDismissZone
                                        ? scheme.error
                                        : scheme.primary.withValues(
                                            alpha: tokens.highContrast
                                                ? 1.0
                                                : (_dragging ? 0.95 : 0.78),
                                          ),
                                    width: _overDismissZone ||
                                            tokens.highContrast
                                        ? 2.2
                                        : 1.8,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color:
                                          (_overDismissZone
                                                  ? scheme.error
                                                  : tokens.accentGlow)
                                              .withValues(
                                                alpha: _dragging
                                                    ? 0.48
                                                    : (isDark ? 0.34 : 0.24),
                                              ),
                                      blurRadius: _dragging ? 26 : 18,
                                      offset: Offset(0, _dragging ? 10 : 6),
                                    ),
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.50 : 0.14,
                                      ),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: const Center(
                                  child: PacocaClayArtwork(
                                    size: 46,
                                    pose: PacocaClayPose.chat,
                                    fallbackMood: PacocaMood.portrait,
                                  ),
                                ),
                              ),
                              // Live emerald status dot or pending count badge
                              Positioned(
                                right: 1,
                                bottom: 1,
                                child: Container(
                                  width: widget.pendingCount > 0 ? 18 : 13,
                                  height: widget.pendingCount > 0 ? 18 : 13,
                                  decoration: BoxDecoration(
                                    color: widget.pendingCount > 0
                                        ? tokens.accentPillEnd
                                        : tokens.mata,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isDark
                                          ? scheme.surface
                                          : scheme.surfaceContainerLowest,
                                      width: 2.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color:
                                            (widget.pendingCount > 0
                                                    ? tokens.accentGlow
                                                    : tokens.mata)
                                                .withValues(alpha: 0.65),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                  child: widget.pendingCount > 0
                                      ? Center(
                                          child: Text(
                                            '${widget.pendingCount}',
                                            style: const TextStyle(
                                              fontFamily: granaBrandFontFamily,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                              height: 1.0,
                                            ),
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Flagship 4-tab + customizable center `+` floating dock:
/// - Symmetrical layout: `[ Início · Extrato · (+) · Gastos · Ajustes ]`
/// - Features a real liquid-sliding Flame Orange indicator pill that glides
///   across slots (and passes smoothly behind the center `+` orb),
///   stretching gently mid-flight with squash-and-stretch dynamics.
/// - Supports both [DockActionStyle.integratedPearl] (flush pearl-ivory orb)
///   and [DockActionStyle.elevatedFlame] (elevated Flame Orange orb with
///   sculpted cutout ring), smoothly morphing between them.
class _MeuKantoFloatingDock extends StatefulWidget {
  const _MeuKantoFloatingDock({
    required this.selectedTabIndex,
    required this.dockActionStyle,
    required this.compactIcons,
    required this.centerOrbKey,
    required this.dragStateListenable,
    required this.onSelectedTab,
    required this.onQuickActions,
  });

  final int selectedTabIndex;
  final DockActionStyle dockActionStyle;
  final bool compactIcons;
  final GlobalKey centerOrbKey;
  final ValueListenable<_PacocaDragState> dragStateListenable;
  final ValueChanged<int> onSelectedTab;
  final VoidCallback onQuickActions;

  @override
  State<_MeuKantoFloatingDock> createState() => _MeuKantoFloatingDockState();
}

class _MeuKantoFloatingDockState extends State<_MeuKantoFloatingDock>
    with SingleTickerProviderStateMixin {
  static const _dockTabs = [
    (tabIndex: 0, kind: TocaIconKind.home, label: 'Início'),
    (tabIndex: 1, kind: TocaIconKind.wallet, label: 'Extrato'),
    (tabIndex: 2, kind: TocaIconKind.analytics, label: 'Gastos'),
    (tabIndex: 4, kind: TocaIconKind.settings, label: 'Ajustes'),
  ];

  late final AnimationController _slideController;
  late double _fromSlot;
  late int _toSlot;

  static int _slotForTab(int tabIndex) {
    switch (tabIndex) {
      case 0:
        return 0;
      case 1:
        return 1;
      case 2:
        return 3;
      case 4:
        return 4;
      default:
        return 0;
    }
  }

  double _currentVisualSlot() {
    final t = GranaMotion.silkyOut.transform(_slideController.value);
    return lerpDouble(_fromSlot, _toSlot.toDouble(), t) ?? _toSlot.toDouble();
  }

  @override
  void initState() {
    super.initState();
    _toSlot = _slotForTab(widget.selectedTabIndex);
    _fromSlot = _toSlot.toDouble();
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant _MeuKantoFloatingDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextSlot = _slotForTab(widget.selectedTabIndex);
    if (nextSlot != _toSlot) {
      _fromSlot = _currentVisualSlot();
      _toSlot = nextSlot;
      final dur = GranaMotion.duration(
        context,
        const Duration(milliseconds: 380),
      );
      if (dur == Duration.zero) {
        _slideController.value = 1.0;
      } else {
        _slideController
          ..duration = dur
          ..forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final dockBorder = tokens.highContrast
        ? scheme.outline
        : (isDark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.09));
    final inactiveColor = tokens.highContrast
        ? granaHighContrastDarkColorScheme.onSurfaceVariant
        : (isDark
              ? scheme.onSurfaceVariant
              : granaDarkColorScheme.onSurfaceVariant);

    final compactIcons = widget.compactIcons;
    final dockHeight = compactIcons ? 58.0 : 68.0;
    final basePillHeight = compactIcons ? 46.0 : 56.0;

    NavigationDestination buildNavDest(
      ({int tabIndex, TocaIconKind kind, String label}) item,
    ) => NavigationDestination(
      label: '',
      tooltip: item.label,
      icon: _MeuKantoDockItem(
        kind: item.kind,
        label: item.label,
        selected: false,
        compactIcons: compactIcons,
        inactiveColor: inactiveColor,
      ),
      selectedIcon: _MeuKantoDockItem(
        kind: item.kind,
        label: item.label,
        selected: true,
        compactIcons: compactIcons,
        inactiveColor: inactiveColor,
      ),
    );

    final isElevated = widget.dockActionStyle == DockActionStyle.elevatedFlame;
    final morphDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 360),
    );
    final dismissFadeDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 360),
    );

    return SafeArea(
      top: false,
      child: TocaEntrance(
        delayMs: 110,
        durationMs: 520,
        slideY: 36,
        beginScale: 0.92,
        curve: GranaMotion.silkyOut,
        child: ValueListenableBuilder<_PacocaDragState>(
          valueListenable: widget.dragStateListenable,
          builder: (context, dragState, _) {
            final isDismissMode = dragState.dragging;
            final isDismissHovered = dragState.overDismiss;
            final orbTop = isElevated
                ? (compactIcons ? -14.0 : -12.0)
                : (isDismissMode
                      ? (compactIcons ? 3.0 : 6.0)
                      : (compactIcons ? 7.0 : 10.0));
            final activeDockBorder = isDismissHovered
                ? scheme.error.withValues(alpha: 0.50)
                : (isDismissMode
                      ? scheme.error.withValues(alpha: 0.24)
                      : dockBorder);

            return AnimatedPadding(
              duration: morphDur,
              curve: GranaMotion.silkyOut,
              padding: EdgeInsets.fromLTRB(12, isElevated ? 10 : 2, 12, 12),
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  AnimatedContainer(
                    duration: dismissFadeDur,
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.56 : 0.24,
                          ),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                        if (isDismissMode)
                          BoxShadow(
                            color: scheme.error.withValues(
                              alpha: isDismissHovered ? 0.26 : 0.12,
                            ),
                            blurRadius: isDismissHovered ? 24 : 18,
                            spreadRadius: -4,
                          )
                        else if (isDark && tokens.ambientGlowEnabled)
                          BoxShadow(
                            color: tokens.accentGlow.withValues(alpha: 0.14),
                            blurRadius: 22,
                            spreadRadius: -4,
                          ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: isDark ? 24 : 10,
                          sigmaY: isDark ? 24 : 10,
                        ),
                        child: AnimatedContainer(
                          duration: dismissFadeDur,
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            gradient: tokens.highContrast
                                ? LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      granaHighContrastDarkColorScheme
                                          .surfaceContainerLow,
                                      granaHighContrastDarkColorScheme.surface,
                                    ],
                                  )
                                : (isDark
                                      ? LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            scheme.surfaceContainerHigh
                                                .withValues(alpha: 0.88),
                                            scheme.surfaceContainerLow
                                                .withValues(alpha: 0.95),
                                          ],
                                        )
                                      : LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [
                                            granaDarkColorScheme
                                                .surfaceContainerHigh,
                                            granaDarkColorScheme
                                                .surfaceContainerLow,
                                          ],
                                        )),
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                            border: Border.all(
                              color: activeDockBorder,
                              width: tokens.highContrast ? 1.8 : 1.0,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final dockWidth = constraints.maxWidth;
                                final slotWidth = dockWidth / 5;

                                return AnimatedContainer(
                                  duration: morphDur,
                                  curve: GranaMotion.silkyOut,
                                  height: dockHeight,
                                  child: _MagneticFocusBlur(
                                    listenable: widget.dragStateListenable,
                                    maxSigma: 1.4,
                                    fadeTo: 1.0,
                                    child: AnimatedOpacity(
                                      opacity: isDismissMode ? 0.28 : 1.0,
                                      duration: dismissFadeDur,
                                      curve: Curves.easeOutCubic,
                                      child: IgnorePointer(
                                        ignoring: isDismissMode,
                                        child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          // Layer 1: Liquid sliding accent pill
                                          AnimatedBuilder(
                                            animation: _slideController,
                                            builder: (context, _) {
                                              final raw =
                                                  _slideController.value;
                                              final t = GranaMotion.silkyOut
                                                  .transform(raw);
                                              final visualSlot =
                                                  lerpDouble(
                                                    _fromSlot,
                                                    _toSlot.toDouble(),
                                                    t,
                                                  ) ??
                                                  _toSlot.toDouble();
                                              final travel =
                                                  (_toSlot - _fromSlot).abs();
                                              final flight = travel > 0.01
                                                  ? math.sin(math.pi * raw)
                                                  : 0.0;
                                              final extraStretch =
                                                  flight *
                                                  (travel >= 2 ? 18.0 : 11.0);
                                              final heightSquish = flight * 3.5;

                                              final pillWidth =
                                                  ((slotWidth - 2) +
                                                          extraStretch)
                                                      .clamp(0.0, dockWidth);
                                              final pillHeight =
                                                  basePillHeight - heightSquish;
                                              final maxLeft = math.max(
                                                0.0,
                                                dockWidth - pillWidth,
                                              );
                                              final pillLeft =
                                                  ((visualSlot + 0.5) *
                                                              slotWidth -
                                                          pillWidth / 2)
                                                      .clamp(0.0, maxLeft);
                                              final pillTop =
                                                  (dockHeight - pillHeight) / 2;

                                              return Positioned(
                                                left: pillLeft,
                                                top: pillTop,
                                                width: pillWidth,
                                                height: pillHeight,
                                                child: IgnorePointer(
                                                  child: DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      gradient: LinearGradient(
                                                        begin:
                                                            Alignment.topLeft,
                                                        end: Alignment
                                                            .bottomRight,
                                                        colors: [
                                                          tokens
                                                              .accentPillStart,
                                                          tokens.accentPillEnd,
                                                        ],
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            GranaRadius.pill,
                                                          ),
                                                      border: Border.all(
                                                        color: Colors.white
                                                            .withValues(
                                                              alpha: 0.24,
                                                            ),
                                                        width: 0.8,
                                                      ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color: tokens
                                                              .accentGlow
                                                              .withValues(
                                                                alpha:
                                                                    0.36 +
                                                                    flight *
                                                                        0.18,
                                                              ),
                                                          blurRadius:
                                                              14 + flight * 10,
                                                          offset: const Offset(
                                                            0,
                                                            4,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),

                                          // Layer 2: Semantic Material 3 NavigationBar
                                          NavigationBar(
                                            height: dockHeight,
                                            backgroundColor: Colors.transparent,
                                            surfaceTintColor:
                                                Colors.transparent,
                                            indicatorColor: Colors.transparent,
                                            overlayColor:
                                                const WidgetStatePropertyAll(
                                                  Colors.transparent,
                                                ),
                                            labelBehavior:
                                                NavigationDestinationLabelBehavior
                                                    .alwaysHide,
                                            selectedIndex: _toSlot,
                                            onDestinationSelected: (slot) {
                                              if (slot == 2) {
                                                widget.onQuickActions();
                                                return;
                                              }
                                              final tabIdx = switch (slot) {
                                                0 => 0,
                                                1 => 1,
                                                3 => 2,
                                                4 => 4,
                                                _ => 0,
                                              };
                                              widget.onSelectedTab(tabIdx);
                                            },
                                            destinations: [
                                              buildNavDest(_dockTabs[0]),
                                              buildNavDest(_dockTabs[1]),
                                              const NavigationDestination(
                                                label: '',
                                                tooltip: 'Ações rápidas',
                                                icon: SizedBox(
                                                  width: 44,
                                                  height: 44,
                                                ),
                                                selectedIcon: SizedBox(
                                                  width: 44,
                                                  height: 44,
                                                ),
                                              ),
                                              buildNavDest(_dockTabs[2]),
                                              buildNavDest(_dockTabs[3]),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Layer 3: Center "+" quick-action orb — morphs seamlessly
                  // between flush pearl-ivory / elevated flame "+" and a
                  // glowing crimson "×" dismiss target while dragging Paçoca.
                  AnimatedPositioned(
                    duration: morphDur,
                    curve: GranaMotion.silkyOut,
                    top: orbTop,
                    child: TocaEntrance(
                      delayMs: 200,
                      durationMs: 460,
                      slideY: 12,
                      beginScale: 0.68,
                      curve: Curves.easeOutBack,
                      child: _DockCenterActionOrb(
                        targetMeasureKey: widget.centerOrbKey,
                        isDark: isDark,
                        style: widget.dockActionStyle,
                        compactIcons: compactIcons,
                        dismissMode: isDismissMode,
                        dismissHovered: isDismissHovered,
                        onTap: widget.onQuickActions,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Centerpiece circular "+" button supporting both flush pearl-ivory and
/// classic elevated Flame Orange styles, plus a seamless 45° "+" → "×" crimson
/// morph animation when the user drags the Floating Paçoca bubble.
class _DockCenterActionOrb extends StatefulWidget {
  const _DockCenterActionOrb({
    this.targetMeasureKey,
    required this.isDark,
    required this.style,
    required this.compactIcons,
    this.dismissMode = false,
    this.dismissHovered = false,
    required this.onTap,
  });

  final GlobalKey? targetMeasureKey;
  final bool isDark;
  final DockActionStyle style;
  final bool compactIcons;
  final bool dismissMode;
  final bool dismissHovered;
  final VoidCallback onTap;

  @override
  State<_DockCenterActionOrb> createState() => _DockCenterActionOrbState();
}

class _DockCenterActionOrbState extends State<_DockCenterActionOrb> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isElevated = widget.style == DockActionStyle.elevatedFlame;
    final dismissMode = widget.dismissMode;
    final dismissHovered = widget.dismissHovered;

    final orbSize = isElevated
        ? (widget.compactIcons ? 56.0 : 60.0)
        : (widget.compactIcons ? 44.0 : 48.0);
    final pressDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 160),
    );
    final morphDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 380),
    );
    final rotateDur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 380),
    );
    final ringCutoutColor = scheme.surface;

    final targetScale = dismissHovered
        ? 1.24
        : (dismissMode ? 1.12 : (_pressed ? 0.88 : 1.0));
    final targetTurns = dismissMode ? 0.125 : (_pressed ? 0.0625 : 0.0);
    final iconColor = dismissHovered || dismissMode || isElevated
        ? granaOnAccentColor(context)
        : granaLightColorScheme.onSurface;

    final LinearGradient fillGradient;
    final Border orbBorder;
    final List<BoxShadow> orbShadows;

    if (dismissHovered) {
      final dismissBaseError = widget.isDark
          ? (tokens.highContrast
                ? granaHighContrastLightColorScheme.error
                : granaLightColorScheme.error)
          : scheme.error;
      fillGradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          dismissBaseError,
          Color.lerp(dismissBaseError, Colors.black, 0.14) ?? dismissBaseError,
          Color.lerp(dismissBaseError, Colors.black, 0.30) ?? dismissBaseError,
        ],
      );
      orbBorder = Border.all(
        color: Colors.white.withValues(alpha: 0.92),
        width: 2.0,
      );
      orbShadows = [
        BoxShadow(
          color: scheme.error.withValues(alpha: 0.62),
          blurRadius: 24,
          spreadRadius: 1,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.36),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];
    } else if (dismissMode) {
      fillGradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: widget.isDark
            ? [
                scheme.errorContainer,
                Color.lerp(scheme.errorContainer, Colors.black, 0.45) ??
                    scheme.errorContainer,
              ]
            : [
                Color.lerp(scheme.error, Colors.white, 0.16) ?? scheme.error,
                scheme.error,
              ],
      );
      orbBorder = Border.all(
        color: scheme.error.withValues(alpha: 0.92),
        width: 1.6,
      );
      orbShadows = [
        BoxShadow(
          color: scheme.error.withValues(alpha: widget.isDark ? 0.44 : 0.34),
          blurRadius: 18,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.38),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ];
    } else if (isElevated) {
      fillGradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          tokens.accentPillStart,
          tokens.accentGlow,
          tokens.accentPillEnd,
        ],
      );
      orbBorder = Border.all(
        color: Colors.white.withValues(alpha: 0.28),
        width: 1.0,
      );
      orbShadows = [
        BoxShadow(
          color: tokens.accentGlow.withValues(
            alpha: widget.isDark ? 0.50 : 0.40,
          ),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];
    } else {
      fillGradient = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          granaLightColorScheme.surfaceContainerLowest,
          granaLightColorScheme.surfaceContainerHigh,
        ],
      );
      orbBorder = Border.all(
        color: Colors.white.withValues(alpha: 0.92),
        width: 1.0,
      );
      orbShadows = [
        BoxShadow(
          color: Colors.white.withValues(alpha: widget.isDark ? 0.20 : 0.14),
          blurRadius: 14,
          spreadRadius: -2,
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.36),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ];
    }

    final haloSize = dismissHovered
        ? orbSize + 20
        : (dismissMode ? orbSize + 12 : orbSize);

    return KeyedSubtree(
      key: widget.targetMeasureKey,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: AnimatedScale(
          key: const Key('floating_pacoca_dismiss_zone'),
          scale: targetScale,
          duration: _pressed && !dismissMode ? pressDur : morphDur,
          curve: _pressed && !dismissMode
              ? Curves.easeOutCubic
              : Curves.easeInOutCubic,
          child: SizedBox(
            width: orbSize,
            height: orbSize,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                // Expanding crimson radar ring behind the morphed "×" target
                // (OverflowBox keeps the orb's layout center 100% stationary).
                OverflowBox(
                  maxWidth: orbSize + 32,
                  maxHeight: orbSize + 32,
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: dismissMode ? 1.0 : 0.0,
                      duration: morphDur,
                      curve: Curves.easeInOutCubic,
                      child: AnimatedContainer(
                        duration: morphDur,
                        curve: Curves.easeInOutCubic,
                        width: haloSize,
                        height: haloSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.error.withValues(
                            alpha: dismissHovered ? 0.24 : 0.12,
                          ),
                          border: Border.all(
                            color: scheme.error.withValues(
                              alpha: dismissHovered ? 0.65 : 0.34,
                            ),
                            width: dismissHovered ? 1.5 : 1.0,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: dismissMode ? '' : 'Ações rápidas',
                  child: Semantics(
                    button: true,
                    label: dismissMode
                        ? 'Desativar Paçoca flutuante'
                        : 'Ações rápidas',
                    child: Material(
                      color: Colors.transparent,
                      shape: const CircleBorder(),
                      child: InkWell(
                        key: const Key('quick_actions_button'),
                        onTap: widget.onTap,
                        customBorder: const CircleBorder(),
                        child: AnimatedContainer(
                          duration: morphDur,
                          curve: GranaMotion.silkyOut,
                          width: orbSize,
                          height: orbSize,
                          padding: EdgeInsets.all(isElevated ? 3.5 : 0),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isElevated
                                ? ringCutoutColor
                                : Colors.transparent,
                          ),
                          child: AnimatedContainer(
                            duration: morphDur,
                            curve: GranaMotion.silkyOut,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: fillGradient,
                              border: orbBorder,
                              boxShadow: orbShadows,
                            ),
                            child: Center(
                              child: AnimatedRotation(
                                key: const Key('dock_center_plus_rotation'),
                                turns: targetTurns,
                                duration: _pressed && !dismissMode
                                    ? pressDur
                                    : rotateDur,
                                curve: _pressed && !dismissMode
                                    ? Curves.easeOutCubic
                                    : Curves.easeInOutCubic,
                                child: TweenAnimationBuilder<Color?>(
                                  tween: ColorTween(end: iconColor),
                                  duration: morphDur,
                                  curve: Curves.easeInOutCubic,
                                  builder: (context, color, _) => TocaIcon(
                                    TocaIconKind.plus,
                                    size: isElevated ? 24 : 21,
                                    color: color ?? iconColor,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MeuKantoDockItem extends StatelessWidget {
  const _MeuKantoDockItem({
    required this.kind,
    required this.label,
    required this.selected,
    required this.compactIcons,
    required this.inactiveColor,
  });

  final TocaIconKind kind;
  final String label;
  final bool selected;
  final bool compactIcons;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final targetColor = selected ? Colors.white : inactiveColor;
    final dur = GranaMotion.duration(
      context,
      const Duration(milliseconds: 280),
    );

    return TocaPressScale(
      pressedScale: 0.92,
      child: Semantics(
        label: label,
        selected: selected,
        child: AnimatedContainer(
          duration: dur,
          curve: GranaMotion.silkyOut,
          width: double.infinity,
          height: compactIcons ? 46 : 56,
          padding: EdgeInsets.symmetric(
            horizontal: 4,
            vertical: compactIcons ? 4 : 6,
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSlide(
                    offset: selected && !compactIcons
                        ? const Offset(0, -0.05)
                        : Offset.zero,
                    duration: dur,
                    curve: GranaMotion.silkyOut,
                    child: AnimatedScale(
                      scale: selected ? 1.12 : 1.0,
                      duration: GranaMotion.duration(
                        context,
                        const Duration(milliseconds: 320),
                      ),
                      curve: Curves.easeOutBack,
                      child: TweenAnimationBuilder<Color?>(
                        tween: ColorTween(end: targetColor),
                        duration: GranaMotion.duration(
                          context,
                          const Duration(milliseconds: 220),
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (context, color, _) => TocaIcon(
                          kind,
                          size: compactIcons ? 23 : 20,
                          filled: selected,
                          color: color ?? targetColor,
                          cutoutColor: tokens.accentPillEnd,
                        ),
                      ),
                    ),
                  ),
                  () {
                    final labelChild = compactIcons
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: AnimatedDefaultTextStyle(
                              duration: GranaMotion.duration(
                                context,
                                const Duration(milliseconds: 220),
                              ),
                              curve: GranaMotion.silkyOut,
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 11,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: targetColor,
                                height: 1.15,
                              ),
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          );
                    if (dur == Duration.zero) {
                      return labelChild;
                    }
                    return AnimatedSize(
                      duration: dur,
                      curve: GranaMotion.silkyOut,
                      child: labelChild,
                    );
                  }(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
