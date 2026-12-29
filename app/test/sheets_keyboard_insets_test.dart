import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/screens/transaction_detail_sheet.dart';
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
    'CashEntrySheet keeps save action visible above keyboard inset without overflow',
    (tester) async {
      const viewport = Size(390, 844);
      const keyboardHeight = 320.0;
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboardHeight);
      addTearDown(tester.view.reset);

      final state = _createState();
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    key: const Key('open_cash_sheet'),
                    onPressed: () => showCashEntrySheet(context),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_cash_sheet')));
      await tester.pumpAndSettle();

      final saveButton = find.byKey(const Key('cash_save_button'));
      await tester.scrollUntilVisible(
        saveButton,
        250,
        scrollable: find.descendant(
          of: find.byType(CashEntrySheet),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final buttonRect = tester.getRect(saveButton);
      expect(buttonRect.bottom, lessThanOrEqualTo(viewport.height - keyboardHeight));
      expect(buttonRect.top, greaterThanOrEqualTo(0));
    },
  );

  testWidgets(
    'TransactionDetailSheet keeps save action visible above keyboard inset without overflow',
    (tester) async {
      const viewport = Size(390, 844);
      const keyboardHeight = 320.0;
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboardHeight);
      addTearDown(tester.view.reset);

      final state = _createState();
      addTearDown(state.dispose);
      final txId = state.effectiveTransactions.first.id;

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    key: const Key('open_detail_sheet'),
                    onPressed: () => showTransactionDetailSheet(context, txId),
                    child: const Text('Abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_detail_sheet')));
      await tester.pumpAndSettle();

      final saveButton = find.byKey(const Key('save_correction_button'));
      await tester.scrollUntilVisible(
        saveButton,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final buttonRect = tester.getRect(saveButton);
      expect(buttonRect.bottom, lessThanOrEqualTo(viewport.height - keyboardHeight));
      expect(buttonRect.top, greaterThanOrEqualTo(0));
    },
  );
}
