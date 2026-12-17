using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using GranaPaCa.Modules.Categorization.Contracts;

namespace GranaPaCa.Modules.Banking;

internal static partial class CsvStatementParser
{
    private const int MaxTransactions = 10_000;
    private const int MaxColumnsPerRow = 64;
    private const int MaxHeaderScanRows = 30;

    private static readonly HashSet<string> PrimaryDateHeaders = new(StringComparer.Ordinal)
    {
        "data",
        "date",
        "data lancamento",
        "data do lancamento",
        "data transacao",
        "data da transacao",
        "data movimento",
        "data operacao",
        "data compra",
        "data da compra",
        "data de compra",
        "data e hora",
        "data hora",
        "dt",
        "dt lancamento",
        "occurred on"
    };

    private static readonly HashSet<string> SecondaryDateHeaders = new(StringComparer.Ordinal)
    {
        "data contabil",
        "data do balancete",
        "data balancete"
    };

    private static readonly HashSet<string> DescriptionHeaders = new(StringComparer.Ordinal)
    {
        "descricao",
        "description",
        "historico",
        "lancamento",
        "estabelecimento",
        "titulo",
        "title",
        "memo",
        "detalhes",
        "nome",
        "discriminacao",
        "transacao"
    };

    private static readonly HashSet<string> AmountHeaders = new(StringComparer.Ordinal)
    {
        "valor",
        "amount",
        "valor r",
        "valor em r",
        "valor brl",
        "valor em brl",
        "valor em reais",
        "quantia",
        "montante",
        "valor total"
    };

    private static readonly HashSet<string> CreditHeaders = new(StringComparer.Ordinal)
    {
        "credito",
        "credito r",
        "entrada",
        "entrada r",
        "valor credito"
    };

    private static readonly HashSet<string> DebitHeaders = new(StringComparer.Ordinal)
    {
        "debito",
        "debito r",
        "saida",
        "saida r",
        "valor debito"
    };

    private static readonly HashSet<string> TypeHeaders = new(StringComparer.Ordinal)
    {
        "tipo",
        "tipo lancamento",
        "tipo de lancamento",
        "natureza",
        "d c",
        "dc"
    };

    private static readonly HashSet<string> ExternalIdHeaders = new(StringComparer.Ordinal)
    {
        "id",
        "identificador",
        "fitid",
        "codigo",
        "codigo transacao",
        "external id"
    };

    private static readonly string[] DateFormats =
    [
        "dd/MM/yyyy",
        "d/M/yyyy",
        "yyyy-MM-dd",
        "dd-MM-yyyy",
        "d-M-yyyy"
    ];

    private static readonly string[] DateTimeFormats =
    [
        "dd/MM/yyyy HH:mm:ss",
        "dd/MM/yyyy HH:mm",
        "d/M/yyyy HH:mm:ss",
        "d/M/yyyy HH:mm",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd HH:mm"
    ];

    private sealed record HeaderLayout(
        char Delimiter,
        int HeaderRowIndex,
        int DateCol,
        int DescriptionCol,
        int SecondaryDescriptionCol,
        int AmountCol,
        int CreditCol,
        int DebitCol,
        int TypeCol,
        int ExternalIdCol,
        IReadOnlyList<string> NormalizedHeaders);

    private sealed record CsvMetadata(
        string? BankId,
        string? AccountId,
        string? AccountKind,
        string? InstitutionName,
        long? LedgerBalanceCents,
        bool IsCreditCardBillPreset);

    private sealed record RawParsedCsvRow(
        int LineNumber,
        DateOnly OccurredOn,
        string PrimaryDescription,
        string Description,
        long AmountCents,
        string RawDate,
        string RawAmount,
        string? RawExternalId);

    public static (bool Ok, string? Error, ParsedStatement? Statement) Parse(
        string content,
        TimeZoneInfo instanceTimeZone)
    {
        if (string.IsNullOrWhiteSpace(content))
        {
            return (false, "Arquivo CSV vazio.", null);
        }

        var cleaned = content.TrimStart('\uFEFF');

        if (!TryDetectDelimiterAndHeader(
                cleaned,
                out var layout,
                out var headerError))
        {
            return (false, headerError ?? "Cabeçalho CSV inválido: informe colunas de Data, Descrição e Valor.", null);
        }

        if (!TryParseCsvRecords(
                cleaned,
                layout.Delimiter,
                maxRecords: layout.HeaderRowIndex + 1 + MaxTransactions + 5000,
                maxColumns: MaxColumnsPerRow,
                stopAtMaxRecords: false,
                out var records,
                out var parseLimitError))
        {
            return (false, parseLimitError, null);
        }

        var metadata = ExtractMetadata(records, layout);
        var rawRows = new List<RawParsedCsvRow>();

        for (var i = layout.HeaderRowIndex + 1; i < records.Count; i++)
        {
            var row = records[i];
            if (IsBlankRow(row))
            {
                continue;
            }

            var lineNumber = i + 1;
            var rawDate = layout.DateCol < row.Count ? row[layout.DateCol].Trim() : string.Empty;
            var primaryDesc = layout.DescriptionCol < row.Count ? row[layout.DescriptionCol].Trim() : string.Empty;
            var secondaryDesc = layout.SecondaryDescriptionCol >= 0 && layout.SecondaryDescriptionCol < row.Count
                ? row[layout.SecondaryDescriptionCol].Trim()
                : string.Empty;
            var rawDescription = CombineDescription(primaryDesc, secondaryDesc);

            if (IsSummaryOrFooterRow(row, rawDate, rawDescription))
            {
                continue;
            }

            if (rawRows.Count >= MaxTransactions)
            {
                return (false, $"O arquivo CSV excede o limite máximo de {MaxTransactions} transações por importação.", null);
            }

            var maxRequiredCol = Math.Max(layout.DateCol, layout.DescriptionCol);
            if (layout.AmountCol >= 0)
            {
                maxRequiredCol = Math.Max(maxRequiredCol, layout.AmountCol);
            }
            else
            {
                maxRequiredCol = Math.Max(maxRequiredCol, Math.Max(layout.CreditCol, layout.DebitCol));
            }

            if (row.Count <= maxRequiredCol)
            {
                return (false, $"Linha {lineNumber} do CSV não possui todas as colunas esperadas.", null);
            }

            var rawExternalId = layout.ExternalIdCol >= 0 && layout.ExternalIdCol < row.Count
                ? row[layout.ExternalIdCol].Trim()
                : null;

            if (!TryParseCsvDate(rawDate, instanceTimeZone, out var occurredOn))
            {
                return (false, $"Data inválida na linha {lineNumber} do CSV: '{rawDate}'.", null);
            }

            if (string.IsNullOrWhiteSpace(rawDescription))
            {
                return (false, $"Descrição vazia na linha {lineNumber} do CSV.", null);
            }

            long amountCents;
            string rawAmount;
            if (layout.AmountCol >= 0)
            {
                rawAmount = row[layout.AmountCol].Trim();
                if (!TryParseBrazilianOrIsoAmount(rawAmount, out amountCents, out var amountError))
                {
                    return (false, $"Valor inválido na linha {lineNumber} do CSV: {amountError}", null);
                }

                if (layout.TypeCol >= 0 && layout.TypeCol < row.Count)
                {
                    amountCents = ApplyEntryTypeSign(amountCents, row[layout.TypeCol]);
                }
            }
            else
            {
                var rawCredit = row[layout.CreditCol].Trim();
                var rawDebit = row[layout.DebitCol].Trim();
                if (!TryParseCreditDebitAmounts(rawCredit, rawDebit, out amountCents, out rawAmount, out var amountError))
                {
                    return (false, $"Valor inválido na linha {lineNumber} do CSV: {amountError}", null);
                }
            }

            rawRows.Add(new RawParsedCsvRow(
                lineNumber,
                occurredOn,
                primaryDesc,
                rawDescription,
                amountCents,
                rawDate,
                rawAmount,
                rawExternalId));
        }

        if (rawRows.Count == 0)
        {
            return (false, "Nenhuma transação encontrada no arquivo CSV.", null);
        }

        if (metadata.IsCreditCardBillPreset && ShouldNormalizePositiveCardBillSigns(rawRows))
        {
            for (var i = 0; i < rawRows.Count; i++)
            {
                if (rawRows[i].AmountCents == long.MinValue)
                {
                    return (false, $"Valor inválido na linha {rawRows[i].LineNumber} do CSV: valor excede o limite suportado.", null);
                }

                rawRows[i] = rawRows[i] with { AmountCents = -rawRows[i].AmountCents };
            }
        }

        var transactions = new List<ParsedStatementTransaction>(rawRows.Count);
        var legacyOccurrenceCounts = new Dictionary<(DateOnly, long, string), int>();
        var dedupOccurrenceCounts = new Dictionary<(DateOnly, long, string), int>();

        foreach (var item in rawRows)
        {
            string externalId;
            if (!string.IsNullOrWhiteSpace(item.RawExternalId))
            {
                externalId = $"csv:id:{item.RawExternalId}";
            }
            else
            {
                var legacySourceDesc = !string.IsNullOrWhiteSpace(item.PrimaryDescription)
                    ? item.PrimaryDescription
                    : item.Description;
                var legacyNormDesc = MerchantNormalizer.NormalizeDescription(legacySourceDesc);
                var legacyKey = (item.OccurredOn, item.AmountCents, legacyNormDesc);
                var legacyOccurrenceIndex = legacyOccurrenceCounts.GetValueOrDefault(legacyKey, 0);
                legacyOccurrenceCounts[legacyKey] = legacyOccurrenceIndex + 1;
                externalId = $"csv:{StatementIdHelper.ComputeDeterministicHash(item.OccurredOn, item.AmountCents, legacySourceDesc, legacyOccurrenceIndex)}";
            }

            var normalizedMerchant = StatementIdHelper.NormalizeMerchantForDeduplication(item.Description);
            var dedupBucket = (item.OccurredOn, item.AmountCents, normalizedMerchant);
            var dedupOccurrenceIndex = dedupOccurrenceCounts.GetValueOrDefault(dedupBucket, 0);
            dedupOccurrenceCounts[dedupBucket] = dedupOccurrenceIndex + 1;
            var deduplicationKey = StatementIdHelper.ComputeDeduplicationKey(item.OccurredOn, item.AmountCents, item.Description, dedupOccurrenceIndex);

            var rawPayloadJson = JsonSerializer.Serialize(new
            {
                format = "csv",
                delimiter = layout.Delimiter.ToString(),
                lineNumber = item.LineNumber,
                date = item.RawDate,
                description = item.Description,
                amount = item.RawAmount,
                externalId = item.RawExternalId,
                deduplicationKey
            });

            transactions.Add(new ParsedStatementTransaction(
                externalId,
                item.OccurredOn,
                item.Description,
                item.AmountCents,
                rawPayloadJson,
                deduplicationKey));
        }

        var statement = new ParsedStatement(
            "csv",
            BankId: metadata.BankId,
            AccountId: metadata.AccountId,
            AccountKind: metadata.AccountKind,
            InstitutionName: metadata.InstitutionName,
            LedgerBalanceCents: metadata.LedgerBalanceCents,
            Transactions: transactions);

        return (true, null, statement);
    }

    private static bool TryDetectDelimiterAndHeader(
        string content,
        out HeaderLayout layout,
        out string? error)
    {
        layout = default!;
        error = null;

        var (semicolonCount, commaCount) = CountDelimitersInSampleLines(content);
        char[] candidates = semicolonCount >= commaCount ? [';', ','] : [',', ';'];

        foreach (var candidate in candidates)
        {
            if (!TryParseCsvRecords(content, candidate, maxRecords: MaxHeaderScanRows, maxColumns: MaxColumnsPerRow, stopAtMaxRecords: true, out var previewRecords, out var previewError))
            {
                error = previewError;
                return false;
            }

            for (var r = 0; r < previewRecords.Count; r++)
            {
                var row = previewRecords[r];
                if (row.Count < 3 || IsBlankRow(row))
                {
                    continue;
                }

                var dCol = -1;
                var fallbackDateCol = -1;
                var descCol = -1;
                var secondaryDescCol = -1;
                var amtCol = -1;
                var creditCol = -1;
                var debitCol = -1;
                var typeCol = -1;
                var idCol = -1;
                var normalizedHeaders = new string[row.Count];

                for (var c = 0; c < row.Count; c++)
                {
                    var normHeader = MerchantNormalizer.NormalizeDescription(row[c]);
                    normalizedHeaders[c] = normHeader;

                    if (dCol < 0 && PrimaryDateHeaders.Contains(normHeader))
                    {
                        dCol = c;
                    }
                    else if (fallbackDateCol < 0 && SecondaryDateHeaders.Contains(normHeader))
                    {
                        fallbackDateCol = c;
                    }
                    else if (DescriptionHeaders.Contains(normHeader))
                    {
                        if (descCol < 0)
                        {
                            descCol = c;
                        }
                        else if (secondaryDescCol < 0)
                        {
                            secondaryDescCol = c;
                        }
                    }
                    else if (amtCol < 0 && AmountHeaders.Contains(normHeader))
                    {
                        amtCol = c;
                    }
                    else if (creditCol < 0 && CreditHeaders.Contains(normHeader))
                    {
                        creditCol = c;
                    }
                    else if (debitCol < 0 && DebitHeaders.Contains(normHeader))
                    {
                        debitCol = c;
                    }
                    else if (typeCol < 0 && TypeHeaders.Contains(normHeader))
                    {
                        typeCol = c;
                    }
                    else if (idCol < 0 && ExternalIdHeaders.Contains(normHeader))
                    {
                        idCol = c;
                    }
                }

                var resolvedDateCol = dCol >= 0 ? dCol : fallbackDateCol;
                var hasAmountColumns = amtCol >= 0 || (creditCol >= 0 && debitCol >= 0);

                if (resolvedDateCol >= 0 && descCol >= 0 && hasAmountColumns)
                {
                    layout = new HeaderLayout(
                        candidate,
                        r,
                        resolvedDateCol,
                        descCol,
                        secondaryDescCol,
                        amtCol,
                        creditCol,
                        debitCol,
                        typeCol,
                        idCol,
                        normalizedHeaders);
                    return true;
                }
            }
        }

        return false;
    }

    private static (int Semicolons, int Commas) CountDelimitersInSampleLines(string content)
    {
        var semicolons = 0;
        var commas = 0;
        var sampled = 0;
        using var reader = new StringReader(content);
        while (sampled < 10 && reader.ReadLine() is { } line)
        {
            if (string.IsNullOrWhiteSpace(line))
            {
                continue;
            }

            semicolons += CountUnquoted(line, ';');
            commas += CountUnquoted(line, ',');
            sampled++;
        }

        return (semicolons, commas);
    }

    private static CsvMetadata ExtractMetadata(List<List<string>> records, HeaderLayout layout)
    {
        BrazilianBankPreset? detectedBank = null;
        string? accountId = null;
        string? accountKind = null;
        long? ledgerBalanceCents = null;

        for (var r = 0; r < layout.HeaderRowIndex && r < records.Count; r++)
        {
            var row = records[r];
            if (IsBlankRow(row))
            {
                continue;
            }

            var joinedRow = string.Join(" ", row.Where(c => !string.IsNullOrWhiteSpace(c)));
            detectedBank ??= BrazilianBankPresets.FindByText(joinedRow);

            var normalizedRow = MerchantNormalizer.NormalizeDescription(joinedRow);
            if (accountKind is null)
            {
                if (normalizedRow.Contains("fatura", StringComparison.Ordinal) ||
                    normalizedRow.Contains("cartao", StringComparison.Ordinal))
                {
                    accountKind = "credit_card";
                }
                else if (normalizedRow.Contains("poupanca", StringComparison.Ordinal))
                {
                    accountKind = "savings";
                }
                else if (normalizedRow.Contains("conta corrente", StringComparison.Ordinal))
                {
                    accountKind = "checking";
                }
            }

            for (var c = 0; c < row.Count; c++)
            {
                var cell = row[c].Trim();
                if (string.IsNullOrEmpty(cell))
                {
                    continue;
                }

                var normCell = MerchantNormalizer.NormalizeDescription(cell);
                var nextCell = c + 1 < row.Count ? row[c + 1].Trim() : string.Empty;

                if (accountId is null &&
                    (normCell is "conta" or "conta corrente" or "numero da conta" or "n conta" ||
                     normCell.StartsWith("conta ", StringComparison.Ordinal)))
                {
                    var extracted = ExtractMetadataValue(cell, nextCell);
                    if (!string.IsNullOrWhiteSpace(extracted) && extracted.Any(char.IsDigit))
                    {
                        accountId = extracted;
                    }
                }

                if (ledgerBalanceCents is null &&
                    (normCell is "saldo" or "saldo atual" or "saldo disponivel" or "saldo final" ||
                     normCell.StartsWith("saldo ", StringComparison.Ordinal)))
                {
                    var rawBalance = ExtractMetadataValue(cell, nextCell);
                    if (!string.IsNullOrWhiteSpace(rawBalance) &&
                        TryParseBrazilianOrIsoAmount(rawBalance, out var parsedBalance, out _))
                    {
                        ledgerBalanceCents = parsedBalance;
                    }
                }
            }
        }

        var headers = new HashSet<string>(layout.NormalizedHeaders, StringComparer.Ordinal);
        var isCreditCardBillPreset = false;

        if (headers.Contains("date") && headers.Contains("title") && headers.Contains("amount"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("0260");
            accountKind ??= "credit_card";
            isCreditCardBillPreset = true;
        }
        else if (headers.Contains("data") && headers.Contains("valor") &&
                 headers.Contains("identificador") && headers.Contains("descricao"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("0260");
            accountKind ??= "checking";
        }
        else if (headers.Contains("data de compra") &&
                 (headers.Contains("nome no cartao") || headers.Contains("final do cartao") || headers.Contains("valor em us")))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("336");
            accountKind ??= "credit_card";
            isCreditCardBillPreset = true;
        }
        else if (headers.Contains("data lancamento") && headers.Contains("data contabil") &&
                 headers.Contains("titulo") && headers.Contains("descricao"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("336");
            accountKind ??= "checking";
        }
        else if (headers.Contains("estabelecimento") && headers.Contains("portador") && headers.Contains("parcela"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("348");
            accountKind ??= "credit_card";
            isCreditCardBillPreset = true;
        }
        else if (headers.Contains("data e hora") && headers.Contains("transacao") && headers.Contains("descricao"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("208");
            accountKind ??= "checking";
        }
        else if (headers.Contains("data lancamento") && headers.Contains("historico") &&
                 headers.Contains("descricao") && headers.Contains("saldo"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("077");
            accountKind ??= "checking";
        }
        else if (headers.Contains("tipo lancamento") &&
                 (headers.Contains("dependencia origem") || headers.Contains("data do balancete") ||
                  headers.Contains("numero do documento") || headers.Contains("n documento")))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("001");
            accountKind ??= "checking";
        }
        else if (headers.Contains("docto") && layout.CreditCol >= 0 && layout.DebitCol >= 0)
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("237");
            accountKind ??= "checking";
        }
        else if (headers.Contains("ag origem") && headers.Contains("lancamento"))
        {
            detectedBank ??= BrazilianBankPresets.FindByBankCode("341");
            accountKind ??= "checking";
        }

        return new CsvMetadata(
            detectedBank?.BankCode,
            accountId,
            accountKind,
            detectedBank?.InstitutionName,
            ledgerBalanceCents,
            isCreditCardBillPreset);
    }

    private static string? ExtractMetadataValue(string labelCell, string nextCell)
    {
        var colonIdx = labelCell.IndexOf(':');
        if (colonIdx >= 0 && colonIdx + 1 < labelCell.Length)
        {
            var inlineVal = labelCell[(colonIdx + 1)..].Trim();
            if (!string.IsNullOrWhiteSpace(inlineVal))
            {
                return inlineVal;
            }
        }

        return string.IsNullOrWhiteSpace(nextCell) ? null : nextCell;
    }

    private static string CombineDescription(string primary, string secondary)
    {
        if (!string.IsNullOrWhiteSpace(primary) && !string.IsNullOrWhiteSpace(secondary))
        {
            if (secondary.Contains(primary, StringComparison.OrdinalIgnoreCase))
            {
                return secondary;
            }

            if (primary.Contains(secondary, StringComparison.OrdinalIgnoreCase))
            {
                return primary;
            }

            return $"{primary} - {secondary}";
        }

        return !string.IsNullOrWhiteSpace(primary) ? primary : secondary;
    }

    private static bool IsSummaryOrFooterRow(List<string> row, string rawDate, string rawDescription)
    {
        var normDesc = MerchantNormalizer.NormalizeDescription(rawDescription);
        if (IsUnambiguousSummaryLabel(normDesc))
        {
            return true;
        }

        if (string.IsNullOrWhiteSpace(rawDate))
        {
            if (IsDateLessSummaryLabel(normDesc))
            {
                return true;
            }

            foreach (var cell in row)
            {
                if (!string.IsNullOrWhiteSpace(cell))
                {
                    return IsDateLessSummaryLabel(MerchantNormalizer.NormalizeDescription(cell));
                }
            }

            return false;
        }

        return IsUnambiguousSummaryLabel(MerchantNormalizer.NormalizeDescription(rawDate));
    }

    private static bool IsUnambiguousSummaryLabel(string normalized) =>
        normalized is "saldo anterior"
            or "saldo do dia"
            or "saldo final"
            or "saldo atual"
            or "saldo disponivel"
            or "saldo bloqueado"
            or "saldo em conta"
            or "s a l d o"
            or "total geral"
            or "total de lancamentos"
            or "total da fatura"
            or "total fatura";

    private static bool IsDateLessSummaryLabel(string normalized) =>
        IsUnambiguousSummaryLabel(normalized) ||
        normalized is "saldo" or "total" or "subtotal";

    private static long ApplyEntryTypeSign(long amountCents, string rawType)
    {
        if (amountCents == 0 || amountCents == long.MinValue)
        {
            return amountCents;
        }

        var normalized = MerchantNormalizer.NormalizeDescription(rawType);
        return normalized switch
        {
            "d" or "debito" or "saida" or "s" or "compra" or "pagamento" => -Math.Abs(amountCents),
            "c" or "credito" or "entrada" or "e" => Math.Abs(amountCents),
            _ => amountCents
        };
    }

    private static bool TryParseCreditDebitAmounts(
        string rawCredit,
        string rawDebit,
        out long amountCents,
        out string rawAmount,
        out string? error)
    {
        amountCents = 0;
        rawAmount = string.Empty;
        error = null;

        var hasCredit = !IsEmptyOrDashAmount(rawCredit);
        var hasDebit = !IsEmptyOrDashAmount(rawDebit);

        if (!hasCredit && !hasDebit)
        {
            error = "valor vazio nas colunas de crédito e débito.";
            return false;
        }

        long creditCents = 0;
        if (hasCredit)
        {
            if (!TryParseBrazilianOrIsoAmount(rawCredit, out creditCents, out error))
            {
                return false;
            }
        }

        long debitCents = 0;
        if (hasDebit)
        {
            if (!TryParseBrazilianOrIsoAmount(rawDebit, out debitCents, out error))
            {
                return false;
            }
        }

        if (creditCents != 0)
        {
            amountCents = Math.Abs(creditCents);
            rawAmount = rawCredit;
            return true;
        }

        if (debitCents != 0)
        {
            amountCents = -Math.Abs(debitCents);
            rawAmount = rawDebit;
            return true;
        }

        amountCents = 0;
        rawAmount = hasCredit ? rawCredit : rawDebit;
        return true;
    }

    private static bool IsEmptyOrDashAmount(string raw) =>
        string.IsNullOrWhiteSpace(raw) || raw.Trim() is "-" or "--";

    private static bool ShouldNormalizePositiveCardBillSigns(List<RawParsedCsvRow> rows)
    {
        var positivePurchases = 0;
        var negativePurchases = 0;

        foreach (var row in rows)
        {
            if (row.AmountCents == 0)
            {
                continue;
            }

            var normDesc = MerchantNormalizer.NormalizeDescription(row.Description);
            if (normDesc.Contains("pagamento recebido", StringComparison.Ordinal) ||
                normDesc.Contains("pagamento de fatura", StringComparison.Ordinal) ||
                normDesc.Contains("pagamento fatura", StringComparison.Ordinal) ||
                normDesc.Contains("estorno", StringComparison.Ordinal) ||
                normDesc.Contains("credito na fatura", StringComparison.Ordinal) ||
                normDesc.Contains("desconto antecipacao", StringComparison.Ordinal))
            {
                continue;
            }

            if (row.AmountCents > 0)
            {
                positivePurchases++;
            }
            else
            {
                negativePurchases++;
            }
        }

        return positivePurchases > negativePurchases;
    }

    private static int CountUnquoted(string line, char target)
    {
        var inQuotes = false;
        var count = 0;
        foreach (var ch in line)
        {
            if (ch == '"')
            {
                inQuotes = !inQuotes;
            }
            else if (!inQuotes && ch == target)
            {
                count++;
            }
        }

        return count;
    }

    private static bool TryParseCsvRecords(
        string content,
        char delimiter,
        int maxRecords,
        int maxColumns,
        bool stopAtMaxRecords,
        out List<List<string>> records,
        out string? error)
    {
        records = [];
        error = null;
        var currentRow = new List<string>();
        var field = new StringBuilder();
        var inQuotes = false;

        for (var i = 0; i < content.Length; i++)
        {
            var ch = content[i];

            if (inQuotes)
            {
                if (ch == '"')
                {
                    if (i + 1 < content.Length && content[i + 1] == '"')
                    {
                        field.Append('"');
                        i++;
                    }
                    else
                    {
                        inQuotes = false;
                    }
                }
                else
                {
                    field.Append(ch);
                }

                continue;
            }

            if (ch == '"' && field.Length == 0)
            {
                inQuotes = true;
            }
            else if (ch == delimiter)
            {
                currentRow.Add(field.ToString());
                if (currentRow.Count >= maxColumns)
                {
                    error = $"Uma linha do CSV excede o limite máximo de {maxColumns} colunas.";
                    return false;
                }

                field.Clear();
            }
            else if (ch == '\r' || ch == '\n')
            {
                if (ch == '\r' && i + 1 < content.Length && content[i + 1] == '\n')
                {
                    i++;
                }

                currentRow.Add(field.ToString());
                field.Clear();
                records.Add(currentRow);
                if (records.Count >= maxRecords)
                {
                    if (stopAtMaxRecords)
                    {
                        return true;
                    }

                    error = $"O arquivo CSV excede o limite máximo de {MaxTransactions} transações por importação.";
                    return false;
                }

                currentRow = [];
            }
            else
            {
                field.Append(ch);
            }
        }

        if (field.Length > 0 || currentRow.Count > 0)
        {
            currentRow.Add(field.ToString());
            if (currentRow.Count > maxColumns)
            {
                error = $"Uma linha do CSV excede o limite máximo de {maxColumns} colunas.";
                return false;
            }

            records.Add(currentRow);
        }

        return true;
    }

    private static bool IsBlankRow(List<string> row)
    {
        for (var i = 0; i < row.Count; i++)
        {
            if (!string.IsNullOrWhiteSpace(row[i]))
            {
                return false;
            }
        }

        return true;
    }

    private static bool TryParseCsvDate(
        string raw,
        TimeZoneInfo instanceTimeZone,
        out DateOnly date)
    {
        date = default;
        if (string.IsNullOrWhiteSpace(raw))
        {
            return false;
        }

        var trimmed = raw.Trim();
        if (DateOnly.TryParseExact(
                trimmed,
                DateFormats,
                CultureInfo.InvariantCulture,
                DateTimeStyles.None,
                out date))
        {
            return date.Year is >= 1900 and <= 2100;
        }

        if (DateTime.TryParseExact(
                trimmed,
                DateTimeFormats,
                CultureInfo.InvariantCulture,
                DateTimeStyles.None,
                out var dateTime))
        {
            date = DateOnly.FromDateTime(dateTime);
            return date.Year is >= 1900 and <= 2100;
        }

        if (trimmed.Contains('T', StringComparison.OrdinalIgnoreCase))
        {
            try
            {
                date = DateParser.ParseProviderDate(trimmed, instanceTimeZone);
                return date.Year is >= 1900 and <= 2100;
            }
            catch (Exception ex) when (ex is FormatException or ArgumentOutOfRangeException)
            {
                return false;
            }
        }

        return false;
    }

    private static bool TryParseBrazilianOrIsoAmount(
        string raw,
        out long cents,
        out string? error)
    {
        cents = 0;
        error = null;

        if (string.IsNullOrWhiteSpace(raw))
        {
            error = "valor vazio.";
            return false;
        }

        var cleaned = raw.Trim()
            .Replace("R$", string.Empty, StringComparison.OrdinalIgnoreCase)
            .Replace("\u00A0", string.Empty, StringComparison.Ordinal)
            .Replace(" ", string.Empty, StringComparison.Ordinal);

        var negative = false;
        if (cleaned.StartsWith('(') && cleaned.EndsWith(')') && cleaned.Length > 2)
        {
            negative = true;
            cleaned = cleaned[1..^1];
        }

        if (cleaned.StartsWith('-'))
        {
            negative = !negative;
            cleaned = cleaned[1..];
        }
        else if (cleaned.StartsWith('+'))
        {
            cleaned = cleaned[1..];
        }
        else if (cleaned.EndsWith('-'))
        {
            negative = !negative;
            cleaned = cleaned[..^1];
        }

        if (cleaned.Length == 0)
        {
            error = $"formato numérico inválido ('{raw}').";
            return false;
        }

        var lastDot = cleaned.LastIndexOf('.');
        var lastComma = cleaned.LastIndexOf(',');

        string normalized;
        if (lastDot >= 0 && lastComma >= 0)
        {
            if (lastComma > lastDot)
            {
                // Brazilian format: 1.234,56 (strictly validate thousands grouping).
                if (!BrazilianGroupedDecimalRegex().IsMatch(cleaned))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                normalized = cleaned.Replace(".", string.Empty, StringComparison.Ordinal)
                    .Replace(',', '.');
            }
            else
            {
                // US/ISO format: 1,234.56 (strictly validate thousands grouping).
                if (!UsGroupedDecimalRegex().IsMatch(cleaned))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                normalized = cleaned.Replace(",", string.Empty, StringComparison.Ordinal);
            }
        }
        else if (lastComma >= 0)
        {
            var commaCount = cleaned.Count(c => c == ',');
            if (commaCount > 1)
            {
                // US/ISO multi-thousands integer: 1,000,000.
                if (!UsMultiThousandsIntegerRegex().IsMatch(cleaned))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                normalized = cleaned.Replace(",", string.Empty, StringComparison.Ordinal);
            }
            else
            {
                // Single comma: Brazilian decimal (e.g. -18,50). Reject >2 fractional digits to prevent 1000x corruption or fractional cents.
                if (!SingleCommaDecimalRegex().IsMatch(cleaned))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                var fractionalLength = cleaned.Length - lastComma - 1;
                if (fractionalLength > 2)
                {
                    error = $"valor '{raw}' contém fração de centavo ou separador ambíguo (ADR-013).";
                    return false;
                }

                normalized = cleaned.Replace(',', '.');
            }
        }
        else if (lastDot >= 0)
        {
            var dotCount = cleaned.Count(c => c == '.');
            if (dotCount > 1)
            {
                // Brazilian multi-thousands integer: 1.000.000.
                if (!BrazilianMultiThousandsIntegerRegex().IsMatch(cleaned))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                normalized = cleaned.Replace(".", string.Empty, StringComparison.Ordinal);
            }
            else if (BrazilianSingleThousandsIntegerRegex().IsMatch(cleaned))
            {
                // Brazilian thousands integer without cents (e.g. -1.000, -1.500): BRL has max 2 decimal places (ADR-013).
                normalized = cleaned.Replace(".", string.Empty, StringComparison.Ordinal);
            }
            else if (IsoDotDecimalRegex().IsMatch(cleaned))
            {
                // ISO decimal with 1 or 2 decimal places (e.g. -75.00, 12.5).
                normalized = cleaned;
            }
            else
            {
                error = $"formato numérico inválido ou fração de centavo ('{raw}').";
                return false;
            }
        }
        else
        {
            if (!PlainIntegerRegex().IsMatch(cleaned))
            {
                error = $"formato numérico inválido ('{raw}').";
                return false;
            }

            normalized = cleaned;
        }

        if (negative)
        {
            normalized = "-" + normalized;
        }

        if (!decimal.TryParse(
                normalized,
                NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint,
                CultureInfo.InvariantCulture,
                out var amount))
        {
            error = $"formato numérico inválido ('{raw}').";
            return false;
        }

        try
        {
            cents = MoneyConverter.ConvertDecimalToCents(amount);
            return true;
        }
        catch (InvalidOperationException)
        {
            error = $"valor '{raw}' contém fração de centavo (ADR-013).";
            return false;
        }
        catch (OverflowException)
        {
            error = $"valor '{raw}' excede o limite suportado.";
            return false;
        }
    }

    [GeneratedRegex(@"^\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex PlainIntegerRegex();

    [GeneratedRegex(@"^\d{1,3}(?:\.\d{3})+,\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex BrazilianGroupedDecimalRegex();

    [GeneratedRegex(@"^\d{1,3}(?:,\d{3})+\.\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex UsGroupedDecimalRegex();

    [GeneratedRegex(@"^\d{1,3}(?:,\d{3}){2,}$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex UsMultiThousandsIntegerRegex();

    [GeneratedRegex(@"^\d+,\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex SingleCommaDecimalRegex();

    [GeneratedRegex(@"^\d{1,3}(?:\.\d{3}){2,}$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex BrazilianMultiThousandsIntegerRegex();

    [GeneratedRegex(@"^[1-9]\d{0,2}\.\d{3}$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex BrazilianSingleThousandsIntegerRegex();

    [GeneratedRegex(@"^\d+\.\d{1,2}$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex IsoDotDecimalRegex();
}
