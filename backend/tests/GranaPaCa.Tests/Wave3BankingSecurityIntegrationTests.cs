using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace GranaPaCa.Tests;

public sealed class Wave3BankingSecurityIntegrationTests : IAsyncLifetime
{
    private readonly ApiFactory _api = new();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public ValueTask InitializeAsync() => _api.InitializeAsync();
    public ValueTask DisposeAsync() => _api.DisposeAsync();

    [Fact]
    public async Task Sync_contracts_expose_card_days_tags_splits_removed_rules_and_pagination()
    {
        var client = await CreateAuthenticatedClientAsync();

        // Concurrent sync calls serialize safely without duplicate transactions (BANK-H01).
        var syncTasks = Enumerable.Range(0, 3)
            .Select(_ => client.PostAsync("/api/v1/connections/sync", null, Ct))
            .ToArray();
        var syncResponses = await Task.WhenAll(syncTasks);
        Assert.All(syncResponses, r => Assert.Equal(HttpStatusCode.OK, r.StatusCode));

        // Initial full sync snapshot includes closingDay/dueDay on credit_card accounts (CRIT-03) and extended tx fields (UX-H02).
        var fullSync = await client.GetFromJsonAsync<JsonElement>("/api/v1/sync/changes", Ct);
        var accounts = fullSync.GetProperty("accounts").EnumerateArray().ToList();
        var cardAccount = accounts.First(a => a.GetProperty("kind").GetString() == "credit_card");
        Assert.Equal(JsonValueKind.Number, cardAccount.GetProperty("closingDay").ValueKind);
        Assert.Equal(JsonValueKind.Number, cardAccount.GetProperty("dueDay").ValueKind);
        Assert.InRange(cardAccount.GetProperty("closingDay").GetInt32(), 1, 31);
        Assert.InRange(cardAccount.GetProperty("dueDay").GetInt32(), 1, 31);

        var txs = fullSync.GetProperty("transactions").EnumerateArray().ToList();
        Assert.True(txs.Count >= 70);
        Assert.False(fullSync.GetProperty("hasMore").GetBoolean());
        Assert.Equal(JsonValueKind.Array, fullSync.GetProperty("removedRuleIds").ValueKind);

        var firstTx = txs[0];
        Assert.True(firstTx.TryGetProperty("originalPaymentMethod", out _));
        Assert.True(firstTx.TryGetProperty("classifiedCategory", out _));
        Assert.True(firstTx.TryGetProperty("classifiedEssentiality", out _));
        Assert.Equal(JsonValueKind.Array, firstTx.GetProperty("tags").ValueKind);
        Assert.Equal(JsonValueKind.Array, firstTx.GetProperty("splits").ValueKind);

        // Pagination via ?limit=10 walks Page 1 -> Page 2 -> ... -> hasMore == false without looping or skipping rows
        // even when 70+ synthetic transactions share the exact same microsecond updated_at (BANK-H03).
        var collectedPagedIds = new HashSet<Guid>();
        string? pageCursor = null;
        var pageIterations = 0;
        bool pageHasMore;
        do
        {
            pageIterations++;
            Assert.True(pageIterations <= 20, "Pagination exceeded expected page count (possible infinite loop).");
            var pageUrl = pageCursor is null
                ? "/api/v1/sync/changes?limit=10"
                : $"/api/v1/sync/changes?cursor={Uri.EscapeDataString(pageCursor)}&limit=10";
            var pageJson = await client.GetFromJsonAsync<JsonElement>(pageUrl, Ct);
            var pageTxs = pageJson.GetProperty("transactions").EnumerateArray().ToList();
            Assert.True(pageTxs.Count <= 10);
            foreach (var tx in pageTxs)
            {
                Assert.True(collectedPagedIds.Add(tx.GetProperty("id").GetGuid()), "Duplicate transaction returned across pages.");
            }

            pageHasMore = pageJson.GetProperty("hasMore").GetBoolean();
            pageCursor = pageJson.GetProperty("nextCursor").GetString();
            Assert.False(string.IsNullOrWhiteSpace(pageCursor));
        }
        while (pageHasMore);

        Assert.True(pageIterations >= 2);
        Assert.Equal(txs.Count, collectedPagedIds.Count);

        var cursorAfterFull = fullSync.GetProperty("nextCursor").GetString()!;

        // Create a cash transaction -> updates cash balance snapshot (BANK-M05) and surfaces tags/splits in delta sync (UX-H02).
        var cashResp = await client.PostAsJsonAsync("/api/v1/transactions/cash", new
        {
            occurredOn = "2026-03-19",
            description = "Padaria Delta Cache",
            amountCents = -3500L,
            kind = "expense",
            category = "food",
            essentiality = "essential",
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, cashResp.StatusCode);
        var cashTxId = (await cashResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        var deltaAfterCash = await client.GetFromJsonAsync<JsonElement>(
            $"/api/v1/sync/changes?cursor={Uri.EscapeDataString(cursorAfterFull)}", Ct);
        var cashAccountDelta = deltaAfterCash.GetProperty("accounts").EnumerateArray()
            .Single(a => a.GetProperty("kind").GetString() == "cash");
        Assert.Equal(-3500L, cashAccountDelta.GetProperty("balanceCents").GetInt64());
        var cursorAfterCash = deltaAfterCash.GetProperty("nextCursor").GetString()!;

        // Edit tags & splits on cashTxId -> MUST surface in delta sync with updated tags and splits (BANK-M06 / UX-H02).
        (await client.PutAsJsonAsync($"/api/v1/transactions/{cashTxId}/tags", new { tags = new[] { "cafe", "manha" } }, Ct))
            .EnsureSuccessStatusCode();
        (await client.PutAsJsonAsync($"/api/v1/transactions/{cashTxId}/splits", new
        {
            parts = new[]
            {
                new { description = "Pao", amountCents = -1500L, category = "food", essentiality = "essential" },
                new { description = "Cafe", amountCents = -2000L, category = "food", essentiality = "flexible" },
            }
        }, Ct)).EnsureSuccessStatusCode();

        var deltaAfterTagsSplits = await client.GetFromJsonAsync<JsonElement>(
            $"/api/v1/sync/changes?cursor={Uri.EscapeDataString(cursorAfterCash)}", Ct);
        var updatedTx = Assert.Single(deltaAfterTagsSplits.GetProperty("transactions").EnumerateArray());
        Assert.Equal(cashTxId, updatedTx.GetProperty("id").GetGuid());
        Assert.Equal(2, updatedTx.GetProperty("tags").GetArrayLength());
        Assert.Equal(2, updatedTx.GetProperty("splits").GetArrayLength());
        var cursorAfterMeta = deltaAfterTagsSplits.GetProperty("nextCursor").GetString()!;

        // Create and delete a categorization rule -> soft-delete surfaces in removedRuleIds (BANK-M06).
        var ruleResp = await client.PostAsJsonAsync("/api/v1/rules", new
        {
            name = "Regra para Tombstone",
            matchPattern = "armarinho",
            category = "shopping",
            essentiality = "flexible",
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, ruleResp.StatusCode);
        var ruleId = (await ruleResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        var deltaAfterRuleCreate = await client.GetFromJsonAsync<JsonElement>(
            $"/api/v1/sync/changes?cursor={Uri.EscapeDataString(cursorAfterMeta)}", Ct);
        Assert.Contains(deltaAfterRuleCreate.GetProperty("rules").EnumerateArray(), r => r.GetProperty("id").GetGuid() == ruleId);
        var cursorBeforeRuleDelete = deltaAfterRuleCreate.GetProperty("nextCursor").GetString()!;

        Assert.Equal(HttpStatusCode.NoContent, (await client.DeleteAsync($"/api/v1/rules/{ruleId}", Ct)).StatusCode);

        var deltaAfterRuleDelete = await client.GetFromJsonAsync<JsonElement>(
            $"/api/v1/sync/changes?cursor={Uri.EscapeDataString(cursorBeforeRuleDelete)}", Ct);
        var removedRuleIds = deltaAfterRuleDelete.GetProperty("removedRuleIds").EnumerateArray().Select(e => e.GetGuid()).ToList();
        Assert.Contains(ruleId, removedRuleIds);
    }

    [Fact]
    public async Task Manual_clear_adjustments_bulk_adjustments_payload_and_backup_export_contracts_work()
    {
        var client = await CreateAuthenticatedClientAsync();
        (await client.PostAsync("/api/v1/connections/sync", null, Ct)).EnsureSuccessStatusCode();

        var txsPage = await client.GetFromJsonAsync<JsonElement>("/api/v1/transactions?kind=expense&pageSize=10", Ct);
        var classifiedTx = txsPage.GetProperty("items").EnumerateArray()
            .First(t => t.GetProperty("category").ValueKind == JsonValueKind.String);
        var txId = classifiedTx.GetProperty("id").GetGuid();
        var originalCategory = classifiedTx.GetProperty("category").GetString()!;

        // UX-M01: Clear category explicitly on an auto-classified transaction.
        var clearResp = await client.PostAsJsonAsync($"/api/v1/transactions/{txId}/adjustments", new
        {
            clearCategory = true,
            reason = "Remover categoria automatica",
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, clearResp.StatusCode);
        var clearJson = await clearResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal(JsonValueKind.Null, clearJson.GetProperty("transaction").GetProperty("category").ValueKind);
        Assert.True(clearJson.GetProperty("transaction").GetProperty("hasManualAdjustments").GetBoolean());

        var clearAdjId = clearJson.GetProperty("appliedAdjustments")[0].GetProperty("id").GetGuid();

        // Undo restores original category; second undo returns 409 Conflict (BANK-M09).
        var undo1 = await client.PostAsync($"/api/v1/transactions/{txId}/adjustments/{clearAdjId}/undo", null, Ct);
        Assert.Equal(HttpStatusCode.OK, undo1.StatusCode);
        var undoJson = await undo1.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal(originalCategory, undoJson.GetProperty("transaction").GetProperty("category").GetString());

        var undo2 = await client.PostAsync($"/api/v1/transactions/{txId}/adjustments/{clearAdjId}/undo", null, Ct);
        Assert.Equal(HttpStatusCode.Conflict, undo2.StatusCode);

        // CRIT-04: Bulk adjustments returns full adjustments list for local undo/sync.
        var bulkResp = await client.PostAsJsonAsync("/api/v1/transactions/bulk-adjustments", new
        {
            transactionIds = new[] { txId },
            category = "other",
            reason = "Ajuste em lote",
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, bulkResp.StatusCode);
        var bulkJson = await bulkResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal(1, bulkJson.GetProperty("updatedCount").GetInt32());
        Assert.Equal(1, bulkJson.GetProperty("adjustmentsInserted").GetInt32());
        var bulkAdjs = bulkJson.GetProperty("adjustments").EnumerateArray().ToList();
        Assert.Single(bulkAdjs);
        Assert.Equal(txId, bulkAdjs[0].GetProperty("transactionId").GetGuid());
        Assert.Equal("category", bulkAdjs[0].GetProperty("fieldName").GetString());
        Assert.Equal("other", bulkAdjs[0].GetProperty("newValue").GetString());

        // Create rule, budget, goal, alert rule, and receipts consent -> verify backup.json includes all of them (UX-H01).
        (await client.PostAsJsonAsync("/api/v1/rules", new
        {
            name = "Regra Backup",
            matchPattern = "backupmerchant",
            category = "other",
            essentiality = "flexible",
        }, Ct)).EnsureSuccessStatusCode();

        (await client.PutAsJsonAsync("/api/v1/planning/budgets", new
        {
            category = "food",
            monthLimitCents = 100000L,
            alertThresholdPercent = 80,
            isActive = true,
        }, Ct)).EnsureSuccessStatusCode();

        (await client.PostAsJsonAsync("/api/v1/planning/goals", new
        {
            name = "Meta Backup",
            targetCents = 500000L,
            currentCents = 100000L,
        }, Ct)).EnsureSuccessStatusCode();

        var alertRuleResp = await client.PostAsJsonAsync("/api/v1/planning/alert-rules", new
        {
            expression = "me avise quando delivery passar de R$ 200",
        }, Ct);
        alertRuleResp.EnsureSuccessStatusCode();
        var alertRuleId = (await alertRuleResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        // UX-H03: PATCH /api/v1/planning/alert-rules/{id} toggles isActive cleanly.
        var patchAlertRule = await client.PatchAsJsonAsync($"/api/v1/planning/alert-rules/{alertRuleId}", new
        {
            isActive = false,
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, patchAlertRule.StatusCode);
        Assert.False((await patchAlertRule.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("isActive").GetBoolean());

        (await client.PutAsJsonAsync("/api/v1/receipts/consent", new
        {
            itemAnalysisAccepted = true,
            dietaryNotesAccepted = false,
        }, Ct)).EnsureSuccessStatusCode();

        var backup = await client.GetFromJsonAsync<JsonElement>("/api/v1/export/backup.json", Ct);
        Assert.Equal("1.0", backup.GetProperty("schemaVersion").GetString());
        Assert.True(backup.GetProperty("rules").GetArrayLength() >= 1);
        Assert.True(backup.GetProperty("budgets").GetArrayLength() >= 1);
        Assert.True(backup.GetProperty("goals").GetArrayLength() >= 1);
        Assert.True(backup.GetProperty("alertRules").GetArrayLength() >= 1);
        Assert.True(backup.GetProperty("receiptsConsent").GetProperty("hasDecided").GetBoolean());
        Assert.True(backup.GetProperty("receiptsConsent").GetProperty("itemAnalysisAccepted").GetBoolean());
    }

    [Fact]
    public async Task Input_validation_bounds_append_only_truncate_and_two_pass_categorization_are_enforced()
    {
        var client = await CreateAuthenticatedClientAsync();

        // BANK-H07: Boundary months and huge page numbers never return 500.
        Assert.Equal(HttpStatusCode.BadRequest, (await client.GetAsync("/api/v1/summary?month=0001-01", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.GetAsync("/api/v1/planning/overview?month=9999-12", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/v1/transactions?page=2147483647&pageSize=200", Ct)).StatusCode);

        // BANK-M10: Invalid Pluggy externalItemId, brandColor, unknown profiles, and >500 duplicate bulk IDs rejected with 400.
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/api/v1/connections/pluggy", new
        {
            externalItemId = "../escape",
            institutionName = "Teste",
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/api/v1/connections/pluggy", new
        {
            externalItemId = "valid-item-123",
            institutionName = "Teste",
            brandColor = "red;background:url(x)",
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsJsonAsync("/api/v1/profiles", new
        {
            occupations = new[] { "perfil-inexistente" },
            homeTraits = Array.Empty<string>(),
            transportModes = Array.Empty<string>(),
            acceptedRuleIds = Array.Empty<string>(),
        }, Ct)).StatusCode);

        var dupId = Guid.NewGuid();
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PostAsJsonAsync("/api/v1/transactions/bulk-adjustments", new
        {
            transactionIds = Enumerable.Repeat(dupId, 501).ToArray(),
            category = "other",
        }, Ct)).StatusCode);

        // BANK-H04 / BANK-M08: Enable transporte-publico (keyword "bom") + casa-sozinho (keyword "supermercado")
        // AND a Layer 1 user rule (category:food -> flexible). Verify ADR-021 precedence (user > profile > system)
        // and that "Supermercado Bom Preco" stays "food" (not hijacked to "transport" by keyword "bom").
        var previewResp = await client.PostAsJsonAsync("/api/v1/profiles/preview", new
        {
            occupations = Array.Empty<string>(),
            homeTraits = new[] { "casa-sozinho" },
            transportModes = new[] { "transporte-publico" },
        }, Ct);
        previewResp.EnsureSuccessStatusCode();
        var profileTemplateIds = (await previewResp.Content.ReadFromJsonAsync<JsonElement>(Ct))
            .GetProperty("rules").EnumerateArray()
            .Select(r => r.GetProperty("templateId").GetString()!)
            .ToArray();

        (await client.PutAsJsonAsync("/api/v1/profiles", new
        {
            occupations = Array.Empty<string>(),
            homeTraits = new[] { "casa-sozinho" },
            transportModes = new[] { "transporte-publico" },
            acceptedRuleIds = profileTemplateIds,
        }, Ct)).EnsureSuccessStatusCode();

        (await client.PostAsJsonAsync("/api/v1/rules", new
        {
            name = "Alimentacao flexivel do usuario",
            matchPattern = "category:food",
            essentiality = "flexible",
            priority = 5,
        }, Ct)).EnsureSuccessStatusCode();

        var marketCashResp = await client.PostAsJsonAsync("/api/v1/transactions/cash", new
        {
            occurredOn = "2026-03-21",
            description = "Supermercado Bom Preço",
            amountCents = -15000L,
            kind = "expense",
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, marketCashResp.StatusCode);
        var marketJson = await marketCashResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal("food", marketJson.GetProperty("category").GetString());
        Assert.Equal("flexible", marketJson.GetProperty("essentiality").GetString());

        // BANK-M08: Two-pass rule evaluation (category:food rule sees category set by lower-priority merchant rule).
        (await client.PostAsJsonAsync("/api/v1/rules", new
        {
            name = "Bodega Secreta",
            matchMerchant = "Bodega Secreta Xyz",
            category = "food",
            priority = 20,
        }, Ct)).EnsureSuccessStatusCode();

        var cashResp = await client.PostAsJsonAsync("/api/v1/transactions/cash", new
        {
            occurredOn = "2026-03-20",
            description = "Bodega Secreta Xyz",
            amountCents = -2500L,
            kind = "expense",
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, cashResp.StatusCode);
        var cashJson = await cashResp.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal("food", cashJson.GetProperty("category").GetString());
        Assert.Equal("flexible", cashJson.GetProperty("essentiality").GetString());

        // BANK-M07: TRUNCATE on append-only tables is blocked even with granapaca.purge = 'on'.
        await using var conn = await _api.Services.GetRequiredService<NpgsqlDataSource>().OpenConnectionAsync(Ct);
        await using var tx = await conn.BeginTransactionAsync(Ct);
        await using (var setCmd = new NpgsqlCommand("SELECT set_config('granapaca.purge', 'on', true)", conn, tx))
        {
            await setCmd.ExecuteNonQueryAsync(Ct);
        }

        await using var truncCmd = new NpgsqlCommand("TRUNCATE banking.transaction_version", conn, tx);
        var truncEx = await Assert.ThrowsAsync<PostgresException>(() => truncCmd.ExecuteNonQueryAsync(Ct));
        Assert.Contains("append-only", truncEx.MessageText, StringComparison.OrdinalIgnoreCase);
        await tx.RollbackAsync(Ct);
    }

    private async Task<HttpClient> CreateAuthenticatedClientAsync()
    {
        var client = _api.CreateClient();
        var email = $"wave3sec-{Guid.NewGuid():N}@demo.local";
        const string password = "SenhaForte!2026#Wave3Sec";

        (await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName = "Pessoa Teste Wave3",
            password,
        }, Ct)).EnsureSuccessStatusCode();

        var loginResp = await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password }, Ct);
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

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        return client;
    }
}
