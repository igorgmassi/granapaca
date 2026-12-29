using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Dapper;
using GranaPaCa.Modules.Identity;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace GranaPaCa.Tests;

public sealed class IdentityPasswordAndRevokeUnitTests
{
    [Fact]
    public void RevokeAllSessionsRequest_defaults_keep_current_to_true_when_omitted()
    {
        var emptyPayload = JsonSerializer.Deserialize<RevokeAllSessionsRequest>("{}", new JsonSerializerOptions(JsonSerializerDefaults.Web));
        var explicitNull = JsonSerializer.Deserialize<RevokeAllSessionsRequest>("""{"keepCurrent":null}""", new JsonSerializerOptions(JsonSerializerDefaults.Web));
        var explicitFalse = JsonSerializer.Deserialize<RevokeAllSessionsRequest>("""{"keepCurrent":false}""", new JsonSerializerOptions(JsonSerializerDefaults.Web));
        var explicitTrue = JsonSerializer.Deserialize<RevokeAllSessionsRequest>("""{"keepCurrent":true}""", new JsonSerializerOptions(JsonSerializerDefaults.Web));

        Assert.True(emptyPayload?.KeepCurrent ?? true);
        Assert.True(explicitNull?.KeepCurrent ?? true);
        Assert.False(explicitFalse?.KeepCurrent ?? true);
        Assert.True(explicitTrue?.KeepCurrent ?? true);
    }

    [Theory]
    [InlineData(null, false)]
    [InlineData("", false)]
    [InlineData("Short1!", false)]
    [InlineData("alllowercase123!", false)]
    [InlineData("ALLUPPERCASE123!", false)]
    [InlineData("NoDigitsHere!!", false)]
    [InlineData("NoSpecialChar123", false)]
    [InlineData("Password123!", false)]
    [InlineData("NovaSenhaForte!2026#", true)]
    public void PasswordPolicy_enforces_minimum_strength_rules(string? candidate, bool expectedValid)
    {
        var (isValid, errorMessage) = PasswordPolicy.Validate(candidate);
        Assert.Equal(expectedValid, isValid);
        Assert.Equal(expectedValid, errorMessage is null);
    }
}

public sealed class IdentityPasswordAndRevokeTests : IAsyncLifetime
{
    private readonly ApiFactory _api = new();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public ValueTask InitializeAsync() => _api.InitializeAsync();
    public ValueTask DisposeAsync() => _api.DisposeAsync();

    [Fact]
    public async Task Password_and_revoke_all_reject_unauthenticated_requests_with_401()
    {
        var client = _api.CreateClient();

        var pwdResp = await client.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = "OldPassword!2026#",
            newPassword = "NewPassword!2026#",
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, pwdResp.StatusCode);

        var revokeResp = await client.PostAsJsonAsync("/api/v1/auth/sessions/revoke-all", new
        {
            keepCurrent = true,
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, revokeResp.StatusCode);
    }

    [Fact]
    public async Task Change_password_validates_inputs_rotates_current_session_and_revokes_other_sessions()
    {
        var (client1, email, initialPassword, manualKey, initialRefresh1) = await CreateOwnerWithSessionAsync(
            email: "pwd-owner@demo.local",
            displayName: "Pessoa Troca Senha",
            confirmStepOffset: -1);

        var client2 = _api.CreateClient();
        var secondLogin = await client2.PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password = initialPassword,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: 0),
            deviceName = "Notebook Secundario",
        }, Ct);
        secondLogin.EnsureSuccessStatusCode();
        var secondAccess = (await secondLogin.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("accessToken").GetString()!;
        client2.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", secondAccess);

        const string newPassword = "NovaSenhaSegura!2026#X";

        Assert.Equal(HttpStatusCode.BadRequest, (await client1.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = "",
            newPassword,
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.BadRequest, (await client1.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = initialPassword,
            newPassword = "fraca",
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.BadRequest, (await client1.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = initialPassword,
            newPassword = "Password123!",
        }, Ct)).StatusCode);

        var wrongCurrentResp = await client1.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = "SenhaErrada!2026#Z",
            newPassword,
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, wrongCurrentResp.StatusCode);
        Assert.Equal("invalid_current_password", (await wrongCurrentResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("error").GetString());

        var samePasswordResp = await client1.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = initialPassword,
            newPassword = initialPassword,
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, samePasswordResp.StatusCode);
        Assert.Equal("same_password", (await samePasswordResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("error").GetString());

        var oldAccess1 = client1.DefaultRequestHeaders.Authorization!.Parameter!;
        var changeResp = await client1.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = initialPassword,
            newPassword,
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, changeResp.StatusCode);

        var changeJson = await changeResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal("password_changed", changeJson.GetProperty("status").GetString());
        Assert.Equal(1, changeJson.GetProperty("revokedOtherSessions").GetInt32());
        var rotatedAccess = changeJson.GetProperty("accessToken").GetString()!;
        var rotatedRefresh = changeJson.GetProperty("refreshToken").GetString()!;
        Assert.NotEqual(oldAccess1, rotatedAccess);
        Assert.NotEqual(initialRefresh1, rotatedRefresh);

        using (var oldCurrentReq = new HttpRequestMessage(HttpMethod.Get, "/api/v1/auth/sessions"))
        {
            oldCurrentReq.Headers.Authorization = new AuthenticationHeaderValue("Bearer", oldAccess1);
            Assert.Equal(HttpStatusCode.Unauthorized, (await _api.CreateClient().SendAsync(oldCurrentReq, Ct)).StatusCode);
        }

        Assert.Equal(HttpStatusCode.Unauthorized, (await _api.CreateClient().PostAsJsonAsync("/api/v1/auth/refresh", new
        {
            refreshToken = initialRefresh1,
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.Unauthorized, (await client2.GetAsync("/api/v1/auth/sessions", Ct)).StatusCode);

        var rotatedClient = _api.CreateClient();
        rotatedClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", rotatedAccess);
        var sessionsAfter = await rotatedClient.GetFromJsonAsync<JsonElement>("/api/v1/auth/sessions", Ct);
        Assert.Equal(1, sessionsAfter.GetArrayLength());

        var loginWithOld = await _api.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password = initialPassword,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: 1),
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, loginWithOld.StatusCode);

        var loginWithNew = await _api.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password = newPassword,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: 1),
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, loginWithNew.StatusCode);

        await using var cmd = _api.Services.GetRequiredService<NpgsqlDataSource>()
            .CreateCommand("SELECT password_hash FROM identity.owner WHERE email = @Email");
        cmd.Parameters.AddWithValue("Email", email);
        var storedHash = (string)(await cmd.ExecuteScalarAsync(Ct))!;
        Assert.StartsWith("$argon2id$", storedHash, StringComparison.Ordinal);
        Assert.DoesNotContain(newPassword, storedHash, StringComparison.Ordinal);
        Assert.DoesNotContain(initialPassword, storedHash, StringComparison.Ordinal);
    }

    [Fact]
    public async Task Change_password_enforces_rate_limit_and_rejects_oversized_current_password()
    {
        var (client, _, initialPassword, _, _) = await CreateOwnerWithSessionAsync(
            email: "pwd-rl@demo.local",
            displayName: "Pessoa Rate Limit");

        var oversizedResp = await client.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = new string('A', 20_000),
            newPassword = "NovaSenhaForte!2026#R",
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, oversizedResp.StatusCode);
        Assert.Equal("invalid_current_password", (await oversizedResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("error").GetString());

        for (var i = 0; i < 4; i++)
        {
            var resp = await client.PostAsJsonAsync("/api/v1/auth/password", new
            {
                currentPassword = "SenhaErrada!2026#R",
                newPassword = "NovaSenhaForte!2026#R",
            }, Ct);
            Assert.Equal(HttpStatusCode.BadRequest, resp.StatusCode);
        }

        var blockedResp = await client.PostAsJsonAsync("/api/v1/auth/password", new
        {
            currentPassword = initialPassword,
            newPassword = "NovaSenhaForte!2026#R",
        }, Ct);
        Assert.Equal(HttpStatusCode.TooManyRequests, blockedResp.StatusCode);
        Assert.Equal("rate_limited", (await blockedResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("error").GetString());
    }

    [Fact]
    public async Task Revoke_all_supports_default_keep_current_full_revoke_and_owner_isolation()
    {
        var (client1, email, password, manualKey, _) = await CreateOwnerWithSessionAsync(
            email: "revoke-all@demo.local",
            displayName: "Pessoa Revoke All");

        var otherOwnerClient = await CreateSecondaryOwnerClientAsync();

        var dataSource = _api.Services.GetRequiredService<NpgsqlDataSource>();
        var sessionService = new SessionService(dataSource);

        await using var conn = await dataSource.OpenConnectionAsync(Ct);
        var ownerA = await conn.QuerySingleAsync<OwnerIdentityRow>(new CommandDefinition(
            "SELECT id AS Id, household_id AS HouseholdId, email AS Email, display_name AS DisplayName FROM identity.owner WHERE email = @Email",
            new { Email = email },
            cancellationToken: Ct));
        var summaryA = new OwnerSummary(ownerA.Id, ownerA.HouseholdId, ownerA.Email, ownerA.DisplayName);

        var extraSession1 = await sessionService.CreateSessionAsync(summaryA, "Tablet Demo", Ct);
        var extraSession2 = await sessionService.CreateSessionAsync(summaryA, "Desktop Demo", Ct);

        using (var emptyBodyReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/auth/sessions/revoke-all"))
        {
            var defaultResp = await client1.SendAsync(emptyBodyReq, Ct);
            Assert.Equal(HttpStatusCode.OK, defaultResp.StatusCode);
            var defaultJson = await defaultResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
            Assert.Equal(2, defaultJson.GetProperty("revokedCount").GetInt32());
            Assert.True(defaultJson.GetProperty("keptCurrent").GetBoolean());
        }

        Assert.Equal(HttpStatusCode.OK, (await client1.GetAsync("/api/v1/auth/sessions", Ct)).StatusCode);

        using (var extraReq = new HttpRequestMessage(HttpMethod.Get, "/api/v1/auth/sessions"))
        {
            extraReq.Headers.Authorization = new AuthenticationHeaderValue("Bearer", extraSession1.AccessToken);
            Assert.Equal(HttpStatusCode.Unauthorized, (await _api.CreateClient().SendAsync(extraReq, Ct)).StatusCode);
        }

        using (var extraReq2 = new HttpRequestMessage(HttpMethod.Get, "/api/v1/auth/sessions"))
        {
            extraReq2.Headers.Authorization = new AuthenticationHeaderValue("Bearer", extraSession2.AccessToken);
            Assert.Equal(HttpStatusCode.Unauthorized, (await _api.CreateClient().SendAsync(extraReq2, Ct)).StatusCode);
        }

        var extraSession3 = await sessionService.CreateSessionAsync(summaryA, "Backup Demo", Ct);
        var revokeAllResp = await client1.PostAsJsonAsync("/api/v1/auth/sessions/revoke-all", new
        {
            keepCurrent = false,
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, revokeAllResp.StatusCode);
        var revokeAllJson = await revokeAllResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal(2, revokeAllJson.GetProperty("revokedCount").GetInt32());
        Assert.False(revokeAllJson.GetProperty("keptCurrent").GetBoolean());

        Assert.Equal(HttpStatusCode.Unauthorized, (await client1.GetAsync("/api/v1/auth/sessions", Ct)).StatusCode);

        using (var extraReq3 = new HttpRequestMessage(HttpMethod.Get, "/api/v1/auth/sessions"))
        {
            extraReq3.Headers.Authorization = new AuthenticationHeaderValue("Bearer", extraSession3.AccessToken);
            Assert.Equal(HttpStatusCode.Unauthorized, (await _api.CreateClient().SendAsync(extraReq3, Ct)).StatusCode);
        }

        Assert.Equal(HttpStatusCode.OK, (await otherOwnerClient.GetAsync("/api/v1/auth/sessions", Ct)).StatusCode);

        var relogin = await _api.CreateClient().PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: 1),
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, relogin.StatusCode);
    }

    private async Task<(HttpClient Client, string Email, string Password, string ManualKey, string RefreshToken)>
        CreateOwnerWithSessionAsync(string email, string displayName, int confirmStepOffset = 0)
    {
        var client = _api.CreateClient();
        const string password = "SenhaForte!2026#Test";

        (await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName,
            password,
        }, Ct)).EnsureSuccessStatusCode();

        var loginResp = await client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password,
            deviceName = "Dispositivo Principal",
        }, Ct);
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
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: confirmStepOffset),
        }, Ct);
        confirmResp.EnsureSuccessStatusCode();
        var confirmJson = await confirmResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        var accessToken = confirmJson.GetProperty("accessToken").GetString()!;
        var refreshToken = confirmJson.GetProperty("refreshToken").GetString()!;

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        return (client, email, password, manualKey, refreshToken);
    }

    private async Task<HttpClient> CreateSecondaryOwnerClientAsync()
    {
        var dataSource = _api.Services.GetRequiredService<NpgsqlDataSource>();
        var householdId = Guid.CreateVersion7();
        var ownerId = Guid.CreateVersion7();
        var email = $"revoke-b-{Guid.NewGuid():N}@demo.local";
        const string displayName = "Pessoa Isolada B";
        var passwordHash = PasswordHasher.Hash($"Demo!{Guid.NewGuid():N}#B");

        await using var connection = await dataSource.OpenConnectionAsync(Ct);
        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO identity.household (id, name, timezone)
            VALUES (@Id, @Name, 'America/Sao_Paulo')
            """,
            new { Id = householdId, Name = "Casa Sintetica B" },
            cancellationToken: Ct));

        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO identity.owner (id, household_id, email, display_name, password_hash, totp_enabled)
            VALUES (@Id, @HouseholdId, @Email, @DisplayName, @PasswordHash, true)
            """,
            new
            {
                Id = ownerId,
                HouseholdId = householdId,
                Email = email,
                DisplayName = displayName,
                PasswordHash = passwordHash,
            },
            cancellationToken: Ct));

        var sessionService = new SessionService(dataSource);
        var issued = await sessionService.CreateSessionAsync(
            new OwnerSummary(ownerId, householdId, email, displayName),
            "Dispositivo B",
            Ct);

        var client = _api.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", issued.AccessToken);
        return client;
    }

    private sealed class OwnerIdentityRow
    {
        public Guid Id { get; init; }
        public Guid HouseholdId { get; init; }
        public string Email { get; init; } = string.Empty;
        public string DisplayName { get; init; } = string.Empty;
    }
}
