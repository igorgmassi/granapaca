import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/history_screen.dart';
import 'package:granapaca/security/sensitive_clipboard.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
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

Dataset _buildSyntheticDataset() {
  return Dataset(
    today: DateTime(2026, 3, 28),
    banks: const [
      Bank('bank-a', 'Banco Demo'),
    ],
    accounts: const [
      Account(
        id: 'acct-a',
        bankId: 'bank-a',
        name: 'Conta Demo',
        kind: AccountKind.checking,
      ),
    ],
    transactions: [
      Transaction(
        id: 1,
        accountId: 'acct-a',
        date: DateTime(2026, 3, 5),
        description: 'Padaria Bairro',
        amountCents: -2500,
        kind: TxKind.expense,
        category: SpendingCategory.food,
      ),
      Transaction(
        id: 2,
        accountId: 'acct-a',
        date: DateTime(2026, 3, 10),
        description: 'Mercado Central',
        amountCents: -18000,
        kind: TxKind.expense,
        category: SpendingCategory.food,
      ),
      Transaction(
        id: 3,
        accountId: 'acct-a',
        date: DateTime(2026, 3, 15),
        description: 'Farmacia Nova',
        amountCents: -9500,
        kind: TxKind.expense,
        category: SpendingCategory.health,
      ),
      Transaction(
        id: 4,
        accountId: 'acct-a',
        date: DateTime(2026, 3, 20),
        description: 'Freelance Design',
        amountCents: 40000,
        kind: TxKind.income,
      ),
      Transaction(
        id: 5,
        accountId: 'acct-a',
        date: DateTime(2026, 3, 25),
        description: 'Aluguel Mensal',
        amountCents: -150000,
        kind: TxKind.expense,
        category: SpendingCategory.housing,
      ),
    ],
  );
}

Future<GlobalKey> _pumpHistory(
  WidgetTester tester,
  AppState state, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size surfaceSize = const Size(430, 932),
}) async {
  final boundaryKey = GlobalKey();
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    RepaintBoundary(
      key: boundaryKey,
      child: AppScope(
        state: state,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: brightness == Brightness.dark
              ? granaDarkTheme()
              : granaLightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: SafeArea(child: HistoryScreen()),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return boundaryKey;
}

Future<void> _scrollFilterRowTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    180,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('history_filter_row_scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _ensureRealFontsLoadedForEvidence();
  });

  testWidgets(
    'amount range filter validates bounds, filters by absolute amount, and clears',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final state = AppState(
          dataset: _buildSyntheticDataset(),
          preferencesStore: InMemoryPreferencesStore(),
          initialMode: AppMode.localDevice,
        );
        final boundaryKey = await _pumpHistory(tester, state);

        final amountBtn = find.byKey(const Key('filter_amount_range_button'));
        await _scrollFilterRowTo(tester, amountBtn);
        expect(tester.getSize(amountBtn).height, greaterThanOrEqualTo(48.0));
        expect(
          tester.getSemantics(amountBtn).label,
          contains('Filtrar por faixa de valor'),
        );

        await tester.tap(amountBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('history_amount_filter_dialog')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('amount_filter_min_field')),
          '500,00',
        );
        await tester.enterText(
          find.byKey(const Key('amount_filter_max_field')),
          '100,00',
        );
        await tester.tap(find.byKey(const Key('amount_filter_apply_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('O valor mínimo não pode ser maior que o máximo.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('amount_filter_min_field')),
          '90,00',
        );
        await tester.enterText(
          find.byKey(const Key('amount_filter_max_field')),
          '450,00',
        );
        await tester.pumpAndSettle();
        expect(
          find.text('O valor mínimo não pode ser maior que o máximo.'),
          findsNothing,
        );
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_amount_range_dialog_light.png',
        );
        await tester.tap(find.byKey(const Key('amount_filter_apply_button')));
        await tester.pumpAndSettle();

        expect(find.text('3 transações'), findsOneWidget);
        expect(find.text('Mercado Central'), findsOneWidget);
        expect(find.text('Farmacia Nova'), findsOneWidget);
        expect(find.text('Freelance Design'), findsOneWidget);
        expect(find.text('Padaria Bairro'), findsNothing);
        expect(find.text('Aluguel Mensal'), findsNothing);
        expect(
          find.byKey(const Key('filter_chip_amount_range')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('clear_filters_inline')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('filter_chip_amount_range')), findsNothing);
        expect(find.text('5 transações'), findsOneWidget);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'sort selector orders transactions by oldest, highest amount, and lowest amount',
    (tester) async {
      final state = AppState(
        dataset: _buildSyntheticDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        initialMode: AppMode.localDevice,
      );
      await _pumpHistory(tester, state, brightness: Brightness.dark);

      final sortBtn = find.byKey(const Key('history_sort_button'));
      await _scrollFilterRowTo(tester, sortBtn);
      expect(tester.getSize(sortBtn).height, greaterThanOrEqualTo(48.0));
      expect(
        tester.getSemantics(sortBtn).label,
        contains('Ordenar extrato'),
      );

      await tester.tap(sortBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_sort_oldest')));
      await tester.pumpAndSettle();

      final padariaTop = tester.getTopLeft(find.text('Padaria Bairro')).dy;
      final aluguelTop = tester.getTopLeft(find.text('Aluguel Mensal')).dy;
      expect(padariaTop, lessThan(aluguelTop));

      await _scrollFilterRowTo(tester, sortBtn);
      await tester.tap(sortBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_sort_highestAmount')));
      await tester.pumpAndSettle();

      final highestTop = tester.getTopLeft(find.text('Aluguel Mensal')).dy;
      final secondTop = tester.getTopLeft(find.text('Freelance Design')).dy;
      final lowestTop = tester.getTopLeft(find.text('Padaria Bairro')).dy;
      expect(highestTop, lessThan(secondTop));
      expect(secondTop, lessThan(lowestTop));

      await _scrollFilterRowTo(tester, sortBtn);
      await tester.tap(sortBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_sort_lowestAmount')));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('Padaria Bairro')).dy,
        lessThan(tester.getTopLeft(find.text('Farmacia Nova')).dy),
      );
    },
  );

  testWidgets(
    'CSV export includes only filtered sorted slice and copies to clipboard',
    (tester) async {
      String? copiedCsv;
      const sensitiveChannel = MethodChannel(SensitiveClipboard.channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(sensitiveChannel, (call) async {
        if (call.method == 'setSensitiveText') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedCsv = args['text'] as String?;
          return true;
        }
        return false;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedCsv = args['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(sensitiveChannel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final state = AppState(
        dataset: _buildSyntheticDataset(),
        preferencesStore: InMemoryPreferencesStore(),
        initialMode: AppMode.localDevice,
      );
      final boundaryKey = await _pumpHistory(
        tester,
        state,
        brightness: Brightness.dark,
      );

      final amountBtn = find.byKey(const Key('filter_amount_range_button'));
      await _scrollFilterRowTo(tester, amountBtn);
      await tester.tap(amountBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('amount_filter_min_field')),
        '90,00',
      );
      await tester.enterText(
        find.byKey(const Key('amount_filter_max_field')),
        '200,00',
      );
      await tester.tap(find.byKey(const Key('amount_filter_apply_button')));
      await tester.pumpAndSettle();

      final sortBtn = find.byKey(const Key('history_sort_button'));
      await _scrollFilterRowTo(tester, sortBtn);
      await tester.tap(sortBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pick_sort_highestAmount')));
      await tester.pumpAndSettle();

      final exportBtn = find.byKey(const Key('history_export_csv_button'));
      expect(tester.getSize(exportBtn).height, greaterThanOrEqualTo(48.0));
      expect(
        tester.getSemantics(exportBtn).label,
        contains('Exportar 2 transações filtradas em CSV'),
      );

      await tester.tap(exportBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_csv_export_dialog')), findsOneWidget);
      await _captureEvidenceIfRequested(
        tester,
        boundaryKey,
        '02_history_csv_export_dialog_dark.png',
      );

      await tester.tap(find.byKey(const Key('history_csv_copy_button')));
      await tester.pumpAndSettle();

      expect(copiedCsv, isNotNull);
      final lines = copiedCsv!
          .trim()
          .split(RegExp(r'\r?\n'))
          .where((l) => l.isNotEmpty)
          .toList();
      expect(lines.length, 3);
      expect(lines[0], startsWith('Data,Descrição,'));
      expect(lines[1], contains('Mercado Central'));
      expect(lines[2], contains('Farmacia Nova'));
      expect(copiedCsv, isNot(contains('Padaria Bairro')));
      expect(copiedCsv, isNot(contains('Aluguel Mensal')));
      expect(copiedCsv, isNot(contains('Freelance Design')));
    },
  );

  testWidgets(
    'privacy mode hides CSV preview and 2.0x text scale renders without overflow',
    (tester) async {
      final state = AppState(
        dataset: _buildSyntheticDataset(),
        preferencesStore: InMemoryPreferencesStore()..writeHideValues(true),
        initialMode: AppMode.localDevice,
      );
      final boundaryKey = await _pumpHistory(
        tester,
        state,
        textScale: 2.0,
      );

      final amountBtn = find.byKey(const Key('filter_amount_range_button'));
      await _scrollFilterRowTo(tester, amountBtn);
      await tester.tap(amountBtn);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('amount_filter_min_field')),
        '50',
      );
      await tester.tap(find.byKey(const Key('amount_filter_apply_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('50,00'), findsNothing);
      await _captureEvidenceIfRequested(
        tester,
        boundaryKey,
        '03_history_privacy_scale_2x.png',
      );

      await tester.tap(find.byKey(const Key('history_export_csv_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_csv_hidden_notice')), findsOneWidget);
      expect(find.byKey(const Key('history_csv_preview_box')), findsNothing);
      await tester.tap(find.byKey(const Key('history_csv_reveal_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_csv_preview_box')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rejects negative/invalid bounds, supports max-only filter, and exports full filtered set beyond page limit',
    (tester) async {
      String? copiedCsv;
      const sensitiveChannel = MethodChannel(SensitiveClipboard.channelName);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(sensitiveChannel, (call) async {
        if (call.method == 'setSensitiveText') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedCsv = args['text'] as String?;
          return true;
        }
        return false;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedCsv = args['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(sensitiveChannel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final dataset = Dataset(
        today: DateTime(2026, 3, 28),
        banks: const [Bank('bank-a', 'Banco Demo')],
        accounts: const [
          Account(
            id: 'acct-a',
            bankId: 'bank-a',
            name: 'Conta Demo',
            kind: AccountKind.checking,
          ),
        ],
        transactions: [
          for (var i = 1; i <= 30; i++)
            Transaction(
              id: i,
              accountId: 'acct-a',
              date: DateTime(2026, 3, (i % 27) + 1),
              description: i == 1 ? '=HYPERLINK("x") Item' : 'Item $i',
              amountCents: -(i * 1000),
              kind: TxKind.expense,
              category: SpendingCategory.food,
            ),
        ],
      );
      final state = AppState(
        dataset: dataset,
        preferencesStore: InMemoryPreferencesStore(),
        initialMode: AppMode.localDevice,
      );
      await _pumpHistory(tester, state);

      final amountBtn = find.byKey(const Key('filter_amount_range_button'));
      await _scrollFilterRowTo(tester, amountBtn);
      await tester.tap(amountBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('amount_filter_min_field')),
        '-10',
      );
      await tester.tap(find.byKey(const Key('amount_filter_apply_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('Informe um valor mínimo válido maior ou igual a zero.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('amount_filter_min_field')),
        '',
      );
      await tester.enterText(
        find.byKey(const Key('amount_filter_max_field')),
        '280,00',
      );
      await tester.tap(find.byKey(const Key('amount_filter_apply_button')));
      await tester.pumpAndSettle();
      expect(find.text('28 transações'), findsOneWidget);

      await tester.tap(find.byKey(const Key('history_export_csv_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history_csv_copy_button')));
      await tester.pumpAndSettle();

      expect(copiedCsv, isNotNull);
      final lines = copiedCsv!
          .trim()
          .split(RegExp(r'\r?\n'))
          .where((l) => l.isNotEmpty)
          .toList();
      expect(lines.length, 29);
      expect(copiedCsv, contains("'=HYPERLINK("));
      expect(copiedCsv, isNot(contains('Item 29')));
      expect(copiedCsv, isNot(contains('Item 30')));
    },
  );
}
