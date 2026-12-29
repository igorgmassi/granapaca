import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/screens/app_shell.dart';
import 'package:granapaca/screens/history_screen.dart';
import 'package:granapaca/screens/home_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/screens/spending_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

AppState _createState() => AppState(
  dataset: demoDataset(),
  preferencesStore: InMemoryPreferencesStore(),
  encryptedCache: EncryptedCacheStore(
    storage: InMemoryCacheStorage(),
    keyStorage: InMemoryCacheStorage(),
  ),
);

void main() {
  testWidgets(
    'back button returns from secondary tabs to Início before popping app',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = _createState();
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      final popScopeFinder = find.descendant(
        of: find.byType(AppShell),
        matching: find.byWidgetPredicate((widget) => widget is PopScope),
      );
      expect((tester.widget(popScopeFinder) as PopScope).canPop, isTrue);

      state.selectTab(1);
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);
      expect((tester.widget(popScopeFinder) as PopScope).canPop, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.selectedTab, 0);
      expect(find.byType(HomeScreen), findsOneWidget);

      state.selectTab(2);
      await tester.pumpAndSettle();
      expect(find.byType(SpendingScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.selectedTab, 0);
      expect(find.byType(HomeScreen), findsOneWidget);

      state.selectTab(4);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.selectedTab, 0);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect((tester.widget(popScopeFinder) as PopScope).canPop, isTrue);
    },
  );

  testWidgets(
    'allows popping AppShell when on Início tab',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = _createState();
      addTearDown(state.dispose);
      final navKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            navigatorKey: navKey,
            theme: granaLightTheme(),
            home: const Scaffold(body: Text('Root Sentinel')),
          ),
        ),
      );
      navKey.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const AppShell()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);

      state.selectTab(2);
      await tester.pumpAndSettle();
      expect(state.selectedTab, 2);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);
      expect(state.selectedTab, 0);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsNothing);
      expect(find.text('Root Sentinel'), findsOneWidget);
    },
  );

  testWidgets(
    'preserves pop of pushed routes, dialogs, and bottom sheets over secondary tab',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = _createState();
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      state.selectTab(1);
      await tester.pumpAndSettle();
      expect(find.byType(HistoryScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('alerts_button')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertsScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertsScreen), findsNothing);
      expect(state.selectedTab, 1);
      expect(find.byType(HistoryScreen), findsOneWidget);

      final shellContext = tester.element(find.byType(AppShell));
      showDialog<void>(
        context: shellContext,
        builder: (_) => const AlertDialog(title: Text('Diálogo teste')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Diálogo teste'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Diálogo teste'), findsNothing);
      expect(state.selectedTab, 1);

      showModalBottomSheet<void>(
        context: shellContext,
        builder: (_) => const SizedBox(
          height: 120,
          child: Center(child: Text('Modal teste')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Modal teste'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Modal teste'), findsNothing);
      expect(state.selectedTab, 1);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.selectedTab, 0);
      expect(find.byType(HomeScreen), findsOneWidget);
    },
  );
}
