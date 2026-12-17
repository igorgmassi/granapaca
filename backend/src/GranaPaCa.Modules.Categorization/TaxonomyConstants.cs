namespace GranaPaCa.Modules.Categorization;

internal static class TaxonomyConstants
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

    public static readonly IReadOnlyDictionary<string, string> CategoryLabels =
        new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["housing"] = "Moradia",
            ["food"] = "Alimentação",
            ["transport"] = "Transporte",
            ["health"] = "Saúde",
            ["education"] = "Educação",
            ["leisure"] = "Lazer",
            ["shopping"] = "Compras",
            ["services"] = "Serviços e assinaturas",
            ["other"] = "Outros",
            ["uncategorized"] = "Sem categoria"
        };

    public static string? GetCategoryLabel(string? category) =>
        category is null
            ? null
            : CategoryLabels.TryGetValue(category, out var label) ? label : category;

    public static bool TryNormalizeCategory(string? value, out string? normalized)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            normalized = null;
            return true;
        }

        var candidate = value.Trim().ToLowerInvariant();
        if (AllowedCategories.Contains(candidate))
        {
            normalized = candidate;
            return true;
        }

        normalized = null;
        return false;
    }

    public static bool TryNormalizeEssentiality(string? value, out string? normalized)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            normalized = null;
            return true;
        }

        var candidate = value.Trim().ToLowerInvariant();
        if (AllowedEssentialities.Contains(candidate))
        {
            normalized = candidate;
            return true;
        }

        normalized = null;
        return false;
    }
}
