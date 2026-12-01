using Dapper;
using GranaPaCa.Modules.Alerts.Contracts;
using Npgsql;

namespace GranaPaCa.Modules.Alerts;

internal sealed class AlertPublisher(NpgsqlDataSource dataSource) : IAlertPublisher
{
    private static readonly HashSet<string> AllowedSeverities =
        new(StringComparer.Ordinal) { "info", "warning", "error" };

    public async Task RaiseAsync(AlertRequest alert, CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(alert);

        var severity = alert.Severity.Trim().ToLowerInvariant();
        if (!AllowedSeverities.Contains(severity))
        {
            throw new ArgumentException($"Invalid alert severity '{alert.Severity}'.", nameof(alert));
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO alerts.alert (
                id,
                household_id,
                dedup_key,
                kind,
                severity,
                title,
                message,
                action_target
            )
            VALUES (
                @Id,
                @HouseholdId,
                @DedupKey,
                @Kind,
                @Severity,
                @Title,
                @Message,
                @ActionTarget
            )
            ON CONFLICT (household_id, dedup_key) WHERE resolved_at IS NULL DO UPDATE
            SET kind = EXCLUDED.kind,
                severity = EXCLUDED.severity,
                title = EXCLUDED.title,
                message = EXCLUDED.message,
                action_target = EXCLUDED.action_target,
                is_read = CASE
                    WHEN alerts.alert.kind IS DISTINCT FROM EXCLUDED.kind
                      OR alerts.alert.severity IS DISTINCT FROM EXCLUDED.severity
                      OR alerts.alert.title IS DISTINCT FROM EXCLUDED.title
                      OR alerts.alert.message IS DISTINCT FROM EXCLUDED.message
                    THEN false
                    ELSE alerts.alert.is_read
                END,
                read_at = CASE
                    WHEN alerts.alert.kind IS DISTINCT FROM EXCLUDED.kind
                      OR alerts.alert.severity IS DISTINCT FROM EXCLUDED.severity
                      OR alerts.alert.title IS DISTINCT FROM EXCLUDED.title
                      OR alerts.alert.message IS DISTINCT FROM EXCLUDED.message
                    THEN NULL
                    ELSE alerts.alert.read_at
                END,
                updated_at = CASE
                    WHEN alerts.alert.kind IS DISTINCT FROM EXCLUDED.kind
                      OR alerts.alert.severity IS DISTINCT FROM EXCLUDED.severity
                      OR alerts.alert.title IS DISTINCT FROM EXCLUDED.title
                      OR alerts.alert.message IS DISTINCT FROM EXCLUDED.message
                      OR alerts.alert.action_target IS DISTINCT FROM EXCLUDED.action_target
                    THEN now()
                    ELSE alerts.alert.updated_at
                END
            """,
            new
            {
                Id = Guid.CreateVersion7(),
                alert.HouseholdId,
                alert.DedupKey,
                alert.Kind,
                Severity = severity,
                alert.Title,
                alert.Message,
                alert.ActionTarget
            },
            cancellationToken: cancellationToken));
    }

    public async Task ResolveAsync(
        Guid householdId,
        string dedupKey,
        CancellationToken cancellationToken = default)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE alerts.alert
            SET resolved_at = now(),
                updated_at = now()
            WHERE household_id = @HouseholdId
              AND dedup_key = @DedupKey
              AND resolved_at IS NULL
            """,
            new { HouseholdId = householdId, DedupKey = dedupKey },
            cancellationToken: cancellationToken));
    }

    public async Task ResolveByPrefixAsync(
        Guid householdId,
        string dedupKeyPrefix,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrEmpty(dedupKeyPrefix))
        {
            return;
        }

        var escaped = dedupKeyPrefix
            .Replace("\\", "\\\\", StringComparison.Ordinal)
            .Replace("%", "\\%", StringComparison.Ordinal)
            .Replace("_", "\\_", StringComparison.Ordinal);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE alerts.alert
            SET resolved_at = now(),
                updated_at = now()
            WHERE household_id = @HouseholdId
              AND dedup_key LIKE @PrefixPattern ESCAPE '\'
              AND resolved_at IS NULL
            """,
            new { HouseholdId = householdId, PrefixPattern = escaped + "%" },
            cancellationToken: cancellationToken));
    }
}
