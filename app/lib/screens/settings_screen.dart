import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../finance/planning_queries.dart' show parseBrlToCents;
import '../finance/queries.dart' show formatFullDate, formatMonthYear;
import '../finance/shared_expenses.dart';
import '../finance/taxonomy.dart';
import '../security/app_lock.dart';
import '../security/sensitive_clipboard.dart';
import '../services/apk_installer.dart';
import '../services/app_update_service.dart';
import '../state/app_state.dart';
import '../state/vault_and_shared_state.dart';
import '../storage/file_transfer_helper.dart';
import '../storage/gpaca_backup_codec.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../theme/pacoca_mascot.dart';
import '../widgets/app_update_card.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_guide_widgets.dart';
import '../widgets/toca_icons.dart';
import '../widgets/toca_motion.dart';
import 'app_lock_screen.dart';
import 'connections_screen.dart';
import 'local_account_sheet.dart';
import 'onboarding_screen.dart';
import 'receipts_export_screen.dart';
import 'review_queue_screen.dart';
import 'rules_screen.dart';
import 'server_auth_screen.dart';
import 'tags_management_screen.dart';

/// Settings screen covering privacy, app lock, theme, rules, review queue,
/// profile guide, bank connections, server authentication, active sessions,
/// and demo controls (RF-01..05, RF-08, RF-12..14, RF-27, RF-31, RF-63).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.updateService,
    this.apkInstaller,
    this.isWebOverride,
  });

  final AppUpdateService? updateService;
  final ApkInstaller? apkInstaller;
  final bool? isWebOverride;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _loadingSessions = false;

  Future<void> _refreshSessions(AppState state) async {
    if (_loadingSessions) return;
    setState(() => _loadingSessions = true);
    try {
      await state.loadActiveSessions();
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _loadingSessions = false);
    }
  }

  Future<void> _revokeSession(AppState state, ActiveSession session) async {
    try {
      await state.revokeActiveSession(session.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sessão "${session.deviceName}" encerrada.'),
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _logout(AppState state) async {
    await state.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => ServerAuthScreen(initialServerUrl: state.serverUrl),
      ),
      (_) => false,
    );
  }

  Future<void> _showPurgeAccountDialog(
    BuildContext context,
    AppState state,
  ) async {
    final purged = await showDialog<bool>(
      context: context,
      builder: (_) => _PurgeAccountDialog(state: state),
    );
    if (purged == true && context.mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => ServerAuthScreen(initialServerUrl: state.serverUrl),
        ),
        (_) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final vaultController = VaultAndSharedScope.forState(state);
    return ListenableBuilder(
      listenable: vaultController,
      builder: (context, _) =>
          _buildSettingsContent(context, state, vaultController),
    );
  }

  Widget _buildSettingsContent(
    BuildContext context,
    AppState state,
    VaultAndSharedController vaultController,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final activeRuleCount = state.rules.where((r) => r.isActive).length;
    final tagCount = state.allTags.length;
    final reviewGroupCount = state.reviewQueueGroups.length;
    final lock = state.appLock;

    final discBg = tokens.highContrast
        ? scheme.surfaceContainerHigh
        : (isDark
              ? Colors.white.withValues(alpha: 0.065)
              : scheme.surfaceContainer);

    Widget iconDisc(Widget icon, {Color? bg}) => Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: bg ?? discBg,
        shape: BoxShape.circle,
        border: tokens.highContrast
            ? Border.all(color: scheme.outline, width: 1.2)
            : null,
      ),
      child: Center(child: icon),
    );

    Widget sectionEyebrow(String text) => Padding(
      padding: const EdgeInsets.only(left: 4, bottom: GranaSpacing.sm),
      child: Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          style: granaSectionEyebrowStyle(scheme),
        ),
      ),
    );

    Widget groupedCard(List<Widget> children) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        boxShadow: isDark || tokens.highContrast
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.032),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Material(
        color: tokens.highContrast
            ? scheme.surfaceContainerLow
            : (isDark ? scheme.surfaceContainerLow : Colors.white),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranaRadius.bento),
          side: BorderSide(
            color: tokens.highContrast
                ? scheme.outline
                : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.045)),
            width: tokens.highContrast ? 1.6 : 0.9,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );

    Widget insetDivider() => Divider(
      height: 1,
      indent: 66,
      endIndent: 16,
      color: tokens.highContrast
          ? scheme.outlineVariant
          : scheme.outlineVariant.withValues(alpha: isDark ? 0.85 : 0.65),
    );

    Widget themePill(
      ThemeMode mode,
      String label,
      IconData icon, {
      required bool expand,
    }) {
      final selected = state.themeMode == mode;
      final pill = Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: 'Tema $label',
        child: GranaFocusRing(
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          onPrimary: selected,
          builder: (context, focused, onFocusChange) => Material(
            color: Colors.transparent,
            child: InkWell(
              key: Key('settings_theme_${mode.name}_pill'),
              onTap: () => state.setThemeMode(mode),
              onFocusChange: onFocusChange,
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: GranaSpacing.alvoDeToque,
                  minHeight: GranaSpacing.alvoDeToque,
                ),
                child: AnimatedContainer(
                  duration: GranaMotion.duration(context, GranaMotion.fast),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: selected
                      ? granaFlamePillDecoration(context, selected: true)
                      : (tokens.highContrast
                            ? BoxDecoration(
                                color: scheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.pill,
                                ),
                                border: Border.all(
                                  color: scheme.outline,
                                  width: 1.4,
                                ),
                              )
                            : null),
                  child: Row(
                    mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: selected
                            ? granaOnAccentColor(context)
                            : (tokens.highContrast
                                  ? scheme.onSurface
                                  : scheme.onSurfaceVariant),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: expand ? 1 : 2,
                          overflow: expand
                              ? TextOverflow.ellipsis
                              : TextOverflow.visible,
                          style: TextStyle(
                            fontFamily: selected
                                ? granaBrandFontFamily
                                : granaUiFontFamily,
                            fontSize: 12.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: selected
                                ? granaOnAccentColor(context)
                                : (tokens.highContrast
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: pill) : pill;
    }

    final modeLabel = state.isDemoMode
        ? 'Demonstração'
        : state.isLocalDeviceMode
        ? 'Cofre local cifrado'
        : 'Instância própria';
    final modeColor = state.isLocalDeviceMode ? tokens.mata : scheme.primary;

    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;

    return TocaScrollFadeEdge(
      topHeight: 14,
      bottomHeight: 24,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          GranaSpacing.lg,
          GranaSpacing.md,
          GranaSpacing.lg,
          96.0 + bottomSafeArea,
        ),
        children: [
          // Editorial identity & vault mode card
          TocaEntrance(
            delayMs: 20,
            durationMs: 480,
            slideY: 30,
            child: TocaLuxurySurface(
              cornerGlow: true,
              glowAlignment: const Alignment(-0.85, -0.75),
              padding: const EdgeInsets.all(GranaSpacing.lg),
              child: Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.primary.withValues(alpha: 0.14),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.24),
                      ),
                    ),
                    child: const Center(
                      child: PacocaClayArtwork(
                        size: 46,
                        pose: PacocaClayPose.cozy,
                        fallbackMood: PacocaMood.portrait,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'GranaPaCá',
                              style: textTheme.titleMedium?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: modeColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.pill,
                                ),
                              ),
                              child: Text(
                                modeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: modeColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          state.isDemoMode
                              ? 'Explorando com dados fictícios · somente leitura'
                              : state.isLocalDeviceMode
                              ? 'Seus dados ficam cifrados só neste aparelho'
                              : (state.serverUrl ?? 'Conectado à sua instância'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 120,
            durationMs: 360,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Privacidade e segurança'),
                groupedCard([
                  SwitchListTile(
                    key: const Key('settings_hide_values_switch'),
                    secondary: iconDisc(
                      TocaIcon(
                        state.hideValues ? TocaIconKind.eyeOff : TocaIconKind.eye,
                        size: 19,
                        color: scheme.onSurface,
                      ),
                    ),
                    title: Text(
                      'Esconder valores',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    subtitle: const Text(
                      'Substitui valores por R\$ ••• em todas as telas e mantém '
                      'apenas percentuais nos gráficos.',
                    ),
                    value: state.hideValues,
                    onChanged: state.setHideValues,
                  ),
                  insetDivider(),
                  ListTile(
                    key: const Key('settings_app_lock'),
                    leading: iconDisc(
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 19,
                        color: scheme.onSurface,
                      ),
                    ),
                    title: Text(
                      'Bloqueio do app (PIN e biometria)',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    subtitle: Text(
                      lock.isEnabled
                          ? 'Ativo · trava após ${lock.inactivityTimeout.inMinutes} min'
                          : 'Desativado · proteja o acesso com PIN de 6 dígitos',
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                    onTap: () => showAppLockSettingsSheet(context),
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 160,
            durationMs: 360,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Personalização do layout'),
                groupedCard([
                  SwitchListTile(
                    key: const Key('settings_floating_pacoca_switch'),
                    secondary: iconDisc(
                      const PacocaClayArtwork(
                        size: 28,
                        pose: PacocaClayPose.chat,
                        fallbackMood: PacocaMood.portrait,
                      ),
                      bg: scheme.primary.withValues(
                        alpha: isDark ? 0.16 : 0.10,
                      ),
                    ),
                    title: Text(
                      'Paçoca flutuante',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    subtitle: Text(
                      state.floatingPacocaEnabled
                          ? 'Arraste pelas bordas ou até o "X" na base para '
                                'desativar e fixar no cabeçalho.'
                          : 'Atalho fixado no cabeçalho superior. Ative para '
                                'usar a Paçoca flutuante arrastável.',
                    ),
                    value: state.floatingPacocaEnabled,
                    onChanged: state.setFloatingPacocaEnabled,
                  ),
                  insetDivider(),
                  Padding(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            iconDisc(
                              Icon(
                                Icons.brightness_6_outlined,
                                size: 19,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Tema',
                                    style: TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    'Escolha entre seguir o aparelho, claro ou escuro.',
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
                        const SizedBox(height: GranaSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final useWrap =
                                constraints.maxWidth < 300 ||
                                MediaQuery.textScalerOf(context).scale(14) >
                                    16.5;
                            if (useWrap) {
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  themePill(
                                    ThemeMode.system,
                                    'Sistema',
                                    Icons.brightness_auto_outlined,
                                    expand: false,
                                  ),
                                  themePill(
                                    ThemeMode.light,
                                    'Claro',
                                    Icons.light_mode_outlined,
                                    expand: false,
                                  ),
                                  themePill(
                                    ThemeMode.dark,
                                    'Escuro',
                                    Icons.dark_mode_outlined,
                                    expand: false,
                                  ),
                                ],
                              );
                            }
                            return Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: discBg,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.pill,
                                ),
                                border: tokens.highContrast
                                    ? Border.all(
                                        color: scheme.outlineVariant,
                                        width: 1.2,
                                      )
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  themePill(
                                    ThemeMode.system,
                                    'Sistema',
                                    Icons.brightness_auto_outlined,
                                    expand: true,
                                  ),
                                  themePill(
                                    ThemeMode.light,
                                    'Claro',
                                    Icons.light_mode_outlined,
                                    expand: true,
                                  ),
                                  themePill(
                                    ThemeMode.dark,
                                    'Escuro',
                                    Icons.dark_mode_outlined,
                                    expand: true,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  insetDivider(),
                  SwitchListTile(
                    key: const Key('settings_dock_compact_icons_switch'),
                    secondary: iconDisc(
                      Icon(
                        state.dockCompactIcons
                            ? Icons.apps_rounded
                            : Icons.space_dashboard_outlined,
                        size: 19,
                        color: scheme.onSurface,
                      ),
                    ),
                    title: Text(
                      'Navegação só com ícones',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    subtitle: Text(
                      state.dockCompactIcons
                          ? 'Barra simplificada apenas com ícones maiores e '
                                'cápsula mais compacta.'
                          : 'Exibe os nomes das abas abaixo de cada ícone na '
                                'barra de navegação.',
                    ),
                    value: state.dockCompactIcons,
                    onChanged: state.setDockCompactIcons,
                  ),
                  insetDivider(),
                  Padding(
                    padding: const EdgeInsets.all(GranaSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            iconDisc(
                              Icon(
                                Icons.add_circle_outline_rounded,
                                size: 19,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Botão "+" na barra',
                                    style: TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    state.dockActionStyle ==
                                            DockActionStyle.integratedPearl
                                        ? 'Integrado na cápsula em acabamento pérola.'
                                        : 'Elevado acima da barra no estilo clássico laranja.',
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
                        const SizedBox(height: GranaSpacing.md),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final useWrap =
                                constraints.maxWidth < 300 ||
                                MediaQuery.textScalerOf(context).scale(14) >
                                    16.5;
                            final options = [
                              (
                                style: DockActionStyle.integratedPearl,
                                key: const Key('settings_dock_style_pearl'),
                                label: 'Pérola integrado',
                                icon: Icons.adjust_rounded,
                              ),
                              (
                                style: DockActionStyle.elevatedFlame,
                                key: const Key('settings_dock_style_elevated'),
                                label: 'Laranja elevado',
                                icon: Icons.add_circle_rounded,
                              ),
                            ];

                            Widget buildDockOption(
                              ({
                                DockActionStyle style,
                                Key key,
                                String label,
                                IconData icon,
                              })
                              option, {
                              required bool expand,
                            }) {
                              final selected =
                                  state.dockActionStyle == option.style;
                              final item = Semantics(
                                button: true,
                                selected: selected,
                                excludeSemantics: true,
                                label: 'Estilo do botão mais: ${option.label}',
                                child: GranaFocusRing(
                                  borderRadius: BorderRadius.circular(
                                    GranaRadius.pill,
                                  ),
                                  onPrimary: selected,
                                  builder: (context, focused, onFocusChange) =>
                                      Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          key: option.key,
                                          onTap: () => state.setDockActionStyle(
                                            option.style,
                                          ),
                                          onFocusChange: onFocusChange,
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth:
                                                  GranaSpacing.alvoDeToque,
                                              minHeight:
                                                  GranaSpacing.alvoDeToque,
                                            ),
                                            child: AnimatedContainer(
                                              duration: GranaMotion.duration(
                                                context,
                                                GranaMotion.fast,
                                              ),
                                              curve: Curves.easeOutCubic,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 10,
                                                  ),
                                              decoration: selected
                                                  ? granaFlamePillDecoration(
                                                      context,
                                                      selected: true,
                                                    )
                                                  : (tokens.highContrast
                                                        ? BoxDecoration(
                                                            color: scheme
                                                                .surfaceContainerLow,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  GranaRadius
                                                                      .pill,
                                                                ),
                                                            border: Border.all(
                                                              color: scheme
                                                                  .outline,
                                                              width: 1.4,
                                                            ),
                                                          )
                                                        : null),
                                              child: Row(
                                                mainAxisSize: expand
                                                    ? MainAxisSize.max
                                                    : MainAxisSize.min,
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    option.icon,
                                                    size: 16,
                                                    color: selected
                                                        ? granaOnAccentColor(
                                                            context,
                                                          )
                                                        : (tokens.highContrast
                                                              ? scheme.onSurface
                                                              : scheme
                                                                    .onSurfaceVariant),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      option.label,
                                                      maxLines: expand ? 1 : 2,
                                                      overflow: expand
                                                          ? TextOverflow
                                                                .ellipsis
                                                          : TextOverflow
                                                                .visible,
                                                      style: TextStyle(
                                                        fontFamily: selected
                                                            ? granaBrandFontFamily
                                                            : granaUiFontFamily,
                                                        fontSize: 12.5,
                                                        fontWeight: selected
                                                            ? FontWeight.w700
                                                            : FontWeight.w600,
                                                        color: selected
                                                            ? granaOnAccentColor(
                                                                context,
                                                              )
                                                            : (tokens
                                                                      .highContrast
                                                                  ? scheme
                                                                        .onSurface
                                                                  : scheme
                                                                        .onSurfaceVariant),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                ),
                              );
                              return expand ? Expanded(child: item) : item;
                            }

                            if (useWrap) {
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final option in options)
                                    buildDockOption(option, expand: false),
                                ],
                              );
                            }
                            return Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: discBg,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.pill,
                                ),
                                border: tokens.highContrast
                                    ? Border.all(
                                        color: scheme.outlineVariant,
                                        width: 1.2,
                                      )
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  for (final option in options)
                                    buildDockOption(option, expand: true),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  insetDivider(),
                  SwitchListTile(
                    key: const Key('settings_ambient_glow_switch'),
                    secondary: iconDisc(
                      Icon(
                        state.ambientGlowEnabled
                            ? Icons.auto_awesome_rounded
                            : Icons.contrast_rounded,
                        size: 19,
                        color: state.ambientGlowEnabled
                            ? scheme.primary
                            : scheme.onSurface,
                      ),
                    ),
                    title: Text(
                      'Brilho ambiente',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    subtitle: Text(
                      state.ambientGlowEnabled
                          ? 'Halo luminoso estático no topo das telas e '
                                'cantos dos cards.'
                          : 'Visual Obsidian/Alabaster puro, sem halos de luz '
                                'no fundo.',
                    ),
                    value: state.ambientGlowEnabled,
                    onChanged: state.setAmbientGlowEnabled,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 210,
            durationMs: 360,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              key: const Key('settings_accessibility_section'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Acessibilidade'),
                groupedCard([
                  AccessibilityControlsPanel(
                    highContrast: state.highContrast,
                    textScaleFactor: state.textScaleFactor,
                    reduceAnimations: state.reduceAnimations,
                    onHighContrastChanged: state.setHighContrast,
                    onTextScaleChanged: state.setTextScaleFactor,
                    onReduceAnimationsChanged: state.setReduceAnimations,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 220,
            durationMs: 360,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              key: const Key('settings_app_guide_section'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Guia do App'),
                groupedCard([
                  TocaAppGuideSettingsCard(
                    guideTourCompleted: state.guideTourCompleted,
                    homeChecklistVisible: !state.homeChecklistDismissed,
                    checklistCompletedCount: state.guideChecklistCompletedCount,
                    checklistTotalCount: state.guideChecklistTotalCount,
                    onReopenTour: () => showTocaPacocaTourDialog(
                      context: context,
                      onSelectTab: state.selectTab,
                      onFinishOrSkip: () => state.setGuideTourCompleted(true),
                    ),
                    onChecklistVisibleChanged: (visible) =>
                        state.setHomeChecklistDismissed(!visible),
                    onResetChecklist: state.resetGuideChecklist,
                    onOpenTabHelp: (tabIndex) => showTocaScreenHelpSheet(
                      context: context,
                      currentTabIndex: tabIndex,
                      highContrast: state.highContrast,
                      textScaleFactor: state.textScaleFactor,
                      reduceAnimations: state.reduceAnimations,
                      onHighContrastChanged: state.setHighContrast,
                      onTextScaleChanged: state.setTextScaleFactor,
                      onReduceAnimationsChanged: state.setReduceAnimations,
                      onSelectTab: state.selectTab,
                      onCompleteOrSkipTour: () =>
                          state.setGuideTourCompleted(true),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 60,
            durationMs: 320,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Cofre local & Backup cifrado (.gpaca)'),
                groupedCard([
                  _LocalVaultAndGpacaCardBody(
                    state: state,
                    controller: vaultController,
                    discBg: discBg,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 60,
            durationMs: 320,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Despesas compartilhadas (Casal / Casa)'),
                groupedCard([
                  _SharedExpensesCardBody(
                    state: state,
                    controller: vaultController,
                    discBg: discBg,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 60,
            durationMs: 320,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Classificação e perfil'),
                groupedCard([
          ListTile(
            key: const Key('settings_review_queue'),
            leading: iconDisc(
              TocaIcon(
                TocaIconKind.checklist,
                size: 19,
                color: scheme.onSurface,
              ),
            ),
            title: Text(
              'A revisar',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              reviewGroupCount == 0
                  ? 'Tudo classificado'
                  : '$reviewGroupCount estabelecimento(s) sem categoria',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ReviewQueueScreen(),
              ),
            ),
          ),
          insetDivider(),
          ListTile(
            key: const Key('settings_manage_rules'),
            leading: iconDisc(
              Icon(Icons.rule_outlined, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              'Gerenciar regras',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              activeRuleCount == 0
                  ? 'Nenhuma regra ativa'
                  : '$activeRuleCount regra(s) ativa(s)',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const RulesScreen()),
            ),
          ),
          insetDivider(),
          ListTile(
            key: const Key('settings_manage_tags'),
            leading: iconDisc(
              Icon(
                Icons.label_outline_rounded,
                size: 19,
                color: scheme.onSurface,
              ),
            ),
            title: Text(
              'Gerenciar tags',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              tagCount == 0
                  ? 'Nenhuma tag em uso'
                  : '$tagCount tag(s) encontrada(s)',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TagsManagementScreen(),
              ),
            ),
          ),
          insetDivider(),
          ListTile(
            key: const Key('settings_redo_profile_guide'),
            leading: iconDisc(
              Icon(Icons.tune_rounded, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              'Refazer guia inicial',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: const Text(
              'Ajuste ocupação, casa e transporte para gerar regras '
              'de essencialidade.',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const OnboardingScreen(profileOnly: true),
              ),
            ),
          ),
          ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 45,
            durationMs: 320,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Instância e bancos'),
                groupedCard([
          if (state.isLocalDeviceMode) ...[
            ListTile(
              key: const Key('settings_local_mode_status'),
              leading: iconDisc(
                Icon(Icons.smartphone_outlined, size: 19, color: tokens.mata),
                bg: tokens.mata.withValues(alpha: 0.14),
              ),
              title: Text(
                'Modo local · dados cifrados só neste aparelho',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              subtitle: const Text(
                'Sem servidor, sem Docker e sem mensalidade. Tudo fica '
                'salvo em cache cifrado só no seu aparelho.',
              ),
            ),
            insetDivider(),
            ListTile(
              key: const Key('settings_add_local_account'),
              leading: iconDisc(
                Icon(
                  Icons.add_card_outlined,
                  size: 19,
                  color: scheme.onSurface,
                ),
              ),
              title: Text(
                'Adicionar banco, conta ou cartão',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              subtitle: Text(
                '${state.originalDataset.accounts.length} conta(s) '
                'cadastrada(s) neste aparelho',
              ),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurfaceVariant,
              ),
              onTap: () => showAddLocalAccountSheet(context),
            ),
            insetDivider(),
          ] else ...[
            ListTile(
              key: const Key('settings_use_local_device'),
              leading: iconDisc(
                Icon(
                  Icons.smartphone_outlined,
                  size: 19,
                  color: scheme.primary,
                ),
                bg: scheme.primary.withValues(alpha: 0.14),
              ),
              title: Text(
                'Usar só neste aparelho (sem servidor)',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              subtitle: const Text(
                'Sem Docker nem mensalidade: seus dados ficam cifrados só '
                'no celular.',
              ),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurfaceVariant,
              ),
              onTap: () => _confirmStartLocalDevice(context, state),
            ),
            insetDivider(),
          ],
          ListTile(
            key: const Key('settings_connections'),
            leading: iconDisc(
              TocaIcon(TocaIconKind.wallet, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              state.isLocalDeviceMode
                  ? 'Contas locais e Open Finance'
                  : 'Conexões bancárias',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              state.isDemoMode
                  ? '${state.originalDataset.banks.length} bancos fictícios conectados na demo'
                  : state.isLocalDeviceMode
                  ? '${state.originalDataset.banks.length} banco(s)/carteira salvo(s) neste aparelho'
                  : '${state.connections.length} conexão(ões) configurada(s)',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ConnectionsScreen(),
              ),
            ),
          ),
          insetDivider(),
          ListTile(
            key: const Key('settings_server_config'),
            leading: iconDisc(
              Icon(Icons.dns_outlined, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              state.isLocalDeviceMode
                  ? 'Migrar para servidor próprio'
                  : 'Configurar servidor',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(
              state.isServerMode && state.serverUrl != null
                  ? state.serverUrl!
                  : state.isLocalDeviceMode
                  ? 'Opcional: conecte depois para sincronização automática via Open Finance'
                  : 'Disponível apenas na instância própria',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: state.isDemoMode
                ? () => _showDemoServerDialog(context)
                : state.isLocalDeviceMode
                ? () => _showMigrateToServerDialog(context, state)
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ServerAuthScreen(
                        initialServerUrl: state.serverUrl,
                      ),
                    ),
                  ),
          ),
          insetDivider(),
          ListTile(
            key: const Key('settings_backup'),
            leading: iconDisc(
              TocaIcon(TocaIconKind.scan, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              'Comprovantes, NFC-e e Exportação',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: const Text(
              'Ler NFC-e, exportar/restaurar backup JSON e importar extratos OFX/CSV',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ReceiptsExportScreen(),
              ),
            ),
          ),
        ]),
              ],
            ),
          ),

          if (state.isServerMode && state.isAuthenticated) ...[
            const SizedBox(height: GranaSpacing.xl),
            TocaEntrance(
              delayMs: 45,
              durationMs: 320,
              slideY: 0,
              beginScale: 1.0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  sectionEyebrow('Sessão e dispositivos'),
                  groupedCard([
            if (state.currentOwner != null) ...[
              ListTile(
                leading: iconDisc(
                  Icon(
                    Icons.person_outline_rounded,
                    size: 19,
                    color: scheme.onSurface,
                  ),
                ),
                title: Text(
                  state.currentOwner!.displayName,
                  style: TextStyle(
                    fontFamily: granaBrandFontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(state.currentOwner!.email),
              ),
              insetDivider(),
            ],
            ListTile(
              key: const Key('settings_load_sessions'),
              leading: iconDisc(
                Icon(
                  Icons.devices_outlined,
                  size: 19,
                  color: scheme.onSurface,
                ),
              ),
              title: Text(
                'Dispositivos conectados',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                state.activeSessions.isEmpty
                    ? 'Toque para consultar sessões ativas'
                    : '${state.activeSessions.length} sessão(ões) ativa(s)',
              ),
              trailing: _loadingSessions
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
              onTap: () => _refreshSessions(state),
            ),
            for (final session in state.activeSessions) ...[
              insetDivider(),
              ListTile(
                key: Key('session_tile_${session.id}'),
                title: Text(
                  session.isCurrent
                      ? '${session.deviceName} (este dispositivo)'
                      : session.deviceName,
                ),
                subtitle: Text(
                  'Criada em ${formatFullDateTime(session.createdAt)}',
                ),
                trailing: session.isCurrent
                    ? null
                    : TextButton(
                        key: Key('revoke_session_${session.id}'),
                        onPressed: () => _revokeSession(state, session),
                        child: const Text('Encerrar'),
                      ),
              ),
            ],
            insetDivider(),
            Padding(
              padding: const EdgeInsets.all(GranaSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    key: const Key('settings_logout_button'),
                    onPressed: () => _logout(state),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Sair'),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  TextButton.icon(
                    key: const Key('settings_purge_account_button'),
                    onPressed: () => _showPurgeAccountDialog(context, state),
                    style: TextButton.styleFrom(
                      foregroundColor: scheme.error,
                    ),
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Apagar conta permanentemente'),
                  ),
                ],
              ),
            ),
            ]),
                ],
              ),
            ),
          ],

          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 40,
            durationMs: 320,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Atualizações e APK'),
                groupedCard([
                  AppUpdateCard(
                    updateService: widget.updateService,
                    apkInstaller: widget.apkInstaller,
                    isWebOverride: widget.isWebOverride,
                  ),
                ]),
              ],
            ),
          ),

          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 45,
            durationMs: 320,
            slideY: 0,
            beginScale: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sectionEyebrow('Modo demonstração'),
                groupedCard([
          if (!state.isDemoMode) ...[
            ListTile(
              key: const Key('settings_enter_demo_mode'),
              leading: iconDisc(
                Icon(
                  Icons.science_outlined,
                  size: 19,
                  color: scheme.onSurface,
                ),
              ),
              title: Text(
                'Explorar a demonstração',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Teste com dados fictícios (seus dados locais cifrados '
                'continuam guardados).',
              ),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurfaceVariant,
              ),
              onTap: () {
                state.enterDemoMode();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Modo demonstração ativado.')),
                );
              },
            ),
            insetDivider(),
          ],
          ListTile(
            key: const Key('settings_demo_first_access'),
            leading: iconDisc(
              Icon(Icons.route_outlined, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              'Ver primeiro acesso da demo',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: const Text(
              'Percorra a trilha completa desde servidor e login até o perfil.',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const OnboardingScreen(profileOnly: false),
              ),
            ),
          ),
          insetDivider(),
          ListTile(
            key: const Key('settings_preview_login_screen'),
            leading: iconDisc(
              Icon(Icons.login_rounded, size: 19, color: scheme.onSurface),
            ),
            title: Text(
              'Ver tela de login e modos',
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: const Text(
              'Visualize a tela real de escolha de modo, servidor próprio, senha e 2FA.',
            ),
            trailing: Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ServerAuthScreen(
                  initialServerUrl: state.serverUrl,
                ),
              ),
            ),
          ),
          if (state.isDemoMode) ...[
            insetDivider(),
            SwitchListTile(
              key: const Key('settings_simulate_empty_connections'),
              secondary: iconDisc(
                Icon(Icons.link_off_outlined, size: 19, color: scheme.onSurface),
              ),
              title: Text(
                'Simular sem bancos conectados',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Mostra o convite inicial da tela Início em vez dos bancos fictícios.',
              ),
              value: state.simulateNoConnections,
              onChanged: state.setSimulateNoConnections,
            ),
          ],
          ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.lg),
          Text(
            state.isDemoMode
                ? 'GranaPaCá · Open source (AGPL-3.0) · Somente leitura · Dados 100% fictícios na demo'
                : state.isLocalDeviceMode
                ? 'GranaPaCá · Open source (AGPL-3.0) · Modo local · Dados cifrados só neste aparelho'
                : 'GranaPaCá · Open source (AGPL-3.0) · Somente leitura · Instância própria',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmStartLocalDevice(
    BuildContext context,
    AppState state,
  ) async {
    final restored = await state.restoreLocalDeviceFromCache();
    if (!context.mounted) return;
    if (restored) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Modo local restaurado · dados cifrados carregados deste aparelho.',
          ),
        ),
      );
      return;
    }
    await state.startLocalDeviceMode();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Modo local ativado · dados cifrados salvos só neste aparelho.',
        ),
      ),
    );
  }

  Future<void> _showMigrateToServerDialog(
    BuildContext context,
    AppState state,
  ) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.dns_outlined,
          color: Theme.of(dialogContext).colorScheme.primary,
        ),
        title: const Text('Migrar para servidor próprio'),
        content: const Text(
          'Se quiser sincronização automática via Open Finance e acesso em '
          'vários dispositivos, você pode conectar a sua própria instância do '
          'GranaPaCá. Dica: gere um Backup JSON antes para guardar uma cópia '
          'dos seus lançamentos locais.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReceiptsExportScreen(),
                ),
              );
            },
            child: const Text('Exportar Backup JSON'),
          ),
          FilledButton(
            key: const Key('dialog_migrate_open_server_auth'),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      ServerAuthScreen(initialServerUrl: state.serverUrl),
                ),
              );
            },
            child: const Text('Conectar ao meu servidor'),
          ),
        ],
      ),
    );
  }

  Future<void> _showDemoServerDialog(BuildContext context) {
    final state = AppScope.of(context);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.dns_outlined,
          color: Theme.of(dialogContext).colorScheme.primary,
        ),
        title: const Text('Configurar servidor'),
        content: const Text(
          'Este recurso só funciona na sua instância self-hosted do GranaPaCá. '
          'No modo demonstração, o app roda apenas com dados fictícios e não se '
          'conecta a bancos reais nem a servidores externos.',
        ),
        actions: [
          if (state.apiClient.isTransportSupported)
            TextButton(
              key: const Key('dialog_open_server_auth'),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ServerAuthScreen(),
                  ),
                );
              },
              child: const Text('Conectar instância'),
            ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }
}

class _LocalVaultAndGpacaCardBody extends StatelessWidget {
  const _LocalVaultAndGpacaCardBody({
    required this.state,
    required this.controller,
    required this.discBg,
  });

  final AppState state;
  final VaultAndSharedController controller;
  final Color discBg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final lastBackup = controller.lastGpacaBackupAtUtc;
    final overdue = controller.isBackupOverdue;

    final statusSubtitle = lastBackup == null
        ? '${controller.vaultStorageSubtitlePrefix} · nenhuma cópia .gpaca exportada ainda'
        : '${controller.vaultStorageSubtitlePrefix} · última cópia .gpaca em ${formatFullDate(lastBackup.toLocal())}';

    return Padding(
      padding: const EdgeInsets.all(GranaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            key: const Key('settings_local_vault_status'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tokens.mata.withValues(alpha: isDark ? 0.18 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.enhanced_encryption_outlined,
                  size: 19,
                  color: tokens.mata,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          controller.vaultStorageTitle,
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.mata.withValues(
                              alpha: isDark ? 0.18 : 0.11,
                            ),
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                          ),
                          child: Text(
                            'Cifrado',
                            style: TextStyle(
                              fontFamily: granaBrandFontFamily,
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
                      statusSubtitle,
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                        height: 1.38,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (overdue) ...[
            const SizedBox(height: GranaSpacing.md),
            Container(
              key: const Key('settings_gpaca_overdue_notice'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(GranaRadius.field),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: isDark ? 0.34 : 0.22),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.history_edu_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      lastBackup == null
                          ? 'Lembrete calmo: guarde uma primeira cópia cifrada (.gpaca) fora deste aparelho.'
                          : 'Sua última cópia .gpaca tem mais de 14 dias. Quando puder, exporte um arquivo atualizado.',
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 12.5,
                        height: 1.36,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: GranaSpacing.md),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.tonalIcon(
                key: const Key('settings_export_gpaca_button'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _ExportGpacaDialog(
                    controller: controller,
                    onCompleted: () => state.markGuideChecklistStep(
                      AppState.checklistStepBackup,
                    ),
                  ),
                ),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Exportar .gpaca'),
              ),
              OutlinedButton.icon(
                key: const Key('settings_restore_gpaca_button'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _RestoreGpacaDialog(
                    controller: controller,
                    onCompleted: () => state.markGuideChecklistStep(
                      AppState.checklistStepBackup,
                    ),
                  ),
                ),
                icon: const Icon(Icons.restore_rounded, size: 18),
                label: const Text('Restaurar .gpaca'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SharedExpensesCardBody extends StatelessWidget {
  const _SharedExpensesCardBody({
    required this.state,
    required this.controller,
    required this.discBg,
  });

  final AppState state;
  final VaultAndSharedController controller;
  final Color discBg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final shared = controller.sharedExpenses;
    final month = state.spendingMonth;
    final summary = controller.monthlySummary(month);
    final monthEntries = shared.activeEntriesForMonth(month);

    Widget modeChip(SharedSplitMode mode, Key key) {
      final selected = shared.splitMode == mode;
      return Semantics(
        button: true,
        selected: selected,
        excludeSemantics: true,
        label: 'Regra de divisão ${mode.label}',
        child: GranaFocusRing(
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          onPrimary: selected,
          builder: (context, focused, onFocusChange) => Material(
            color: Colors.transparent,
            child: InkWell(
              key: key,
              onTap: () => controller.configureSharedHousehold(splitMode: mode),
              onFocusChange: onFocusChange,
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: GranaSpacing.alvoDeToque,
                  minHeight: GranaSpacing.alvoDeToque,
                ),
                child: AnimatedContainer(
                  duration: GranaMotion.duration(context, GranaMotion.fast),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: granaFlamePillDecoration(
                    context,
                    selected: selected,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          mode.label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: selected
                                ? granaBrandFontFamily
                                : granaUiFontFamily,
                            fontSize: 12.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: selected
                                ? granaOnAccentColor(context)
                                : (tokens.highContrast
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('settings_shared_expenses_switch'),
          secondary: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: discBg, shape: BoxShape.circle),
            child: Icon(
              Icons.people_outline_rounded,
              size: 19,
              color: shared.enabled ? scheme.primary : scheme.onSurface,
            ),
          ),
          title: Text(
            'Modo Casal / Casa (local-first)',
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          subtitle: const Text(
            'Rateio em centavos exatos (50/50 ou proporcional à renda) e troca '
            'de deltas cifrados sem servidor central.',
          ),
          value: shared.enabled,
          onChanged: controller.setSharedExpensesEnabled,
        ),
        if (shared.enabled) ...[
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: scheme.outlineVariant.withValues(alpha: isDark ? 0.85 : 0.65),
          ),
          Padding(
            padding: const EdgeInsets.all(GranaSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'REGRA DE DIVISÃO',
                  style: granaSectionEyebrowStyle(scheme),
                ),
                const SizedBox(height: GranaSpacing.sm),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    modeChip(
                      SharedSplitMode.fiftyFifty,
                      const Key('settings_shared_mode_fifty_fifty'),
                    ),
                    modeChip(
                      SharedSplitMode.incomeProportional,
                      const Key('settings_shared_mode_proportional'),
                    ),
                  ],
                ),
                const SizedBox(height: GranaSpacing.md),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: discBg,
                    borderRadius: BorderRadius.circular(GranaRadius.field),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _ParticipantIncomePill(
                            name: shared.participantA.displayName,
                            incomeCents: shared.participantA.monthlyIncomeCents,
                            hideValues: state.hideValues,
                          ),
                          _ParticipantIncomePill(
                            name: shared.participantB.displayName,
                            incomeCents: shared.participantB.monthlyIncomeCents,
                            hideValues: state.hideValues,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const Key(
                            'settings_shared_configure_household_button',
                          ),
                          onPressed: () => showDialog<void>(
                            context: context,
                            builder: (_) => _ConfigureHouseholdDialog(
                              controller: controller,
                            ),
                          ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('Editar participantes e rendas'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GranaSpacing.md),
                Container(
                  key: const Key('settings_shared_monthly_summary'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? scheme.surfaceContainer
                        : scheme.surface,
                    borderRadius: BorderRadius.circular(GranaRadius.card),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'Acerto de ${formatMonthYear(month)}',
                            style: TextStyle(
                              fontFamily: granaBrandFontFamily,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                          MoneyText(
                            key: const Key('shared_total_money'),
                            cents: summary.totalSharedCents,
                            hideValues: state.hideValues,
                            style: TextStyle(
                              fontFamily: granaBrandFontFamily,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _ParticipantMonthBreakdownRow(
                        name: shared.participantA.displayName,
                        paidCents: summary.paidByACents,
                        fairShareCents: summary.fairShareACents,
                        hideValues: state.hideValues,
                      ),
                      const SizedBox(height: 4),
                      _ParticipantMonthBreakdownRow(
                        name: shared.participantB.displayName,
                        paidCents: summary.paidByBCents,
                        fairShareCents: summary.fairShareBCents,
                        hideValues: state.hideValues,
                      ),
                      const SizedBox(height: 10),
                      if (summary.entryCount == 0 &&
                          summary.totalSettledCents == 0)
                        Text(
                          'Nenhuma despesa compartilhada neste mês.',
                          style: TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else if (summary.isSettled)
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 16,
                              color: tokens.mata,
                            ),
                            Text(
                              'Acerto mensal quitado · zero impacto em categorias de gasto',
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tokens.mata,
                              ),
                            ),
                          ],
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${shared.nameFor(summary.debtorId!)} transfere para '
                              '${shared.nameFor(summary.creditorId!)}:',
                              style: TextStyle(
                                fontFamily: granaUiFontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                            ),
                            MoneyText(
                              key: const Key('shared_net_due_money'),
                              cents: summary.remainingDueCents,
                              hideValues: state.hideValues,
                              style: TextStyle(
                                fontFamily: granaBrandFontFamily,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (monthEntries.isNotEmpty) ...[
                  const SizedBox(height: GranaSpacing.md),
                  for (final entry in monthEntries.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 2,
                        children: [
                          Text(
                            '${entry.description} · pago por ${shared.nameFor(entry.payerId)}',
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          MoneyText(
                            cents: entry.amountCents,
                            hideValues: state.hideValues,
                            style: TextStyle(
                              fontFamily: granaUiFontFamily,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                const SizedBox(height: GranaSpacing.md),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('settings_shared_add_expense_button'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => _AddSharedExpenseDialog(
                          controller: controller,
                          defaultMonth: month,
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Nova despesa'),
                    ),
                    if (!summary.isSettled && summary.remainingDueCents > 0)
                      FilledButton.icon(
                        key: const Key('settings_shared_settle_month_button'),
                        onPressed: () async {
                          await controller.recordMonthlySettlement(
                            month: month,
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Acerto mensal registrado sem alterar totais de gasto por categoria.',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.handshake_outlined, size: 18),
                        label: const Text('Registrar acerto'),
                      ),
                    OutlinedButton.icon(
                      key: const Key('settings_shared_export_delta_button'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => _ExportSharedDeltaDialog(
                          controller: controller,
                          month: month,
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 17),
                      label: const Text('Exportar delta'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('settings_shared_import_delta_button'),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            _ImportSharedDeltaDialog(controller: controller),
                      ),
                      icon: const Icon(Icons.file_download_outlined, size: 18),
                      label: const Text('Importar delta'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ParticipantIncomePill extends StatelessWidget {
  const _ParticipantIncomePill({
    required this.name,
    required this.incomeCents,
    required this.hideValues,
  });

  final String name;
  final int incomeCents;
  final bool hideValues;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '$name · renda ',
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        MoneyText(
          cents: incomeCents,
          hideValues: hideValues,
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ParticipantMonthBreakdownRow extends StatelessWidget {
  const _ParticipantMonthBreakdownRow({
    required this.name,
    required this.paidCents,
    required this.fairShareCents,
    required this.hideValues,
  });

  final String name;
  final int paidCents;
  final int fairShareCents;
  final bool hideValues;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labelStyle = TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 12.5,
      color: scheme.onSurfaceVariant,
    );
    final valueStyle = TextStyle(
      fontFamily: granaUiFontFamily,
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    return Wrap(
      spacing: 4,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('$name pagou ', style: labelStyle),
        MoneyText(cents: paidCents, hideValues: hideValues, style: valueStyle),
        Text(' · parte justa ', style: labelStyle),
        MoneyText(
          cents: fairShareCents,
          hideValues: hideValues,
          style: valueStyle,
        ),
      ],
    );
  }
}

class _ExportGpacaDialog extends StatefulWidget {
  const _ExportGpacaDialog({required this.controller, this.onCompleted});

  final VaultAndSharedController controller;
  final VoidCallback? onCompleted;

  @override
  State<_ExportGpacaDialog> createState() => _ExportGpacaDialogState();
}

class _ExportGpacaDialogState extends State<_ExportGpacaDialog> {
  final TextEditingController _passphraseController = TextEditingController();
  String? _exportedArmored;
  String? _savedNotice;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _error = null;
      _savedNotice = null;
    });
    try {
      final armored = await widget.controller.exportGpacaArmored(
        passphrase: _passphraseController.text,
      );
      if (!mounted) return;
      widget.onCompleted?.call();
      setState(() => _exportedArmored = armored);
    } on GpacaBackupException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadGpacaFile() async {
    final armored = _exportedArmored;
    if (armored == null || armored.isEmpty) return;
    final now = DateTime.now();
    final dateTag =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    setState(() {
      _error = null;
      _savedNotice = null;
    });
    try {
      final appLock = AppScope.readMaybe(context)?.appLock;
      final result = appLock != null
          ? await appLock.runWithExternalActivity(
              ExternalActivityScope.fileSave,
              () => saveTextFile(
                fileName: 'granapaca-backup-$dateTag.gpaca',
                content: armored,
                mimeType: 'application/octet-stream',
              ),
              preserveReturnGraceOnError: (error) =>
                  error is FileTransferException &&
                  error.code == 'save_cancelled',
            )
          : await saveTextFile(
              fileName: 'granapaca-backup-$dateTag.gpaca',
              content: armored,
              mimeType: 'application/octet-stream',
            );
      if (!mounted) return;
      final message = describeFileSaveSuccess(result);
      setState(() => _savedNotice = message);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } on FileTransferException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Exportar backup cifrado (.gpaca)'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'O arquivo .gpaca compacta e cifra suas contas, lançamentos, '
                'regras, metas e despesas compartilhadas. Guarde a frase-senha: '
                'sem ela não há recuperação.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: GranaSpacing.md),
              TextField(
                key: const Key('gpaca_export_passphrase_field'),
                controller: _passphraseController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(
                  labelText: 'Frase-senha (mínimo 8 caracteres)',
                ),
              ),
              if (_savedNotice != null) ...[
                const SizedBox(height: GranaSpacing.xs),
                Text(
                  _savedNotice!,
                  key: const Key('gpaca_export_saved_notice'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  key: const Key('gpaca_export_error_text'),
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (_exportedArmored != null) ...[
                const SizedBox(height: GranaSpacing.md),
                SelectableText(
                  _exportedArmored!,
                  key: const Key('gpaca_export_output_text'),
                  maxLines: 4,
                  style: const TextStyle(fontSize: 11.5),
                ),
                const SizedBox(height: GranaSpacing.sm),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('gpaca_download_file_button'),
                      onPressed: _downloadGpacaFile,
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('Baixar arquivo .gpaca'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('gpaca_copy_output_button'),
                      onPressed: () async {
                        await SensitiveClipboard.copy(
                          _exportedArmored!,
                          label: 'Pacote .gpaca',
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Pacote .gpaca copiado.'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Copiar pacote .gpaca'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
        FilledButton(
          key: const Key('gpaca_export_confirm_button'),
          onPressed: _busy ? null : _generate,
          child: Text(_busy ? 'Cifrando...' : 'Gerar .gpaca'),
        ),
      ],
    );
  }
}

class _RestoreGpacaDialog extends StatefulWidget {
  const _RestoreGpacaDialog({required this.controller, this.onCompleted});

  final VaultAndSharedController controller;
  final VoidCallback? onCompleted;

  @override
  State<_RestoreGpacaDialog> createState() => _RestoreGpacaDialogState();
}

class _RestoreGpacaDialogState extends State<_RestoreGpacaDialog> {
  final TextEditingController _payloadController = TextEditingController();
  final TextEditingController _passphraseController = TextEditingController();
  String? _selectedFileLabel;
  String? _error;
  bool _busy = false;

  Future<void> _pickGpacaFile() async {
    setState(() => _error = null);
    try {
      final appLock = AppScope.readMaybe(context)?.appLock;
      final picked = appLock != null
          ? await appLock.runWithExternalActivity(
              ExternalActivityScope.filePicker,
              () => fileTransferDriver.pickFile(
                allowedExtensions: const ['.gpaca'],
                maxBytes: maxGpacaBackupBytes,
              ),
            )
          : await fileTransferDriver.pickFile(
              allowedExtensions: const ['.gpaca'],
              maxBytes: maxGpacaBackupBytes,
            );
      if (picked == null || !mounted) return;
      validateFileExtension(picked.fileName, const ['.gpaca']);
      validateFileSize(picked.bytes.length, maxGpacaBackupBytes);
      final text = picked.decodeUtf8();
      if (text.trim().isEmpty) {
        throw const FileTransferException(
          code: 'empty_file',
          message: 'O arquivo selecionado está vazio.',
        );
      }
      setState(() {
        _payloadController.text = text;
        _selectedFileLabel =
            '${picked.fileName} (${formatByteSizePtBr(picked.bytes.length)})';
      });
    } on FileTransferException catch (error) {
      if (!mounted) return;
      setState(() {
        _payloadController.clear();
        _selectedFileLabel = null;
        _error = error.message;
      });
    }
  }

  @override
  void dispose() {
    _payloadController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final count = await widget.controller.restoreGpacaArmored(
        armoredInput: _payloadController.text,
        passphrase: _passphraseController.text,
      );
      if (!mounted) return;
      widget.onCompleted?.call();
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backup .gpaca restaurado com sucesso ($count lançamento(s)).',
          ),
        ),
      );
    } on GpacaBackupException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Restaurar backup cifrado (.gpaca)'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'A integridade e a frase-senha são conferidas antes de '
                'substituir o cofre atual. Se houver erro, seus dados atuais '
                'permanecem intactos.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: GranaSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('gpaca_pick_file_button'),
                  onPressed: _busy ? null : _pickGpacaFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('Escolher arquivo .gpaca'),
                ),
              ),
              if (_selectedFileLabel != null) ...[
                const SizedBox(height: GranaSpacing.xs),
                Text(
                  'Arquivo selecionado: $_selectedFileLabel',
                  key: const Key('gpaca_selected_file_label'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('gpaca_restore_payload_field'),
                controller: _payloadController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Conteúdo do arquivo .gpaca (ou cole aqui)',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('gpaca_restore_passphrase_field'),
                controller: _passphraseController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(
                  labelText: 'Frase-senha do backup',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  key: const Key('gpaca_restore_error_text'),
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('gpaca_restore_confirm_button'),
          onPressed: _busy ? null : _restore,
          child: Text(_busy ? 'Verificando...' : 'Restaurar'),
        ),
      ],
    );
  }
}

class _ConfigureHouseholdDialog extends StatefulWidget {
  const _ConfigureHouseholdDialog({required this.controller});

  final VaultAndSharedController controller;

  @override
  State<_ConfigureHouseholdDialog> createState() =>
      _ConfigureHouseholdDialogState();
}

class _ConfigureHouseholdDialogState extends State<_ConfigureHouseholdDialog> {
  late final TextEditingController _nameAController;
  late final TextEditingController _incomeAController;
  late final TextEditingController _nameBController;
  late final TextEditingController _incomeBController;
  String? _error;

  @override
  void initState() {
    super.initState();
    final shared = widget.controller.sharedExpenses;
    _nameAController = TextEditingController(
      text: shared.participantA.displayName,
    );
    _incomeAController = TextEditingController(
      text: (shared.participantA.monthlyIncomeCents / 100)
          .toStringAsFixed(2)
          .replaceAll('.', ','),
    );
    _nameBController = TextEditingController(
      text: shared.participantB.displayName,
    );
    _incomeBController = TextEditingController(
      text: (shared.participantB.monthlyIncomeCents / 100)
          .toStringAsFixed(2)
          .replaceAll('.', ','),
    );
  }

  @override
  void dispose() {
    _nameAController.dispose();
    _incomeAController.dispose();
    _nameBController.dispose();
    _incomeBController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final incA = parseBrlToCents(_incomeAController.text);
    final incB = parseBrlToCents(_incomeBController.text);
    if (incA == null || incA < 0 || incB == null || incB < 0) {
      setState(() => _error = 'Informe rendas válidas em reais (ex.: 5000,00).');
      return;
    }
    await widget.controller.configureSharedHousehold(
      nameA: _nameAController.text,
      incomeACents: incA,
      nameB: _nameBController.text,
      incomeBCents: incB,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Participantes da casa'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('shared_name_a_field'),
                controller: _nameAController,
                decoration: const InputDecoration(
                  labelText: 'Nome local · Participante 1',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('shared_income_a_field'),
                controller: _incomeAController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Renda mensal · Participante 1 (R\$)',
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              TextField(
                key: const Key('shared_name_b_field'),
                controller: _nameBController,
                decoration: const InputDecoration(
                  labelText: 'Nome local · Participante 2',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('shared_income_b_field'),
                controller: _incomeBController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Renda mensal · Participante 2 (R\$)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  style: TextStyle(color: scheme.error, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('shared_save_household_button'),
          onPressed: _save,
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

class _AddSharedExpenseDialog extends StatefulWidget {
  const _AddSharedExpenseDialog({
    required this.controller,
    required this.defaultMonth,
  });

  final VaultAndSharedController controller;
  final DateTime defaultMonth;

  @override
  State<_AddSharedExpenseDialog> createState() =>
      _AddSharedExpenseDialogState();
}

class _AddSharedExpenseDialogState extends State<_AddSharedExpenseDialog> {
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  String _payerId = sharedParticipantAId;
  final SpendingCategory _category = SpendingCategory.housing;
  String? _error;

  @override
  void dispose() {
    _descController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final desc = _descController.text.trim();
    final cents = parseBrlToCents(_amountController.text);
    if (desc.isEmpty || cents == null || cents <= 0) {
      setState(() {
        _error = 'Informe descrição e valor positivo (ex.: 180,50).';
      });
      return;
    }
    final today = widget.controller.state.effectiveDataset.today;
    final date = (today.year == widget.defaultMonth.year &&
            today.month == widget.defaultMonth.month)
        ? today
        : DateTime(widget.defaultMonth.year, widget.defaultMonth.month, 15);
    await widget.controller.addSharedExpense(
      description: desc,
      amountCents: cents,
      date: date,
      payerId: _payerId,
      category: _category,
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shared = widget.controller.sharedExpenses;
    return AlertDialog(
      title: const Text('Nova despesa compartilhada'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('shared_add_desc_field'),
                controller: _descController,
                decoration: const InputDecoration(
                  labelText: 'Descrição (ex.: Mercado da quinzena)',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('shared_add_amount_field'),
                controller: _amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Valor total (R\$)',
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              Text(
                'QUEM PAGOU',
                style: granaSectionEyebrowStyle(scheme),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    key: const Key('shared_payer_a_chip'),
                    label: Text(shared.participantA.displayName),
                    selected: _payerId == sharedParticipantAId,
                    onSelected: (_) =>
                        setState(() => _payerId = sharedParticipantAId),
                  ),
                  ChoiceChip(
                    key: const Key('shared_payer_b_chip'),
                    label: Text(shared.participantB.displayName),
                    selected: _payerId == sharedParticipantBId,
                    onSelected: (_) =>
                        setState(() => _payerId = sharedParticipantBId),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  style: TextStyle(color: scheme.error, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('shared_add_confirm_button'),
          onPressed: _submit,
          child: const Text('Adicionar'),
        ),
      ],
    );
  }
}

class _ExportSharedDeltaDialog extends StatefulWidget {
  const _ExportSharedDeltaDialog({
    required this.controller,
    required this.month,
  });

  final VaultAndSharedController controller;
  final DateTime month;

  @override
  State<_ExportSharedDeltaDialog> createState() =>
      _ExportSharedDeltaDialogState();
}

class _ExportSharedDeltaDialogState extends State<_ExportSharedDeltaDialog> {
  final TextEditingController _passphraseController = TextEditingController();
  String? _deltaArmored;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _exportDelta() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final delta = await widget.controller.exportSharedDeltaArmored(
        passphrase: _passphraseController.text,
        month: widget.month,
      );
      if (!mounted) return;
      setState(() => _deltaArmored = delta);
    } on GpacaBackupException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Exportar delta cifrado da casa'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Gera um pacote delta cifrado com UUIDv7 para enviar à outra '
                'pessoa pelo canal que preferir, sem servidor central.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: GranaSpacing.md),
              TextField(
                key: const Key('shared_delta_export_passphrase_field'),
                controller: _passphraseController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(
                  labelText: 'Frase-senha combinada da casa (mín. 8 caracteres)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  style: TextStyle(color: scheme.error, fontSize: 12.5),
                ),
              ],
              if (_deltaArmored != null) ...[
                const SizedBox(height: GranaSpacing.md),
                SelectableText(
                  _deltaArmored!,
                  key: const Key('shared_delta_export_output'),
                  maxLines: 4,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
        FilledButton(
          key: const Key('shared_delta_export_confirm_button'),
          onPressed: _busy ? null : _exportDelta,
          child: Text(_busy ? 'Cifrando...' : 'Gerar delta'),
        ),
      ],
    );
  }
}

class _ImportSharedDeltaDialog extends StatefulWidget {
  const _ImportSharedDeltaDialog({required this.controller});

  final VaultAndSharedController controller;

  @override
  State<_ImportSharedDeltaDialog> createState() =>
      _ImportSharedDeltaDialogState();
}

class _ImportSharedDeltaDialogState extends State<_ImportSharedDeltaDialog> {
  final TextEditingController _payloadController = TextEditingController();
  final TextEditingController _passphraseController = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _payloadController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _importDelta() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.controller.importSharedDeltaArmored(
        armoredInput: _payloadController.text,
        passphrase: _passphraseController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Delta sincronizado: ${res.addedEntries} novo(s), '
            '${res.skippedDuplicateEntries} duplicado(s) ignorado(s).',
          ),
        ),
      );
    } on GpacaBackupException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Importar delta cifrado'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('shared_delta_import_payload_field'),
                controller: _payloadController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Pacote delta recebido',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('shared_delta_import_passphrase_field'),
                controller: _passphraseController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(
                  labelText: 'Frase-senha combinada da casa',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  key: const Key('shared_delta_import_error_text'),
                  style: TextStyle(color: scheme.error, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('shared_delta_import_confirm_button'),
          onPressed: _busy ? null : _importDelta,
          child: Text(_busy ? 'Mesclando...' : 'Importar'),
        ),
      ],
    );
  }
}

class _PurgeAccountDialog extends StatefulWidget {
  const _PurgeAccountDialog({required this.state});

  final AppState state;

  @override
  State<_PurgeAccountDialog> createState() => _PurgeAccountDialogState();
}

class _PurgeAccountDialogState extends State<_PurgeAccountDialog> {
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _totpController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    _totpController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final confirmText = _confirmController.text.trim();
    if (_passwordController.text.isEmpty || _totpController.text.trim().isEmpty) {
      setState(() {
        _error = 'Informe sua senha e o código do autenticador (2FA).';
      });
      return;
    }
    if (confirmText != 'APAGAR TUDO') {
      setState(() {
        _error = 'Digite exatamente APAGAR TUDO para confirmar.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await widget.state.purgeAccount(
        password: _passwordController.text,
        totpCode: _totpController.text.trim(),
        confirmationText: confirmText,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: scheme.error),
      title: const Text('Apagar conta permanentemente'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Esta ação remove permanentemente sua conta proprietária, '
                'conexões, transações, regras, orçamentos, metas e histórico '
                'do servidor e deste aparelho. Não é possível desfazer.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: GranaSpacing.md),
              TextField(
                key: const Key('purge_password_field'),
                controller: _passwordController,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                decoration: const InputDecoration(labelText: 'Senha atual'),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('purge_totp_field'),
                controller: _totpController,
                enableSuggestions: false,
                autocorrect: false,
                enableIMEPersonalizedLearning: false,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Código do autenticador (6 dígitos)',
                ),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('purge_confirmation_field'),
                controller: _confirmController,
                decoration: const InputDecoration(
                  labelText: 'Digite APAGAR TUDO para confirmar',
                  hintText: 'APAGAR TUDO',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: GranaSpacing.sm),
                Text(
                  _error!,
                  key: const Key('purge_error_text'),
                  style: TextStyle(
                    color: scheme.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('purge_confirm_button'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _submitting ? null : _submit,
          child: Text(_submitting ? 'Apagando...' : 'Apagar tudo'),
        ),
      ],
    );
  }
}
