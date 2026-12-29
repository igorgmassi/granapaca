using System.Reflection;
using GranaPaCa.Modules.Assistant;
using GranaPaCa.Modules.Banking;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Categorization;
using GranaPaCa.Modules.Planning;
using GranaPaCa.Modules.Planning.Contracts;

namespace GranaPaCa.Tests;

public sealed class ServicesCategoryLabelTests
{
    private const string ExpectedLabel = "Assinaturas e serviços";
    private const string LegacyLabel = "Serviços e assinaturas";

    [Fact]
    public void Category_label_dictionaries_use_standardized_services_label()
    {
        Assert.Equal(ExpectedLabel, AssistantFormatting.CategoryLabels["services"]);
        Assert.Equal(ExpectedLabel, AssistantFormatting.GetCategoryLabel("services"));

        Assert.Equal(ExpectedLabel, BankingTaxonomy.CategoryLabels["services"]);

        Assert.Equal(ExpectedLabel, TaxonomyConstants.CategoryLabels["services"]);
        Assert.Equal(ExpectedLabel, TaxonomyConstants.GetCategoryLabel("services"));

        Assert.Equal(ExpectedLabel, PlanningFormatting.CategoryLabels["services"]);
        Assert.Equal(ExpectedLabel, PlanningFormatting.GetCategoryLabel("services"));
    }

    [Fact]
    public void Categorization_system_dictionary_uses_standardized_services_label()
    {
        var field = typeof(CategorizationEngine).GetField(
            "SystemDictionary",
            BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(field);

        var entries = ((System.Collections.IEnumerable)field.GetValue(null)!).Cast<object>().ToList();
        var servicesEntries = entries
            .Where(entry => string.Equals(
                (string?)entry.GetType().GetProperty("Category")?.GetValue(entry),
                "services",
                StringComparison.Ordinal))
            .ToList();

        Assert.Equal(2, servicesEntries.Count);

        foreach (var entry in servicesEntries)
        {
            var explanation = (string?)entry.GetType().GetProperty("Explanation")?.GetValue(entry);
            Assert.NotNull(explanation);
            Assert.Contains(ExpectedLabel, explanation, StringComparison.Ordinal);
            Assert.DoesNotContain(LegacyLabel, explanation, StringComparison.Ordinal);
        }
    }

    [Fact]
    public void Assistant_deterministic_answer_cites_standardized_services_label()
    {
        var method = typeof(AssistantService).GetMethod(
            "BuildDeterministicAnswer",
            BindingFlags.NonPublic | BindingFlags.Static);
        Assert.NotNull(method);

        var metrics = new BankingMonthMetrics(
            Month: "2026-03",
            BalanceCents: 100_000,
            SpentCents: 20_000,
            ReceivedCents: 120_000,
            LeftoverCents: 100_000,
            CardBillCents: 0,
            EssentialSpentCents: 10_000,
            ImportantSpentCents: 0,
            FlexibleSpentCents: 10_000,
            RecurringSpentCents: 15_000,
            AtypicalSpentCents: 0,
            SpentByCategoryCents: new Dictionary<string, long>(StringComparer.Ordinal)
            {
                ["services"] = 15_000
            },
            DailySpendingCents: new Dictionary<DateOnly, long>());

        var emptyMetrics = new BankingMonthMetrics(
            Month: "2026-02",
            BalanceCents: 0,
            SpentCents: 0,
            ReceivedCents: 0,
            LeftoverCents: 0,
            CardBillCents: 0,
            EssentialSpentCents: 0,
            ImportantSpentCents: 0,
            FlexibleSpentCents: 0,
            RecurringSpentCents: 0,
            AtypicalSpentCents: 0,
            SpentByCategoryCents: new Dictionary<string, long>(StringComparer.Ordinal),
            DailySpendingCents: new Dictionary<DateOnly, long>());

        var planning = new PlanningSnapshot(
            Month: "2026-03",
            ProjectedMonthEndSpentCents: 20_000,
            NeedsCents: 10_000,
            WantsCents: 10_000,
            SavingsCents: 100_000,
            ActiveBudgetsCount: 0,
            ActiveGoalsCount: 0,
            DetectedSubscriptionsCount: 2);

        var rawResult = method.Invoke(null,
        [
            "Quais são minhas assinaturas em março?",
            new DateOnly(2026, 3, 1),
            "2026-03",
            metrics,
            emptyMetrics,
            Array.Empty<BankingTransactionFact>(),
            Array.Empty<BankingTransactionFact>(),
            planning
        ]);
        Assert.NotNull(rawResult);

        var tuple = ((string Answer, IReadOnlyList<CitedNumberDto> NumbersCited))rawResult;
        Assert.Contains($"Na categoria {ExpectedLabel},", tuple.Answer, StringComparison.Ordinal);
        Assert.DoesNotContain(LegacyLabel, tuple.Answer, StringComparison.Ordinal);
        Assert.Contains(
            tuple.NumbersCited,
            item => string.Equals(item.Label, $"{ExpectedLabel} (2026-03)", StringComparison.Ordinal));
    }

    [Theory]
    [InlineData("me avise quando assinaturas e servicos passar de R$ 200")]
    [InlineData("me avise quando Assinaturas e serviços passar de R$ 200")]
    [InlineData("me avise quando servicos e assinaturas passar de R$ 200")]
    [InlineData("me avise quando Serviços e assinaturas passar de R$ 200")]
    public void Spending_alert_parser_accepts_standardized_and_legacy_services_aliases(string expression)
    {
        var ok = SpendingAlertExpressionParser.TryParse(expression, out var parsed);
        Assert.True(ok);
        Assert.NotNull(parsed);
        Assert.Equal("services", parsed.Category);
        Assert.Null(parsed.MerchantKeyword);
        Assert.Equal(20_000L, parsed.LimitCents);
    }
}
