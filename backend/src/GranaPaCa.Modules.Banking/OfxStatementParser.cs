using System.Globalization;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using GranaPaCa.Modules.Categorization.Contracts;

namespace GranaPaCa.Modules.Banking;

internal sealed record ParsedStatement(
    string Format,
    string? BankId,
    string? AccountId,
    string? AccountKind,
    string? InstitutionName,
    long? LedgerBalanceCents,
    IReadOnlyList<ParsedStatementTransaction> Transactions);

internal sealed record ParsedStatementTransaction(
    string ExternalId,
    DateOnly OccurredOn,
    string Description,
    long AmountCents,
    string RawPayloadJson,
    string? DeduplicationKey = null);

internal sealed record BrazilianBankPreset(
    string BankCode,
    string InstitutionName,
    string[] NumericCodes,
    string[] NameAliases);

internal static class BrazilianBankPresets
{
    public static readonly IReadOnlyList<BrazilianBankPreset> All =
    [
        new("0260", "Nubank", ["0260", "260"], ["nubank", "nu pagamentos", "nu financeira", "nu bank"]),
        new("341", "Itaú", ["341", "0341"], ["itau", "itau unibanco", "banco itau", "itaucard"]),
        new("077", "Banco Inter", ["077", "0077", "77"], ["banco inter", "inter s a", "inter sa", "intermedium", "inter"]),
        new("237", "Bradesco", ["237", "0237"], ["bradesco", "banco bradesco", "bradescard"]),
        new("001", "Banco do Brasil", ["001", "0001", "1"], ["banco do brasil", "bco do brasil", "bb s a", "bb sa"]),
        new("033", "Santander", ["033", "0033", "33"], ["santander", "banco santander", "santander brasil"]),
        new("336", "C6 Bank", ["336", "0336"], ["c6 bank", "banco c6", "c6 s a", "c6 sa", "c6bank"]),
        new("348", "XP", ["348", "0348", "102", "0102"], ["banco xp", "xp investimentos", "xp cctvm", "cartao xp", "xp"]),
        new("208", "BTG Pactual", ["208", "0208"], ["btg pactual", "banco btg", "btg"])
    ];

    public static BrazilianBankPreset? FindByBankCode(string? bankCode)
    {
        if (string.IsNullOrWhiteSpace(bankCode))
        {
            return null;
        }

        var digits = new string(bankCode.Where(char.IsDigit).ToArray());
        if (digits.Length == 0)
        {
            return null;
        }

        var trimmedZeroes = digits.TrimStart('0');
        if (trimmedZeroes.Length == 0)
        {
            return null;
        }

        foreach (var preset in All)
        {
            foreach (var code in preset.NumericCodes)
            {
                if (string.Equals(code, digits, StringComparison.Ordinal) ||
                    string.Equals(code.TrimStart('0'), trimmedZeroes, StringComparison.Ordinal))
                {
                    return preset;
                }
            }
        }

        return null;
    }

    public static BrazilianBankPreset? FindByText(string? text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return null;
        }

        var normalized = MerchantNormalizer.NormalizeDescription(text);
        if (string.IsNullOrEmpty(normalized))
        {
            return null;
        }

        foreach (var preset in All)
        {
            foreach (var alias in preset.NameAliases)
            {
                if (ContainsWholePhrase(normalized, alias))
                {
                    return preset;
                }
            }
        }

        return null;
    }

    public static bool IsGenericOrNumericOrg(string? orgName)
    {
        if (string.IsNullOrWhiteSpace(orgName))
        {
            return true;
        }

        var trimmed = orgName.Trim();
        if (trimmed.All(ch => char.IsDigit(ch) || ch is '-' or '.' or ' '))
        {
            return true;
        }

        var normalized = MerchantNormalizer.NormalizeDescription(trimmed);
        return normalized is "banco" or "bank" or "ofx" or "n a" or "na" or "null" or "unknown";
    }

    private static bool ContainsWholePhrase(string text, string phrase)
    {
        var searchStart = 0;
        while (searchStart <= text.Length - phrase.Length)
        {
            var idx = text.IndexOf(phrase, searchStart, StringComparison.Ordinal);
            if (idx < 0)
            {
                return false;
            }

            var startOk = idx == 0 || !char.IsLetterOrDigit(text[idx - 1]);
            var endIdx = idx + phrase.Length;
            var endOk = endIdx == text.Length || !char.IsLetterOrDigit(text[endIdx]);
            if (startOk && endOk)
            {
                return true;
            }

            searchStart = idx + 1;
        }

        return false;
    }
}

internal static class StatementIdHelper
{
    private static readonly string[] OperationalMerchantPrefixes =
    [
        "transferencia enviada pelo pix ",
        "transferencia recebida pelo pix ",
        "transferencia pix enviada ",
        "transferencia pix recebida ",
        "transferencia enviada ",
        "transferencia recebida ",
        "transferencia pix ",
        "compra no debito ",
        "compra debito ",
        "compra no credito ",
        "compra credito ",
        "compra com cartao ",
        "compra cartao ",
        "compra ",
        "pagamento efetuado ",
        "pagamento de boleto ",
        "pagamento ",
        "pix enviado ",
        "pix recebido ",
        "pix transf ",
        "pix ",
        "ted enviada ",
        "ted recebida ",
        "ted ",
        "doc enviado ",
        "doc recebido ",
        "doc ",
        "debito automatico ",
        "debito ",
        "credito ",
        "estorno ",
        "pgto ",
        "pag ",
        "rshop ",
        "sispag ",
        "mov ",
        "cp "
    ];

    public static string NormalizeMerchantForDeduplication(string description)
    {
        var normalized = MerchantNormalizer.NormalizeDescription(description);
        if (string.IsNullOrEmpty(normalized))
        {
            return string.Empty;
        }

        var current = normalized;
        var changed = true;
        while (changed)
        {
            changed = false;
            foreach (var prefix in OperationalMerchantPrefixes)
            {
                if (current.StartsWith(prefix, StringComparison.Ordinal))
                {
                    var remainder = current[prefix.Length..].Trim();
                    if (remainder.Length >= 2)
                    {
                        current = remainder;
                        changed = true;
                        break;
                    }
                }
            }
        }

        return current.Length > 0 ? current : normalized;
    }

    public static string ComputeDeduplicationKey(
        DateOnly occurredOn,
        long amountCents,
        string description,
        int occurrenceIndex = 0)
    {
        var normalizedMerchant = NormalizeMerchantForDeduplication(description);
        var canonical = string.Join(
            '|',
            occurredOn.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            amountCents.ToString(CultureInfo.InvariantCulture),
            normalizedMerchant,
            occurrenceIndex.ToString(CultureInfo.InvariantCulture));

        var hashBytes = SHA256.HashData(Encoding.UTF8.GetBytes(canonical));
        return Convert.ToHexStringLower(hashBytes);
    }

    public static string ComputeDeterministicHash(
        DateOnly occurredOn,
        long amountCents,
        string description,
        int occurrenceIndex)
    {
        var normalizedDescription = MerchantNormalizer.NormalizeDescription(description);
        var canonical = string.Join(
            '|',
            occurredOn.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
            amountCents.ToString(CultureInfo.InvariantCulture),
            normalizedDescription,
            occurrenceIndex.ToString(CultureInfo.InvariantCulture));

        var hashBytes = SHA256.HashData(Encoding.UTF8.GetBytes(canonical));
        return Convert.ToHexStringLower(hashBytes);
    }

    public static string Slugify(string? value, string fallback)
    {
        var normalized = string.IsNullOrWhiteSpace(value)
            ? string.Empty
            : MerchantNormalizer.NormalizeDescription(value);
        if (string.IsNullOrEmpty(normalized))
        {
            return fallback;
        }

        return normalized.Replace(' ', '-');
    }
}

internal static partial class OfxStatementParser
{
    private const int MaxTransactions = 10_000;

    public static (bool Ok, string? Error, ParsedStatement? Statement) Parse(
        string content,
        TimeZoneInfo instanceTimeZone)
    {
        if (string.IsNullOrWhiteSpace(content))
        {
            return (false, "Arquivo OFX vazio.", null);
        }

        var cleaned = content.TrimStart('\uFEFF');
        var ofxStart = cleaned.IndexOf("<OFX", StringComparison.OrdinalIgnoreCase);
        if (ofxStart < 0)
        {
            return (false, "Arquivo OFX inválido: tag <OFX> não encontrada.", null);
        }

        var body = StripXmlComments(cleaned[ofxStart..]);

        var curdef = GetLeafTag(body, "CURDEF");
        if (!string.IsNullOrWhiteSpace(curdef) &&
            !string.Equals(curdef, "BRL", StringComparison.OrdinalIgnoreCase))
        {
            return (false, $"Moeda não suportada no arquivo OFX ('{curdef}'): apenas BRL é aceito.", null);
        }

        var isCreditCard = body.Contains("<CREDITCARDMSGSRSV1", StringComparison.OrdinalIgnoreCase) ||
                           body.Contains("<CCSTMTTRNRS", StringComparison.OrdinalIgnoreCase) ||
                           body.Contains("<CCSTMTRS", StringComparison.OrdinalIgnoreCase) ||
                           body.Contains("<CCACCTFROM", StringComparison.OrdinalIgnoreCase);

        var accountBlock = GetBlock(body, "CCACCTFROM") ?? GetBlock(body, "BANKACCTFROM") ?? body;
        var bankId = GetLeafTag(accountBlock, "BANKID");
        var accountId = GetLeafTag(accountBlock, "ACCTID");
        var acctType = GetLeafTag(accountBlock, "ACCTTYPE");

        var fiBlock = GetBlock(body, "FI");
        var orgName = fiBlock is not null ? GetLeafTag(fiBlock, "ORG") : GetLeafTag(body, "ORG");

        var bankPreset = BrazilianBankPresets.FindByBankCode(bankId)
            ?? BrazilianBankPresets.FindByText(orgName);
        if (bankPreset is not null)
        {
            bankId ??= bankPreset.BankCode;
            if (BrazilianBankPresets.IsGenericOrNumericOrg(orgName) ||
                BrazilianBankPresets.FindByText(orgName) is not null)
            {
                orgName = bankPreset.InstitutionName;
            }
        }

        var detectedKind = ResolveAccountKind(isCreditCard, acctType);

        long? ledgerBalanceCents = null;
        var balanceBlock = GetBlock(body, "LEDGERBAL") ?? GetBlock(body, "AVAILBAL");
        var rawBalance = balanceBlock is not null ? GetLeafTag(balanceBlock, "BALAMT") : null;
        if (!string.IsNullOrWhiteSpace(rawBalance))
        {
            if (!TryParseOfxAmount(rawBalance, out var balCents, out var balError))
            {
                return (false, $"Saldo OFX inválido: {balError}", null);
            }

            ledgerBalanceCents = balCents;
        }

        var txBlocks = ExtractTransactionBlocks(body);
        if (txBlocks.Count == 0)
        {
            return (false, "Nenhuma transação encontrada no arquivo OFX.", null);
        }

        if (txBlocks.Count > MaxTransactions)
        {
            return (false, $"O arquivo OFX excede o limite máximo de {MaxTransactions} transações por importação.", null);
        }

        var transactions = new List<ParsedStatementTransaction>(txBlocks.Count);
        var seenFitIds = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var legacyFallbackOccurrences = new Dictionary<(DateOnly, long, string), int>();
        var dedupOccurrences = new Dictionary<(DateOnly, long, string), int>();

        for (var index = 0; index < txBlocks.Count; index++)
        {
            var block = txBlocks[index];
            var txNumber = index + 1;

            var trnType = GetLeafTag(block, "TRNTYPE");
            var dtPostedRaw = GetLeafTag(block, "DTPOSTED");
            var trnAmtRaw = GetLeafTag(block, "TRNAMT");
            var fitId = GetLeafTag(block, "FITID");
            var name = GetLeafTag(block, "NAME");
            var memo = GetLeafTag(block, "MEMO");

            if (string.IsNullOrWhiteSpace(dtPostedRaw))
            {
                return (false, $"Transação OFX #{txNumber} sem data (<DTPOSTED>).", null);
            }

            if (!TryParseOfxDate(dtPostedRaw, instanceTimeZone, out var occurredOn))
            {
                return (false, $"Data inválida na transação OFX #{txNumber}: '{dtPostedRaw}'.", null);
            }

            if (string.IsNullOrWhiteSpace(trnAmtRaw))
            {
                return (false, $"Transação OFX #{txNumber} sem valor (<TRNAMT>).", null);
            }

            if (!TryParseOfxAmount(trnAmtRaw, out var amountCents, out var amountError))
            {
                return (false, $"Valor inválido na transação OFX #{txNumber}: {amountError}", null);
            }

            var description = BuildDescription(name, memo, trnType);

            string externalId;
            if (!IsPlaceholderFitId(fitId))
            {
                var seenCount = seenFitIds.GetValueOrDefault(fitId!, 0);
                seenFitIds[fitId!] = seenCount + 1;
                externalId = seenCount == 0
                    ? $"ofx:{fitId}"
                    : $"ofx:{fitId}:dup:{seenCount + 1}";
            }
            else
            {
                var normDesc = MerchantNormalizer.NormalizeDescription(description);
                var legacyKey = (occurredOn, amountCents, normDesc);
                var legacyOccurrenceIndex = legacyFallbackOccurrences.GetValueOrDefault(legacyKey, 0);
                legacyFallbackOccurrences[legacyKey] = legacyOccurrenceIndex + 1;
                externalId = $"ofx:hash:{StatementIdHelper.ComputeDeterministicHash(occurredOn, amountCents, description, legacyOccurrenceIndex)}";
            }

            var normMerchant = StatementIdHelper.NormalizeMerchantForDeduplication(description);
            var dedupBucket = (occurredOn, amountCents, normMerchant);
            var dedupOccurrenceIndex = dedupOccurrences.GetValueOrDefault(dedupBucket, 0);
            dedupOccurrences[dedupBucket] = dedupOccurrenceIndex + 1;
            var deduplicationKey = StatementIdHelper.ComputeDeduplicationKey(occurredOn, amountCents, description, dedupOccurrenceIndex);

            var rawPayloadJson = JsonSerializer.Serialize(new
            {
                format = "ofx",
                trnType,
                dtPosted = dtPostedRaw,
                trnAmt = trnAmtRaw,
                fitId,
                name,
                memo,
                deduplicationKey
            });

            transactions.Add(new ParsedStatementTransaction(
                externalId,
                occurredOn,
                description,
                amountCents,
                rawPayloadJson,
                deduplicationKey));
        }

        var statement = new ParsedStatement(
            "ofx",
            bankId,
            accountId,
            detectedKind,
            orgName,
            ledgerBalanceCents,
            transactions);

        return (true, null, statement);
    }

    private static string ResolveAccountKind(bool isCreditCard, string? acctType)
    {
        if (isCreditCard)
        {
            return "credit_card";
        }

        return acctType?.Trim().ToUpperInvariant() switch
        {
            "SAVINGS" => "savings",
            "CREDITLINE" or "CREDITCARD" => "credit_card",
            _ => "checking"
        };
    }

    private static string StripXmlComments(string source)
    {
        var firstComment = source.IndexOf("<!--", StringComparison.Ordinal);
        if (firstComment < 0)
        {
            return source;
        }

        var sb = new StringBuilder(source.Length);
        var pos = 0;

        while (pos < source.Length)
        {
            var start = source.IndexOf("<!--", pos, StringComparison.Ordinal);
            if (start < 0)
            {
                sb.Append(source, pos, source.Length - pos);
                break;
            }

            var end = source.IndexOf("-->", start + 4, StringComparison.Ordinal);
            if (end < 0)
            {
                // Unclosed comment: preserve remainder and exit in O(N) without quadratic rescans.
                sb.Append(source, pos, source.Length - pos);
                break;
            }

            if (start > pos)
            {
                sb.Append(source, pos, start - pos);
            }

            pos = end + 3;
        }

        return sb.ToString();
    }

    private static List<string> ExtractTransactionBlocks(string body)
    {
        const string openTag = "<STMTTRN>";
        const string closeTag = "</STMTTRN>";

        if (body.Contains(closeTag, StringComparison.OrdinalIgnoreCase))
        {
            var closedBlocks = new List<string>();
            var pos = 0;

            while (pos < body.Length)
            {
                var openIndex = body.IndexOf(openTag, pos, StringComparison.OrdinalIgnoreCase);
                if (openIndex < 0)
                {
                    break;
                }

                var contentStart = openIndex + openTag.Length;
                var closeIndex = body.IndexOf(closeTag, contentStart, StringComparison.OrdinalIgnoreCase);
                if (closeIndex < 0)
                {
                    break;
                }

                closedBlocks.Add(body[contentStart..closeIndex]);
                pos = closeIndex + closeTag.Length;
            }

            if (closedBlocks.Count > 0)
            {
                return closedBlocks;
            }
        }

        // Fallback for SGML dialects that omit </STMTTRN> (linear O(N) scan).
        var tranList = GetBlock(body, "BANKTRANLIST") ?? body;
        var openPositions = new List<int>();
        var scanPos = 0;

        while (scanPos < tranList.Length)
        {
            var idx = tranList.IndexOf(openTag, scanPos, StringComparison.OrdinalIgnoreCase);
            if (idx < 0)
            {
                break;
            }

            openPositions.Add(idx);
            scanPos = idx + openTag.Length;
        }

        if (openPositions.Count == 0)
        {
            return [];
        }

        var blocks = new List<string>(openPositions.Count);
        for (var i = 0; i < openPositions.Count; i++)
        {
            var start = openPositions[i] + openTag.Length;
            var end = i + 1 < openPositions.Count ? openPositions[i + 1] : tranList.Length;
            blocks.Add(tranList[start..end]);
        }

        return blocks;
    }

    private static string? GetBlock(string source, string tagName)
    {
        var openTag = $"<{tagName}>";
        var closeTag = $"</{tagName}>";
        var start = source.IndexOf(openTag, StringComparison.OrdinalIgnoreCase);
        if (start < 0)
        {
            return null;
        }

        var contentStart = start + openTag.Length;
        var end = source.IndexOf(closeTag, contentStart, StringComparison.OrdinalIgnoreCase);
        return end < 0 ? source[contentStart..] : source[contentStart..end];
    }

    private static string? GetLeafTag(string block, string tagName)
    {
        var openTag = $"<{tagName}>";
        var start = block.IndexOf(openTag, StringComparison.OrdinalIgnoreCase);
        if (start < 0)
        {
            return null;
        }

        var contentStart = start + openTag.Length;
        var nextTag = block.IndexOf('<', contentStart);
        var rawValue = nextTag < 0 ? block[contentStart..] : block[contentStart..nextTag];

        var decoded = WebUtility.HtmlDecode(rawValue);
        var collapsed = CollapseWhitespaceRegex().Replace(decoded, " ").Trim();
        return collapsed.Length == 0 ? null : collapsed;
    }

    private static string BuildDescription(string? name, string? memo, string? trnType)
    {
        if (!string.IsNullOrWhiteSpace(name) && !string.IsNullOrWhiteSpace(memo))
        {
            if (memo.Contains(name, StringComparison.OrdinalIgnoreCase))
            {
                return memo;
            }

            if (name.Contains(memo, StringComparison.OrdinalIgnoreCase))
            {
                return name;
            }

            return $"{name} - {memo}";
        }

        if (!string.IsNullOrWhiteSpace(name))
        {
            return name;
        }

        if (!string.IsNullOrWhiteSpace(memo))
        {
            return memo;
        }

        return !string.IsNullOrWhiteSpace(trnType) ? trnType : "Lançamento OFX";
    }

    private static bool TryParseOfxDate(
        string raw,
        TimeZoneInfo instanceTimeZone,
        out DateOnly date)
    {
        date = default;
        var trimmed = raw.Trim();
        var match = OfxDateRegex().Match(trimmed);
        if (!match.Success)
        {
            return false;
        }

        if (!int.TryParse(match.Groups[1].Value, CultureInfo.InvariantCulture, out var year) ||
            !int.TryParse(match.Groups[2].Value, CultureInfo.InvariantCulture, out var month) ||
            !int.TryParse(match.Groups[3].Value, CultureInfo.InvariantCulture, out var day))
        {
            return false;
        }

        DateOnly baseDate;
        try
        {
            baseDate = new DateOnly(year, month, day);
        }
        catch (ArgumentOutOfRangeException)
        {
            return false;
        }

        if (!match.Groups[4].Success)
        {
            // Pure YYYYMMDD calendar date (ADR-015).
            date = baseDate;
            return true;
        }

        var hour = int.Parse(match.Groups[4].Value, CultureInfo.InvariantCulture);
        var minute = int.Parse(match.Groups[5].Value, CultureInfo.InvariantCulture);
        var second = int.Parse(match.Groups[6].Value, CultureInfo.InvariantCulture);
        if (hour > 23 || minute > 59 || second > 59)
        {
            return false;
        }

        if (!match.Groups[7].Success)
        {
            date = baseDate;
            return true;
        }

        if (!TryParseOfxOffset(match.Groups[7].Value, out var offset))
        {
            return false;
        }

        // UTC midnight preserves the calendar day without shifting backward (ADR-015).
        if (offset == TimeSpan.Zero && hour == 0 && minute == 0 && second == 0)
        {
            date = baseDate;
            return true;
        }

        try
        {
            var dto = new DateTimeOffset(year, month, day, hour, minute, second, offset);
            var local = TimeZoneInfo.ConvertTime(dto, instanceTimeZone);
            date = DateOnly.FromDateTime(local.Date);
            return true;
        }
        catch (ArgumentOutOfRangeException)
        {
            return false;
        }
    }

    private static bool TryParseOfxOffset(string rawOffset, out TimeSpan offset)
    {
        offset = TimeSpan.Zero;
        var trimmed = rawOffset.Trim();
        if (trimmed.Length == 0)
        {
            return false;
        }

        var sign = 1;
        if (trimmed[0] == '-')
        {
            sign = -1;
            trimmed = trimmed[1..];
        }
        else if (trimmed[0] == '+')
        {
            trimmed = trimmed[1..];
        }

        if (trimmed.Contains(':'))
        {
            var parts = trimmed.Split(':');
            if (parts.Length == 2 &&
                int.TryParse(parts[0], CultureInfo.InvariantCulture, out var h) &&
                int.TryParse(parts[1], CultureInfo.InvariantCulture, out var m) &&
                h >= 0 && h <= 14 && m >= 0 && m <= 59)
            {
                var candidate = new TimeSpan(sign * h, sign * m, 0);
                if (candidate.Duration() <= TimeSpan.FromHours(14))
                {
                    offset = candidate;
                    return true;
                }
            }

            return false;
        }

        if (decimal.TryParse(trimmed, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var hoursDec) &&
            hoursDec >= 0m && hoursDec <= 14m)
        {
            var totalMinutes = (int)Math.Round(hoursDec * 60m, MidpointRounding.AwayFromZero);
            var candidate = TimeSpan.FromMinutes(sign * totalMinutes);
            if (candidate.Duration() <= TimeSpan.FromHours(14))
            {
                offset = candidate;
                return true;
            }
        }

        return false;
    }

    private static bool IsPlaceholderFitId(string? fitId)
    {
        if (string.IsNullOrWhiteSpace(fitId))
        {
            return true;
        }

        var trimmed = fitId.Trim();
        if (trimmed.All(ch => ch == '0'))
        {
            return true;
        }

        return trimmed.ToUpperInvariant() is "N/A" or "NA" or "NULL" or "NONE" or "-" or "--" or "SEM FITID";
    }

    private static bool TryParseOfxAmount(string raw, out long cents, out string? error)
    {
        cents = 0;
        error = null;
        var trimmed = raw.Trim()
            .Replace("R$", string.Empty, StringComparison.OrdinalIgnoreCase)
            .Replace("\u00A0", string.Empty, StringComparison.Ordinal)
            .Replace(" ", string.Empty, StringComparison.Ordinal);
        if (trimmed.Length == 0)
        {
            error = "valor vazio.";
            return false;
        }

        var sign = string.Empty;
        if (trimmed[0] is '+' or '-')
        {
            sign = trimmed[0] == '-' ? "-" : string.Empty;
            trimmed = trimmed[1..];
        }

        if (trimmed.Length == 0)
        {
            error = $"formato numérico inválido ('{raw}').";
            return false;
        }

        var lastDot = trimmed.LastIndexOf('.');
        var lastComma = trimmed.LastIndexOf(',');
        string normalized;

        if (lastDot >= 0 && lastComma >= 0)
        {
            if (lastComma > lastDot)
            {
                if (!OfxBrazilianGroupedDecimalRegex().IsMatch(trimmed))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                normalized = trimmed.Replace(".", string.Empty, StringComparison.Ordinal).Replace(',', '.');
            }
            else
            {
                if (!OfxUsGroupedDecimalRegex().IsMatch(trimmed))
                {
                    error = $"formato numérico inválido ('{raw}').";
                    return false;
                }

                normalized = trimmed.Replace(",", string.Empty, StringComparison.Ordinal);
            }
        }
        else if (lastComma >= 0)
        {
            if (trimmed.Count(c => c == ',') != 1)
            {
                error = $"formato numérico inválido ('{raw}').";
                return false;
            }

            normalized = trimmed.Replace(',', '.');
        }
        else
        {
            normalized = trimmed;
        }

        if (!decimal.TryParse(
                sign + normalized,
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

    [GeneratedRegex(@"\s+", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex CollapseWhitespaceRegex();

    [GeneratedRegex(@"^(\d{4})(\d{2})(\d{2})(?:(\d{2})(\d{2})(\d{2})(?:\.\d+)?)?(?:\[([+-]?\d+(?:[:.]\d+)?)(?::[^\]]*)?\])?$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex OfxDateRegex();

    [GeneratedRegex(@"^\d{1,3}(?:\.\d{3})+,\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex OfxBrazilianGroupedDecimalRegex();

    [GeneratedRegex(@"^\d{1,3}(?:,\d{3})+\.\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex OfxUsGroupedDecimalRegex();
}
