using GranaPaCa.Modules.Assistant.Contracts;
using GranaPaCa.Modules.Identity.Contracts;

namespace GranaPaCa.Api;

internal sealed class HouseholdIdentityReaderAdapter(IHouseholdDirectory householdDirectory) : IAssistantIdentityReader
{
    public async Task<AssistantPrivacyIdentity?> GetIdentityAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        var profile = await householdDirectory.GetPrivacyProfileAsync(householdId, cancellationToken);
        return profile is null
            ? null
            : new AssistantPrivacyIdentity(
                profile.HouseholdName,
                profile.OwnerDisplayNames,
                profile.OwnerEmails);
    }
}
