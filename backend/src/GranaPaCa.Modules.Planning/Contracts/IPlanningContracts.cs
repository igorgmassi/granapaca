using Npgsql;

namespace GranaPaCa.Modules.Planning.Contracts;

public sealed record PlanningSnapshot(
    string Month,
    long ProjectedMonthEndSpentCents,
    long NeedsCents,
    long WantsCents,
    long SavingsCents,
    int ActiveBudgetsCount,
    int ActiveGoalsCount,
    int DetectedSubscriptionsCount);

public sealed record PlanningBackupBudgetDto(
    Guid Id,
    string Category,
    long MonthLimitCents,
    int AlertThresholdPercent,
    bool IsActive,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record PlanningBackupGoalDto(
    Guid Id,
    string Name,
    long TargetCents,
    long CurrentCents,
    DateOnly? TargetDate,
    bool IsCompleted,
    DateTimeOffset CreatedAt,
    DateTimeOffset UpdatedAt);

public sealed record PlanningBackupAlertRuleDto(
    Guid Id,
    string Expression,
    string? Category,
    string? MerchantKeyword,
    long LimitCents,
    bool IsActive,
    DateTimeOffset CreatedAt);

public sealed record PlanningBackupData(
    IReadOnlyList<PlanningBackupBudgetDto> Budgets,
    IReadOnlyList<PlanningBackupGoalDto> Goals,
    IReadOnlyList<PlanningBackupAlertRuleDto> AlertRules);

public interface IPlanningReader
{
    Task<PlanningSnapshot> GetSnapshotAsync(
        Guid householdId,
        DateOnly monthStart,
        CancellationToken cancellationToken = default);
}

public interface IPlanningAlertEvaluator
{
    Task EvaluateCurrentMonthAlertsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);
}

public interface IPlanningBackupReader
{
    Task<PlanningBackupData> GetBackupDataAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default);
}

public interface IPlanningPurgeService
{
    Task PurgeHouseholdAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default);
}

public sealed record PlanningCommitmentsSnapshot(
    long ActiveGoalsMonthlyCommitmentCents,
    int ActiveGoalsCount,
    IReadOnlyDictionary<string, long> ActiveBudgetsByCategoryCents);

public sealed record PlanningSubscriptionIncreaseInsight(
    string DisplayName,
    long PreviousAmountCents,
    long CurrentAmountCents,
    long IncreaseCents,
    decimal IncreasePercent,
    long AnnualImpactCents);

public sealed record PlanningSubscriptionsInsight(
    string Month,
    int ActiveCount,
    long MonthlyTotalCents,
    long AnnualTotalCents,
    IReadOnlyList<PlanningSubscriptionIncreaseInsight> PriceIncreases);

public sealed record PlanningEmergencyReserveInsight(
    long MonthlyEssentialBaselineCents,
    int SelectedTargetMonths,
    long TargetCents,
    long CurrentReserveCents,
    long MissingCents,
    decimal CoveredMonths,
    decimal ProgressPercent);

public interface IPlanningInsightsReader
{
    Task<PlanningCommitmentsSnapshot> GetCommitmentsSnapshotAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);

    Task<PlanningSubscriptionsInsight> GetSubscriptionsInsightAsync(
        Guid householdId,
        DateOnly monthStart,
        CancellationToken cancellationToken = default);

    Task<PlanningEmergencyReserveInsight> GetEmergencyReserveInsightAsync(
        Guid householdId,
        CancellationToken cancellationToken = default);
}
