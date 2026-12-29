using System.Net;
using GranaPaCa.Api;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Cors.Infrastructure;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;

namespace GranaPaCa.Tests;

public sealed class CorsConfigurationUnitTests
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Fact]
    public void ResolveAllowedCorsOrigins_returns_empty_when_unconfigured_or_blank()
    {
        Assert.Empty(Program.ResolveAllowedCorsOrigins(new ConfigurationBuilder().Build()));

        var blankConfig = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Cors:AllowedOrigins"] = " , ; ",
            })
            .Build();
        Assert.Empty(Program.ResolveAllowedCorsOrigins(blankConfig));
    }

    [Fact]
    public void ResolveAllowedCorsOrigins_normalizes_and_deduplicates_string_and_array_entries()
    {
        var csvConfig = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Cors:AllowedOrigins"] = "https://APP.Example.com:443/, https://app.example.com; https://pwa.example.com:8443",
            })
            .Build();
        Assert.Equal(
            ["https://app.example.com", "https://pwa.example.com:8443"],
            Program.ResolveAllowedCorsOrigins(csvConfig));

        var arrayConfig = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Cors:AllowedOrigins:0"] = "https://one.example.com",
                ["Cors:AllowedOrigins:1"] = "https://two.example.com/",
            })
            .Build();
        Assert.Equal(
            ["https://one.example.com", "https://two.example.com"],
            Program.ResolveAllowedCorsOrigins(arrayConfig));
    }

    [Theory]
    [InlineData("*")]
    [InlineData("https://*.example.com")]
    [InlineData("https://app.example.com,*")]
    [InlineData("http://app.example.com")]
    [InlineData("http://localhost:5173")]
    [InlineData("not-a-url")]
    [InlineData("https://app.example.com/subpath")]
    [InlineData("https://app.example.com?token=abc")]
    [InlineData("https://app.example.com#section")]
    [InlineData("https://user:pass@app.example.com")]
    public void ResolveAllowedCorsOrigins_rejects_wildcards_non_https_and_malformed_urls(string invalidValue)
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Cors:AllowedOrigins"] = invalidValue,
            })
            .Build();

        Assert.Throws<InvalidOperationException>(() => Program.ResolveAllowedCorsOrigins(config));
    }

    [Fact]
    public async Task Cors_disabled_by_default_emits_no_cors_headers()
    {
        await using var app = await StartPipelineAsync(allowedOrigins: null);
        var client = app.GetTestClient();

        using var preflight = BuildPreflightRequest("/api/v1/auth/sessions", "https://app.example.com");
        using var preflightResp = await client.SendAsync(preflight, Ct);
        Assert.False(preflightResp.Headers.Contains("Access-Control-Allow-Origin"));
        Assert.False(preflightResp.Headers.Contains("Access-Control-Allow-Credentials"));
        SecurityHeadersUnitTests.AssertSecurityHeaders(preflightResp, expectNoStore: true);

        using var getReq = new HttpRequestMessage(HttpMethod.Get, "/api/v1/server-info");
        getReq.Headers.Add("Origin", "https://app.example.com");
        using var getResp = await client.SendAsync(getReq, Ct);
        Assert.Equal(HttpStatusCode.OK, getResp.StatusCode);
        Assert.False(getResp.Headers.Contains("Access-Control-Allow-Origin"));
        SecurityHeadersUnitTests.AssertSecurityHeaders(getResp, expectNoStore: true);
    }

    [Fact]
    public async Task Cors_enabled_allows_only_configured_https_origins_and_preserves_security_headers()
    {
        await using var app = await StartPipelineAsync("https://app.example.com");
        var client = app.GetTestClient();

        using var allowedPreflight = BuildPreflightRequest("/api/v1/protected", "https://app.example.com");
        using var allowedPreflightResp = await client.SendAsync(allowedPreflight, Ct);
        Assert.Equal(HttpStatusCode.NoContent, allowedPreflightResp.StatusCode);
        Assert.Equal("https://app.example.com", Assert.Single(allowedPreflightResp.Headers.GetValues("Access-Control-Allow-Origin")));
        Assert.Equal("true", Assert.Single(allowedPreflightResp.Headers.GetValues("Access-Control-Allow-Credentials")));
        Assert.Contains("Authorization", Assert.Single(allowedPreflightResp.Headers.GetValues("Access-Control-Allow-Headers")), StringComparison.OrdinalIgnoreCase);
        Assert.Contains("POST", Assert.Single(allowedPreflightResp.Headers.GetValues("Access-Control-Allow-Methods")), StringComparison.OrdinalIgnoreCase);
        SecurityHeadersUnitTests.AssertSecurityHeaders(allowedPreflightResp, expectNoStore: true);

        using var allowedGet = new HttpRequestMessage(HttpMethod.Get, "/api/v1/server-info");
        allowedGet.Headers.Add("Origin", "https://app.example.com");
        using var allowedGetResp = await client.SendAsync(allowedGet, Ct);
        Assert.Equal(HttpStatusCode.OK, allowedGetResp.StatusCode);
        Assert.Equal("https://app.example.com", Assert.Single(allowedGetResp.Headers.GetValues("Access-Control-Allow-Origin")));
        Assert.Equal("true", Assert.Single(allowedGetResp.Headers.GetValues("Access-Control-Allow-Credentials")));
        Assert.Contains("Content-Disposition", Assert.Single(allowedGetResp.Headers.GetValues("Access-Control-Expose-Headers")), StringComparison.OrdinalIgnoreCase);
        SecurityHeadersUnitTests.AssertSecurityHeaders(allowedGetResp, expectNoStore: true);

        using var deniedPreflight = BuildPreflightRequest("/api/v1/protected", "https://evil.example.com");
        using var deniedPreflightResp = await client.SendAsync(deniedPreflight, Ct);
        Assert.False(deniedPreflightResp.Headers.Contains("Access-Control-Allow-Origin"));
        Assert.False(deniedPreflightResp.Headers.Contains("Access-Control-Allow-Credentials"));
        SecurityHeadersUnitTests.AssertSecurityHeaders(deniedPreflightResp, expectNoStore: true);

        using var deniedGet = new HttpRequestMessage(HttpMethod.Get, "/api/v1/server-info");
        deniedGet.Headers.Add("Origin", "https://evil.example.com");
        using var deniedGetResp = await client.SendAsync(deniedGet, Ct);
        Assert.Equal(HttpStatusCode.OK, deniedGetResp.StatusCode);
        Assert.False(deniedGetResp.Headers.Contains("Access-Control-Allow-Origin"));
        Assert.False(deniedGetResp.Headers.Contains("Access-Control-Allow-Credentials"));
        SecurityHeadersUnitTests.AssertSecurityHeaders(deniedGetResp, expectNoStore: true);
    }

    internal static HttpRequestMessage BuildPreflightRequest(string path, string origin)
    {
        var req = new HttpRequestMessage(HttpMethod.Options, path);
        req.Headers.Add("Origin", origin);
        req.Headers.Add("Access-Control-Request-Method", "POST");
        req.Headers.Add("Access-Control-Request-Headers", "Authorization, Content-Type");
        return req;
    }

    private static async Task<WebApplication> StartPipelineAsync(string? allowedOrigins)
    {
        var builder = WebApplication.CreateBuilder();
        builder.WebHost.UseTestServer();
        if (allowedOrigins is not null)
        {
            builder.Configuration.AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Cors:AllowedOrigins"] = allowedOrigins,
            });
        }

        builder.Services.AddAuthorization();
        builder.Services.AddCors();
        builder.Services.AddOptions<CorsOptions>()
            .Configure<IConfiguration>(Program.ConfigureCors);

        var app = builder.Build();
        app.Use(async (context, next) =>
        {
            context.Response.OnStarting(() =>
            {
                Program.ApplySecurityHeaders(context);
                return Task.CompletedTask;
            });

            await next();
        });

        var resolvedOrigins = Program.ResolveAllowedCorsOrigins(app.Configuration);
        if (resolvedOrigins.Length > 0)
        {
            app.UseCors(Program.ConfiguredCorsPolicyName);
        }

        app.UseAuthorization();
        app.MapGet("/api/v1/server-info", () => Results.Ok(new { app = "GranaPaCa" })).AllowAnonymous();
        app.MapPost("/api/v1/protected", () => Results.Ok()).RequireAuthorization();

        await app.StartAsync(Ct);
        return app;
    }
}

public sealed class CorsConfigurationIntegrationTests : IAsyncLifetime
{
    private readonly ApiFactory _api = new();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public ValueTask InitializeAsync() => _api.InitializeAsync();
    public ValueTask DisposeAsync() => _api.DisposeAsync();

    [Fact]
    public async Task Api_keeps_cors_disabled_by_default()
    {
        var client = _api.CreateClient();
        using var req = new HttpRequestMessage(HttpMethod.Get, "/api/v1/server-info");
        req.Headers.Add("Origin", "https://app.example.com");

        using var resp = await client.SendAsync(req, Ct);
        Assert.Equal(HttpStatusCode.OK, resp.StatusCode);
        Assert.False(resp.Headers.Contains("Access-Control-Allow-Origin"));
        SecurityHeadersUnitTests.AssertSecurityHeaders(resp, expectNoStore: true);
    }

    [Fact]
    public async Task Api_allows_explicit_https_origin_and_blocks_other_origins()
    {
        await using var corsFactory = _api.WithWebHostBuilder(builder =>
            builder.UseSetting("Cors:AllowedOrigins", "https://app.example.com"));
        var client = corsFactory.CreateClient();

        using var allowedPreflight = CorsConfigurationUnitTests.BuildPreflightRequest("/api/v1/auth/sessions", "https://app.example.com");
        using var allowedPreflightResp = await client.SendAsync(allowedPreflight, Ct);
        Assert.Equal(HttpStatusCode.NoContent, allowedPreflightResp.StatusCode);
        Assert.Equal("https://app.example.com", Assert.Single(allowedPreflightResp.Headers.GetValues("Access-Control-Allow-Origin")));
        Assert.Equal("true", Assert.Single(allowedPreflightResp.Headers.GetValues("Access-Control-Allow-Credentials")));
        SecurityHeadersUnitTests.AssertSecurityHeaders(allowedPreflightResp, expectNoStore: true);

        using var allowedGet = new HttpRequestMessage(HttpMethod.Get, "/api/v1/server-info");
        allowedGet.Headers.Add("Origin", "https://app.example.com");
        using var allowedGetResp = await client.SendAsync(allowedGet, Ct);
        Assert.Equal(HttpStatusCode.OK, allowedGetResp.StatusCode);
        Assert.Equal("https://app.example.com", Assert.Single(allowedGetResp.Headers.GetValues("Access-Control-Allow-Origin")));
        SecurityHeadersUnitTests.AssertSecurityHeaders(allowedGetResp, expectNoStore: true);

        using var deniedPreflight = CorsConfigurationUnitTests.BuildPreflightRequest("/api/v1/auth/sessions", "https://evil.example.com");
        using var deniedPreflightResp = await client.SendAsync(deniedPreflight, Ct);
        Assert.False(deniedPreflightResp.Headers.Contains("Access-Control-Allow-Origin"));
        Assert.False(deniedPreflightResp.Headers.Contains("Access-Control-Allow-Credentials"));

        using var deniedGet = new HttpRequestMessage(HttpMethod.Get, "/api/v1/server-info");
        deniedGet.Headers.Add("Origin", "https://evil.example.com");
        using var deniedGetResp = await client.SendAsync(deniedGet, Ct);
        Assert.Equal(HttpStatusCode.OK, deniedGetResp.StatusCode);
        Assert.False(deniedGetResp.Headers.Contains("Access-Control-Allow-Origin"));
    }
}
