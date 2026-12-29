using Dapper;
using GranaPaCa.Modules.Banking.Contracts;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Npgsql;

namespace GranaPaCa.Modules.Banking;

internal interface IDailySyncHouseholdLock
{
    Task<IAsyncDisposable?> TryAcquireAsync(Guid householdId, CancellationToken cancellationToken);
}

internal sealed class PostgresDailySyncHouseholdLock(
    NpgsqlDataSource dataSource,
    ILogger logger) : IDailySyncHouseholdLock
{
    internal const int LockScope = 3;

    public async Task<IAsyncDisposable?> TryAcquireAsync(Guid householdId, CancellationToken cancellationToken)
    {
        var lockKey = HouseholdLockKey.Compute(householdId, LockScope);
        var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var acquired = false;
        try
        {
            acquired = await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
                "SELECT pg_try_advisory_lock(@SyncLockKey)",
                new { SyncLockKey = lockKey },
                cancellationToken: cancellationToken));

            if (!acquired)
            {
                return null;
            }

            return new AdvisoryLockLease(dataSource, connection, lockKey, logger);
        }
        catch (Exception) when (!acquired)
        {
            await TryReleaseOnUncertainAcquireAsync(dataSource, connection, lockKey, logger);
            throw;
        }
        finally
        {
            if (!acquired)
            {
                await connection.DisposeAsync();
            }
        }
    }

    private static async Task TryReleaseOnUncertainAcquireAsync(
        NpgsqlDataSource dataSource,
        NpgsqlConnection connection,
        long lockKey,
        ILogger logger)
    {
        try
        {
            await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
                "SELECT pg_advisory_unlock(@SyncLockKey)",
                new { SyncLockKey = lockKey },
                commandTimeout: 5,
                cancellationToken: CancellationToken.None));
        }
        catch (Exception)
        {
            logger.LogWarning("DailySyncWorker failed to clean up uncertain advisory lock; clearing data source pool; errorCode=advisory_unlock_failed");
            dataSource.Clear();
        }
    }

    private sealed class AdvisoryLockLease(
        NpgsqlDataSource dataSource,
        NpgsqlConnection connection,
        long lockKey,
        ILogger logger) : IAsyncDisposable
    {
        private int _disposed;

        public async ValueTask DisposeAsync()
        {
            if (Interlocked.Exchange(ref _disposed, 1) != 0)
            {
                return;
            }

            try
            {
                var unlocked = await connection.ExecuteScalarAsync<bool>(new CommandDefinition(
                    "SELECT pg_advisory_unlock(@SyncLockKey)",
                    new { SyncLockKey = lockKey },
                    commandTimeout: 5,
                    cancellationToken: CancellationToken.None));

                if (!unlocked)
                {
                    logger.LogWarning("DailySyncWorker advisory lock was no longer held; errorCode=advisory_unlock_not_held");
                }
            }
            catch (Exception)
            {
                logger.LogWarning("DailySyncWorker failed to unlock advisory lock; clearing data source pool; errorCode=advisory_unlock_failed");
                dataSource.Clear();
            }
            finally
            {
                await connection.DisposeAsync();
            }
        }
    }
}

internal sealed class DailySyncWorker : BackgroundService
{
    private const int MaxAttempts = 3;

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly NpgsqlDataSource _dataSource;
    private readonly IConfiguration _configuration;
    private readonly ILogger<DailySyncWorker> _logger;
    private readonly IDailySyncHouseholdLock _householdLock;

    public DailySyncWorker(
        IServiceScopeFactory scopeFactory,
        NpgsqlDataSource dataSource,
        IConfiguration configuration,
        ILogger<DailySyncWorker> logger)
        : this(
            scopeFactory,
            dataSource,
            configuration,
            logger,
            new PostgresDailySyncHouseholdLock(dataSource, logger))
    {
    }

    internal DailySyncWorker(
        IServiceScopeFactory scopeFactory,
        NpgsqlDataSource dataSource,
        IConfiguration configuration,
        ILogger<DailySyncWorker> logger,
        IDailySyncHouseholdLock householdLock)
    {
        _scopeFactory = scopeFactory;
        _dataSource = dataSource;
        _configuration = configuration;
        _logger = logger;
        _householdLock = householdLock;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var enabled = _configuration.GetValue("Banking:EnableBackgroundSync", true);
        if (!enabled)
        {
            _logger.LogInformation("DailySyncWorker is disabled by configuration.");
            return;
        }

        var initialDelaySeconds = Math.Max(0, _configuration.GetValue("Banking:InitialSyncDelaySeconds", 60));
        var intervalHours = Math.Max(1, _configuration.GetValue("Banking:SyncIntervalHours", 24));
        var interval = TimeSpan.FromHours(intervalHours);

        if (initialDelaySeconds > 0)
        {
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(initialDelaySeconds), stoppingToken);
            }
            catch (OperationCanceledException)
            {
                return;
            }
        }

        using var timer = new PeriodicTimer(interval);
        while (!stoppingToken.IsCancellationRequested)
        {
            await RunCycleAsync(stoppingToken);

            try
            {
                if (!await timer.WaitForNextTickAsync(stoppingToken))
                {
                    break;
                }
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }
    }

    private async Task RunCycleAsync(CancellationToken stoppingToken)
    {
        List<Guid> householdIds;
        try
        {
            await using var connection = await _dataSource.OpenConnectionAsync(stoppingToken);
            householdIds = (await connection.QueryAsync<Guid>(new CommandDefinition(
                "SELECT DISTINCT household_id FROM banking.connection",
                cancellationToken: stoppingToken))).ToList();
        }
        catch (OperationCanceledException)
        {
            return;
        }
        catch (Exception)
        {
            _logger.LogWarning("DailySyncWorker failed to list households; errorCode=db_query_failed");
            return;
        }

        foreach (var householdId in householdIds)
        {
            if (stoppingToken.IsCancellationRequested)
            {
                break;
            }

            await SyncHouseholdWithLockAsync(householdId, stoppingToken);
        }
    }

    internal async Task<bool> SyncHouseholdWithLockAsync(Guid householdId, CancellationToken stoppingToken)
    {
        IAsyncDisposable? lease;
        try
        {
            lease = await _householdLock.TryAcquireAsync(householdId, stoppingToken);
        }
        catch (OperationCanceledException)
        {
            return false;
        }
        catch (Exception)
        {
            _logger.LogWarning("DailySyncWorker failed to acquire advisory lock; errorCode=advisory_lock_failed");
            return false;
        }

        if (lease is null)
        {
            _logger.LogInformation("DailySyncWorker skipped household already locked by another instance.");
            return false;
        }

        await using (lease)
        {
            await SyncWithBackoffAsync(householdId, stoppingToken);
        }

        return true;
    }

    private async Task SyncWithBackoffAsync(Guid householdId, CancellationToken stoppingToken)
    {
        for (var attempt = 1; attempt <= MaxAttempts; attempt++)
        {
            try
            {
                await using var scope = _scopeFactory.CreateAsyncScope();
                var syncTrigger = scope.ServiceProvider.GetRequiredService<IBankingSyncTrigger>();
                var summary = await syncTrigger.SyncHouseholdAsync(householdId, stoppingToken);

                if (summary.FailedConnections == 0 || attempt == MaxAttempts)
                {
                    return;
                }
            }
            catch (OperationCanceledException)
            {
                return;
            }
            catch (Exception)
            {
                _logger.LogWarning(
                    "DailySyncWorker attempt failed: attempt={Attempt} errorCode=sync_cycle_failed",
                    attempt);
            }

            if (attempt < MaxAttempts)
            {
                var backoff = TimeSpan.FromSeconds(Math.Pow(2, attempt));
                try
                {
                    await Task.Delay(backoff, stoppingToken);
                }
                catch (OperationCanceledException)
                {
                    return;
                }
            }
        }
    }
}
