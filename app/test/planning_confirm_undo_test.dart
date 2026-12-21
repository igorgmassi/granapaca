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
    'budget deletion requires confirmation, allows cancel, supports undo preserving id, and commits after SnackBar closes',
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
        final deleteBtn = find.byKey(Key('delete_budget_${initialBudget.id}'));
        await _scrollTo(tester, deleteBtn);

        final size = tester.getSize(deleteBtn);
        expect(size.width, greaterThanOrEqualTo(48.0));
        expect(size.height, greaterThanOrEqualTo(48.0));
        final semantics = tester.getSemantics(deleteBtn);
        expect(
          '${semantics.label} ${semantics.tooltip}',
          contains('Excluir orçamento de Alimentação'),
        );

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('planning_confirm_delete_dialog')),
          findsOneWidget,
        );
        expect(find.text('Excluir orçamento?'), findsOneWidget);
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_confirm_delete_budget_dialog_light.png',
        );

        final cancelSize = tester.getSize(
          find.byKey(const Key('planning_confirm_delete_cancel')),
        );
        final confirmSize = tester.getSize(
          find.byKey(const Key('planning_confirm_delete_confirm')),
        );
        expect(cancelSize.width, greaterThanOrEqualTo(48.0));
        expect(cancelSize.height, greaterThanOrEqualTo(48.0));
        expect(confirmSize.width, greaterThanOrEqualTo(48.0));
        expect(confirmSize.height, greaterThanOrEqualTo(48.0));

        await tester.tap(
          find.byKey(const Key('planning_confirm_delete_cancel')),
        );
        await tester.pumpAndSettle();
        expect(deleteBtn, findsOneWidget);

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('planning_confirm_delete_confirm')),
        );
        await tester.pumpAndSettle();

        expect(deleteBtn, findsNothing);
        expect(find.text('Desfazer'), findsOneWidget);

        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();

        expect(deleteBtn, findsOneWidget);
        final restored = state.budgets.firstWhere(
          (b) => b.category == SpendingCategory.food,
        );
        expect(restored.id, initialBudget.id);
        expect(restored.limitCents, initialBudget.limitCents);
        expect(restored.alertThreshold, initialBudget.alertThreshold);

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('planning_confirm_delete_confirm')),
        );
        await tester.pumpAndSettle();
        expect(deleteBtn, findsNothing);

        final scaffoldState = tester.state<ScaffoldState>(find.byType(Scaffold));
        ScaffoldMessenger.of(scaffoldState.context).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(
          state.budgets.any((b) => b.id == initialBudget.id),
          isFalse,
        );
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'goal deletion confirms and undo restores same id, progress, targetDate and reserve link',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          initialMode: AppMode.demo,
        );
        final targetGoal = state.goals.firstWhere(
          (g) => g.id == 'goal-demo-emergency',
        );
        state.configureEmergencyReserve(linkedGoalId: targetGoal.id);
        final boundaryKey = await _pumpPlanning(
          tester,
          state,
          brightness: Brightness.dark,
        );

        final deleteBtn = find.byKey(Key('delete_goal_${targetGoal.id}'));
        await _scrollTo(tester, deleteBtn);

        final size = tester.getSize(deleteBtn);
        expect(size.width, greaterThanOrEqualTo(48.0));
        expect(size.height, greaterThanOrEqualTo(48.0));
        final semantics = tester.getSemantics(deleteBtn);
        expect(
          '${semantics.label} ${semantics.tooltip}',
          contains('Excluir meta ${targetGoal.name}'),
        );

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('Excluir meta?'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('planning_confirm_delete_confirm')),
        );
        await tester.pumpAndSettle();

        expect(deleteBtn, findsNothing);
        expect(find.text('Desfazer'), findsOneWidget);
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_undo_delete_goal_snackbar_dark.png',
        );

        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();

        expect(deleteBtn, findsOneWidget);
        final restored = state.goals.firstWhere((g) => g.id == targetGoal.id);
        expect(restored.targetCents, targetGoal.targetCents);
        expect(restored.currentCents, targetGoal.currentCents);
        expect(restored.targetDate, targetGoal.targetDate);
        expect(state.emergencyReserveReport.linkedGoalId, targetGoal.id);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'alert rule deletion masks values in privacy mode and undo avoids spurious alerts for exceeded inactive rule',
    (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      try {
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore()..writeHideValues(true),
          initialMode: AppMode.demo,
        );
        final initialAlertCount = state.alerts.length;
        final rule = state.addSpendingAlertRuleFromText(
          'me avise quando alimentacao passar de R\$ 10',
        )!;
        final alertsAfterCreate = state.alerts.length;
        expect(alertsAfterCreate, greaterThan(initialAlertCount));
        state.toggleSpendingAlertRule(rule.id, false);
        final boundaryKey = await _pumpPlanning(
          tester,
          state,
          textScale: 2.0,
          surfaceSize: const Size(360, 800),
        );

        final deleteBtn = find.byKey(Key('delete_spending_alert_${rule.id}'));
        await _scrollTo(tester, deleteBtn);

        final size = tester.getSize(deleteBtn);
        expect(size.width, greaterThanOrEqualTo(48.0));
        expect(size.height, greaterThanOrEqualTo(48.0));
        final semantics = tester.getSemantics(deleteBtn);
        final desc = '${semantics.label} ${semantics.tooltip}';
        expect(desc, contains('valor oculto'));
        expect(desc, isNot(contains('10,00')));

        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        final dialog = find.byKey(const Key('planning_confirm_delete_dialog'));
        expect(find.text('Excluir alerta?'), findsOneWidget);
        expect(
          find.descendant(of: dialog, matching: find.textContaining('10,00')),
          findsNothing,
        );
        expect(
          find.descendant(
            of: dialog,
            matching: find.textContaining(r'R$ •••'),
          ),
          findsOneWidget,
        );
        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '03_confirm_delete_alert_privacy_2x.png',
        );

        await tester.tap(
          find.byKey(const Key('planning_confirm_delete_confirm')),
        );
        await tester.pumpAndSettle();
        expect(deleteBtn, findsNothing);
        expect(find.text('Desfazer'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.textContaining('10,00'),
          ),
          findsNothing,
        );

        await tester.tap(find.text('Desfazer'));
        await tester.pumpAndSettle();

        expect(deleteBtn, findsOneWidget);
        final restored = state.spendingAlertRules.firstWhere(
          (r) => r.id == rule.id,
        );
        expect(restored.isActive, isFalse);
        expect(state.alerts.length, alertsAfterCreate);
        expect(tester.takeException(), isNull);
      } finally {
        semanticsHandle.dispose();
      }
    },
  );
}
