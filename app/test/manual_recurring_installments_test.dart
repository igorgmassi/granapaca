import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';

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

AppState _buildLocalStateAnchored({
  ThemeMode themeMode = ThemeMode.light,
  bool hideValues = false,
  DateTime? today,
}) {
  return AppState(
    initialMode: AppMode.localDevice,
    dataset: Dataset(
      banks: const [
        Bank(
          'bank-horizonte',
          'Banco Horizonte',
          colorValue: 0xFF2B6CB0,
          lastSyncedLabel: 'Local',
        ),
      ],
      accounts: const [
        Account(
          id: 'acct-main',
          bankId: 'bank-horizonte',
          name: 'Conta Principal',
          kind: AccountKind.checking,
          openingBalanceCents: 500000,
        ),
      ],
      transactions: const [],
      today: today ?? DateTime(2026, 1, 31),
    ),
    preferencesStore: InMemoryPreferencesStore(
      themeMode: themeMode,
      hideValues: hideValues,
    ),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
  );
}

Widget _wrapSheet({
  required AppState state,
  required GlobalKey boundaryKey,
  required ThemeData theme,
  Size size = const Size(412, 915),
  double textScale = 1.0,
}) {
  return RepaintBoundary(
    key: boundaryKey,
    child: AppScope(
      state: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: const Scaffold(body: SafeArea(child: CashEntrySheet())),
        ),
      ),
    ),
  );
}

void main() {
  group('Issue #130 — Monthly recurrence and installments in CashEntrySheet', () {
    testWidgets(
      'creates 4 monthly recurring transactions with month-end clamping and previews total',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildLocalStateAnchored(today: DateTime(2026, 1, 31));
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheet(
            state: state,
            boundaryKey: boundaryKey,
            theme: granaLightTheme(),
          ),
        );
        await tester.pumpAndSettle();

        final amountField = find.byKey(const Key('cash_amount_field'));
        final descField = find.byKey(const Key('cash_description_field'));
        await _scrollAndEnsureVisible(tester, amountField);
        await tester.enterText(amountField, '120,00');
        await tester.enterText(descField, 'Aluguel');
        await tester.pumpAndSettle();

        final monthlyPill = find.byKey(const Key('cash_schedule_monthly'));
        await _scrollAndEnsureVisible(tester, monthlyPill);
        await tester.tap(monthlyPill);
        await tester.pumpAndSettle();

        final preset3 = find.byKey(const Key('cash_monthly_preset_3'));
        await _scrollAndEnsureVisible(tester, preset3);
        await tester.tap(preset3);
        await tester.pumpAndSettle();

        final incBtn = find.byKey(const Key('cash_schedule_count_inc'));
        await _scrollAndEnsureVisible(tester, incBtn);
        await tester.tap(incBtn);
        await tester.pumpAndSettle();

        final preview = find.byKey(const Key('cash_schedule_preview'));
        await _scrollAndEnsureVisible(tester, preview);
        expect(preview, findsOneWidget);
        expect(find.text('4 meses'), findsOneWidget);
        expect(
          find.textContaining('4 lançamentos de R\$ 120,00'),
          findsOneWidget,
        );
        expect(find.textContaining('total R\$ 480,00'), findsOneWidget);
        expect(find.textContaining('28/02/2026'), findsOneWidget);
        expect(find.text('Período: 31/01/2026 até 30/04/2026'), findsOneWidget);
        expect(find.text('4/4 · 30/04/2026'), findsOneWidget);
        expect(
          find.textContaining('último dia do mês'),
          findsOneWidget,
        );

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_cash_entry_monthly_light.png',
        );

        final saveBtn = find.byKey(const Key('cash_save_button'));
        await _scrollAndEnsureVisible(tester, saveBtn);
        expect(
          find.text('Salvar 4 lançamentos mensais'),
          findsOneWidget,
        );
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final saved = [...state.originalDataset.transactions]
          ..sort((a, b) => a.date.compareTo(b.date));
        expect(saved, hasLength(4));
        expect(saved.map((t) => t.amountCents), everyElement(-12000));
        expect(saved.map((t) => t.description), everyElement('Aluguel'));
        expect(saved.map((t) => t.date), [
          DateTime(2026, 1, 31),
          DateTime(2026, 2, 28),
          DateTime(2026, 3, 31),
          DateTime(2026, 4, 30),
        ]);
        for (final tx in saved) {
          expect(tx.tags, contains('recorrente'));
        }
      },
    );

    testWidgets(
      'creates 3 installments putting residual cents on the first installment and summing exact total',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildLocalStateAnchored(today: DateTime(2026, 4, 10));
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheet(
            state: state,
            boundaryKey: boundaryKey,
            theme: granaLightTheme(),
          ),
        );
        await tester.pumpAndSettle();

        final amountField = find.byKey(const Key('cash_amount_field'));
        final descField = find.byKey(const Key('cash_description_field'));
        await _scrollAndEnsureVisible(tester, amountField);
        await tester.enterText(amountField, '100,00');
        await tester.enterText(descField, 'Fone');
        await tester.pumpAndSettle();

        final instPill = find.byKey(const Key('cash_schedule_installments'));
        await _scrollAndEnsureVisible(tester, instPill);
        await tester.tap(instPill);
        await tester.pumpAndSettle();

        final preview = find.byKey(const Key('cash_schedule_preview'));
        await _scrollAndEnsureVisible(tester, preview);
        expect(
          find.textContaining('1ª parcela de R\$ 33,34'),
          findsOneWidget,
        );
        expect(
          find.textContaining('2 parcelas de R\$ 33,33'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Total exato: R\$ 100,00 (3x)'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('cash_schedule_residual_notice')),
          findsOneWidget,
        );
        expect(
          find.textContaining('Centavos residuais: R\$ 0,01'),
          findsOneWidget,
        );

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_cash_entry_installments_residual_light.png',
        );

        final saveBtn = find.byKey(const Key('cash_save_button'));
        await _scrollAndEnsureVisible(tester, saveBtn);
        expect(find.text('Salvar em 3x'), findsOneWidget);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final saved = [...state.originalDataset.transactions]
          ..sort((a, b) => a.date.compareTo(b.date));
        expect(saved, hasLength(3));
        expect(saved.map((t) => t.amountCents), [-3334, -3333, -3333]);
        expect(
          saved.fold<int>(0, (sum, tx) => sum + tx.amountCents),
          -10000,
        );
        expect(saved.map((t) => t.description), [
          'Fone (1/3)',
          'Fone (2/3)',
          'Fone (3/3)',
        ]);
        expect(saved.map((t) => t.date), [
          DateTime(2026, 4, 10),
          DateTime(2026, 5, 10),
          DateTime(2026, 6, 10),
        ]);
        for (final tx in saved) {
          expect(tx.tags, containsAll(['parcelado', '3x']));
        }
      },
    );

    testWidgets(
      'hides residual cents notice when total divides evenly and blocks zero-cent installments',
      (tester) async {
        final state = _buildLocalStateAnchored(today: DateTime(2026, 4, 10));
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheet(
            state: state,
            boundaryKey: boundaryKey,
            theme: granaLightTheme(),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('cash_amount_field')),
        );
        await tester.enterText(
          find.byKey(const Key('cash_amount_field')),
          '120,00',
        );
        await tester.enterText(
          find.byKey(const Key('cash_description_field')),
          'Curso',
        );
        await tester.pumpAndSettle();

        final instPill = find.byKey(const Key('cash_schedule_installments'));
        await _scrollAndEnsureVisible(tester, instPill);
        await tester.tap(instPill);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('cash_schedule_residual_notice')),
          findsNothing,
        );
        expect(
          find.textContaining('3 parcelas iguais de R\$ 40,00'),
          findsOneWidget,
        );

        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('cash_amount_field')),
          delta: -220,
        );
        await tester.enterText(
          find.byKey(const Key('cash_amount_field')),
          '0,02',
        );
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('cash_save_button'));
        await _scrollAndEnsureVisible(tester, saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(state.originalDataset.transactions, isEmpty);
        expect(
          find.textContaining('informe pelo menos R\$ 0,03'),
          findsAtLeastNWidgets(1),
        );
      },
    );

    testWidgets(
      'masks preview amounts and semantics when hideValues is enabled',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = _buildLocalStateAnchored(
            today: DateTime(2026, 4, 10),
            hideValues: true,
          );
          addTearDown(state.dispose);

          final boundaryKey = GlobalKey();
          await tester.pumpWidget(
            _wrapSheet(
              state: state,
              boundaryKey: boundaryKey,
              theme: granaLightTheme(),
            ),
          );
          await tester.pumpAndSettle();

          await _scrollAndEnsureVisible(
            tester,
            find.byKey(const Key('cash_amount_field')),
          );
          await tester.enterText(
            find.byKey(const Key('cash_amount_field')),
            '100,00',
          );
          await tester.enterText(
            find.byKey(const Key('cash_description_field')),
            'Fone',
          );
          await tester.pumpAndSettle();

          final instPill = find.byKey(const Key('cash_schedule_installments'));
          await _scrollAndEnsureVisible(tester, instPill);
          await tester.tap(instPill);
          await tester.pumpAndSettle();

          final preview = find.byKey(const Key('cash_schedule_preview'));
          await _scrollAndEnsureVisible(tester, preview);
          expect(
            find.descendant(
              of: preview,
              matching: find.textContaining('33,34'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: preview,
              matching: find.textContaining('100,00'),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: preview,
              matching: find.textContaining(r'R$ •••'),
            ),
            findsAtLeastNWidgets(2),
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'supports demo/server cash installment entries summing exact total',
      (tester) async {
        final state = AppState(
          initialMode: AppMode.demo,
          dataset: Dataset(
            banks: const [],
            accounts: const [],
            transactions: const [],
            today: DateTime(2026, 4, 10),
          ),
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
        );
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheet(
            state: state,
            boundaryKey: boundaryKey,
            theme: granaLightTheme(),
          ),
        );
        await tester.pumpAndSettle();

        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('cash_amount_field')),
        );
        await tester.enterText(
          find.byKey(const Key('cash_amount_field')),
          '50,01',
        );
        await tester.enterText(
          find.byKey(const Key('cash_description_field')),
          'Feira',
        );
        await tester.pumpAndSettle();

        final instPill = find.byKey(const Key('cash_schedule_installments'));
        await _scrollAndEnsureVisible(tester, instPill);
        await tester.tap(instPill);
        await tester.pumpAndSettle();

        final preset2 = find.byKey(const Key('cash_installment_preset_2'));
        await _scrollAndEnsureVisible(tester, preset2);
        await tester.tap(preset2);
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('cash_save_button'));
        await _scrollAndEnsureVisible(tester, saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final saved = [...state.originalDataset.transactions]
          ..sort((a, b) => a.date.compareTo(b.date));
        expect(saved, hasLength(2));
        expect(saved.map((t) => t.amountCents), [-2501, -2500]);
      },
    );

    testWidgets(
      'keeps all schedule controls >=48dp with zero overflow at 2.0x text scale in dark mode',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildLocalStateAnchored(
          themeMode: ThemeMode.dark,
          today: DateTime(2026, 4, 10),
        );
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          _wrapSheet(
            state: state,
            boundaryKey: boundaryKey,
            theme: granaDarkTheme(),
            size: const Size(360, 800),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('cash_amount_field')),
        );
        await tester.enterText(
          find.byKey(const Key('cash_amount_field')),
          '100,00',
        );
        await tester.enterText(
          find.byKey(const Key('cash_description_field')),
          'Fone',
        );
        await tester.pumpAndSettle();

        final instPill = find.byKey(const Key('cash_schedule_installments'));
        await _scrollAndEnsureVisible(tester, instPill);
        await tester.tap(instPill);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final key in const [
          Key('cash_schedule_single'),
          Key('cash_schedule_monthly'),
          Key('cash_schedule_installments'),
          Key('cash_schedule_count_dec'),
          Key('cash_schedule_count_inc'),
          Key('cash_installment_preset_2'),
          Key('cash_installment_preset_3'),
        ]) {
          final target = find.byKey(key);
          if (target.evaluate().isEmpty) {
            await _scrollAndEnsureVisible(tester, target);
          } else {
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
          }
          _expectTouchTargetAtLeast48(tester, target);
        }

        await _scrollAndEnsureVisible(
          tester,
          find.byKey(const Key('cash_schedule_preview')),
        );
        expect(tester.takeException(), isNull);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '03_cash_entry_installments_dark_2x.png',
        );
      },
    );
  });
}
