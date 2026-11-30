using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace GranaPaCa.Modules.Assistant;

/// <summary>
/// Minimizes PII and pseudonymizes bank, account, merchant, person, and household names before any text leaves
/// the self-hosted instance to an external provider (ADR-023).
/// </summary>
internal sealed partial class PrivacyPseudonymizer
{
    private static readonly TimeSpan RegexTimeout = TimeSpan.FromSeconds(1);

    private static readonly HashSet<string> SubTokenStopWords = new(StringComparer.Ordinal)
    {
        "banco", "conta", "contas", "corrente", "poupanca", "cartao", "cartoes", "credito", "debito",
        "supermercado", "mercado", "padaria", "farmacia", "drogaria", "restaurante", "lanchonete",
        "hortifruti", "acougue", "posto", "aluguel", "energia", "agua", "internet", "assinatura",
        "assinaturas", "fatura", "saldo", "gasto", "gastos", "despesa", "despesas", "receita",
        "receitas", "salario", "pagamento", "pagamentos", "compra", "compras", "transferencia",
        "transferencias", "pix", "ted", "doc", "boleto", "parcela", "parcelado", "casa", "lar",
        "para", "pelo", "pela", "pelos", "pelas", "sobre", "entre", "como", "mais", "menos",
        "ltda", "eireli", "brasil", "nacional", "servicos", "servico", "comercio", "loja", "lojas",
        "online", "digital", "teste", "demo", "pessoa", "cliente", "titular", "usuario",
        "janeiro", "fevereiro", "marco", "abril", "maio", "junho", "julho", "agosto", "setembro",
        "outubro", "novembro", "dezembro", "periodo", "resumo", "total", "valor", "valores",
        "reais", "mes", "meses", "taxa", "tarifa", "juros", "multa", "desconto", "estorno",
        "reembolso", "saque", "deposito", "aplicacao", "resgate", "investimento"
    };

    private readonly Dictionary<string, string> _originalToToken = new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string, string> _tokenToOriginal = new(StringComparer.Ordinal);
    private readonly HashSet<string> _redactedEmails = new(StringComparer.OrdinalIgnoreCase);

    private int _bankCounter;
    private int _accountCounter;
    private int _merchantCounter;
    private int _personCounter;
    private int _householdCounter;
    private int _termCounter;

    private Regex? _cachedEntityRegex;
    private int _cachedEntityCount = -1;

    public int RegisteredEntitiesCount => _tokenToOriginal.Count;

    public string RegisterBank(string? bankName) =>
        RegisterEntity(bankName, "BANCO", ref _bankCounter, registerSubTokens: true);

    public string RegisterAccount(string? accountName) =>
        RegisterEntity(accountName, "CONTA", ref _accountCounter, registerSubTokens: true);

    public string RegisterMerchant(string? merchantName) =>
        RegisterEntity(merchantName, "ESTAB", ref _merchantCounter, registerSubTokens: true);

    public string RegisterPerson(string? personName) =>
        RegisterEntity(personName, "PESSOA", ref _personCounter, registerSubTokens: true);

    public string RegisterHousehold(string? householdName) =>
        RegisterEntity(householdName, "CASA", ref _householdCounter, registerSubTokens: true);

    public void RegisterEmail(string? email)
    {
        if (string.IsNullOrWhiteSpace(email))
        {
            return;
        }

        _redactedEmails.Add(email.Trim());
    }

    public string SanitizeAndPseudonymize(string? input)
    {
        if (string.IsNullOrEmpty(input))
        {
            return string.Empty;
        }

        var result = input;

        // 1. Redact registered and pattern-matched e-mails first so partial tokens inside e-mails are never mangled.
        foreach (var registeredEmail in _redactedEmails.OrderByDescending(e => e.Length))
        {
            result = Regex.Replace(
                result,
                Regex.Escape(registeredEmail),
                "[EMAIL_OCULTO]",
                RegexOptions.IgnoreCase | RegexOptions.CultureInvariant,
                RegexTimeout);
        }

        result = EmailRegex().Replace(result, "[EMAIL_OCULTO]");

        // 2. Single-pass entity replacement ordered longest-first with word boundaries and placeholder protection.
        var entityRegex = GetOrBuildEntityRegex();
        if (entityRegex is not null)
        {
            result = entityRegex.Replace(result, match =>
            {
                if (match.Groups["placeholder"].Success)
                {
                    return match.Value;
                }

                return _originalToToken.TryGetValue(match.Value, out var token)
                    ? token
                    : match.Value;
            });
        }

        // 3. Redact irreversible PII patterns (order matters: UUID/CNPJ/card before shorter numeric tokens).
        result = PixUuidRegex().Replace(result, "[CHAVE_PIX_OCULTA]");
        result = FormattedCnpjRegex().Replace(result, "[CNPJ_OCULTO]");
        result = FormattedCpfRegex().Replace(result, "[CPF_OCULTO]");
        result = CardNumberRegex().Replace(result, "[CARTAO_OCULTO]");
        result = MaskedCardRegex().Replace(result, "[CARTAO_OCULTO]");
        result = LabeledAccountOrCardRegex().Replace(result, "$1 [CONTA_OCULTA]");
        result = PhoneRegex().Replace(result, "[TELEFONE_OCULTO]");
        result = RawCnpjRegex().Replace(result, "[CNPJ_OCULTO]");
        result = RawCpfRegex().Replace(result, "[CPF_OCULTO]");
        result = AccountWithCheckDigitRegex().Replace(result, "[CONTA_OCULTA]");

        return result;
    }

    public string Restore(string? input)
    {
        if (string.IsNullOrEmpty(input) || _tokenToOriginal.Count == 0)
        {
            return input ?? string.Empty;
        }

        var result = input;
        foreach (var pair in _tokenToOriginal)
        {
            result = result.Replace(pair.Key, pair.Value, StringComparison.Ordinal);
        }

        return result;
    }

    private string RegisterEntity(string? rawName, string prefix, ref int counter, bool registerSubTokens)
    {
        if (string.IsNullOrWhiteSpace(rawName))
        {
            return string.Empty;
        }

        var trimmed = rawName.Trim();
        if (_originalToToken.TryGetValue(trimmed, out var existingToken))
        {
            if (registerSubTokens)
            {
                RegisterDerivedSubTokens(trimmed);
            }

            return existingToken;
        }

        counter++;
        var token = $"[{prefix}_{counter}]";
        RegisterVariant(trimmed, token, isPrimary: true);

        var folded = FoldDiacritics(trimmed);
        if (!string.Equals(folded, trimmed, StringComparison.OrdinalIgnoreCase))
        {
            RegisterVariant(folded, token, isPrimary: false);
        }

        if (registerSubTokens)
        {
            RegisterDerivedSubTokens(trimmed);
        }

        return token;
    }

    private void RegisterDerivedSubTokens(string fullText)
    {
        var rawWords = WordTokenRegex().Matches(fullText)
            .Select(m => m.Value)
            .ToArray();

        if (rawWords.Length < 2)
        {
            return;
        }

        // Register adjacent 2-word sub-phrases (e.g., "Joao Carlos" from "PIX JOAO CARLOS SILVA").
        for (var i = 0; i < rawWords.Length - 1; i++)
        {
            var firstQualifies = IsSignificantSubToken(rawWords[i]);
            var secondQualifies = IsSignificantSubToken(rawWords[i + 1]);
            if (!firstQualifies && !secondQualifies)
            {
                continue;
            }

            // Require at least both tokens to be >= 3 chars and not both stopwords, with meaningful phrase length.
            if (rawWords[i].Length < 3 || rawWords[i + 1].Length < 3)
            {
                continue;
            }

            var phrase = $"{rawWords[i]} {rawWords[i + 1]}";
            if (string.Equals(phrase, fullText, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            RegisterSubTokenTerm(phrase);
        }

        // Register individual significant sub-tokens (>= 4 chars, not stopwords, not purely digits).
        foreach (var word in rawWords)
        {
            if (!IsSignificantSubToken(word))
            {
                continue;
            }

            RegisterSubTokenTerm(word);
        }
    }

    private void RegisterSubTokenTerm(string term)
    {
        if (_originalToToken.ContainsKey(term))
        {
            return;
        }

        var folded = FoldDiacritics(term);
        if (_originalToToken.ContainsKey(folded))
        {
            _originalToToken[term] = _originalToToken[folded];
            InvalidateEntityRegex();
            return;
        }

        _termCounter++;
        var token = $"[TERMO_{_termCounter}]";
        RegisterVariant(term, token, isPrimary: true);

        if (!string.Equals(folded, term, StringComparison.OrdinalIgnoreCase))
        {
            RegisterVariant(folded, token, isPrimary: false);
        }
    }

    private void RegisterVariant(string key, string token, bool isPrimary)
    {
        if (key.Length < 2)
        {
            return;
        }

        if (_originalToToken.TryAdd(key, token))
        {
            InvalidateEntityRegex();
        }

        if (isPrimary)
        {
            _tokenToOriginal[token] = key;
        }
    }

    private void InvalidateEntityRegex()
    {
        _cachedEntityRegex = null;
        _cachedEntityCount = -1;
    }

    private Regex? GetOrBuildEntityRegex()
    {
        if (_originalToToken.Count == 0)
        {
            return null;
        }

        if (_cachedEntityRegex is not null && _cachedEntityCount == _originalToToken.Count)
        {
            return _cachedEntityRegex;
        }

        var terms = _originalToToken.Keys
            .Where(k => k.Length >= 2)
            .OrderByDescending(k => k.Length)
            .ThenBy(k => k, StringComparer.OrdinalIgnoreCase)
            .Select(Regex.Escape)
            .ToArray();

        if (terms.Length == 0)
        {
            return null;
        }

        var pattern = $@"(?<placeholder>\[[A-Z0-9_]+\])|(?<![\p{{L}}\p{{N}}_])(?:{string.Join('|', terms)})(?![\p{{L}}\p{{N}}_])";
        _cachedEntityRegex = new Regex(
            pattern,
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant,
            RegexTimeout);
        _cachedEntityCount = _originalToToken.Count;
        return _cachedEntityRegex;
    }

    private static bool IsSignificantSubToken(string word)
    {
        if (word.Length < 4 || word.All(char.IsDigit))
        {
            return false;
        }

        var folded = FoldDiacritics(word).ToLowerInvariant();
        return !SubTokenStopWords.Contains(folded);
    }

    private static string FoldDiacritics(string text)
    {
        var formD = text.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(formD.Length);
        foreach (var ch in formD)
        {
            if (CharUnicodeInfo.GetUnicodeCategory(ch) != UnicodeCategory.NonSpacingMark)
            {
                sb.Append(ch);
            }
        }

        return sb.ToString();
    }

    [GeneratedRegex(@"[\p{L}\p{N}]+", RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex WordTokenRegex();

    [GeneratedRegex(@"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}", RegexOptions.IgnoreCase, matchTimeoutMilliseconds: 1000)]
    private static partial Regex EmailRegex();

    [GeneratedRegex(@"(?:\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b|(?<![0-9a-fA-F])[0-9a-fA-F]{32}(?![0-9a-fA-F]))", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex PixUuidRegex();

    [GeneratedRegex(@"\b\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2}\b", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex FormattedCnpjRegex();

    [GeneratedRegex(@"\b\d{3}\.\d{3}\.\d{3}-\d{2}\b", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex FormattedCpfRegex();

    [GeneratedRegex(@"(?<!\d)\d{4}[\s\-]?\d{4}[\s\-]?\d{4}[\s\-]?\d{3,4}(?!\d)", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex CardNumberRegex();

    [GeneratedRegex(@"(?:\*{2,4}|[xX]{2,4})[\s\-]?(?:\*{2,4}|[xX]{2,4})?[\s\-]?\d{4}\b", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex MaskedCardRegex();

    [GeneratedRegex(@"\b(conta(?:\s+(?:corrente|poupan[çc]a|banc[aá]ria))?|ag[eê]ncia|ag\.?|cart[aã]o(?:\s+final)?|final|c/c)\s*[:#\-]?\s*\d[\d.\-/\s]{2,18}[\dXx]\b", RegexOptions.IgnoreCase, matchTimeoutMilliseconds: 1000)]
    private static partial Regex LabeledAccountOrCardRegex();

    [GeneratedRegex(@"(?<!\d)(?:\+?55\s*(?:\(\d{2}\)|\d{2})\s*(?:9\d{4}|\d{4})[\-\s]?\d{4}|\(\d{2}\)\s*(?:9\d{4}|\d{4})[\-\s]?\d{4}|\d{2}\s*(?:9\d{4}|\d{4})[\-\s]\d{4}|[1-9]\d[2-9]\d{7})(?!\d)", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex PhoneRegex();

    [GeneratedRegex(@"(?<!\d)\d{14}(?!\d)", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex RawCnpjRegex();

    [GeneratedRegex(@"(?<!\d)\d{11}(?!\d)", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex RawCpfRegex();

    [GeneratedRegex(@"(?<!\d)\d{5,10}-[\dXx](?!\d)", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex AccountWithCheckDigitRegex();
}
