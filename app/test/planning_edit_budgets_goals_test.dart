import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

Future<GlobalKey> _pumpPlanning(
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
            body: SafeArea(child: SpendingPlanningTab()),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return boundaryKey;
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    240,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _ensureRealFontsLoadedForEvidence();
  });

  testWidgets(
    'edits existing budget limit and threshold in-place without losing id',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          initialMode: AppMode.demo,
        );
        final boundaryKey = await _pumpPlanning(tester, state);
        final initialBudget = state.budgets.firstWhere(
          (b) => b.category == SpendingCategory.food,
        );

        final editBtn = find.byKey(Key('edit_budget_${initialBudget.id}'));
        await _scrollTo(tester, editBtn);
        expect(tester.getSize(editBtn).width, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(editBtn).height, greaterThanOrEqualTo(48.0));
        final sem = tester.getSemantics(editBtn);
        expect(
          '${sem.label} ${sem.tooltip}',
          contains('Editar orçamento de Alimentação'),
        );

        await tester.tap(editBtn);
        await tester.pumpAndSettle();
        expect(find.text('Editar orçamento mensal'), findsOneWidget);
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_edit_budget_dialog_light.png',
        );

        await tester.enterText(
          find.byKey(const Key('budget_limit_field')),
          '0',
        );
        await tester.tap(find.byKey(const Key('budget_save_button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Informe um limite válido maior que zero.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('budget_limit_field')),
          '1500,00',
        );
        await tester.tap(find.byKey(const Key('budget_save_button')));
        await tester.pumpAndSettle();

        final updated = state.budgets.firstWhere(
          (b) => b.category == SpendingCategory.food,
        );
        expect(updated.id, initialBudget.id);
        expect(updated.limitCents, 150000);
        expect(updated.alertThreshold, initialBudget.alertThreshold);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'edits goal name, target amount, and target date while preserving progress and link',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          initialMode: AppMode.demo,
        );
        final initialGoal = state.goals.firstWhere(
          (g) => g.id == 'goal-demo-emergency',
        );
        state.configureEmergencyReserve(linkedGoalId: initialGoal.id);
        final boundaryKey = await _pumpPlanning(
          tester,
          state,
          brightness: Brightness.dark,
        );

        final editBtn = find.byKey(Key('edit_goal_${initialGoal.id}'));
        await _scrollTo(tester, editBtn);
        expect(tester.getSize(editBtn).width, greaterThanOrEqualTo(48.0));
        expect(tester.getSize(editBtn).height, greaterThanOrEqualTo(48.0));
        final sem = tester.getSemantics(editBtn);
        expect(
          '${sem.label} ${sem.tooltip}',
          contains('Editar meta ${initialGoal.name}'),
        );

        await tester.tap(editBtn);
        await tester.pumpAndSettle();
        expect(find.text('Editar meta financeira'), findsOneWidget);
        expect(
          find.byKey(const Key('goal_current_preserved_note')),
          findsOneWidget,
        );
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_edit_goal_dialog_dark.png',
        );

        await tester.enterText(
          find.byKey(const Key('goal_name_field')),
          'Reserva reforçada',
        );
        await tester.enterText(
          find.byKey(const Key('goal_target_field')),
          '24000,00',
        );
        await tester.tap(find.byKey(const Key('goal_target_date_clear')));
        await tester.pumpAndSettle();
        expect(find.text('Definir prazo (opcional)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('goal_save_button')));
        await tester.pumpAndSettle();

        final updated = state.goals.firstWhere(
          (g) => g.name == 'Reserva reforçada',
        );
        expect(updated.targetCents, 2400000);
        expect(updated.currentCents, initialGoal.currentCents);
        expect(updated.targetDate, isNull);
        expect(state.emergencyReserveReport.linkedGoalId, updated.id);
        expect(
          state.goals.any((g) => g.name == initialGoal.name),
          isFalse,
        );
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'privacy mode keeps existing target when blank and renders cleanly at 2.0x scale',
    (tester) async {
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore()..writeHideValues(true),
        initialMode: AppMode.demo,
      );
      final initialGoal = state.goals.firstWhere(
        (g) => g.id == 'goal-demo-trip',
      );
      final boundaryKey = await _pumpPlanning(
        tester,
        state,
        textScale: 2.0,
        surfaceSize: const Size(360, 800),
      );

      final editBtn = find.byKey(Key('edit_goal_${initialGoal.id}'));
      await _scrollTo(tester, editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      final dialog = find.byKey(const Key('goal_form_dialog'));
      expect(
        find.descendant(of: dialog, matching: find.textContaining('2.400')),
        findsNothing,
      );
      expect(
        find.descendant(of: dialog, matching: find.textContaining('2400')),
        findsNothing,
      );
      expect(
        find.descendant(of: dialog, matching: find.textContaining('6.000')),
        findsNothing,
      );
      expect(
        find.descendant(of: dialog, matching: find.textContaining('6000')),
        findsNothing,
      );
      expect(
        find.text('Em branco mantém o valor alvo atual.'),
        findsOneWidget,
      );
      await _captureEvidenceIfRequested(
        tester,
        boundaryKey,
        '03_edit_goal_privacy_scale_2x.png',
      );

      await tester.enterText(
        find.byKey(const Key('goal_name_field')),
        'Viagem 2027',
      );
      await tester.tap(find.byKey(const Key('goal_save_button')));
      await tester.pumpAndSettle();

      final updated = state.goals.firstWhere((g) => g.name == 'Viagem 2027');
      expect(updated.targetCents, initialGoal.targetCents);
      expect(updated.currentCents, initialGoal.currentCents);
      expect(updated.targetDate, initialGoal.targetDate);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'budget card renders without overflow at 360x800 2.0x and keeps hidden limit when blank',
    (tester) async {
      final state = AppState(
        preferencesStore: InMemoryPreferencesStore()..writeHideValues(true),
        initialMode: AppMode.demo,
      );
      final initialBudget = state.budgets.firstWhere(
        (b) => b.category == SpendingCategory.food,
      );
      await _pumpPlanning(
        tester,
        state,
        textScale: 2.0,
        surfaceSize: const Size(360, 800),
      );

      final editBtn = find.byKey(Key('edit_budget_${initialBudget.id}'));
      await _scrollTo(tester, editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('A categoria é fixa para preservar o histórico.'),
        findsOneWidget,
      );
      expect(
        find.text('Em branco mantém o limite atual.'),
        findsOneWidget,
      );
      final slider = tester.widget<Slider>(
        find.byKey(const Key('budget_threshold_slider')),
      );
      slider.onChanged!(0.9);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('budget_save_button')));
      await tester.pumpAndSettle();

      final updated = state.budgets.firstWhere((b) => b.id == initialBudget.id);
      expect(updated.limitCents, initialBudget.limitCents);
      expect(updated.alertThreshold, 0.9);
      expect(tester.takeException(), isNull);
    },
  );
}
