using System.Collections.Concurrent;
using Dapper;
using GranaPaCa.Modules.Banking;
using GranaPaCa.Modules.Banking.Contracts;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using Npgsql;
using Testcontainers.PostgreSql;

namespace GranaPaCa.Tests;

public sealed class DailySyncWorkerTests
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Fact]
    public async Task Concurrent_executions_do_not_sync_same_household_in_parallel()
    {
        var householdId = Guid.CreateVersion7();
        var lockProvider = new FakeDailySyncHouseholdLock();
        var entered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var release = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var calls = 0;
        var inFlight = 0;
        var maxInFlight = 0;

        var trigger = new DelegateSyncTrigger(async (id, ct) =>
        {
            Assert.Equal(householdId, id);
            var current = Interlocked.Increment(ref inFlight);
            UpdateMax(ref maxInFlight, current);
            Interlocked.Increment(ref calls);
            try
            {
                entered.TrySetResult();
                await release.Task.WaitAsync(ct);
                return new SyncSummary(1, 1, 0, 0, 0, 0, 0);
            }
            finally
            {
                Interlocked.Decrement(ref inFlight);
            }
        });

        await using var harness1 = CreateWorker(trigger, lockProvider);
        await using var harness2 = CreateWorker(trigger, lockProvider);

        var firstRun = harness1.Worker.SyncHouseholdWithLockAsync(householdId, Ct);
        await entered.Task.WaitAsync(Ct);

        var skipped = await harness2.Worker.SyncHouseholdWithLockAsync(householdId, Ct);
        Assert.False(skipped);
        Assert.Equal(1, Volatile.Read(ref calls));
        Assert.Equal(1, Volatile.Read(ref maxInFlight));
        Assert.True(lockProvider.IsLocked(householdId));

        release.SetResult();
        var firstAcquired = await firstRun;
        Assert.True(firstAcquired);
        Assert.False(lockProvider.IsLocked(householdId));
        Assert.Equal(1, lockProvider.DisposeCount);

        var secondRunAfterRelease = await harness2.Worker.SyncHouseholdWithLockAsync(householdId, Ct);
        Assert.True(secondRunAfterRelease);
        Assert.Equal(2, Volatile.Read(ref calls));
        Assert.Equal(1, Volatile.Read(ref maxInFlight));
        Assert.Equal(2, lockProvider.DisposeCount);
    }

    [Fact]
    public async Task Lock_is_released_when_sync_throws_across_retries()
    {
        var householdId = Guid.CreateVersion7();
        var lockProvider = new FakeDailySyncHouseholdLock();
        var attempts = 0;
        var lockHeldOnRetry = false;

        var trigger = new DelegateSyncTrigger((_, _) =>
        {
            var attempt = Interlocked.Increment(ref attempts);
            if (attempt == 2)
            {
                lockHeldOnRetry = lockProvider.IsLocked(householdId);
            }

            throw new InvalidOperationException("Simulated sync failure.");
        });

        await using var harness = CreateWorker(trigger, lockProvider);
        var acquired = await harness.Worker.SyncHouseholdWithLockAsync(householdId, Ct);

        Assert.True(acquired);
        Assert.Equal(3, attempts);
        Assert.True(lockHeldOnRetry);
        Assert.False(lockProvider.IsLocked(householdId));
        Assert.Equal(1, lockProvider.DisposeCount);
    }

    [Fact]
    public async Task Lock_is_released_when_sync_is_canceled()
    {
        var householdId = Guid.CreateVersion7();
        var lockProvider = new FakeDailySyncHouseholdLock();
        using var cts = new CancellationTokenSource();

        var trigger = new DelegateSyncTrigger((_, _) =>
        {
            cts.Cancel();
            throw new OperationCanceledException(cts.Token);
        });

        await using var harness = CreateWorker(trigger, lockProvider);
        var acquired = await harness.Worker.SyncHouseholdWithLockAsync(householdId, cts.Token);

        Assert.True(acquired);
        Assert.False(lockProvider.IsLocked(householdId));
        Assert.Equal(1, lockProvider.DisposeCount);
    }

    [Fact]
    public async Task Different_households_can_sync_concurrently()
    {
        var householdA = Guid.CreateVersion7();
        var householdB = Guid.CreateVersion7();
        var lockProvider = new FakeDailySyncHouseholdLock();
        var bothEntered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var inFlight = 0;
        var maxInFlight = 0;

        var trigger = new DelegateSyncTrigger(async (_, ct) =>
        {
            var current = Interlocked.Increment(ref inFlight);
            UpdateMax(ref maxInFlight, current);
            if (current == 2)
            {
                bothEntered.TrySetResult();
            }

            try
            {
                await bothEntered.Task.WaitAsync(ct);
                return new SyncSummary(1, 1, 0, 0, 0, 0, 0);
            }
            finally
            {
                Interlocked.Decrement(ref inFlight);
            }
        });

        await using var harness1 = CreateWorker(trigger, lockProvider);
        await using var harness2 = CreateWorker(trigger, lockProvider);

        var results = await Task.WhenAll(
            harness1.Worker.SyncHouseholdWithLockAsync(householdA, Ct),
            harness2.Worker.SyncHouseholdWithLockAsync(householdB, Ct));

        Assert.All(results, Assert.True);
        Assert.Equal(2, maxInFlight);
        Assert.False(lockProvider.IsLocked(householdA));
        Assert.False(lockProvider.IsLocked(householdB));
        Assert.Equal(2, lockProvider.DisposeCount);
    }

    [Fact]
    public async Task Lock_acquisition_failure_skips_sync_without_throwing()
    {
        var householdId = Guid.CreateVersion7();
        var lockProvider = new ThrowingDailySyncHouseholdLock();
        var calls = 0;

        var trigger = new DelegateSyncTrigger((_, _) =>
        {
            Interlocked.Increment(ref calls);
            return Task.FromResult(new SyncSummary(0, 0, 0, 0, 0, 0, 0));
        });

        await using var harness = CreateWorker(trigger, lockProvider);
        var acquired = await harness.Worker.SyncHouseholdWithLockAsync(householdId, Ct);

        Assert.False(acquired);
        Assert.Equal(0, calls);
    }

    [Fact]
    public async Task Lock_acquisition_cancellation_skips_sync_without_throwing()
    {
        var householdId = Guid.CreateVersion7();
        using var cts = new CancellationTokenSource();
        cts.Cancel();
        var lockProvider = new CancelingDailySyncHouseholdLock();
        var calls = 0;

        var trigger = new DelegateSyncTrigger((_, _) =>
        {
            Interlocked.Increment(ref calls);
            return Task.FromResult(new SyncSummary(0, 0, 0, 0, 0, 0, 0));
        });

        await using var harness = CreateWorker(trigger, lockProvider);
        var acquired = await harness.Worker.SyncHouseholdWithLockAsync(householdId, cts.Token);

        Assert.False(acquired);
        Assert.Equal(0, calls);
    }

    [Fact]
    public void Daily_sync_lock_key_is_distinct_from_purge_and_account_scopes()
    {
        var householdId = Guid.CreateVersion7();
        var purgeKey = HouseholdLockKey.Compute(householdId, scope: 1);
        var accountKey = HouseholdLockKey.Compute(householdId, scope: 2);
        var dailySyncKey = HouseholdLockKey.Compute(householdId, PostgresDailySyncHouseholdLock.LockScope);

        Assert.Equal(dailySyncKey, HouseholdLockKey.Compute(householdId, PostgresDailySyncHouseholdLock.LockScope));
        Assert.NotEqual(purgeKey, dailySyncKey);
        Assert.NotEqual(accountKey, dailySyncKey);
    }

    private static WorkerHarness CreateWorker(
        IBankingSyncTrigger trigger,
        IDailySyncHouseholdLock lockProvider)
    {
        var services = new ServiceCollection();
        services.AddScoped(_ => trigger);
        var provider = services.BuildServiceProvider();
        var config = new ConfigurationBuilder().Build();
        var dataSource = NpgsqlDataSource.Create("Host=127.0.0.1;Port=1;Timeout=1");
        var worker = new DailySyncWorker(
            provider.GetRequiredService<IServiceScopeFactory>(),
            dataSource,
            config,
            NullLogger<DailySyncWorker>.Instance,
            lockProvider);

        return new WorkerHarness(worker, provider, dataSource);
    }

    private sealed class WorkerHarness(
        DailySyncWorker worker,
        ServiceProvider provider,
        NpgsqlDataSource dataSource) : IAsyncDisposable
    {
        public DailySyncWorker Worker => worker;

        public async ValueTask DisposeAsync()
        {
            worker.Dispose();
            await dataSource.DisposeAsync();
            await provider.DisposeAsync();
        }
    }

    private static void UpdateMax(ref int target, int value)
    {
        int current;
        while (value > (current = Volatile.Read(ref target)))
        {
            if (Interlocked.CompareExchange(ref target, value, current) == current)
            {
                break;
            }
        }
    }

    private sealed class DelegateSyncTrigger(
        Func<Guid, CancellationToken, Task<SyncSummary>> handler) : IBankingSyncTrigger
    {
        public Task<SyncSummary> SyncHouseholdAsync(Guid householdId, CancellationToken cancellationToken = default)
            => handler(householdId, cancellationToken);
    }

    private sealed class ThrowingDailySyncHouseholdLock : IDailySyncHouseholdLock
    {
        public Task<IAsyncDisposable?> TryAcquireAsync(Guid householdId, CancellationToken cancellationToken)
            => throw new InvalidOperationException("Simulated lock failure.");
    }

    private sealed class CancelingDailySyncHouseholdLock : IDailySyncHouseholdLock
    {
        public Task<IAsyncDisposable?> TryAcquireAsync(Guid householdId, CancellationToken cancellationToken)
            => throw new OperationCanceledException(cancellationToken);
    }

    private sealed class FakeDailySyncHouseholdLock : IDailySyncHouseholdLock
    {
        private readonly ConcurrentDictionary<Guid, byte> _locks = new();
        private int _disposeCount;

        public int DisposeCount => Volatile.Read(ref _disposeCount);

        public bool IsLocked(Guid householdId) => _locks.ContainsKey(householdId);

        public Task<IAsyncDisposable?> TryAcquireAsync(Guid householdId, CancellationToken cancellationToken)
        {
            if (!_locks.TryAdd(householdId, 0))
            {
                return Task.FromResult<IAsyncDisposable?>(null);
            }

            return Task.FromResult<IAsyncDisposable?>(new Lease(this, householdId));
        }

        private sealed class Lease(FakeDailySyncHouseholdLock owner, Guid householdId) : IAsyncDisposable
        {
            private int _disposed;

            public ValueTask DisposeAsync()
            {
                if (Interlocked.Exchange(ref _disposed, 1) == 0)
                {
                    owner._locks.TryRemove(householdId, out _);
                    Interlocked.Increment(ref owner._disposeCount);
                }

                return ValueTask.CompletedTask;
            }
        }
    }
}

public sealed class DailySyncAdvisoryLockIntegrationTests : IAsyncLifetime
{
    private readonly PostgreSqlContainer _postgres = new PostgreSqlBuilder("postgres:18-alpine").Build();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public async ValueTask InitializeAsync() => await _postgres.StartAsync();

    public async ValueTask DisposeAsync() => await _postgres.DisposeAsync();

    [Fact]
    public async Task Postgres_advisory_lock_excludes_concurrent_same_household_and_releases_on_dispose()
    {
        await using var dataSource = NpgsqlDataSource.Create(_postgres.GetConnectionString());
        var lockProvider = new PostgresDailySyncHouseholdLock(dataSource, NullLogger.Instance);
        var householdA = Guid.CreateVersion7();
        var householdB = Guid.CreateVersion7();

        var leaseA1 = await lockProvider.TryAcquireAsync(householdA, Ct);
        Assert.NotNull(leaseA1);

        try
        {
            var leaseA2 = await lockProvider.TryAcquireAsync(householdA, Ct);
            Assert.Null(leaseA2);

            await using (var leaseB = await lockProvider.TryAcquireAsync(householdB, Ct))
            {
                Assert.NotNull(leaseB);
            }

            await using (var purgeConn = await dataSource.OpenConnectionAsync(Ct))
            await using (var purgeTx = await purgeConn.BeginTransactionAsync(Ct))
            {
                await purgeConn.ExecuteAsync(new CommandDefinition(
                    "SELECT pg_advisory_xact_lock(@HouseholdLockKey)",
                    new { HouseholdLockKey = HouseholdLockKey.Compute(householdA, scope: 1) },
                    transaction: purgeTx,
                    cancellationToken: Ct));
                await purgeTx.CommitAsync(Ct);
            }
        }
        finally
        {
            await leaseA1!.DisposeAsync();
            await leaseA1.DisposeAsync();
        }

        await using var leaseA3 = await lockProvider.TryAcquireAsync(householdA, Ct);
        Assert.NotNull(leaseA3);
    }
}
