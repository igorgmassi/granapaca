using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using GranaPaCa.Api;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace GranaPaCa.Tests;

public sealed class SecurityHeadersUnitTests
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Theory]
    [InlineData("/api/v1/server-info", true)]
    [InlineData("/api", true)]
    [InlineData("/API/v1/auth/login", true)]
    [InlineData("/apiv2/test", false)]
    [InlineData("/health", false)]
    public void ApplySecurityHeaders_sets_security_headers_and_scopes_nostore_to_api(string path, bool expectNoStore)
    {
        var context = new DefaultHttpContext();
        context.Request.Path = path;

        Program.ApplySecurityHeaders(context);

        Assert.Equal("nosniff", context.Response.Headers.XContentTypeOptions.ToString());
        Assert.Equal("DENY", context.Response.Headers.XFrameOptions.ToString());
        Assert.Equal("no-referrer", context.Response.Headers["Referrer-Policy"].ToString());
        Assert.Equal(expectNoStore ? "no-store" : string.Empty, context.Response.Headers.CacheControl.ToString());
    }

    [Theory]
    [InlineData("no-store, private", "no-store, private")]
    [InlineData("no-store, no-cache, must-revalidate", "no-store, no-cache, must-revalidate")]
    [InlineData("private, max-age=60", "no-store")]
    [InlineData("public, max-age=3600", "no-store")]
    [InlineData("no-cache", "no-store")]
    public void ApplySecurityHeaders_preserves_existing_nostore_and_upgrades_less_restrictive_api_cache_control(
        string initialCacheControl,
        string expectedCacheControl)
    {
        var context = new DefaultHttpContext();
        context.Request.Path = "/api/v1/transactions";
        context.Response.Headers.CacheControl = initialCacheControl;

        Program.ApplySecurityHeaders(context);

        Assert.Equal(expectedCacheControl, context.Response.Headers.CacheControl.ToString());
    }

    [Fact]
    public async Task Security_headers_middleware_applies_headers_on_ok_404_500_and_preserves_restrictive_policy()
    {
        var builder = WebApplication.CreateBuilder();
        builder.WebHost.UseTestServer();
        builder.Services.AddHealthChecks();
        await using var app = builder.Build();

        app.Use(async (context, next) =>
        {
            context.Response.OnStarting(() =>
            {
                Program.ApplySecurityHeaders(context);
                return Task.CompletedTask;
            });

            await next();
        });
        app.UseExceptionHandler(errorApp =>
            errorApp.Run(async context =>
            {
                context.Response.StatusCode = StatusCodes.Status500InternalServerError;
                await context.Response.WriteAsync("error");
            }));

        app.MapGet("/plain", () => Results.Ok("ok"));
        app.MapHealthChecks("/health").AllowAnonymous();
        app.MapGet("/api/v1/server-info", () => Results.Ok(new { app = "GranaPaCa" }));
        app.MapGet("/api/v1/custom-nostore", (HttpContext ctx) =>
        {
            ctx.Response.Headers.CacheControl = "no-store, no-cache, max-age=0";
            return Results.Ok();
        });
        app.MapGet("/api/v1/boom", () => Results.Extensions.ThrowBoom());

        await app.StartAsync(Ct);
        var client = app.GetTestClient();

        using var apiResponse = await client.GetAsync("/api/v1/server-info", Ct);
        Assert.Equal(HttpStatusCode.OK, apiResponse.StatusCode);
        AssertSecurityHeaders(apiResponse, expectNoStore: true);

        using var customResponse = await client.GetAsync("/api/v1/custom-nostore", Ct);
        Assert.Equal(HttpStatusCode.OK, customResponse.StatusCode);
        AssertSecurityHeaders(customResponse, expectNoStore: false);
        Assert.Equal("no-store, no-cache, max-age=0", customResponse.Headers.CacheControl?.ToString());

        using var plainResponse = await client.GetAsync("/plain", Ct);
        Assert.Equal(HttpStatusCode.OK, plainResponse.StatusCode);
        AssertSecurityHeaders(plainResponse, expectNoStore: false);
        Assert.Null(plainResponse.Headers.CacheControl);

        using var healthResponse = await client.GetAsync("/health", Ct);
        Assert.Equal(HttpStatusCode.OK, healthResponse.StatusCode);
        AssertSecurityHeaders(healthResponse, expectNoStore: false);
        Assert.Equal("no-store, no-cache", healthResponse.Headers.CacheControl?.ToString());

        using var notFoundResponse = await client.GetAsync("/api/v1/missing", Ct);
        Assert.Equal(HttpStatusCode.NotFound, notFoundResponse.StatusCode);
        AssertSecurityHeaders(notFoundResponse, expectNoStore: true);

        using var errorResponse = await client.GetAsync("/api/v1/boom", Ct);
        Assert.Equal(HttpStatusCode.InternalServerError, errorResponse.StatusCode);
        AssertSecurityHeaders(errorResponse, expectNoStore: true);
    }

    internal static void AssertSecurityHeaders(HttpResponseMessage response, bool expectNoStore)
    {
        Assert.Equal("nosniff", Assert.Single(response.Headers.GetValues("X-Content-Type-Options")));
        Assert.Equal("DENY", Assert.Single(response.Headers.GetValues("X-Frame-Options")));
        Assert.Equal("no-referrer", Assert.Single(response.Headers.GetValues("Referrer-Policy")));
        if (expectNoStore)
        {
            Assert.NotNull(response.Headers.CacheControl);
            Assert.True(response.Headers.CacheControl!.NoStore);
        }
    }
}

file static class ThrowBoomExtensions
{
    public static IResult ThrowBoom(this IResultExtensions _) =>
        throw new InvalidOperationException("synthetic failure");
}

public sealed class SecurityHeadersIntegrationTests : IAsyncLifetime
{
    private readonly ApiFactory _api = new();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public ValueTask InitializeAsync() => _api.InitializeAsync();
    public ValueTask DisposeAsync() => _api.DisposeAsync();

    [Fact]
    public async Task Api_emits_security_headers_and_nostore_on_server_info_health_401_and_authenticated_endpoint()
    {
        var client = _api.CreateClient();

        using var serverInfoResp = await client.GetAsync("/api/v1/server-info", Ct);
        Assert.Equal(HttpStatusCode.OK, serverInfoResp.StatusCode);
        SecurityHeadersUnitTests.AssertSecurityHeaders(serverInfoResp, expectNoStore: true);

        using var healthResp = await client.GetAsync("/health", Ct);
        Assert.Equal(HttpStatusCode.OK, healthResp.StatusCode);
        SecurityHeadersUnitTests.AssertSecurityHeaders(healthResp, expectNoStore: false);
        Assert.Equal("no-store, no-cache", healthResp.Headers.CacheControl?.ToString());

        using var unauthResp = await client.GetAsync("/api/v1/auth/sessions", Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, unauthResp.StatusCode);
        SecurityHeadersUnitTests.AssertSecurityHeaders(unauthResp, expectNoStore: true);

        const string email = "headers@demo.local";
        const string secret = "SenhaForte!2026#Test";

        (await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName = "Headers Demo",
            password = secret,
        }, Ct)).EnsureSuccessStatusCode();

        var loginResp = await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password = secret }, Ct);
        loginResp.EnsureSuccessStatusCode();
        var pendingToken = (await loginResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("pendingToken").GetString()!;

        var totpSetupResp = await client.PostAsJsonAsync("/api/v1/auth/totp/setup", new { pendingToken }, Ct);
        totpSetupResp.EnsureSuccessStatusCode();
        var manualKey = (await totpSetupResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("manualKey").GetString()!;

        var confirmResp = await client.PostAsJsonAsync("/api/v1/auth/totp/confirm", new
        {
            pendingToken,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey),
        }, Ct);
        confirmResp.EnsureSuccessStatusCode();
        var accessToken = (await confirmResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("accessToken").GetString()!;

        using var authReq = new HttpRequestMessage(HttpMethod.Get, "/api/v1/auth/sessions");
        authReq.Headers.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        using var authResp = await client.SendAsync(authReq, Ct);
        Assert.Equal(HttpStatusCode.OK, authResp.StatusCode);
        SecurityHeadersUnitTests.AssertSecurityHeaders(authResp, expectNoStore: true);
    }
}
