import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/finance/cards_transfers_engine.dart';
import 'package:granapaca/finance/irpf_nfce_engine.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/planning_pacoca_engine.dart';
import 'package:granapaca/finance/planning_queries.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/assistant_screen.dart';
import 'package:granapaca/screens/bank_detail_screen.dart';
import 'package:granapaca/screens/connections_screen.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/screens/review_queue_screen.dart';
import 'package:granapaca/screens/rules_screen.dart';
import 'package:granapaca/screens/spending_planning_tab.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';

class _StubTransport implements HttpTransport {
  _StubTransport(this.handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest req)
  handler;

  @override
  bool get isSupported => true;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      handler(request);
}

AuthTokens _testTokens() => AuthTokens(
  accessToken: 'tok-ord0005',
  refreshToken: 'ref-ord0005',
  expiresAt: DateTime(2026, 6, 1),
  sessionId: 'sess-ord0005',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'bia@toca.local',
    displayName: 'Bia',
  ),
);

AppState _makeLocalState({Dataset? dataset}) => AppState(
  dataset: dataset,
  preferencesStore: InMemoryPreferencesStore(),
  encryptedCache: EncryptedCacheStore(
    storage: InMemoryCacheStorage(),
    keyStorage: InMemoryCacheStorage(),
  ),
  initialMode: AppMode.localDevice,
);

List<EffectiveTransaction> _resolveAll(
  Dataset dataset, {
  List<UserRule> rules = const [],
  List<TxAdjustment> adjustments = const [],
}) {
  final accountsById = {for (final a in dataset.accounts) a.id: a};
  return resolveEffectiveTransactions(
    originals: dataset.transactions,
    rules: rules,
    adjustments: adjustments,
    accountsById: accountsById,
  );
}

Finder _verticalScrollable() => find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

void main() {
  group('Block 1: Credit Cards, 6/12m Projections & Bill Reconciliation', () {
    test(
      'projects 6 and 12 months without double-counting recorded bills, deduplicating +-2c installments, and reconciling billPayment',
      () {
        final dataset = Dataset(
          banks: const [Bank('b1', 'Banco Aurora')],
          accounts: const [
            Account(
              id: 'cc1',
              bankId: 'b1',
              name: 'Cartão Aurora',
              kind: AccountKind.creditCard,
              closingDay: 25,
              dueDay: 5,
            ),
            Account(
              id: 'chk1',
              bankId: 'b1',
              name: 'Conta Aurora',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 1,
              accountId: 'chk1',
              date: DateTime(2026, 3, 5),
              description: 'Salário Março',
              amountCents: 1000000, // R$ 10.000,00
              kind: TxKind.income,
            ),
            // Installment 1/6 (R$ 500,02 residual) in Feb and 2/6 (R$ 500,00) in Mar
            Transaction(
              id: 2,
              accountId: 'cc1',
              date: DateTime(2026, 2, 10),
              description: 'Notebook Loja Byte',
              amountCents: -50002,
              kind: TxKind.expense,
              installment: 1,
              installmentCount: 6,
            ),
            Transaction(
              id: 3,
              accountId: 'cc1',
              date: DateTime(2026, 3, 10),
              description: 'Notebook Loja Byte',
              amountCents: -50000,
              kind: TxKind.expense,
              installment: 2,
              installmentCount: 6,
            ),
            // Paired bill payment between checking and card (must NOT inflate spending)
            Transaction(
              id: 4,
              accountId: 'chk1',
              date: DateTime(2026, 3, 5),
              description: 'Pagamento Fatura Cartão',
              amountCents: -50002,
              kind: TxKind.billPayment,
            ),
            Transaction(
              id: 5,
              accountId: 'cc1',
              date: DateTime(2026, 3, 5),
              description: 'Pagamento recebido',
              amountCents: 50002,
              kind: TxKind.billPayment,
            ),
          ],
          today: DateTime(2026, 3, 27), // 2 days after closingDay=25 -> best window!
        );

        final eff = _resolveAll(dataset);
        final proj6 = projectCreditCards(
          dataset: dataset,
          effectiveTransactions: eff,
          baseMonth: DateTime(2026, 3, 1),
          months: 6,
        );
        final proj12 = projectCreditCards(
          dataset: dataset,
          effectiveTransactions: eff,
          baseMonth: DateTime(2026, 3, 1),
          months: 12,
        );

        expect(proj6.timeline, hasLength(6));
        expect(proj12.timeline, hasLength(12));
        expect(proj6.cards.single.bestPurchaseDay, 26);
        expect(proj6.cards.single.isBestPurchaseWindow, isTrue);

        // Residual +-2 cents deduplicated into a single active plan!
        expect(proj6.activeInstallments, hasLength(1));
        final plan = proj6.activeInstallments.single;
        // March already has a recorded bill (50000), so remaining unrecorded future installments are Apr, May, Jun, Jul (4x 50000 = 200000)
        expect(plan.remainingInstallments, 4);
        expect(plan.remainingTotalCents, 200000);

        // March uses recordedBillCents=50000 and futureInstallmentsCents=0 (no double counting!)
        expect(proj6.timeline[0].month, '2026-03');
        expect(proj6.timeline[0].recordedBillCents, 50000);
        expect(proj6.timeline[0].futureInstallmentsCents, 0);
        expect(proj6.timeline[0].projectedTotalCents, 50000);
        expect(proj6.timeline[0].commitmentStatus, 'healthy'); // 5% <= 30%

        // April uses futureInstallmentsCents=50000
        expect(proj6.timeline[1].month, '2026-04');
        expect(proj6.timeline[1].recordedBillCents, 0);
        expect(proj6.timeline[1].futureInstallmentsCents, 50000);
        expect(proj6.timeline[1].projectedTotalCents, 50000);

        // August (after 6/6 in July) drops to 0
        expect(proj6.timeline[5].month, '2026-08');
        expect(proj6.timeline[5].projectedTotalCents, 0);

        // Bill payment reconciliation paired and excluded
        expect(proj6.reconciliation.pairedPaymentsCount, 1);
        expect(proj6.reconciliation.excludedCardPaymentsCents, 50002);
      },
    );
  });

  group('Block 2: 9 Brazilian Bank Presets & Internal Transfers', () {
    test('parses all 9 BR bank CSV presets and OFX bank/card detection', () {
      expect(brBankPresets, hasLength(9));
      for (final preset in brBankPresets) {
        final parsed = parseBrBankStatement(
          preset.sampleCsv,
          accountId: 'acc-${preset.bankCode}',
          targetAccountKind: preset.defaultAccountKind,
        );
        expect(
          parsed.transactions,
          isNotEmpty,
          reason: 'Preset ${preset.institutionName} (${preset.bankCode}) failed',
        );
      }

      // OFX credit card detection for Itaú (341)
      const ofxCard = '''
OFXHEADER:100
<OFX>
  <CREDITCARDMSGSRSV1>
    <CCSTMTTRNRS>
      <CCSTMTRS>
        <BANKID>0341
        <ORG>ITAU UNIBANCO
        <BANKTRANLIST>
          <STMTTRN>
            <DTPOSTED>20260319000000
            <TRNAMT>-129.90
            <FITID>ITAU-CC-01
            <MEMO>PADARIA CENTRAL
          </STMTTRN>
        </BANKTRANLIST>
      </CCSTMTRS>
    </CCSTMTTRNRS>
  </CREDITCARDMSGSRSV1>
</OFX>''';
      final ofxParsed = parseBrBankStatement(ofxCard, accountId: 'cc-itau');
      expect(ofxParsed.detectedPreset?.bankCode, '341');
      expect(ofxParsed.detectedAccountKind, AccountKind.creditCard);
      expect(ofxParsed.transactions.single.amountCents, -12990);
    });

    test(
      'detects +-3d cross-account internal transfer candidates and neutralizes income/spending when linked',
      () {
        final ds = Dataset(
          banks: const [
            Bank('b1', 'Nubank'),
            Bank('b2', 'Itaú'),
          ],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta Nu',
              kind: AccountKind.checking,
            ),
            Account(
              id: 'a2',
              bankId: 'b2',
              name: 'Conta Itaú',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 10,
              accountId: 'a1',
              date: DateTime(2026, 3, 12),
              description: 'Pix enviado',
              amountCents: -150000,
              kind: TxKind.expense,
            ),
            Transaction(
              id: 11,
              accountId: 'a2',
              date: DateTime(2026, 3, 14), // 2 days apart (<= 3 days)
              description: 'Pix recebido',
              amountCents: 150000,
              kind: TxKind.income,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );

        final state = _makeLocalState(dataset: ds);
        addTearDown(state.dispose);

        final before = state.internalTransfersOverview;
        expect(before.candidates, hasLength(1));
        expect(before.candidates.single.daysApart, 2);

        // Link candidate -> both legs become TxKind.ownTransfer (0 income, 0 spending!)
        state.linkTransferCandidate(before.candidates.single);
        final after = state.internalTransfersOverview;
        expect(after.linkedCount, 1);
        expect(after.neutralizedOutflowCents, 150000);
        expect(after.neutralizedInflowCents, 150000);

        final marchSummary = summary(
          state.effectiveDataset,
          DateTime(2026, 3, 1),
        );
        expect(marchSummary.spentCents, 0);
        expect(marchSummary.receivedCents, 0);

        // Unlink restores original expense & income
        state.unlinkTransferPair(after.linkedPairs.single.linkId);
        final restoredSummary = summary(
          state.effectiveDataset,
          DateTime(2026, 3, 1),
        );
        expect(restoredSummary.spentCents, 150000);
        expect(restoredSummary.receivedCents, 150000);
      },
    );
  });

  group('Block 3: Subscriptions Radar, Guided Emergency Reserve & Goal Horizons', () {
    test(
      'flags silent subscription price increases (>= 100c and >= 3%) and respects ignored preference',
      () {
        final txs = [
          Transaction(
            id: 1,
            accountId: 'a1',
            date: DateTime(2026, 1, 15),
            description: 'Streaming CinePlus',
            amountCents: -3990,
            kind: TxKind.expense,
            category: SpendingCategory.services,
          ),
          Transaction(
            id: 2,
            accountId: 'a1',
            date: DateTime(2026, 2, 15),
            description: 'Streaming CinePlus',
            amountCents: -3990,
            kind: TxKind.expense,
            category: SpendingCategory.services,
          ),
          Transaction(
            id: 3,
            accountId: 'a1',
            date: DateTime(2026, 3, 15),
            description: 'Streaming CinePlus',
            amountCents: -4590, // +600 cents (+15.03%) -> silent hike!
            kind: TxKind.expense,
            category: SpendingCategory.services,
          ),
        ];

        final radar = buildSubscriptionsRadar(
          transactions: txs,
          month: DateTime(2026, 3, 1),
          today: DateTime(2026, 3, 20),
        );
        expect(radar.activeCount, 1);
        expect(radar.priceIncreases, hasLength(1));
        expect(radar.priceIncreases.single.increaseCents, 600);
        expect(radar.priceIncreases.single.annualImpactCents, 7200);
        expect(radar.dueCalendar, hasLength(1));

        final silenced = buildSubscriptionsRadar(
          transactions: txs,
          month: DateTime(2026, 3, 1),
          today: DateTime(2026, 3, 20),
          preferences: const {
            'streaming cineplus': SubscriptionPreference(
              merchantNormalized: 'streaming cineplus',
              status: 'ignored',
            ),
          },
        );
        expect(silenced.activeCount, 0);
        expect(silenced.ignoredMerchants, contains('streaming cineplus'));
      },
    );

    test(
      'computes 3/6/12m Emergency Reserve strictly on Essentiality.essential and classifies goal horizons',
      () {
        final ds = Dataset(
          banks: const [Bank('b1', 'Banco Aurora')],
          accounts: const [
            Account(
              id: 'chk1',
              bankId: 'b1',
              name: 'Conta Corrente',
              kind: AccountKind.checking,
            ),
            Account(
              id: 'sav1',
              bankId: 'b1',
              name: 'Poupança Reserva',
              kind: AccountKind.savings,
              openingBalanceCents: 400000, // R$ 4.000,00
            ),
          ],
          transactions: [
            Transaction(
              id: 1,
              accountId: 'chk1',
              date: DateTime(2026, 3, 5),
              description: 'Aluguel',
              amountCents: -200000, // R$ 2.000,00 Essential
              kind: TxKind.expense,
              category: SpendingCategory.housing,
              essentiality: Essentiality.essential,
            ),
            Transaction(
              id: 2,
              accountId: 'chk1',
              date: DateTime(2026, 3, 12),
              description: 'Show Fim de Semana',
              amountCents: -150000, // R$ 1.500,00 Flexible (MUST NOT enter reserve baseline!)
              kind: TxKind.expense,
              category: SpendingCategory.leisure,
              essentiality: Essentiality.flexible,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );

        final goals = [
          Goal(
            id: 'g-short',
            name: 'IPVA Anual',
            targetCents: 240000,
            currentCents: 60000,
            targetDate: DateTime(2026, 9, 1), // 6 months -> shortTerm
          ),
          Goal(
            id: 'g-med',
            name: 'Reserva de emergência',
            targetCents: 1200000,
            currentCents: 200000,
            targetDate: DateTime(2028, 3, 1), // 24 months -> mediumTerm
          ),
          Goal(
            id: 'g-long',
            name: 'Entrada Imóvel',
            targetCents: 6000000,
            currentCents: 500000,
            targetDate: DateTime(2031, 3, 1), // 60 months -> longTerm
          ),
        ];

        final eff = _resolveAll(ds);
        final reserve6 = buildEmergencyReserveReport(
          dataset: ds,
          effectiveTransactions: eff,
          goals: goals,
          selectedTargetMonths: 6,
          includeSavingsAccounts: true,
        );
        expect(reserve6.monthlyEssentialBaselineCents, 200000);
        expect(reserve6.targetCents, 1200000); // 6 * R$ 2.000,00
        expect(reserve6.currentReserveCents, 600000); // 200k goal + 400k savings
        expect(reserve6.tiers.map((t) => t.targetCents), [600000, 1200000, 2400000]);

        final horizons = classifyGoalsByHorizon(goals, DateTime(2026, 3, 28));
        expect(
          horizons.map((h) => h.horizon),
          [
            GoalHorizonKind.shortTerm,
            GoalHorizonKind.mediumTerm,
            GoalHorizonKind.longTerm,
          ],
        );
        expect(horizons.first.suggestedMonthlyCents, 30000); // (240k - 60k) / 6
      },
    );
  });

  group('Block 4: Paçoca Deterministic Tools & Repeated Corrections Learning', () {
    test(
      'computes Monthly Closing, exact-cent 1..48x Purchase Simulator, and >=2 repeated manual correction rule suggestions',
      () {
        final ds = Dataset(
          banks: const [Bank('b1', 'Banco Aurora')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 1,
              accountId: 'a1',
              date: DateTime(2026, 2, 5),
              description: 'Salário Fev',
              amountCents: 800000,
              kind: TxKind.income,
            ),
            Transaction(
              id: 2,
              accountId: 'a1',
              date: DateTime(2026, 2, 14),
              description: 'Padaria Esquina',
              amountCents: -4500,
              kind: TxKind.expense,
            ),
            Transaction(
              id: 3,
              accountId: 'a1',
              date: DateTime(2026, 3, 5),
              description: 'Salário Mar',
              amountCents: 800000,
              kind: TxKind.income,
            ),
            Transaction(
              id: 4,
              accountId: 'a1',
              date: DateTime(2026, 3, 18),
              description: 'Padaria Esquina',
              amountCents: -5500,
              kind: TxKind.expense,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );

        final state = _makeLocalState(dataset: ds);
        addTearDown(state.dispose);

        // Two manual adjustments on distinct transactions of "Padaria Esquina"
        state.adjustTransaction(
          txId: 2,
          category: SpendingCategory.food,
          changeCategory: true,
          essentiality: Essentiality.essential,
          changeEssentiality: true,
        );
        expect(state.repeatedCorrectionRuleSuggestions, isEmpty); // only 1 so far

        state.adjustTransaction(
          txId: 4,
          category: SpendingCategory.food,
          changeCategory: true,
          essentiality: Essentiality.essential,
          changeEssentiality: true,
        );
        expect(state.repeatedCorrectionRuleSuggestions, hasLength(1));
        final sugg = state.repeatedCorrectionRuleSuggestions.single;
        expect(sugg.manualCorrectionsCount, 2);
        expect(sugg.category, SpendingCategory.food);

        // Applying in 1 tap creates an active user rule and clears the suggestion
        final createdRule = state.applyRepeatedCorrectionRuleSuggestion(sugg);
        expect(createdRule, isNotNull);
        expect(state.repeatedCorrectionRuleSuggestions, isEmpty);

        // Monthly closing cites exact March figures
        final closing = state.monthlyClosingReportFor(DateTime(2026, 3, 1));
        expect(closing.receivedCents, 800000);
        expect(closing.spentCents, 5500);
        expect(closing.leftoverCents, 794500);
        expect(closing.threeMonthAverageSpentCents, 4500);

        // Purchase simulator exact cent division (R$ 100,00 in 3x -> 34 + 33 + 33 = 10000c)
        final sim = simulateInstallmentPurchase(
          description: 'Cadeira Escritório',
          totalAmountCents: 10000,
          installments: 3,
          dataset: state.originalDataset,
          effectiveTransactions: state.effectiveTransactions,
        );
        expect(sim.firstInstallmentCents, 3334);
        expect(sim.standardInstallmentCents, 3333);
        expect(sim.exactInstallmentsSumCents, 10000);
        expect(
          sim.monthlyTimeline.fold<int>(
            0,
            (sum, m) => sum + m.simulatedInstallmentCents,
          ),
          10000,
        );
        expect(sim.verdict, 'fits');
      },
    );
  });

  group('Block 5 & 6: Multi-UF NFC-e (9 UFs) & Annual IRPF Dossier', () {
    test(
      'parses NFC-e XML and SEFAZ QR URLs across all 9 UFs with exact proportional category splits',
      () {
        expect(
          supportedNfceUfs,
          ['ES', 'SP', 'RJ', 'MG', 'PR', 'RS', 'BA', 'SC', 'DF'],
        );

        for (final uf in supportedNfceUfs) {
          final sampleXml = buildSampleNfceXmlForUf(uf);
          final parsed = parseNfceInput(sampleXml);
          expect(parsed.state, uf);
          expect(parsed.issuerCnpj, '00000000000191');
          expect(parsed.totalCents, 5700); // 60.00 - 3.00 discount
          expect(parsed.items, hasLength(3));
          expect(
            parsed.suggestedCategorySplits.fold<int>(
              0,
              (acc, s) => acc + s.totalCents,
            ),
            5700,
          );

          // Also verify QR URL parsing for each UF portal host
          final portal = sefazPortalsByUf[uf]!.first;
          final qrUrl =
              'https://$portal/consulta?p=${parsed.accessKey}|2|1|1|57.00|ABCD';
          final qrParsed = parseNfceInput(qrUrl);
          expect(qrParsed.state, uf);
          expect(qrParsed.issuerCnpj, '00000000000191');
          expect(qrParsed.qrPortalHost, portal);
        }
      },
    );

    test(
      'builds Annual IRPF Dossier separating probable vs review-needed items and escapes CSV formulas & HTML tags',
      () {
        final ds = Dataset(
          banks: const [Bank('b1', 'Banco Aurora')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta Corrente',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 1,
              accountId: 'a1',
              date: DateTime(2026, 2, 10),
              description: 'Clínica Médica Central CNPJ 00.000.000/0001-91',
              amountCents: -35000,
              kind: TxKind.expense,
              category: SpendingCategory.health,
            ),
            Transaction(
              id: 2,
              accountId: 'a1',
              date: DateTime(2026, 2, 15),
              description: '=CMD() Farmácia Popular <script>alert(1)</script>',
              amountCents: -8900,
              kind: TxKind.expense,
              category: SpendingCategory.health,
            ),
            Transaction(
              id: 3,
              accountId: 'a1',
              date: DateTime(2026, 3, 5),
              description: 'Colégio Ensino Fundamental',
              amountCents: -120000,
              kind: TxKind.expense,
              category: SpendingCategory.education,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );

        final eff = _resolveAll(ds);
        final autoDossier = buildIrpfDossier(
          dataset: ds,
          effectiveTransactions: eff,
          year: 2026,
        );
        expect(autoDossier.suggestedProbableHealthCents, 35000);
        expect(autoDossier.suggestedProbableEducationCents, 120000);
        expect(autoDossier.suggestedReviewNeededCents, 8900); // pharmacy flagged!

        // Confirm clinic & school, keep pharmacy in review -> test CSV & HTML escaping
        final markedDossier = buildIrpfDossier(
          dataset: ds,
          effectiveTransactions: eff,
          year: 2026,
          manualMarksByTxId: const {
            1: IrpfDeductionMark(
              txId: 1,
              isDeductible: true,
              deductionCategory: 'health',
              beneficiaryKind: 'titular',
              hasReceipt: true,
            ),
            3: IrpfDeductionMark(
              txId: 3,
              isDeductible: true,
              deductionCategory: 'education',
              beneficiaryKind: 'dependent',
              hasReceipt: true,
            ),
          },
        );
        expect(markedDossier.confirmedHealthCents, 35000);
        expect(markedDossier.confirmedEducationCents, 120000);
        expect(markedDossier.confirmedTotalCents, 155000);

        final csv = exportIrpfDossierCsv(markedDossier);
        expect(csv, startsWith(irpfCsvHeader));
        // Leading '=' neutralized with apostrophe prefix!
        expect(csv, contains("'=CMD() Farmácia Popular"));

        final html = exportIrpfDossierHtml(markedDossier);
        expect(html, isNot(contains('<script>alert(1)</script>')));
        expect(html, contains('&lt;script&gt;alert(1)&lt;&#47;script&gt;'));

        final jsonStr = exportIrpfDossierJson(markedDossier);
        final roundTrip = IrpfDossierReport.fromJson(
          jsonDecode(jsonStr) as Map<String, dynamic>,
        );
        expect(roundTrip.confirmedTotalCents, 155000);
      },
    );
  });

  group('REST v1 API Client Contracts (planning-cards-pacoca-v1)', () {
    test('hits exact REST v1 endpoints and parses server responses', () async {
      final seenRequests = <String>[];
      final transport = _StubTransport((req) async {
        seenRequests.add('${req.method} ${req.uri.path}');
        switch (req.uri.path) {
          case '/api/v1/cards/projection':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'baseMonth': '2026-03',
                'monthsProjected': 6,
                'estimatedMonthlyIncomeCents': 900000,
                'cards': [
                  {
                    'accountId': 'cc-1',
                    'accountName': 'Cartão Nu',
                    'institutionName': 'Nubank',
                    'openBillCents': 120000,
                    'currentBalanceCents': -120000,
                    'closingDay': 25,
                    'dueDay': 5,
                    'bestPurchaseDay': 26,
                    'nextClosingOn': '2026-04-25',
                    'nextDueOn': '2026-05-05',
                    'daysUntilNextClosing': 28,
                    'isBestPurchaseWindow': true,
                    'purchaseWindowAdvice': 'Janela ótima',
                  },
                ],
                'activeInstallments': const [],
                'timeline': const [],
                'reconciliation': {
                  'excludedCardPaymentsCents': 80000,
                  'pairedPaymentsCount': 1,
                  'unpairedBankPaymentsCount': 0,
                  'bills': const [],
                },
              }),
            );
          case '/api/v1/transfers':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'linkedCount': 1,
                'markedSingleCount': 0,
                'candidatesCount': 0,
                'neutralizedOutflowCents': 50000,
                'neutralizedInflowCents': 50000,
                'linkedPairs': const [],
                'candidates': const [],
              }),
            );
          case '/api/v1/planning/subscriptions':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'month': '2026-03',
                'monthlyTotalCents': 4590,
                'annualTotalCents': 55080,
                'activeCount': 1,
                'priceIncreaseCount': 1,
                'annualizedIncreaseImpactCents': 7200,
                'subscriptions': const [],
                'priceIncreases': const [],
                'dueCalendar': const [],
                'ignoredMerchants': const [],
              }),
            );
          case '/api/v1/planning/emergency-reserve':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'monthlyEssentialBaselineCents': 250000,
                'monthsAnalyzed': 3,
                'selectedTargetMonths': 6,
                'targetCents': 1500000,
                'currentReserveCents': 750000,
                'missingCents': 750000,
                'progressPercent': 50.0,
                'coveredMonths': 3.0,
                'savingsAccountsBalanceCents': 750000,
                'includeSavingsAccounts': true,
                'suggestedMonthlyCents': 50000,
                'estimatedMonthsToTarget': 15,
                'tiers': const [],
              }),
            );
          case '/api/v1/assistant/monthly-closing':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'month': '2026-03',
                'spentCents': 300000,
                'receivedCents': 500000,
                'leftoverCents': 200000,
                'threeMonthAverageSpentCents': 320000,
                'threeMonthAverageReceivedCents': 500000,
                'threeMonthAverageLeftoverCents': 180000,
                'baselineMonthsCount': 3,
                'spentVsAverageDeltaCents': -20000,
                'spentVsAverageDeltaPercent': -6.25,
                'rule503020': {
                  'needsCents': 200000,
                  'wantsCents': 100000,
                  'savingsCents': 200000,
                  'needsPercent': 40.0,
                  'wantsPercent': 20.0,
                  'savingsPercent': 40.0,
                  'needsDeviationPoints': -10.0,
                  'wantsDeviationPoints': -10.0,
                  'savingsDeviationPoints': 20.0,
                },
                'categoryVariances': const [],
                'summaryText': 'Resumo março',
                'highlights': const ['Economia de R\$ 200,00'],
                'numbersCited': const [],
              }),
            );
          case '/api/v1/assistant/simulate-purchase':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'description': 'Fogão',
                'totalAmountCents': 180000,
                'installments': 6,
                'firstInstallmentCents': 30000,
                'standardInstallmentCents': 30000,
                'exactInstallmentsSumCents': 180000,
                'firstChargeMonth': '2026-04',
                'verdict': 'fits',
                'verdictLabel': 'Cabe no bolso com folga',
                'summaryText': 'Cabe tranquilo.',
                'estimatedMonthlyIncomeCents': 500000,
                'baselineMonthlyExpensesCents': 250000,
                'activeGoalsMonthlyCommitmentCents': 30000,
                'exceedsCategoryBudget': false,
                'monthsToSaveInCash': 2,
                'monthlyTimeline': const [],
                'numbersCited': const [],
              }),
            );
          case '/api/v1/rules/suggestions':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'minOccurrences': 2,
                'totalCount': 1,
                'items': [
                  {
                    'suggestionKey': 'merchant:padaria central',
                    'suggestedName': 'Padaria Central',
                    'merchantNormalized': 'padaria central',
                    'category': 'food',
                    'essentiality': 'essential',
                    'manualCorrectionsCount': 3,
                    'matchingTransactionsCount': 5,
                    'sampleTransactionIds': const ['tx-1', 'tx-2'],
                    'explanation': 'Corrigido 3x manualmente.',
                  },
                ],
              }),
            );
          case '/api/v1/irpf/dossier':
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'year': 2026,
                'confirmedHealthCents': 42000,
                'confirmedEducationCents': 100000,
                'confirmedTotalCents': 142000,
                'suggestedProbableHealthCents': 0,
                'suggestedProbableEducationCents': 0,
                'suggestedProbableTotalCents': 0,
                'suggestedReviewNeededCents': 5000,
                'excludedCents': 0,
                'missingReceiptCount': 1,
                'missingCnpjCount': 0,
                'educationAnnualCapWarningNote': irpfEducationAnnualCapNote,
                'confirmedItems': const [],
                'suggestedProbableItems': const [],
                'suggestedReviewNeededItems': const [],
                'excludedItems': const [],
                'providerGroups': const [],
              }),
            );
          case '/api/v1/export/irpf.csv':
            return const HttpTransportResponse(
              statusCode: 200,
              body: '$irpfCsvHeader\r\n',
            );
          default:
            return const HttpTransportResponse(statusCode: 204, body: '');
        }
      });

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse('https://toca.local'),
        initialTokens: _testTokens(),
      );

      final cards = await client.fetchCardProjection(months: 6);
      expect(cards.cards.single.bestPurchaseDay, 26);

      final transfers = await client.fetchInternalTransfers();
      expect(transfers.neutralizedOutflowCents, 50000);

      final subs = await client.fetchSubscriptionsRadar();
      expect(subs.priceIncreaseCount, 1);

      final reserve = await client.fetchEmergencyReserve();
      expect(reserve.targetCents, 1500000);

      final closing = await client.fetchMonthlyClosing();
      expect(closing.leftoverCents, 200000);

      final sim = await client.simulatePurchase(
        description: 'Fogão',
        totalAmountCents: 180000,
        installments: 6,
      );
      expect(sim.verdict, 'fits');

      final suggestions = await client.fetchRuleSuggestions();
      expect(suggestions.single.manualCorrectionsCount, 3);

      final dossier = await client.fetchIrpfDossier(year: 2026);
      expect(dossier.confirmedTotalCents, 142000);

      final csv = await client.exportIrpfDossier(format: 'csv', year: 2026);
      expect(csv, startsWith(irpfCsvHeader));

      final nfce = GranaPaCaApiClient.parseServerNfceResponse({
        'issuerName': 'Mercado SP Ltda',
        'issuerCnpj': '00000000000191',
        'state': 'SP',
        'qrPortalHost': 'www.nfce.fazenda.sp.gov.br',
        'totalCents': 5000,
        'items': [
          {
            'description': 'Leite Integral',
            'totalCents': 5000,
            'category': 'food',
            'essentiality': 'essential',
          },
        ],
        'suggestedCategorySplits': [
          {
            'category': 'food',
            'essentiality': 'essential',
            'totalCents': 5000,
            'itemCount': 1,
          },
        ],
      });
      expect(nfce.state, 'SP');
      expect(nfce.suggestedCategorySplits.single.totalCents, 5000);

      expect(
        seenRequests,
        containsAll([
          'GET /api/v1/cards/projection',
          'GET /api/v1/transfers',
          'GET /api/v1/planning/subscriptions',
          'GET /api/v1/planning/emergency-reserve',
          'GET /api/v1/assistant/monthly-closing',
          'POST /api/v1/assistant/simulate-purchase',
          'GET /api/v1/rules/suggestions',
          'GET /api/v1/irpf/dossier',
          'GET /api/v1/export/irpf.csv',
        ]),
      );
    });
  });

  group('Widget & Privacy Mode Tests (ORD-0005 Screens)', () {
    testWidgets(
      'BankDetailScreen renders card_projection_section, toggles 6m/12m, and masks values in Privacy Mode',
      (tester) async {
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = AppState(
            preferencesStore: InMemoryPreferencesStore(),
            encryptedCache: EncryptedCacheStore(
              storage: InMemoryCacheStorage(),
              keyStorage: InMemoryCacheStorage(),
            ),
            initialMode: AppMode.demo,
          );
          addTearDown(state.dispose);

          await tester.pumpWidget(
            AppScope(
              state: state,
              child: MaterialApp(
                theme: granaLightTheme(),
                home: const BankDetailScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final projSection = find.byKey(const Key('card_projection_section'));
          await tester.scrollUntilVisible(
            projSection,
            250,
            scrollable: _verticalScrollable(),
          );
          await tester.pumpAndSettle();
          expect(projSection, findsOneWidget);
          expect(find.textContaining('Linha do tempo (6 meses)'), findsOneWidget);

          await tester.tap(find.byKey(const Key('card_projection_toggle_12')));
          await tester.pumpAndSettle();
          expect(
            find.textContaining('Linha do tempo (12 meses)'),
            findsOneWidget,
          );

          await state.setHideValues(true);
          await tester.pumpAndSettle();
          expect(find.textContaining(r'R$ •••'), findsWidgets);
          expect(
            find.bySemanticsLabel(RegExp(r'valor oculto')),
            findsWidgets,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'ConnectionsScreen renders 9 BR bank presets and internal transfers linking',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final ds = Dataset(
          banks: const [
            Bank('b1', 'Nubank'),
            Bank('b2', 'Itaú'),
          ],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta Nu',
              kind: AccountKind.checking,
            ),
            Account(
              id: 'a2',
              bankId: 'b2',
              name: 'Conta Itaú',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 101,
              accountId: 'a1',
              date: DateTime(2026, 3, 15),
              description: 'Ted enviada',
              amountCents: -98700,
              kind: TxKind.expense,
            ),
            Transaction(
              id: 102,
              accountId: 'a2',
              date: DateTime(2026, 3, 16),
              description: 'Ted recebida',
              amountCents: 98700,
              kind: TxKind.income,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );
        final state = _makeLocalState(dataset: ds);
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const ConnectionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final presetsCard = find.byKey(const Key('br_bank_presets_section'));
        await tester.scrollUntilVisible(
          presetsCard,
          300,
          scrollable: _verticalScrollable(),
        );
        await tester.pumpAndSettle();
        expect(presetsCard, findsOneWidget);
        expect(find.byKey(const Key('br_preset_chip_0260')), findsOneWidget);
        expect(find.byKey(const Key('br_preset_chip_341')), findsOneWidget);
        expect(find.byKey(const Key('br_preset_chip_208')), findsOneWidget);

        // Load sample & import Bradesco (237)
        await tester.tap(find.byKey(const Key('br_preset_chip_237')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('br_preset_load_sample_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('br_preset_import_button')));
        await tester.pumpAndSettle();
        expect(
          state.originalDataset.banks.any((b) => b.name == 'Bradesco'),
          isTrue,
        );

        final transfersCard = find.byKey(
          const Key('internal_transfers_section'),
        );
        await tester.scrollUntilVisible(
          transfersCard,
          300,
          scrollable: _verticalScrollable(),
        );
        await tester.pumpAndSettle();
        expect(transfersCard, findsOneWidget);

        final linkBtn = find.byKey(const Key('link_transfer_101:102'));
        await tester.ensureVisible(linkBtn);
        await tester.pumpAndSettle();
        await tester.tap(linkBtn);
        await tester.pumpAndSettle();
        expect(state.internalTransfersOverview.linkedCount, 1);
      },
    );

    testWidgets(
      'SpendingPlanningTab renders emergency_reserve_section and subscriptions_radar_section',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.demo,
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const Scaffold(body: SpendingPlanningTab()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final reserveCard = find.byKey(const Key('emergency_reserve_section'));
        await tester.scrollUntilVisible(
          reserveCard,
          250,
          scrollable: _verticalScrollable(),
        );
        await tester.pumpAndSettle();
        expect(reserveCard, findsOneWidget);

        await tester.tap(find.byKey(const Key('reserve_tier_12')));
        await tester.pumpAndSettle();
        expect(state.emergencyReserveReport.selectedTargetMonths, 12);

        final subsSection = find.byKey(
          const Key('subscriptions_radar_section'),
        );
        await tester.scrollUntilVisible(
          subsSection,
          300,
          scrollable: _verticalScrollable(),
        );
        await tester.pumpAndSettle();
        expect(subsSection, findsOneWidget);
      },
    );

    testWidgets(
      'AssistantScreen, RulesScreen, and ReviewQueueScreen surface Pacoca tools and repeated-correction rule suggestions',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final ds = Dataset(
          banks: const [Bank('b1', 'Banco Aurora')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 1,
              accountId: 'a1',
              date: DateTime(2026, 3, 5),
              description: 'Salário',
              amountCents: 600000,
              kind: TxKind.income,
            ),
            Transaction(
              id: 2,
              accountId: 'a1',
              date: DateTime(2026, 3, 10),
              description: 'Cafeteria Grão',
              amountCents: -2200,
              kind: TxKind.expense,
            ),
            Transaction(
              id: 3,
              accountId: 'a1',
              date: DateTime(2026, 3, 18),
              description: 'Cafeteria Grão',
              amountCents: -2500,
              kind: TxKind.expense,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );
        final state = _makeLocalState(dataset: ds);
        addTearDown(state.dispose);

        state.adjustTransaction(
          txId: 2,
          category: SpendingCategory.food,
          changeCategory: true,
        );
        state.adjustTransaction(
          txId: 3,
          category: SpendingCategory.food,
          changeCategory: true,
        );
        expect(state.repeatedCorrectionRuleSuggestions, hasLength(1));

        // 1. ReviewQueueScreen shows repeated_correction_rule_suggestions
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const ReviewQueueScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('repeated_correction_rule_suggestions')),
          findsOneWidget,
        );

        // 2. RulesScreen shows repeated_correction_rule_suggestions
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const RulesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('repeated_correction_rule_suggestions')),
          findsOneWidget,
        );

        // 3. AssistantScreen shows Monthly Closing, Simulator, and repeated_correction_rule_suggestions
        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const Scaffold(body: AssistantScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('repeated_correction_rule_suggestions')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('pacoca_monthly_closing_button')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Resumo da Toca'), findsWidgets);

        await tester.tap(
          find.byKey(const Key('pacoca_purchase_simulator_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pacoca_sim_verdict_card')), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('pacoca_simulator_submit_button')),
        );
        await tester.pumpAndSettle();
        expect(state.lastPurchaseSimulation, isNotNull);
      },
    );

    testWidgets(
      'ReceiptsExportScreen renders 9-UF badges, proportional splits, IRPF dossier, and masks IRPF export in Privacy Mode',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final ds = Dataset(
          banks: const [Bank('b1', 'Banco Aurora')],
          accounts: const [
            Account(
              id: 'a1',
              bankId: 'b1',
              name: 'Conta',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 1,
              accountId: 'a1',
              date: DateTime(2026, 3, 10),
              description: 'Clínica Médica Exames',
              amountCents: -42000,
              kind: TxKind.expense,
              category: SpendingCategory.health,
            ),
            Transaction(
              id: 2,
              accountId: 'a1',
              date: DateTime(2026, 3, 22),
              description: 'Compra Mercado MG',
              amountCents: -5700,
              kind: TxKind.expense,
              category: SpendingCategory.food,
            ),
          ],
          today: DateTime(2026, 3, 28),
        );
        final state = _makeLocalState(dataset: ds);
        addTearDown(state.dispose);
        state.acceptReceiptConsent();

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const ReceiptsExportScreen(targetTransactionId: 2),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('nfce_multi_uf_badges')), findsOneWidget);
        await tester.tap(find.byKey(const Key('nfce_uf_chip_MG')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nfce_parse_button')));
        await tester.pumpAndSettle();

        expect(find.textContaining('UF: MG'), findsOneWidget);
        expect(
          find.byKey(const Key('nfce_category_splits_section')),
          findsOneWidget,
        );

        final applyCatBtn = find.byKey(
          const Key('nfce_apply_category_splits_button'),
        );
        await tester.ensureVisible(applyCatBtn);
        await tester.pumpAndSettle();
        await tester.tap(applyCatBtn);
        await tester.pumpAndSettle();
        expect(state.effectiveById(2).splits, isNotEmpty);

        // Scroll to Annual IRPF Dossier, confirm clinic item, enable Privacy Mode, and export CSV
        final irpfSection = find.byKey(const Key('irpf_dossier_section'));
        await tester.scrollUntilVisible(irpfSection, 300);
        await tester.pumpAndSettle();
        expect(irpfSection, findsOneWidget);

        final confirmBtn = find.byKey(const Key('irpf_confirm_1'));
        await tester.ensureVisible(confirmBtn);
        await tester.pumpAndSettle();
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();
        expect(state.irpfDossierReport.confirmedHealthCents, 42000);

        await state.setHideValues(true);
        await tester.pumpAndSettle();

        final exportIrpfCsvBtn = find.byKey(
          const Key('irpf_export_csv_button'),
        );
        await tester.ensureVisible(exportIrpfCsvBtn);
        await tester.pumpAndSettle();
        await tester.tap(exportIrpfCsvBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('export_preview_hidden_notice')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('export_preview_text')), findsNothing);
      },
    );
  });
}
