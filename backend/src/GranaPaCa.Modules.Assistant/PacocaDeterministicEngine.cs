using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using GranaPaCa.Modules.Banking.Contracts;

namespace GranaPaCa.Modules.Assistant;

internal static partial class PacocaDeterministicEngine
{
    public static readonly HashSet<string> AllowedCategories = new(StringComparer.Ordinal)
    {
        "housing",
        "food",
        "transport",
        "health",
        "education",
        "leisure",
        "shopping",
        "services",
        "other"
    };

    public static readonly HashSet<string> AllowedEssentialities = new(StringComparer.Ordinal)
    {
        "essential",
        "important",
        "flexible"
    };

    public static MonthlyClosingResponse BuildMonthlyClosing(
        DateOnly monthStart,
        BankingMonthMetrics current,
        IReadOnlyList<BankingMonthMetrics> priorMonths)
    {
        var monthLabel = monthStart.ToString("yyyy-MM", CultureInfo.InvariantCulture);
        var activePrior = priorMonths
            .Where(m => m.SpentCents > 0 || m.ReceivedCents > 0)
            .ToList();

        var baselineCount = activePrior.Count;
        var avgSpent = baselineCount > 0
            ? RoundAverage(activePrior.Select(m => m.SpentCents))
            : 0L;
        var avgReceived = baselineCount > 0
            ? RoundAverage(activePrior.Select(m => m.ReceivedCents))
            : 0L;
        var avgLeftover = baselineCount > 0
            ? RoundAverage(activePrior.Select(m => m.LeftoverCents))
            : 0L;

        var spentVsAvgDelta = baselineCount > 0 ? SafeSubtract(current.SpentCents, avgSpent) : 0L;
        var spentVsAvgPct = avgSpent > 0
            ? Math.Round(spentVsAvgDelta * 100m / avgSpent, 2, MidpointRounding.AwayFromZero)
            : 0m;

        var needsCents = Math.Max(0L, current.EssentialSpentCents);
        var wantsCents = Math.Max(0L, SafeAdd(current.ImportantSpentCents, current.FlexibleSpentCents));
        var savingsCents = Math.Max(0L, current.LeftoverCents);
        var base503020 = current.ReceivedCents > 0
            ? current.ReceivedCents
            : SafeAdd(SafeAdd(needsCents, wantsCents), savingsCents);

        var needsPct = base503020 > 0
            ? Math.Round(needsCents * 100m / base503020, 2, MidpointRounding.AwayFromZero)
            : 0m;
        var wantsPct = base503020 > 0
            ? Math.Round(wantsCents * 100m / base503020, 2, MidpointRounding.AwayFromZero)
            : 0m;
        var savingsPct = base503020 > 0
            ? Math.Round(savingsCents * 100m / base503020, 2, MidpointRounding.AwayFromZero)
            : 0m;

        var rule503020 = new MonthlyClosingRule503020Dto(
            needsCents,
            wantsCents,
            savingsCents,
            needsPct,
            wantsPct,
            savingsPct,
            Math.Round(needsPct - 50m, 2, MidpointRounding.AwayFromZero),
            Math.Round(wantsPct - 30m, 2, MidpointRounding.AwayFromZero),
            Math.Round(savingsPct - 20m, 2, MidpointRounding.AwayFromZero));

        var allCategories = current.SpentByCategoryCents.Keys
            .Union(activePrior.SelectMany(p => p.SpentByCategoryCents.Keys), StringComparer.Ordinal)
            .Distinct(StringComparer.Ordinal)
            .ToList();

        var categoryVariances = new List<MonthlyClosingCategoryVarianceDto>(allCategories.Count);
        foreach (var cat in allCategories)
        {
            var currCat = current.SpentByCategoryCents.GetValueOrDefault(cat, 0L);
            var avgCat = baselineCount > 0
                ? RoundAverage(activePrior.Select(p => p.SpentByCategoryCents.GetValueOrDefault(cat, 0L)))
                : 0L;

            if (currCat <= 0 && avgCat <= 0)
            {
                continue;
            }

            var delta = baselineCount > 0 ? SafeSubtract(currCat, avgCat) : 0L;
            var deltaPct = avgCat > 0
                ? Math.Round(delta * 100m / avgCat, 2, MidpointRounding.AwayFromZero)
                : (currCat > 0 && baselineCount > 0 ? 100m : 0m);

            categoryVariances.Add(new MonthlyClosingCategoryVarianceDto(
                cat,
                AssistantFormatting.GetCategoryLabel(cat),
                currCat,
                avgCat,
                delta,
                deltaPct));
        }

        categoryVariances = categoryVariances
            .OrderByDescending(v => SafeAbs(v.DeltaCents))
            .ThenByDescending(v => v.MonthSpentCents)
            .ThenBy(v => v.Category, StringComparer.Ordinal)
            .ToList();

        var cited = new List<CitedNumberDto>
        {
            Cite($"Receitas ({monthLabel})", current.ReceivedCents),
            Cite($"Gastos ({monthLabel})", current.SpentCents),
            Cite($"Sobra ({monthLabel})", current.LeftoverCents)
        };

        if (baselineCount > 0)
        {
            cited.Add(Cite($"Média de gastos ({baselineCount}m)", avgSpent));
        }

        var highlights = new List<string>();
        if (baselineCount > 0 && avgSpent > 0)
        {
            if (spentVsAvgDelta > 0)
            {
                highlights.Add($"Gastos ficaram {FormatPercentPtBr(Math.Abs(spentVsAvgPct))}% acima da média recente ({AssistantFormatting.FormatBrl(avgSpent)}).");
            }
            else if (spentVsAvgDelta < 0)
            {
                highlights.Add($"Gastos ficaram {FormatPercentPtBr(Math.Abs(spentVsAvgPct))}% abaixo da média recente ({AssistantFormatting.FormatBrl(avgSpent)}).");
            }
            else
            {
                highlights.Add("Gastos ficaram exatamente alinhados com a média dos meses anteriores.");
            }
        }
        else
        {
            highlights.Add("Ainda não há meses anteriores suficientes para comparar com a média histórica.");
        }

        if (base503020 > 0)
        {
            if (savingsPct >= 20m)
            {
                highlights.Add($"Poupança/sobra atingiu {FormatPercentPtBr(savingsPct)}% da renda (meta de 20% cumprida).");
            }
            else
            {
                highlights.Add($"Poupança/sobra ficou em {FormatPercentPtBr(savingsPct)}% da renda (abaixo da referência de 20%).");
            }

            if (needsPct > 50m)
            {
                highlights.Add($"Gastos essenciais representaram {FormatPercentPtBr(needsPct)}% (acima da referência de 50%).");
            }
        }

        var topVariance = categoryVariances.FirstOrDefault(v => v.DeltaCents != 0);
        if (topVariance is not null)
        {
            cited.Add(Cite($"{topVariance.CategoryLabel} ({monthLabel})", topVariance.MonthSpentCents));
            var verb = topVariance.DeltaCents > 0 ? "subiu" : "caiu";
            highlights.Add($"{topVariance.CategoryLabel} {verb} {AssistantFormatting.FormatBrl(SafeAbs(topVariance.DeltaCents))} frente à média recente.");
        }

        var summarySb = new StringBuilder();
        summarySb.Append(
            $"Resumo da Toca ({monthLabel}): você recebeu {AssistantFormatting.FormatBrl(current.ReceivedCents)} " +
            $"e gastou {AssistantFormatting.FormatBrl(current.SpentCents)}, fechando com sobra de {AssistantFormatting.FormatBrl(current.LeftoverCents)}.");

        if (baselineCount > 0)
        {
            var dir = spentVsAvgDelta >= 0 ? "acima" : "abaixo";
            summarySb.Append(
                $" Na comparação com a média dos {baselineCount} mês(es) anterior(es) ({AssistantFormatting.FormatBrl(avgSpent)}), " +
                $"os gastos ficaram {AssistantFormatting.FormatBrl(SafeAbs(spentVsAvgDelta))} {dir} ({FormatPercentPtBr(Math.Abs(spentVsAvgPct))}%).");
        }

        if (base503020 > 0)
        {
            summarySb.Append(
                $" Na regra 50/30/20: Essenciais {FormatPercentPtBr(needsPct)}%, Desejos {FormatPercentPtBr(wantsPct)}% e Poupança/sobra {FormatPercentPtBr(savingsPct)}%.");
        }

        return new MonthlyClosingResponse(
            monthLabel,
            current.SpentCents,
            current.ReceivedCents,
            current.LeftoverCents,
            avgSpent,
            avgReceived,
            avgLeftover,
            baselineCount,
            spentVsAvgDelta,
            spentVsAvgPct,
            rule503020,
            categoryVariances,
            summarySb.ToString(),
            highlights,
            cited);
    }

    public static IReadOnlyList<long> DistributeInstallmentsExact(long totalAmountCents, int installments)
    {
        if (totalAmountCents <= 0)
        {
            throw new ArgumentOutOfRangeException(nameof(totalAmountCents));
        }

        if (installments is < 1 or > 48)
        {
            throw new ArgumentOutOfRangeException(nameof(installments));
        }

        var basePart = totalAmountCents / installments;
        var remainder = (int)(totalAmountCents % installments);
        var parts = new long[installments];

        for (var i = 0; i < installments; i++)
        {
            parts[i] = i < remainder ? basePart + 1 : basePart;
        }

        return parts;
    }

    public static PurchaseSimulationResponse SimulatePurchase(
        string description,
        long totalAmountCents,
        int installments,
        DateOnly firstChargeMonth,
        long estimatedMonthlyIncomeCents,
        long baselineMonthlyExpensesCents,
        IReadOnlyDictionary<string, long> existingCardCommitmentsByMonth,
        long activeGoalsMonthlyCommitmentCents,
        long? categoryBudgetLimitCents,
        long baselineCategorySpentCents)
    {
        var cleanDescription = string.IsNullOrWhiteSpace(description) ? "Compra simulada" : description.Trim();
        var normalizedFirstMonth = new DateOnly(firstChargeMonth.Year, firstChargeMonth.Month, 1);
        var firstChargeMonthLabel = normalizedFirstMonth.ToString("yyyy-MM", CultureInfo.InvariantCulture);

        var eval = EvaluateInstallmentOption(
            totalAmountCents,
            installments,
            normalizedFirstMonth,
            estimatedMonthlyIncomeCents,
            baselineMonthlyExpensesCents,
            existingCardCommitmentsByMonth,
            activeGoalsMonthlyCommitmentCents,
            categoryBudgetLimitCents,
            baselineCategorySpentCents);

        int? recommendedInstallments = eval.Verdict == "fits" ? installments : null;
        if (recommendedInstallments is null)
        {
            int? firstTight = null;
            for (var candidate = Math.Max(2, installments + 1); candidate <= 24; candidate++)
            {
                var candidateEval = EvaluateInstallmentOption(
                    totalAmountCents,
                    candidate,
                    normalizedFirstMonth,
                    estimatedMonthlyIncomeCents,
                    baselineMonthlyExpensesCents,
                    existingCardCommitmentsByMonth,
                    activeGoalsMonthlyCommitmentCents,
                    categoryBudgetLimitCents,
                    baselineCategorySpentCents);

                if (candidateEval.Verdict == "fits")
                {
                    recommendedInstallments = candidate;
                    break;
                }

                if (firstTight is null && eval.Verdict == "does_not_fit" && candidateEval.Verdict == "tight")
                {
                    firstTight = candidate;
                }
            }

            recommendedInstallments ??= firstTight;
        }

        var freeMonthlySavingsCapacity = Math.Max(
            0L,
            SafeSubtract(
                SafeSubtract(estimatedMonthlyIncomeCents, baselineMonthlyExpensesCents),
                activeGoalsMonthlyCommitmentCents));

        int? monthsToSaveInCash = freeMonthlySavingsCapacity > 0
            ? (int)Math.Ceiling((decimal)totalAmountCents / freeMonthlySavingsCapacity)
            : null;

        var verdictLabel = eval.Verdict switch
        {
            "fits" => "Cabe no bolso com folga",
            "tight" => "Cabe apertado (impacta metas ou orçamento)",
            _ => "Não cabe no fluxo mensal projetado"
        };

        var minLeftoverAfter = eval.Timeline.Min(m => m.ProjectedLeftoverAfterPurchaseCents);
        var minFreeAfterGoals = eval.Timeline.Min(m => m.ProjectedFreeAfterGoalsCents);

        var cited = new List<CitedNumberDto>
        {
            Cite("Valor total simulado", totalAmountCents),
            Cite(installments == 1 ? "Parcela à vista" : $"1ª parcela ({installments}x)", eval.FirstInstallmentCents),
            Cite("Renda mensal estimada", estimatedMonthlyIncomeCents),
            Cite("Menor sobra mensal após compra", minLeftoverAfter)
        };

        if (activeGoalsMonthlyCommitmentCents > 0)
        {
            cited.Add(Cite("Compromisso mensal com metas", activeGoalsMonthlyCommitmentCents));
        }

        var summarySb = new StringBuilder();
        var planText = installments == 1
            ? $"à vista por {AssistantFormatting.FormatBrl(totalAmountCents)}"
            : $"em {installments}x de {AssistantFormatting.FormatBrl(eval.StandardInstallmentCents)} (total {AssistantFormatting.FormatBrl(totalAmountCents)})";

        summarySb.Append($"Simulação \"{cleanDescription}\" ({planText}): {verdictLabel}. ");

        if (eval.Verdict == "fits")
        {
            summarySb.Append(
                $"Mesmo após despesas regulares, faturas futuras e metas ({AssistantFormatting.FormatBrl(activeGoalsMonthlyCommitmentCents)}/mês), " +
                $"resta folga mínima de {AssistantFormatting.FormatBrl(minFreeAfterGoals)} nos meses simulados.");
        }
        else if (eval.Verdict == "tight")
        {
            summarySb.Append(
                $"O saldo mensal continua positivo (mínimo {AssistantFormatting.FormatBrl(minLeftoverAfter)}), " +
                "mas comprime a reserva destinada às metas ativas ou supera o orçamento da categoria.");
            if (recommendedInstallments.HasValue && recommendedInstallments.Value > installments)
            {
                summarySb.Append($" Em {recommendedInstallments.Value}x a compra passaria a caber com folga.");
            }
        }
        else
        {
            summarySb.Append(
                $"O fluxo projetado ficaria negativo (pior mês: {AssistantFormatting.FormatBrl(minLeftoverAfter)}).");
            if (recommendedInstallments.HasValue)
            {
                summarySb.Append($" Considere parcelar em {recommendedInstallments.Value}x");
                if (monthsToSaveInCash.HasValue)
                {
                    summarySb.Append($" ou juntar por {monthsToSaveInCash.Value} mês(es) para comprar à vista.");
                }
                else
                {
                    summarySb.Append('.');
                }
            }
            else if (monthsToSaveInCash.HasValue)
            {
                summarySb.Append($" Juntando a folga atual, você compraria à vista em cerca de {monthsToSaveInCash.Value} mês(es).");
            }
        }

        return new PurchaseSimulationResponse(
            cleanDescription,
            totalAmountCents,
            installments,
            eval.FirstInstallmentCents,
            eval.StandardInstallmentCents,
            eval.ExactSumCents,
            firstChargeMonthLabel,
            eval.Verdict,
            verdictLabel,
            summarySb.ToString(),
            estimatedMonthlyIncomeCents,
            baselineMonthlyExpensesCents,
            activeGoalsMonthlyCommitmentCents,
            categoryBudgetLimitCents,
            eval.ExceedsCategoryBudget,
            recommendedInstallments,
            monthsToSaveInCash,
            eval.Timeline,
            cited);
    }

    public static bool TryParsePurchaseQuestion(
        string userMessage,
        out string description,
        out long totalAmountCents,
        out int installments)
    {
        description = "Compra simulada";
        totalAmountCents = 0;
        installments = 1;

        if (string.IsNullOrWhiteSpace(userMessage))
        {
            return false;
        }

        var installmentsMatch = InstallmentsInTextRegex().Match(userMessage);
        if (installmentsMatch.Success &&
            int.TryParse(installmentsMatch.Groups[1].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsedInst) &&
            parsedInst is >= 1 and <= 48)
        {
            installments = parsedInst;
        }

        var cleanedForAmount = installmentsMatch.Success
            ? userMessage.Remove(installmentsMatch.Index, installmentsMatch.Length)
            : userMessage;

        if (!TryExtractAmountText(cleanedForAmount, out var amountText) ||
            !TryParseBrlTextToCents(amountText, out totalAmountCents) ||
            totalAmountCents <= 0)
        {
            return false;
        }

        var itemMatch = ItemDescriptionRegex().Match(userMessage);
        if (itemMatch.Success)
        {
            var candidateDesc = itemMatch.Groups[1].Value.Trim();
            if (candidateDesc.Length is >= 2 and <= 80)
            {
                description = candidateDesc;
            }
        }

        return true;
    }

    private static (
        string Verdict,
        long FirstInstallmentCents,
        long StandardInstallmentCents,
        long ExactSumCents,
        bool ExceedsCategoryBudget,
        IReadOnlyList<SimulatedPurchaseMonthDto> Timeline) EvaluateInstallmentOption(
        long totalAmountCents,
        int installments,
        DateOnly firstMonth,
        long estimatedMonthlyIncomeCents,
        long baselineMonthlyExpensesCents,
        IReadOnlyDictionary<string, long> existingCardCommitmentsByMonth,
        long activeGoalsMonthlyCommitmentCents,
        long? categoryBudgetLimitCents,
        long baselineCategorySpentCents)
    {
        var parts = DistributeInstallmentsExact(totalAmountCents, installments);
        var timeline = new List<SimulatedPurchaseMonthDto>(installments);
        var anyNegativeLeftover = estimatedMonthlyIncomeCents <= 0;
        var anyNegativeAfterGoals = false;
        var anyBudgetExceeded = false;
        long exactSum = 0;

        for (var i = 0; i < installments; i++)
        {
            var monthDate = firstMonth.AddMonths(i);
            var monthLabel = monthDate.ToString("yyyy-MM", CultureInfo.InvariantCulture);
            var partCents = parts[i];
            exactSum = SafeAdd(exactSum, partCents);

            var existingCard = Math.Max(0L, existingCardCommitmentsByMonth.GetValueOrDefault(monthLabel, 0L));
            var leftoverBefore = SafeSubtract(SafeSubtract(estimatedMonthlyIncomeCents, baselineMonthlyExpensesCents), existingCard);
            var leftoverAfter = SafeSubtract(leftoverBefore, partCents);
            var freeAfterGoals = SafeSubtract(leftoverAfter, activeGoalsMonthlyCommitmentCents);
            var exceedsBudget = categoryBudgetLimitCents.HasValue &&
                                SafeAdd(baselineCategorySpentCents, partCents) > categoryBudgetLimitCents.Value;

            if (leftoverAfter < 0)
            {
                anyNegativeLeftover = true;
            }

            if (freeAfterGoals < 0)
            {
                anyNegativeAfterGoals = true;
            }

            if (exceedsBudget)
            {
                anyBudgetExceeded = true;
            }

            timeline.Add(new SimulatedPurchaseMonthDto(
                monthLabel,
                i + 1,
                partCents,
                existingCard,
                leftoverBefore,
                leftoverAfter,
                freeAfterGoals,
                exceedsBudget));
        }

        var verdict = anyNegativeLeftover
            ? "does_not_fit"
            : (anyNegativeAfterGoals || anyBudgetExceeded)
                ? "tight"
                : "fits";

        return (
            verdict,
            parts[0],
            parts[^1],
            exactSum,
            anyBudgetExceeded,
            timeline);
    }

    private static bool TryExtractAmountText(string text, out string amountText)
    {
        foreach (var regex in new[] { CurrencySymbolAmountRegex(), PricePrepositionAmountRegex(), ReaisSuffixAmountRegex() })
        {
            var match = regex.Match(text);
            if (match.Success)
            {
                amountText = match.Groups[1].Value;
                return true;
            }
        }

        var loose = LooseNumberRegex().Matches(text);
        if (loose.Count > 0)
        {
            amountText = loose[^1].Groups[1].Value;
            return true;
        }

        amountText = string.Empty;
        return false;
    }

    private static bool TryParseBrlTextToCents(string raw, out long cents)
    {
        cents = 0;
        var trimmed = raw.Trim();
        if (trimmed.Length == 0)
        {
            return false;
        }

        string normalized;
        if (trimmed.Contains(',', StringComparison.Ordinal))
        {
            normalized = trimmed.Replace(".", string.Empty, StringComparison.Ordinal).Replace(',', '.');
        }
        else if (ThousandGroupsRegex().IsMatch(trimmed))
        {
            normalized = trimmed.Replace(".", string.Empty, StringComparison.Ordinal);
        }
        else
        {
            normalized = trimmed;
        }

        if (!decimal.TryParse(normalized, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var dec) ||
            dec <= 0 ||
            dec > 100_000_000m)
        {
            return false;
        }

        cents = decimal.ToInt64(Math.Round(dec * 100m, 0, MidpointRounding.AwayFromZero));
        return cents > 0;
    }

    private static CitedNumberDto Cite(string label, long cents) =>
        new(label, cents, AssistantFormatting.FormatBrl(cents));

    private static string FormatPercentPtBr(decimal value) =>
        value.ToString("0.0", CultureInfo.InvariantCulture).Replace('.', ',');

    private static long RoundAverage(IEnumerable<long> values)
    {
        var list = values.ToList();
        if (list.Count == 0)
        {
            return 0;
        }

        var avg = list.Average(v => (decimal)v);
        return decimal.ToInt64(Math.Round(avg, 0, MidpointRounding.AwayFromZero));
    }

    private static long SafeAbs(long value) =>
        value == long.MinValue ? long.MaxValue : Math.Abs(value);

    private static long SafeAdd(long a, long b)
    {
        try
        {
            return checked(a + b);
        }
        catch (OverflowException)
        {
            return b >= 0 ? long.MaxValue : long.MinValue;
        }
    }

    private static long SafeSubtract(long a, long b)
    {
        try
        {
            return checked(a - b);
        }
        catch (OverflowException)
        {
            return b < 0 ? long.MaxValue : long.MinValue;
        }
    }

    [GeneratedRegex(@"(?:em\s+)?(\d{1,2})\s*(?:x|vezes|parcelas?)\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex InstallmentsInTextRegex();

    [GeneratedRegex(@"R\$\s*(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex CurrencySymbolAmountRegex();

    [GeneratedRegex(@"\b(?:de|por|custando|valor(?:\s+de)?)\s+(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)(?!\s*(?:x|vezes|parcelas?)\b)", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex PricePrepositionAmountRegex();

    [GeneratedRegex(@"(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)\s*reais\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex ReaisSuffixAmountRegex();

    [GeneratedRegex(@"(?<![\w.,])(\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?|\d+(?:[.,]\d{1,2})?)(?!\w)", RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex LooseNumberRegex();

    [GeneratedRegex(@"^\d{1,3}(?:\.\d{3})+$", RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex ThousandGroupsRegex();

    [GeneratedRegex(@"comprar\s+(?:um(?:a)?\s+)?([a-zA-ZÀ-ÿ0-9\s\-]{2,60}?)\s+(?:de|por)\b", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex ItemDescriptionRegex();
}
