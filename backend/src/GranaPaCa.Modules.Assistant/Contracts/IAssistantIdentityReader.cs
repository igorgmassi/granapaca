namespace GranaPaCa.Modules.Assistant.Contracts;

public sealed record AssistantPrivacyIdentity(
    string HouseholdName,
    IReadOnlyList<string> OwnerDisplayNames,
    IReadOnlyList<string> OwnerEmails);

/// <summary>
/// Supplies household and owner display names/emails so Assistant can pseudonymize them before external AI calls.
/// </summary>
public interface IAssistantIdentityReader
{
    Task<AssistantPrivacyIdentity?> GetIdentityAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);
}
