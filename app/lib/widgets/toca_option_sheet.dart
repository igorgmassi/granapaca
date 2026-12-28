import 'package:material_ui/material_ui.dart';

import '../theme/grana_theme.dart';
import 'toca_motion.dart';

/// Single selectable option displayed inside [showTocaOptionSheet].
class TocaSheetOption {
  const TocaSheetOption({
    this.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.iconBackground,
  });

  final Key? key;
  final String title;
  final String? subtitle;
  final Widget icon;
  final bool selected;
  final VoidCallback onTap;
  final Color? iconBackground;
}

/// Opens a luxury Obsidian & Flame bottom sheet picker styled cohesively with
/// the `+` Quick Actions sheet: tracked eyebrow, bold Outfit title, circular
/// close button, rounded selectable cards with circular icon discs, and a
/// glowing Flame Orange selection indicator.
Future<void> showTocaOptionSheet({
  required BuildContext context,
  required String eyebrow,
  required String title,
  String? subtitle,
  required List<TocaSheetOption> options,
  Widget? emptyNotice,
}) {
  final scheme = Theme.of(context).colorScheme;
  final tokens = GranaTokens.of(context);
  final isDark = scheme.brightness == Brightness.dark;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: tokens.highContrast
        ? (isDark ? scheme.surface : scheme.surfaceContainer)
        : scheme.surface,
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.72;
      final textTheme = Theme.of(sheetContext).textTheme;

      return SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  GranaSpacing.lg,
                  0,
                  GranaSpacing.md,
                  GranaSpacing.md,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            eyebrow.toUpperCase(),
                            style: granaSectionEyebrowStyle(scheme),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            title,
                            style: textTheme.titleLarge?.copyWith(
                              fontFamily: granaBrandFontFamily,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    TocaCloseCircleButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: TocaScrollFadeEdge(
                  topHeight: 8,
                  bottomHeight: 16,
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(
                      GranaSpacing.lg,
                      2,
                      GranaSpacing.lg,
                      GranaSpacing.xl,
                    ),
                    children: [
                      for (final (idx, opt) in options.indexed) ...[
                        if (idx > 0) const SizedBox(height: 8),
                        _TocaOptionTile(
                          option: opt,
                          isDark: isDark,
                          onSelected: () {
                            opt.onTap();
                            Navigator.of(sheetContext).pop();
                          },
                        ),
                      ],
                      if (emptyNotice != null) ...[
                        const SizedBox(height: GranaSpacing.md),
                        emptyNotice,
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _TocaOptionTile extends StatelessWidget {
  const _TocaOptionTile({
    required this.option,
    required this.isDark,
    required this.onSelected,
  });

  final TocaSheetOption option;
  final bool isDark;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final selected = option.selected;
    final defaultDiscBg = selected
        ? scheme.primary.withValues(alpha: isDark ? 0.20 : 0.14)
        : (isDark
              ? Colors.white.withValues(alpha: 0.065)
              : scheme.surfaceContainer);

    return TocaPressScale(
      pressedScale: 0.975,
      child: Material(
        color: selected
            ? (isDark
                  ? scheme.primary.withValues(alpha: 0.11)
                  : scheme.primaryContainer.withValues(alpha: 0.42))
            : (isDark ? scheme.surfaceContainerLow : Colors.white),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: option.key,
          onTap: onSelected,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: selected
                  ? Border.all(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.52 : 0.44,
                      ),
                      width: 1.15,
                    )
                  : Border.fromBorderSide(granaLuxuryBorderSide(scheme)),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: option.iconBackground ?? defaultDiscBg,
                    shape: BoxShape.circle,
                  ),
                  child: Center(child: option.icon),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.title,
                        style: TextStyle(
                          fontFamily: granaBrandFontFamily,
                          fontSize: 14.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (option.subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          option.subtitle!,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (selected)
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [tokens.accentPillStart, tokens.accentPillEnd],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: tokens.accentGlow.withValues(
                            alpha: isDark ? 0.42 : 0.30,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: granaOnAccentColor(context),
                      ),
                    ),
                  )
                else
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.16)
                            : Colors.black.withValues(alpha: 0.14),
                        width: 1.4,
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
