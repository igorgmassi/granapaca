namespace GranaPaCa.Modules.Identity.Contracts;

public sealed record HouseholdPrivacyProfile(
    string HouseholdName,
    IReadOnlyList<string> OwnerDisplayNames,
    IReadOnlyList<string> OwnerEmails);

/// <summary>
/// Lists configured household identifiers and non-secret household identity metadata for host and assistant modules.
/// </summary>
public interface IHouseholdDirectory
{
    Task<IReadOnlyList<Guid>> ListHouseholdIdsAsync(CancellationToken cancellationToken = default);

    Task<HouseholdPrivacyProfile?> GetPrivacyProfileAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);
}
