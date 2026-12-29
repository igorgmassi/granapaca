import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../finance/queries.dart';
import '../services/local_reminders.dart';
import '../state/app_state.dart';
import '../state/vault_and_shared_state.dart';
import '../theme/grana_theme.dart';
import '../theme/grana_widgets.dart';
import '../widgets/toca_clay_art.dart';
import '../widgets/toca_motion.dart';
import 'bank_detail_screen.dart';
import 'connections_screen.dart';

enum _AlertsFilter { all, unread, read }

/// Obsidian & Flame notification center with status hero, filter pills,
/// quick mark-as-read actions, contextual alert styling, and active custom
/// spending alert rules overview (RF-56).
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  _AlertsFilter _filter = _AlertsFilter.all;
  bool _checkedOsNotifications = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checkedOsNotifications) {
      _checkedOsNotifications = true;
      final state = AppScope.of(context);
      final vaultController = VaultAndSharedScope.forState(state);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(vaultController.refreshOsNotificationStatus());
      });
    }
  }

  ({
    IconData icon,
    String clayAsset,
    Color accent,
    String categoryLabel,
    String actionLabel,
  })
  _metaForAlert(AppAlert alert, ColorScheme scheme, GranaTokens tokens) {
    final lowerTitle = alert.title.toLowerCase();
    switch (alert.target) {
      case AlertTarget.bankAurora:
      case AlertTarget.connections:
        if (lowerTitle.contains('fatura') || lowerTitle.contains('cartão')) {
          return (
            icon: Icons.credit_card_rounded,
            clayAsset: 'assets/clay/clay_credit_card.png',
            accent: scheme.primary,
            categoryLabel: 'Cartão e fatura',
            actionLabel: 'Ver fatura',
          );
        }
        return (
          icon: Icons.account_balance_rounded,
          clayAsset: 'assets/clay/clay_transfer.png',
          accent: tokens.milho,
          categoryLabel: 'Conexão bancária',
          actionLabel: 'Revisar conexão',
        );
      case AlertTarget.spending:
        if (lowerTitle.contains('assinatura') ||
            lowerTitle.contains('renovação') ||
            lowerTitle.contains('renova')) {
          return (
            icon: Icons.autorenew_rounded,
            clayAsset: 'assets/clay/clay_piggy_bank.png',
            accent: tokens.rio,
            categoryLabel: 'Assinatura recorrente',
            actionLabel: 'Abrir Gastos',
          );
        }
        if (lowerTitle.contains('orçamento')) {
          return (
            icon: Icons.pie_chart_outline_rounded,
            clayAsset: 'assets/clay/clay_piggy_bank.png',
            accent: scheme.primary,
            categoryLabel: 'Orçamento do mês',
            actionLabel: 'Abrir Gastos',
          );
        }
        return (
          icon: Icons.trending_up_rounded,
          clayAsset: 'assets/clay/clay_piggy_bank.png',
          accent: scheme.primary,
          categoryLabel: 'Limite de gastos',
          actionLabel: 'Abrir Gastos',
        );
      case AlertTarget.settings:
        if (lowerTitle.contains('.gpaca') ||
            lowerTitle.contains('cópia cifrada')) {
          return (
            icon: Icons.enhanced_encryption_outlined,
            clayAsset: 'assets/clay/clay_no_spend.png',
            accent: tokens.mata,
            categoryLabel: 'Backup cifrado (.gpaca)',
            actionLabel: 'Abrir Ajustes',
          );
        }
        return (
          icon: Icons.shield_outlined,
          clayAsset: 'assets/clay/clay_no_spend.png',
          accent: tokens.mata,
          categoryLabel: 'Segurança e sistema',
          actionLabel: 'Abrir Ajustes',
        );
    }
  }

  void _openAlertTarget(
    BuildContext context,
    AppState state,
    VaultAndSharedController vaultController,
    AppAlert alert,
  ) {
    vaultController.markAlertOrReminderRead(alert.id);
    switch (alert.target) {
      case AlertTarget.bankAurora:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                BankDetailScreen(initialBankId: alert.targetBankId ?? 'aurora'),
          ),
        );
      case AlertTarget.connections:
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ConnectionsScreen()),
        );
      case AlertTarget.spending:
        state.selectTab(2);
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      case AlertTarget.settings:
        state.selectTab(4);
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final vaultController = VaultAndSharedScope.forState(state);
    return ListenableBuilder(
      listenable: vaultController,
      builder: (context, _) => _buildContent(context, state, vaultController),
    );
  }

  Widget _buildContent(
    BuildContext context,
    AppState state,
    VaultAndSharedController vaultController,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;

    final allAlerts = vaultController.mergedAlerts();
    final unreadCount = allAlerts.where((a) => !a.isRead).length;
    final readCount = allAlerts.length - unreadCount;
    final visibleAlerts = switch (_filter) {
      _AlertsFilter.all => allAlerts,
      _AlertsFilter.unread => allAlerts.where((a) => !a.isRead).toList(),
      _AlertsFilter.read => allAlerts.where((a) => a.isRead).toList(),
    };
    final alertRules = state.spendingAlertRules;

    Widget filterChip({
      required _AlertsFilter value,
      required String label,
      required int count,
    }) {
      final selected = _filter == value;
      return TocaPressScale(
        pressedScale: 0.96,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('alerts_filter_${value.name}'),
            onTap: () => setState(() => _filter = value),
            borderRadius: BorderRadius.circular(GranaRadius.pill),
            child: AnimatedContainer(
              duration: GranaMotion.duration(context, GranaMotion.fast),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(
                gradient: selected
                    ? LinearGradient(
                        colors: [tokens.accentPillStart, tokens.accentPillEnd],
                      )
                    : null,
                color: selected
                    ? null
                    : (isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.045)),
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                border: Border.all(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.22)
                      : scheme.outlineVariant.withValues(alpha: 0.65),
                ),
              ),
              child: Text(
                '$label ($count)',
                style: TextStyle(
                  fontFamily: granaBrandFontFamily,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return TocaAmbientBackdrop(
      glowIntensity: unreadCount > 0 ? 0.90 : 0.55,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Text(
            'Alertas e notificações',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: scheme.onSurface,
            ),
          ),
          actions: [
            if (unreadCount > 0)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton.icon(
                  key: const Key('alerts_mark_all_read'),
                  onPressed: vaultController.markAllAlertsAndRemindersRead,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: scheme.primary,
                  ),
                  icon: const Icon(Icons.done_all_rounded, size: 17),
                  label: const Text(
                    'Ler tudo',
                    style: TextStyle(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: Column(
          children: [
            if (state.isDemoMode)
              const DemoBanner()
            else if (state.isServerMode && state.isOffline)
              OfflineBanner(
                lastSyncedAt: state.lastSyncedAt,
                onRetry: state.syncFromServer,
              ),
            Expanded(
              child: TocaScrollFadeEdge(
                topHeight: 10,
                bottomHeight: 20,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: GranaSpacing.maxContentWidth,
                    ),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                        GranaSpacing.lg,
                        GranaSpacing.sm,
                        GranaSpacing.lg,
                        GranaSpacing.xxl,
                      ),
                      children: [
                        // Hero Status Card with unified 3D Clay Paçoca
                        TocaEntrance(
                          delayMs: 0,
                          durationMs: 360,
                          slideY: 16,
                          child: TocaLuxurySurface(
                            cornerGlow: true,
                            glowColor: unreadCount > 0
                                ? scheme.primary
                                : tokens.mata,
                            glowAlignment: const Alignment(0.88, -0.82),
                            padding: const EdgeInsets.all(18),
                            child: Row(
                              children: [
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        (unreadCount > 0
                                                ? scheme.primary
                                                : tokens.mata)
                                            .withValues(
                                              alpha: isDark ? 0.16 : 0.10,
                                            ),
                                  ),
                                  child: Center(
                                    child: PacocaClayArtwork(
                                      size: 56,
                                      pose: unreadCount > 0
                                          ? PacocaClayPose.thinking
                                          : PacocaClayPose.cozy,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        unreadCount > 0
                                            ? '$unreadCount aviso(s) aguardando você'
                                            : 'Tudo em dia por aqui',
                                        style: TextStyle(
                                          fontFamily: granaBrandFontFamily,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.2,
                                          color: scheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        unreadCount > 0
                                            ? 'Toque em um alerta para abrir o detalhe ou marque como lido.'
                                            : 'Nenhum alerta pendente no momento — sua toca está tranquila.',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: scheme.onSurfaceVariant,
                                          height: 1.35,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.md),

                        // Quick Filter Pills
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            filterChip(
                              value: _AlertsFilter.all,
                              label: 'Todos',
                              count: allAlerts.length,
                            ),
                            filterChip(
                              value: _AlertsFilter.unread,
                              label: 'Não lidos',
                              count: unreadCount,
                            ),
                            filterChip(
                              value: _AlertsFilter.read,
                              label: 'Lidos',
                              count: readCount,
                            ),
                          ],
                        ),
                        const SizedBox(height: GranaSpacing.md),

                        // Alert cards or cozy empty state
                        if (visibleAlerts.isEmpty)
                          TocaEntrance(
                            delayMs: 40,
                            durationMs: 360,
                            slideY: 14,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 30,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerLow,
                                borderRadius: BorderRadius.circular(
                                  GranaRadius.card,
                                ),
                                border: Border.all(
                                  color: scheme.outlineVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                              child: Column(
                                children: [
                                  const PacocaClayArtwork(
                                    size: 86,
                                    pose: PacocaClayPose.cozy,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    allAlerts.isEmpty
                                        ? 'Nenhum alerta por enquanto'
                                        : _filter == _AlertsFilter.unread
                                        ? 'Nenhum aviso não lido'
                                        : 'Nenhum alerta nesta categoria',
                                    style: TextStyle(
                                      fontFamily: granaBrandFontFamily,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Quando algo importante acontecer nas suas contas ou limites, a Paçoca avisa aqui.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: scheme.onSurfaceVariant,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          for (final (index, alert)
                              in visibleAlerts.indexed) ...[
                            () {
                              final meta = _metaForAlert(alert, scheme, tokens);
                              final isUnread = !alert.isRead;
                              return TocaEntrance(
                                delayMs: (index * 55).clamp(0, 220),
                                durationMs: 340,
                                slideY: 14,
                                child: TocaPressScale(
                                  pressedScale: 0.985,
                                  child: Material(
                                    color: isUnread
                                        ? Color.alphaBlend(
                                            scheme.primaryContainer.withValues(
                                              alpha: isDark ? 0.45 : 0.42,
                                            ),
                                            scheme.surfaceContainerLow,
                                          )
                                        : scheme.surfaceContainerLow,
                                    clipBehavior: Clip.antiAlias,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      side: BorderSide(
                                        color: isUnread
                                            ? meta.accent.withValues(
                                                alpha: isDark ? 0.48 : 0.36,
                                              )
                                            : scheme.outlineVariant.withValues(
                                                alpha: isDark ? 0.70 : 0.55,
                                              ),
                                        width: isUnread ? 1.3 : 1.0,
                                      ),
                                    ),
                                    child: InkWell(
                                      key: Key('alert_tile_${alert.id}'),
                                      onTap: () => _openAlertTarget(
                                        context,
                                        state,
                                        vaultController,
                                        alert,
                                      ),
                                      child: IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            // Crisp left priority stripe for unread alerts
                                            AnimatedContainer(
                                              duration: GranaMotion.duration(
                                                context,
                                                GranaMotion.fast,
                                              ),
                                              width: isUnread ? 4 : 0,
                                              color: meta.accent,
                                            ),
                                            Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  16,
                                                ),
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Container(
                                                          width: 40,
                                                          height: 40,
                                                          decoration: BoxDecoration(
                                                            color: isUnread
                                                                ? meta.accent.withValues(
                                                                    alpha:
                                                                        isDark
                                                                        ? 0.20
                                                                        : 0.13,
                                                                  )
                                                                : (isDark
                                                                      ? Colors.white.withValues(
                                                                          alpha:
                                                                              0.06,
                                                                        )
                                                                      : Colors.black.withValues(
                                                                          alpha:
                                                                              0.045,
                                                                        )),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  12,
                                                                ),
                                                          ),
                                                          child: Center(
                                                            child: Image.asset(
                                                              meta.clayAsset,
                                                              width: 28,
                                                              height: 28,
                                                              fit: BoxFit
                                                                  .contain,
                                                              filterQuality:
                                                                  FilterQuality
                                                                      .medium,
                                                              gaplessPlayback:
                                                                  true,
                                                              errorBuilder:
                                                                  (
                                                                    _,
                                                                    _,
                                                                    _,
                                                                  ) => Icon(
                                                                    meta.icon,
                                                                    size: 20,
                                                                    color:
                                                                        isUnread
                                                                        ? meta.accent
                                                                        : scheme
                                                                              .onSurfaceVariant,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 12,
                                                        ),
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Wrap(
                                                                spacing: 6,
                                                                runSpacing: 2,
                                                                crossAxisAlignment:
                                                                    WrapCrossAlignment
                                                                        .center,
                                                                children: [
                                                                  Text(
                                                                    meta.categoryLabel
                                                                        .toUpperCase(),
                                                                    maxLines: 2,
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                    style: TextStyle(
                                                                      fontFamily:
                                                                          granaBrandFontFamily,
                                                                      fontSize:
                                                                          10.5,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w800,
                                                                      letterSpacing:
                                                                          0.7,
                                                                      color:
                                                                          isUnread
                                                                          ? meta.accent
                                                                          : scheme.onSurfaceVariant,
                                                                    ),
                                                                  ),
                                                                  Text(
                                                                    '· ${alert.dateLabel}',
                                                                    style: TextStyle(
                                                                      fontSize:
                                                                          11,
                                                                      color: scheme
                                                                          .onSurfaceVariant,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                              const SizedBox(
                                                                height: 3,
                                                              ),
                                                              Text(
                                                                maskCurrencyText(
                                                                  alert.title,
                                                                  state
                                                                      .hideValues,
                                                                ),
                                                                semanticsLabel:
                                                                    maskedSemanticsLabel(
                                                                      alert
                                                                          .title,
                                                                      state
                                                                          .hideValues,
                                                                    ),
                                                                style: TextStyle(
                                                                  fontFamily:
                                                                      granaBrandFontFamily,
                                                                  fontSize:
                                                                      15.5,
                                                                  fontWeight:
                                                                      isUnread
                                                                      ? FontWeight
                                                                            .w800
                                                                      : FontWeight
                                                                            .w600,
                                                                  height: 1.24,
                                                                  color: scheme
                                                                      .onSurface,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        if (isUnread) ...[
                                                          const SizedBox(
                                                            width: 6,
                                                          ),
                                                          IconButton(
                                                            key: Key(
                                                              'alert_mark_read_${alert.id}',
                                                            ),
                                                            tooltip: 'Marcar como lido',
                                                            constraints: const BoxConstraints(
                                                              minWidth:
                                                                  GranaSpacing
                                                                      .alvoDeToque,
                                                              minHeight:
                                                                  GranaSpacing
                                                                      .alvoDeToque,
                                                            ),
                                                            onPressed: () =>
                                                                vaultController
                                                                    .markAlertOrReminderRead(
                                                                      alert.id,
                                                                    ),
                                                            icon: Icon(
                                                              Icons
                                                                  .check_circle_outline_rounded,
                                                              size: 20,
                                                              color: scheme
                                                                  .onSurfaceVariant,
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 10),
                                                    Text(
                                                      maskCurrencyText(
                                                        alert.body,
                                                        state.hideValues,
                                                      ),
                                                      semanticsLabel:
                                                          maskedSemanticsLabel(
                                                            alert.body,
                                                            state.hideValues,
                                                          ),
                                                      style: TextStyle(
                                                        fontSize: 13.5,
                                                        height: 1.42,
                                                        color: scheme
                                                            .onSurfaceVariant,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 12),
                                                    SizedBox(
                                                      width: double.infinity,
                                                      child: Wrap(
                                                        alignment: WrapAlignment
                                                            .spaceBetween,
                                                        crossAxisAlignment:
                                                            WrapCrossAlignment
                                                                .center,
                                                        spacing: 8,
                                                        runSpacing: 8,
                                                        children: [
                                                          Container(
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal: 9,
                                                                  vertical: 3.5,
                                                                ),
                                                            decoration: BoxDecoration(
                                                              color: isUnread
                                                                  ? meta.accent.withValues(
                                                                      alpha:
                                                                          isDark
                                                                          ? 0.18
                                                                          : 0.12,
                                                                    )
                                                                  : (isDark
                                                                        ? Colors.white.withValues(
                                                                            alpha:
                                                                                0.06,
                                                                          )
                                                                        : Colors.black.withValues(
                                                                            alpha:
                                                                                0.045,
                                                                          )),
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    GranaRadius
                                                                        .pill,
                                                                  ),
                                                            ),
                                                            child: Text(
                                                              isUnread
                                                                  ? 'Não lido'
                                                                  : 'Lido',
                                                              style: TextStyle(
                                                                fontFamily:
                                                                    granaBrandFontFamily,
                                                                fontSize: 11,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: isUnread
                                                                    ? meta.accent
                                                                    : scheme
                                                                          .onSurfaceVariant,
                                                              ),
                                                            ),
                                                          ),
                                                          Row(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              Flexible(
                                                                child: Text(
                                                                  meta.actionLabel,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: TextStyle(
                                                                    fontFamily:
                                                                        granaBrandFontFamily,
                                                                    fontSize:
                                                                        12.5,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w700,
                                                                    color:
                                                                        isUnread
                                                                        ? scheme
                                                                              .primary
                                                                        : scheme
                                                                              .onSurfaceVariant,
                                                                  ),
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                width: 2,
                                                              ),
                                                              Icon(
                                                                Icons
                                                                    .chevron_right_rounded,
                                                                size: 18,
                                                                color: isUnread
                                                                    ? scheme
                                                                          .primary
                                                                    : scheme
                                                                          .onSurfaceVariant,
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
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
                            }(),
                            const SizedBox(height: 12),
                          ],

                        TocaEntrance(
                          delayMs: 30,
                          durationMs: 340,
                          slideY: 12,
                          child: Material(
                            key: const Key('alerts_os_notifications_card'),
                            color: scheme.surfaceContainerLow,
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                GranaRadius.card,
                              ),
                              side: BorderSide(
                                color: scheme.outlineVariant.withValues(
                                  alpha: isDark ? 0.70 : 0.55,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(GranaSpacing.md),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SwitchListTile.adaptive(
                                    key: const Key(
                                      'alerts_os_notifications_switch',
                                    ),
                                    contentPadding: EdgeInsets.zero,
                                    secondary: Icon(
                                      vaultController.osNotificationsEnabled
                                          ? Icons.notifications_active_rounded
                                          : Icons.notifications_outlined,
                                      color:
                                          vaultController.osNotificationsEnabled
                                          ? tokens.mata
                                          : scheme.onSurfaceVariant,
                                    ),
                                    title: Text(
                                      'Notificações locais do aparelho',
                                      style: TextStyle(
                                        fontFamily: granaBrandFontFamily,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onSurface,
                                      ),
                                    ),
                                    subtitle: Text(
                                      !vaultController.osNotificationsSupported
                                          ? 'Disponível no Android e iOS. Aqui os '
                                                'lembretes continuam visíveis na '
                                                'tela de Alertas.'
                                          : vaultController
                                                .osNotificationsEnabled
                                          ? 'Ativo · faturas próximas e backup '
                                                '.gpaca sem valores na tela '
                                                'bloqueada.'
                                          : 'Opcional · avisa sobre faturas e '
                                                'backup .gpaca. Nenhum valor em '
                                                'R\$ aparece na tela bloqueada.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.35,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                    value:
                                        vaultController
                                            .osNotificationsSupported &&
                                        vaultController.osNotificationsEnabled,
                                    onChanged:
                                        !vaultController
                                                .osNotificationsSupported ||
                                            vaultController.osNotificationBusy
                                        ? null
                                        : (enabled) async {
                                            await vaultController
                                                .setOsNotificationsEnabled(
                                                  enabled,
                                                );
                                            if (!mounted) return;
                                          },
                                  ),
                                  if (vaultController.osNotificationsNotice !=
                                      null) ...[
                                    const SizedBox(height: GranaSpacing.xs),
                                    Container(
                                      key: const Key(
                                        'alerts_os_notifications_notice',
                                      ),
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(
                                        GranaSpacing.sm,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            vaultController
                                                    .osNotificationPermissionStatus ==
                                                LocalNotificationPermissionStatus
                                                    .denied
                                            ? scheme.errorContainer
                                            : scheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(
                                          GranaRadius.chip,
                                        ),
                                      ),
                                      child: Text(
                                        vaultController.osNotificationsNotice!,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color:
                                              vaultController
                                                      .osNotificationPermissionStatus ==
                                                  LocalNotificationPermissionStatus
                                                      .denied
                                              ? scheme.onErrorContainer
                                              : scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: GranaSpacing.md),

                        // Active Custom Spending Alert Rules section
                        if (alertRules.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 8),
                            child: Text(
                              'ALERTAS PERSONALIZADOS ATIVOS',
                              style: TextStyle(
                                fontFamily: granaBrandFontFamily,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.65,
                                ),
                              ),
                            ),
                            child: Column(
                              children: [
                                for (final (i, rule) in alertRules.indexed) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 18,
                                      color: scheme.outlineVariant.withValues(
                                        alpha: 0.4,
                                      ),
                                    ),
                                  Row(
                                    children: [
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: tokens.mata.withValues(
                                            alpha: isDark ? 0.16 : 0.10,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.notifications_active_outlined,
                                          size: 17,
                                          color: tokens.mata,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              maskAlertExpression(
                                                rule.label,
                                                state.hideValues,
                                              ),
                                              semanticsLabel:
                                                  maskedAlertSemanticsLabel(
                                                    rule.label,
                                                    state.hideValues,
                                                  ),
                                              style: TextStyle(
                                                fontFamily:
                                                    granaBrandFontFamily,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                                color: scheme.onSurface,
                                              ),
                                            ),
                                            Text(
                                              '"${maskAlertExpression(rule.rawExpression, state.hideValues)}"',
                                              semanticsLabel:
                                                  maskedAlertSemanticsLabel(
                                                    rule.rawExpression,
                                                    state.hideValues,
                                                  ),
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.mata.withValues(
                                            alpha: isDark ? 0.16 : 0.10,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            GranaRadius.pill,
                                          ),
                                        ),
                                        child: Text(
                                          'Ativo',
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
                                ],
                              ],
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
      ),
    );
  }
}
