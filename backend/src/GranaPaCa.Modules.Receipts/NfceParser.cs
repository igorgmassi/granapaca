using System.Globalization;
using System.Numerics;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace GranaPaCa.Modules.Receipts;

internal sealed record NfceParseResult(
    string? AccessKey,
    string? State,
    string? IssuerName,
    string? IssuerCnpj,
    DateOnly? IssuedOn,
    long? TotalCents,
    string? QrPortalHost,
    string? Notice,
    IReadOnlyList<ParsedNfceItemDto> Items,
    IReadOnlyList<SuggestedCategorySplitDto>? SuggestedSplits = null);

/// <summary>
/// Parses Brazilian NFC-e 4.00 XML (multi-UF, including ES, SP, RJ, MG, PR, RS, BA, SC and DF)
/// and NFC-e QR Code URLs (ADR-022), converting all monetary values through decimal into integer cents (ADR-013).
/// </summary>
internal static partial class NfceParser
{
    internal const int MaxDetItems = 1000;
    private const int MaxXmlDepth = 64;

    private static readonly IReadOnlyDictionary<string, string> IbgeUfCodes =
        new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["11"] = "RO", ["12"] = "AC", ["13"] = "AM", ["14"] = "RR", ["15"] = "PA",
            ["16"] = "AP", ["17"] = "TO", ["21"] = "MA", ["22"] = "PI", ["23"] = "CE",
            ["24"] = "RN", ["25"] = "PB", ["26"] = "PE", ["27"] = "AL", ["28"] = "SE",
            ["29"] = "BA", ["31"] = "MG", ["32"] = "ES", ["33"] = "RJ", ["35"] = "SP",
            ["41"] = "PR", ["42"] = "SC", ["43"] = "RS", ["50"] = "MS", ["51"] = "MT",
            ["52"] = "GO", ["53"] = "DF"
        };

    private static readonly HashSet<string> ValidUfAbbreviations =
        new(IbgeUfCodes.Values, StringComparer.OrdinalIgnoreCase);

    internal static readonly IReadOnlyDictionary<string, string[]> SefazPortalsByState =
        new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase)
        {
            ["ES"] = ["app.sefaz.es.gov.br"],
            ["SP"] = ["www.nfce.fazenda.sp.gov.br", "nfce.fazenda.sp.gov.br"],
            ["RJ"] = ["www4.fazenda.rj.gov.br", "consultadfe.fazenda.rj.gov.br"],
            ["MG"] = ["portalsped.fazenda.mg.gov.br", "nfce.fazenda.mg.gov.br"],
            ["PR"] = ["www.fazenda.pr.gov.br", "sped.fazenda.pr.gov.br"],
            ["RS"] = ["www.sefaz.rs.gov.br", "dfe-portal.svrs.rs.gov.br"],
            ["BA"] = ["nfe.sefaz.ba.gov.br", "sefaz.ba.gov.br"],
            ["SC"] = ["sat.sef.sc.gov.br", "www.sef.sc.gov.br"],
            ["DF"] = ["dec.fazenda.df.gov.br", "www.fazenda.df.gov.br"]
        };

    private static readonly IReadOnlyDictionary<string, string> StateBySefazHost =
        BuildStateBySefazHost();

    private static readonly (string Category, string[] Keywords)[] ItemCategoryRules =
    [
        ("health", [
            "remedio", "medicamento", "dipirona", "paracetamol", "ibuprofeno", "vitamina",
            "curativo", "band aid", "farmacia", "drogaria", "protetor solar", "alcool gel",
            "termometro", "suplemento", "whey", "creatina", "colirio", "pomada", "xarope",
            "comprimido", "capsula", "antigripal", "analgesico", "creme dental", "escova dental",
            "fio dental", "enxaguante bucal", "antisseptico", "antibiotico", "antialergico",
            "anti inflamatorio", "gaze", "seringa", "absorvente", "fralda"
        ]),
        ("transport", [
            "gasolina", "etanol", "diesel", "gnv", "combustivel", "oleo motor", "pneu",
            "estacionamento", "pedagio", "lavagem", "auto peca", "aditivo", "fluido freio",
            "lubrificante", "palheta", "bateria automotiva"
        ]),
        ("housing", [
            "detergente", "sabao", "amaciante", "desinfetante", "agua sanitaria", "esponja",
            "vassoura", "rodo", "saco de lixo", "papel higienico", "papel toalha", "lampada",
            "pilha", "tomada", "parafuso", "limpeza", "limpa vidro", "inseticida", "aromatizador",
            "panela", "toalha", "lencol", "travesseiro", "vela", "fosforo", "botijao", "gas",
            "alvejante", "lustra moveis", "multiuso", "cloro", "guardanapo", "pano de chao",
            "alcool 70", "alcool liquido"
        ]),
        ("education", [
            "livro", "caderno", "caneta", "lapis", "borracha", "mochila", "estojo",
            "papel a4", "sulfite", "apostila", "papelaria", "escolar", "marca texto",
            "grampeador", "corretivo", "regua", "dicionario"
        ]),
        ("leisure", [
            "ingresso", "cinema", "teatro", "brinquedo", "baralho", "bicicleta", "camping",
            "jogo", "pipoca", "parque", "show"
        ]),
        ("shopping", [
            "camiseta", "calca", "tenis", "sapato", "meia", "vestido", "jaqueta", "bolsa",
            "cinto", "oculos", "relogio", "perfume", "hidratante", "shampoo", "condicionador",
            "sabonete", "desodorante", "maquiagem", "fone", "carregador", "mouse", "teclado",
            "roupa", "calcado", "armarinho", "creme cabelo", "barbear", "esmalte"
        ]),
        ("services", [
            "frete", "entrega", "taxa", "servico", "instalacao", "manutencao", "conserto",
            "lavanderia", "recarga", "copia", "impressao"
        ]),
        ("food", [
            "arroz", "feijao", "leite", "pao", "cafe", "acucar", "carne", "frango", "peixe",
            "queijo", "presunto", "ovo", "ovos", "tomate", "banana", "maca", "laranja",
            "hortifruti", "biscoito", "bolacha", "refrigerante", "suco", "agua mineral",
            "cerveja", "vinho", "pizza", "lanche", "hamburguer", "salgado", "macarrao",
            "oleo", "azeite", "manteiga", "margarina", "iogurte", "chocolate", "sorvete",
            "padaria", "acougue", "fruta", "verdura", "legume", "farinha", "molho", "tempero",
            "cereal", "aveia", "granola", "bolo", "doce", "salada", "marmita", "refeicao",
            "batata", "cebola", "alho", "alface", "cenoura", "pepino", "melancia", "uva",
            "file", "patinho", "alcatra", "peito", "salsicha", "linguica", "bacon", "atum",
            "sardinha", "extrato", "achocolatado", "cha", "torrada", "requeijao", "creme de leite",
            "leite condensado", "milho", "ervilha", "azeitona", "vinagre", "sal", "polpa",
            "amendoim", "castanha", "mel", "geleia", "massa", "lasanha", "nuggets", "bife"
        ])
    ];

    private static readonly (string Prefix, string Category)[] NcmPrefixRules =
    [
        ("271119", "housing"),
        ("271121", "transport"),
        ("340111", "shopping"),
        ("340119", "housing"),
        ("392321", "housing"),
        ("392329", "housing"),
        ("401692", "education"),
        ("2501", "food"),
        ("2710", "transport"),
        ("3303", "shopping"),
        ("3304", "shopping"),
        ("3305", "shopping"),
        ("3306", "health"),
        ("3307", "shopping"),
        ("3402", "housing"),
        ("3808", "housing"),
        ("4011", "transport"),
        ("4012", "transport"),
        ("4013", "transport"),
        ("4202", "shopping"),
        ("4802", "education"),
        ("4818", "housing"),
        ("4820", "education"),
        ("6302", "housing"),
        ("7323", "housing"),
        ("7615", "housing"),
        ("8471", "shopping"),
        ("8506", "housing"),
        ("8517", "shopping"),
        ("8518", "shopping"),
        ("8539", "housing"),
        ("8708", "transport"),
        ("8712", "leisure"),
        ("9004", "shopping"),
        ("9018", "health"),
        ("9021", "health"),
        ("9025", "health"),
        ("9101", "shopping"),
        ("9102", "shopping"),
        ("9603", "housing"),
        ("9608", "education"),
        ("9609", "education")
    ];

    public static (bool Ok, string? Error, NfceParseResult? Result) Parse(string? xml, string? qrUrl)
    {
        var hasXml = !string.IsNullOrWhiteSpace(xml);
        var hasQr = !string.IsNullOrWhiteSpace(qrUrl);

        if (!hasXml && !hasQr)
        {
            return (false, "Informe o XML da NFC-e ou a URL do QR Code.", null);
        }

        NfceParseResult? xmlResult = null;
        if (hasXml)
        {
            var (ok, error, parsed) = ParseXml(xml!);
            if (!ok)
            {
                return (false, error, null);
            }

            xmlResult = parsed;
        }

        NfceParseResult? qrResult = null;
        if (hasQr)
        {
            var (ok, error, parsed) = ParseQrUrl(qrUrl!);
            if (!ok)
            {
                if (xmlResult is null)
                {
                    return (false, error, null);
                }
            }
            else
            {
                qrResult = parsed;
            }
        }

        if (xmlResult is not null)
        {
            var accessKey = xmlResult.AccessKey ?? qrResult?.AccessKey;
            var state = xmlResult.State ?? qrResult?.State ?? ResolveStateFromKey(accessKey);
            var issuerCnpj = xmlResult.IssuerCnpj ?? qrResult?.IssuerCnpj ?? ExtractCnpjFromKey(accessKey);
            var qrHost = xmlResult.QrPortalHost ?? qrResult?.QrPortalHost;

            return (true, null, xmlResult with
            {
                AccessKey = accessKey,
                State = state,
                IssuerCnpj = issuerCnpj,
                QrPortalHost = qrHost
            });
        }

        return (true, null, qrResult);
    }

    public static (bool Ok, string? Error, NfceParseResult? Result) ParseXml(string xml)
    {
        XDocument doc;
        try
        {
            var settings = new XmlReaderSettings
            {
                DtdProcessing = DtdProcessing.Prohibit,
                XmlResolver = null,
                MaxCharactersInDocument = 10_000_000,
                IgnoreComments = true,
                IgnoreProcessingInstructions = true
            };

            var trimmedXml = xml.Trim();
            using (var depthStringReader = new StringReader(trimmedXml))
            using (var depthXmlReader = XmlReader.Create(depthStringReader, settings))
            {
                while (depthXmlReader.Read())
                {
                    if (depthXmlReader.Depth > MaxXmlDepth)
                    {
                        return (false, "XML da NFC-e excede a profundidade máxima permitida.", null);
                    }
                }
            }

            using var stringReader = new StringReader(trimmedXml);
            using var xmlReader = XmlReader.Create(stringReader, settings);
            doc = XDocument.Load(xmlReader);
        }
        catch (Exception ex) when (ex is XmlException or InvalidOperationException)
        {
            return (false, "XML da NFC-e inválido ou malformado.", null);
        }

        var infNFe = doc.Descendants().FirstOrDefault(e => e.Name.LocalName == "infNFe");
        if (infNFe is null)
        {
            return (false, "Elemento <infNFe> não encontrado no XML da NFC-e.", null);
        }

        var chNFe = doc.Descendants()
            .FirstOrDefault(e => e.Name.LocalName == "chNFe")?.Value;

        var idAttr = infNFe.Attribute("Id")?.Value;
        var accessKey = Extract44DigitKey(chNFe) ?? Extract44DigitKey(idAttr);

        var ide = Child(infNFe, "ide");
        var emit = Child(infNFe, "emit");
        var enderEmit = Child(emit, "enderEmit");
        var issuerName = ChildValue(emit, "xNome") ?? ChildValue(emit, "xFant");
        var issuerCnpj = CleanDigits(ChildValue(emit, "CNPJ"))
            ?? CleanDigits(ChildValue(emit, "CPF"))
            ?? ExtractCnpjFromKey(accessKey);

        var rawDate = ChildValue(ide, "dhEmi") ?? ChildValue(ide, "dEmi");
        var issuedOn = TryParseNfceDate(rawDate);

        var icmsTot = Child(Child(infNFe, "total"), "ICMSTot");
        long? totalCents = null;
        if (TryParseDecimalCents(ChildValue(icmsTot, "vNF"), out var vNfCents, out var vNfOverflow))
        {
            if (vNfCents < 0)
            {
                return (false, "Valor total negativo não é permitido na NFC-e.", null);
            }

            totalCents = vNfCents;
        }
        else if (vNfOverflow)
        {
            return (false, "Valor total da NFC-e excede o limite suportado.", null);
        }
        else if (TryParseDecimalCents(ChildValue(icmsTot, "vProd"), out var vProdCents, out var vProdOverflow))
        {
            if (vProdCents < 0)
            {
                return (false, "Valor dos produtos negativo não é permitido na NFC-e.", null);
            }

            if (TryParseDecimalCents(ChildValue(icmsTot, "vDesc"), out var desc, out var vDescOverflow))
            {
                if (desc < 0)
                {
                    return (false, "Valor de desconto negativo não é permitido na NFC-e.", null);
                }

                totalCents = Math.Max(0L, vProdCents - desc);
            }
            else if (vDescOverflow)
            {
                return (false, "Valor de desconto da NFC-e excede o limite suportado.", null);
            }
            else
            {
                totalCents = Math.Max(0L, vProdCents);
            }
        }
        else if (vProdOverflow)
        {
            return (false, "Valor dos produtos da NFC-e excede o limite suportado.", null);
        }

        var qrCodeText = doc.Descendants()
            .FirstOrDefault(e => e.Name.LocalName == "qrCode")?.Value;
        string? qrPortalHost = null;
        if (!string.IsNullOrWhiteSpace(qrCodeText) &&
            Uri.TryCreate(qrCodeText.Trim(), UriKind.Absolute, out var qrUri))
        {
            qrPortalHost = qrUri.Host;
        }

        var state = ResolveStateFromKey(accessKey)
            ?? ResolveStateFromIbgeCode(ChildValue(ide, "cUF"))
            ?? ResolveStateFromAbbreviation(ChildValue(enderEmit, "UF"))
            ?? ResolveStateFromPortalHost(qrPortalHost);

        var items = new List<ParsedNfceItemDto>();
        var detElements = infNFe.Elements().Where(e => e.Name.LocalName == "det").ToList();
        if (detElements.Count > MaxDetItems)
        {
            return (false, $"A NFC-e excede o limite máximo de {MaxDetItems} itens.", null);
        }

        var usedIndices = new HashSet<int>();
        var fallbackIndex = 1;

        foreach (var det in detElements)
        {
            var prod = Child(det, "prod");
            if (prod is null)
            {
                continue;
            }

            var description = ChildValue(prod, "xProd")?.Trim();
            if (string.IsNullOrWhiteSpace(description))
            {
                continue;
            }

            int itemIndex;
            var rawNItem = det.Attribute("nItem")?.Value;
            if (!string.IsNullOrWhiteSpace(rawNItem))
            {
                if (!int.TryParse(rawNItem.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsedIdx) ||
                    parsedIdx <= 0)
                {
                    return (false, "Atributo nItem inválido na NFC-e.", null);
                }

                if (!usedIndices.Add(parsedIdx))
                {
                    return (false, $"Item duplicado (nItem={parsedIdx}) na NFC-e.", null);
                }

                itemIndex = parsedIdx;
            }
            else
            {
                while (!usedIndices.Add(fallbackIndex))
                {
                    fallbackIndex++;
                }

                itemIndex = fallbackIndex;
            }

            fallbackIndex = Math.Max(fallbackIndex + 1, itemIndex + 1);

            var hasQuantity = TryParseNfceDecimal(ChildValue(prod, "qCom"), out var qCom);
            if (hasQuantity && qCom < 0m)
            {
                return (false, $"Quantidade negativa não é permitida no item #{itemIndex} da NFC-e.", null);
            }

            var quantity = hasQuantity && qCom > 0m
                ? Math.Round(qCom, 3, MidpointRounding.AwayFromZero)
                : 1m;

            var hasUnitPrice = TryParseDecimalCents(ChildValue(prod, "vUnCom"), out var unitPriceCents, out var unitOverflow);
            var hasItemTotal = TryParseDecimalCents(ChildValue(prod, "vProd"), out var itemTotalCents, out var totalOverflow);
            var hasDiscount = TryParseDecimalCents(ChildValue(prod, "vDesc"), out var itemDiscountCents, out var discountOverflow);
            if (unitOverflow || totalOverflow || discountOverflow)
            {
                return (false, $"Valor numérico do item #{itemIndex} da NFC-e excede o limite suportado.", null);
            }

            if ((hasUnitPrice && unitPriceCents < 0) ||
                (hasItemTotal && itemTotalCents < 0) ||
                (hasDiscount && itemDiscountCents < 0))
            {
                return (false, $"Valores monetários negativos não são permitidos no item #{itemIndex} da NFC-e.", null);
            }

            if (!hasDiscount)
            {
                itemDiscountCents = 0L;
            }

            try
            {
                if (!hasItemTotal && hasUnitPrice)
                {
                    itemTotalCents = decimal.ToInt64(Math.Round(quantity * unitPriceCents, 0, MidpointRounding.AwayFromZero));
                }

                if (itemDiscountCents > 0 && itemDiscountCents <= itemTotalCents)
                {
                    itemTotalCents -= itemDiscountCents;
                }

                if (!hasUnitPrice && itemTotalCents > 0 && quantity > 0m)
                {
                    unitPriceCents = decimal.ToInt64(Math.Round(itemTotalCents / quantity, 0, MidpointRounding.AwayFromZero));
                }
            }
            catch (OverflowException)
            {
                return (false, $"Valor numérico do item #{itemIndex} da NFC-e excede o limite suportado.", null);
            }

            var ncm = NormalizeNcm(ChildValue(prod, "NCM"));
            var suggestedCategory = SuggestItemCategory(description, issuerName, ncm);
            items.Add(new ParsedNfceItemDto(
                itemIndex,
                description,
                quantity,
                unitPriceCents,
                itemTotalCents,
                suggestedCategory,
                ncm));
        }

        if (items.Count > 0)
        {
            try
            {
                long runningSum = 0;
                foreach (var item in items)
                {
                    runningSum = checked(runningSum + item.TotalCents);
                }

                totalCents ??= runningSum;
            }
            catch (OverflowException)
            {
                return (false, "Soma dos itens da NFC-e excede o limite suportado.", null);
            }
        }

        IReadOnlyList<SuggestedCategorySplitDto> suggestedSplits;
        try
        {
            suggestedSplits = BuildSuggestedCategorySplits(items, totalCents);
        }
        catch (OverflowException)
        {
            return (false, "Soma dos itens da NFC-e excede o limite suportado.", null);
        }

        return (true, null, new NfceParseResult(
            accessKey,
            state,
            issuerName,
            issuerCnpj,
            issuedOn,
            totalCents,
            qrPortalHost,
            null,
            items,
            suggestedSplits));
    }

    public static (bool Ok, string? Error, NfceParseResult? Result) ParseQrUrl(string qrUrl)
    {
        var trimmed = qrUrl.Trim();
        string? accessKey = null;
        string? qrPortalHost = null;
        long? totalCents = null;
        DateOnly? issuedOn = null;

        if (Uri.TryCreate(trimmed, UriKind.Absolute, out var uri) &&
            (uri.Scheme == Uri.UriSchemeHttp || uri.Scheme == Uri.UriSchemeHttps))
        {
            qrPortalHost = uri.Host;
            var queryParams = ParseQueryParameters(uri.Query);

            if (queryParams.TryGetValue("p", out var pValue) && !string.IsNullOrWhiteSpace(pValue))
            {
                var segments = pValue.Split('|');
                if (segments.Length > 0)
                {
                    accessKey = Extract44DigitKey(segments[0]);
                }

                var qrVersion = segments.Length >= 2 ? segments[1].Trim() : null;
                var isOfflineQr = segments.Length >= 7 &&
                    (qrVersion is "2" or "3" || IsContingencyAccessKey(accessKey));

                if (isOfflineQr)
                {
                    if (TryParseDecimalCents(segments[4], out var offlineTotal, out var offlineOverflow))
                    {
                        if (offlineTotal < 0)
                        {
                            return (false, "Valor total negativo não é permitido na NFC-e.", null);
                        }

                        totalCents = offlineTotal;
                    }
                    else if (offlineOverflow)
                    {
                        return (false, "Valor total da NFC-e excede o limite suportado.", null);
                    }

                    if (accessKey is not null &&
                        int.TryParse(segments[3], NumberStyles.Integer, CultureInfo.InvariantCulture, out var dayOfMonth) &&
                        dayOfMonth is >= 1 and <= 31)
                    {
                        issuedOn = TryBuildDateFromKeyAndDay(accessKey, dayOfMonth);
                    }
                }
            }

            if (accessKey is null && queryParams.TryGetValue("chNFe", out var chNFeParam))
            {
                accessKey = Extract44DigitKey(chNFeParam);
            }

            if (totalCents is null && queryParams.TryGetValue("vNF", out var vNfParam))
            {
                if (TryParseDecimalCents(vNfParam, out var vNfCents, out var vNfOverflow))
                {
                    if (vNfCents < 0)
                    {
                        return (false, "Valor total negativo não é permitido na NFC-e.", null);
                    }

                    totalCents = vNfCents;
                }
                else if (vNfOverflow)
                {
                    return (false, "Valor total da NFC-e excede o limite suportado.", null);
                }
            }

            if (issuedOn is null && queryParams.TryGetValue("dhEmi", out var dhEmiParam))
            {
                issuedOn = TryParseNfceDate(dhEmiParam) ?? TryParseHexNfceDate(dhEmiParam);
            }
        }

        accessKey ??= Extract44DigitKey(trimmed);
        if (accessKey is null)
        {
            return (false, "Não foi possível extrair a chave de acesso de 44 dígitos da URL do QR Code da NFC-e.", null);
        }

        var state = ResolveStateFromKey(accessKey) ?? ResolveStateFromPortalHost(qrPortalHost);
        var issuerCnpj = ExtractCnpjFromKey(accessKey);
        issuedOn ??= TryBuildDateFromKeyAndDay(accessKey, 1);

        var issuerLabel = state is not null
            ? $"NFC-e ({state})"
            : "NFC-e";

        var notice = state is not null
            ? $"Chave da NFC-e (SEFAZ-{state}) identificada pelo QR Code. Envie o XML para detalhar os itens do cupom."
            : "Chave da NFC-e identificada pelo QR Code. Envie o XML para detalhar os itens do cupom.";

        return (true, null, new NfceParseResult(
            accessKey,
            state,
            issuerLabel,
            issuerCnpj,
            issuedOn,
            totalCents,
            qrPortalHost,
            notice,
            [],
            []));
    }

    public static string SuggestItemCategory(string description, string? issuerName = null, string? ncm = null)
    {
        var normalized = FoldLower(description);
        foreach (var (category, keywords) in ItemCategoryRules)
        {
            if (keywords.Any(kw => ContainsKeywordWithWordBoundary(normalized, kw)))
            {
                return category;
            }
        }

        var ncmCategory = SuggestCategoryFromNcm(ncm);
        if (ncmCategory is not null)
        {
            return ncmCategory;
        }

        if (!string.IsNullOrWhiteSpace(issuerName))
        {
            var normalizedIssuer = FoldLower(issuerName);
            if (normalizedIssuer.Contains("farmacia", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("drogaria", StringComparison.Ordinal))
            {
                return "health";
            }

            if (normalizedIssuer.Contains("supermercado", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("mercado", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("padaria", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("restaurante", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("hortifruti", StringComparison.Ordinal))
            {
                return "food";
            }

            if (normalizedIssuer.Contains("posto", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("combustivel", StringComparison.Ordinal))
            {
                return "transport";
            }

            if (normalizedIssuer.Contains("livraria", StringComparison.Ordinal) ||
                normalizedIssuer.Contains("papelaria", StringComparison.Ordinal))
            {
                return "education";
            }
        }

        return "other";
    }

    internal static string? SuggestEssentiality(string? category) => category switch
    {
        "housing" or "health" => "essential",
        "food" or "transport" or "education" or "services" => "important",
        "leisure" or "shopping" or "other" => "flexible",
        _ => null
    };

    internal static IReadOnlyList<SuggestedCategorySplitDto> BuildSuggestedCategorySplits(
        IReadOnlyList<ParsedNfceItemDto> items,
        long? totalCents)
    {
        if (items.Count == 0)
        {
            return [];
        }

        var grouped = items
            .GroupBy(i => string.IsNullOrWhiteSpace(i.SuggestedCategory) ? "other" : i.SuggestedCategory!)
            .Select(g =>
            {
                long sum = 0;
                var count = 0;
                foreach (var item in g)
                {
                    sum = checked(sum + Math.Max(0L, item.TotalCents));
                    count++;
                }

                return (Category: g.Key, RawTotalCents: sum, ItemCount: count);
            })
            .OrderByDescending(g => g.RawTotalCents)
            .ThenBy(g => g.Category, StringComparer.Ordinal)
            .ToList();

        long rawSum = 0;
        for (var i = 0; i < grouped.Count; i++)
        {
            rawSum = checked(rawSum + grouped[i].RawTotalCents);
        }

        var targetTotal = totalCents ?? rawSum;
        var allocated = new long[grouped.Count];

        if (targetTotal <= 0)
        {
            Array.Fill(allocated, 0L);
        }
        else if (rawSum == targetTotal)
        {
            for (var i = 0; i < grouped.Count; i++)
            {
                allocated[i] = grouped[i].RawTotalCents;
            }
        }
        else
        {
            if (rawSum > 0)
            {
                for (var i = 0; i < grouped.Count; i++)
                {
                    var numerator = (BigInteger)grouped[i].RawTotalCents * targetTotal;
                    var quotient = BigInteger.DivRem(numerator, rawSum, out var remainder);
                    if (remainder * 2 >= rawSum)
                    {
                        quotient += BigInteger.One;
                    }

                    allocated[i] = checked((long)quotient);
                }
            }
            else
            {
                var equalPart = targetTotal / grouped.Count;
                Array.Fill(allocated, equalPart);
            }

            long allocatedSum = 0;
            for (var i = 0; i < allocated.Length; i++)
            {
                allocatedSum = checked(allocatedSum + allocated[i]);
            }

            var diff = checked(targetTotal - allocatedSum);
            if (diff != 0)
            {
                var largestIdx = 0;
                for (var i = 1; i < allocated.Length; i++)
                {
                    if (allocated[i] > allocated[largestIdx] ||
                        (allocated[i] == allocated[largestIdx] && grouped[i].RawTotalCents > grouped[largestIdx].RawTotalCents))
                    {
                        largestIdx = i;
                    }
                }

                allocated[largestIdx] = checked(allocated[largestIdx] + diff);
            }
        }

        var result = new List<SuggestedCategorySplitDto>(grouped.Count);
        for (var i = 0; i < grouped.Count; i++)
        {
            var group = grouped[i];
            var essentiality = SuggestEssentiality(group.Category) ?? "flexible";
            result.Add(new SuggestedCategorySplitDto(
                group.Category,
                essentiality,
                allocated[i],
                group.ItemCount));
        }

        return result;
    }

    private static IReadOnlyDictionary<string, string> BuildStateBySefazHost()
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var (state, hosts) in SefazPortalsByState)
        {
            foreach (var host in hosts)
            {
                map[host] = state;
            }
        }

        return map;
    }

    private static bool IsContingencyAccessKey(string? accessKey) =>
        accessKey is { Length: 44 } && accessKey[34] == '9';

    private static string? ResolveStateFromIbgeCode(string? rawCode)
    {
        var digits = CleanDigits(rawCode);
        return digits is { Length: 2 } && IbgeUfCodes.TryGetValue(digits, out var uf) ? uf : null;
    }

    private static string? ResolveStateFromAbbreviation(string? rawUf)
    {
        if (string.IsNullOrWhiteSpace(rawUf))
        {
            return null;
        }

        var trimmed = rawUf.Trim().ToUpperInvariant();
        return ValidUfAbbreviations.Contains(trimmed) ? trimmed : null;
    }

    private static string? ResolveStateFromPortalHost(string? host)
    {
        if (string.IsNullOrWhiteSpace(host))
        {
            return null;
        }

        var normalized = host.Trim().TrimEnd('.');
        if (StateBySefazHost.TryGetValue(normalized, out var exact))
        {
            return exact;
        }

        foreach (var (portalHost, uf) in StateBySefazHost)
        {
            if (normalized.EndsWith("." + portalHost, StringComparison.OrdinalIgnoreCase))
            {
                return uf;
            }
        }

        return null;
    }

    private static string? NormalizeNcm(string? rawNcm)
    {
        var digits = CleanDigits(rawNcm);
        if (digits is null || digits.Length is < 2 or > 8)
        {
            return null;
        }

        return digits.All(ch => ch == '0') ? null : digits;
    }

    private static string? SuggestCategoryFromNcm(string? ncm)
    {
        var digits = NormalizeNcm(ncm);
        if (digits is null)
        {
            return null;
        }

        foreach (var (prefix, category) in NcmPrefixRules)
        {
            if (digits.StartsWith(prefix, StringComparison.Ordinal))
            {
                return category;
            }
        }

        if (!int.TryParse(digits[..2], NumberStyles.Integer, CultureInfo.InvariantCulture, out var chapter))
        {
            return null;
        }

        return chapter switch
        {
            >= 1 and <= 21 => "food",
            22 when !digits.StartsWith("2207", StringComparison.Ordinal) => "food",
            30 => "health",
            49 => "education",
            61 or 62 or 64 => "shopping",
            95 => "leisure",
            _ => null
        };
    }

    private static bool ContainsKeywordWithWordBoundary(string normalizedText, string keyword)
    {
        if (string.IsNullOrEmpty(normalizedText) || string.IsNullOrEmpty(keyword))
        {
            return false;
        }

        var searchStart = 0;
        while (searchStart <= normalizedText.Length - keyword.Length)
        {
            var idx = normalizedText.IndexOf(keyword, searchStart, StringComparison.Ordinal);
            if (idx < 0)
            {
                return false;
            }

            var startOk = idx == 0 || !char.IsLetterOrDigit(normalizedText[idx - 1]);
            var endIdx = idx + keyword.Length;
            var endOk = endIdx == normalizedText.Length || !char.IsLetterOrDigit(normalizedText[endIdx]);

            if (startOk && endOk)
            {
                return true;
            }

            searchStart = idx + 1;
        }

        return false;
    }

    private static XElement? Child(XElement? parent, string localName) =>
        parent?.Elements().FirstOrDefault(e => e.Name.LocalName == localName);

    private static string? ChildValue(XElement? parent, string localName) =>
        Child(parent, localName)?.Value?.Trim();

    private static string? Extract44DigitKey(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return null;
        }

        var match = AccessKey44Regex().Match(raw);
        if (match.Success)
        {
            return match.Value;
        }

        var digits = CleanDigits(raw);
        return digits is { Length: 44 } ? digits : null;
    }

    private static string? ResolveStateFromKey(string? accessKey)
    {
        if (accessKey is not { Length: 44 })
        {
            return null;
        }

        var ufCode = accessKey[..2];
        return IbgeUfCodes.TryGetValue(ufCode, out var uf) ? uf : null;
    }

    private static string? ExtractCnpjFromKey(string? accessKey) =>
        accessKey is { Length: 44 } ? accessKey.Substring(6, 14) : null;

    private static DateOnly? TryBuildDateFromKeyAndDay(string accessKey, int day)
    {
        if (accessKey.Length != 44)
        {
            return null;
        }

        if (!int.TryParse(accessKey.Substring(2, 2), NumberStyles.Integer, CultureInfo.InvariantCulture, out var yy) ||
            !int.TryParse(accessKey.Substring(4, 2), NumberStyles.Integer, CultureInfo.InvariantCulture, out var mm) ||
            mm is < 1 or > 12)
        {
            return null;
        }

        var year = 2000 + yy;
        var maxDay = DateTime.DaysInMonth(year, mm);
        var clampedDay = Math.Clamp(day, 1, maxDay);
        return new DateOnly(year, mm, clampedDay);
    }

    private static DateOnly? TryParseNfceDate(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return null;
        }

        var trimmed = raw.Trim();
        if (trimmed.Length >= 10 &&
            DateOnly.TryParseExact(trimmed[..10], "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var dateOnly))
        {
            return dateOnly;
        }

        if (trimmed.Length >= 10 &&
            DateOnly.TryParseExact(trimmed[..10], "dd/MM/yyyy", CultureInfo.InvariantCulture, DateTimeStyles.None, out var brDateOnly))
        {
            return brDateOnly;
        }

        if (DateTimeOffset.TryParse(trimmed, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var dto))
        {
            return DateOnly.FromDateTime(dto.Date);
        }

        return null;
    }

    private static DateOnly? TryParseHexNfceDate(string raw)
    {
        if (raw.Length % 2 != 0 || raw.Length < 20)
        {
            return null;
        }

        try
        {
            var bytes = Convert.FromHexString(raw);
            var text = Encoding.UTF8.GetString(bytes);
            return TryParseNfceDate(text);
        }
        catch (FormatException)
        {
            return null;
        }
    }

    private static bool TryParseNfceDecimal(string? raw, out decimal value)
    {
        value = 0m;
        if (string.IsNullOrWhiteSpace(raw))
        {
            return false;
        }

        var trimmed = raw.Trim();
        var sign = string.Empty;
        if (trimmed[0] is '+' or '-')
        {
            sign = trimmed[0] == '-' ? "-" : string.Empty;
            trimmed = trimmed[1..];
        }

        if (trimmed.Length == 0)
        {
            return false;
        }

        var lastDot = trimmed.LastIndexOf('.');
        var lastComma = trimmed.LastIndexOf(',');
        string normalized;

        if (lastDot >= 0 && lastComma >= 0)
        {
            if (lastComma > lastDot)
            {
                if (!BrazilianGroupedDecimalRegex().IsMatch(trimmed))
                {
                    return false;
                }

                normalized = trimmed.Replace(".", string.Empty, StringComparison.Ordinal).Replace(',', '.');
            }
            else
            {
                if (!UsGroupedDecimalRegex().IsMatch(trimmed))
                {
                    return false;
                }

                normalized = trimmed.Replace(",", string.Empty, StringComparison.Ordinal);
            }
        }
        else if (lastComma >= 0)
        {
            var commaCount = trimmed.Count(c => c == ',');
            if (commaCount == 1)
            {
                // Brazilian decimal separator (e.g. "45,50" -> 45.50, never 4550).
                normalized = trimmed.Replace(',', '.');
            }
            else if (UsMultiThousandsRegex().IsMatch(trimmed))
            {
                normalized = trimmed.Replace(",", string.Empty, StringComparison.Ordinal);
            }
            else
            {
                return false;
            }
        }
        else if (lastDot >= 0)
        {
            var dotCount = trimmed.Count(c => c == '.');
            if (dotCount == 1)
            {
                // Standard SEFAZ XML decimal (e.g. "45.50", "2.000", "12.5000").
                normalized = trimmed;
            }
            else if (BrazilianMultiThousandsRegex().IsMatch(trimmed))
            {
                normalized = trimmed.Replace(".", string.Empty, StringComparison.Ordinal);
            }
            else
            {
                return false;
            }
        }
        else
        {
            normalized = trimmed;
        }

        return decimal.TryParse(
            sign + normalized,
            NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint,
            CultureInfo.InvariantCulture,
            out value);
    }

    private static bool TryParseDecimalCents(string? raw, out long cents, out bool overflowed)
    {
        cents = 0;
        overflowed = false;
        if (!TryParseNfceDecimal(raw, out var dec))
        {
            return false;
        }

        try
        {
            cents = decimal.ToInt64(Math.Round(dec * 100m, 0, MidpointRounding.AwayFromZero));
            return true;
        }
        catch (OverflowException)
        {
            overflowed = true;
            return false;
        }
    }

    private static string? CleanDigits(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw))
        {
            return null;
        }

        var digits = NonDigitsRegex().Replace(raw, string.Empty);
        return digits.Length == 0 ? null : digits;
    }

    private static Dictionary<string, string> ParseQueryParameters(string query)
    {
        var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        if (string.IsNullOrWhiteSpace(query))
        {
            return result;
        }

        var trimmed = query.TrimStart('?');
        foreach (var pair in trimmed.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var eqIdx = pair.IndexOf('=');
            if (eqIdx <= 0)
            {
                continue;
            }

            var key = Uri.UnescapeDataString(pair[..eqIdx]);
            var val = Uri.UnescapeDataString(pair[(eqIdx + 1)..]);
            result[key] = val;
        }

        return result;
    }

    private static string FoldLower(string text)
    {
        var formD = text.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(formD.Length);
        foreach (var ch in formD)
        {
            if (CharUnicodeInfo.GetUnicodeCategory(ch) != UnicodeCategory.NonSpacingMark)
            {
                sb.Append(char.ToLowerInvariant(ch));
            }
        }

        return sb.ToString();
    }

    [GeneratedRegex(@"(?<!\d)\d{44}(?!\d)", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex AccessKey44Regex();

    [GeneratedRegex("[^0-9]+", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex NonDigitsRegex();

    [GeneratedRegex(@"^\d{1,3}(?:\.\d{3})+,\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex BrazilianGroupedDecimalRegex();

    [GeneratedRegex(@"^\d{1,3}(?:,\d{3})+\.\d+$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex UsGroupedDecimalRegex();

    [GeneratedRegex(@"^\d{1,3}(?:,\d{3}){2,}$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex UsMultiThousandsRegex();

    [GeneratedRegex(@"^\d{1,3}(?:\.\d{3}){2,}$", RegexOptions.None, matchTimeoutMilliseconds: 1000)]
    private static partial Regex BrazilianMultiThousandsRegex();
}
