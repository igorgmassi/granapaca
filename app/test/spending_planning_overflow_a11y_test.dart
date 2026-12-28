import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/spending_planning_tab.dart';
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

  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final dir = Directory(evidenceDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytesSync(byteData.buffer.asUint8List(), flush: true);
  });
}

Dataset _buildStressDataset() {
  return Dataset(
    banks: const [Bank('b1', 'Banco Aurora')],
    accounts: const [
      Account(
        id: 'chk1',
        bankId: 'b1',
        name: 'Conta Corrente',
        kind: AccountKind.checking,
        openingBalanceCents: 250000,
        currentBalanceCents: 250000,
      ),
    ],
    transactions: [
      Transaction(
        id: 1,
        accountId: 'chk1',
        date: DateTime(2026, 12, 5),
        description: 'Salário Mensal',
        amountCents: 800000,
        kind: TxKind.income,
      ),
      Transaction(
        id: 2,
        accountId: 'chk1',
        date: DateTime(2026, 12, 10),
        description: 'Mercado Central',
        amountCents: -95000,
        kind: TxKind.expense,
        category: SpendingCategory.food,
        essentiality: Essentiality.essential,
      ),
      Transaction(
        id: 3,
        accountId: 'chk1',
        date: DateTime(2026, 12, 12),
        description: 'Compra Atípica Mobiliário',
        amountCents: -180000,
        kind: TxKind.expense,
        category: SpendingCategory.housing,
        essentiality: Essentiality.flexible,
        isAtypical: true,
      ),
      Transaction(
        id: 4,
        accountId: 'chk1',
        date: DateTime(2026, 10, 15),
        description: 'Nuvem Música Streaming',
        amountCents: -3990,
        kind: TxKind.expense,
        category: SpendingCategory.services,
      ),
      Transaction(
        id: 5,
        accountId: 'chk1',
        date: DateTime(2026, 11, 15),
        description: 'Nuvem Música Streaming',
        amountCents: -3990,
        kind: TxKind.expense,
        category: SpendingCategory.services,
      ),
      Transaction(
        id: 6,
        accountId: 'chk1',
        date: DateTime(2026, 12, 15),
        description: 'Nuvem Música Streaming',
        amountCents: -4990,
        kind: TxKind.expense,
        category: SpendingCategory.services,
      ),
    ],
    today: DateTime(2026, 12, 21),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('spending_planning_tab.dart has zero Color(0x...) literals', () {
    final source = File(
      'lib/screens/spending_planning_tab.dart',
    ).readAsStringSync();
    final matches = RegExp(r'Color\(0x[0-9A-Fa-f]+\)').allMatches(source);
    expect(matches, isEmpty);
  });

  testWidgets(
    'SpendingPlanningTab renders without overflow at 360px width and 2.0x text scale (including Ahem)',
    (tester) async {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = AppState(
        dataset: _buildStressDataset(),
        preferencesStore: InMemoryPreferencesStore(),
      );
      addTearDown(state.dispose);

      state.upsertBudget(
        category: SpendingCategory.food,
        limitCents: 60000,
        alertThreshold: 0.8,
      );
      state.addGoal(
        name: 'Reserva para viagem em família',
        targetCents: 1200000,
        currentCents: 450000,
        targetDate: DateTime(2027, 10, 1),
      );
      state.addSpendingAlertRuleFromText(
        'alimentação passar de R\$ 500',
      );

      for (final scenario in [
        (name: 'light_2x_360', theme: granaLightTheme(ambientGlowEnabled: false)),
        (name: 'dark_2x_360', theme: granaDarkTheme(ambientGlowEnabled: false)),
      ]) {
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: scenario.theme,
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(360, 800),
                    textScaler: TextScaler.linear(2.0),
                  ),
                  child: const Scaffold(
                    body: SpendingPlanningTab(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('planning_projection_card')), findsOneWidget);
        expect(find.textContaining('Dia 21 de 31'), findsOneWidget);

        await _captureEvidence(
          tester,
          boundaryKey,
          'planning_top_${scenario.name}.png',
        );

        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('planning_alert_rules_card')),
          240,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Disparado'), findsOneWidget);

        await _captureEvidence(
          tester,
          boundaryKey,
          'planning_alerts_${scenario.name}.png',
        );
      }
    },
  );
}
