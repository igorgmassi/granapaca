import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/cards_transfers_engine.dart';
import 'package:granapaca/finance/irpf_nfce_engine.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/screens/connections_screen.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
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
  for (var depth = 0; depth < 8; depth++) {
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

Future<void> _scrollAndEnsureVisible(
  WidgetTester tester,
  Finder finder, {
  double delta = 220,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void _expectTouchTargetAtLeast48(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  final size = tester.getSize(finder);
  expect(
    size.width,
    greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
    reason: 'Expected width >= 48dp for $finder, got ${size.width}',
  );
  expect(
    size.height,
    greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
    reason: 'Expected height >= 48dp for $finder, got ${size.height}',
  );
}

Future<AppState> _buildLocalState({
  ThemeMode themeMode = ThemeMode.light,
}) async {
  final state = AppState(
    preferencesStore: InMemoryPreferencesStore(themeMode: themeMode),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
  );
  await state.startLocalDeviceMode(
    initialBankName: 'Banco Horizonte',
    initialAccountName: 'Conta Principal',
    openingBalanceCents: 250000,
  );
  return state;
}

void main() {
  group('Issue #109 — Guided first entry in CashEntrySheet', () {
    testWidgets(
      'displays 3-step visual guide, Paçoca tappable examples ("mercado 85 pix", "farmacia 42 debito"), >=48dp targets, and saves in <=3 taps',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = await _buildLocalState(themeMode: ThemeMode.light);
          addTearDown(state.dispose);

          final lightKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: lightKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  home: const Scaffold(body: CashEntrySheet()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          expect(
            find.byKey(const Key('cash_guided_entry_banner')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('cash_guided_steps_row')),
            findsOneWidget,
          );
          expect(find.text('1. Valor'), findsOneWidget);
          expect(find.text('2. Conta/categ.'), findsOneWidget);
          expect(find.text('3. Salvar'), findsOneWidget);
          expect(
            find.bySemanticsLabel(
              'Fluxo em até 3 toques: passo 1 valor, passo 2 categoria e conta, passo 3 salvar.',
            ),
            findsOneWidget,
          );

          expect(find.text('mercado 85 pix'), findsOneWidget);
          expect(find.text('farmacia 42 debito'), findsOneWidget);

          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('cash_phrase_example_0')),
          );
          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('cash_phrase_example_1')),
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('cash_phrase_example_0')))
                .label,
            contains('mercado 85 pix'),
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('cash_phrase_example_1')))
                .label,
            contains('farmacia 42 debito'),
          );

          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('entry_kind_expense')),
          );
          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('entry_kind_income')),
          );
          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('entry_pm_pix')),
          );
          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('entry_add_account_shortcut')),
          );

          await _captureEvidenceIfRequested(
            tester,
            lightKey,
            '01_cash_entry_guided_local_light.png',
          );

          // Tap 1: Tap Paçoca example "mercado 85 pix" -> populates value, category, payment method & preview
          await tester.tap(find.byKey(const Key('cash_phrase_example_0')));
          await tester.pumpAndSettle();

          final preview = find.byKey(const Key('cash_natural_phrase_preview'));
          expect(preview, findsOneWidget);
          expect(
            find.descendant(of: preview, matching: find.text('Mercado')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: preview, matching: find.text('Pix')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: preview, matching: find.text('Alimentação')),
            findsOneWidget,
          );
          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('cash_natural_phrase_clear')),
          );

          // Tap 2: Save entry -> saves immediately in <=3 taps!
          final saveBtn = find.byKey(const Key('cash_save_button'));
          await _scrollAndEnsureVisible(tester, saveBtn);
          _expectTouchTargetAtLeast48(tester, saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(state.originalDataset.transactions, hasLength(1));
          final firstTx = state.originalDataset.transactions.single;
          expect(firstTx.description, 'Mercado');
          expect(firstTx.amountCents, -8500);
          expect(firstTx.paymentMethod, PaymentMethod.pix);
          expect(firstTx.category, SpendingCategory.food);

          // Dark theme + second example "farmacia 42 debito"
          final darkKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: darkKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaDarkTheme(),
                  home: const Scaffold(body: CashEntrySheet()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('cash_phrase_example_1')));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(const Key('cash_natural_phrase_preview')),
              matching: find.text('Farmacia'),
            ),
            findsOneWidget,
          );

          await _captureEvidenceIfRequested(
            tester,
            darkKey,
            '02_cash_entry_example_applied_dark.png',
          );

          await _scrollAndEnsureVisible(tester, saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();
          expect(state.originalDataset.transactions, hasLength(2));
          final secondTx = state.originalDataset.transactions.first;
          expect(secondTx.description, 'Farmacia');
          expect(secondTx.amountCents, -4200);
          expect(secondTx.paymentMethod, PaymentMethod.debit);
          expect(secondTx.category, SpendingCategory.health);

          // Manual entry without natural phrase also updates the 3-step guide
          await tester.pumpWidget(
            AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(),
                home: const Scaffold(body: CashEntrySheet()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final amountField = find.byKey(const Key('cash_amount_field'));
          await _scrollAndEnsureVisible(tester, amountField);
          await tester.enterText(amountField, '55,00');
          await tester.pumpAndSettle();

          final descField = find.byKey(const Key('cash_description_field'));
          await _scrollAndEnsureVisible(tester, descField);
          await tester.enterText(descField, 'Padaria');
          await tester.pumpAndSettle();

          await _scrollAndEnsureVisible(
            tester,
            find.byKey(const Key('cash_guided_entry_banner')),
            delta: -220,
          );
          expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'renders CashEntrySheet at 2.0x text scale on 390x844 with zero overflow',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = await _buildLocalState(themeMode: ThemeMode.light);
        addTearDown(state.dispose);

        final scaleKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: scaleKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                ),
                home: const Scaffold(body: CashEntrySheet()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final exampleZero = find.byKey(const Key('cash_phrase_example_0'));
        await _scrollAndEnsureVisible(tester, exampleZero);
        await tester.tap(exampleZero);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final preview2x = find.byKey(const Key('cash_natural_phrase_preview'));
        await _scrollAndEnsureVisible(tester, preview2x);
        expect(preview2x, findsOneWidget);
        expect(tester.takeException(), isNull);

        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('cash_guided_entry_banner')),
          delta: -220,
        );
        await _captureEvidenceIfRequested(
          tester,
          scaleKey,
          '03_cash_entry_a11y_2x.png',
        );
      },
    );
  });

  group('Issue #109 — Guided CSV/OFX & NFC-e import in ConnectionsScreen', () {
    testWidgets(
      'shows step-by-step CSV/OFX download guide, NFC-e QR guide shortcut, >=48dp preset chips, and zero overflow at 2.0x',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = await _buildLocalState(themeMode: ThemeMode.light);
          addTearDown(state.dispose);

          final lightKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: lightKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  home: const ConnectionsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final guideCard = find.byKey(
            const Key('connections_statement_download_guide'),
          );
          await tester.scrollUntilVisible(
            guideCard,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(guideCard, findsOneWidget);
          expect(
            find.text('Como baixar o extrato (CSV ou OFX) no app do banco'),
            findsOneWidget,
          );
          expect(
            find.text('Abra o extrato ou a fatura no app do banco'),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('connections_nfce_qr_mini_guide')),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              RegExp(r'^Passo 1: Abra o extrato ou a fatura no app do banco\..*'),
            ),
            findsOneWidget,
          );

          final openNfceBtn = find.byKey(
            const Key('connections_open_import_nfce_button'),
          );
          _expectTouchTargetAtLeast48(tester, openNfceBtn);

          await _captureEvidenceIfRequested(
            tester,
            lightKey,
            '04_connections_csv_ofx_guide_light.png',
          );

          final presetsCard = find.byKey(
            const Key('br_bank_presets_section'),
          );
          await tester.scrollUntilVisible(
            presetsCard,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          for (final preset in brBankPresets) {
            final chip = find.byKey(Key('br_preset_chip_${preset.bankCode}'));
            await _scrollAndEnsureVisible(tester, chip, delta: 120);
            _expectTouchTargetAtLeast48(tester, chip);
            expect(
              tester.getSemantics(chip).label,
              contains(preset.institutionName),
            );
          }
          _expectTouchTargetAtLeast48(
            tester,
            find.byKey(const Key('br_preset_open_dialog_button')),
          );

          // Navigate from ConnectionsScreen NFC-e shortcut to ReceiptsExportScreen
          await _scrollAndEnsureVisible(tester, openNfceBtn, delta: -240);
          await tester.tap(openNfceBtn);
          await tester.pumpAndSettle();
          expect(find.byType(ReceiptsExportScreen), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();

          // Narrow 390x844 at 2.0x text scale in Dark mode -> zero overflow!
          tester.view.physicalSize = const Size(390, 844);
          final dark2xKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: dark2xKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaDarkTheme(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child!,
                  ),
                  home: const ConnectionsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.scrollUntilVisible(
            find.byKey(const Key('connections_statement_download_guide')),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            dark2xKey,
            '05_connections_guide_dark_2x.png',
          );

          await _scrollAndEnsureVisible(
            tester,
            find.byKey(const Key('br_preset_open_dialog_button')),
            delta: 240,
          );
          await tester.tap(find.byKey(const Key('br_preset_open_dialog_button')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('Issue #109 — Guided NFC-e QR & CSV/OFX in ReceiptsExportScreen', () {
    testWidgets(
      'displays step-by-step NFC-e QR & CSV/OFX download guides, >=48dp UF chips, descriptive semantics, and zero overflow at 2.0x',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = await _buildLocalState(themeMode: ThemeMode.light);
          addTearDown(state.dispose);

          final lightKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: lightKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  home: const ReceiptsExportScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          expect(
            find.byKey(const Key('nfce_qr_guided_card')),
            findsOneWidget,
          );
          expect(
            find.text('Como ler o QR Code de uma NFC-e sem complicação'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(
              RegExp(r'^Passo 1: Ache o QR Code na notinha\..*'),
            ),
            findsOneWidget,
          );

          await _captureEvidenceIfRequested(
            tester,
            lightKey,
            '06_receipts_nfce_qr_guide_light.png',
          );

          await tester.scrollUntilVisible(
            find.byKey(const Key('nfce_multi_uf_badges')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          for (final uf in supportedNfceUfs) {
            final chip = find.byKey(Key('nfce_uf_chip_$uf'));
            await tester.scrollUntilVisible(
              chip,
              120,
              scrollable: find.byType(Scrollable).first,
            );
            _expectTouchTargetAtLeast48(tester, chip);
            expect(
              tester.getSemantics(chip).label,
              contains('Carregar exemplo de NFC-e de $uf'),
            );
          }

          // Dark theme: scroll to Export & Import CSV/OFX guide + open import dialog quick tip
          final darkKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: darkKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaDarkTheme(),
                  home: const ReceiptsExportScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final statementGuide = find.byKey(
            const Key('statement_download_guided_card'),
          );
          await tester.scrollUntilVisible(
            statementGuide,
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(statementGuide, findsOneWidget);
          expect(
            find.text('Como baixar o extrato (CSV ou OFX) no app do banco'),
            findsOneWidget,
          );

          await _captureEvidenceIfRequested(
            tester,
            darkKey,
            '07_receipts_statement_guide_dark.png',
          );

          final importBtn = find.byKey(const Key('import_statement_button'));
          await _scrollAndEnsureVisible(tester, importBtn, delta: 240);
          await tester.tap(importBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('import_dialog_quick_tip')),
            findsOneWidget,
          );
          await tester.tap(find.text('Cancelar'));
          await tester.pumpAndSettle();

          // Narrow 390x844 at 2.0x text scale -> zero overflow!
          tester.view.physicalSize = const Size(390, 844);
          final scale2xKey = GlobalKey();
          await tester.pumpWidget(
            RepaintBoundary(
              key: scale2xKey,
              child: AppScope(
                state: state,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: granaLightTheme(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: const TextScaler.linear(2.0)),
                    child: child!,
                  ),
                  home: const ReceiptsExportScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.scrollUntilVisible(
            find.byKey(const Key('nfce_qr_guided_card')),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await _captureEvidenceIfRequested(
            tester,
            scale2xKey,
            '08_receipts_a11y_2x.png',
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
