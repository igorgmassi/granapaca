import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';
import '../theme/pacoca_mascot.dart';
import '../widgets/toca_clay_art.dart';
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

/// Settings screen covering privacy, app lock, theme, rules, review queue,
/// profile guide, bank connections, server authentication, active sessions,
/// and demo controls (RF-01..05, RF-08, RF-12..14, RF-27, RF-31, RF-63).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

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
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final activeRuleCount = state.rules.where((r) => r.isActive).length;
    final reviewGroupCount = state.reviewQueueGroups.length;
    final lock = state.appLock;

    final discBg = isDark
        ? Colors.white.withValues(alpha: 0.065)
        : const Color(0xFFF2F2F6);

    Widget iconDisc(Widget icon, {Color? bg}) => Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: bg ?? discBg, shape: BoxShape.circle),
      child: Center(child: icon),
    );

    Widget sectionEyebrow(String text) => Padding(
      padding: const EdgeInsets.only(left: 4, bottom: GranaSpacing.sm),
      child: Text(
        text.toUpperCase(),
        style: granaSectionEyebrowStyle(scheme),
      ),
    );

    Widget groupedCard(List<Widget> children) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(GranaRadius.bento),
        boxShadow: isDark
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
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranaRadius.bento),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.045),
            width: 0.9,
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
      color: scheme.outlineVariant.withValues(alpha: isDark ? 0.85 : 0.65),
    );

    Widget themePill(ThemeMode mode, String label, IconData icon) {
      final selected = state.themeMode == mode;
      return Expanded(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => state.setThemeMode(mode),
            borderRadius: BorderRadius.circular(GranaRadius.pill),
            child: AnimatedContainer(
              duration: GranaMotion.duration(context, GranaMotion.fast),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              decoration: BoxDecoration(
                gradient: selected
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [tokens.accentPillStart, tokens.accentPillEnd],
                      )
                    : null,
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: tokens.accentGlow.withValues(
                            alpha: isDark ? 0.34 : 0.28,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? Colors.white : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: selected
                            ? granaBrandFontFamily
                            : granaUiFontFamily,
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w600,
                        color: selected
                            ? Colors.white
                            : scheme.onSurfaceVariant,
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

    final modeLabel = state.isDemoMode
        ? 'Demonstração'
        : state.isLocalDeviceMode
        ? 'Cofre local cifrado'
        : 'Instância própria';
    final modeColor = state.isLocalDeviceMode ? tokens.mata : scheme.primary;

    return TocaScrollFadeEdge(
      topHeight: 14,
      bottomHeight: 24,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          GranaSpacing.lg,
          GranaSpacing.md,
          GranaSpacing.lg,
          GranaSpacing.xxl,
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
                        Row(
                          children: [
                            Text(
                              'GranaPaCá',
                              style: textTheme.titleMedium?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Container(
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
            durationMs: 500,
            slideY: 34,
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
            delayMs: 205,
            durationMs: 500,
            slideY: 34,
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
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: discBg,
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                          ),
                          child: Row(
                            children: [
                              themePill(
                                ThemeMode.system,
                                'Sistema',
                                Icons.brightness_auto_outlined,
                              ),
                              themePill(
                                ThemeMode.light,
                                'Claro',
                                Icons.light_mode_outlined,
                              ),
                              themePill(
                                ThemeMode.dark,
                                'Escuro',
                                Icons.dark_mode_outlined,
                              ),
                            ],
                          ),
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
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: discBg,
                            borderRadius: BorderRadius.circular(
                              GranaRadius.pill,
                            ),
                          ),
                          child: Row(
                            children: [
                              for (final option in [
                                (
                                  style: DockActionStyle.integratedPearl,
                                  key: const Key('settings_dock_style_pearl'),
                                  label: 'Pérola integrado',
                                  icon: Icons.adjust_rounded,
                                ),
                                (
                                  style: DockActionStyle.elevatedFlame,
                                  key: const Key(
                                    'settings_dock_style_elevated',
                                  ),
                                  label: 'Laranja elevado',
                                  icon: Icons.add_circle_rounded,
                                ),
                              ])
                                Expanded(
                                  child: Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      key: option.key,
                                      onTap: () => state.setDockActionStyle(
                                        option.style,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        GranaRadius.pill,
                                      ),
                                      child: AnimatedContainer(
                                        duration: GranaMotion.duration(
                                          context,
                                          GranaMotion.fast,
                                        ),
                                        curve: Curves.easeOutCubic,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          gradient:
                                              state.dockActionStyle ==
                                                  option.style
                                              ? LinearGradient(
                                                  begin: Alignment.topLeft,
                                                  end: Alignment.bottomRight,
                                                  colors: [
                                                    tokens.accentPillStart,
                                                    tokens.accentPillEnd,
                                                  ],
                                                )
                                              : null,
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                          boxShadow:
                                              state.dockActionStyle ==
                                                  option.style
                                              ? [
                                                  BoxShadow(
                                                    color: tokens.accentGlow
                                                        .withValues(
                                                          alpha: isDark
                                                              ? 0.34
                                                              : 0.28,
                                                        ),
                                                    blurRadius: 12,
                                                    offset: const Offset(0, 3),
                                                  ),
                                                ]
                                              : null,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              option.icon,
                                              size: 16,
                                              color:
                                                  state.dockActionStyle ==
                                                      option.style
                                                  ? Colors.white
                                                  : scheme.onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                option.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily:
                                                      state.dockActionStyle ==
                                                          option.style
                                                      ? granaBrandFontFamily
                                                      : granaUiFontFamily,
                                                  fontSize: 12.5,
                                                  fontWeight:
                                                      state.dockActionStyle ==
                                                          option.style
                                                      ? FontWeight.w700
                                                      : FontWeight.w600,
                                                  color:
                                                      state.dockActionStyle ==
                                                          option.style
                                                      ? Colors.white
                                                      : scheme.onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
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
                  insetDivider(),
                  SwitchListTile(
                    key: const Key('settings_reduce_animations_switch'),
                    secondary: iconDisc(
                      Icon(
                        state.reduceAnimations
                            ? Icons.bolt_rounded
                            : Icons.animation_rounded,
                        size: 19,
                        color: state.reduceAnimations
                            ? scheme.primary
                            : scheme.onSurface,
                      ),
                    ),
                    title: Text(
                      'Desativar animações',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    subtitle: Text(
                      state.reduceAnimations
                          ? 'Transições e efeitos internos desativados '
                                '(entrada mantida) para máxima leveza.'
                          : 'Desativa transições e efeitos do app (mantendo '
                                'a entrada) para melhorar o desempenho.',
                    ),
                    value: state.reduceAnimations,
                    onChanged: state.setReduceAnimations,
                  ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: GranaSpacing.xl),

          TocaEntrance(
            delayMs: 225,
            durationMs: 500,
            slideY: 34,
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
            durationMs: 420,
            slideY: 24,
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
              durationMs: 380,
              slideY: 16,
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
            delayMs: 45,
            durationMs: 380,
            slideY: 16,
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
                decoration: const InputDecoration(labelText: 'Senha atual'),
              ),
              const SizedBox(height: GranaSpacing.sm),
              TextField(
                key: const Key('purge_totp_field'),
                controller: _totpController,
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
