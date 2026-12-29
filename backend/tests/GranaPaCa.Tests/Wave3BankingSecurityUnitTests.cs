using System.Text;
using GranaPaCa.Modules.Banking;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Banking.Providers;
using GranaPaCa.Modules.Categorization;
using GranaPaCa.Modules.Categorization.Contracts;
using GranaPaCa.Modules.Planning;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;

namespace GranaPaCa.Tests;

public sealed class Wave3BankingSecurityUnitTests
{
    private static readonly TimeZoneInfo SaoPauloTz = TimeZoneInfo.FindSystemTimeZoneById("America/Sao_Paulo");

    [Fact]
    public void ProfileCatalog_loads_all_canonical_yaml_profiles_from_repository()
    {
        var profilesDir = FindRepoProfilesDirectory();
        if (profilesDir is null)
        {
            // Scratch build copies outside repo root do not copy ../profiles; verify via explicit temp directory below.
            return;
        }

        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Profiles:Directory"] = profilesDir })
            .Build();

        var catalog = new ProfileCatalog(config, NullLogger<ProfileCatalog>.Instance);
        var snapshot = catalog.GetCatalog();

        Assert.True(snapshot.Occupations.Count >= 5);
        Assert.True(snapshot.HomeTraits.Count >= 4);
        Assert.True(snapshot.TransportModes.Count >= 4);

        // Verify canonical YAML rule IDs (not hardcoded fallback IDs) were loaded from profiles/desenvolvedor.yaml
        // and that match.categories is preserved as a match guard rather than an output category (BANK-H04).
        var devRules = catalog.PreviewRules(["desenvolvedor"], [], []);
        Assert.Contains(devRules, r => r.TemplateId == "dev-internet-estavel" && r.Brand == "Trabalho");
        Assert.Contains(devRules, r =>
            r.TemplateId == "dev-ferramentas-nuvem" &&
            r.Category is null &&
            r.MatchPattern.StartsWith("categories:services&", StringComparison.Ordinal));
    }

    [Fact]
    public void ProfileCatalog_parses_canonical_schema_and_rejects_yaml_alias_bombs()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"granapaca-profiles-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        try
        {
            File.WriteAllText(
                Path.Combine(tempDir, "valid.yaml"),
                """
                id: perfil-teste-yaml
                group: occupation
                label: Perfil Teste
                description: Descricao de teste com mais de dez caracteres.
                rules:
                  - id: teste-nuvem
                    name: Nuvem teste
                    explanation: Explicacao curta para regra de nuvem.
                    essentiality: essential
                    brand: Trabalho
                    match:
                      categories: [services]
                      keywords: [vercel, digitalocean]
                  - id: teste-cat-only
                    name: Somente categoria
                    explanation: Regra apenas por categoria sem keywords.
                    essentiality: important
                    match:
                      categories: [education]
                """);

            File.WriteAllText(
                Path.Combine(tempDir, "bomb.yaml"),
                """
                id: bomb-profile
                group: occupation
                label: Bomb
                description: Alias bomb must be rejected safely.
                a: &a ["x", "x", "x", "x"]
                b: &b [*a, *a, *a, *a]
                rules: []
                """);

            var config = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?> { ["Profiles:Directory"] = tempDir })
                .Build();

            var catalog = new ProfileCatalog(config, NullLogger<ProfileCatalog>.Instance);
            Assert.True(catalog.IsKnownOccupation("perfil-teste-yaml"));
            Assert.False(catalog.IsKnownOccupation("bomb-profile"));

            var rules = catalog.PreviewRules(["perfil-teste-yaml"], [], []);
            var cloudRule = Assert.Single(rules, r => r.TemplateId == "teste-nuvem");
            Assert.Equal("categories:services&vercel|digitalocean", cloudRule.MatchPattern);
            Assert.Null(cloudRule.Category);
            Assert.Equal("Trabalho", cloudRule.Brand);

            var catOnlyRule = Assert.Single(rules, r => r.TemplateId == "teste-cat-only");
            Assert.Equal("category:education", catOnlyRule.MatchPattern);
            Assert.Null(catOnlyRule.Category);
        }
        finally
        {
            Directory.Delete(tempDir, recursive: true);
        }
    }

    [Theory]
    [InlineData("imposto predial", "posto", false)]
    [InlineData("posto estrada real", "posto", true)]
    [InlineData("gasolina aditivada", "gas", false)]
    [InlineData("gasto extra", "gas", false)]
    [InlineData("conta de gas", "gas", true)]
    [InlineData("feira do bairro", "feira", true)]
    [InlineData("compra 1999 loja", "99", false)]
    [InlineData("99 pop corrida", "99", true)]
    public void Categorization_pattern_matching_enforces_word_boundaries(string rawDesc, string pattern, bool expected)
    {
        var normalized = MerchantNormalizer.NormalizeDescription(rawDesc);
        Assert.Equal(expected, CategorizationEngine.PatternMatches(normalized, pattern, candidateCategory: null));
    }

    [Fact]
    public void DateParser_handles_utc_midnight_non_utc_offsets_and_offsetless_timestamps()
    {
        // Pure UTC midnight preserves calendar day (ADR-015).
        Assert.Equal(new DateOnly(2026, 3, 16), DateParser.ParseProviderDate("2026-03-16T00:00:00Z", SaoPauloTz));
        Assert.Equal(new DateOnly(2026, 3, 16), DateParser.ParseProviderDate("2026-03-16T00:00:00+00:00", SaoPauloTz));

        // Non-UTC offset that happens to equal 00:00:00Z MUST convert to instance timezone (BANK-M01).
        Assert.Equal(new DateOnly(2026, 3, 15), DateParser.ParseProviderDate("2026-03-16T03:00:00+03:00", SaoPauloTz));

        // Offset-less timestamps must NOT depend on host TimeZoneInfo.Local.
        Assert.Equal(new DateOnly(2026, 3, 15), DateParser.ParseProviderDate("2026-03-15T23:30:00", SaoPauloTz));
        Assert.Equal(new DateOnly(2026, 3, 15), DateParser.ParseProviderDate("2026-03-15", SaoPauloTz));
    }

    [Fact]
    public void MoneyConverter_rejects_long_min_value_overflow()
    {
        Assert.Throws<OverflowException>(() => MoneyConverter.ConvertDecimalToCents(-92233720368547758.08m));
    }

    [Theory]
    [InlineData("=CMD|' /C calc'!A0", true)]
    [InlineData("\n=1+1", true)]
    [InlineData("\r+1", true)]
    [InlineData("\t-1", true)]
    [InlineData("\u00A0=HYPERLINK(\"http://example.invalid\")", true)]
    [InlineData("   @SUM(A1:A2)", true)]
    [InlineData("Padaria Central", false)]
    public void Csv_export_formula_neutralization_catches_unicode_whitespace_and_control_prefixes(string input, bool expected)
    {
        Assert.Equal(expected, BankingExportService.NeedsFormulaNeutralization(input));
    }

    [Fact]
    public void Ofx_parser_rejects_out_of_range_timezone_offset_and_excessive_transactions()
    {
        const string badOffsetOfx = """
            <OFX>
            <BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL
            <BANKTRANLIST>
            <STMTTRN>
            <TRNTYPE>DEBIT
            <DTPOSTED>20260315120000[+14:30:BRT]
            <TRNAMT>-10.00
            <FITID>BAD-OFFSET-1
            <MEMO>Offset invalido
            </STMTTRN>
            </BANKTRANLIST>
            </STMTRS></STMTTRNRS></BANKMSGSRSV1>
            </OFX>
            """;

        var (ok, error, _) = OfxStatementParser.Parse(badOffsetOfx, SaoPauloTz);
        Assert.False(ok);
        Assert.Contains("Data inválida", error ?? string.Empty);

        var sb = new StringBuilder();
        sb.Append("<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL<BANKTRANLIST>");
        for (var i = 0; i < 10_001; i++)
        {
            sb.Append($"<STMTTRN><DTPOSTED>20260315<TRNAMT>-1.00<FITID>T{i}<MEMO>X</STMTTRN>");
        }

        sb.Append("</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>");
        var (okMany, errorMany, _) = OfxStatementParser.Parse(sb.ToString(), SaoPauloTz);
        Assert.False(okMany);
        Assert.Contains("10000", errorMany ?? string.Empty);
    }

    [Fact]
    public void Csv_parser_rejects_excessive_columns_and_excessive_rows()
    {
        var wideHeader = "Data;Descrição;Valor;" + string.Join(';', Enumerable.Range(1, 65).Select(i => $"Col{i}"));
        var (wideOk, wideError, _) = CsvStatementParser.Parse(wideHeader + "\n15/03/2026;Item;-10,00\n", SaoPauloTz);
        Assert.False(wideOk);
        Assert.Contains("64", wideError ?? string.Empty);

        var sb = new StringBuilder("Data;Descrição;Valor\n");
        for (var i = 0; i < 10_001; i++)
        {
            sb.Append("15/03/2026;Item;-1,00\n");
        }

        var (rowsOk, rowsError, _) = CsvStatementParser.Parse(sb.ToString(), SaoPauloTz);
        Assert.False(rowsOk);
        Assert.Contains("10000", rowsError ?? string.Empty);
    }

    [Theory]
    [InlineData("United Airlines", false)]
    [InlineData("Documentacao cartorio", false)]
    [InlineData("Doctor Consulta", false)]
    [InlineData("TED para poupanca", true)]
    [InlineData("DOC recebido", true)]
    [InlineData("Pix Transferencia Propria", true)]
    public void Transfer_candidate_detection_enforces_word_boundaries_for_ted_and_doc(string description, bool expected)
    {
        Assert.Equal(expected, BankingSyncService.IsTransferCandidateDescription(description));
    }

    [Fact]
    public void Pluggy_client_secret_file_takes_precedence_over_env_var()
    {
        var tempFile = Path.Combine(Path.GetTempPath(), $"granapaca-pluggy-secret-{Guid.NewGuid():N}.txt");
        try
        {
            File.WriteAllText(tempFile, "  secret-from-docker-file-123  \n");
            var config = new ConfigurationBuilder()
                .AddInMemoryCollection(new Dictionary<string, string?>
                {
                    ["PLUGGY_CLIENT_SECRET_FILE"] = tempFile,
                    ["PLUGGY_CLIENT_SECRET"] = "fallback-env-secret"
                })
                .Build();

            Assert.Equal("secret-from-docker-file-123", PluggyBankProvider.ResolveClientSecret(config));
        }
        finally
        {
            File.Delete(tempFile);
        }
    }

    [Theory]
    [InlineData("0001-01", false)]
    [InlineData("9999-12", false)]
    [InlineData("1899-12", false)]
    [InlineData("2101-01", false)]
    [InlineData("2026-03", true)]
    public void Planning_month_validation_rejects_out_of_range_years(string month, bool expected)
    {
        Assert.Equal(expected, PlanningFormatting.TryParseMonth(month, SaoPauloTz, out _, out _));
    }

    [Fact]
    public void Spending_alert_parser_rejects_oversized_expression_and_long_digit_runs_linearly()
    {
        var oversized = new string('a', 501) + " R$ 100";
        Assert.False(SpendingAlertExpressionParser.TryParse(oversized, out _));
        Assert.False(SpendingAlertExpressionParser.TryExtractAmountCents(oversized, out _));

        // Long digit string must not trigger catastrophic backtracking.
        var longDigits = new string('9', 400) + " reais";
        Assert.False(SpendingAlertExpressionParser.TryExtractAmountCents(longDigits, out _));
    }

    [Fact]
    public void Categorization_compound_category_guard_prevents_false_keyword_matches()
    {
        const string transitPattern = "categories:transport&bilhete unico|riocard|bom|top|metro|onibus";

        // "Supermercado Bom Preco" already has candidateCategory = "food" -> must NOT match transport keyword "bom".
        Assert.False(CategorizationEngine.PatternMatches("supermercado bom preco", transitPattern, candidateCategory: "food"));

        // Matching category "transport" -> matches cleanly.
        Assert.True(CategorizationEngine.PatternMatches("recarga cartao bom", transitPattern, candidateCategory: "transport"));

        // Unclassified merchant (candidateCategory == null) -> keyword matches without hijacking known categories.
        Assert.True(CategorizationEngine.PatternMatches("github copilot", "categories:services&github|aws", candidateCategory: null));
    }

    [Theory]
    [InlineData("0001-01-01T00:00:01Z")]
    [InlineData("9999-12-31T23:59:59-03:00")]
    public void Csv_parser_handles_extreme_iso_timestamps_without_throwing(string extremeTimestamp)
    {
        var csv = $"Data;Descrição;Valor\n{extremeTimestamp};Item Extremo;-10,00\n";
        var (ok, error, _) = CsvStatementParser.Parse(csv, SaoPauloTz);
        Assert.False(ok);
        Assert.Contains("Data inválida", error ?? string.Empty);
    }

    [Fact]
    public void Delta_sync_cursor_parser_supports_plain_and_composite_cursors()
    {
        Assert.True(BankingDeltaSyncService.TryParseCursor("2026-03-18T12:00:00.123456Z", out var ts1, out var id1));
        Assert.Null(id1);
        Assert.Equal(2026, ts1.Year);

        var expectedId = Guid.CreateVersion7();
        Assert.True(BankingDeltaSyncService.TryParseCursor($"2026-03-18T12:00:00.123456Z|{expectedId:D}", out _, out var id2));
        Assert.Equal(expectedId, id2);

        Assert.False(BankingDeltaSyncService.TryParseCursor("2026-03-18T12:00:00Z|not-a-guid", out _, out _));
        Assert.False(BankingDeltaSyncService.TryParseCursor("invalido", out _, out _));
    }

    [Theory]
    [InlineData("item_abc-123", true)]
    [InlineData("../admin", false)]
    [InlineData("item?foo=bar", false)]
    [InlineData("item\r\nheader:1", false)]
    [InlineData("", false)]
    public void External_item_id_validation_rejects_unsafe_characters(string itemId, bool expected)
    {
        Assert.Equal(expected, BankingTaxonomy.IsValidExternalItemId(itemId));
    }

    [Fact]
    public void Export_html_generators_embed_strict_csp_meta_and_escape_dynamic_html()
    {
        const string expectedMetaCsp = "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'";
        const string expectedHttpCsp = "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";
        const string expectedMetaTag = $"<meta http-equiv=\"Content-Security-Policy\" content=\"{expectedMetaCsp}\">";

        Assert.Equal(expectedMetaCsp, BankingExportService.ExportHtmlMetaCsp);
        Assert.Equal(expectedHttpCsp, BankingExportService.ExportHtmlHttpCsp);

        var metrics = new BankingMonthMetrics(
            Month: "2026-03",
            BalanceCents: 100_000,
            SpentCents: 35_000,
            ReceivedCents: 150_000,
            LeftoverCents: 115_000,
            CardBillCents: 12_000,
            EssentialSpentCents: 35_000,
            ImportantSpentCents: 0,
            FlexibleSpentCents: 0,
            RecurringSpentCents: 0,
            AtypicalSpentCents: 0,
            SpentByCategoryCents: new Dictionary<string, long> { ["health"] = 35_000 },
            DailySpendingCents: new Dictionary<DateOnly, long>());

        var reportTxs = new List<BankingTransactionFact>
        {
            new(
                Guid.CreateVersion7(),
                Guid.CreateVersion7(),
                "Conta Aurora",
                "Banco Aurora",
                new DateOnly(2026, 3, 10),
                "Clínica <script>alert(1)</script><img src=x onerror=alert(2)>",
                -35_000,
                "expense",
                "health",
                "essential",
                "pix",
                false,
                [])
        };

        var reportHtml = BankingExportService.BuildMonthlyReportHtml(
            metrics,
            reportTxs,
            "Março de 2026",
            "10/03/2026 às 10:00");
        Assert.Contains(expectedMetaTag, reportHtml, StringComparison.Ordinal);
        Assert.DoesNotContain("<script>alert(1)</script>", reportHtml, StringComparison.Ordinal);
        Assert.DoesNotContain("<img src=x onerror=alert(2)>", reportHtml, StringComparison.Ordinal);
        Assert.Contains("&lt;script&gt;alert(1)&lt;/script&gt;", reportHtml, StringComparison.Ordinal);
        Assert.Contains("&lt;img src=x onerror=alert(2)&gt;", reportHtml, StringComparison.Ordinal);

        var irpfTxs = new List<IrpfSourceTransactionRow>
        {
            new(
                Guid.CreateVersion7(),
                Guid.CreateVersion7(),
                "Conta Aurora",
                "Banco Aurora",
                new DateOnly(2026, 2, 10),
                "Clínica Médica <script>alert(1)</script>",
                "11222333000181",
                -35_000,
                "expense",
                "health")
        };

        var dossier = BankingIrpfAndCorrectionsService.BuildIrpfDossier(
            2026,
            irpfTxs,
            new Dictionary<Guid, IrpfDeductionMarkRow>());
        var irpfHtml = BankingIrpfAndCorrectionsService.BuildIrpfHtml(dossier, "10/12/2026 às 16:00");
        Assert.Contains(expectedMetaTag, irpfHtml, StringComparison.Ordinal);
        Assert.DoesNotContain("<script>alert(1)</script>", irpfHtml, StringComparison.Ordinal);
        Assert.Contains("&lt;script&gt;alert(1)&lt;/script&gt;", irpfHtml, StringComparison.Ordinal);
    }

    private static string? FindRepoProfilesDirectory()
    {
        var dir = new DirectoryInfo(Directory.GetCurrentDirectory());
        for (var i = 0; i < 8 && dir is not null; i++)
        {
            var candidate = Path.Combine(dir.FullName, "profiles");
            if (Directory.Exists(candidate) && File.Exists(Path.Combine(candidate, "desenvolvedor.yaml")))
            {
                return candidate;
            }

            dir = dir.Parent;
        }

        return null;
    }
}
