import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/history_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

AppState _buildState() => AppState(
  dataset: Dataset(
    banks: const [Bank('b1', 'Banco Horizonte')],
    accounts: const [
      Account(
        id: 'acc-1',
        bankId: 'b1',
        name: 'Conta Principal',
        kind: AccountKind.checking,
      ),
    ],
    transactions: [
      Transaction(
        id: 1,
        accountId: 'acc-1',
        date: DateTime(2026, 3, 20),
        description: 'Padaria Pão Quente',
        amountCents: -2500,
        kind: TxKind.expense,
        category: SpendingCategory.food,
      ),
      Transaction(
        id: 2,
        accountId: 'acc-1',
        date: DateTime(2026, 3, 19),
        description: 'Mercado Central',
        amountCents: -12000,
        kind: TxKind.expense,
        category: SpendingCategory.food,
      ),
      Transaction(
        id: 3,
        accountId: 'acc-1',
        date: DateTime(2026, 3, 18),
        description: 'Farmácia Vida',
        amountCents: -4500,
        kind: TxKind.expense,
        category: SpendingCategory.health,
      ),
    ],
    today: DateTime(2026, 3, 28),
  ),
  preferencesStore: InMemoryPreferencesStore(),
  initialMode: AppMode.demo,
);

Widget _wrap(AppState state) => AppScope(
  state: state,
  child: MaterialApp(
    theme: granaLightTheme(),
    home: const Scaffold(body: HistoryScreen()),
  ),
);

void main() {
  testWidgets(
    'debounces rapid typing into a single filter update and shows clear button immediately',
    (tester) async {
      final state = _buildState();
      addTearDown(state.dispose);

      var filterChanges = 0;
      String? lastObservedSearch = state.historyFilter.search;
      state.addListener(() {
        if (state.historyFilter.search != lastObservedSearch) {
          lastObservedSearch = state.historyFilter.search;
          filterChanges++;
        }
      });

      await tester.pumpWidget(_wrap(state));
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('history_search_field'));
      expect(find.byKey(const Key('history_search_clear')), findsNothing);
      expect(tester.widget<TextField>(searchField).decoration?.suffixIcon, isNull);

      await tester.enterText(searchField, 'p');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('history_search_clear')), findsOneWidget);
      expect(state.historyFilter.search, isNull);
      expect(filterChanges, 0);

      await tester.enterText(searchField, 'pa');
      await tester.pump(const Duration(milliseconds: 80));
      await tester.enterText(searchField, 'pad');
      await tester.pump(const Duration(milliseconds: 80));
      await tester.enterText(searchField, 'pao');
      await tester.pump(const Duration(milliseconds: 120));

      expect(state.historyFilter.search, isNull);
      expect(filterChanges, 0);
      expect(find.text('3 transações'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(state.historyFilter.search, 'pao');
      expect(filterChanges, 1);
      expect(find.text('1 transação'), findsOneWidget);
      expect(find.text('Padaria Pão Quente'), findsOneWidget);
    },
  );

  testWidgets(
    'clears immediately on X button and cancels pending debounce timer',
    (tester) async {
      final state = _buildState();
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state));
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('history_search_field'));
      await tester.enterText(searchField, 'mercado');
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(find.text('1 transação'), findsOneWidget);

      await tester.enterText(searchField, 'farmacia');
      await tester.pump(const Duration(milliseconds: 60));
      expect(state.historyFilter.search, 'mercado');

      await tester.tap(find.byKey(const Key('history_search_clear')));
      await tester.pump();
      expect(state.historyFilter.search, isNull);
      expect(find.text('3 transações'), findsOneWidget);
      expect(find.byKey(const Key('history_search_clear')), findsNothing);

      await tester.pump(const Duration(milliseconds: 250));
      expect(state.historyFilter.search, isNull);
      expect(find.text('3 transações'), findsOneWidget);
    },
  );

  testWidgets(
    'applies search immediately when submitting with Enter',
    (tester) async {
      final state = _buildState();
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state));
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('history_search_field'));
      await tester.tap(searchField);
      await tester.enterText(searchField, 'farmacia');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(state.historyFilter.search, 'farmacia');
      expect(find.text('1 transação'), findsOneWidget);
      expect(find.text('Farmácia Vida'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 250));
      expect(state.historyFilter.search, 'farmacia');
    },
  );

  testWidgets(
    'syncs external filter updates, preserves concurrent filter changes, and cancels timer on dispose',
    (tester) async {
      final state = _buildState();
      addTearDown(state.dispose);

      await tester.pumpWidget(_wrap(state));
      await tester.pumpAndSettle();

      final searchField = find.byKey(const Key('history_search_field'));
      await tester.enterText(searchField, 'pad');
      await tester.pump(const Duration(milliseconds: 50));

      state.updateHistoryFilter(
        state.historyFilter.copyWith(atypicalOnly: true),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<TextField>(searchField).controller!.text,
        'pad',
      );

      await tester.pump(const Duration(milliseconds: 180));
      expect(state.historyFilter.search, 'pad');
      expect(state.historyFilter.atypicalOnly, isTrue);

      await tester.enterText(searchField, 'mercado');
      await tester.pump(const Duration(milliseconds: 40));
      state.updateHistoryFilter(
        state.historyFilter.copyWith(search: 'farmacia'),
      );
      await tester.pump();
      expect(
        tester.widget<TextField>(searchField).controller!.text,
        'farmacia',
      );

      await tester.pump(const Duration(milliseconds: 250));
      expect(state.historyFilter.search, 'farmacia');

      await tester.enterText(searchField, 'pao');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
      expect(state.historyFilter.search, 'farmacia');
      expect(tester.takeException(), isNull);
    },
  );
}
