import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/toca_bento_widgets.dart';
import 'package:material_ui/material_ui.dart';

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
}
