using System.Net;
using DbUp;
using DbUp.Postgresql;
using GranaPaCa.Modules.Alerts;
using GranaPaCa.Modules.Assistant;
using GranaPaCa.Modules.Assistant.Contracts;
using GranaPaCa.Modules.Banking;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Categorization;
using GranaPaCa.Modules.Identity;
using GranaPaCa.Modules.Keyring;
using GranaPaCa.Modules.Planning;
using GranaPaCa.Modules.Receipts;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Cors.Infrastructure;
using Microsoft.AspNetCore.HttpOverrides;
using Npgsql;

namespace GranaPaCa.Api;

// A regular Main instead of top-level statements: ArchUnitNET skips the compiler-generated <Main>$,
// so the module boundary test would not see how the host uses the modules.
public sealed class Program
{
    public static void Main(string[] args)
    {
        // The chiseled image has no shell or curl, so the container healthcheck runs "dotnet GranaPaCa.Api.dll healthcheck".
        if (args is ["healthcheck"])
        {
            Environment.ExitCode = CheckOwnHealth();
            return;
        }

        DapperTypeHandlers.Register();

        var builder = WebApplication.CreateBuilder(args);

        // Read when first resolved, after every configuration source (including test overrides) is in place.
        builder.Services.AddSingleton(services =>
        {
            var configuration = services.GetRequiredService<IConfiguration>();
            var connectionString = PostgresConnectionResolver.ResolveAndValidate(configuration);
            return NpgsqlDataSource.Create(connectionString);
        });

        builder.Services.AddHealthChecks()
            .AddCheck<PostgresHealthCheck>("postgres", timeout: TimeSpan.FromSeconds(5));

        builder.Services.AddAuthentication(OpaqueBearerAuthenticationHandler.SchemeName)
            .AddScheme<AuthenticationSchemeOptions, OpaqueBearerAuthenticationHandler>(
                OpaqueBearerAuthenticationHandler.SchemeName,
                _ => { });
        builder.Services.AddAuthorization();
        builder.Services.AddProblemDetails();
        builder.Services.AddExceptionHandler<BadRequestExceptionHandler>();
        builder.Services.ConfigureHttpJsonOptions(options =>
        {
            options.SerializerOptions.Converters.Add(new RejectNullCharStringJsonConverter());
        });
        builder.Services.AddOptions<ForwardedHeadersOptions>()
            .Configure<IConfiguration>(ConfigureForwardedHeaders);
        builder.Services.AddCors();
        builder.Services.AddOptions<CorsOptions>()
            .Configure<IConfiguration>(ConfigureCors);
        builder.Services.AddOpenApi();

        builder.Services.AddKeyringModule(builder.Configuration);
        builder.Services.AddIdentityModule(builder.Configuration);
        builder.Services.AddAlertsModule();
        builder.Services.AddCategorizationModule(builder.Configuration);
        builder.Services.AddBankingModule(builder.Configuration);
        builder.Services.AddPlanningModule();
        builder.Services.AddReceiptsModule(builder.Configuration);
        builder.Services.AddScoped<IPostSyncAlertEvaluator, PostSyncAlertEvaluatorAdapter>();
        builder.Services.AddScoped<IBackupSupplementalReader, BackupSupplementalReaderAdapter>();
        builder.Services.AddSingleton<IHouseholdExistenceGuard, HouseholdExistenceGuardAdapter>();
        builder.Services.AddSingleton<IAssistantIdentityReader, HouseholdIdentityReaderAdapter>();
        builder.Services.AddAssistantModule(builder.Configuration);
        builder.Services.AddSingleton<BackupStatusMonitor>();
        builder.Services.AddHostedService<BackupStatusMonitorWorker>();

        var app = builder.Build();

        var allowedCorsOrigins = ValidateAndRunMigrations(
            app.Services,
            app.Configuration,
            () =>
            {
                // Each module embeds its own SQL scripts; the pending ones run here, before the API accepts requests.
                var migration = DeployChanges.To
                    .PostgresqlDatabase(new PostgresqlConnectionManager(app.Services.GetRequiredService<NpgsqlDataSource>()))
                    .WithScriptsEmbeddedInAssemblies([
                        typeof(Program).Assembly,
                        typeof(KeyringModule).Assembly,
                        typeof(IdentityModule).Assembly,
                        typeof(AlertsModule).Assembly,
                        typeof(CategorizationModule).Assembly,
                        typeof(BankingModule).Assembly,
                        typeof(PlanningModule).Assembly,
                        typeof(ReceiptsModule).Assembly,
                        typeof(AssistantModule).Assembly,
                    ])
                    .WithTransactionPerScript()
                    .LogTo(app.Logger)
                    .Build()
                    .PerformUpgrade();
                if (!migration.Successful)
                {
                    throw new InvalidOperationException("Database migration failed, so the API will not start.", migration.Error);
                }
            });

        app.UseForwardedHeaders();
        app.Use(async (context, next) =>
        {
            context.Response.OnStarting(() =>
            {
                ApplySecurityHeaders(context);
                return Task.CompletedTask;
            });

            await next();
        });
        app.UseExceptionHandler();
        app.UseStatusCodePages();

        if (allowedCorsOrigins.Length > 0)
        {
            app.UseCors(ConfiguredCorsPolicyName);
        }

        app.Use(async (context, next) =>
        {
            if (ContainsNullCharacterInRequestTarget(context.Request))
            {
                await Results.Problem(
                    title: "Requisição inválida",
                    detail: "A requisição contém caractere nulo (\\u0000) inválido.",
                    statusCode: StatusCodes.Status400BadRequest,
                    extensions: new Dictionary<string, object?> { ["code"] = "invalid_request" })
                    .ExecuteAsync(context);
                return;
            }

            await next();
        });

        app.UseAuthentication();
        app.UseAuthorization();

        app.MapHealthChecks("/health").AllowAnonymous();
        if (app.Environment.IsDevelopment())
        {
            app.MapOpenApi().AllowAnonymous();
        }

        app.MapIdentityEndpoints();
        app.MapAlertsEndpoints();
        app.MapCategorizationEndpoints();
        app.MapBankingEndpoints();
        app.MapPlanningEndpoints();
        app.MapReceiptsEndpoints();
        app.MapAssistantEndpoints();
        app.MapAccountPurgeEndpoints();

        app.Run();
    }

    internal static void ApplySecurityHeaders(HttpContext context)
    {
        var headers = context.Response.Headers;
        headers.XContentTypeOptions = "nosniff";
        headers.XFrameOptions = "DENY";
        headers["Referrer-Policy"] = "no-referrer";

        if (context.Request.Path.StartsWithSegments("/api", StringComparison.OrdinalIgnoreCase) &&
            !HasNoStoreDirective(headers.CacheControl))
        {
            headers.CacheControl = "no-store";
        }
    }

    private static bool HasNoStoreDirective(Microsoft.Extensions.Primitives.StringValues cacheControl)
    {
        foreach (var headerValue in cacheControl)
        {
            if (string.IsNullOrWhiteSpace(headerValue))
            {
                continue;
            }

            foreach (var directive in headerValue.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
            {
                if (string.Equals(directive, "no-store", StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }
        }

        return false;
    }

    internal const string ConfiguredCorsPolicyName = "ConfiguredOrigins";

    internal static void ConfigureCors(CorsOptions options, IConfiguration configuration)
    {
        var allowedOrigins = ResolveAllowedCorsOrigins(configuration);
        if (allowedOrigins.Length == 0)
        {
            return;
        }

        options.AddPolicy(ConfiguredCorsPolicyName, policy =>
        {
            policy.WithOrigins(allowedOrigins)
                .WithMethods("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS")
                .WithHeaders("Authorization", "Content-Type", "Accept")
                .WithExposedHeaders("Content-Disposition")
                .AllowCredentials();
        });
    }

    internal static string[] ResolveAllowedCorsOrigins(IConfiguration configuration)
    {
        var normalized = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        foreach (var rawEntry in ReadConfiguredEntries(configuration, "Cors:AllowedOrigins"))
        {
            if (rawEntry.Contains('*', StringComparison.Ordinal))
            {
                throw new InvalidOperationException(
                    "Cors:AllowedOrigins does not permit wildcard origins.");
            }

            if (!Uri.TryCreate(rawEntry, UriKind.Absolute, out var uri) ||
                !string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase) ||
                string.IsNullOrWhiteSpace(uri.Host) ||
                !string.IsNullOrEmpty(uri.UserInfo) ||
                !string.IsNullOrEmpty(uri.Query) ||
                !string.IsNullOrEmpty(uri.Fragment) ||
                (!string.IsNullOrEmpty(uri.AbsolutePath) && !string.Equals(uri.AbsolutePath, "/", StringComparison.Ordinal)))
            {
                throw new InvalidOperationException(
                    "Cors:AllowedOrigins entries must be valid HTTPS origins without path, query, fragment, or userinfo.");
            }

            var origin = uri.GetLeftPart(UriPartial.Authority);
            if (seen.Add(origin))
            {
                normalized.Add(origin);
            }
        }

        return [.. normalized];
    }

    internal static string[] ValidateAndRunMigrations(
        IServiceProvider services,
        IConfiguration configuration,
        Action performUpgrade)
    {
        ArgumentNullException.ThrowIfNull(performUpgrade);

        var allowedCorsOrigins = ValidateCriticalStartupConfiguration(services, configuration);
        performUpgrade();
        return allowedCorsOrigins;
    }

    internal static string[] ValidateCriticalStartupConfiguration(
        IServiceProvider services,
        IConfiguration configuration)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentNullException.ThrowIfNull(configuration);

        var effectiveConfiguration = services.GetService<IConfiguration>() ?? configuration;
        KeyringModule.ValidateMasterKeyConfiguration(services);
        var allowedCorsOrigins = ResolveAllowedCorsOrigins(effectiveConfiguration);
        _ = ResolveForwardedHeadersSettings(effectiveConfiguration);
        return allowedCorsOrigins;
    }

    internal static void ConfigureForwardedHeaders(ForwardedHeadersOptions options, IConfiguration configuration)
    {
        var settings = ResolveForwardedHeadersSettings(configuration);

        options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
        options.ForwardLimit = 1;

        foreach (var ip in settings.KnownProxies)
        {
            options.KnownProxies.Add(ip);
        }

        foreach (var network in settings.KnownNetworks)
        {
            options.KnownIPNetworks.Add(network);
        }

        if (settings.TrustDockerNetworks)
        {
            options.KnownIPNetworks.Add(System.Net.IPNetwork.Parse("172.16.0.0/12"));
            options.KnownIPNetworks.Add(System.Net.IPNetwork.Parse("10.0.0.0/8"));
            options.KnownIPNetworks.Add(System.Net.IPNetwork.Parse("192.168.0.0/16"));
        }
    }

    private static (IPAddress[] KnownProxies, System.Net.IPNetwork[] KnownNetworks, bool TrustDockerNetworks) ResolveForwardedHeadersSettings(IConfiguration configuration)
    {
        var knownProxies = new List<IPAddress>();
        foreach (var key in new[] { "Proxy:KnownProxies", "ForwardedHeaders:KnownProxies" })
        {
            foreach (var rawProxy in ReadConfiguredEntries(configuration, key))
            {
                if (!IPAddress.TryParse(rawProxy, out var ip))
                {
                    throw new InvalidOperationException(
                        $"{key} entries must be valid IP addresses.");
                }

                knownProxies.Add(ip);
            }
        }

        var knownNetworks = new List<System.Net.IPNetwork>();
        foreach (var key in new[] { "Proxy:KnownNetworks", "ForwardedHeaders:KnownNetworks" })
        {
            foreach (var rawNetwork in ReadConfiguredEntries(configuration, key))
            {
                if (!System.Net.IPNetwork.TryParse(rawNetwork, out var network))
                {
                    throw new InvalidOperationException(
                        $"{key} entries must be valid CIDR networks.");
                }

                knownNetworks.Add(network);
            }
        }

        var trustDockerNetworks = false;
        var rawTrustDocker = configuration["Proxy:TrustDockerNetworks"];
        if (!string.IsNullOrWhiteSpace(rawTrustDocker) &&
            !bool.TryParse(rawTrustDocker.Trim(), out trustDockerNetworks))
        {
            throw new InvalidOperationException(
                "Proxy:TrustDockerNetworks must be a valid boolean value.");
        }

        return ([.. knownProxies], [.. knownNetworks], trustDockerNetworks);
    }

    private static IEnumerable<string> ReadConfiguredEntries(IConfiguration configuration, params string[] keys)
    {
        foreach (var key in keys)
        {
            var direct = configuration[key];
            if (!string.IsNullOrWhiteSpace(direct))
            {
                foreach (var item in direct.Split([',', ';'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                {
                    if (!string.IsNullOrWhiteSpace(item))
                    {
                        yield return item;
                    }
                }
            }

            foreach (var child in configuration.GetSection(key).GetChildren())
            {
                var value = child.Value?.Trim();
                if (!string.IsNullOrWhiteSpace(value))
                {
                    yield return value;
                }
            }
        }
    }

    private static bool ContainsNullCharacterInRequestTarget(HttpRequest request)
    {
        if (request.Path.Value is { Length: > 0 } path &&
            (path.Contains('\0', StringComparison.Ordinal) ||
             path.Contains("%00", StringComparison.OrdinalIgnoreCase)))
        {
            return true;
        }

        if (request.QueryString.Value is { Length: > 0 } rawQuery &&
            (rawQuery.Contains('\0', StringComparison.Ordinal) ||
             rawQuery.Contains("%00", StringComparison.OrdinalIgnoreCase)))
        {
            return true;
        }

        foreach (var pair in request.Query)
        {
            if (pair.Key.Contains('\0', StringComparison.Ordinal))
            {
                return true;
            }

            foreach (var value in pair.Value)
            {
                if (value is not null && value.Contains('\0', StringComparison.Ordinal))
                {
                    return true;
                }
            }
        }

        return false;
    }

    private static int CheckOwnHealth()
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(5) };
        try
        {
            // 8080 is the port the .NET container images listen on.
            return http.GetAsync("http://localhost:8080/health").Result.IsSuccessStatusCode ? 0 : 1;
        }
        catch (AggregateException)
        {
            return 1;
        }
    }
}
