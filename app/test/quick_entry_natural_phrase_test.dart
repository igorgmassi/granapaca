import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/natural_entry_parser.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/main.dart';
import 'package:granapaca/screens/app_shell.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/theme/grana_widgets.dart';

Future<void> _scrollSheetTo(WidgetTester tester, Finder target) async {
  final sheetScrollable = find
      .descendant(
        of: find.byType(CashEntrySheet),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(
    target,
    220,
    scrollable: sheetScrollable,
  );
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

void main() {
  group('Offline deterministic natural phrase parser', () {
    test('parses canonical pt-BR expense, installment, and income phrases in exact cents', () {
      final p1 = parseNaturalEntryPhrase('42,50 mercado débito');
      expect(p1.amountCents, 4250);
      expect(p1.kind, TxKind.expense);
      expect(p1.merchant, 'Mercado');
      expect(p1.description, 'Mercado');
      expect(p1.paymentMethod, PaymentMethod.debit);
      expect(p1.category, SpendingCategory.food);
      expect(p1.essentiality, Essentiality.essential);
      expect(p1.tags, isEmpty);

      final p2 = parseNaturalEntryPhrase('38 uber crédito 2x');
      expect(p2.amountCents, 3800);
      expect(p2.kind, TxKind.expense);
      expect(p2.merchant, 'Uber');
      expect(p2.description, 'Uber 2x');
      expect(p2.installmentCount, 2);
      expect(p2.paymentMethod, PaymentMethod.credit);
      expect(p2.category, SpendingCategory.transport);
      expect(p2.essentiality, Essentiality.important);
      expect(p2.tags, contains('2x'));

      final p3 = parseNaturalEntryPhrase('1200 aluguel pix');
      expect(p3.amountCents, 120000);
      expect(p3.kind, TxKind.expense);
      expect(p3.description, 'Aluguel');
      expect(p3.paymentMethod, PaymentMethod.pix);
      expect(p3.category, SpendingCategory.housing);
      expect(p3.essentiality, Essentiality.essential);

      final p4 = parseNaturalEntryPhrase('150 freela +');
      expect(p4.amountCents, 15000);
      expect(p4.kind, TxKind.income);
      expect(p4.description, 'Freela');
      expect(p4.category, isNull);
      expect(p4.essentiality, isNull);
    });

    test('handles R\$, thousands separators, income keywords, 99 merchant, and hashtags', () {
      final thousands = parseNaturalEntryPhrase(
        r'R$ 1.250,90 supermercado bom preço no débito #mes',
      );
      expect(thousands.amountCents, 125090);
      expect(thousands.kind, TxKind.expense);
      expect(thousands.description, 'Supermercado Bom Preço');
      expect(thousands.paymentMethod, PaymentMethod.debit);
      expect(thousands.category, SpendingCategory.food);
      expect(thousands.essentiality, Essentiality.essential);
      expect(thousands.tags, ['mes']);

      final salary = parseNaturalEntryPhrase('6.200,00 salário pix');
      expect(salary.amountCents, 620000);
      expect(salary.kind, TxKind.income);
      expect(salary.description, 'Salário');
      expect(salary.paymentMethod, PaymentMethod.pix);
      expect(salary.category, isNull);

      final rideshare99 = parseNaturalEntryPhrase('24,90 99 pix');
      expect(rideshare99.amountCents, 2490);
      expect(rideshare99.description, '99');
      expect(rideshare99.paymentMethod, PaymentMethod.pix);
      expect(rideshare99.category, SpendingCategory.transport);
    });

    test('leverages user/profile rules and historical transactions when matching merchants', () {
      final customRules = const [
        UserRule(
          id: 'r-1',
          merchantKey: 'bazar horizonte',
          name: 'Bazar Horizonte',
          explanation: 'Regra personalizada',
          category: SpendingCategory.education,
          essentiality: Essentiality.essential,
          layer: RuleLayer.user,
        ),
      ];
      final history = [
        Transaction(
          id: 1,
          accountId: 'aurora-cc',
          date: DateTime(2026, 3, 20),
          description: ' Empório Serra Azul ',
          amountCents: -5400,
          kind: TxKind.expense,
          category: SpendingCategory.leisure,
          essentiality: Essentiality.flexible,
        ),
      ];

      final fromRule = parseNaturalEntryPhrase(
        '65,40 bazar horizonte boleto',
        rules: customRules,
        recentTransactions: history,
      );
      expect(fromRule.amountCents, 6540);
      expect(fromRule.paymentMethod, PaymentMethod.boleto);
      expect(fromRule.category, SpendingCategory.education);
      expect(fromRule.essentiality, Essentiality.essential);

      final fromHistory = parseNaturalEntryPhrase(
        '89,00 empório serra azul pix',
        rules: customRules,
        recentTransactions: history,
      );
      expect(fromHistory.amountCents, 8900);
      expect(fromHistory.category, SpendingCategory.leisure);
      expect(fromHistory.essentiality, Essentiality.flexible);
    });

    test('suggestAccountForPaymentMethod picks compatible card, checking, and cash accounts', () {
      const accounts = [
        Account(
          id: 'cash-1',
          bankId: 'wallet',
          name: 'Carteira',
          kind: AccountKind.cash,
        ),
        Account(
          id: 'cc-1',
          bankId: 'aurora',
          name: 'Conta corrente',
          kind: AccountKind.checking,
        ),
        Account(
          id: 'card-1',
          bankId: 'aurora',
          name: 'Cartão Aurora',
          kind: AccountKind.creditCard,
        ),
      ];

      expect(
        suggestAccountForPaymentMethod(accounts, PaymentMethod.credit),
        'card-1',
      );
      expect(
        suggestAccountForPaymentMethod(accounts, PaymentMethod.pix),
        'cc-1',
      );
      expect(
        suggestAccountForPaymentMethod(accounts, PaymentMethod.debit),
        'cc-1',
      );
      expect(
        suggestAccountForPaymentMethod(accounts, PaymentMethod.cash),
        'cash-1',
      );
    });
  });

  group('Ultra-fast <= 3 taps entry, live natural phrase preview & Privacy Mode', () {
    testWidgets('completes a full launch in 3 taps from Home using 1-tap recent suggestion', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = AppState(
        dataset: demoDataset(),
        preferencesStore: InMemoryPreferencesStore(),
      );
      addTearDown(state.dispose);
      final initialCount = state.originalDataset.transactions.length;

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

      // Tap 1: Direct "Lançar" shortcut on HomeScreen
      final launchBtn = find.byKey(const Key('home_quick_launch_button'));
      final homeVerticalScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        launchBtn,
        200,
        scrollable: homeVerticalScroll,
      );
      await tester.tap(launchBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cash_recent_suggestions')), findsOneWidget);

      // Tap 2: 1-tap recent suggestion chip
      await tester.tap(find.byKey(const Key('cash_recent_suggestion_0')));
      await tester.pumpAndSettle();

      // Tap 3: Save button
      final saveBtn = find.byKey(const Key('cash_save_button'));
      await _scrollSheetTo(tester, saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(state.originalDataset.transactions.length, initialCount + 1);
      final newest = state.originalDataset.transactions.first;
      expect(newest.isCashEntry, isTrue);
      expect(newest.amountCents, lessThan(0));
    });

    testWidgets(
      'synchronizes natural phrase preview with compatible local accounts and manual edits',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(storage: InMemoryCacheStorage()),
        );
        addTearDown(state.dispose);

        await state.startLocalDeviceMode(
          initialBankName: 'Banco Aurora',
          initialAccountName: 'Conta Principal',
          openingBalanceCents: 100000,
        );
        final cardAcct = await state.addLocalBankAccount(
          bankName: 'Banco Aurora',
          accountName: 'Cartão Flame',
          kind: AccountKind.creditCard,
          lastFourDigits: '4411',
        );

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaDarkTheme(),
              home: const Scaffold(body: CashEntrySheet()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter installment credit phrase -> auto-selects credit card + preview
        await tester.enterText(
          find.byKey(const Key('cash_natural_phrase_field')),
          '38 uber crédito 2x',
        );
        await tester.pumpAndSettle();

        final preview = find.byKey(const Key('cash_natural_phrase_preview'));
        expect(preview, findsOneWidget);
        expect(
          find.descendant(of: preview, matching: find.text('Uber 2x')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: preview,
            matching: find.textContaining('Cartão Flame'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: preview, matching: find.text('#2x')),
          findsOneWidget,
        );

        // Manually edit amount and essentiality before saving -> preview updates live
        await tester.enterText(
          find.byKey(const Key('cash_amount_field')),
          '41,90',
        );
        await tester.pumpAndSettle();
        final essBtn = find.byKey(const Key('cash_ess_essential'));
        await _scrollSheetTo(tester, essBtn);
        await tester.tap(essBtn);
        await tester.pumpAndSettle();

        final saveBtn = find.byKey(const Key('cash_save_button'));
        await _scrollSheetTo(tester, saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(state.originalDataset.transactions.length, 1);
        final saved = state.originalDataset.transactions.single;
        expect(saved.description, 'Uber 2x');
        expect(saved.amountCents, -4190);
        expect(saved.accountId, cardAcct.id);
        expect(saved.paymentMethod, PaymentMethod.credit);
        expect(saved.category, SpendingCategory.transport);
        expect(saved.essentiality, Essentiality.essential);
        expect(saved.tags, contains('2x'));
      },
    );

    testWidgets(
      'masks all monetary amounts with R\$ ••• and announces "valor oculto" in Privacy Mode',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          tester.view.physicalSize = const Size(430, 932);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final state = AppState(
            dataset: demoDataset(),
            preferencesStore: InMemoryPreferencesStore(),
          );
          addTearDown(state.dispose);

          await tester.pumpWidget(
            AppScope(
              state: state,
              child: MaterialApp(
                theme: granaDarkTheme(),
                home: const AppShell(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 1-tap toggle privacy mode on top AppBar
          await tester.tap(find.byKey(const Key('toggle_hide_values')));
          await tester.pumpAndSettle();
          expect(state.hideValues, isTrue);

          // Open quick entry sheet
          final launchBtn = find.byKey(const Key('home_quick_launch_button'));
          final homeVerticalScroll = find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first;
          await tester.scrollUntilVisible(
            launchBtn,
            200,
            scrollable: homeVerticalScroll,
          );
          await tester.tap(launchBtn);
          await tester.pumpAndSettle();

          // Tap example chip -> populates phrase & opens synchronized preview
          await tester.tap(find.byKey(const Key('cash_phrase_example_0')));
          await tester.pumpAndSettle();

          final preview = find.byKey(const Key('cash_natural_phrase_preview'));
          expect(preview, findsOneWidget);
          expect(
            find.descendant(of: preview, matching: find.text(r'R$ •••')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: preview, matching: find.textContaining('24,50')),
            findsNothing,
          );

          // Recent suggestion chips and example chips also mask values & expose accessible semantics
          final recentBox = find.byKey(const Key('cash_recent_suggestions'));
          expect(
            find.descendant(of: recentBox, matching: find.text(r'R$ •••')),
            findsWidgets,
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('cash_recent_suggestion_0')))
                .label,
            contains('valor oculto'),
          );
          expect(
            tester
                .getSemantics(find.byKey(const Key('cash_phrase_example_0')))
                .label,
            contains('valor oculto'),
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('Explicit typography & Floating Paçoca Extrato anchoring', () {
    testWidgets(
      'DemoBanner, OfflineBanner, NavigationRail, and EssentialityBadge set explicit fontFamily with zero Unicode tofu',
      (tester) async {
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(const GranaPaCaApp());
        await tester.pumpAndSettle();

        // 1. DemoBanner texts carry explicit Nunito Sans fontFamily
        final demoText = tester.widget<Text>(
          find.text('Modo demonstração: todos os dados são fictícios.'),
        );
        expect(demoText.style?.fontFamily, granaUiFontFamily);

        final firstAccessText = tester.widget<Text>(
          find.text('Primeiro acesso'),
        );
        expect(firstAccessText.style?.fontFamily, granaUiFontFamily);

        // 2. Desktop NavigationRail carries explicit Nunito Sans styles
        final railFinder = find.byType(NavigationRail);
        expect(railFinder, findsOneWidget);
        final rail = tester.widget<NavigationRail>(railFinder);
        expect(rail.selectedLabelTextStyle?.fontFamily, granaUiFontFamily);
        expect(rail.unselectedLabelTextStyle?.fontFamily, granaUiFontFamily);
        for (final dest in rail.destinations) {
          final labelWidget = dest.label as Text;
          expect(labelWidget.style?.fontFamily, granaUiFontFamily);
        }

        // 3. OfflineBanner & EssentialityBadge render explicit fontFamily and vector dots
        await tester.pumpWidget(
          MaterialApp(
            theme: granaLightTheme(),
            home: Scaffold(
              body: Column(
                children: [
                  OfflineBanner(
                    lastSyncedAt: DateTime(2026, 3, 28, 8, 15),
                    onRetry: () {},
                  ),
                  const EssentialityBadge(
                    essentiality: Essentiality.essential,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final reconnectText = tester.widget<Text>(find.text('Reconectar'));
        expect(reconnectText.style?.fontFamily, granaUiFontFamily);

        final essLabel = tester.widget<Text>(find.text('Essencial'));
        expect(essLabel.style?.fontFamily, granaUiFontFamily);
        expect(find.textContaining('●'), findsNothing);
        expect(find.textContaining('○'), findsNothing);
      },
    );

    testWidgets(
      'Floating Paçoca anchors left on Extrato so right-aligned amounts remain uncovered, unless manually pinned',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(const GranaPaCaApp());
        await tester.pumpAndSettle();

        final orbFinder = find.byKey(const Key('floating_pacoca_button'));
        expect(orbFinder, findsOneWidget);

        // On Home (tab 0), orb defaults to right edge (dx > 300)
        expect(tester.getTopLeft(orbFinder).dx, greaterThan(300));

        // Switch to Extrato (tab 1) -> orb moves automatically to left edge (dx < 40),
        // keeping right-aligned transaction amounts completely uncovered!
        final navBar = find.byType(NavigationBar);
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Extrato')),
        );
        await tester.pumpAndSettle();

        final orbRectOnExtrato = tester.getRect(orbFinder);
        expect(orbRectOnExtrato.left, lessThan(40));
        expect(orbRectOnExtrato.right, lessThan(100));

        // Every visible TransactionRow MoneyText sits strictly to the right of the orb
        final rowMoneyFinders = find.descendant(
          of: find.byType(TransactionRow),
          matching: find.byType(MoneyText),
        );
        expect(rowMoneyFinders, findsWidgets);
        for (final element in rowMoneyFinders.evaluate()) {
          final moneyRect = tester.getRect(find.byWidget(element.widget));
          expect(moneyRect.left, greaterThan(orbRectOnExtrato.right));
        }

        // Switching back to Início returns orb to right edge automatically
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Início')),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(orbFinder).dx, greaterThan(300));
      },
    );
  });
}
