import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/screens/onboarding_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/toca_bento_widgets.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _scrollIntoView(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Issue #95 — CARTEIRA DA TOCA summary card symmetry', () {
    Widget buildWalletHarness({
      required ThemeData theme,
      required VoidCallback onOpenCard,
      double textScale = 1.0,
      bool hideValues = false,
    }) {
      final dataset = demoDataset();
      final s = summary(dataset, DateTime(2026, 3, 1));
      final cards = dataset.accounts
          .where((a) => a.kind == AccountKind.creditCard)
          .toList(growable: false);
      final bankNameById = {for (final b in dataset.banks) b.id: b.name};

      return MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: TocaLeatherWalletCard(
                summaryData: s,
                hideValues: hideValues,
                cardSubtitle: 'Vencimento dia 10 · Cartão •••• 4821',
                cardAccounts: cards,
                bankNameById: bankNameById,
                onOpenCard: onOpenCard,
              ),
            ),
          ),
        ),
      );
    }

    for (final viewport in const [
      (label: 'compact 390x844', size: Size(390, 844)),
      (label: 'medium 768x900', size: Size(768, 900)),
      (label: 'bento 1280x800', size: Size(1280, 800)),
    ]) {
      testWidgets(
        'renders identical horizontal widths and >=48dp touch targets on ${viewport.label}',
        (tester) async {
          tester.view.physicalSize = viewport.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          var openCount = 0;
          await tester.pumpWidget(
            buildWalletHarness(
              theme: granaDarkTheme(),
              onOpenCard: () => openCount++,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final accountsFinder = find.byKey(
            const Key('wallet_summary_accounts_card'),
          );
          final cardBillFinder = find.byKey(
            const Key('wallet_summary_card_bill_card'),
          );
          expect(accountsFinder, findsOneWidget);
          expect(cardBillFinder, findsOneWidget);

          final accountsRect = tester.getRect(accountsFinder);
          final cardBillRect = tester.getRect(cardBillFinder);
          expect(accountsRect.width, greaterThan(0));
          expect(accountsRect.width, equals(cardBillRect.width));
          expect(accountsRect.left, equals(cardBillRect.left));
          expect(accountsRect.right, equals(cardBillRect.right));

          final manageButton = find.widgetWithText(TextButton, 'Gerenciar');
          expect(manageButton, findsOneWidget);
          final manageSize = tester.getSize(manageButton);
          expect(
            manageSize.width,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            manageSize.height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            cardBillRect.height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );

          await tester.tap(manageButton);
          await tester.pumpAndSettle();
          expect(openCount, 1);

          await tester.tap(cardBillFinder);
          await tester.pumpAndSettle();
          expect(openCount, 2);
        },
      );
    }

    testWidgets(
      'preserves exact horizontal symmetry and zero overflow at 2.0x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          buildWalletHarness(
            theme: granaLightTheme(),
            onOpenCard: () {},
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final accountsRect = tester.getRect(
          find.byKey(const Key('wallet_summary_accounts_card')),
        );
        final cardBillRect = tester.getRect(
          find.byKey(const Key('wallet_summary_card_bill_card')),
        );
        expect(accountsRect.width, equals(cardBillRect.width));
        expect(accountsRect.left, equals(cardBillRect.left));
        expect(accountsRect.right, equals(cardBillRect.right));
      },
    );
  });

  group('Issue #96 — Local-first "Só neste celular" onboarding flow', () {
    testWidgets(
      'defaults to 6-step "Só neste celular" trail skipping server, login, and 2FA',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = AppState(
            preferencesStore: InMemoryPreferencesStore(
              themeMode: ThemeMode.dark,
            ),
          );
          addTearDown(state.dispose);

          await tester.pumpWidget(
            AppScope(
              state: state,
              child: MaterialApp(
                theme: granaDarkTheme(),
                home: const OnboardingScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Step 1 of 6: "Só neste celular" selected by default with "Recomendado".
          expect(find.text('Etapa 1 de 6'), findsOneWidget);
          expect(find.bySemanticsLabel('Etapa 1 de 6'), findsOneWidget);
          expect(find.text('Só neste celular'), findsOneWidget);
          expect(find.text('Recomendado'), findsOneWidget);
          expect(
            find.text('Conectar a uma instância própria'),
            findsOneWidget,
          );

          final localOption = find.byKey(const Key('onboarding_mode_local'));
          final selfHostedOption = find.byKey(
            const Key('onboarding_mode_self_hosted'),
          );
          expect(
            tester.getSize(localOption).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            tester.getSize(selfHostedOption).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );

          // Advance directly from Step 1 to routine (Step 2 of 6), skipping server/login/2FA.
          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();

          expect(find.text('Etapa 2 de 6'), findsOneWidget);
          expect(find.text('Endereço do servidor'), findsNothing);
          expect(find.text('Entrar na instância'), findsNothing);
          expect(find.text('123 456'), findsNothing);
          expect(
            find.text(
              'Quais gastos entram na sua rotina de trabalho ou estudo?',
            ),
            findsOneWidget,
          );

          await tester.tap(find.text('Home office / trabalho no computador'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();

          // Step 3 of 6: Home routine
          expect(find.text('Etapa 3 de 6'), findsOneWidget);
          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();

          // Step 4 of 6: Transport routine
          expect(find.text('Etapa 4 de 6'), findsOneWidget);
          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();

          // Step 5 of 6: Review rules
          expect(find.text('Etapa 5 de 6'), findsOneWidget);
          expect(find.text('Revisão das regras'), findsOneWidget);
          await tester.tap(find.byKey(const Key('onboarding_apply_rules')));
          await tester.pumpAndSettle();

          // Step 6 of 6: Local-first completion with CSV/OFX guidance & migration hint.
          expect(find.text('Etapa 6 de 6'), findsOneWidget);
          expect(find.text('Começar neste celular'), findsOneWidget);
          expect(
            find.byKey(const Key('onboarding_local_import_card')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('onboarding_local_migration_notice')),
            findsOneWidget,
          );
          expect(
            find.textContaining('Configurações > Instância e bancos'),
            findsOneWidget,
          );

          // Open and dismiss the self-hosted migration guidance dialog.
          await tester.tap(
            find.byKey(const Key('onboarding_local_migration_link')),
          );
          await tester.pumpAndSettle();
          expect(
            find.text('Instância própria quando quiser'),
            findsOneWidget,
          );
          await tester.tap(find.text('Entendi'));
          await tester.pumpAndSettle();
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'dynamically updates step counter to 9 steps when "Conectar a uma instância própria" is selected',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = AppState(
            preferencesStore: InMemoryPreferencesStore(),
          );
          addTearDown(state.dispose);

          await tester.pumpWidget(
            AppScope(
              state: state,
              child: MaterialApp(
                theme: granaLightTheme(),
                home: const OnboardingScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Etapa 1 de 6'), findsOneWidget);
          expect(find.bySemanticsLabel('Etapa 1 de 6'), findsOneWidget);

          final selfHostedOption = find.byKey(
            const Key('onboarding_mode_self_hosted'),
          );
          await _scrollIntoView(tester, selfHostedOption);
          await tester.tap(selfHostedOption);
          await tester.pumpAndSettle();

          expect(find.text('Etapa 1 de 9'), findsOneWidget);
          expect(find.bySemanticsLabel('Etapa 1 de 9'), findsOneWidget);

          // Toggle back to local-first and back to self-hosted cleanly.
          final localOption = find.byKey(const Key('onboarding_mode_local'));
          await _scrollIntoView(tester, localOption);
          await tester.tap(localOption);
          await tester.pumpAndSettle();
          expect(find.text('Etapa 1 de 6'), findsOneWidget);

          await _scrollIntoView(tester, selfHostedOption);
          await tester.tap(selfHostedOption);
          await tester.pumpAndSettle();
          expect(find.text('Etapa 1 de 9'), findsOneWidget);

          // Advance through server (Step 2), login (Step 3), and 2FA (Step 4).
          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();
          expect(find.text('Etapa 2 de 9'), findsOneWidget);
          expect(find.text('Endereço do servidor'), findsOneWidget);
          expect(find.text('https://demo.granapaca.local'), findsOneWidget);

          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();
          expect(find.text('Etapa 3 de 9'), findsOneWidget);
          expect(find.text('Entrar na instância'), findsOneWidget);
          expect(find.text('bia@demo.local'), findsOneWidget);

          await tester.tap(find.byKey(const Key('onboarding_continue_button')));
          await tester.pumpAndSettle();
          expect(find.text('Etapa 4 de 9'), findsOneWidget);
          expect(find.text('123 456'), findsOneWidget);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'renders Welcome mode selector at 2.0x text scale without overflow and keeps self-hosted migration accessible in SettingsScreen',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(themeMode: ThemeMode.dark),
        );
        addTearDown(state.dispose);
        await state.startLocalDeviceMode();

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaDarkTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child!,
              ),
              home: const OnboardingScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Etapa 1 de 6'), findsOneWidget);

        // Verify SettingsScreen keeps self-hosted server migration accessible in local mode.
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaDarkTheme(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final migrateTile = find.byKey(const Key('settings_server_config'));
        await _scrollIntoView(tester, migrateTile);
        expect(find.text('Migrar para servidor próprio'), findsOneWidget);
        expect(
          find.text(
            'Opcional: conecte depois para sincronização automática via Open Finance',
          ),
          findsOneWidget,
        );
      },
    );
  });
}
