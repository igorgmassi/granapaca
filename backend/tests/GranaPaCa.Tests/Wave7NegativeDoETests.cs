using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Dapper;
using GranaPaCa.Modules.Categorization;
using GranaPaCa.Modules.Identity;
using GranaPaCa.Modules.Planning;
using GranaPaCa.Modules.Receipts;
using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace GranaPaCa.Tests;

public sealed class Wave7NegativeDoEUnitTests
{
    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("text/html")]
    [InlineData("application/javascript")]
    [InlineData("image/svg+xml")]
    [InlineData("not-a-mime-type")]
    public void Receipts_rejects_disallowed_or_invalid_mime_types(string? contentType)
    {
        var ok = ReceiptsService.TryNormalizeAllowedContentType(contentType, out _, out var error);
        Assert.False(ok);
        Assert.False(string.IsNullOrWhiteSpace(error));
    }

    [Fact]
    public void Receipts_and_nfce_reject_spoofed_magic_bytes_and_empty_or_xxe_payloads()
    {
        Assert.False(ReceiptsService.TryValidateMagicBytes("image/png", Encoding.ASCII.GetBytes("%PDF-1.7"), out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes("image/jpeg", [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes("application/pdf", Encoding.UTF8.GetBytes("<html>x</html>"), out _));
        Assert.False(ReceiptsService.TryValidateMagicBytes(
            "application/xml",
            Encoding.UTF8.GetBytes("<!DOCTYPE nfe [<!ENTITY xxe SYSTEM 'file:///etc/passwd'>]><nfe>&xxe;</nfe>"),
            out _));

        var (emptyOk, _, _) = NfceParser.Parse(null, null);
        Assert.False(emptyOk);

        var (badUrlOk, _, _) = NfceParser.Parse(null, "https://evil.example.com/nfce?p=123");
        Assert.False(badUrlOk);
    }

    [Theory]
    [InlineData("")]
    [InlineData("sem valor nenhum")]
    [InlineData("limite de R$ 0 em mercado")]
    [InlineData("limite de R$ -50 em mercado")]
    public void Planning_alert_parser_rejects_invalid_expressions(string expression)
    {
        Assert.False(SpendingAlertExpressionParser.TryParse(expression, out _));
    }

    [Theory]
    [InlineData("invalid_category")]
    [InlineData("crypto")]
    [InlineData("123")]
    public void Categorization_and_planning_reject_unknown_categories(string category)
    {
        Assert.False(TaxonomyConstants.TryNormalizeCategory(category, out _));
        Assert.False(PlanningFormatting.TryNormalizeCategory(category, out _));
    }
}

public sealed class Wave7NegativeDoETests : IAsyncLifetime
{
    private const string SampleNfceXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <nfeProc xmlns="http://www.portalfiscal.inf.br/nfe" versao="4.00">
          <NFe>
            <infNFe Id="NFe32260300000000000191650010000009991000009994" versao="4.00">
              <ide><dhEmi>2026-03-22T10:15:00-03:00</dhEmi></ide>
              <emit><CNPJ>00000000000191</CNPJ><xNome>Mercado Sintetico DoE Ltda</xNome></emit>
              <det nItem="1">
                <prod><xProd>Arroz Integral 1kg</xProd><qCom>1.000</qCom><vUnCom>25.00</vUnCom><vProd>25.00</vProd></prod>
              </det>
              <det nItem="2">
                <prod><xProd>Sabonete Neutro</xProd><qCom>1.000</qCom><vUnCom>20.50</vUnCom><vProd>20.50</vProd></prod>
              </det>
              <total><ICMSTot><vNF>45.50</vNF></ICMSTot></total>
            </infNFe>
          </NFe>
        </nfeProc>
        """;

    private readonly ApiFactory _api = new();
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public ValueTask InitializeAsync() => _api.InitializeAsync();
    public ValueTask DisposeAsync() => _api.DisposeAsync();

    [Fact]
    public async Task Financial_endpoints_reject_unauthenticated_requests_with_401()
    {
        var unauth = _api.CreateClient();
        var randomId = Guid.CreateVersion7();

        var checks = new (HttpMethod Method, string Path, object? Body)[]
        {
            (HttpMethod.Get, $"/api/v1/cards/{randomId}/bills", null),
            (HttpMethod.Get, $"/api/v1/cards/bills/{randomId}", null),
            (HttpMethod.Get, "/api/v1/cards/projection", null),
            (HttpMethod.Get, "/api/v1/receipts", null),
            (HttpMethod.Post, "/api/v1/receipts", new { fileName = "a.pdf", contentType = "application/pdf", contentBase64 = "JVBERi0xLjQ=" }),
            (HttpMethod.Get, $"/api/v1/receipts/{randomId}/download", null),
            (HttpMethod.Delete, $"/api/v1/receipts/{randomId}", null),
            (HttpMethod.Post, "/api/v1/receipts/nfce/parse", new { qrUrl = "https://app.sefaz.es.gov.br/ConsultaNFCe?p=1", save = false }),
            (HttpMethod.Post, $"/api/v1/receipts/{randomId}/apply-splits", new { transactionId = randomId }),
            (HttpMethod.Get, "/api/v1/tags", null),
            (HttpMethod.Post, "/api/v1/tags", new { name = "viagem" }),
            (HttpMethod.Delete, $"/api/v1/tags/{randomId}", null),
            (HttpMethod.Put, $"/api/v1/transactions/{randomId}/tags", new { tags = new[] { "viagem" } }),
            (HttpMethod.Get, "/api/v1/transfers", null),
            (HttpMethod.Post, "/api/v1/transfers/link", new { outflowTransactionId = randomId, inflowTransactionId = Guid.CreateVersion7() }),
            (HttpMethod.Delete, $"/api/v1/transfers/links/{randomId}", null),
            (HttpMethod.Post, "/api/v1/transfers/mark-own", new { transactionId = randomId, isOwnTransfer = true }),
            (HttpMethod.Get, "/api/v1/rules", null),
            (HttpMethod.Post, "/api/v1/rules", new { matchMerchant = "Loja Teste", category = "other" }),
            (HttpMethod.Patch, $"/api/v1/rules/{randomId}", new { isActive = false }),
            (HttpMethod.Delete, $"/api/v1/rules/{randomId}", null),
            (HttpMethod.Get, "/api/v1/rules/suggestions", null),
            (HttpMethod.Post, "/api/v1/rules/suggestions/apply", new { merchantNormalized = "loja teste", category = "other" }),
            (HttpMethod.Get, "/api/v1/planning/goals", null),
            (HttpMethod.Post, "/api/v1/planning/goals", new { name = "Reserva", targetCents = 100000L }),
            (HttpMethod.Patch, $"/api/v1/planning/goals/{randomId}", new { addCents = 1000L }),
            (HttpMethod.Delete, $"/api/v1/planning/goals/{randomId}", null),
            (HttpMethod.Get, "/api/v1/planning/budgets", null),
            (HttpMethod.Put, "/api/v1/planning/budgets", new { category = "food", monthLimitCents = 50000L }),
            (HttpMethod.Delete, $"/api/v1/planning/budgets/{randomId}", null)
        };

        foreach (var (method, path, body) in checks)
        {
            using var request = new HttpRequestMessage(method, path);
            if (body is not null)
            {
                request.Content = JsonContent.Create(body);
            }

            using var response = await unauth.SendAsync(request, Ct);
            Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        }
    }

    [Fact]
    public async Task Card_bills_and_transfers_enforce_400_404_409_and_household_isolation()
    {
        var (clientA, _) = await CreatePrimaryHouseholdClientAsync();
        var clientB = await CreateSecondaryHouseholdClientAsync();

        (await clientA.PostAsync("/api/v1/connections/sync", null, Ct)).EnsureSuccessStatusCode();

        var banksA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/banks", Ct);
        Guid cardAccountIdA = Guid.Empty;
        Guid billIdA = Guid.Empty;
        Guid cardTxIdA = Guid.Empty;

        foreach (var bank in banksA.GetProperty("items").EnumerateArray())
        {
            var bankId = bank.GetProperty("id").GetGuid();
            var detail = await clientA.GetFromJsonAsync<JsonElement>($"/api/v1/banks/{bankId}", Ct);
            var card = detail.GetProperty("accounts").EnumerateArray()
                .FirstOrDefault(a => a.GetProperty("kind").GetString() == "credit_card");
            if (card.ValueKind == JsonValueKind.Object)
            {
                cardAccountIdA = card.GetProperty("id").GetGuid();
                var bills = await clientA.GetFromJsonAsync<JsonElement>($"/api/v1/cards/{cardAccountIdA}/bills", Ct);
                foreach (var bill in bills.GetProperty("items").EnumerateArray())
                {
                    var candidateBillId = bill.GetProperty("id").GetGuid();
                    var billDetail = await clientA.GetFromJsonAsync<JsonElement>($"/api/v1/cards/bills/{candidateBillId}", Ct);
                    var purchases = billDetail.GetProperty("purchases");
                    if (purchases.GetArrayLength() > 0)
                    {
                        billIdA = candidateBillId;
                        cardTxIdA = purchases[0].GetProperty("id").GetGuid();
                        break;
                    }
                }

                if (cardTxIdA != Guid.Empty)
                {
                    break;
                }
            }
        }

        Assert.NotEqual(Guid.Empty, cardAccountIdA);
        Assert.NotEqual(Guid.Empty, billIdA);
        Assert.NotEqual(Guid.Empty, cardTxIdA);

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync("/api/v1/cards/projection?months=13", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync("/api/v1/cards/projection?month=2026-13", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync($"/api/v1/cards/projection?accountId={Guid.Empty}", Ct)).StatusCode);

        var missingCardId = Guid.CreateVersion7();
        Assert.Equal(HttpStatusCode.NotFound, (await clientA.GetAsync($"/api/v1/cards/{missingCardId}/bills", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientA.GetAsync($"/api/v1/cards/bills/{missingCardId}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientA.GetAsync($"/api/v1/cards/projection?accountId={missingCardId}", Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.NotFound, (await clientB.GetAsync($"/api/v1/cards/{cardAccountIdA}/bills", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.GetAsync($"/api/v1/cards/bills/{billIdA}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.GetAsync($"/api/v1/cards/projection?accountId={cardAccountIdA}", Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync("/api/v1/transfers?from=2026-04-01&to=2026-03-01", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/transfers/link", new
        {
            outflowTransactionId = cardTxIdA,
            inflowTransactionId = cardTxIdA
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/transfers/mark-own", new
        {
            transactionId = Guid.Empty,
            isOwnTransfer = true
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/transfers/mark-own", new
        {
            transactionId = cardTxIdA,
            isOwnTransfer = true
        }, Ct)).StatusCode);

        var transfersA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/transfers", Ct);
        var linkedPair = transfersA.GetProperty("linkedPairs").EnumerateArray().First();
        var linkIdA = linkedPair.GetProperty("linkId").GetGuid();
        var outflowIdA = linkedPair.GetProperty("outflow").GetProperty("transactionId").GetGuid();
        var inflowIdA = linkedPair.GetProperty("inflow").GetProperty("transactionId").GetGuid();

        var duplicateLink = await clientA.PostAsJsonAsync("/api/v1/transfers/link", new
        {
            outflowTransactionId = outflowIdA,
            inflowTransactionId = inflowIdA
        }, Ct);
        Assert.Equal(HttpStatusCode.Conflict, duplicateLink.StatusCode);
        await AssertProblemCodeAsync(duplicateLink, "transfer_already_linked");

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/transfers/mark-own", new
        {
            transactionId = outflowIdA,
            isOwnTransfer = false
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PostAsJsonAsync("/api/v1/transfers/link", new
        {
            outflowTransactionId = outflowIdA,
            inflowTransactionId = inflowIdA
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/transfers/links/{linkIdA}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PostAsJsonAsync("/api/v1/transfers/mark-own", new
        {
            transactionId = outflowIdA,
            isOwnTransfer = true
        }, Ct)).StatusCode);

        var transfersAAfter = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/transfers", Ct);
        Assert.Contains(
            transfersAAfter.GetProperty("linkedPairs").EnumerateArray(),
            pair => pair.GetProperty("linkId").GetGuid() == linkIdA);
    }

    [Fact]
    public async Task Receipts_enforce_403_consent_400_validation_404_missing_and_household_isolation()
    {
        var (clientA, _) = await CreatePrimaryHouseholdClientAsync();
        var clientB = await CreateSecondaryHouseholdClientAsync();

        var cashTxA = await CreateCashTransactionAsync(clientA, "Mercado DoE A", -4550L);
        var cashTxB = await CreateCashTransactionAsync(clientB, "Mercado DoE B", -4550L);

        var noConsentResp = await clientA.PostAsJsonAsync("/api/v1/receipts/nfce/parse", new
        {
            xml = SampleNfceXml,
            transactionId = cashTxA,
            save = false
        }, Ct);
        Assert.Equal(HttpStatusCode.Forbidden, noConsentResp.StatusCode);
        await AssertProblemCodeAsync(noConsentResp, "receipt_item_consent_required");

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/receipts", new
        {
            fileName = "vazio.pdf",
            contentType = "application/pdf",
            contentBase64 = ""
        }, Ct)).StatusCode);

        var pdfBase64 = Convert.ToBase64String(Encoding.ASCII.GetBytes("%PDF-1.4\nsintetico"));
        var pdfUploadResp = await clientA.PostAsJsonAsync("/api/v1/receipts", new
        {
            transactionId = cashTxA,
            fileName = "comprovante-doe.pdf",
            contentType = "application/pdf",
            contentBase64 = pdfBase64
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, pdfUploadResp.StatusCode);
        var pdfReceiptIdA = (await pdfUploadResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync($"/api/v1/receipts/{pdfReceiptIdA}/apply-splits", new
        {
            transactionId = cashTxA
        }, Ct)).StatusCode);

        (await clientA.PutAsJsonAsync("/api/v1/receipts/consent", new
        {
            itemAnalysisAccepted = true,
            dietaryNotesAccepted = false
        }, Ct)).EnsureSuccessStatusCode();

        var nfceResp = await clientA.PostAsJsonAsync("/api/v1/receipts/nfce/parse", new
        {
            xml = SampleNfceXml,
            transactionId = cashTxA,
            save = true
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, nfceResp.StatusCode);
        var nfceReceiptIdA = (await nfceResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        var missingReceiptResp = await clientA.PostAsJsonAsync($"/api/v1/receipts/{Guid.CreateVersion7()}/apply-splits", new
        {
            transactionId = cashTxA
        }, Ct);
        Assert.Equal(HttpStatusCode.NotFound, missingReceiptResp.StatusCode);
        await AssertProblemCodeAndTitleAsync(missingReceiptResp, "receipt_not_found", "Comprovante não encontrado");

        var missingTxResp = await clientA.PostAsJsonAsync($"/api/v1/receipts/{nfceReceiptIdA}/apply-splits", new
        {
            transactionId = Guid.CreateVersion7()
        }, Ct);
        Assert.Equal(HttpStatusCode.NotFound, missingTxResp.StatusCode);
        await AssertProblemCodeAndTitleAsync(missingTxResp, "transaction_not_found", "Transação não encontrada");

        var otherHouseholdTxResp = await clientA.PostAsJsonAsync($"/api/v1/receipts/{nfceReceiptIdA}/apply-splits", new
        {
            transactionId = cashTxB
        }, Ct);
        Assert.Equal(HttpStatusCode.NotFound, otherHouseholdTxResp.StatusCode);
        await AssertProblemCodeAndTitleAsync(otherHouseholdTxResp, "transaction_not_found", "Transação não encontrada");

        Assert.Equal(HttpStatusCode.BadRequest, (await clientB.PostAsJsonAsync("/api/v1/receipts", new
        {
            transactionId = cashTxA,
            fileName = "intruso.pdf",
            contentType = "application/pdf",
            contentBase64 = pdfBase64
        }, Ct)).StatusCode);
        var parseMissingTxResp = await clientB.PostAsJsonAsync("/api/v1/receipts/nfce/parse", new
        {
            xml = SampleNfceXml,
            transactionId = cashTxA,
            save = false
        }, Ct);
        Assert.Equal(HttpStatusCode.NotFound, parseMissingTxResp.StatusCode);
        await AssertProblemCodeAndTitleAsync(parseMissingTxResp, "transaction_not_found", "Transação não encontrada");
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.GetAsync($"/api/v1/receipts/{nfceReceiptIdA}/download", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/receipts/{nfceReceiptIdA}", Ct)).StatusCode);
        var otherHouseholdReceiptResp = await clientB.PostAsJsonAsync($"/api/v1/receipts/{nfceReceiptIdA}/apply-splits", new
        {
            transactionId = cashTxB
        }, Ct);
        Assert.Equal(HttpStatusCode.NotFound, otherHouseholdReceiptResp.StatusCode);
        await AssertProblemCodeAndTitleAsync(otherHouseholdReceiptResp, "receipt_not_found", "Comprovante não encontrado");

        var receiptsB = await clientB.GetFromJsonAsync<JsonElement>("/api/v1/receipts", Ct);
        Assert.Equal(0, receiptsB.GetProperty("items").GetArrayLength());

        var receiptsA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/receipts", Ct);
        Assert.Contains(
            receiptsA.GetProperty("items").EnumerateArray(),
            item => item.GetProperty("id").GetGuid() == nfceReceiptIdA);
    }

    [Fact]
    public async Task Tags_and_rules_enforce_400_404_409_and_household_isolation()
    {
        var (clientA, _) = await CreatePrimaryHouseholdClientAsync();
        var clientB = await CreateSecondaryHouseholdClientAsync();

        var cashTxA = await CreateCashTransactionAsync(clientA, "Loja Sintetica Tag", -1200L);

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/tags", new { name = "   " }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/tags", new { name = "cor-ruim", color = "azul" }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PutAsJsonAsync($"/api/v1/transactions/{cashTxA}/tags", new { }, Ct)).StatusCode);

        var tagAResp = await clientA.PostAsJsonAsync("/api/v1/tags", new { name = "viagem-doe", color = "#2D6A4F" }, Ct);
        Assert.Equal(HttpStatusCode.Created, tagAResp.StatusCode);
        var tagIdA = (await tagAResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        var duplicateTagA = await clientA.PostAsJsonAsync("/api/v1/tags", new { name = "viagem-doe" }, Ct);
        Assert.Equal(HttpStatusCode.Conflict, duplicateTagA.StatusCode);
        await AssertProblemCodeAsync(duplicateTagA, "tag_already_exists");

        var tagBResp = await clientB.PostAsJsonAsync("/api/v1/tags", new { name = "viagem-doe" }, Ct);
        Assert.Equal(HttpStatusCode.Created, tagBResp.StatusCode);

        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/tags/{tagIdA}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PutAsJsonAsync($"/api/v1/transactions/{cashTxA}/tags", new
        {
            tags = new[] { "intruso" }
        }, Ct)).StatusCode);

        var tagsA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/tags", Ct);
        Assert.Contains(tagsA.GetProperty("items").EnumerateArray(), item => item.GetProperty("id").GetGuid() == tagIdA);

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/rules", new { name = "Vazia" }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync("/api/v1/rules/suggestions?minOccurrences=1", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync("/api/v1/rules/suggestions?minOccurrences=21", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/rules/suggestions/apply", new
        {
            category = "food"
        }, Ct)).StatusCode);

        var ruleAResp = await clientA.PostAsJsonAsync("/api/v1/rules", new
        {
            name = "Mercado DoE Regra",
            matchMerchant = "Mercado DoE Sintetico",
            category = "food",
            essentiality = "essential"
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, ruleAResp.StatusCode);
        var ruleIdA = (await ruleAResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        var duplicateRuleA = await clientA.PostAsJsonAsync("/api/v1/rules/suggestions/apply", new
        {
            merchantNormalized = "Mercado DoE Sintetico",
            category = "food",
            essentiality = "essential"
        }, Ct);
        Assert.Equal(HttpStatusCode.Conflict, duplicateRuleA.StatusCode);
        await AssertProblemCodeAsync(duplicateRuleA, "rule_already_exists");

        var ruleBResp = await clientB.PostAsJsonAsync("/api/v1/rules/suggestions/apply", new
        {
            merchantNormalized = "Mercado DoE Sintetico",
            category = "food",
            essentiality = "essential"
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, ruleBResp.StatusCode);

        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PatchAsJsonAsync($"/api/v1/rules/{ruleIdA}", new { isActive = false }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/rules/{ruleIdA}", Ct)).StatusCode);

        var rulesA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/rules", Ct);
        var persistedRuleA = rulesA.GetProperty("items").EnumerateArray().Single(r => r.GetProperty("id").GetGuid() == ruleIdA);
        Assert.True(persistedRuleA.GetProperty("isActive").GetBoolean());
    }

    [Fact]
    public async Task Goals_budgets_alert_rules_and_emergency_reserve_enforce_400_404_and_household_isolation()
    {
        var (clientA, _) = await CreatePrimaryHouseholdClientAsync();
        var clientB = await CreateSecondaryHouseholdClientAsync();

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/planning/goals", new
        {
            name = "",
            targetCents = 10000L
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/planning/goals", new
        {
            name = "Meta Invalida",
            targetCents = 0L
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PostAsJsonAsync("/api/v1/planning/goals", new
        {
            name = "Meta Negativa",
            targetCents = 10000L,
            currentCents = -1L
        }, Ct)).StatusCode);

        var goalResp = await clientA.PostAsJsonAsync("/api/v1/planning/goals", new
        {
            name = "Reserva DoE",
            targetCents = 500000L,
            currentCents = 100000L
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, goalResp.StatusCode);
        var goalIdA = (await goalResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PatchAsJsonAsync($"/api/v1/planning/goals/{goalIdA}", new
        {
            targetCents = 0L
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PatchAsJsonAsync($"/api/v1/planning/goals/{goalIdA}", new
        {
            currentCents = -1L
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.GetAsync("/api/v1/planning/budgets?month=invalido", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PutAsJsonAsync("/api/v1/planning/budgets", new
        {
            category = "inexistente",
            monthLimitCents = 10000L
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PutAsJsonAsync("/api/v1/planning/budgets", new
        {
            category = "food",
            monthLimitCents = 0L
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PutAsJsonAsync("/api/v1/planning/budgets", new
        {
            category = "food",
            monthLimitCents = 10000L,
            alertThresholdPercent = 101
        }, Ct)).StatusCode);

        var budgetResp = await clientA.PutAsJsonAsync("/api/v1/planning/budgets", new
        {
            category = "food",
            monthLimitCents = 120000L,
            alertThresholdPercent = 80,
            isActive = true
        }, Ct);
        Assert.Equal(HttpStatusCode.OK, budgetResp.StatusCode);
        var budgetIdA = (await budgetResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        var alertRuleResp = await clientA.PostAsJsonAsync("/api/v1/planning/alert-rules", new
        {
            expression = "me avise quando mercado passar de R$ 500"
        }, Ct);
        Assert.Equal(HttpStatusCode.Created, alertRuleResp.StatusCode);
        var alertRuleIdA = (await alertRuleResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();

        Assert.Equal(HttpStatusCode.BadRequest, (await clientA.PutAsJsonAsync("/api/v1/planning/emergency-reserve", new
        {
            targetMonths = 4,
            goalId = (Guid?)null,
            createGoalIfMissing = false,
            includeSavingsAccounts = true,
            monthlyContributionCents = 0L
        }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientA.PutAsJsonAsync("/api/v1/planning/emergency-reserve", new
        {
            targetMonths = 6,
            goalId = Guid.CreateVersion7(),
            createGoalIfMissing = false,
            includeSavingsAccounts = true,
            monthlyContributionCents = 0L
        }, Ct)).StatusCode);

        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PatchAsJsonAsync($"/api/v1/planning/goals/{goalIdA}", new { addCents = 1000L }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/planning/goals/{goalIdA}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/planning/budgets/{budgetIdA}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PatchAsJsonAsync($"/api/v1/planning/alert-rules/{alertRuleIdA}", new { isActive = false }, Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.DeleteAsync($"/api/v1/planning/alert-rules/{alertRuleIdA}", Ct)).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await clientB.PutAsJsonAsync("/api/v1/planning/emergency-reserve", new
        {
            targetMonths = 6,
            goalId = goalIdA,
            createGoalIfMissing = false,
            includeSavingsAccounts = true,
            monthlyContributionCents = 0L
        }, Ct)).StatusCode);

        Assert.Equal(0, (await clientB.GetFromJsonAsync<JsonElement>("/api/v1/planning/goals", Ct)).GetProperty("items").GetArrayLength());
        Assert.Equal(0, (await clientB.GetFromJsonAsync<JsonElement>("/api/v1/planning/budgets", Ct)).GetProperty("items").GetArrayLength());

        var goalsA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/planning/goals", Ct);
        var budgetsA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/planning/budgets", Ct);
        var alertsA = await clientA.GetFromJsonAsync<JsonElement>("/api/v1/planning/alert-rules", Ct);
        Assert.Contains(goalsA.GetProperty("items").EnumerateArray(), item => item.GetProperty("id").GetGuid() == goalIdA);
        Assert.Contains(budgetsA.GetProperty("items").EnumerateArray(), item => item.GetProperty("id").GetGuid() == budgetIdA);
        Assert.Contains(alertsA.GetProperty("items").EnumerateArray(), item => item.GetProperty("id").GetGuid() == alertRuleIdA);
    }

    private static async Task<Guid> CreateCashTransactionAsync(HttpClient client, string description, long amountCents)
    {
        var resp = await client.PostAsJsonAsync("/api/v1/transactions/cash", new
        {
            occurredOn = "2026-03-22",
            description,
            amountCents,
            kind = "expense",
            category = "food",
            essentiality = "essential"
        }, Ct);
        resp.EnsureSuccessStatusCode();
        return (await resp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("id").GetGuid();
    }

    private static async Task AssertProblemCodeAsync(HttpResponseMessage response, string expectedCode)
    {
        Assert.Equal("application/problem+json", response.Content.Headers.ContentType?.MediaType);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal(expectedCode, body.GetProperty("code").GetString());
    }

    private static async Task AssertProblemCodeAndTitleAsync(
        HttpResponseMessage response,
        string expectedCode,
        string expectedTitle)
    {
        Assert.Equal("application/problem+json", response.Content.Headers.ContentType?.MediaType);
        var body = await response.Content.ReadFromJsonAsync<JsonElement>(Ct);
        Assert.Equal(expectedCode, body.GetProperty("code").GetString());
        Assert.Equal(expectedTitle, body.GetProperty("title").GetString());
    }

    private async Task<(HttpClient Client, Guid HouseholdId)> CreatePrimaryHouseholdClientAsync()
    {
        var client = _api.CreateClient();
        var email = $"doe-a-{Guid.NewGuid():N}@demo.local";
        var secretInput = $"Demo!{Guid.NewGuid():N}#A";

        var setupResp = await client.PostAsJsonAsync("/api/v1/auth/setup", new
        {
            email,
            displayName = "Pessoa Sintetica A",
            password = secretInput
        }, Ct);
        setupResp.EnsureSuccessStatusCode();
        var householdId = (await setupResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("householdId").GetGuid();

        var loginResp = await client.PostAsJsonAsync("/api/v1/auth/login", new { email, password = secretInput }, Ct);
        loginResp.EnsureSuccessStatusCode();
        var pendingToken = (await loginResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("pendingToken").GetString()!;

        var totpSetupResp = await client.PostAsJsonAsync("/api/v1/auth/totp/setup", new { pendingToken }, Ct);
        totpSetupResp.EnsureSuccessStatusCode();
        var manualKey = (await totpSetupResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("manualKey").GetString()!;

        var confirmResp = await client.PostAsJsonAsync("/api/v1/auth/totp/confirm", new
        {
            pendingToken,
            totpCode = KeyringAndIdentityTests.ComputeTotp(manualKey)
        }, Ct);
        confirmResp.EnsureSuccessStatusCode();
        var accessToken = (await confirmResp.Content.ReadFromJsonAsync<JsonElement>(Ct)).GetProperty("accessToken").GetString()!;

        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", accessToken);
        return (client, householdId);
    }

    private async Task<HttpClient> CreateSecondaryHouseholdClientAsync()
    {
        var dataSource = _api.Services.GetRequiredService<NpgsqlDataSource>();
        var householdId = Guid.CreateVersion7();
        var ownerId = Guid.CreateVersion7();
        var email = $"doe-b-{Guid.NewGuid():N}@demo.local";
        const string displayName = "Pessoa Sintetica B";
        var passwordHash = PasswordHasher.Hash($"Demo!{Guid.NewGuid():N}#B");

        await using var connection = await dataSource.OpenConnectionAsync(Ct);
        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO identity.household (id, name, timezone)
            VALUES (@Id, @Name, 'America/Sao_Paulo')
            """,
            new { Id = householdId, Name = "Domicilio Sintetico B" },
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
                PasswordHash = passwordHash
            },
            cancellationToken: Ct));

        var sessionService = new SessionService(dataSource);
        var issued = await sessionService.CreateSessionAsync(
            new OwnerSummary(ownerId, householdId, email, displayName),
            "doe-isolated-b",
            Ct);

        var client = _api.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", issued.AccessToken);
        return client;
    }
}
