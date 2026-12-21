import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/main.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _loadBundledFonts() async {
  final outfit = FontLoader('Outfit');
  for (final file in [
    'assets/fonts/Outfit-Medium.ttf',
    'assets/fonts/Outfit-SemiBold.ttf',
    'assets/fonts/Outfit-Bold.ttf',
    'assets/fonts/Outfit-ExtraBold.ttf',
  ]) {
    final bytes = await File(file).readAsBytes();
    outfit.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await outfit.load();

  final nunito = FontLoader('Nunito Sans');
  for (final file in [
    'assets/fonts/NunitoSans-Regular.ttf',
    'assets/fonts/NunitoSans-Medium.ttf',
    'assets/fonts/NunitoSans-SemiBold.ttf',
    'assets/fonts/NunitoSans-Bold.ttf',
  ]) {
    final bytes = await File(file).readAsBytes();
    nunito.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await nunito.load();
}

Future<void> _tapDockTab(WidgetTester tester, String label) async {
  final dest = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  await tester.tap(dest);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadBundledFonts);

  testWidgets(
    'hides floating Pacoca orb on Ajustes tab while keeping it on other content tabs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = InMemoryPreferencesStore(floatingPacocaEnabled: true);
      await tester.pumpWidget(GranaPaCaApp(preferencesStore: store));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('floating_pacoca_button')), findsOneWidget);

      await _tapDockTab(tester, 'Extrato');
      expect(find.byKey(const Key('floating_pacoca_button')), findsOneWidget);

      await _tapDockTab(tester, 'Gastos');
      expect(find.byKey(const Key('floating_pacoca_button')), findsOneWidget);

      await _tapDockTab(tester, 'Ajustes');
      expect(find.byKey(const Key('floating_pacoca_button')), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);

      await _tapDockTab(tester, 'Início');
      expect(find.byKey(const Key('floating_pacoca_button')), findsOneWidget);
    },
  );

  testWidgets(
    'gives SettingsScreen bottom padding at least 96px above floating dock',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      addTearDown(tester.view.reset);

      final store = InMemoryPreferencesStore(floatingPacocaEnabled: true);
      await tester.pumpWidget(GranaPaCaApp(preferencesStore: store));
      await tester.pumpAndSettle();

      await _tapDockTab(tester, 'Ajustes');

      final listView = tester.widget<ListView>(
        find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(ListView),
            )
            .first,
      );
      final resolved = listView.padding?.resolve(TextDirection.ltr);
      expect(resolved, isNotNull);
      expect(resolved!.bottom, greaterThanOrEqualTo(96.0));
      expect(resolved.bottom, closeTo(96.0, 0.1));
    },
  );

  testWidgets(
    'adds unconsumed bottom safe area inset on top of 96px breathing room',
    (tester) async {
      final state = AppState(preferencesStore: InMemoryPreferencesStore());
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(bottom: 34),
              ),
              child: Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listView = tester.widget<ListView>(
        find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(ListView),
            )
            .first,
      );
      final resolved = listView.padding?.resolve(TextDirection.ltr);
      expect(resolved, isNotNull);
      expect(resolved!.bottom, closeTo(130.0, 0.1));
    },
  );

  testWidgets(
    'keeps Ajustes free of floating Pacoca overlap and overflow at 2.0x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final store = InMemoryPreferencesStore(
        floatingPacocaEnabled: true,
        themeMode: ThemeMode.dark,
      );
      await tester.pumpWidget(GranaPaCaApp(preferencesStore: store));
      await tester.pumpAndSettle();

      await _tapDockTab(tester, 'Ajustes');

      AppScope.of(tester.element(find.byType(SettingsScreen)))
          .setTextScaleFactor(2.0);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('floating_pacoca_button')), findsNothing);
      final listView = tester.widget<ListView>(
        find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(ListView),
            )
            .first,
      );
      final resolved = listView.padding?.resolve(TextDirection.ltr);
      expect(resolved!.bottom, greaterThanOrEqualTo(96.0));
      expect(tester.takeException(), isNull);
    },
  );
}
