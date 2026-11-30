using Npgsql;

namespace GranaPaCa.Modules.Receipts.Contracts;

public sealed record ReceiptsBackupConsentDto(
    bool HasDecided,
    bool ItemAnalysisAccepted,
    bool DietaryNotesAccepted,
    DateTimeOffset? DecidedAt);

public interface IReceiptsBackupReader
{
    Task<ReceiptsBackupConsentDto> GetConsentSnapshotAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default);
}
