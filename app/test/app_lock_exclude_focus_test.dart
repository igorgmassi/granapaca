import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/main.dart';
import 'package:granapaca/screens/app_lock_screen.dart';
import 'package:granapaca/screens/app_shell.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/screens/home_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/security/app_lock.dart';
import 'package:granapaca/state/preferences_store.dart';

void main() {
  testWidgets(
    'ExcludeFocus blocks Tab traversal and shortcuts to hidden app tree while AppLockScreen is active',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = InMemoryPreferencesStore();
      final lock = AppLockController();
      lock.attachPreferencesStore(store);
      await lock.configurePin('123456');
      lock.lockNow();

      await tester.pumpWidget(
        GranaPaCaApp(preferencesStore: store, appLock: lock),
      );
      await tester.pumpAndSettle();

      expect(lock.isLocked, isTrue);
      expect(find.byType(AppLockScreen), findsOneWidget);

      final excludeFocus = tester.widget<ExcludeFocus>(
        find.ancestor(
          of: find.byType(AppShell, skipOffstage: false),
          matching: find.byType(ExcludeFocus, skipOffstage: false),
        ).first,
      );
      expect(excludeFocus.excluding, isTrue);

      final lockContext = tester.element(find.byType(AppLockScreen));
      final shellContext = tester.element(
        find.byType(AppShell, skipOffstage: false),
      );

      for (var i = 0; i < 16; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();

        final primary = FocusManager.instance.primaryFocus;
        final focusedCtx = primary?.context;
        if (focusedCtx != null) {
          var insideLock = false;
          var insideShell = false;
          focusedCtx.visitAncestorElements((ancestor) {
            if (ancestor == lockContext) insideLock = true;
            if (ancestor == shellContext) insideShell = true;
            return true;
          });
          expect(
            insideShell,
            isFalse,
            reason: 'Tab step $i moved focus into hidden AppShell',
          );
          expect(
            insideLock,
            isTrue,
            reason: 'Tab step $i moved focus outside AppLockScreen',
          );
        }
      }

      expect(FocusManager.instance.primaryFocus, isNotNull);

      final hiddenButtonFocus = FocusManager.instance.rootScope.descendants
          .where((node) {
            final ctx = node.context;
            if (ctx == null) return false;
            var insideShell = false;
            ctx.visitAncestorElements((ancestor) {
              if (ancestor == shellContext) insideShell = true;
              return true;
            });
            return insideShell;
          })
          .toList();
      for (final node in hiddenButtonFocus) {
        expect(node.canRequestFocus, isFalse);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(CashEntrySheet), findsNothing);
      expect(find.byType(HomeScreen), findsNothing);

      for (final digit in ['1', '2', '3', '4', '5', '6']) {
        await tester.tap(find.byKey(Key('pin_key_$digit')));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(lock.isLocked, isFalse);
      expect(find.byType(AppLockScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);

      final unlockedExcludeFocus = tester.widget<ExcludeFocus>(
        find.ancestor(
          of: find.byType(AppShell),
          matching: find.byType(ExcludeFocus, skipOffstage: false),
        ).first,
      );
      expect(unlockedExcludeFocus.excluding, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
    },
  );
}
