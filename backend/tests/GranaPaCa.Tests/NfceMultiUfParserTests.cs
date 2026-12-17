using GranaPaCa.Modules.Receipts;

namespace GranaPaCa.Tests;

public sealed class NfceMultiUfParserTests
{
    [Theory]
    [InlineData("32", "ES", "app.sefaz.es.gov.br")]
    [InlineData("35", "SP", "www.nfce.fazenda.sp.gov.br")]
    [InlineData("33", "RJ", "www4.fazenda.rj.gov.br")]
    [InlineData("31", "MG", "portalsped.fazenda.mg.gov.br")]
    [InlineData("41", "PR", "www.fazenda.pr.gov.br")]
    [InlineData("43", "RS", "www.sefaz.rs.gov.br")]
    [InlineData("29", "BA", "nfe.sefaz.ba.gov.br")]
    [InlineData("42", "SC", "sat.sef.sc.gov.br")]
    [InlineData("53", "DF", "dec.fazenda.df.gov.br")]
    public void ParseQrUrl_v2_online_supports_all_nine_target_states_without_misreading_cidtoken(
        string ufCode,
        string expectedUf,
        string portalHost)
    {
        var key = BuildSyntheticAccessKey(ufCode, "2603", "11222333000199", tpEmis: "1");
        var url = $"https://{portalHost}/ConsultaNFCe/qrcode.aspx?p={key}|2|1|15|9999999999999999999999999999999999999999";

        var (ok, error, result) = NfceParser.ParseQrUrl(url);

        Assert.True(ok, error);
        Assert.NotNull(result);
        Assert.Equal(key, result.AccessKey);
        Assert.Equal(expectedUf, result.State);
        Assert.Equal(portalHost, result.QrPortalHost);
        Assert.Equal($"NFC-e ({expectedUf})", result.IssuerName);
        Assert.Equal("11222333000199", result.IssuerCnpj);
        Assert.Equal(new DateOnly(2026, 3, 1), result.IssuedOn);
        Assert.Null(result.TotalCents);
        Assert.Equal(
            $"Chave da NFC-e (SEFAZ-{expectedUf}) identificada pelo QR Code. Envie o XML para detalhar os itens do cupom.",
            result.Notice);
    }

    [Fact]
    public void ParseQrUrl_distinguishes_v1_v2_offline_v3_online_and_v3_offline()
    {
        var keySp = BuildSyntheticAccessKey("35", "2604", "11222333000199", tpEmis: "9");
        var v2OfflineUrl =
            $"https://www.nfce.fazenda.sp.gov.br/qrcode?p={keySp}|2|1|18|149.90|61626364|000001|AABBCCDD";
        var (okV2Off, errV2Off, v2Off) = NfceParser.ParseQrUrl(v2OfflineUrl);
        Assert.True(okV2Off, errV2Off);
        Assert.NotNull(v2Off);
        Assert.Equal("SP", v2Off.State);
        Assert.Equal(new DateOnly(2026, 4, 18), v2Off.IssuedOn);
        Assert.Equal(14990L, v2Off.TotalCents);

        var keyPr = BuildSyntheticAccessKey("41", "2605", "11222333000199", tpEmis: "1");
        var v3OnlineUrl = $"https://www.fazenda.pr.gov.br/nfce/qrcode?p={keyPr}|3|1";
        var (okV3On, errV3On, v3On) = NfceParser.ParseQrUrl(v3OnlineUrl);
        Assert.True(okV3On, errV3On);
        Assert.NotNull(v3On);
        Assert.Equal("PR", v3On.State);
        Assert.Equal(new DateOnly(2026, 5, 1), v3On.IssuedOn);
        Assert.Null(v3On.TotalCents);

        var keyRs = BuildSyntheticAccessKey("43", "2605", "11222333000199", tpEmis: "9");
        var v3OfflineUrl =
            $"https://www.sefaz.rs.gov.br/NFCE/NFCE-COM.aspx?p={keyRs}|3|1|22|87.45|1|00000000000|AABBCCDD";
        var (okV3Off, errV3Off, v3Off) = NfceParser.ParseQrUrl(v3OfflineUrl);
        Assert.True(okV3Off, errV3Off);
        Assert.NotNull(v3Off);
        Assert.Equal("RS", v3Off.State);
        Assert.Equal(new DateOnly(2026, 5, 22), v3Off.IssuedOn);
        Assert.Equal(8745L, v3Off.TotalCents);

        var keyMg = BuildSyntheticAccessKey("31", "2606", "11222333000199", tpEmis: "1");
        var v1Url =
            $"https://portalsped.fazenda.mg.gov.br/portalnfce/sistema/qrcode.xhtml?chNFe={keyMg}&nVersao=100&tpAmb=1&dhEmi=14/06/2026&vNF=63.20";
        var (okV1, errV1, v1) = NfceParser.ParseQrUrl(v1Url);
        Assert.True(okV1, errV1);
        Assert.NotNull(v1);
        Assert.Equal("MG", v1.State);
        Assert.Equal(new DateOnly(2026, 6, 14), v1.IssuedOn);
        Assert.Equal(6320L, v1.TotalCents);
    }

    [Theory]
    [InlineData("32", "ES")]
    [InlineData("35", "SP")]
    [InlineData("33", "RJ")]
    [InlineData("31", "MG")]
    [InlineData("41", "PR")]
    [InlineData("43", "RS")]
    [InlineData("29", "BA")]
    [InlineData("42", "SC")]
    [InlineData("53", "DF")]
    public void ParseXml_supports_all_nine_target_states_and_extracts_ncm_and_splits(string ufCode, string expectedUf)
    {
        var key = BuildSyntheticAccessKey(ufCode, "2603", "11222333000199", tpEmis: "1");
        var xml = $"""
            <nfeProc xmlns="http://www.portalfiscal.inf.br/nfe" versao="4.00">
              <NFe>
                <infNFe Id="NFe{key}" versao="4.00">
                  <ide>
                    <cUF>{ufCode}</cUF>
                    <dhEmi>2026-03-19T14:30:00-03:00</dhEmi>
                  </ide>
                  <emit>
                    <CNPJ>11222333000199</CNPJ>
                    <xNome>Supermercado Horizonte Sintetico Ltda</xNome>
                    <enderEmit><UF>{expectedUf}</UF></enderEmit>
                  </emit>
                  <det nItem="1">
                    <prod>
                      <xProd>Arroz Integral 1kg</xProd>
                      <NCM>10063021</NCM>
                      <qCom>2.000</qCom>
                      <vUnCom>8.50</vUnCom>
                      <vProd>17.00</vProd>
                    </prod>
                  </det>
                  <det nItem="2">
                    <prod>
                      <xProd>ITEM GENERICO FARMACIA</xProd>
                      <NCM>30049099</NCM>
                      <qCom>1.000</qCom>
                      <vUnCom>25.00</vUnCom>
                      <vProd>25.00</vProd>
                    </prod>
                  </det>
                  <total>
                    <ICMSTot>
                      <vProd>42.00</vProd>
                      <vNF>42.00</vNF>
                    </ICMSTot>
                  </total>
                </infNFe>
              </NFe>
            </nfeProc>
            """;

        var (ok, error, result) = NfceParser.ParseXml(xml);

        Assert.True(ok, error);
        Assert.NotNull(result);
        Assert.Equal(expectedUf, result.State);
        Assert.Equal(4200L, result.TotalCents);
        Assert.Equal(2, result.Items.Count);
        Assert.Equal("10063021", result.Items[0].Ncm);
        Assert.Equal("food", result.Items[0].SuggestedCategory);
        Assert.Equal("30049099", result.Items[1].Ncm);
        Assert.Equal("health", result.Items[1].SuggestedCategory);
        Assert.NotNull(result.SuggestedSplits);
        Assert.Equal(2, result.SuggestedSplits.Count);
        Assert.Equal(4200L, result.SuggestedSplits.Sum(s => s.TotalCents));
    }

    [Fact]
    public void ParseXml_supports_cuf_uf_fallbacks_cpf_issuer_and_envinfe_or_nfe_roots()
    {
        const string nfeWithCufFallback = """
            <NFe xmlns="http://www.portalfiscal.inf.br/nfe">
              <infNFe versao="4.00">
                <ide>
                  <cUF>42</cUF>
                  <dhEmi>2026-03-20T10:00:00-03:00</dhEmi>
                </ide>
                <emit>
                  <CPF>12345678900</CPF>
                  <xFant>Feira Local Sintetica</xFant>
                </emit>
                <det nItem="1">
                  <prod>
                    <xProd>Banana Prata</xProd>
                    <qCom>1</qCom>
                    <vUnCom>9.50</vUnCom>
                    <vProd>9.50</vProd>
                  </prod>
                </det>
                <total><ICMSTot><vNF>9.50</vNF></ICMSTot></total>
              </infNFe>
            </NFe>
            """;

        var (ok1, err1, res1) = NfceParser.ParseXml(nfeWithCufFallback);
        Assert.True(ok1, err1);
        Assert.NotNull(res1);
        Assert.Equal("SC", res1.State);
        Assert.Equal("12345678900", res1.IssuerCnpj);
        Assert.Equal("Feira Local Sintetica", res1.IssuerName);

        const string enviNfeWithUfFallback = """
            <enviNFe xmlns="http://www.portalfiscal.inf.br/nfe" versao="4.00">
              <NFe>
                <infNFe versao="4.00">
                  <ide><dEmi>2026-03-21</dEmi></ide>
                  <emit>
                    <xNome>Papelaria Central Sintetica</xNome>
                    <enderEmit><UF>df</UF></enderEmit>
                  </emit>
                  <det nItem="1">
                    <prod>
                      <xProd>Caderno Espiral</xProd>
                      <NCM>48202000</NCM>
                      <qCom>1</qCom>
                      <vUnCom>19.90</vUnCom>
                      <vProd>19.90</vProd>
                    </prod>
                  </det>
                  <total><ICMSTot><vNF>19.90</vNF></ICMSTot></total>
                </infNFe>
              </NFe>
            </enviNFe>
            """;

        var (ok2, err2, res2) = NfceParser.ParseXml(enviNfeWithUfFallback);
        Assert.True(ok2, err2);
        Assert.NotNull(res2);
        Assert.Equal("DF", res2.State);
        Assert.Equal("education", res2.Items[0].SuggestedCategory);
    }

    [Fact]
    public void SuggestItemCategory_enforces_word_boundaries_for_gasolina_vs_gas_and_avoids_ncm_2207_false_positive()
    {
        Assert.Equal("transport", NfceParser.SuggestItemCategory("Gasolina Comum"));
        Assert.Equal("transport", NfceParser.SuggestItemCategory("Gasolina Aditivada", "Posto Horizonte"));
        Assert.Equal("housing", NfceParser.SuggestItemCategory("Botijao de Gas 13kg"));
        Assert.Equal("housing", NfceParser.SuggestItemCategory("Recarga Gas Cozinha"));
        Assert.Equal("housing", NfceParser.SuggestItemCategory("Alcool 70 Uso Domestico", ncm: "22071090"));
        Assert.NotEqual("transport", NfceParser.SuggestItemCategory("Solucao Antisseptica Uso Geral", ncm: "22072019"));
        Assert.Equal("food", NfceParser.SuggestItemCategory("Sal Refinado 1kg"));
        Assert.Equal("food", NfceParser.SuggestItemCategory("Salsicha Hot Dog"));
    }

    [Fact]
    public void SuggestedCategorySplits_allocates_coupon_discount_residual_in_exact_cents()
    {
        const string discountedXml = """
            <NFe xmlns="http://www.portalfiscal.inf.br/nfe">
              <infNFe versao="4.00">
                <ide><cUF>35</cUF><dhEmi>2026-03-22T12:00:00-03:00</dhEmi></ide>
                <emit><xNome>Mercado Exemplo</xNome></emit>
                <det nItem="1">
                  <prod><xProd>Arroz Branco</xProd><qCom>1</qCom><vUnCom>10.00</vUnCom><vProd>10.00</vProd></prod>
                </det>
                <det nItem="2">
                  <prod><xProd>Detergente Neutro</xProd><qCom>1</qCom><vUnCom>10.00</vUnCom><vProd>10.00</vProd></prod>
                </det>
                <det nItem="3">
                  <prod><xProd>Dipirona 500mg</xProd><qCom>1</qCom><vUnCom>10.00</vUnCom><vProd>10.00</vProd></prod>
                </det>
                <total>
                  <ICMSTot>
                    <vProd>30.00</vProd>
                    <vDesc>10.00</vDesc>
                    <vNF>20.00</vNF>
                  </ICMSTot>
                </total>
              </infNFe>
            </NFe>
            """;

        var (ok, error, result) = NfceParser.ParseXml(discountedXml);

        Assert.True(ok, error);
        Assert.NotNull(result);
        Assert.NotNull(result.SuggestedSplits);
        Assert.Equal(3, result.SuggestedSplits.Count);
        Assert.Equal(2000L, result.TotalCents);
        Assert.Equal(2000L, result.SuggestedSplits.Sum(s => s.TotalCents));
        Assert.Contains(result.SuggestedSplits, s => s.Category == "food" && s.Essentiality == "important" && s.ItemCount == 1);
        Assert.Contains(result.SuggestedSplits, s => s.Category == "housing" && s.Essentiality == "essential" && s.ItemCount == 1);
        Assert.Contains(result.SuggestedSplits, s => s.Category == "health" && s.Essentiality == "essential" && s.ItemCount == 1);

        const string highValueXml = """
            <NFe xmlns="http://www.portalfiscal.inf.br/nfe">
              <infNFe versao="4.00">
                <ide><cUF>35</cUF><dhEmi>2026-03-22T12:00:00-03:00</dhEmi></ide>
                <emit><xNome>Atacado Sintetico</xNome></emit>
                <det nItem="1">
                  <prod><xProd>Arroz Fardo</xProd><qCom>1</qCom><vUnCom>4000000000000.00</vUnCom><vProd>4000000000000.00</vProd></prod>
                </det>
                <det nItem="2">
                  <prod><xProd>Detergente Caixa</xProd><qCom>1</qCom><vUnCom>2000000000000.00</vUnCom><vProd>2000000000000.00</vProd></prod>
                </det>
                <total>
                  <ICMSTot>
                    <vProd>6000000000000.00</vProd>
                    <vDesc>1000000000000.00</vDesc>
                    <vNF>5000000000000.00</vNF>
                  </ICMSTot>
                </total>
              </infNFe>
            </NFe>
            """;

        var (highOk, highErr, highRes) = NfceParser.ParseXml(highValueXml);
        Assert.True(highOk, highErr);
        Assert.NotNull(highRes);
        Assert.NotNull(highRes.SuggestedSplits);
        Assert.Equal(500_000_000_000_000L, highRes.TotalCents);
        Assert.Equal(500_000_000_000_000L, highRes.SuggestedSplits.Sum(s => s.TotalCents));
    }

    private static string BuildSyntheticAccessKey(string ufCode, string yymm, string cnpj14, string tpEmis)
    {
        var body = $"{ufCode}{yymm}{cnpj14}65001000000123{tpEmis}123456789";
        Assert.Equal(44, body.Length);
        return body;
    }
}
