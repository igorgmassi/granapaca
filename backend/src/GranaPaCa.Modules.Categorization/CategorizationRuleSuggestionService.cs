using Dapper;
using GranaPaCa.Modules.Categorization.Contracts;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace GranaPaCa.Modules.Categorization;

internal sealed record ExistingUserRuleMatchCriteria(
    string? MatchCnpj,
    string? MatchMerchantNormalized,
    string? MatchPattern);

internal sealed class CategorizationRuleSuggestionService(
    NpgsqlDataSource dataSource,
    IServiceProvider serviceProvider) : ICategorizationRuleSuggestionService
{
    public async Task<(bool Ok, string? Error, RuleSuggestionsListResponse? Data)> GetRuleSuggestionsAsync(
        Guid householdId,
        int? minOccurrences,
        CancellationToken cancellationToken = default)
    {
        var effectiveMin = minOccurrences ?? 2;
        if (effectiveMin is < 2 or > 20)
        {
            return (false, "O parâmetro minOccurrences deve estar entre 2 e 20.", null);
        }

        var correctionReader = serviceProvider.GetService<IRepeatedCorrectionReader>();
        if (correctionReader is null)
        {
            return (true, null, new RuleSuggestionsListResponse(effectiveMin, 0, []));
        }

        var candidates = await correctionReader.GetRepeatedManualCorrectionsAsync(
            householdId,
            effectiveMin,
            cancellationToken);

        if (candidates.Count == 0)
        {
            return (true, null, new RuleSuggestionsListResponse(effectiveMin, 0, []));
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var existingRules = (await connection.QueryAsync<ExistingUserRuleMatchCriteria>(new CommandDefinition(
            """
            SELECT
                match_cnpj AS MatchCnpj,
                match_merchant_normalized AS MatchMerchantNormalized,
                match_pattern AS MatchPattern
            FROM categorization.rule
            WHERE household_id = @HouseholdId
              AND layer = 'user'
              AND is_active = true
              AND deleted_at IS NULL
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();

        var items = BuildSuggestions(effectiveMin, candidates, existingRules);
        return (true, null, new RuleSuggestionsListResponse(effectiveMin, items.Count, items));
    }

    internal static IReadOnlyList<RuleSuggestionItemDto> BuildSuggestions(
        int minOccurrences,
        IReadOnlyList<RepeatedManualCorrectionCandidate> candidates,
        IReadOnlyList<ExistingUserRuleMatchCriteria> existingUserRules)
    {
        var suggestions = new List<RuleSuggestionItemDto>();
        var seenKeys = new HashSet<string>(StringComparer.Ordinal);

        foreach (var candidate in candidates
            .Where(c => c.ManualCorrectionsCount >= minOccurrences)
            .OrderByDescending(c => c.ManualCorrectionsCount)
            .ThenByDescending(c => c.MatchingTransactionsCount)
            .ThenBy(c => c.MerchantNormalized, StringComparer.Ordinal))
        {
            var normalizedCnpj = MerchantNormalizer.NormalizeCnpj(candidate.MatchCnpj);
            var normalizedMerchant = string.IsNullOrWhiteSpace(candidate.MerchantNormalized)
                ? null
                : MerchantNormalizer.NormalizeDescription(candidate.MerchantNormalized);

            if (string.IsNullOrEmpty(normalizedMerchant))
            {
                normalizedMerchant = null;
            }

            if (normalizedCnpj is null && normalizedMerchant is null)
            {
                continue;
            }

            if (candidate.Category is null && candidate.Essentiality is null && string.IsNullOrWhiteSpace(candidate.Brand))
            {
                continue;
            }

            if (IsCoveredByExistingUserRule(normalizedCnpj, normalizedMerchant, existingUserRules))
            {
                continue;
            }

            var suggestionKey = normalizedCnpj is not null
                ? $"cnpj:{normalizedCnpj}"
                : $"merchant:{normalizedMerchant}";

            if (!seenKeys.Add(suggestionKey))
            {
                continue;
            }

            var targetDisplay = !string.IsNullOrWhiteSpace(normalizedMerchant)
                ? normalizedMerchant
                : $"CNPJ {normalizedCnpj}";
            var rawName = $"Regra para {targetDisplay}";
            var suggestedName = rawName.Length <= 120 ? rawName : rawName[..120];
            var categoryLabel = TaxonomyConstants.GetCategoryLabel(candidate.Category);

            var classificationLabel = categoryLabel is not null && candidate.Essentiality is not null
                ? $"{categoryLabel} ({candidate.Essentiality})"
                : categoryLabel ?? candidate.Essentiality ?? candidate.Brand ?? "personalizada";

            var explanation =
                $"Você ajustou manualmente {candidate.ManualCorrectionsCount} transações semelhantes para {classificationLabel}. " +
                $"Criar uma regra automatizará os próximos lançamentos ({candidate.MatchingTransactionsCount} transações correspondentes no histórico).";

            suggestions.Add(new RuleSuggestionItemDto(
                suggestionKey,
                suggestedName,
                normalizedCnpj,
                normalizedMerchant,
                candidate.Category,
                categoryLabel,
                candidate.Essentiality,
                string.IsNullOrWhiteSpace(candidate.Brand) ? null : candidate.Brand.Trim(),
                candidate.ManualCorrectionsCount,
                Math.Max(candidate.ManualCorrectionsCount, candidate.MatchingTransactionsCount),
                candidate.SampleTransactionIds.Take(5).ToList(),
                explanation));
        }

        return suggestions;
    }

    internal static bool IsCoveredByExistingUserRule(
        string? normalizedCnpj,
        string? normalizedMerchant,
        IReadOnlyList<ExistingUserRuleMatchCriteria> existingUserRules)
    {
        foreach (var rule in existingUserRules)
        {
            if (normalizedCnpj is not null &&
                !string.IsNullOrWhiteSpace(rule.MatchCnpj) &&
                string.Equals(MerchantNormalizer.NormalizeCnpj(rule.MatchCnpj), normalizedCnpj, StringComparison.Ordinal))
            {
                return true;
            }

            if (normalizedMerchant is not null &&
                !string.IsNullOrWhiteSpace(rule.MatchMerchantNormalized) &&
                string.Equals(
                    MerchantNormalizer.NormalizeDescription(rule.MatchMerchantNormalized),
                    normalizedMerchant,
                    StringComparison.Ordinal))
            {
                return true;
            }

            if (normalizedMerchant is not null && !string.IsNullOrWhiteSpace(rule.MatchPattern))
            {
                var terms = rule.MatchPattern.Split('|', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
                foreach (var term in terms)
                {
                    if (term.StartsWith("category:", StringComparison.OrdinalIgnoreCase) ||
                        term.StartsWith("categories:", StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    var normTerm = MerchantNormalizer.NormalizeDescription(term);
                    if (!string.IsNullOrEmpty(normTerm) &&
                        normalizedMerchant.Contains(normTerm, StringComparison.Ordinal))
                    {
                        return true;
                    }
                }
            }
        }

        return false;
    }
}
