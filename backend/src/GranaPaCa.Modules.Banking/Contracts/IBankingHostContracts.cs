using Npgsql;

namespace GranaPaCa.Modules.Banking.Contracts;

/// <summary>
/// Evaluates household spending/budget alerts after a bank sync or statement import without
/// coupling Banking directly to Planning (ADR-002).
/// </summary>
public interface IPostSyncAlertEvaluator
{
    Task EvaluateHouseholdAlertsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);
}

/// <summary>
/// Verifies whether a household still exists before background sync workers persist records (BANK-M07).
/// </summary>
public interface IHouseholdExistenceGuard
{
    Task<bool> HouseholdExistsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);
}

public sealed record BackupBudgetItem(
    Guid Id,
    string Category,
    long MonthLimitCents,
    int AlertThresholdPercent,
    bool IsActive,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record BackupGoalItem(
    Guid Id,
    string Name,
    long TargetCents,
    long CurrentCents,
    DateOnly? TargetDate,
    bool IsCompleted,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record BackupAlertRuleItem(
    Guid Id,
    string Expression,
    string? Category,
    string? MerchantKeyword,
    long LimitCents,
    bool IsActive,
    DateTimeOffset CreatedAt);

public sealed record BackupReceiptsConsentItem(
    bool HasDecided,
    bool ItemAnalysisAccepted,
    bool DietaryNotesAccepted,
    DateTimeOffset? DecidedAt);

public sealed record BackupSupplementalData(
    IReadOnlyList<BackupBudgetItem> Budgets,
    IReadOnlyList<BackupGoalItem> Goals,
    IReadOnlyList<BackupAlertRuleItem> AlertRules,
    BackupReceiptsConsentItem ReceiptsConsent);

/// <summary>
/// Supplies Planning and Receipts data into the complete JSON backup snapshot inside the caller's transaction (UX-H01).
/// </summary>
public interface IBackupSupplementalReader
{
    Task<BackupSupplementalData> GetSupplementalDataAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default);
}

/// <summary>
/// Deterministic PostgreSQL advisory lock key derivation for household-level coordination (purge vs background sync).
/// </summary>
public static class HouseholdLockKey
{
    public static long Compute(Guid id, int scope = 1)
    {
        Span<byte> bytes = stackalloc byte[16];
        id.TryWriteBytes(bytes);
        var lo = BitConverter.ToInt64(bytes[..8]);
        var hi = BitConverter.ToInt64(bytes[8..]);
        return lo ^ hi ^ ((long)scope * unchecked((long)0x517CC1B727220A95UL));
    }
}
