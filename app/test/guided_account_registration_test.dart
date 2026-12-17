import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/screens/local_account_sheet.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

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

Future<void> _captureEvidenceIfRequested(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final widget = element.widget as Image;
      await precacheImage(widget.image, element);
    }
  });
  await tester.pumpAndSettle();

  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    final outDir = Directory(evidenceDir);
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
  });
}

Future<void> _scrollSheetTo(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(
    tester.element(finder),
    alignment: 0.5,
  );
  await tester.pumpAndSettle();
}

Future<AppState> _buildLocalModeState() async {
  final state = AppState(preferencesStore: InMemoryPreferencesStore());
  await state.startLocalDeviceMode();
  return state;
}

Widget _buildSheetHarness({
  required AppState state,
  required ThemeData theme,
  GlobalKey? boundaryKey,
  double textScale = 1.0,
}) {
  Widget app = AppScope(
    state: state,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (homeContext) => Scaffold(
          body: SafeArea(
            child: Center(
              child: FilledButton(
                key: const Key('open_sheet_trigger'),
                onPressed: () => showAddLocalAccountSheet(homeContext),
                child: const Text('Abrir cadastro'),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  if (boundaryKey != null) {
    app = RepaintBoundary(key: boundaryKey, child: app);
  }
  return app;
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('open_sheet_trigger')));
  await tester.pumpAndSettle();
  expect(find.byType(AddLocalAccountSheet), findsOneWidget);
}

void main() {
  group('Issue #108 — Guided local account and credit card registration', () {
    testWidgets(
      'provides all 8 BR bank/wallet shortcuts >= 48dp with clear suggestion and saves with institution color',
      (tester) async {
        tester.view.physicalSize = const Size(430, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = await _buildLocalModeState();
          addTearDown(state.dispose);

          await tester.pumpWidget(
            _buildSheetHarness(state: state, theme: granaLightTheme()),
          );
          await _openSheet(tester);

          const shortcuts = [
            (
              id: 'nubank',
              label: 'Nubank',
              suggestedChecking: 'Conta Nubank',
            ),
            (id: 'itau', label: 'Itaú', suggestedChecking: 'Conta Itaú'),
            (id: 'inter', label: 'Inter', suggestedChecking: 'Conta Inter'),
            (id: 'caixa', label: 'Caixa', suggestedChecking: 'Conta Caixa'),
            (
              id: 'bradesco',
              label: 'Bradesco',
              suggestedChecking: 'Conta Bradesco',
            ),
            (
              id: 'banco_do_brasil',
              label: 'Banco do Brasil',
              suggestedChecking: 'Conta Banco do Brasil',
            ),
            (
              id: 'santander',
              label: 'Santander',
              suggestedChecking: 'Conta Santander',
            ),
            (
              id: 'mercado_pago',
              label: 'Mercado Pago',
              suggestedChecking: 'Carteira Mercado Pago',
            ),
          ];

          for (final item in shortcuts) {
            final shortcutFinder = find.byKey(
              Key('local_bank_shortcut_${item.id}'),
            );
            await _scrollSheetTo(tester, shortcutFinder);
            expect(shortcutFinder, findsOneWidget);
            final size = tester.getSize(shortcutFinder);
            expect(size.width, greaterThanOrEqualTo(GranaSpacing.alvoDeToque));
            expect(size.height, greaterThanOrEqualTo(GranaSpacing.alvoDeToque));

            expect(
              tester.getSemantics(shortcutFinder).label,
              contains(item.label),
            );
            expect(
              tester.getSemantics(shortcutFinder),
              matchesSemantics(
                isButton: true,
                isFocusable: true,
                hasSelectedState: true,
                isSelected: false,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );

            await tester.tap(shortcutFinder);
            await tester.pumpAndSettle();

            final bankField = tester.widget<TextField>(
              find.byKey(const Key('local_bank_name_field')),
            );
            expect(bankField.controller?.text, item.label);

            expect(
              tester.getSemantics(shortcutFinder),
              matchesSemantics(
                isButton: true,
                isFocusable: true,
                hasSelectedState: true,
                isSelected: true,
                hasTapAction: true,
                hasFocusAction: true,
              ),
            );

            final suggestionBanner = find.byKey(
              const Key('local_bank_suggestion_banner'),
            );
            await _scrollSheetTo(tester, suggestionBanner);
            expect(suggestionBanner, findsOneWidget);
            expect(
              find.textContaining('Banco preenchido: ${item.label}'),
              findsOneWidget,
            );
            expect(
              find.textContaining(
                'Sugestão de apelido: "${item.suggestedChecking}"',
              ),
              findsOneWidget,
            );
          }

          final applySuggestionBtn = find.byKey(
            const Key('local_apply_account_suggestion_button'),
          );
          await _scrollSheetTo(tester, applySuggestionBtn);
          expect(
            tester.getSize(applySuggestionBtn).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          await tester.tap(applySuggestionBtn);
          await tester.pumpAndSettle();

          final accountField = tester.widget<TextField>(
            find.byKey(const Key('local_account_name_field')),
          );
          expect(accountField.controller?.text, 'Carteira Mercado Pago');

          final balanceField = find.byKey(
            const Key('local_opening_balance_field'),
          );
          await _scrollSheetTo(tester, balanceField);
          await tester.enterText(balanceField, '250,40');
          await tester.pumpAndSettle();

          final saveBtn = find.byKey(const Key('local_account_save_button'));
          await _scrollSheetTo(tester, saveBtn);
          expect(
            tester.getSize(saveBtn).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(find.byType(AddLocalAccountSheet), findsNothing);
          final mpBank = state.originalDataset.banks.last;
          final mpAccount = state.originalDataset.accounts.last;
          expect(mpBank.name, 'Mercado Pago');
          expect(mpBank.colorValue, 0xFF009EE3);
          expect(mpAccount.name, 'Carteira Mercado Pago');
          expect(mpAccount.kind, AccountKind.checking);
          expect(mpAccount.openingBalanceCents, 25040);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'updates Pacoca guidance and practical field examples across all 4 account kinds and enforces privacy & card validation',
      (tester) async {
        tester.view.physicalSize = const Size(430, 960);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = await _buildLocalModeState();
          addTearDown(state.dispose);

          await tester.pumpWidget(
            _buildSheetHarness(state: state, theme: granaDarkTheme()),
          );
          await _openSheet(tester);

          // 1. Privacy guarantee & quick difference overview visible in form.
          expect(
            find.byKey(const Key('local_account_kinds_overview')),
            findsOneWidget,
          );
          final privacyNotice = find.byKey(
            const Key('local_account_privacy_notice'),
          );
          await _scrollSheetTo(tester, privacyNotice);
          expect(
            find.textContaining('nunca pede senha bancária'),
            findsOneWidget,
          );
          expect(
            find.textContaining('número completo do cartão'),
            findsOneWidget,
          );

          // 2. Checking guidance and examples.
          final checkingChip = find.byKey(
            const Key('local_account_kind_checking'),
          );
          await _scrollSheetTo(tester, checkingChip);
          expect(
            tester.getSize(checkingChip).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            find.text('Conta corrente é para o movimento do dia a dia.'),
            findsOneWidget,
          );
          expect(find.textContaining('1.250,00'), findsWidgets);

          // 3. Savings guidance and examples.
          final savingsChip = find.byKey(
            const Key('local_account_kind_savings'),
          );
          await _scrollSheetTo(tester, savingsChip);
          expect(
            tester.getSize(savingsChip).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          await tester.tap(savingsChip);
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Poupança guarda sua reserva longe dos gastos do mês.',
            ),
            findsOneWidget,
          );
          expect(find.textContaining('3.500,00'), findsWidgets);

          // 4. Physical cash / pocket wallet guidance and examples.
          final cashChip = find.byKey(const Key('local_account_kind_cash'));
          await _scrollSheetTo(tester, cashChip);
          expect(
            tester.getSize(cashChip).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          await tester.tap(cashChip);
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Dinheiro físico é a grana viva na carteira ou gaveta.',
            ),
            findsOneWidget,
          );
          expect(find.textContaining('85,00'), findsWidgets);

          // 5. Credit card guidance, 4-digit example, validation & save.
          final cardChip = find.byKey(
            const Key('local_account_kind_creditCard'),
          );
          await _scrollSheetTo(tester, cardChip);
          expect(
            tester.getSize(cardChip).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            tester.getSemantics(cardChip).label,
            contains('Cartão de crédito'),
          );
          expect(
            tester.getSemantics(cardChip),
            matchesSemantics(
              isButton: true,
              isFocusable: true,
              hasSelectedState: true,
              isSelected: false,
              hasTapAction: true,
              hasFocusAction: true,
            ),
          );
          await tester.tap(cardChip);
          await tester.pumpAndSettle();
          expect(
            tester.getSemantics(cardChip),
            matchesSemantics(
              isButton: true,
              isFocusable: true,
              hasSelectedState: true,
              isSelected: true,
              hasTapAction: true,
              hasFocusAction: true,
            ),
          );
          expect(
            find.text('Cartão de crédito junta compras na fatura do mês.'),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('local_last_four_field')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('local_opening_balance_field')),
            findsNothing,
          );
          expect(find.textContaining('4821'), findsWidgets);

          final nubankShortcut = find.byKey(
            const Key('local_bank_shortcut_nubank'),
          );
          await _scrollSheetTo(tester, nubankShortcut);
          await tester.tap(nubankShortcut);
          await tester.pumpAndSettle();

          final applySuggestionBtn = find.byKey(
            const Key('local_apply_account_suggestion_button'),
          );
          await _scrollSheetTo(tester, applySuggestionBtn);
          expect(
            find.text('Usar apelido "Cartão Nubank"'),
            findsOneWidget,
          );
          await tester.tap(applySuggestionBtn);
          await tester.pumpAndSettle();

          // Incomplete last 4 digits triggers accessible error without closing.
          final lastFourField = find.byKey(const Key('local_last_four_field'));
          await _scrollSheetTo(tester, lastFourField);
          await tester.enterText(lastFourField, '48');
          await tester.pumpAndSettle();

          final saveBtn = find.byKey(const Key('local_account_save_button'));
          await _scrollSheetTo(tester, saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          final errorFinder = find.byKey(
            const Key('local_account_error_message'),
          );
          expect(errorFinder, findsOneWidget);
          expect(
            tester.getSemantics(errorFinder),
            matchesSemantics(isLiveRegion: true),
          );
          expect(find.byType(AddLocalAccountSheet), findsOneWidget);

          // Valid 4 digits succeeds cleanly.
          await _scrollSheetTo(tester, lastFourField);
          await tester.enterText(lastFourField, '4821');
          await tester.pumpAndSettle();
          await _scrollSheetTo(tester, saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(find.byType(AddLocalAccountSheet), findsNothing);
          final created = state.originalDataset.accounts.last;
          expect(created.name, 'Cartão Nubank');
          expect(created.kind, AccountKind.creditCard);
          expect(created.lastFourDigits, '4821');
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'keeps close button >= 48dp, validates empty bank, and renders Light, Dark, and 2.0x scale with zero overflow + real PNGs',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(430, 980);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = await _buildLocalModeState();
          addTearDown(state.dispose);

          // 1. Light mode evidence: Paçoca guide + 8 BR shortcuts + Nubank suggestion.
          final lightKey = GlobalKey();
          await tester.pumpWidget(
            _buildSheetHarness(
              state: state,
              theme: granaLightTheme(),
              boundaryKey: lightKey,
            ),
          );
          await _openSheet(tester);

          final closeBtn = find.byKey(const Key('local_account_close_button'));
          expect(closeBtn, findsOneWidget);
          final closeSize = tester.getSize(closeBtn);
          expect(
            closeSize.width,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            closeSize.height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );

          await tester.tap(find.byKey(const Key('local_bank_shortcut_nubank')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            lightKey,
            '01_guided_account_light_shortcuts.png',
          );

          // 2. Dark mode evidence: Credit card + last 4 digits + privacy banner + save.
          final darkKey = GlobalKey();
          await tester.pumpWidget(
            _buildSheetHarness(
              state: state,
              theme: granaDarkTheme(),
              boundaryKey: darkKey,
            ),
          );
          await _openSheet(tester);

          final cardChip = find.byKey(
            const Key('local_account_kind_creditCard'),
          );
          await _scrollSheetTo(tester, cardChip);
          await tester.tap(cardChip);
          await tester.pumpAndSettle();

          final itauShortcut = find.byKey(
            const Key('local_bank_shortcut_itau'),
          );
          await _scrollSheetTo(tester, itauShortcut);
          await tester.tap(itauShortcut);
          await tester.pumpAndSettle();

          final saveBtn = find.byKey(const Key('local_account_save_button'));
          await _scrollSheetTo(tester, saveBtn);
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            darkKey,
            '02_guided_account_dark_credit_card.png',
          );

          // 3. Accessibility 2.0x text scale on narrow 390px viewport -> zero overflow.
          tester.view.physicalSize = const Size(390, 960);
          final scale2xKey = GlobalKey();
          await tester.pumpWidget(
            _buildSheetHarness(
              state: state,
              theme: granaLightTheme(),
              boundaryKey: scale2xKey,
              textScale: 2.0,
            ),
          );
          await _openSheet(tester);

          final mpShortcut = find.byKey(
            const Key('local_bank_shortcut_mercado_pago'),
          );
          await _scrollSheetTo(tester, mpShortcut);
          await tester.tap(mpShortcut);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            scale2xKey,
            '03_guided_account_a11y_scale_2x.png',
          );

          // Verify scrolling through the entire sheet at 2.0x causes zero overflow.
          final saveBtn2x = find.byKey(const Key('local_account_save_button'));
          await _scrollSheetTo(tester, saveBtn2x);
          expect(tester.takeException(), isNull);

          // Invalid opening balance displays accessible live-region error without saving.
          final bankField = find.byKey(const Key('local_bank_name_field'));
          await _scrollSheetTo(tester, bankField);
          await tester.enterText(bankField, 'Banco do Bairro');
          await tester.pumpAndSettle();
          final balanceField2x = find.byKey(
            const Key('local_opening_balance_field'),
          );
          await _scrollSheetTo(tester, balanceField2x);
          await tester.enterText(balanceField2x, 'abc');
          await tester.pumpAndSettle();
          await _scrollSheetTo(tester, saveBtn2x);
          await tester.tap(saveBtn2x);
          await tester.pumpAndSettle();

          final balanceErrorFinder = find.byKey(
            const Key('local_account_error_message'),
          );
          expect(balanceErrorFinder, findsOneWidget);
          expect(
            find.textContaining('Informe um saldo inicial válido'),
            findsOneWidget,
          );
          expect(
            tester.getSemantics(balanceErrorFinder),
            matchesSemantics(isLiveRegion: true),
          );
          expect(tester.takeException(), isNull);

          // Empty bank name validation at 2.0x works cleanly.
          final clearBankBtn = find.byKey(const Key('local_bank_name_clear'));
          await _scrollSheetTo(tester, clearBankBtn);
          await tester.tap(clearBankBtn);
          await tester.pumpAndSettle();

          await _scrollSheetTo(tester, saveBtn2x);
          await tester.tap(saveBtn2x);
          await tester.pumpAndSettle();
          final emptyBankErrorFinder = find.byKey(
            const Key('local_account_error_message'),
          );
          expect(emptyBankErrorFinder, findsOneWidget);
          expect(
            tester.getSemantics(emptyBankErrorFinder),
            matchesSemantics(isLiveRegion: true),
          );
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(const Key('local_account_close_button')));
          await tester.pumpAndSettle();
          expect(find.byType(AddLocalAccountSheet), findsNothing);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
