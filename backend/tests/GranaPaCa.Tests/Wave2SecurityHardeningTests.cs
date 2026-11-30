using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using GranaPaCa.Api;
using GranaPaCa.Modules.Assistant;
using GranaPaCa.Modules.Identity;
using GranaPaCa.Modules.Keyring.Contracts;
using GranaPaCa.Modules.Receipts;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Http;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;
using Npgsql;

namespace GranaPaCa.Tests;

public sealed class Wave2SecurityUnitTests
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Theory]
    [InlineData("127.0.0.1", false, false)]
    [InlineData("10.0.0.5", false, false)]
    [InlineData("172.16.0.10", false, false)]
    [InlineData("192.168.1.50", false, false)]
    [InlineData("100.64.0.1", false, false)]
    [InlineData("169.254.169.254", false, false)]
    [InlineData("169.254.169.254", true, false)]
    [InlineData("0.0.0.0", false, false)]
    [InlineData("0.0.0.0", true, false)]
    [InlineData("198.18.0.1", false, false)]
    [InlineData("198.18.0.1", true, false)]
    [InlineData("224.0.0.1", false, false)]
    [InlineData("224.0.0.1", true, false)]
    [InlineData("255.255.255.255", true, false)]
    [InlineData("::1", false, false)]
    [InlineData("::", true, false)]
    [InlineData("fe80::1", false, false)]
    [InlineData("fe80::1", true, false)]
    [InlineData("fc00::1", false, false)]
    [InlineData("ff02::1", false, false)]
    [InlineData("ff02::1", true, false)]
    [InlineData("64:ff9b::169.254.169.254", false, false)]
    [InlineData("64:ff9b::169.254.169.254", true, false)]
    [InlineData("2001::1", false, false)]
    [InlineData("2001::1", true, false)]
    [InlineData("2002:7f00:0001::1", false, false)]
    [InlineData("2002:7f00:0001::1", true, false)]
    [InlineData("::ffff:127.0.0.1", false, false)]
    [InlineData("::ffff:169.254.169.254", true, false)]
    [InlineData("127.0.0.1", true, true)]
    [InlineData("192.168.1.50", true, true)]
    [InlineData("8.8.8.8", false, true)]
    [InlineData("1.1.1.1", false, true)]
    public void ExternalAiNetworkGuard_validates_ip_ranges_for_cloud_and_local_providers(
        string ipString,
        bool allowLocal,
        bool expectedAllowed)
    {
        var ip = IPAddress.Parse(ipString);
        Assert.Equal(expectedAllowed, ExternalAiNetworkGuard.IsIpAllowed(ip, allowLocal));
    }

    [Fact]
    public async Task ExternalAiNetworkGuard_connect_callback_blocks_dns_rebinding_and_disables_redirects()
    {
        using var handler = ExternalAiNetworkGuard.CreateHttpMessageHandler(
            (_, _) => Task.FromResult(new[]
            {
                IPAddress.Parse("93.184.216.34"),
                IPAddress.Parse("127.0.0.1"),
            }));

        Assert.False(handler.AllowAutoRedirect);

        using var httpClient = new HttpClient(handler);
        var aiClient = new ExternalAiProviderClient(httpClient, NullLogger<ExternalAiProviderClient>.Instance);

        // Even when DNS mixes a public IP with 127.0.0.1, ConnectCallback rejects it and falls back cleanly (no throw).
        var result = await aiClient.TryCompleteAsync(
            new ExternalCompletionRequest(
                Provider: "openai",
                Model: "gpt-4o-mini",
                BaseUrl: "https://api.openai.com/v1/",
                ApiKey: "chave-ficticia-valid-123",
                SystemPrompt: "Sistema",
                UserPrompt: "Pergunta"),
            Ct);

        Assert.Null(result);
    }

    [Fact]
    public async Task ExternalAiProviderClient_rejects_oversized_response_redirects_and_malformed_api_keys_without_throwing()
    {
        // 1. Oversized (> 2 MiB) response is rejected cleanly without buffering unbounded memory.
        var oversizedHandler = new StubHttpHandler(_ =>
        {
            var huge = "{\"choices\":[{\"message\":{\"content\":\"" + new string('a', ExternalAiProviderClient.MaxResponseBytes + 1024) + "\"}}]}";
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(huge, Encoding.UTF8, "application/json"),
            };
        });

        using var oversizedHttp = new HttpClient(oversizedHandler);
        var oversizedClient = new ExternalAiProviderClient(oversizedHttp, NullLogger<ExternalAiProviderClient>.Instance);
        var oversizedReply = await oversizedClient.TryCompleteAsync(
            new ExternalCompletionRequest("openai", "gpt-4o-mini", null, "chave-valida-123", "Sys", "User"),
            Ct);
        Assert.Null(oversizedReply);

        // 2. 302 redirect response is NOT treated as success and returns null cleanly.
        var redirectHandler = new StubHttpHandler(_ =>
        {
            var resp = new HttpResponseMessage(HttpStatusCode.Found);
            resp.Headers.Location = new Uri("http://169.254.169.254/latest/meta-data");
            return resp;
        });

        using var redirectHttp = new HttpClient(redirectHandler);
        var redirectClient = new ExternalAiProviderClient(redirectHttp, NullLogger<ExternalAiProviderClient>.Instance);
        var redirectReply = await redirectClient.TryCompleteAsync(
            new ExternalCompletionRequest("google", "gemini-2.5-flash-lite", null, "chave-valida-123", "Sys", "User"),
            Ct);
        Assert.Null(redirectReply);

        // 3. Malformed API key (CRLF / spaces / non-ASCII) never throws FormatException (no HTTP 500).
        var neverCalledHandler = new StubHttpHandler(_ => throw new InvalidOperationException("Should not be called."));
        using var neverCalledHttp = new HttpClient(neverCalledHandler);
        var badKeyClient = new ExternalAiProviderClient(neverCalledHttp, NullLogger<ExternalAiProviderClient>.Instance);
        foreach (var badKey in new[] { "key\r\nX-Injected: 1", "key with spaces", "chave-com-acento-ç" })
        {
            var reply = await badKeyClient.TryCompleteAsync(
                new ExternalCompletionRequest("anthropic", "claude-3-5-haiku-latest", null, badKey, "Sys", "User"),
                Ct);
            Assert.Null(reply);
        }
    }

    [Theory]
    [InlineData("google", "https://generativelanguage.googleapis.com/v1beta", true)]
    [InlineData("google", "https://evil.nip.io/v1beta", false)]
    [InlineData("groq", "https://api.groq.com/openai/v1/", true)]
    [InlineData("groq", "https://api.groq.com.evil.example/v1/", false)]
    [InlineData("openrouter", "https://openrouter.ai/api/v1/", true)]
    [InlineData("openrouter", "https://openrouter.example.com/api/v1/", false)]
    [InlineData("openai", "https://api.openai.com/v1/", true)]
    [InlineData("openai", "https://api.openai.com:8443/v1/", false)]
    [InlineData("anthropic", "https://api.anthropic.com/v1/", true)]
    [InlineData("anthropic", "https://127.0.0.1.nip.io/v1/", false)]
    public void AssistantService_restricts_named_cloud_providers_to_official_https_domains(
        string provider,
        string baseUrl,
        bool expectedValid)
    {
        var ok = AssistantService.TryValidateProviderBaseUrl(provider, baseUrl, out _, out _);
        Assert.Equal(expectedValid, ok);
    }

    [Fact]
    public void PrivacyPseudonymizer_handles_subtokens_owner_household_phones_pix_uuid_and_word_boundaries()
    {
        var pseudonymizer = new PrivacyPseudonymizer();
        var bankToken = pseudonymizer.RegisterBank("Banco");
        var accountToken = pseudonymizer.RegisterAccount("Conta");
        pseudonymizer.RegisterMerchant("PIX JOÃO CARLOS SILVA");
        pseudonymizer.RegisterPerson("Fernanda Albuquerque");
        pseudonymizer.RegisterHousehold("Residência Albuquerque");
        pseudonymizer.RegisterEmail("fernanda.albuquerque@exemplo.local");

        const string input =
            "Saldo em contas do Banco e [BANCO_1]: Fernanda Albuquerque da Residência Albuquerque " +
            "(fernanda.albuquerque@exemplo.local) perguntou quanto pagou pro Joao Carlos via " +
            "+5511999998888, 5511988887777, fixo 1133334444 e chave Pix 550e8400e29b41d4a716446655440000.";

        var sanitized = pseudonymizer.SanitizeAndPseudonymize(input);

        // Word boundaries prevent corrupting "contas" and placeholder protection prevents corrupting "[BANCO_1]".
        Assert.Contains("Saldo em contas", sanitized);
        Assert.Contains(bankToken, sanitized);
        Assert.DoesNotContain($"[{accountToken}", sanitized);
        Assert.DoesNotContain("[[", sanitized);

        // Partial names, owner name, household name, email, international/10-digit phones, and 32-hex Pix UUID are hidden.
        Assert.DoesNotContain("Joao", sanitized, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Carlos", sanitized, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Fernanda", sanitized, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Albuquerque", sanitized, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("fernanda.albuquerque@exemplo.local", sanitized, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("5511999998888", sanitized);
        Assert.DoesNotContain("5511988887777", sanitized);
        Assert.DoesNotContain("1133334444", sanitized);
        Assert.DoesNotContain("550e8400e29b41d4a716446655440000", sanitized, StringComparison.OrdinalIgnoreCase);

        Assert.Contains("[EMAIL_OCULTO]", sanitized);
        Assert.Contains("[TELEFONE_OCULTO]", sanitized);
        Assert.Contains("[CHAVE_PIX_OCULTA]", sanitized);
    }

    [Fact]
    public void TotpService_returns_exact_matched_step_and_TokenCrypto_generates_12_char_recovery_codes()
    {
        var secret = TotpService.GenerateSecret();
        var now = new DateTimeOffset(2026, 6, 15, 12, 0, 0, TimeSpan.Zero);
        var currentStep = now.ToUnixTimeSeconds() / 30;

        var prevCode = TotpService.ComputeCode(secret, currentStep - 1);
        var currCode = TotpService.ComputeCode(secret, currentStep);
        var nextCode = TotpService.ComputeCode(secret, currentStep + 1);

        Assert.True(TotpService.VerifyCode(secret, prevCode, out var stepPrev, now));
        Assert.Equal(currentStep - 1, stepPrev);

        Assert.True(TotpService.VerifyCode(secret, currCode, out var stepCurr, now));
        Assert.Equal(currentStep, stepCurr);

        Assert.True(TotpService.VerifyCode(secret, nextCode, out var stepNext, now));
        Assert.Equal(currentStep + 1, stepNext);

        Assert.False(TotpService.VerifyCode(secret, "000000", out var stepInvalid, now));
        Assert.Equal(0, stepInvalid);

        var codes = TokenCrypto.GenerateRecoveryCodes(8);
        Assert.Equal(8, codes.Count);
        foreach (var code in codes)
        {
            Assert.Equal(14, code.Length); // XXXX-XXXX-XXXX
            var normalized = TokenCrypto.NormalizeRecoveryCode(code);
            Assert.Equal(12, normalized.Length); // 12 Base32 chars = 60 bits
        }
    }

    [Fact]
    public void Receipts_magic_bytes_and_filename_sanitization_reject_spoofed_files_and_backslashes()
    {
        Assert.True(ReceiptsService.TryValidateMagicBytes("image/jpeg", [0xFF, 0xD8, 0xFF, 0xE0], out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes("image/jpeg", Encoding.UTF8.GetBytes("<html>evil</html>"), out _));

        Assert.True(ReceiptsService.TryValidateMagicBytes("image/png", [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes("image/png", [0xFF, 0xD8, 0xFF, 0xE0], out _));

        Assert.True(ReceiptsService.TryValidateMagicBytes("image/webp", Encoding.ASCII.GetBytes("RIFF1234WEBP"), out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes("image/webp", Encoding.ASCII.GetBytes("RIFF1234AVI "), out _));

        Assert.True(ReceiptsService.TryValidateMagicBytes("application/pdf", Encoding.ASCII.GetBytes("%PDF-1.7\nbody"), out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes("application/pdf", Encoding.UTF8.GetBytes("<script>alert(1)</script>"), out _));

        Assert.True(ReceiptsService.TryValidateMagicBytes("application/xml", Encoding.UTF8.GetBytes("<nfeProc><NFe/></nfeProc>"), out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes(
            "application/xml",
            Encoding.UTF8.GetBytes("<!DOCTYPE foo [<!ENTITY xxe SYSTEM 'file:///etc/passwd'>]><foo/>"),
            out _));

        Assert.Equal("nota.pdf", ReceiptsService.SanitizeFileName(@"..\..\windows\evil\nota.pdf"));
        Assert.Equal("nota.pdf", ReceiptsService.SanitizeFileName("../../linux/evil/nota.pdf"));
    }

    [Fact]
    public void NfceParser_rejects_duplicate_nItem_over_1000_dets_negatives_and_allocation_overflow()
    {
        const string duplicateItemXml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <nfeProc><NFe><infNFe Id="NFe32260300000000000191650010000001231000001234">
              <det nItem="1"><prod><xProd>Arroz</xProd><qCom>1</qCom><vUnCom>10.00</vUnCom><vProd>10.00</vProd></prod></det>
              <det nItem="1"><prod><xProd>Feijão</xProd><qCom>1</qCom><vUnCom>10.00</vUnCom><vProd>10.00</vProd></prod></det>
            </infNFe></NFe></nfeProc>
            """;
        var (dupOk, _, _) = NfceParser.ParseXml(duplicateItemXml);
        Assert.False(dupOk);

        const string negativeValueXml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <nfeProc><NFe><infNFe Id="NFe32260300000000000191650010000001231000001234">
              <det nItem="1"><prod><xProd>Arroz</xProd><qCom>1</qCom><vUnCom>-10.00</vUnCom><vProd>-10.00</vProd></prod></det>
            </infNFe></NFe></nfeProc>
            """;
        var (negOk, _, _) = NfceParser.ParseXml(negativeValueXml);
        Assert.False(negOk);

        var hugeDetBuilder = new StringBuilder();
        hugeDetBuilder.Append("<nfeProc><NFe><infNFe>");
        for (var i = 1; i <= NfceParser.MaxDetItems + 1; i++)
        {
            hugeDetBuilder.Append($"<det nItem=\"{i}\"><prod><xProd>Item {i}</xProd><qCom>1</qCom><vUnCom>1.00</vUnCom><vProd>1.00</vProd></prod></det>");
        }
        hugeDetBuilder.Append("</infNFe></NFe></nfeProc>");
        var (tooManyOk, _, _) = NfceParser.ParseXml(hugeDetBuilder.ToString());
        Assert.False(tooManyOk);

        // TryAllocateExactCents catches OverflowException cleanly instead of throwing 500.
        var overflowItems = new List<ReceiptsService.ReceiptItemRow>
        {
            new(Guid.NewGuid(), Guid.NewGuid(), 1, "Item 1", 1m, long.MaxValue - 10, long.MaxValue - 10, "food"),
            new(Guid.NewGuid(), Guid.NewGuid(), 2, "Item 2", 1m, 1000, 1000, "food"),
        };
        var allocOk = ReceiptsService.TryAllocateExactCents(overflowItems, 10_000, out _, out var allocError);
        Assert.False(allocOk);
        Assert.False(string.IsNullOrWhiteSpace(allocError));
    }

    [Fact]
    public void Program_ConfigureForwardedHeaders_respects_configured_proxies_and_networks_without_opening_all()
    {
        var defaultConfig = new ConfigurationBuilder().Build();
        var defaultOptions = new ForwardedHeadersOptions();
        Program.ConfigureForwardedHeaders(defaultOptions, defaultConfig);

        Assert.Equal(1, defaultOptions.ForwardLimit);
        Assert.NotEmpty(defaultOptions.KnownProxies); // Loopback remains default; never cleared to trust the whole internet.
        Assert.NotEmpty(defaultOptions.KnownIPNetworks); // Loopback network only.

        var customConfig = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?>
            {
                ["Proxy:KnownProxies"] = "172.20.0.2",
                ["Proxy:KnownNetworks"] = "172.20.0.0/16",
                ["Proxy:TrustDockerNetworks"] = "true",
            })
            .Build();
        var customOptions = new ForwardedHeadersOptions();
        Program.ConfigureForwardedHeaders(customOptions, customConfig);

        Assert.Contains(IPAddress.Parse("172.20.0.2"), customOptions.KnownProxies);
        Assert.True(customOptions.KnownIPNetworks.Count >= 4);
    }

    [Fact]
    public void AssistantModule_configures_hardened_SocketsHttpHandler_by_default_and_preserves_custom_test_handlers()
    {
        var config = new ConfigurationBuilder().Build();

        // 1. Default production registration installs SocketsHttpHandler with AllowAutoRedirect = false and ConnectCallback.
        var defaultServices = new ServiceCollection();
        defaultServices.AddAssistantModule(config);
        using (var sp = defaultServices.BuildServiceProvider())
        {
            var options = sp.GetRequiredService<IOptionsMonitor<HttpClientFactoryOptions>>()
                .Get(nameof(ExternalAiProviderClient));
            var builder = sp.GetRequiredService<HttpMessageHandlerBuilder>();
            builder.Name = nameof(ExternalAiProviderClient);
            foreach (var action in options.HttpMessageHandlerBuilderActions)
            {
                action(builder);
            }

            var socketsHandler = Assert.IsType<SocketsHttpHandler>(builder.PrimaryHandler);
            Assert.False(socketsHandler.AllowAutoRedirect);
            Assert.NotNull(socketsHandler.ConnectCallback);
            socketsHandler.Dispose();
        }

        // 2. When tests override via ConfigureHttpClientDefaults with a fake HttpMessageHandler, it is preserved.
        using var fakeHandler = new StubHttpHandler(_ => new HttpResponseMessage(HttpStatusCode.OK));
        var testServices = new ServiceCollection();
        testServices.AddAssistantModule(config);
        testServices.ConfigureHttpClientDefaults(http =>
            http.ConfigurePrimaryHttpMessageHandler(() => fakeHandler));
        using (var sp = testServices.BuildServiceProvider())
        {
            var options = sp.GetRequiredService<IOptionsMonitor<HttpClientFactoryOptions>>()
                .Get(nameof(ExternalAiProviderClient));
            var builder = sp.GetRequiredService<HttpMessageHandlerBuilder>();
            builder.Name = nameof(ExternalAiProviderClient);
            foreach (var action in options.HttpMessageHandlerBuilderActions)
            {
                action(builder);
            }

            Assert.Same(fakeHandler, builder.PrimaryHandler);
        }
    }

    private sealed class StubHttpHandler(Func<HttpRequestMessage, HttpResponseMessage> responder) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request,
            CancellationToken cancellationToken) =>
            Task.FromResult(responder(request));
    }
}

public sealed class Wave2SecurityIntegrationTests : IAsyncLifetime
{
    private readonly ApiFactory _api = new();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public ValueTask InitializeAsync() => _api.InitializeAsync();
    public ValueTask DisposeAsync() => _api.DisposeAsync();

    [Fact]
    public async Task Totp_replay_within_90s_window_is_blocked_on_login_and_purge()
    {
        var (client, email, password, manualKey, confirmTotpCode, _, recoveryCodes) = await CreateAuthenticatedOwnerAsync();

        // Recovery codes must be >= 12 alphanumeric Base32 chars and stored as keyed HMAC-SHA256 (not plain SHA-256).
        Assert.Equal(8, recoveryCodes.Length);
        Assert.All(recoveryCodes, code => Assert.Equal(12, TokenCrypto.NormalizeRecoveryCode(code).Length));

        await using (var cmd = _api.Services.GetRequiredService<NpgsqlDataSource>()
            .CreateCommand("SELECT code_hash FROM identity.recovery_code"))
        await using (var reader = await cmd.ExecuteReaderAsync(Ct))
        {
            var count = 0;
            while (await reader.ReadAsync(Ct))
            {
                var hash = reader.GetString(0);
                Assert.StartsWith("hmac-sha256:v1:", hash, StringComparison.Ordinal);
                Assert.NotEqual(TokenCrypto.HashRecoveryCode(recoveryCodes[0]), hash);
                count++;
            }

            Assert.Equal(8, count);
        }

        // Replaying the exact TOTP code already used during totp/confirm MUST fail on login.
        var replayedLogin = await client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password,
            totpCode = confirmTotpCode,
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, replayedLogin.StatusCode);

        // Using a strictly newer step (+1, still within 90s window) succeeds ONCE...
        var freshCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: 1);
        var freshLogin = await client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            email,
            password,
            totpCode = freshCode,
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, freshLogin.StatusCode);

        // ...and replaying that exact same step (+1) on /api/v1/account/purge MUST be rejected!
        var replayedPurge = await client.PostAsJsonAsync("/api/v1/account/purge", new
        {
            password,
            totpCode = freshCode,
            confirmationText = "APAGAR TUDO",
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, replayedPurge.StatusCode);
    }

    [Fact]
    public async Task Rate_limit_blocks_ip_email_rotation_and_password_over_256_chars()
    {
        var client = _api.CreateClient();
        const string email = "ratelimit@demo.local";
        const string password = "SenhaForte!2026#Test";

        (await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName = "Rate Limit Demo",
            password,
        }, Ct)).EnsureSuccessStatusCode();

        // Password > 256 chars is rejected cleanly with 401 (no Argon2id DoS, no 500).
        var hugePasswordResp = await client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            email = "probe0@demo.local",
            password = new string('A', 20_000),
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, hugePasswordResp.StatusCode);

        // Rotating random emails from the same IP hits the per-IP rate limit (10 failures -> 429).
        for (var i = 1; i <= 9; i++)
        {
            var resp = await client.PostAsJsonAsync("/api/v1/auth/login", new
            {
                email = $"probe{i}@demo.local",
                password = "WrongPassword!2026#",
            }, Ct);
            Assert.Equal(HttpStatusCode.Unauthorized, resp.StatusCode);
        }

        var ipBlockedResp = await client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            email = "brand-new-email@demo.local",
            password = "WrongPassword!2026#",
        }, Ct);
        Assert.Equal(HttpStatusCode.TooManyRequests, ipBlockedResp.StatusCode);
    }

    [Fact]
    public async Task Session_refresh_enforces_180_day_absolute_ceiling()
    {
        var (client, _, _, _, _, refreshToken, _) = await CreateAuthenticatedOwnerAsync();

        var dataSource = _api.Services.GetRequiredService<NpgsqlDataSource>();
        await using (var cmd = dataSource.CreateCommand(
            "UPDATE identity.session SET created_at = now() - interval '181 days'"))
        {
            var rows = await cmd.ExecuteNonQueryAsync(Ct);
            Assert.Equal(1, rows);
        }

        // Both access token and refresh token on a session older than 180 days are rejected immediately.
        var sessionsResp = await client.GetAsync("/api/v1/auth/sessions", Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, sessionsResp.StatusCode);

        var refreshResp = await client.PostAsJsonAsync("/api/v1/auth/refresh", new
        {
            refreshToken,
        }, Ct);
        Assert.Equal(HttpStatusCode.Unauthorized, refreshResp.StatusCode);
    }

    [Fact]
    public async Task Assistant_requires_privacy_consent_and_pseudonymizes_owner_household_and_prev_month()
    {
        var handler = new RecordingAiHandler();
        await using var customFactory = _api.WithWebHostBuilder(builder =>
        {
            builder.ConfigureServices(services =>
            {
                services.ConfigureHttpClientDefaults(http =>
                    http.ConfigurePrimaryHttpMessageHandler(() => handler));
            });
        });

        var (client, _, _, _, _, _, _) = await CreateAuthenticatedOwnerAsync(
            customFactory.CreateClient(),
            email: "carla.monteiro@demo.local",
            displayName: "Carla Monteiro",
            householdName: "Família Monteiro");

        // Configuring an external provider without privacyConsentAccepted = true MUST return 400.
        var missingConsent = await client.PutAsJsonAsync("/api/v1/assistant/provider", new
        {
            provider = "google",
            model = "gemini-2.5-flash-lite",
            apiKey = "chave-ficticia-consent-test",
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, missingConsent.StatusCode);

        // Invalid API key containing CR/LF MUST return 400.
        var badApiKey = await client.PutAsJsonAsync("/api/v1/assistant/provider", new
        {
            provider = "google",
            model = "gemini-2.5-flash-lite",
            apiKey = "chave\r\ninvalida",
            privacyConsentAccepted = true,
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, badApiKey.StatusCode);

        // Seed a previous-month transaction with a person's name.
        (await client.PostAsJsonAsync("/api/v1/transactions/cash", new
        {
            occurredOn = "2026-02-15",
            description = "PIX JOAO CARLOS PEREIRA",
            amountCents = -15000L,
            kind = "expense",
            category = "other",
            essentiality = "flexible",
        }, Ct)).EnsureSuccessStatusCode();

        // Enable external provider WITH explicit consent.
        var withConsent = await client.PutAsJsonAsync("/api/v1/assistant/provider", new
        {
            provider = "google",
            model = "gemini-2.5-flash-lite",
            apiKey = "chave-ficticia-consent-ok",
            privacyConsentAccepted = true,
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, withConsent.StatusCode);
        var providerJson = await withConsent.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.True(providerJson.GetProperty("privacyConsentAccepted").GetBoolean());

        var chatResp = await client.PostAsJsonAsync("/api/v1/assistant/chat", new
        {
            message = "Carla Monteiro da Família Monteiro (carla.monteiro@demo.local): quanto paguei pro Joao Carlos?",
            month = "2026-03",
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, chatResp.StatusCode);

        var body = Assert.Single(handler.Bodies);
        Assert.DoesNotContain("Carla", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Monteiro", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("carla.monteiro@demo.local", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Joao", body, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("Carlos", body, StringComparison.OrdinalIgnoreCase);

        // If consent is revoked in DB, ChatAsync must NOT invoke external provider.
        handler.Bodies.Clear();
        await using (var cmd = customFactory.Services.GetRequiredService<NpgsqlDataSource>()
            .CreateCommand("UPDATE assistant.provider_config SET privacy_consent_accepted = false"))
        {
            await cmd.ExecuteNonQueryAsync(Ct);
        }

        var unconsentedChat = await client.PostAsJsonAsync("/api/v1/assistant/chat", new
        {
            message = "Quanto gastei?",
            month = "2026-03",
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, unconsentedChat.StatusCode);
        var unconsentedJson = await unconsentedChat.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal("local", unconsentedJson.GetProperty("providerUsed").GetString());
        Assert.Empty(handler.Bodies);
    }

    [Fact]
    public async Task EnvelopeEncryptor_enforces_household_binding_and_disposes_cleanly()
    {
        var encryptor = _api.Services.GetRequiredService<IEnvelopeEncryptor>();
        var householdA = Guid.CreateVersion7();
        var householdB = Guid.CreateVersion7();
        var rowId = Guid.CreateVersion7();
        var secret = Encoding.UTF8.GetBytes("dados-confidenciais-household-a");

        var envelope = await encryptor.EncryptAsync(
            householdA, "test.binding", secret, "test.tbl", "col_enc", rowId, Ct);

        // Correct household decrypts cleanly.
        var decrypted = await encryptor.DecryptAsync(householdA, envelope, "test.tbl", "col_enc", rowId, Ct);
        Assert.Equal(secret, decrypted);

        // Wrong household MUST fail with CryptographicException!
        await Assert.ThrowsAsync<CryptographicException>(() =>
            encryptor.DecryptAsync(householdB, envelope, "test.tbl", "col_enc", rowId, Ct));

        // Disposing the encryptor zeroes cached keys and rejects subsequent operations.
        var disposable = Assert.IsAssignableFrom<IDisposable>(encryptor);
        disposable.Dispose();
        await Assert.ThrowsAsync<ObjectDisposedException>(() =>
            encryptor.DecryptAsync(householdA, envelope, "test.tbl", "col_enc", rowId, Ct));
    }

    [Fact]
    public async Task Receipts_rejects_spoofed_magic_bytes_and_foreign_transaction_id()
    {
        var (client, _, _, _, _, _, _) = await CreateAuthenticatedOwnerAsync();

        // Spoofed executable/HTML claiming to be image/jpeg -> 400 ProblemDetails.
        var spoofedResp = await client.PostAsJsonAsync("/api/v1/receipts", new
        {
            fileName = "foto.jpg",
            contentType = "image/jpeg",
            contentBase64 = Convert.ToBase64String(Encoding.UTF8.GetBytes("<script>alert(1)</script>")),
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, spoofedResp.StatusCode);
        Assert.Equal("application/problem+json", spoofedResp.Content.Headers.ContentType?.MediaType);

        // Non-existent / foreign TransactionId -> 400 ProblemDetails.
        var foreignTxResp = await client.PostAsJsonAsync("/api/v1/receipts", new
        {
            transactionId = Guid.CreateVersion7(),
            fileName = "valido.pdf",
            contentType = "application/pdf",
            contentBase64 = Convert.ToBase64String(Encoding.ASCII.GetBytes("%PDF-1.4\nconteudo")),
        }, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, foreignTxResp.StatusCode);
        Assert.Equal("application/problem+json", foreignTxResp.Content.Headers.ContentType?.MediaType);
    }

    [Fact]
    public async Task Api_rejects_null_bytes_with_400_problem_details_and_hides_openapi_in_production()
    {
        var client = _api.CreateClient();

        // JSON payload with \u0000 in string field returns 400 ProblemDetails (never Postgres 22021 HTTP 500).
        using var nulJsonContent = new StringContent(
            """{"email":"nul\u0000test@demo.local","password":"SenhaForte!2026#Test"}""",
            Encoding.UTF8,
            "application/json");
        var nulJsonResp = await client.PostAsync("/api/v1/auth/login", nulJsonContent, Ct);
        Assert.Equal(HttpStatusCode.BadRequest, nulJsonResp.StatusCode);
        Assert.Equal("application/problem+json", nulJsonResp.Content.Headers.ContentType?.MediaType);

        // Query parameter with %00 returns 400 ProblemDetails.
        var nulQueryResp = await client.GetAsync("/api/v1/server-info?probe=abc%00def", Ct);
        Assert.Equal(HttpStatusCode.BadRequest, nulQueryResp.StatusCode);
        Assert.Equal("application/problem+json", nulQueryResp.Content.Headers.ContentType?.MediaType);

        // OpenAPI endpoint is hidden outside Development.
        await using var prodFactory = _api.WithWebHostBuilder(builder =>
            builder.UseEnvironment("Production"));
        var prodClient = prodFactory.CreateClient();
        var prodOpenApi = await prodClient.GetAsync("/openapi/v1.json", Ct);
        Assert.Equal(HttpStatusCode.NotFound, prodOpenApi.StatusCode);
    }

    private async Task<(HttpClient Client, string Email, string Password, string ManualKey, string ConfirmTotpCode, string RefreshToken, string[] RecoveryCodes)>
        CreateAuthenticatedOwnerAsync(
            HttpClient? customClient = null,
            string email = "sec-owner@demo.local",
            string displayName = "Pessoa Segura",
            string? householdName = null)
    {
        var client = customClient ?? _api.CreateClient();
        const string password = "SenhaForte!2026#Test";

        (await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName,
            password,
            householdName,
        }, Ct)).EnsureSuccessStatusCode();

        var loginResp = await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password }, Ct);
        loginResp.EnsureSuccessStatusCode();
        var pendingToken = (await loginResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("pendingToken").GetString()!;

        var totpSetupResp = await client.PostAsJsonAsync("/api/v1/auth/totp/setup", new { pendingToken }, Ct);
        totpSetupResp.EnsureSuccessStatusCode();
        var manualKey = (await totpSetupResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("manualKey").GetString()!;

        var confirmTotpCode = KeyringAndIdentityTests.ComputeTotp(manualKey, stepOffset: 0);
        var confirmResp = await client.PostAsJsonAsync("/api/v1/auth/totp/confirm", new
        {
            pendingToken,
            totpCode = confirmTotpCode,
        }, Ct);
        confirmResp.EnsureSuccessStatusCode();
        var confirmJson = await confirmResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        var accessToken = confirmJson.GetProperty("accessToken").GetString()!;
        var refreshToken = confirmJson.GetProperty("refreshToken").GetString()!;
        var recoveryCodes = confirmJson.GetProperty("recoveryCodes").EnumerateArray()
            .Select(x => x.GetString()!)
            .ToArray();

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        return (client, email, password, manualKey, confirmTotpCode, refreshToken, recoveryCodes);
    }

    private sealed class RecordingAiHandler : HttpMessageHandler
    {
        public List<string> Bodies { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request,
            CancellationToken cancellationToken)
        {
            var body = request.Content is not null
                ? await request.Content.ReadAsStringAsync(cancellationToken)
                : string.Empty;
            Bodies.Add(body);

            const string replyJson = """
                {
                  "candidates": [
                    {
                      "content": {
                        "parts": [
                          { "text": "Resumo conferido." }
                        ]
                      }
                    }
                  ]
                }
                """;

            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(replyJson, Encoding.UTF8, "application/json"),
            };
        }
    }
}
