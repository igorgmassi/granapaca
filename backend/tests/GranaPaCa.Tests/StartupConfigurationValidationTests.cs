using System.Security.Cryptography;
using GranaPaCa.Api;
using GranaPaCa.Modules.Keyring;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace GranaPaCa.Tests;

public sealed class StartupConfigurationValidationTests
{
    private static string CreateEphemeralMasterKey() =>
        $"mk-test:{Convert.ToHexStringLower(RandomNumberGenerator.GetBytes(32))}";

    private static (ServiceProvider Services, IConfiguration Configuration, Func<bool> DbFactoryCalled) BuildServices(
        Dictionary<string, string?> values)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(values)
            .Build();
        var dbFactoryCalled = false;

        var services = new ServiceCollection();
        services.AddSingleton<IConfiguration>(configuration);
        services.AddSingleton<NpgsqlDataSource>(_ =>
        {
            dbFactoryCalled = true;
            throw new InvalidOperationException("Database factory must not be resolved before validation succeeds.");
        });
        services.AddKeyringModule(configuration);

        return (services.BuildServiceProvider(), configuration, () => dbFactoryCalled);
    }

    [Fact]
    public void ValidateAndRunMigrations_fails_before_migration_when_master_key_is_missing()
    {
        var (services, configuration, dbFactoryCalled) = BuildServices([]);
        using var _ = services;
        var migrationRan = false;

        var ex = Assert.Throws<InvalidOperationException>(() =>
            Program.ValidateAndRunMigrations(services, configuration, () => migrationRan = true));

        Assert.False(migrationRan);
        Assert.False(dbFactoryCalled());
        Assert.Contains("Master key is missing", ex.Message, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("Keyring:MasterKey", "invalid-value", "invalid-value")]
    [InlineData("Keyring:MasterKey", "bad-id:bad-value", "bad-id")]
    [InlineData("Keyring:MasterKeyFile", "/nonexistent/bad-file", "bad-file")]
    public void ValidateAndRunMigrations_fails_without_leaking_invalid_master_key_value(
        string key,
        string invalidValue,
        string forbiddenSubstring)
    {
        var (services, configuration, dbFactoryCalled) = BuildServices(new Dictionary<string, string?>
        {
            [key] = invalidValue,
        });
        using var _ = services;
        var migrationRan = false;

        var ex = Assert.Throws<InvalidOperationException>(() =>
            Program.ValidateAndRunMigrations(services, configuration, () => migrationRan = true));

        Assert.False(migrationRan);
        Assert.False(dbFactoryCalled());
        Assert.DoesNotContain(forbiddenSubstring, ex.Message, StringComparison.Ordinal);
        Assert.DoesNotContain(invalidValue, ex.Message, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("Cors:AllowedOrigins", "http://app.example.com")]
    [InlineData("Cors:AllowedOrigins:0", "http://array.example.com")]
    [InlineData("Cors:AllowedOrigins", "*")]
    [InlineData("Cors:AllowedOrigins", "https://app.example.com?token=synthetic-token-value")]
    [InlineData("Proxy:KnownProxies", "synthetic-invalid-proxy-ip")]
    [InlineData("ForwardedHeaders:KnownProxies", "not-an-ip-value")]
    [InlineData("Proxy:KnownNetworks", "172.20.0.0/99")]
    [InlineData("ForwardedHeaders:KnownNetworks", "synthetic-invalid-cidr")]
    [InlineData("Proxy:TrustDockerNetworks", "synthetic-invalid-bool")]
    public void ValidateAndRunMigrations_fails_before_migration_on_invalid_host_configuration_without_leaking_values(
        string key,
        string invalidValue)
    {
        var (services, configuration, dbFactoryCalled) = BuildServices(new Dictionary<string, string?>
        {
            ["Keyring:MasterKey"] = CreateEphemeralMasterKey(),
            [key] = invalidValue,
        });
        using var _ = services;
        var migrationRan = false;

        var ex = Assert.Throws<InvalidOperationException>(() =>
            Program.ValidateAndRunMigrations(services, configuration, () => migrationRan = true));

        Assert.False(migrationRan);
        Assert.False(dbFactoryCalled());
        Assert.DoesNotContain(invalidValue, ex.Message, StringComparison.Ordinal);
        Assert.Contains(key.Split(':')[0], ex.Message, StringComparison.Ordinal);
        if (key.StartsWith("ForwardedHeaders:", StringComparison.Ordinal))
        {
            Assert.Contains(key, ex.Message, StringComparison.Ordinal);
        }
    }

    [Fact]
    public void ValidateAndRunMigrations_runs_migration_and_returns_normalized_cors_origins_when_valid()
    {
        var (services, configuration, dbFactoryCalled) = BuildServices(new Dictionary<string, string?>
        {
            ["Keyring:MasterKey"] = CreateEphemeralMasterKey(),
            ["Cors:AllowedOrigins"] = "https://APP.Example.com:443/, https://app.example.com",
            ["Proxy:KnownProxies"] = "172.20.0.2",
            ["Proxy:KnownNetworks"] = "172.20.0.0/16",
            ["Proxy:TrustDockerNetworks"] = "true",
        });
        using var _ = services;
        var migrationRan = false;

        var allowedOrigins = Program.ValidateAndRunMigrations(
            services,
            configuration,
            () => migrationRan = true);

        Assert.True(migrationRan);
        Assert.False(dbFactoryCalled());
        Assert.Equal(["https://app.example.com"], allowedOrigins);
    }

    [Fact]
    public void ValidateAndRunMigrations_respects_configuration_override_registered_in_service_provider()
    {
        var initialConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Cors:AllowedOrigins"] = "http://invalid-from-initial.example.com",
            })
            .Build();
        var overrideConfiguration = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Keyring:MasterKey"] = CreateEphemeralMasterKey(),
                ["Cors:AllowedOrigins"] = "https://override.example.com",
            })
            .Build();

        var services = new ServiceCollection();
        services.AddKeyringModule(initialConfiguration);
        services.AddSingleton<IConfiguration>(overrideConfiguration);
        using var provider = services.BuildServiceProvider();

        var migrationRan = false;
        var allowedOrigins = Program.ValidateAndRunMigrations(
            provider,
            initialConfiguration,
            () => migrationRan = true);

        Assert.True(migrationRan);
        Assert.Equal(["https://override.example.com"], allowedOrigins);
    }
}
