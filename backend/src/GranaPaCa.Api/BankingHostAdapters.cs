using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Identity.Contracts;
using GranaPaCa.Modules.Planning.Contracts;
using GranaPaCa.Modules.Receipts.Contracts;
using Npgsql;

namespace GranaPaCa.Api;

internal sealed class PostSyncAlertEvaluatorAdapter(IPlanningAlertEvaluator planningAlertEvaluator)
    : IPostSyncAlertEvaluator
{
    public Task EvaluateHouseholdAlertsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default) =>
        planningAlertEvaluator.EvaluateCurrentMonthAlertsAsync(householdId, cancellationToken);
}

internal sealed class HouseholdExistenceGuardAdapter(IHouseholdDirectory householdDirectory)
    : IHouseholdExistenceGuard
{
    public async Task<bool> HouseholdExistsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        var profile = await householdDirectory.GetPrivacyProfileAsync(householdId, cancellationToken);
        return profile is not null;
    }
}

internal sealed class BackupSupplementalReaderAdapter(
    IPlanningBackupReader planningBackupReader,
    IReceiptsBackupReader receiptsBackupReader)
    : IBackupSupplementalReader
{
    public async Task<BackupSupplementalData> GetSupplementalDataAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default)
    {
        var planning = await planningBackupReader.GetBackupDataAsync(
            householdId,
            connection,
            transaction,
            cancellationToken);

        var receiptsConsent = await receiptsBackupReader.GetConsentSnapshotAsync(
            householdId,
            connection,
            transaction,
            cancellationToken);

        return new BackupSupplementalData(
            planning.Budgets
                .Select(b => new BackupBudgetItem(
                    b.Id,
                    b.Category,
                    b.MonthLimitCents,
                    b.AlertThresholdPercent,
                    b.IsActive,
                    b.CreatedAt,
                    b.UpdatedAt))
                .ToList(),
            planning.Goals
                .Select(g => new BackupGoalItem(
                    g.Id,
                    g.Name,
                    g.TargetCents,
                    g.CurrentCents,
                    g.TargetDate,
                    g.IsCompleted,
                    g.CreatedAt,
                    g.UpdatedAt))
                .ToList(),
            planning.AlertRules
                .Select(r => new BackupAlertRuleItem(
                    r.Id,
                    r.Expression,
                    r.Category,
                    r.MerchantKeyword,
                    r.LimitCents,
                    r.IsActive,
                    r.CreatedAt))
                .ToList(),
            new BackupReceiptsConsentItem(
                receiptsConsent.HasDecided,
                receiptsConsent.ItemAnalysisAccepted,
                receiptsConsent.DietaryNotesAccepted,
                receiptsConsent.DecidedAt));
    }
}
