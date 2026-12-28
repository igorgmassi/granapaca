import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/screens/assistant_screen.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/screens/onboarding_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/theme/grana_widgets.dart';
import 'package:granapaca/widgets/toca_bento_widgets.dart';
import 'package:granapaca/widgets/toca_launch_intro.dart';
import 'package:granapaca/widgets/toca_option_sheet.dart';
import 'package:material_ui/material_ui.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

bool _fontsLoadedForEvidence = false;

File? _findMaterialIconsFontFile() {
  final candidates = <Directory>[];
  final envRoot = Platform.environment['FLUTTER_ROOT']?.trim();
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(Directory(envRoot));
  }
  var cursor = File(Platform.resolvedExecutable).parent;
  for (var depth = 0; depth < 7; depth++) {
    candidates.add(cursor);
    final parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }

  const relDirs = [
    'bin/cache/artifacts/material_fonts',
    'cache/artifacts/material_fonts',
  ];
  for (final base in candidates) {
    for (final rel in relDirs) {
      final dir = Directory('${base.path}${Platform.pathSeparator}$rel');
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync()) {
        if (entity is File &&
            entity.uri.pathSegments.last.toLowerCase() ==
                'materialicons-regular.otf') {
          return entity;
        }
      }
    }
  }
  return null;
}

Future<void> _ensureRealFontsLoadedForEvidence() async {
  if (_fontsLoadedForEvidence) return;
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> relativeAssets) async {
    final loader = FontLoader(family);
    var added = 0;
    for (final rel in relativeAssets) {
      final file = File(rel);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(bytes)),
        ),
      );
      added++;
    }
    if (added > 0) {
      await loader.load();
    }
  }

  await loadFamily('Outfit', const [
    'assets/fonts/Outfit-Medium.ttf',
    'assets/fonts/Outfit-SemiBold.ttf',
    'assets/fonts/Outfit-Bold.ttf',
    'assets/fonts/Outfit-ExtraBold.ttf',
  ]);
  await loadFamily('Nunito Sans', const [
    'assets/fonts/NunitoSans-Regular.ttf',
    'assets/fonts/NunitoSans-Medium.ttf',
    'assets/fonts/NunitoSans-SemiBold.ttf',
    'assets/fonts/NunitoSans-Bold.ttf',
  ]);

  final iconFont = _findMaterialIconsFontFile();
  if (iconFont != null && iconFont.existsSync()) {
    final iconBytes = iconFont.readAsBytesSync();
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconBytes)),
        ),
      );
    await iconLoader.load();
  }
  _fontsLoadedForEvidence = true;
}

Future<void> _captureEvidence(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pump();
  await tester.runAsync(() async {
    final dir = Directory(evidenceDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytesSync(byteData!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bento and secondary widgets/screens have zero Color(0x...) literals', () {
    final pattern = RegExp(r'Color\(0x[0-9A-Fa-f]+\)');
    for (final path in const [
      'lib/widgets/toca_bento_widgets.dart',
      'lib/widgets/toca_launch_intro.dart',
      'lib/screens/assistant_screen.dart',
      'lib/screens/onboarding_screen.dart',
      'lib/theme/grana_widgets.dart',
      'lib/screens/cash_entry_sheet.dart',
      'lib/widgets/toca_option_sheet.dart',
    ]) {
      final source = File(path).readAsStringSync();
      final matches = pattern.allMatches(source).toList();
      expect(matches, isEmpty, reason: 'Unexpected hex literal in $path');
    }
  });

  test('surfaceContainer, leather wallet finishes and badge tokens meet WCAG contrast', () {
    for (final scheme in [
      granaLightColorScheme,
      granaHighContrastLightColorScheme,
    ]) {
      expect(
        _contrastRatio(scheme.onSurface, scheme.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(scheme.onSurfaceVariant, scheme.surfaceContainer),
        greaterThanOrEqualTo(4.5),
      );
    }

    for (final tokens in [
      GranaTokens.light,
      GranaTokens.dark,
      GranaTokens.highContrastLight,
      GranaTokens.highContrastDark,
    ]) {
      final terracotaTop = Color.lerp(
        GranaTokens.light.essencial,
        tokens.accentPillEnd,
        tokens.highContrast ? 0.15 : 0.25,
      )!;
      final cacauTop = Color.lerp(
        Color(GranaTokens.cashBankColor),
        Colors.black,
        0.12,
      )!;
      final mataBase = tokens.highContrast
          ? GranaTokens.highContrastLight.mata
          : GranaTokens.light.mata;
      final mataTop = Color.lerp(mataBase, Colors.black, 0.14)!;
      final carameloTop = Color(GranaTokens.bankPalette.first);

      for (final finishTop in [
        terracotaTop,
        cacauTop,
        granaDarkColorScheme.surfaceContainerHigh,
        mataTop,
        carameloTop,
      ]) {
        expect(
          _contrastRatio(Colors.white, finishTop),
          greaterThanOrEqualTo(4.5),
        );
        final pillTop = Color.lerp(finishTop, Colors.white, 0.04)!;
        expect(
          _contrastRatio(Colors.white, pillTop),
          greaterThanOrEqualTo(4.5),
        );
      }

      final coinRimBase = tokens.highContrast
          ? GranaTokens.highContrastLight.essencial
          : GranaTokens.light.essencial;
      final coinRim = Color.lerp(tokens.milho, coinRimBase, 0.40)!;
      expect(
        coinRim.computeLuminance(),
        lessThan(tokens.milho.computeLuminance()),
      );

      expect(
        _contrastRatio(tokens.sobreMilho, tokens.milho),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(Colors.white, mataBase),
        greaterThanOrEqualTo(tokens.highContrast ? 7.0 : 4.5),
      );
    }
  });

  testWidgets('renders Bento wallet, OnboardingScreen, AssistantScreen and CashEntrySheet in all 4 themes', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final data = demoDataset();
    final cardAccounts = data.accounts
        .where((a) => a.kind == AccountKind.creditCard)
        .toList();
    final bankNameById = {for (final b in data.banks) b.id: b.name};

    for (final scenario in [
      (mode: ThemeMode.light, hc: false),
      (mode: ThemeMode.dark, hc: false),
      (mode: ThemeMode.light, hc: true),
      (mode: ThemeMode.dark, hc: true),
    ]) {
      final theme = scenario.mode == ThemeMode.dark
          ? granaDarkTheme(
              highContrast: scenario.hc,
              ambientGlowEnabled: false,
            )
          : granaLightTheme(
              highContrast: scenario.hc,
              ambientGlowEnabled: false,
            );
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(
          themeMode: scenario.mode,
          highContrast: scenario.hc,
        ),
      );

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: theme,
            home: TocaLaunchIntroWrapper(
              enabled: true,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      TocaLeatherWalletCard(
                        summaryData: const (
                          balanceCents: 250000,
                          spentCents: 120000,
                          receivedCents: 370000,
                          leftoverCents: 250000,
                          cardBillCents: 80000,
                        ),
                        hideValues: false,
                        cardSubtitle: 'Fatura atual',
                        cardAccounts: cardAccounts,
                        bankNameById: bankNameById,
                        onOpenCard: () {},
                      ),
                      BankVisualCardsGrid(
                        data: data,
                        month: data.today,
                        hideValues: false,
                        onSelectBank: (_) {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final sampleTx = state.effectiveTransactions.first;
      final sampleAcct = state.originalDataset.account(sampleTx.accountId);
      final sampleBank = state.originalDataset.bank(sampleAcct.bankId);
      for (final screen in [
        const OnboardingScreen(),
        const Scaffold(body: AssistantScreen()),
        const Scaffold(body: CashEntrySheet()),
        Scaffold(
          body: Column(
            children: [
              TransactionRow(
                tx: sampleTx,
                account: sampleAcct,
                bank: sampleBank,
                hideValues: false,
              ),
              const Expanded(
                child: EmptyStateView(
                  eyebrow: 'TESTE',
                  icon: Icons.wallet_outlined,
                  title: 'Sem lançamentos',
                  subtitle: 'Estado vazio nos quatro temas.',
                ),
              ),
            ],
          ),
        ),
        Scaffold(
          body: Builder(
            builder: (btnContext) => Center(
              child: FilledButton(
                onPressed: () => showTocaOptionSheet(
                  context: btnContext,
                  eyebrow: 'OPÇÃO',
                  title: 'Selecionar item',
                  options: [
                    TocaSheetOption(
                      title: 'Item A',
                      icon: const Icon(Icons.check),
                      selected: true,
                      onTap: () {},
                    ),
                  ],
                ),
                child: const Text('Abrir opções'),
              ),
            ),
          ),
        ),
      ]) {
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              key: ValueKey('${scenario.mode.name}-${scenario.hc}-${screen.hashCode}'),
              theme: theme,
              home: screen,
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (find.text('Abrir opções').evaluate().isNotEmpty) {
          await tester.tap(find.text('Abrir opções'));
          await tester.pumpAndSettle();
          expect(find.text('Item A'), findsOneWidget);
          await tester.tap(find.text('Item A'));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('capture real-font evidence PNGs for issue 186', (tester) async {
    final data = demoDataset();
    final cardAccounts = data.accounts
        .where((a) => a.kind == AccountKind.creditCard)
        .toList();
    final bankNameById = {for (final b in data.banks) b.id: b.name};

    final configs = [
      (
        filename: '01_bento_wallet_hc_light.png',
        mode: ThemeMode.light,
        hc: true,
        widget: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                TocaLeatherWalletCard(
                  summaryData: const (
                    balanceCents: 250000,
                    spentCents: 120000,
                    receivedCents: 370000,
                    leftoverCents: 250000,
                    cardBillCents: 80000,
                  ),
                  hideValues: false,
                  cardSubtitle: 'Fatura atual',
                  cardAccounts: cardAccounts,
                  bankNameById: bankNameById,
                  onOpenCard: () {},
                ),
                const SizedBox(height: 16),
                BankVisualCardsGrid(
                  data: data,
                  month: data.today,
                  hideValues: false,
                  onSelectBank: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
      (
        filename: '02_onboarding_light.png',
        mode: ThemeMode.light,
        hc: false,
        widget: const OnboardingScreen(),
      ),
      (
        filename: '03_assistant_hc_dark.png',
        mode: ThemeMode.dark,
        hc: true,
        widget: const Scaffold(body: AssistantScreen()),
      ),
      (
        filename: '04_cash_entry_dark.png',
        mode: ThemeMode.dark,
        hc: false,
        widget: const Scaffold(body: CashEntrySheet()),
      ),
    ];

    for (final cfg in configs) {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final theme = cfg.mode == ThemeMode.dark
          ? granaDarkTheme(highContrast: cfg.hc, ambientGlowEnabled: false)
          : granaLightTheme(highContrast: cfg.hc, ambientGlowEnabled: false);
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore(
          themeMode: cfg.mode,
          highContrast: cfg.hc,
        ),
      );
      final key = GlobalKey();
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: theme,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(412, 915),
                disableAnimations: true,
              ),
              child: RepaintBoundary(
                key: key,
                child: cfg.widget,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _captureEvidence(tester, key, cfg.filename);
    }
  });
}
