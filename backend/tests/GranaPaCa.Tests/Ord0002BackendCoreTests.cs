using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Reflection;
using System.Text;
using System.Text.Json;
using GranaPaCa.Api;
using GranaPaCa.Modules.Alerts;
using GranaPaCa.Modules.Assistant;
using GranaPaCa.Modules.Assistant.Contracts;
using GranaPaCa.Modules.Banking;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Categorization;
using GranaPaCa.Modules.Categorization.Contracts;
using GranaPaCa.Modules.Identity;
using GranaPaCa.Modules.Keyring;
using GranaPaCa.Modules.Planning;
using GranaPaCa.Modules.Receipts;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace GranaPaCa.Tests;

public sealed class Ord0002BackendCoreTests
{
    [Fact]
    public void New_banking_and_planning_migrations_are_embedded_and_registered_in_journal_list()
    {
        const string bankingMigration = "GranaPaCa.Modules.Banking.Migrations.0005_irpf_deductions_and_transfer_marks.sql";
        const string planningMigration = "GranaPaCa.Modules.Planning.Migrations.0002_emergency_reserve_and_subscriptions.sql";

        var bankingResources = typeof(BankingModule).Assembly.GetManifestResourceNames();
        var planningResources = typeof(PlanningModule).Assembly.GetManifestResourceNames();

        Assert.Contains(bankingMigration, bankingResources);
        Assert.Contains(planningMigration, planningResources);

        using (var stream = typeof(BankingModule).Assembly.GetManifestResourceStream(bankingMigration)!)
        using (var reader = new StreamReader(stream, Encoding.UTF8))
        {
            var sql = reader.ReadToEnd();
            Assert.Contains("CREATE TABLE banking.irpf_deduction", sql, StringComparison.Ordinal);
            Assert.Contains("deduction_category IN ('health', 'education')", sql, StringComparison.Ordinal);
        }

        using (var stream = typeof(PlanningModule).Assembly.GetManifestResourceStream(planningMigration)!)
        using (var reader = new StreamReader(stream, Encoding.UTF8))
        {
            var sql = reader.ReadToEnd();
            Assert.Contains("CREATE TABLE planning.emergency_reserve", sql, StringComparison.Ordinal);
            Assert.Contains("CREATE TABLE planning.subscription_preference", sql, StringComparison.Ordinal);
            Assert.Contains("target_months IN (3, 6, 12)", sql, StringComparison.Ordinal);
        }

        var appliedField = typeof(ApiTests).GetField(
            "AppliedMigrations",
            BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(appliedField);
        var applied = (string[])appliedField.GetValue(null)!;
        Assert.Contains(bankingMigration, applied);
        Assert.Contains(planningMigration, applied);
    }

    [Fact]
    public void Card_projection_deduplicates_historical_installments_and_avoids_double_counting_open_bill()
    {
        var cardId = Guid.CreateVersion7();
        var janBillId = Guid.CreateVersion7();
        var febBillId = Guid.CreateVersion7();
        var marBillId = Guid.CreateVersion7();

        var cards = new List<CardAccountInput>
        {
            new(cardId, "Cartão Aurora", "Banco Aurora", "4821", -195_800)
        };

        var bills = new List<CardBillInput>
        {
            new(janBillId, cardId, "Cartão Aurora", new DateOnly(2026, 1, 1), new DateOnly(2026, 1, 28), new DateOnly(2026, 2, 10), 194_700, IsOpen: false),
            new(febBillId, cardId, "Cartão Aurora", new DateOnly(2026, 2, 1), new DateOnly(2026, 2, 28), new DateOnly(2026, 3, 10), 194_700, IsOpen: false),
            new(marBillId, cardId, "Cartão Aurora", new DateOnly(2026, 3, 1), new DateOnly(2026, 3, 28), new DateOnly(2026, 4, 10), 195_800, IsOpen: true)
        };

        var purchaseDate = new DateOnly(2025, 11, 4);
        var cardTxs = new List<CardTransactionInput>
        {
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 1, 4), purchaseDate, "Notebook Loja Byte 3/10", -42_000, "expense", janBillId, 3, 10),
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 2, 4), purchaseDate, "Notebook Loja Byte (4/10)", -42_000, "expense", febBillId, 4, 10),
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 3, 4), purchaseDate, "Notebook Loja Byte", -42_000, "expense", marBillId, 5, 10),
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 2, 10), null, "Pagamento recebido", 194_700, "card_payment", null, null, null),
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 3, 10), null, "Pagamento recebido", 194_700, "card_payment", null, null, null)
        };

        var bankPayments = new List<BankCardPaymentInput>
        {
            new(Guid.CreateVersion7(), new DateOnly(2026, 2, 10), -194_700),
            new(Guid.CreateVersion7(), new DateOnly(2026, 3, 10), -194_700)
        };

        var estimatedIncome = BankingCardsAndTransfersService.ComputeEstimatedMonthlyIncome([620_000, 620_000, 705_000]);
        Assert.Equal(648_333, estimatedIncome);

        var projection = BankingCardsAndTransfersService.BuildCardProjection(
            baseMonthStart: new DateOnly(2026, 3, 1),
            monthsProjected: 8,
            referenceDate: new DateOnly(2026, 3, 18),
            estimatedMonthlyIncomeCents: estimatedIncome,
            cards: cards,
            bills: bills,
            cardTransactions: cardTxs,
            bankCardPayments: bankPayments);

        var plan = Assert.Single(projection.ActiveInstallments);
        Assert.Equal("Notebook Loja Byte", plan.Description);
        Assert.Equal("notebook loja byte", plan.MerchantNormalized);
        Assert.Equal(5, plan.CurrentInstallment);
        Assert.Equal(10, plan.InstallmentTotal);
        Assert.Equal(5, plan.RemainingInstallments);
        Assert.Equal(210_000, plan.RemainingTotalCents);
        Assert.Equal("2026-04", plan.NextInstallmentMonth);
        Assert.Equal("2026-08", plan.LastInstallmentMonth);

        var march = projection.Timeline[0];
        Assert.Equal("2026-03", march.Month);
        Assert.Equal(195_800, march.RecordedBillCents);
        Assert.Equal(0, march.FutureInstallmentsCents);
        Assert.Equal(195_800, march.ProjectedTotalCents);
        Assert.Equal("attention", march.CommitmentStatus);

        for (var i = 1; i <= 5; i++)
        {
            var futureMonth = projection.Timeline[i];
            Assert.Equal(0, futureMonth.RecordedBillCents);
            Assert.Equal(42_000, futureMonth.FutureInstallmentsCents);
            Assert.Equal(42_000, futureMonth.ProjectedTotalCents);
            Assert.Equal("healthy", futureMonth.CommitmentStatus);
        }

        Assert.Equal("2026-09", projection.Timeline[6].Month);
        Assert.Equal(0, projection.Timeline[6].ProjectedTotalCents);

        Assert.Equal(389_400, projection.Reconciliation.ExcludedCardPaymentsCents);
        Assert.Equal(2, projection.Reconciliation.PairedPaymentsCount);
        Assert.Equal(0, projection.Reconciliation.UnpairedBankPaymentsCount);
        Assert.Equal("open", projection.Reconciliation.Bills.Single(b => b.BillId == marBillId).Status);
        Assert.Equal("paid", projection.Reconciliation.Bills.Single(b => b.BillId == febBillId).Status);
        Assert.Equal("paid", projection.Reconciliation.Bills.Single(b => b.BillId == janBillId).Status);
    }

    [Fact]
    public void Installment_plan_with_residual_cent_is_a_single_plan_and_distinct_purchases_stay_separate()
    {
        var cardId = Guid.CreateVersion7();
        var cards = new List<CardAccountInput> { new(cardId, "Cartão Aurora", "Banco Aurora", "4821", 0) };

        var residual = new List<CardTransactionInput>
        {
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 1, 10), null, "Cadeira Loja Norte 1/3", -33_334, "expense", null, 1, 3),
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 2, 10), null, "Cadeira Loja Norte 2/3", -33_333, "expense", null, 2, 3)
        };

        var residualProjection = BankingCardsAndTransfersService.BuildCardProjection(
            new DateOnly(2026, 2, 1), 3, new DateOnly(2026, 2, 15), 0, cards, [], residual, []);

        var plan = Assert.Single(residualProjection.ActiveInstallments);
        Assert.Equal(2, plan.CurrentInstallment);
        Assert.Equal(1, plan.RemainingInstallments);
        Assert.Equal(33_333, plan.InstallmentAmountCents);
        Assert.Equal(33_333, plan.RemainingTotalCents);
        Assert.Equal(0, residualProjection.Timeline[0].FutureInstallmentsCents);
        Assert.Equal(33_333, residualProjection.Timeline[1].FutureInstallmentsCents);
        Assert.Equal(0, residualProjection.Timeline[2].FutureInstallmentsCents);

        var distinct = new List<CardTransactionInput>
        {
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 2, 5), null, "Loja Central 1/6", -10_000, "expense", null, 1, 6),
            new(Guid.CreateVersion7(), cardId, new DateOnly(2026, 2, 12), null, "Loja Central 1/6", -45_000, "expense", null, 1, 6)
        };

        var distinctProjection = BankingCardsAndTransfersService.BuildCardProjection(
            new DateOnly(2026, 2, 1), 2, new DateOnly(2026, 2, 15), 0, cards, [], distinct, []);

        Assert.Equal(2, distinctProjection.ActiveInstallments.Count);
        Assert.Contains(distinctProjection.ActiveInstallments, p => p.InstallmentAmountCents == 10_000);
        Assert.Contains(distinctProjection.ActiveInstallments, p => p.InstallmentAmountCents == 45_000);
        Assert.Equal(55_000, distinctProjection.Timeline[1].FutureInstallmentsCents);
    }

    [Theory]
    [InlineData("cabe no bolso comprar TV 55 de R$ 3.000,00 em 10x?", 300_000L, 10)]
    [InlineData("cabe no bolso iPhone 15 por 5000 em 12 vezes?", 500_000L, 12)]
    [InlineData("cabe no bolso comprar TV 55 de R$ 3.000 em 10x?", 300_000L, 10)]
    [InlineData("cabe no bolso comprar um fogão custando 1200 reais em 6x", 120_000L, 6)]
    public void Pacoca_purchase_question_prefers_the_price_over_model_numbers(string question, long expectedCents, int expectedInstallments)
    {
        Assert.True(PacocaDeterministicEngine.TryParsePurchaseQuestion(question, out _, out var cents, out var installments));
        Assert.Equal(expectedCents, cents);
        Assert.Equal(expectedInstallments, installments);
    }

    [Fact]
    public void Card_cycle_handles_best_purchase_day_and_february_end_of_month_boundaries()
    {
        var standard = BankingCardsAndTransfersService.ComputeCardCycle(28, 10, new DateOnly(2026, 3, 18));
        Assert.Equal(29, standard.BestPurchaseDay);
        Assert.Equal(new DateOnly(2026, 3, 28), standard.NextClosingOn);
        Assert.Equal(new DateOnly(2026, 4, 10), standard.NextDueOn);
        Assert.Equal(10, standard.DaysUntilNextClosing);
        Assert.False(standard.IsBestPurchaseWindow);

        var inBestWindow = BankingCardsAndTransfersService.ComputeCardCycle(28, 10, new DateOnly(2026, 3, 29));
        Assert.True(inBestWindow.IsBestPurchaseWindow);

        var day31InFeb = BankingCardsAndTransfersService.ComputeCardCycle(31, 10, new DateOnly(2026, 2, 20));
        Assert.Equal(1, day31InFeb.BestPurchaseDay);
        Assert.Equal(new DateOnly(2026, 2, 28), day31InFeb.NextClosingOn);
        Assert.Equal(new DateOnly(2026, 3, 10), day31InFeb.NextDueOn);
        Assert.False(day31InFeb.IsBestPurchaseWindow);

        var march1AfterFeb28Close = BankingCardsAndTransfersService.ComputeCardCycle(31, 10, new DateOnly(2026, 3, 1));
        Assert.True(march1AfterFeb28Close.IsBestPurchaseWindow);
    }

    [Fact]
    public void Internal_transfers_overview_separates_linked_pairs_marked_singles_and_candidates()
    {
        var accA = Guid.CreateVersion7();
        var accB = Guid.CreateVersion7();
        var linkedOutId = Guid.CreateVersion7();
        var linkedInId = Guid.CreateVersion7();
        var singleOwnId = Guid.CreateVersion7();
        var candOutId = Guid.CreateVersion7();
        var candInId = Guid.CreateVersion7();
        var hintSingleId = Guid.CreateVersion7();

        var txs = new List<TransferTxRow>
        {
            new(linkedOutId, accA, "Conta Aurora", "checking", "Banco Aurora", new DateOnly(2026, 3, 6), "Pix para Banco Siriema", -260_000, "own_transfer", "own_transfer"),
            new(linkedInId, accB, "Conta Siriema", "checking", "Banco Siriema", new DateOnly(2026, 3, 6), "Pix de Banco Aurora", 260_000, "own_transfer", "own_transfer"),
            new(singleOwnId, accA, "Conta Aurora", "checking", "Banco Aurora", new DateOnly(2026, 3, 8), "TED conta externa mesma titularidade", -50_000, "own_transfer", "expense"),
            new(candOutId, accA, "Conta Aurora", "checking", "Banco Aurora", new DateOnly(2026, 3, 12), "Debito conta", -80_000, "expense", "expense"),
            new(candInId, accB, "Conta Siriema", "checking", "Banco Siriema", new DateOnly(2026, 3, 14), "Credito conta", 80_000, "income", "income"),
            new(hintSingleId, accA, "Conta Aurora", "checking", "Banco Aurora", new DateOnly(2026, 3, 18), "Pix Transferência Própria", -40_000, "expense", "expense")
        };

        var links = new List<ActiveLinkRow>
        {
            new(Guid.CreateVersion7(), DateTimeOffset.UtcNow, linkedOutId, linkedInId)
        };

        var overview = BankingCardsAndTransfersService.BuildTransfersOverview(txs, links);

        Assert.Equal(1, overview.LinkedCount);
        Assert.Equal(1, overview.MarkedSingleCount);
        Assert.Equal(310_000, overview.NeutralizedOutflowCents);
        Assert.Equal(260_000, overview.NeutralizedInflowCents);
        Assert.Equal(2, overview.CandidatesCount);
        Assert.Contains(overview.Candidates, c => c.CandidateKind == "pair" && c.AmountCents == 80_000 && c.DayDifference == 2);
        Assert.Contains(overview.Candidates, c => c.CandidateKind == "single_hint" && c.AmountCents == 40_000);
    }

    [Fact]
    public void Subscriptions_radar_detects_silent_price_increase_ignores_cent_jitter_and_builds_calendar()
    {
        var accId = Guid.CreateVersion7();
        var txs = new List<BankingTransactionFact>
        {
            MakeFact(accId, new DateOnly(2026, 1, 19), "Streaming Cine+", -3990, "services"),
            MakeFact(accId, new DateOnly(2026, 2, 19), "Streaming Cine+", -3990, "services"),
            MakeFact(accId, new DateOnly(2026, 3, 19), "Streaming Cine+", -4990, "services"),

            MakeFact(accId, new DateOnly(2026, 1, 15), "Internet Fibra Lar", -11990, "services"),
            MakeFact(accId, new DateOnly(2026, 2, 15), "Internet Fibra Lar", -12070, "services"),
            MakeFact(accId, new DateOnly(2026, 3, 15), "Internet Fibra Lar", -12150, "services"),

            MakeFact(accId, new DateOnly(2026, 1, 6), "Academia Cancelada", -9900, "services"),
            MakeFact(accId, new DateOnly(2026, 2, 6), "Academia Cancelada", -9900, "services")
        };

        var preferences = new Dictionary<string, PlanningService.SubscriptionPreferenceRow>(StringComparer.Ordinal)
        {
            ["academia cancelada"] = new(Guid.CreateVersion7(), "academia cancelada", "canceled", null, "Cancelada", DateTimeOffset.UtcNow)
        };

        var radar = PlanningService.BuildSubscriptionsRadar(
            monthLabel: "2026-03",
            referenceMonthStart: new DateOnly(2026, 3, 1),
            referenceDate: new DateOnly(2026, 3, 28),
            transactions: txs,
            preferences: preferences);

        Assert.Equal(2, radar.ActiveCount);
        Assert.Equal(1, radar.PriceIncreaseCount);
        Assert.Equal(12_000, radar.AnnualizedIncreaseImpactCents);
        Assert.Contains("academia cancelada", radar.IgnoredMerchants);

        var cine = Assert.Single(radar.Subscriptions, s => s.MerchantNormalized == "streaming cine");
        Assert.True(cine.HasPriceIncrease);
        Assert.Equal(3990, cine.PreviousAmountCents);
        Assert.Equal(4990, cine.CurrentAmountCents);
        Assert.Equal(1000, cine.PriceChangeCents);
        Assert.Equal(25.06m, cine.PriceChangePercent);
        Assert.Equal(4990, cine.EstimatedMonthlyCents);
        Assert.Equal(new DateOnly(2026, 4, 19), cine.NextExpectedOn);
        Assert.Equal(22, cine.DaysUntilNextCharge);

        var internet = Assert.Single(radar.Subscriptions, s => s.MerchantNormalized == "internet fibra lar");
        Assert.False(internet.HasPriceIncrease);

        Assert.Equal("internet fibra lar", radar.DueCalendar[0].MerchantNormalized);
        Assert.Equal("streaming cine", radar.DueCalendar[1].MerchantNormalized);
        Assert.Equal("upcoming", radar.DueCalendar[1].Status);
    }

    [Fact]
    public void Emergency_reserve_calculates_3_6_12_essential_tiers_without_savings_double_counting()
    {
        var goalId = Guid.CreateVersion7();

        var withSavings = PlanningService.BuildEmergencyReserve(
            monthlyEssentialSamplesCents: [230_000, 235_000, 240_000],
            savingsAccountsBalanceCents: 1_500_000,
            selectedTargetMonths: 6,
            includeSavingsAccounts: true,
            monthlyContributionCents: 50_000,
            linkedGoalId: null,
            linkedGoalName: null,
            linkedGoalCurrentCents: 0);

        Assert.Equal(235_000, withSavings.MonthlyEssentialBaselineCents);
        Assert.Equal(3, withSavings.MonthsAnalyzed);
        Assert.Equal(1_410_000, withSavings.TargetCents);
        Assert.Equal(1_500_000, withSavings.CurrentReserveCents);
        Assert.Equal(0, withSavings.MissingCents);
        Assert.Equal(106.38m, withSavings.ProgressPercent);
        Assert.Equal(6.38m, withSavings.CoveredMonths);
        Assert.Equal(3, withSavings.Tiers.Count);
        Assert.True(withSavings.Tiers[0].IsReached);
        Assert.True(withSavings.Tiers[1].IsReached);
        Assert.False(withSavings.Tiers[2].IsReached);
        Assert.Equal(2_820_000, withSavings.Tiers[2].TargetCents);
        Assert.Equal(1_320_000, withSavings.Tiers[2].MissingCents);

        var goalOnly = PlanningService.BuildEmergencyReserve(
            monthlyEssentialSamplesCents: [235_000],
            savingsAccountsBalanceCents: 1_500_000,
            selectedTargetMonths: 6,
            includeSavingsAccounts: false,
            monthlyContributionCents: 50_000,
            linkedGoalId: goalId,
            linkedGoalName: "Reserva de Emergência",
            linkedGoalCurrentCents: 410_000);

        Assert.Equal(410_000, goalOnly.CurrentReserveCents);
        Assert.Equal(1_000_000, goalOnly.MissingCents);
        Assert.Equal(20, goalOnly.EstimatedMonthsToTarget);
    }

    [Fact]
    public void Pacoca_monthly_closing_compares_against_3_month_average_and_50_30_20_targets()
    {
        var current = new BankingMonthMetrics(
            Month: "2026-03",
            BalanceCents: 500_000,
            SpentCents: 348_500,
            ReceivedCents: 705_000,
            LeftoverCents: 356_500,
            CardBillCents: 195_800,
            EssentialSpentCents: 252_000,
            ImportantSpentCents: 60_000,
            FlexibleSpentCents: 36_500,
            RecurringSpentCents: 210_000,
            AtypicalSpentCents: 0,
            SpentByCategoryCents: new Dictionary<string, long> { ["food"] = 102_500, ["housing"] = 180_800 },
            DailySpendingCents: new Dictionary<DateOnly, long>());

        var feb = current with
        {
            Month = "2026-02",
            SpentCents = 339_200,
            ReceivedCents = 620_000,
            LeftoverCents = 280_800,
            SpentByCategoryCents = new Dictionary<string, long> { ["food"] = 98_000, ["housing"] = 180_800 }
        };

        var jan = feb with { Month = "2026-01" };
        var emptyDec = new BankingMonthMetrics(
            "2025-12", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            new Dictionary<string, long>(),
            new Dictionary<DateOnly, long>());

        var closing = PacocaDeterministicEngine.BuildMonthlyClosing(
            new DateOnly(2026, 3, 1),
            current,
            [feb, jan, emptyDec]);

        Assert.Equal("2026-03", closing.Month);
        Assert.Equal(2, closing.BaselineMonthsCount);
        Assert.Equal(339_200, closing.ThreeMonthAverageSpentCents);
        Assert.Equal(9_300, closing.SpentVsAverageDeltaCents);
        Assert.Equal(2.74m, closing.SpentVsAverageDeltaPercent);
        Assert.Equal(35.74m, closing.Rule503020.NeedsPercent);
        Assert.Equal(-14.26m, closing.Rule503020.NeedsDeviationPoints);
        Assert.Equal(50.57m, closing.Rule503020.SavingsPercent);
        Assert.Equal(30.57m, closing.Rule503020.SavingsDeviationPoints);
        Assert.Contains("Resumo da Toca (2026-03)", closing.SummaryText, StringComparison.Ordinal);
        Assert.NotEmpty(closing.Highlights);
        Assert.NotEmpty(closing.NumbersCited);
    }

    [Fact]
    public void Pacoca_purchase_simulator_preserves_residual_cents_and_evaluates_fits_tight_and_does_not_fit()
    {
        var split1000In3 = PacocaDeterministicEngine.DistributeInstallmentsExact(1000, 3);
        Assert.Equal([334L, 333L, 333L], split1000In3);
        Assert.Equal(1000L, split1000In3.Sum());

        var existingCard = new Dictionary<string, long>(StringComparer.Ordinal)
        {
            ["2026-04"] = 42_000,
            ["2026-05"] = 42_000
        };

        var fits = PacocaDeterministicEngine.SimulatePurchase(
            description: "Cadeira Ergonômica",
            totalAmountCents: 100_000,
            installments: 4,
            firstChargeMonth: new DateOnly(2026, 4, 1),
            estimatedMonthlyIncomeCents: 600_000,
            baselineMonthlyExpensesCents: 350_000,
            existingCardCommitmentsByMonth: existingCard,
            activeGoalsMonthlyCommitmentCents: 80_000,
            categoryBudgetLimitCents: null,
            baselineCategorySpentCents: 0);

        Assert.Equal("fits", fits.Verdict);
        Assert.Equal(100_000, fits.ExactInstallmentsSumCents);
        Assert.Equal(4, fits.RecommendedInstallments);

        var tight = PacocaDeterministicEngine.SimulatePurchase(
            description: "Notebook Novo",
            totalAmountCents: 360_000,
            installments: 3,
            firstChargeMonth: new DateOnly(2026, 4, 1),
            estimatedMonthlyIncomeCents: 600_000,
            baselineMonthlyExpensesCents: 400_000,
            existingCardCommitmentsByMonth: existingCard,
            activeGoalsMonthlyCommitmentCents: 80_000,
            categoryBudgetLimitCents: null,
            baselineCategorySpentCents: 0);

        Assert.Equal("tight", tight.Verdict);
        Assert.True(tight.RecommendedInstallments > 3);

        var doesNotFit = PacocaDeterministicEngine.SimulatePurchase(
            description: "Equipamento Estúdio",
            totalAmountCents: 480_000,
            installments: 2,
            firstChargeMonth: new DateOnly(2026, 4, 1),
            estimatedMonthlyIncomeCents: 600_000,
            baselineMonthlyExpensesCents: 420_000,
            existingCardCommitmentsByMonth: existingCard,
            activeGoalsMonthlyCommitmentCents: 50_000,
            categoryBudgetLimitCents: null,
            baselineCategorySpentCents: 0);

        Assert.Equal("does_not_fit", doesNotFit.Verdict);
        Assert.NotNull(doesNotFit.RecommendedInstallments);
        Assert.NotNull(doesNotFit.MonthsToSaveInCash);

        var parsed = PacocaDeterministicEngine.TryParsePurchaseQuestion(
            "Cabe no bolso comprar uma geladeira de R$ 3.600,00 em 10x?",
            out var parsedDesc,
            out var parsedCents,
            out var parsedInst);

        Assert.True(parsed);
        Assert.Contains("geladeira", parsedDesc, StringComparison.OrdinalIgnoreCase);
        Assert.Equal(360_000, parsedCents);
        Assert.Equal(10, parsedInst);
    }

    [Fact]
    public void Repeated_manual_corrections_generate_rule_suggestions_and_hide_covered_user_rules()
    {
        var tx1 = Guid.CreateVersion7();
        var tx2 = Guid.CreateVersion7();
        var tx3 = Guid.CreateVersion7();

        var sourceRows = new List<ManualCorrectionSourceRow>
        {
            new(tx1, "Armarinho Estrela", "88999000000118", "shopping", "flexible", null, HasActiveClassificationAdjustment: true),
            new(tx2, "Armarinho Estrela", "88999000000118", "shopping", "flexible", null, HasActiveClassificationAdjustment: true),
            new(tx3, "Armarinho Estrela", "88999000000118", null, null, null, HasActiveClassificationAdjustment: false)
        };

        var candidates = BankingIrpfAndCorrectionsService.GroupRepeatedManualCorrections(sourceRows, minOccurrences: 2);
        var candidate = Assert.Single(candidates);
        Assert.Equal("88999000000118", candidate.MatchCnpj);
        Assert.Equal("armarinho estrela", candidate.MerchantNormalized);
        Assert.Equal(2, candidate.ManualCorrectionsCount);
        Assert.Equal(3, candidate.MatchingTransactionsCount);

        var suggestions = CategorizationRuleSuggestionService.BuildSuggestions(2, candidates, []);
        var suggestion = Assert.Single(suggestions);
        Assert.Equal("cnpj:88999000000118", suggestion.SuggestionKey);
        Assert.Equal("shopping", suggestion.Category);
        Assert.Equal("Compras", suggestion.CategoryLabel);
        Assert.Equal("flexible", suggestion.Essentiality);

        var covered = CategorizationRuleSuggestionService.BuildSuggestions(
            2,
            candidates,
            [new ExistingUserRuleMatchCriteria("88999000000118", null, null)]);
        Assert.Empty(covered);
    }

    [Fact]
    public void Irpf_dossier_classifies_health_and_education_and_neutralizes_csv_formulas_and_html_xss()
    {
        var accId = Guid.CreateVersion7();
        var clinicTxId = Guid.CreateVersion7();
        var pharmacyTxId = Guid.CreateVersion7();
        var schoolTxId = Guid.CreateVersion7();
        var groceryTxId = Guid.CreateVersion7();

        var txs = new List<IrpfSourceTransactionRow>
        {
            new(clinicTxId, accId, "Conta Aurora", "Banco Aurora", new DateOnly(2026, 2, 10), "Clínica Médica <script>alert(1)</script>", "11222333000181", -35_000, "expense", "health"),
            new(pharmacyTxId, accId, "Cartão Aurora", "Banco Aurora", new DateOnly(2026, 2, 14), "Farmácia Vida Plena", "44555666000154", -6_420, "expense", "health"),
            new(schoolTxId, accId, "Conta Aurora", "Banco Aurora", new DateOnly(2026, 3, 5), "=CMD|' /C calc'!A0", "55666777000145", -120_000, "expense", "education"),
            new(groceryTxId, accId, "Cartão Aurora", "Banco Aurora", new DateOnly(2026, 3, 8), "Supermercado Bom Preço", "11111222000199", -48_000, "expense", "food")
        };

        var marks = new Dictionary<Guid, IrpfDeductionMarkRow>
        {
            [schoolTxId] = new(schoolTxId, IsDeductible: true, "education", "dependent", HasReceipt: true, "+SUM(A1:A2)")
        };

        var dossier = BankingIrpfAndCorrectionsService.BuildIrpfDossier(2026, txs, marks);

        Assert.Equal(2026, dossier.Year);
        Assert.Equal(0, dossier.ConfirmedHealthCents);
        Assert.Equal(120_000, dossier.ConfirmedEducationCents);
        Assert.Equal(35_000, dossier.SuggestedProbableHealthCents);
        Assert.Equal(6_420, dossier.SuggestedReviewNeededCents);
        Assert.Single(dossier.ConfirmedItems);
        Assert.Single(dossier.SuggestedProbableItems);
        Assert.Single(dossier.SuggestedReviewNeededItems);
        Assert.Empty(dossier.ExcludedItems);
        Assert.Equal(3, dossier.ProviderGroups.Count);

        var csvBytes = BankingIrpfAndCorrectionsService.BuildIrpfCsvBytes(dossier);
        Assert.Equal(0xEF, csvBytes[0]);
        Assert.Equal(0xBB, csvBytes[1]);
        Assert.Equal(0xBF, csvBytes[2]);

        var csvText = Encoding.UTF8.GetString(csvBytes);
        Assert.Contains("'=CMD|' /C calc'!A0", csvText, StringComparison.Ordinal);
        Assert.Contains("'+SUM(A1:A2)", csvText, StringComparison.Ordinal);
        Assert.Contains(";\"1200,00\"\r\n", csvText, StringComparison.Ordinal);

        var html = BankingIrpfAndCorrectionsService.BuildIrpfHtml(dossier, "10/12/2026 às 16:00");
        Assert.Contains(
            "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'\">",
            html,
            StringComparison.Ordinal);
        Assert.DoesNotContain("<script>alert(1)</script>", html, StringComparison.Ordinal);
        Assert.Contains("&lt;script&gt;alert(1)&lt;/script&gt;", html, StringComparison.Ordinal);
    }

    [Fact(Timeout = 5000)]
    public async Task All_module_and_host_services_resolve_within_scope_without_circular_dependencies()
    {
        var ct = TestContext.Current.CancellationToken;
        var receiptsTempDir = Path.Combine(Path.GetTempPath(), $"granapaca-di-test-{Guid.NewGuid():N}");
        try
        {
            var config = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["Keyring:MasterKey"] = "mk-test:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                    ["ConnectionStrings:Postgres"] = "Host=localhost;Database=granapaca;Username=granapaca;Password=strong_test_password_123",
                    ["Receipts:StoragePath"] = receiptsTempDir,
                })
                .Build();

            var services = new ServiceCollection();
            services.AddSingleton<IConfiguration>(config);
            services.AddLogging();
            services.AddSingleton(sp =>
            {
                var cfg = sp.GetRequiredService<IConfiguration>();
                return NpgsqlDataSource.Create(PostgresConnectionResolver.ResolveAndValidate(cfg));
            });
            services.AddKeyringModule(config);
            services.AddIdentityModule(config);
            services.AddAlertsModule();
            services.AddCategorizationModule(config);
            services.AddBankingModule(config);
            services.AddPlanningModule();
            services.AddReceiptsModule(config);
            services.AddScoped<IPostSyncAlertEvaluator, PostSyncAlertEvaluatorAdapter>();
            services.AddScoped<IBackupSupplementalReader, BackupSupplementalReaderAdapter>();
            services.AddSingleton<IHouseholdExistenceGuard, HouseholdExistenceGuardAdapter>();
            services.AddSingleton<IAssistantIdentityReader, HouseholdIdentityReaderAdapter>();
            services.AddAssistantModule(config);
            services.AddSingleton<BackupStatusMonitor>();

            await using var serviceProvider = services.BuildServiceProvider(new ServiceProviderOptions
            {
                ValidateScopes = true,
                ValidateOnBuild = true,
            });
            await using var scope = serviceProvider.CreateAsyncScope();

            var serviceTypes = services
                .Select(sd => sd.ServiceType)
                .Where(type => type.Assembly.GetName().Name?.StartsWith("GranaPaCa", StringComparison.Ordinal) == true)
                .Distinct()
                .ToList();

            Assert.NotEmpty(serviceTypes);
            await Task.Run(() =>
            {
                foreach (var serviceType in serviceTypes)
                {
                    ct.ThrowIfCancellationRequested();
                    Assert.NotNull(scope.ServiceProvider.GetRequiredService(serviceType));
                }
            }, ct).WaitAsync(ct);
        }
        finally
        {
            if (Directory.Exists(receiptsTempDir))
            {
                Directory.Delete(receiptsTempDir, recursive: true);
            }
        }
    }

    private static BankingTransactionFact MakeFact(
        Guid accountId,
        DateOnly occurredOn,
        string description,
        long amountCents,
        string category) =>
        new(
            Guid.CreateVersion7(),
            accountId,
            "Conta Demo",
            "Banco Demo",
            occurredOn,
            description,
            amountCents,
            "expense",
            category,
            "important",
            "credit",
            IsAtypical: false,
            []);
}

public sealed class Ord0002BackendCoreIntegrationTests(ApiFactory api) : IClassFixture<ApiFactory>
{
    [Fact(Timeout = 90_000)]
    public async Task Cards_transfers_subscriptions_emergency_reserve_pacoca_and_irpf_work_end_to_end()
    {
        var ct = TestContext.Current.CancellationToken;
        var client = await CreateAuthenticatedClientAsync(ct);

        var syncResp = await client.PostAsync("/api/v1/connections/sync", null, ct);
        syncResp.EnsureSuccessStatusCode();

        var cardProj = await client.GetFromJsonAsync<JsonElement>("/api/v1/cards/projection?month=2026-03&months=6", ct);
        Assert.Equal("2026-03", cardProj.GetProperty("baseMonth").GetString());
        Assert.Equal(1, cardProj.GetProperty("activeInstallments").GetArrayLength());

        var transfers = await client.GetFromJsonAsync<JsonElement>("/api/v1/transfers", ct);
        Assert.True(transfers.GetProperty("linkedCount").GetInt32() >= 3);

        var subs = await client.GetFromJsonAsync<JsonElement>("/api/v1/planning/subscriptions?month=2026-03", ct);
        Assert.Equal("2026-03", subs.GetProperty("month").GetString());
        Assert.True(subs.GetProperty("activeCount").GetInt32() >= 1);

        var reservePut = await client.PutAsJsonAsync("/api/v1/planning/emergency-reserve", new
        {
            targetMonths = 6,
            createGoalIfMissing = true,
            includeSavingsAccounts = true,
            monthlyContributionCents = 40_000L
        }, ct);
        Assert.Equal(HttpStatusCode.OK, reservePut.StatusCode);
        var reserveJson = await reservePut.Content.ReadFromJsonAsync<JsonElement>(ct);
        Assert.NotEqual(JsonValueKind.Null, reserveJson.GetProperty("linkedGoalId").ValueKind);

        var closing = await client.GetFromJsonAsync<JsonElement>("/api/v1/assistant/monthly-closing?month=2026-03", ct);
        Assert.Equal("2026-03", closing.GetProperty("month").GetString());
        Assert.Contains("Resumo da Toca", closing.GetProperty("summaryText").GetString()!, StringComparison.Ordinal);

        var simResp = await client.PostAsJsonAsync("/api/v1/assistant/simulate-purchase", new
        {
            description = "Geladeira Nova",
            totalAmountCents = 100_000L,
            installments = 3,
            firstChargeMonth = "2026-04"
        }, ct);
        Assert.Equal(HttpStatusCode.OK, simResp.StatusCode);
        var simJson = await simResp.Content.ReadFromJsonAsync<JsonElement>(ct);
        Assert.Equal(100_000L, simJson.GetProperty("exactInstallmentsSumCents").GetInt64());

        var queue = await client.GetFromJsonAsync<JsonElement>("/api/v1/transactions/review-queue", ct);
        var armarinhoGroup = queue.GetProperty("groups").EnumerateArray()
            .First(g => g.GetProperty("merchantNormalized").GetString()!.Contains("armarinho", StringComparison.Ordinal));
        var sampleIds = armarinhoGroup.GetProperty("sampleTransactionIds").EnumerateArray()
            .Select(el => el.GetGuid())
            .ToList();
        Assert.True(sampleIds.Count >= 2);

        foreach (var id in sampleIds.Take(2))
        {
            var adj = await client.PostAsJsonAsync($"/api/v1/transactions/{id}/adjustments", new
            {
                category = "shopping",
                essentiality = "flexible"
            }, ct);
            adj.EnsureSuccessStatusCode();
        }

        var ruleSug = await client.GetFromJsonAsync<JsonElement>("/api/v1/rules/suggestions?minOccurrences=2", ct);
        Assert.True(ruleSug.GetProperty("totalCount").GetInt32() >= 1);

        var applySug = await client.PostAsJsonAsync("/api/v1/rules/suggestions/apply", new
        {
            matchCnpj = "88999000000118",
            merchantNormalized = "armarinho estrela",
            category = "shopping",
            essentiality = "flexible"
        }, ct);
        Assert.Equal(HttpStatusCode.Created, applySug.StatusCode);

        var irpf = await client.GetFromJsonAsync<JsonElement>("/api/v1/irpf/dossier?year=2026", ct);
        Assert.Equal(2026, irpf.GetProperty("year").GetInt32());

        var csvResp = await client.GetAsync("/api/v1/export/irpf.csv?year=2026", ct);
        Assert.Equal(HttpStatusCode.OK, csvResp.StatusCode);

        var unauthHtmlResp = await api.CreateClient().GetAsync("/api/v1/export/irpf.html?year=2026", ct);
        Assert.Equal(HttpStatusCode.Unauthorized, unauthHtmlResp.StatusCode);

        var badYearResp = await client.GetAsync("/api/v1/export/irpf.html?year=1800", ct);
        Assert.Equal(HttpStatusCode.BadRequest, badYearResp.StatusCode);

        var htmlResp = await client.GetAsync("/api/v1/export/irpf.html?year=2026", ct);
        Assert.Equal(HttpStatusCode.OK, htmlResp.StatusCode);
        Assert.True(htmlResp.Headers.TryGetValues("Content-Security-Policy", out var irpfCspValues));
        Assert.Equal(
            "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
            string.Join(", ", irpfCspValues));
        var irpfHtmlBody = await htmlResp.Content.ReadAsStringAsync(ct);
        Assert.Contains(
            "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'\">",
            irpfHtmlBody,
            StringComparison.Ordinal);
    }

    private async Task<HttpClient> CreateAuthenticatedClientAsync(CancellationToken ct)
    {
        var client = api.CreateClient();
        var email = $"ord0002-{Guid.NewGuid():N}@demo.local";
        const string password = "SenhaForte!2026#Test";

        var setupResp = await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName = "Pessoa Demo",
            password
        }, ct);
        setupResp.EnsureSuccessStatusCode();

        var loginResp = await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password }, ct);
        loginResp.EnsureSuccessStatusCode();
        var pendingToken = (await loginResp.Content.ReadFromJsonAsync<JsonElement>(ct))
            .GetProperty("pendingToken").GetString()!;

        var totpSetupResp = await client.PostAsJsonAsync("/api/v1/auth/totp/setup", new { pendingToken }, ct);
        totpSetupResp.EnsureSuccessStatusCode();
        var manualKey = (await totpSetupResp.Content.ReadFromJsonAsync<JsonElement>(ct))
            .GetProperty("manualKey").GetString()!;

        var confirmResp = await client.PostAsJsonAsync("/api/v1/auth/totp/confirm", new
        {
            pendingToken,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey)
        }, ct);
        confirmResp.EnsureSuccessStatusCode();
        var accessToken = (await confirmResp.Content.ReadFromJsonAsync<JsonElement>(ct))
            .GetProperty("accessToken").GetString()!;

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        return client;
    }
}
