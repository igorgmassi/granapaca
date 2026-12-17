import 'package:material_ui/material_ui.dart';

import '../theme/grana_theme.dart';
import '../theme/pacoca_mascot.dart';
import 'toca_clay_art.dart';
import 'toca_icons.dart';

/// Practical pt-BR help specification for each main tab in the app shell.
@immutable
class TocaTabGuideSpec {
  const TocaTabGuideSpec({
    required this.tabIndex,
    required this.title,
    required this.shortSummary,
    required this.pacocaSpeech,
    required this.highlights,
    required this.pose,
    required this.icon,
  });

  final int tabIndex;
  final String title;
  final String shortSummary;
  final String pacocaSpeech;
  final List<String> highlights;
  final PacocaClayPose pose;
  final TocaIconKind icon;
}

const List<TocaTabGuideSpec> tocaMainTabGuides = [
  TocaTabGuideSpec(
    tabIndex: 0,
    title: 'Início',
    shortSummary: 'Resumo do mês, saldo disponível, cartões e atalhos.',
    pacocaSpeech:
        'Aqui você enxerga quanto entrou, quanto saiu e o que sobrou no mês '
        'sem precisar procurar em várias telas.',
    highlights: [
      'Troque o mês no topo para comparar períodos anteriores.',
      'Use o botão "+" na barra inferior para lançar um gasto na hora.',
      'Toque em qualquer banco ou cartão para abrir detalhes e faturas.',
    ],
    pose: PacocaClayPose.welcome,
    icon: TocaIconKind.home,
  ),
  TocaTabGuideSpec(
    tabIndex: 1,
    title: 'Extrato',
    shortSummary: 'Busca, filtros e correções dos seus lançamentos.',
    pacocaSpeech:
        'Aqui ficam todos os seus lançamentos. Você busca pelo nome, filtra '
        'por forma de pagamento e corrige categorias.',
    highlights: [
      'Busque por texto na barra superior, mesmo sem digitar acentos.',
      'Combine filtros por categoria, tags e forma de pagamento.',
      'Toque em um item para dividir o valor ou criar uma regra automática.',
    ],
    pose: PacocaClayPose.chat,
    icon: TocaIconKind.wallet,
  ),
  TocaTabGuideSpec(
    tabIndex: 2,
    title: 'Gastos',
    shortSummary: 'Essencialidade, tetos por categoria, metas e assinaturas.',
    pacocaSpeech:
        'Aqui você acompanha para onde o dinheiro está indo entre '
        'Essenciais, Importantes e Flexíveis.',
    highlights: [
      'Alterne entre Análise, Planejamento e Cartões & Assinaturas.',
      'Defina limites por categoria e metas com progresso visível.',
      'Veja cobranças recorrentes e previsão das próximas faturas.',
    ],
    pose: PacocaClayPose.thinking,
    icon: TocaIconKind.analytics,
  ),
  TocaTabGuideSpec(
    tabIndex: 3,
    title: 'Paçoca',
    shortSummary: 'Conversa simples sobre o mês e sugestões com sua revisão.',
    pacocaSpeech:
        'Aqui você conversa comigo em português do dia a dia. Eu cito os '
        'números e você confirma antes de mudar qualquer coisa.',
    highlights: [
      'Pergunte quanto gastou no mês ou onde está o maior gasto.',
      'Confira sempre o período e os valores citados na resposta.',
      'Escolha modo local gratuito ou provedor próprio em Ajustes.',
    ],
    pose: PacocaClayPose.celebrate,
    icon: TocaIconKind.sparkle,
  ),
  TocaTabGuideSpec(
    tabIndex: 4,
    title: 'Ajustes',
    shortSummary: 'Acessibilidade, backup .gpaca, guia do app e proteção PIN.',
    pacocaSpeech:
        'Aqui você adapta o app ao seu jeito: ativa alto contraste, aumenta '
        'letras até 2.0x, faz backup .gpaca e protege com PIN.',
    highlights: [
      'Ajuste Alto Contraste, Tamanho do Texto e Reduzir Animações.',
      'Exporte e restaure cópias cifradas (.gpaca) a qualquer momento.',
      'Reabra o tour inicial e o checklist "Primeiros Passos" no Guia do App.',
    ],
    pose: PacocaClayPose.cozy,
    icon: TocaIconKind.settings,
  ),
];

TocaTabGuideSpec tocaTabGuideFor(int tabIndex) {
  final clamped = tabIndex.clamp(0, tocaMainTabGuides.length - 1);
  return tocaMainTabGuides[clamped];
}

@immutable
class _TourStepSpec {
  const _TourStepSpec({
    required this.title,
    required this.pacocaSpeech,
    required this.detail,
    required this.pose,
    required this.tabIndex,
  });

  final String title;
  final String pacocaSpeech;
  final String detail;
  final PacocaClayPose pose;
  final int tabIndex;
}

const List<_TourStepSpec> _tourSteps = [
  _TourStepSpec(
    title: '1. Seu resumo na tela Início',
    pacocaSpeech: 'Oi! Eu sou a Paçoca e vou te mostrar o app em 4 passos.',
    detail:
        'Na aba Início você acompanha saldo do mês, faturas dos cartões e os '
        'primeiros passos para começar no seu ritmo.',
    pose: PacocaClayPose.welcome,
    tabIndex: 0,
  ),
  _TourStepSpec(
    title: '2. Lançamentos rápidos no "+" e no Extrato',
    pacocaSpeech: 'Precisa anotar um gasto ou procurar uma compra antiga?',
    detail:
        'Toque no botão "+" para registrar dinheiro ou Pix, importar extratos '
        'e abrir o Extrato completo com filtros.',
    pose: PacocaClayPose.celebrate,
    tabIndex: 1,
  ),
  _TourStepSpec(
    title: '3. Controle fácil em Gastos',
    pacocaSpeech: 'Entenda seus gastos sem complicação.',
    detail:
        'Em Gastos você separa o que é Essencial, Importante e Flexível, cria '
        'limites mensais e acompanha metas.',
    pose: PacocaClayPose.thinking,
    tabIndex: 2,
  ),
  _TourStepSpec(
    title: '4. Ajuda "?" e Acessibilidade sempre à mão',
    pacocaSpeech: 'Qualquer dúvida, toque no "?" no alto da tela.',
    detail:
        'Em cada tela o "?" explica o que você pode fazer ali e traz atalho '
        'direto para Alto Contraste, tamanho do texto e menos animações.',
    pose: PacocaClayPose.chat,
    tabIndex: 4,
  ),
];

/// Opens the contextual Paçoca help sheet for the active tab, including a
/// direct shortcut to Accessibility controls.
Future<void> showTocaScreenHelpSheet({
  required BuildContext context,
  required int currentTabIndex,
  required bool highContrast,
  required double textScaleFactor,
  required bool reduceAnimations,
  required ValueChanged<bool> onHighContrastChanged,
  required ValueChanged<double> onTextScaleChanged,
  required ValueChanged<bool> onReduceAnimationsChanged,
  required ValueChanged<int> onSelectTab,
  required Future<void> Function() onCompleteOrSkipTour,
}) async {
  final spec = tocaTabGuideFor(currentTabIndex);

  final action = await showModalBottomSheet<_HelpSheetAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => _TocaScreenHelpSheet(
      spec: spec,
      onClose: () => Navigator.of(sheetCtx).pop(),
      onOpenAccessibility: () =>
          Navigator.of(sheetCtx).pop(_HelpSheetAction.openAccessibility),
      onStartTour: () => Navigator.of(sheetCtx).pop(_HelpSheetAction.startTour),
      onOpenSettings: () =>
          Navigator.of(sheetCtx).pop(_HelpSheetAction.openSettings),
    ),
  );

  if (!context.mounted || action == null) return;

  switch (action) {
    case _HelpSheetAction.openAccessibility:
      await showTocaAccessibilityQuickSheet(
        context: context,
        highContrast: highContrast,
        textScaleFactor: textScaleFactor,
        reduceAnimations: reduceAnimations,
        onHighContrastChanged: onHighContrastChanged,
        onTextScaleChanged: onTextScaleChanged,
        onReduceAnimationsChanged: onReduceAnimationsChanged,
        onOpenFullSettings: () => onSelectTab(4),
      );
    case _HelpSheetAction.startTour:
      await showTocaPacocaTourDialog(
        context: context,
        onSelectTab: onSelectTab,
        onFinishOrSkip: onCompleteOrSkipTour,
      );
    case _HelpSheetAction.openSettings:
      onSelectTab(4);
  }
}

enum _HelpSheetAction { openAccessibility, startTour, openSettings }

class _TocaScreenHelpSheet extends StatelessWidget {
  const _TocaScreenHelpSheet({
    required this.spec,
    required this.onClose,
    required this.onOpenAccessibility,
    required this.onStartTour,
    required this.onOpenSettings,
  });

  final TocaTabGuideSpec spec;
  final VoidCallback onClose;
  final VoidCallback onOpenAccessibility;
  final VoidCallback onStartTour;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.88;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Material(
        key: const Key('pacoca_screen_help_sheet'),
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(GranaRadius.sheet),
          ),
          side: BorderSide(
            color: tokens.highContrast ? scheme.outline : scheme.outlineVariant,
            width: tokens.highContrast ? 1.8 : 1.0,
          ),
        ),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              GranaSpacing.lg,
              GranaSpacing.md,
              GranaSpacing.sm,
              GranaSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                    ),
                  ),
                ),
                const SizedBox(height: GranaSpacing.md),
                Row(
                  children: [
                    PacocaClayArtwork(
                      size: 52,
                      pose: spec.pose,
                      fallbackMood: PacocaMood.portrait,
                    ),
                    const SizedBox(width: GranaSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              'Ajuda · ${spec.title}',
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    fontFamily: granaBrandFontFamily,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            spec.shortSummary,
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GranaFocusRing(
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      builder: (context, _, onFocusChange) => DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.highContrast
                              ? scheme.surfaceContainer
                              : (scheme.brightness == Brightness.dark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05)),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.highContrast
                                ? scheme.outline
                                : scheme.outlineVariant,
                            width: tokens.highContrast ? 1.5 : 0.9,
                          ),
                        ),
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onFocusChange: onFocusChange,
                          child: IconButton(
                            key: const Key('help_sheet_close_button'),
                            tooltip: 'Fechar ajuda',
                            onPressed: onClose,
                            constraints: const BoxConstraints.tightFor(
                              width: GranaSpacing.alvoDeToque,
                              height: GranaSpacing.alvoDeToque,
                            ),
                            icon: TocaIcon(
                              TocaIconKind.close,
                              size: 18,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: tokens.highContrast ? scheme.outline : scheme.outlineVariant,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                GranaSpacing.lg,
                GranaSpacing.md,
                GranaSpacing.lg,
                GranaSpacing.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(GranaSpacing.md),
                    decoration: BoxDecoration(
                      color: tokens.highContrast
                          ? scheme.surfaceContainer
                          : scheme.primaryContainer.withValues(alpha: 0.36),
                      borderRadius: BorderRadius.circular(GranaRadius.card),
                      border: Border.all(
                        color: tokens.highContrast
                            ? scheme.outline
                            : scheme.primary.withValues(alpha: 0.28),
                        width: tokens.highContrast ? 1.5 : 1.0,
                      ),
                    ),
                    child: Text(
                      spec.pacocaSpeech,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.lg),
                  Semantics(
                    header: true,
                    child: Text(
                      'O que dá para fazer nesta tela',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  for (final tip in spec.highlights) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                              color: tokens.mata,
                            ),
                          ),
                          const SizedBox(width: GranaSpacing.sm),
                          Expanded(
                            child: Text(
                              tip,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.38,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: GranaSpacing.lg),
                  Semantics(
                    header: true,
                    child: Text(
                      'Atalhos rápidos',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontFamily: granaBrandFontFamily,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(height: GranaSpacing.sm),
                  Wrap(
                    spacing: GranaSpacing.sm,
                    runSpacing: GranaSpacing.sm,
                    children: [
                      GranaFocusRing(
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        onPrimary: true,
                        builder: (context, _, onFocusChange) =>
                            FilledButton.icon(
                              key: const Key('help_open_accessibility_button'),
                              onFocusChange: onFocusChange,
                              onPressed: onOpenAccessibility,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(
                                  GranaSpacing.alvoDeToque,
                                  GranaSpacing.alvoDeToque,
                                ),
                              ),
                              icon: const Icon(
                                Icons.accessibility_new_rounded,
                                size: 19,
                              ),
                              label: const Text('Acessibilidade'),
                            ),
                      ),
                      GranaFocusRing(
                        borderRadius: BorderRadius.circular(GranaRadius.pill),
                        builder: (context, _, onFocusChange) =>
                            OutlinedButton.icon(
                              key: const Key('help_start_tour_button'),
                              onFocusChange: onFocusChange,
                              onPressed: onStartTour,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(
                                  GranaSpacing.alvoDeToque,
                                  GranaSpacing.alvoDeToque,
                                ),
                              ),
                              icon: const Icon(Icons.explore_outlined, size: 19),
                              label: const Text('Fazer tour rápido'),
                            ),
                      ),
                      if (spec.tabIndex != 4)
                        GranaFocusRing(
                          borderRadius: BorderRadius.circular(GranaRadius.pill),
                          builder: (context, _, onFocusChange) =>
                              OutlinedButton.icon(
                                key: const Key('help_go_settings_button'),
                                onFocusChange: onFocusChange,
                                onPressed: onOpenSettings,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(
                                    GranaSpacing.alvoDeToque,
                                    GranaSpacing.alvoDeToque,
                                  ),
                                ),
                                icon: const Icon(Icons.tune_rounded, size: 18),
                                label: const Text('Abrir Ajustes'),
                              ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Opens a live in-place Accessibility controls sheet reachable from `?` on
/// any screen.
Future<void> showTocaAccessibilityQuickSheet({
  required BuildContext context,
  required bool highContrast,
  required double textScaleFactor,
  required bool reduceAnimations,
  required ValueChanged<bool> onHighContrastChanged,
  required ValueChanged<double> onTextScaleChanged,
  required ValueChanged<bool> onReduceAnimationsChanged,
  required VoidCallback onOpenFullSettings,
}) {
  var localHc = highContrast;
  var localScale = textScaleFactor;
  var localReduce = reduceAnimations;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (context, setModalState) {
        final scheme = Theme.of(context).colorScheme;
        final tokens = GranaTokens.of(context);
        final maxH = MediaQuery.sizeOf(context).height * 0.88;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Material(
            key: const Key('shell_accessibility_sheet'),
            color: scheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(GranaRadius.sheet),
              ),
              side: BorderSide(
                color: tokens.highContrast
                    ? scheme.outline
                    : scheme.outlineVariant,
                width: tokens.highContrast ? 1.8 : 1.0,
              ),
            ),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  GranaSpacing.lg,
                  GranaSpacing.md,
                  GranaSpacing.sm,
                  GranaSpacing.sm,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.accessibility_new_rounded,
                      color: scheme.primary,
                      size: 24,
                    ),
                    const SizedBox(width: GranaSpacing.sm),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Acessibilidade',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                        ),
                      ),
                    ),
                    GranaFocusRing(
                      borderRadius: BorderRadius.circular(GranaRadius.pill),
                      builder: (context, _, onFocusChange) => DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.highContrast
                              ? scheme.surfaceContainer
                              : (scheme.brightness == Brightness.dark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05)),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: tokens.highContrast
                                ? scheme.outline
                                : scheme.outlineVariant,
                            width: tokens.highContrast ? 1.5 : 0.9,
                          ),
                        ),
                        child: Focus(
                          canRequestFocus: false,
                          skipTraversal: true,
                          onFocusChange: onFocusChange,
                          child: IconButton(
                            key: const Key('shell_accessibility_close_button'),
                            tooltip: 'Fechar acessibilidade',
                            onPressed: () => Navigator.of(sheetCtx).pop(),
                            constraints: const BoxConstraints.tightFor(
                              width: GranaSpacing.alvoDeToque,
                              height: GranaSpacing.alvoDeToque,
                            ),
                            icon: TocaIcon(
                              TocaIconKind.close,
                              size: 18,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                color: tokens.highContrast
                    ? scheme.outline
                    : scheme.outlineVariant,
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: GranaSpacing.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AccessibilityControlsPanel(
                        highContrast: localHc,
                        textScaleFactor: localScale,
                        reduceAnimations: localReduce,
                        onHighContrastChanged: (v) {
                          setModalState(() => localHc = v);
                          onHighContrastChanged(v);
                        },
                        onTextScaleChanged: (v) {
                          setModalState(() => localScale = v);
                          onTextScaleChanged(v);
                        },
                        onReduceAnimationsChanged: (v) {
                          setModalState(() => localReduce = v);
                          onReduceAnimationsChanged(v);
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          GranaSpacing.lg,
                          GranaSpacing.sm,
                          GranaSpacing.lg,
                          0,
                        ),
                        child: GranaFocusRing(
                          borderRadius: BorderRadius.circular(GranaRadius.pill),
                          builder: (context, _, onFocusChange) =>
                              OutlinedButton.icon(
                                key: const Key(
                                  'shell_accessibility_go_settings_button',
                                ),
                                onFocusChange: onFocusChange,
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  onOpenFullSettings();
                                },
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(
                                    GranaSpacing.alvoDeToque,
                                    GranaSpacing.alvoDeToque,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.settings_outlined,
                                  size: 18,
                                ),
                                label: const Text('Ver todos os ajustes'),
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          ),
        );
      },
    ),
  );
}

/// Non-blocking first-use welcome prompt displayed inline on Início until the
/// user completes or skips the 4-step Paçoca tour.
class TocaFirstUseTourBanner extends StatelessWidget {
  const TocaFirstUseTourBanner({
    super.key,
    required this.onStartTour,
    required this.onSkipTour,
  });

  final VoidCallback onStartTour;
  final VoidCallback onSkipTour;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    return Semantics(
      container: true,
      label: 'Tour inicial com a Paçoca',
      child: Material(
        key: const Key('pacoca_first_use_tour_banner'),
        color: tokens.highContrast
            ? scheme.surfaceContainerLow
            : scheme.primaryContainer.withValues(alpha: 0.42),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranaRadius.bento),
          side: BorderSide(
            color: tokens.highContrast
                ? scheme.outline
                : scheme.primary.withValues(alpha: 0.30),
            width: tokens.highContrast ? 1.6 : 1.0,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: GranaSpacing.lg,
            vertical: GranaSpacing.md,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow =
                  constraints.maxWidth < 520 ||
                  MediaQuery.textScalerOf(context).scale(14) > 17.5;
              final headerRow = Row(
                children: [
                  const PacocaClayArtwork(
                    size: 40,
                    pose: PacocaClayPose.welcome,
                    fallbackMood: PacocaMood.welcome,
                  ),
                  const SizedBox(width: GranaSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Oi! Quer um tour rápido com a Paçoca?',
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '4 passos curtos para usar o app · pode pular quando quiser.',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final actions = Wrap(
                spacing: GranaSpacing.sm,
                runSpacing: GranaSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  GranaFocusRing(
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                    onPrimary: true,
                    builder: (context, _, onFocusChange) => FilledButton(
                      key: const Key('tour_banner_start_button'),
                      onFocusChange: onFocusChange,
                      onPressed: onStartTour,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(
                          GranaSpacing.alvoDeToque,
                          GranaSpacing.alvoDeToque,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      child: const Text('Fazer tour'),
                    ),
                  ),
                  GranaFocusRing(
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                    builder: (context, _, onFocusChange) => OutlinedButton(
                      key: const Key('tour_banner_skip_button'),
                      onFocusChange: onFocusChange,
                      onPressed: onSkipTour,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(
                          GranaSpacing.alvoDeToque,
                          GranaSpacing.alvoDeToque,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      child: const Text('Pular tour'),
                    ),
                  ),
                ],
              );

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    headerRow,
                    const SizedBox(height: GranaSpacing.sm),
                    actions,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: headerRow),
                  const SizedBox(width: GranaSpacing.md),
                  actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Opens the interactive 4-step Paçoca tour modal. Always skippable and safe at
/// up to 2.0x text scale.
Future<void> showTocaPacocaTourDialog({
  required BuildContext context,
  required ValueChanged<int> onSelectTab,
  required Future<void> Function() onFinishOrSkip,
}) async {
  var completedOrSkipped = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogCtx) => _TocaPacocaTourDialog(
      onPreviewTab: onSelectTab,
      onFinish: () async {
        completedOrSkipped = true;
        await onFinishOrSkip();
        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
      },
      onSkip: () async {
        completedOrSkipped = true;
        await onFinishOrSkip();
        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
      },
    ),
  );
  if (!completedOrSkipped) {
    await onFinishOrSkip();
  }
}

class _TocaPacocaTourDialog extends StatefulWidget {
  const _TocaPacocaTourDialog({
    required this.onPreviewTab,
    required this.onFinish,
    required this.onSkip,
  });

  final ValueChanged<int> onPreviewTab;
  final Future<void> Function() onFinish;
  final Future<void> Function() onSkip;

  @override
  State<_TocaPacocaTourDialog> createState() => _TocaPacocaTourDialogState();
}

class _TocaPacocaTourDialogState extends State<_TocaPacocaTourDialog> {
  int _step = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onPreviewTab(_tourSteps[_step].tabIndex);
      }
    });
  }

  void _goToStep(int next) {
    final target = next.clamp(0, _tourSteps.length - 1);
    setState(() => _step = target);
    widget.onPreviewTab(_tourSteps[target].tabIndex);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final spec = _tourSteps[_step];
    final isLast = _step == _tourSteps.length - 1;

    return AlertDialog(
      key: const Key('pacoca_tour_dialog'),
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranaRadius.sheet),
        side: BorderSide(
          color: tokens.highContrast ? scheme.outline : scheme.outlineVariant,
          width: tokens.highContrast ? 1.8 : 1.0,
        ),
      ),
      titlePadding: const EdgeInsets.fromLTRB(
        GranaSpacing.lg,
        GranaSpacing.lg,
        GranaSpacing.lg,
        GranaSpacing.xs,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        GranaSpacing.lg,
        GranaSpacing.sm,
        GranaSpacing.lg,
        GranaSpacing.md,
      ),
      title: Row(
        children: [
          PacocaClayArtwork(
            size: 48,
            pose: spec.pose,
            fallbackMood: PacocaMood.welcome,
          ),
          const SizedBox(width: GranaSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Passo ${_step + 1} de ${_tourSteps.length}',
                  key: const Key('tour_step_indicator'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color:
                        tokens.highContrast ||
                            scheme.brightness == Brightness.dark
                        ? scheme.primary
                        : const Color(0xFFB33805),
                  ),
                ),
                const SizedBox(height: 2),
                Semantics(
                  header: true,
                  child: Text(
                    spec.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontFamily: granaBrandFontFamily,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                child: LinearProgressIndicator(
                  value: (_step + 1) / _tourSteps.length,
                  minHeight: 6,
                  backgroundColor: scheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              Container(
                padding: const EdgeInsets.all(GranaSpacing.md),
                decoration: BoxDecoration(
                  color: tokens.highContrast
                      ? scheme.surfaceContainer
                      : scheme.primaryContainer.withValues(alpha: 0.34),
                  borderRadius: BorderRadius.circular(GranaRadius.card),
                  border: Border.all(
                    color: tokens.highContrast
                        ? scheme.outline
                        : scheme.primary.withValues(alpha: 0.25),
                    width: tokens.highContrast ? 1.5 : 1.0,
                  ),
                ),
                child: Text(
                  spec.pacocaSpeech,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              Text(
                spec.detail,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.42,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        GranaSpacing.lg,
        0,
        GranaSpacing.lg,
        GranaSpacing.lg,
      ),
      actions: [
        Wrap(
          spacing: GranaSpacing.sm,
          runSpacing: GranaSpacing.sm,
          alignment: WrapAlignment.end,
          children: [
            GranaFocusRing(
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              builder: (context, _, onFocusChange) => TextButton(
                key: const Key('tour_dialog_skip_button'),
                onFocusChange: onFocusChange,
                onPressed: widget.onSkip,
                style: TextButton.styleFrom(
                  minimumSize: const Size(
                    GranaSpacing.alvoDeToque,
                    GranaSpacing.alvoDeToque,
                  ),
                ),
                child: const Text('Pular tour'),
              ),
            ),
            if (_step > 0)
              GranaFocusRing(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                builder: (context, _, onFocusChange) => OutlinedButton(
                  key: const Key('tour_dialog_back_button'),
                  onFocusChange: onFocusChange,
                  onPressed: () => _goToStep(_step - 1),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  child: const Text('Voltar'),
                ),
              ),
            GranaFocusRing(
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              onPrimary: true,
              builder: (context, _, onFocusChange) => FilledButton(
                key: const Key('tour_dialog_next_button'),
                onFocusChange: onFocusChange,
                onPressed: isLast
                    ? widget.onFinish
                    : () => _goToStep(_step + 1),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(
                    GranaSpacing.alvoDeToque,
                    GranaSpacing.alvoDeToque,
                  ),
                ),
                child: Text(isLast ? 'Concluir tour' : 'Próximo'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Dismissible, reopenable "Primeiros Passos" checklist card displayed on
/// [HomeScreen].
class TocaFirstStepsChecklistCard extends StatelessWidget {
  const TocaFirstStepsChecklistCard({
    super.key,
    required this.accountDone,
    required this.entryDone,
    required this.backupDone,
    required this.onToggleAccountDone,
    required this.onToggleEntryDone,
    required this.onToggleBackupDone,
    required this.onOpenAccountFlow,
    required this.onOpenEntryFlow,
    required this.onOpenBackupFlow,
    required this.onDismiss,
  });

  final bool accountDone;
  final bool entryDone;
  final bool backupDone;
  final VoidCallback onToggleAccountDone;
  final VoidCallback onToggleEntryDone;
  final VoidCallback onToggleBackupDone;
  final VoidCallback onOpenAccountFlow;
  final VoidCallback onOpenEntryFlow;
  final VoidCallback onOpenBackupFlow;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final completed =
        (accountDone ? 1 : 0) + (entryDone ? 1 : 0) + (backupDone ? 1 : 0);
    const total = 3;
    final allDone = completed == total;

    return Semantics(
      container: true,
      label: 'Checklist Primeiros Passos: $completed de $total concluídos',
      child: Card(
        key: const Key('home_first_steps_checklist'),
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranaRadius.bento),
          side: granaLuxuryBorderSide(scheme),
        ),
        child: Padding(
          padding: const EdgeInsets.all(GranaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final stackHeader =
                      constraints.maxWidth < 340 ||
                      MediaQuery.textScalerOf(context).scale(14) > 19.0;
                  final avatar = PacocaClayArtwork(
                    size: 40,
                    pose: allDone
                        ? PacocaClayPose.celebrate
                        : PacocaClayPose.welcome,
                    fallbackMood: allDone
                        ? PacocaMood.celebrating
                        : PacocaMood.welcome,
                  );
                  final titleBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Primeiros passos',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontFamily: granaBrandFontFamily,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: GranaSpacing.sm,
                        runSpacing: GranaSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            key: const Key('checklist_progress_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.highContrast
                                  ? scheme.surfaceContainer
                                  : (allDone
                                        ? tokens.mata.withValues(alpha: 0.16)
                                        : scheme.primaryContainer),
                              borderRadius: BorderRadius.circular(
                                GranaRadius.pill,
                              ),
                              border: tokens.highContrast
                                  ? Border.all(
                                      color: allDone
                                          ? tokens.mata
                                          : scheme.outline,
                                      width: 1.4,
                                    )
                                  : null,
                            ),
                            child: Text(
                              '$completed de $total feitos',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: tokens.highContrast
                                    ? (allDone
                                          ? tokens.mata
                                          : scheme.onSurface)
                                    : (allDone
                                          ? (scheme.brightness == Brightness.dark
                                                ? tokens.mata
                                                : const Color(0xFF0B5D3E))
                                          : scheme.onPrimaryContainer),
                              ),
                            ),
                          ),
                          Text(
                            allDone
                                ? 'Tudo pronto por aqui!'
                                : 'Siga no seu ritmo · pode ocultar quando quiser.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                  final dismissBtn = GranaFocusRing(
                    borderRadius: BorderRadius.circular(GranaRadius.pill),
                    builder: (context, _, onFocusChange) => TextButton(
                      key: const Key('checklist_dismiss_button'),
                      onFocusChange: onFocusChange,
                      onPressed: onDismiss,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(
                          GranaSpacing.alvoDeToque,
                          GranaSpacing.alvoDeToque,
                        ),
                      ),
                      child: const Text('Dispensar'),
                    ),
                  );
                  if (stackHeader) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            avatar,
                            const SizedBox(width: GranaSpacing.md),
                            Expanded(child: titleBlock),
                          ],
                        ),
                        const SizedBox(height: GranaSpacing.xs),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: dismissBtn,
                        ),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      avatar,
                      const SizedBox(width: GranaSpacing.md),
                      Expanded(child: titleBlock),
                      dismissBtn,
                    ],
                  );
                },
              ),
              const SizedBox(height: GranaSpacing.md),
              ClipRRect(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                child: LinearProgressIndicator(
                  value: completed / total,
                  minHeight: 6,
                  backgroundColor: scheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    allDone ? tokens.mata : scheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: GranaSpacing.md),
              _ChecklistStepTile(
                toggleKey: const Key('checklist_toggle_account'),
                actionKey: const Key('checklist_action_account'),
                done: accountDone,
                title: 'Adicionar sua primeira conta ou cartão',
                subtitle: 'Deixe seu saldo real pronto neste aparelho.',
                actionLabel: 'Adicionar',
                onToggle: onToggleAccountDone,
                onAction: onOpenAccountFlow,
              ),
              Divider(
                height: GranaSpacing.md,
                color: tokens.highContrast
                    ? scheme.outline
                    : scheme.outlineVariant,
              ),
              _ChecklistStepTile(
                toggleKey: const Key('checklist_toggle_entry'),
                actionKey: const Key('checklist_action_entry'),
                done: entryDone,
                title: 'Registrar seu primeiro lançamento',
                subtitle: 'Anote uma despesa ou entrada pelo "+" rapidinho.',
                actionLabel: 'Lançar',
                onToggle: onToggleEntryDone,
                onAction: onOpenEntryFlow,
              ),
              Divider(
                height: GranaSpacing.md,
                color: tokens.highContrast
                    ? scheme.outline
                    : scheme.outlineVariant,
              ),
              _ChecklistStepTile(
                toggleKey: const Key('checklist_toggle_backup'),
                actionKey: const Key('checklist_action_backup'),
                done: backupDone,
                title: 'Testar importação ou backup cifrado (.gpaca)',
                subtitle: 'Importe nota/extrato ou gere uma cópia protegida.',
                actionLabel: 'Abrir',
                onToggle: onToggleBackupDone,
                onAction: onOpenBackupFlow,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChecklistStepTile extends StatelessWidget {
  const _ChecklistStepTile({
    required this.toggleKey,
    required this.actionKey,
    required this.done,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onToggle,
    required this.onAction,
  });

  final Key toggleKey;
  final Key actionKey;
  final bool done;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onToggle;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactWidth =
            constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(14) > 19.0;

        final checkButton = Semantics(
          button: true,
          toggled: done,
          excludeSemantics: true,
          label: done
              ? 'Desmarcar etapa: $title'
              : 'Marcar etapa como feita: $title',
          child: GranaFocusRing(
            borderRadius: BorderRadius.circular(GranaRadius.pill),
            builder: (context, _, onFocusChange) => InkWell(
              key: toggleKey,
              onFocusChange: onFocusChange,
              onTap: onToggle,
              borderRadius: BorderRadius.circular(GranaRadius.pill),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: GranaSpacing.alvoDeToque,
                  minHeight: GranaSpacing.alvoDeToque,
                ),
                child: Center(
                  child: Icon(
                    done
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 24,
                    color: done ? tokens.mata : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        );

        final textBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                decoration: done ? TextDecoration.lineThrough : null,
                color: done ? scheme.onSurfaceVariant : scheme.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ],
        );

        final actionButton = GranaFocusRing(
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          builder: (context, _, onFocusChange) => OutlinedButton(
            key: actionKey,
            onFocusChange: onFocusChange,
            onPressed: onAction,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(
                GranaSpacing.alvoDeToque,
                GranaSpacing.alvoDeToque,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            child: Text(actionLabel),
          ),
        );

        if (compactWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  checkButton,
                  const SizedBox(width: GranaSpacing.xs),
                  Expanded(child: textBlock),
                ],
              ),
              const SizedBox(height: GranaSpacing.xs),
              Padding(
                padding: const EdgeInsets.only(left: GranaSpacing.alvoDeToque),
                child: actionButton,
              ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            checkButton,
            const SizedBox(width: GranaSpacing.xs),
            Expanded(child: textBlock),
            const SizedBox(width: GranaSpacing.sm),
            actionButton,
          ],
        );
      },
    );
  }
}

/// Settings hub card ("Guia do App") allowing users to reopen the 4-step tour,
/// show/hide the Primeiros Passos checklist, and browse practical screen guides.
class TocaAppGuideSettingsCard extends StatelessWidget {
  const TocaAppGuideSettingsCard({
    super.key,
    required this.guideTourCompleted,
    required this.homeChecklistVisible,
    required this.checklistCompletedCount,
    required this.checklistTotalCount,
    required this.onReopenTour,
    required this.onChecklistVisibleChanged,
    required this.onResetChecklist,
    required this.onOpenTabHelp,
  });

  final bool guideTourCompleted;
  final bool homeChecklistVisible;
  final int checklistCompletedCount;
  final int checklistTotalCount;
  final VoidCallback onReopenTour;
  final ValueChanged<bool> onChecklistVisibleChanged;
  final VoidCallback onResetChecklist;
  final ValueChanged<int> onOpenTabHelp;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final dividerColor = tokens.highContrast
        ? scheme.outline
        : scheme.outlineVariant;

    return Column(
      key: const Key('settings_app_guide_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GranaSpacing.lg,
            GranaSpacing.md,
            GranaSpacing.lg,
            GranaSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const PacocaClayArtwork(
                size: 40,
                pose: PacocaClayPose.chat,
                fallbackMood: PacocaMood.portrait,
              ),
              const SizedBox(width: GranaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Central de ajuda com a Paçoca',
                      style: TextStyle(
                        fontFamily: granaBrandFontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Reabra o tour inicial, controle o checklist da Início '
                      'e veja o resumo prático de cada aba.',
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
        Divider(height: 1, color: dividerColor),
        ListTile(
          key: const Key('settings_reopen_tour_button'),
          minTileHeight: GranaSpacing.alvoDeToque,
          leading: CircleAvatar(
            radius: 19,
            backgroundColor: scheme.primaryContainer,
            child: Icon(
              Icons.explore_outlined,
              size: 19,
              color: scheme.onPrimaryContainer,
            ),
          ),
          title: Text(
            'Tour rápido com a Paçoca',
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          subtitle: Text(
            guideTourCompleted
                ? 'Concluído ou pulado · toque para refazer os 4 passos'
                : 'Disponível no primeiro uso · toque para abrir agora',
          ),
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: scheme.onSurfaceVariant,
          ),
          onTap: onReopenTour,
        ),
        Divider(height: 1, color: dividerColor),
        SwitchListTile(
          key: const Key('settings_checklist_visible_switch'),
          secondary: CircleAvatar(
            radius: 19,
            backgroundColor: scheme.secondaryContainer,
            child: Icon(
              Icons.checklist_rounded,
              size: 19,
              color: scheme.onSecondaryContainer,
            ),
          ),
          title: Text(
            'Checklist "Primeiros Passos" na Início',
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          subtitle: Text(
            homeChecklistVisible
                ? '$checklistCompletedCount de $checklistTotalCount passos '
                      'feitos na tela Início'
                : 'Oculto na Início · ative para mostrar novamente',
          ),
          value: homeChecklistVisible,
          onChanged: onChecklistVisibleChanged,
        ),
        if (checklistCompletedCount > 0 || !homeChecklistVisible) ...[
          Divider(height: 1, color: dividerColor),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GranaSpacing.lg,
              vertical: GranaSpacing.sm,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: GranaFocusRing(
                borderRadius: BorderRadius.circular(GranaRadius.pill),
                builder: (context, _, onFocusChange) => OutlinedButton.icon(
                  key: const Key('settings_reset_checklist_button'),
                  onFocusChange: onFocusChange,
                  onPressed: onResetChecklist,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Reiniciar checklist'),
                ),
              ),
            ),
          ),
        ],
        Divider(height: 1, color: dividerColor),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GranaSpacing.lg,
            GranaSpacing.md,
            GranaSpacing.lg,
            GranaSpacing.xs,
          ),
          child: Text(
            'Resumo de cada aba',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontFamily: granaBrandFontFamily,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ),
        for (final spec in tocaMainTabGuides)
          ListTile(
            key: Key('guide_summary_tab_${spec.tabIndex}'),
            minTileHeight: GranaSpacing.alvoDeToque,
            leading: TocaIcon(spec.icon, size: 20, color: scheme.primary),
            title: Text(
              spec.title,
              style: TextStyle(
                fontFamily: granaBrandFontFamily,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            subtitle: Text(spec.shortSummary),
            trailing: Icon(
              Icons.help_outline_rounded,
              size: 19,
              color: scheme.onSurfaceVariant,
            ),
            onTap: () => onOpenTabHelp(spec.tabIndex),
          ),
      ],
    );
  }
}

/// Opens a clear 2-choice action sheet for step 3 of Primeiros Passos,
/// offering direct navigation either to statement/receipt import or to the
/// `.gpaca` encrypted backup section in Settings.
Future<void> showTocaChecklistBackupActionSheet({
  required BuildContext context,
  required VoidCallback onOpenImportReceipts,
  required VoidCallback onOpenGpacaSettings,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (sheetCtx) {
    final scheme = Theme.of(sheetCtx).colorScheme;
    final tokens = GranaTokens.of(sheetCtx);
    return Material(
      key: const Key('checklist_backup_options_sheet'),
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(GranaRadius.sheet),
        ),
        side: BorderSide(
          color: tokens.highContrast ? scheme.outline : scheme.outlineVariant,
          width: tokens.highContrast ? 1.8 : 1.0,
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          GranaSpacing.lg,
          GranaSpacing.md,
          GranaSpacing.lg,
          GranaSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Importação ou backup (.gpaca)',
                style: Theme.of(sheetCtx).textTheme.titleMedium?.copyWith(
                  fontFamily: granaBrandFontFamily,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
            const SizedBox(height: GranaSpacing.sm),
            ListTile(
              key: const Key('checklist_backup_option_import'),
              minTileHeight: GranaSpacing.alvoDeToque,
              leading: Icon(Icons.file_upload_outlined, color: scheme.primary),
              title: const Text('Importar extrato ou nota (OFX/CSV/NFC-e)'),
              subtitle: const Text(
                'Abre a tela de importação e leitura de notas.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                onOpenImportReceipts();
              },
            ),
            Divider(
              height: 1,
              color: tokens.highContrast
                  ? scheme.outline
                  : scheme.outlineVariant,
            ),
            ListTile(
              key: const Key('checklist_backup_option_gpaca'),
              minTileHeight: GranaSpacing.alvoDeToque,
              leading: Icon(
                Icons.enhanced_encryption_outlined,
                color: tokens.mata,
              ),
              title: const Text('Fazer cópia cifrada (.gpaca) nos Ajustes'),
              subtitle: const Text(
                'Abre a aba Ajustes para exportar ou restaurar .gpaca.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                onOpenGpacaSettings();
              },
            ),
          ],
        ),
      ),
    );
  },
);
