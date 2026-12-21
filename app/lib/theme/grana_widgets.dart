import 'package:material_ui/material_ui.dart';

import '../demo/demo_data.dart';
import '../finance/model.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../widgets/toca_clay_art.dart';
import 'grana_theme.dart';
import 'pacoca_mascot.dart';

/// Displays a monetary value in pt-BR with tabular figures.
/// When [hideValues] is true, renders `R$ •••` visually and announces
/// `valor oculto` to screen readers (RF-05).
/// When [smallCents] is true, renders the decimal part (e.g. `,82`) at a
/// smaller editorial scale while preserving a single plain-text value.
class MoneyText extends StatelessWidget {
  const MoneyText({
    super.key,
    required this.cents,
    required this.hideValues,
    this.style,
    this.showPlusSign = false,
    this.useUnicodeMinus = false,
    this.colorOverride,
    this.textAlign,
    this.maxLines = 1,
    this.smallCents = false,
    this.centsScale = 0.62,
    this.centsOpacity = 0.78,
  });

  final int cents;
  final bool hideValues;
  final TextStyle? style;
  final bool showPlusSign;
  final bool useUnicodeMinus;
  final Color? colorOverride;
  final TextAlign? textAlign;
  final int maxLines;
  final bool smallCents;
  final double centsScale;
  final double centsOpacity;

  String _format() {
    if (cents > 0 && showPlusSign) {
      return '+${formatBrl(cents)}';
    }
    if (cents < 0 && useUnicodeMinus) {
      return '−${formatBrl(cents.abs())}';
    }
    return formatBrl(cents);
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? GranaTokens.of(context).valorLinha;
    final resolvedColor = colorOverride ?? baseStyle.color;
    final resolvedStyle = baseStyle.copyWith(
      color: resolvedColor,
      fontFeatures: GranaTokens.tabularFeatures,
    );

    if (hideValues) {
      return Semantics(
        container: true,
        label: 'valor oculto',
        excludeSemantics: true,
        child: Text(
          r'R$ •••',
          style: resolvedStyle,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    final formatted = _format();
    if (smallCents) {
      final commaIndex = formatted.lastIndexOf(',');
      if (commaIndex > 0) {
        final mainPart = formatted.substring(0, commaIndex);
        final centsPart = formatted.substring(commaIndex);
        final baseSize = resolvedStyle.fontSize ?? 24;
        final centsStyle = resolvedStyle.copyWith(
          fontSize: (baseSize * centsScale).clamp(11.0, baseSize),
          fontWeight: FontWeight.w600,
          color: resolvedColor?.withValues(alpha: centsOpacity),
        );
        return Text.rich(
          TextSpan(
            style: resolvedStyle,
            children: [
              TextSpan(text: mainPart),
              TextSpan(text: centsPart, style: centsStyle),
            ],
          ),
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        );
      }
    }

    return Text(
      formatted,
      style: resolvedStyle,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Judgment-free essentiality badge with vector dot indicator + written label.
class EssentialityBadge extends StatelessWidget {
  const EssentialityBadge({
    super.key,
    required this.essentiality,
    this.compact = false,
  });

  final Essentiality essentiality;
  final bool compact;

  int get _filledDots {
    switch (essentiality) {
      case Essentiality.essential:
        return 3;
      case Essentiality.important:
        return 2;
      case Essentiality.flexible:
        return 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final baseColor = tokens.colorForEssentiality(essentiality);
    // Lift darker caramel tones slightly in dark mode for crisp legibility.
    final fgColor =
        scheme.brightness == Brightness.dark &&
            essentiality == Essentiality.flexible
        ? Color.lerp(baseColor, scheme.onSurface, 0.34) ?? baseColor
        : baseColor;
    final filledCount = _filledDots;

    return Semantics(
      label: essentiality.label,
      excludeSemantics: compact,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
        decoration: BoxDecoration(
          color: baseColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(GranaRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 2.5),
              Container(
                width: 5.5,
                height: 5.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < filledCount
                      ? fgColor
                      : fgColor.withValues(alpha: 0.14),
                  border: i < filledCount
                      ? null
                      : Border.all(
                          color: fgColor.withValues(alpha: 0.62),
                          width: 1.0,
                        ),
                ),
              ),
            ],
            if (!compact) ...[
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  essentiality.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: granaUiFontFamily,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: fgColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Written movement type badge so type is never conveyed by color alone (RF-19).
class TxKindBadge extends StatelessWidget {
  const TxKindBadge({super.key, required this.kind});

  final TxKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    final Color bg;
    final Color fg;
    switch (kind) {
      case TxKind.income:
        bg = tokens.mata.withValues(alpha: 0.14);
        fg = tokens.mata;
      case TxKind.expense:
        bg = tokens.outflow.withValues(alpha: 0.14);
        fg = tokens.outflow;
      case TxKind.refund:
        bg = tokens.rio.withValues(alpha: 0.14);
        fg = tokens.rio;
      case TxKind.ownTransfer:
      case TxKind.billPayment:
      case TxKind.investment:
      case TxKind.redemption:
      case TxKind.cashWithdrawal:
        bg = scheme.secondaryContainer;
        fg = scheme.onSecondaryContainer;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GranaRadius.chip),
      ),
      child: Text(
        kind.label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// Subtle floating translucent demo pill displayed in demo mode (RF-63) so the
/// top Obsidian ambient glow flows cleanly without a heavy warning strip.
class DemoBanner extends StatelessWidget {
  const DemoBanner({super.key, this.onExploreGuide});

  final VoidCallback? onExploreGuide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final bg = isDark
        ? Colors.white.withValues(alpha: 0.055)
        : Colors.black.withValues(alpha: 0.04);
    final fg = isDark
        ? Colors.white.withValues(alpha: 0.82)
        : const Color(0xFF27272A);
    final pillBg = scheme.primary.withValues(alpha: isDark ? 0.20 : 0.12);

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          GranaSpacing.lg,
          2,
          GranaSpacing.lg,
          6,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final textScale =
                MediaQuery.textScalerOf(context).scale(10.8) / 10.8;
            final stackBanner =
                onExploreGuide != null &&
                (textScale >= 1.4 || constraints.maxWidth < 320);
            final dot = Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.7),
                    blurRadius: 6,
                  ),
                ],
              ),
            );
            final message = Text(
              'Modo demonstração: todos os dados são fictícios.',
              maxLines: stackBanner ? 4 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                color: fg,
                fontSize: 10.8,
                letterSpacing: -0.1,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            );
            final guideButton = onExploreGuide == null
                ? null
                : TextButton(
                    onPressed: onExploreGuide,
                    style: TextButton.styleFrom(
                      backgroundColor: pillBg,
                      foregroundColor: scheme.primary,
                      shape: const StadiumBorder(),
                      minimumSize: Size(
                        GranaSpacing.alvoDeToque,
                        stackBanner ? GranaSpacing.alvoDeToque : 28,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      textStyle: const TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 10.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: const Text(
                      'Primeiro acesso',
                      textAlign: TextAlign.center,
                      softWrap: true,
                      style: TextStyle(
                        fontFamily: granaUiFontFamily,
                        fontSize: 10.8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );

            return Container(
              padding: stackBanner
                  ? const EdgeInsets.fromLTRB(12, 8, 12, 8)
                  : const EdgeInsets.fromLTRB(11, 5, 5, 5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(
                  stackBanner ? GranaRadius.card : GranaRadius.pill,
                ),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.06),
                  width: 0.85,
                ),
              ),
              child: stackBanner
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            dot,
                            const SizedBox(width: 7),
                            Expanded(child: message),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: (constraints.maxWidth - 24).clamp(
                                0.0,
                                double.infinity,
                              ),
                            ),
                            child: guideButton!,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        dot,
                        const SizedBox(width: 7),
                        Expanded(child: message),
                        if (guideButton != null) ...[
                          const SizedBox(width: 6),
                          guideButton,
                        ],
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

/// Banner shown whenever the app is connected to a self-hosted server but
/// currently reading from the encrypted local cache without connectivity
/// (RF-21).
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({
    super.key,
    required this.lastSyncedAt,
    this.onRetry,
  });

  final DateTime? lastSyncedAt;
  final VoidCallback? onRetry;

  String _formatLastSync(DateTime dt) {
    final local = dt.toLocal();
    final dd = local.day.toString().padLeft(2, '0');
    final mm = local.month.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$dd/$mm às $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GranaTokens.of(context);
    final label = lastSyncedAt == null
        ? 'Sem conexão com o servidor · exibindo dados salvos'
        : 'Sem conexão com o servidor · última sincronização em '
              '${_formatLastSync(lastSyncedAt!)}';

    return Material(
      key: const Key('offline_banner'),
      color: tokens.milho.withValues(alpha: 0.28),
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: GranaSpacing.lg,
            vertical: GranaSpacing.xs,
          ),
          child: Row(
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 18,
                color: tokens.sobreMilho,
              ),
              const SizedBox(width: GranaSpacing.sm),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: granaUiFontFamily,
                    color: tokens.sobreMilho,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(width: GranaSpacing.sm),
                TextButton(
                  key: const Key('offline_banner_retry'),
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.sobreMilho,
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    tapTargetSize: MaterialTapTargetSize.padded,
                    textStyle: const TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text(
                    'Reconectar',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Editorial empty state with 3D Clay Paçoca medallion, contextual floating
/// badge, finite spring entrance, Outfit heading, and optional actions.
class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.eyebrow,
    this.positive = false,
    this.showPacoca = true,
    this.pacocaPose,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.tertiaryActionLabel,
    this.onTertiaryAction,
    this.tertiaryActionKey,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? eyebrow;
  final bool positive;
  final bool showPacoca;
  final PacocaClayPose? pacocaPose;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;
  final String? tertiaryActionLabel;
  final VoidCallback? onTertiaryAction;
  final Key? tertiaryActionKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isDark = scheme.brightness == Brightness.dark;
    final accent = positive ? tokens.mata : scheme.primary;
    final compact =
        secondaryActionLabel != null || tertiaryActionLabel != null;
    final haloSize = compact ? 68.0 : 118.0;
    final medallionSize = compact ? 54.0 : 88.0;
    final pacocaSize = compact ? 44.0 : 72.0;
    final badgeSize = compact ? 24.0 : 34.0;
    final animDuration = GranaMotion.duration(
      context,
      const Duration(milliseconds: 420),
    );

    final content = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 20 : 28,
        vertical: compact ? 12 : 32,
      ),
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainerLow : Colors.white,
        borderRadius: BorderRadius.circular(GranaRadius.sheet),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.9 : 0.65),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: haloSize,
            height: haloSize,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: haloSize,
                  height: haloSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        accent.withValues(alpha: isDark ? 0.22 : 0.16),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                Container(
                  width: medallionSize,
                  height: medallionSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.065)
                        : const Color(0xFFF2F2F6),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.26),
                      width: 1.5,
                    ),
                  ),
                  child: Center(
                    child: showPacoca
                        ? PacocaClayArtwork(
                            size: pacocaSize,
                            pose:
                                pacocaPose ??
                                (positive
                                    ? PacocaClayPose.celebrate
                                    : PacocaClayPose.cozy),
                            fallbackMood: positive
                                ? PacocaMood.welcome
                                : PacocaMood.portrait,
                          )
                        : Icon(icon, size: compact ? 28 : 34, color: accent),
                  ),
                ),
                if (showPacoca)
                  Positioned(
                    right: compact ? 4 : 8,
                    bottom: compact ? 4 : 8,
                    child: Container(
                      width: badgeSize,
                      height: badgeSize,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark
                              ? scheme.surfaceContainerLow
                              : Colors.white,
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.34),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(
                        icon,
                        size: compact ? 14 : 17,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (eyebrow != null) ...[
            SizedBox(height: compact ? GranaSpacing.xs : GranaSpacing.md),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: isDark ? 0.18 : 0.11),
                borderRadius: BorderRadius.circular(GranaRadius.pill),
              ),
              child: Text(
                eyebrow!.toUpperCase(),
                style: granaSectionEyebrowStyle(scheme, color: accent),
              ),
            ),
          ],
          SizedBox(height: compact ? GranaSpacing.sm : GranaSpacing.md),
          Text(
            title,
            textAlign: TextAlign.center,
            style: textTheme.titleLarge?.copyWith(
              fontFamily: granaBrandFontFamily,
              fontSize: compact ? 18 : 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              fontSize: compact ? 13 : 14,
              color: scheme.onSurfaceVariant,
              height: 1.42,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            SizedBox(height: compact ? GranaSpacing.md : GranaSpacing.xl),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ),
          ],
          if (secondaryActionLabel != null && onSecondaryAction != null) ...[
            const SizedBox(height: GranaSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onSecondaryAction,
                child: Text(secondaryActionLabel!),
              ),
            ),
          ],
          if (tertiaryActionLabel != null && onTertiaryAction != null) ...[
            const SizedBox(height: GranaSpacing.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: tertiaryActionKey,
                onPressed: onTertiaryAction,
                icon: const Icon(Icons.smartphone_outlined, size: 18),
                label: Text(tertiaryActionLabel!),
              ),
            ),
          ],
        ],
      ),
    );

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(compact ? GranaSpacing.sm : GranaSpacing.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: animDuration == Duration.zero
              ? content
              : TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.0, end: 1.0),
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - t)),
                      child: Transform.scale(
                        scale: 0.96 + 0.04 * t,
                        child: child,
                      ),
                    ),
                  ),
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// Minimalist airy transaction row inspired by clean fintech cards:
/// soft circular leading disc (with 3D clay category miniature or crisp
/// Iconsax arrow + subtle bank color dot), clean title/subtitle, whisper-quiet
/// metadata pills, and right-aligned tabular small-cents amount over payment
/// method.
class TransactionRow extends StatefulWidget {
  const TransactionRow({
    super.key,
    required this.tx,
    required this.account,
    required this.bank,
    required this.hideValues,
    this.onTap,
    this.leading,
  });

  final EffectiveTransaction tx;
  final Account account;
  final Bank bank;
  final bool hideValues;
  final VoidCallback? onTap;
  final Widget? leading;

  @override
  State<TransactionRow> createState() => _TransactionRowState();
}

class _TransactionRowState extends State<TransactionRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tx = widget.tx;
    final account = widget.account;
    final bank = widget.bank;
    final hideValues = widget.hideValues;
    final onTap = widget.onTap;
    final leading = widget.leading;
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final isDark = scheme.brightness == Brightness.dark;
    final bankColor = Color(bank.colorValue);

    final amountColor = tokens.colorForTransactionAmount(
      kind: tx.kind,
      amountCents: tx.amountCents,
      scheme: scheme,
    );

    final circleBg = isDark
        ? scheme.surfaceContainerHighest
        : const Color(0xFFF2F2F6);

    Widget buildLeadingGraphic() => TransactionClayIcon(
      description: tx.description,
      kind: tx.kind,
      category: tx.category,
      size: 32,
    );

    return AnimatedScale(
      scale: _pressed ? 0.985 : 1.0,
      duration: GranaMotion.duration(
        context,
        const Duration(milliseconds: 110),
      ),
      curve: Curves.easeOutCubic,
      child: InkWell(
        onTap: onTap,
        onHighlightChanged: onTap == null
            ? null
            : (highlighted) {
                if (_pressed != highlighted) {
                  setState(() => _pressed = highlighted);
                }
              },
        borderRadius: BorderRadius.circular(GranaRadius.card),
        child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: GranaSpacing.alvoDeToque),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leading != null) ...[
                leading,
                const SizedBox(width: GranaSpacing.xs),
              ],
              // Soft circular disc with subtle bank accent dot
              SizedBox(
                width: 46,
                height: 46,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: circleBg,
                        shape: BoxShape.circle,
                      ),
                      child: Center(child: buildLeadingGraphic()),
                    ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: bankColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? scheme.surfaceContainerLow
                                : Colors.white,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Title, clean subtitle & whisper-subtle metadata
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tx.description,
                            style: TextStyle(
                              fontFamily: granaBrandFontFamily,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (tx.hasManualAdjustments) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message: 'Ajustada manualmente',
                            child: Icon(
                              Icons.edit_note_rounded,
                              size: 15,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatShortDate(tx.date)} · ${bank.name} · ${account.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _SubtleMetaPill(
                          label: tx.kind.label,
                          bg: tx.kind == TxKind.income
                              ? tokens.mata.withValues(alpha: 0.12)
                              : (tx.kind == TxKind.expense
                                    ? tokens.outflow.withValues(alpha: 0.12)
                                    : (tx.kind == TxKind.refund
                                          ? tokens.rio.withValues(alpha: 0.12)
                                          : (isDark
                                                ? scheme.surfaceContainerHighest
                                                : const Color(0xFFF2F2F6)))),
                          fg: tx.kind == TxKind.income
                              ? tokens.mata
                              : (tx.kind == TxKind.expense
                                    ? tokens.outflow
                                    : (tx.kind == TxKind.refund
                                          ? tokens.rio
                                          : scheme.onSurfaceVariant)),
                        ),
                        if (tx.category != null)
                          _SubtleMetaPill(
                            label: tx.category!.label,
                            bg: isDark
                                ? scheme.surfaceContainerHighest
                                : const Color(0xFFF2F2F6),
                            fg: scheme.onSurfaceVariant,
                          )
                        else if (isSpendingKind(tx.kind))
                          _SubtleMetaPill(
                            label: 'Sem categoria',
                            bg: tokens.milho.withValues(alpha: 0.22),
                            fg: tokens.sobreMilho,
                          ),
                        if (tx.essentiality != null)
                          EssentialityBadge(essentiality: tx.essentiality!),
                        if (tx.installment != null &&
                            tx.installmentCount != null)
                          _SubtleMetaPill(
                            label:
                                'Parcela ${tx.installment} de ${tx.installmentCount}',
                            bg: isDark
                                ? scheme.surfaceContainerHighest
                                : const Color(0xFFF2F2F6),
                            fg: scheme.onSurfaceVariant,
                          ),
                        if (tx.isAtypical)
                          _SubtleMetaPill(
                            label: 'Atípica',
                            bg: scheme.tertiaryContainer,
                            fg: scheme.onTertiaryContainer,
                          ),
                        if (tx.splits.isNotEmpty)
                          _SubtleMetaPill(
                            label: 'Dividida (${tx.splits.length})',
                            bg: tokens.rio.withValues(alpha: 0.14),
                            fg: tokens.rio,
                          ),
                        if (tx.pendingSync)
                          _SubtleMetaPill(
                            label: 'Pendente de envio',
                            bg: tokens.milho.withValues(alpha: 0.25),
                            fg: tokens.sobreMilho,
                          ),
                        for (final tag in tx.tags)
                          _SubtleMetaPill(
                            label: '#$tag',
                            bg: isDark
                                ? scheme.surfaceContainerHighest
                                : const Color(0xFFF2F2F6),
                            fg: scheme.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // Right-aligned bold amount with soft cents over muted payment method
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  MoneyText(
                    cents: tx.amountCents,
                    hideValues: hideValues,
                    showPlusSign: tx.kind == TxKind.income,
                    useUnicodeMinus: true,
                    smallCents: true,
                    centsScale: 0.72,
                    centsOpacity: 0.48,
                    colorOverride: amountColor,
                    style: tokens.valorLinha.copyWith(
                      fontFamily: granaBrandFontFamily,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.end,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tx.paymentMethod.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _SubtleMetaPill extends StatelessWidget {
  const _SubtleMetaPill({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GranaRadius.pill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

/// Dialog explaining server-only capabilities in demo mode (RF-63).
Future<void> showServerOnlyDialog(BuildContext context, String featureName) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(
        Icons.dns_outlined,
        color: Theme.of(dialogContext).colorScheme.primary,
      ),
      title: Text(featureName),
      content: const Text(
        'Este recurso só funciona na sua instância self-hosted do GranaPaCá. '
        'No modo demonstração, o app roda apenas com dados fictícios e não se '
        'conecta a bancos reais nem a servidores externos.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Entendi'),
        ),
      ],
    ),
  );
}
