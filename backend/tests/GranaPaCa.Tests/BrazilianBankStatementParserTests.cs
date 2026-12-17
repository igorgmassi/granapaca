using GranaPaCa.Modules.Banking;

namespace GranaPaCa.Tests;

public sealed class BrazilianBankStatementParserTests
{
    private static readonly TimeZoneInfo SaoPauloTz = TimeZoneInfo.FindSystemTimeZoneById("America/Sao_Paulo");

    [Fact]
    public void Csv_parses_nubank_checking_and_credit_card_preserving_negative_bills()
    {
        const string nubankChecking = """
            Data,Valor,Identificador,Descrição
            15/03/2026,-45.90,nu-tx-001,Compra no débito Padaria Central
            16/03/2026,2500.00,nu-tx-002,Transferência recebida pelo Pix Salario Demo
            """;

        var (okChecking, errChecking, checking) = CsvStatementParser.Parse(nubankChecking, SaoPauloTz);
        Assert.True(okChecking, errChecking);
        Assert.NotNull(checking);
        Assert.Equal("0260", checking.BankId);
        Assert.Equal("Nubank", checking.InstitutionName);
        Assert.Equal("checking", checking.AccountKind);
        Assert.Equal(2, checking.Transactions.Count);
        Assert.Equal("csv:id:nu-tx-001", checking.Transactions[0].ExternalId);
        Assert.Equal(-4590L, checking.Transactions[0].AmountCents);
        Assert.Equal(250000L, checking.Transactions[1].AmountCents);

        const string nubankCardPositive = """
            date,category,title,amount
            2026-03-10,restaurante,Cafe Aurora,32.50
            2026-03-11,transporte,Posto Horizonte,180.00
            2026-03-15,pagamento,Pagamento recebido,-212.50
            """;

        var (okCardPos, errCardPos, cardPos) = CsvStatementParser.Parse(nubankCardPositive, SaoPauloTz);
        Assert.True(okCardPos, errCardPos);
        Assert.NotNull(cardPos);
        Assert.Equal("0260", cardPos.BankId);
        Assert.Equal("Nubank", cardPos.InstitutionName);
        Assert.Equal("credit_card", cardPos.AccountKind);
        Assert.Equal(-3250L, cardPos.Transactions[0].AmountCents);
        Assert.Equal(-18000L, cardPos.Transactions[1].AmountCents);
        Assert.Equal(21250L, cardPos.Transactions[2].AmountCents);

        const string nubankCardAlreadyNegative = """
            date,title,amount
            2026-03-10,Cafe Aurora,-32.50
            2026-03-11,Posto Horizonte,-180.00
            """;

        var (okCardNeg, errCardNeg, cardNeg) = CsvStatementParser.Parse(nubankCardAlreadyNegative, SaoPauloTz);
        Assert.True(okCardNeg, errCardNeg);
        Assert.NotNull(cardNeg);
        Assert.Equal(-3250L, cardNeg.Transactions[0].AmountCents);
        Assert.Equal(-18000L, cardNeg.Transactions[1].AmountCents);
    }

    [Fact]
    public void Csv_parses_itau_inter_bradesco_bb_and_santander()
    {
        const string itauCsv = """
            Itaú Unibanco
            Conta;12345-6
            data;lançamento;ag./origem;valor (R$)
            18/03/2026;RSHOP SUPERMERCADO DEMO;0001;-124,80
            19/03/2026;PIX RECEBIDO CLIENTE DEMO;0001;950,00
            """;

        var (okItau, errItau, itau) = CsvStatementParser.Parse(itauCsv, SaoPauloTz);
        Assert.True(okItau, errItau);
        Assert.NotNull(itau);
        Assert.Equal("341", itau.BankId);
        Assert.Equal("Itaú", itau.InstitutionName);
        Assert.Equal("12345-6", itau.AccountId);
        Assert.Equal(-12480L, itau.Transactions[0].AmountCents);
        Assert.Equal(95000L, itau.Transactions[1].AmountCents);

        const string interCsv = """
            Extrato Conta Corrente
            Banco Inter S.A.
            Conta;9876543-2
            Saldo;1.250,40
            Data Lançamento;Histórico;Descrição;Valor;Saldo
            15/03/2026;Compra no débito;Farmacia Modelo;-64,30;1.250,40
            """;

        var (okInter, errInter, inter) = CsvStatementParser.Parse(interCsv, SaoPauloTz);
        Assert.True(okInter, errInter);
        Assert.NotNull(inter);
        Assert.Equal("077", inter.BankId);
        Assert.Equal("Banco Inter", inter.InstitutionName);
        Assert.Equal("9876543-2", inter.AccountId);
        Assert.Equal(125040L, inter.LedgerBalanceCents);
        Assert.Equal("Compra no débito - Farmacia Modelo", inter.Transactions[0].Description);
        Assert.Equal(-6430L, inter.Transactions[0].AmountCents);

        const string bradescoCsv = """
            Bradesco Internet Banking
            Conta: 54321-0
            Data;Histórico;Docto.;Crédito (R$);Débito (R$);Saldo (R$)
            ;Saldo Anterior;;;;1.000,00
            17/03/2026;COMPRA CARTAO MERCADO SUL;1029;;89,90;910,10
            18/03/2026;TED RECEBIDA REEMBOLSO;1030;350,00;;1.260,10
            ;Total;;350,00;89,90;
            """;

        var (okBradesco, errBradesco, bradesco) = CsvStatementParser.Parse(bradescoCsv, SaoPauloTz);
        Assert.True(okBradesco, errBradesco);
        Assert.NotNull(bradesco);
        Assert.Equal("237", bradesco.BankId);
        Assert.Equal("Bradesco", bradesco.InstitutionName);
        Assert.Equal(2, bradesco.Transactions.Count);
        Assert.Equal(-8990L, bradesco.Transactions[0].AmountCents);
        Assert.Equal(35000L, bradesco.Transactions[1].AmountCents);

        const string bbCsv = """
            Banco do Brasil
            Data;Lançamento;Detalhes;N° documento;Valor;Tipo Lançamento
            18/03/2026;Pix - Enviado;Padaria Central;9001;27,50;Saída
            19/03/2026;Pix - Recebido;Reembolso Viagem;9002;400,00;Entrada
            19/03/2026;Saldo do Dia;;0;1.500,00;
            """;

        var (okBb, errBb, bb) = CsvStatementParser.Parse(bbCsv, SaoPauloTz);
        Assert.True(okBb, errBb);
        Assert.NotNull(bb);
        Assert.Equal("001", bb.BankId);
        Assert.Equal("Banco do Brasil", bb.InstitutionName);
        Assert.Equal(2, bb.Transactions.Count);
        Assert.Equal(-2750L, bb.Transactions[0].AmountCents);
        Assert.Equal(40000L, bb.Transactions[1].AmountCents);

        const string santanderCsv = """
            Banco Santander Brasil
            Data;Histórico;Documento;Valor (R$)
            20/03/2026;COMPRA DEBITO LIVRARIA NORTE;7788;-79,90
            """;

        var (okSantander, errSantander, santander) = CsvStatementParser.Parse(santanderCsv, SaoPauloTz);
        Assert.True(okSantander, errSantander);
        Assert.NotNull(santander);
        Assert.Equal("033", santander.BankId);
        Assert.Equal("Santander", santander.InstitutionName);
        Assert.Equal(-7990L, santander.Transactions[0].AmountCents);
    }

    [Fact]
    public void Csv_parses_c6_checking_and_card_xp_card_and_btg_datetime()
    {
        const string c6CheckingCsv = """
            Extrato C6 Bank
            Data Lançamento;Data Contábil;Título;Descrição;Entrada(R$);Saída(R$)
            14/03/2026;14/03/2026;Pix enviado;Mercado Vila;0,00;115,25
            15/03/2026;15/03/2026;Pix recebido;Freelance Demo;800,00;0,00
            """;

        var (okC6Acc, errC6Acc, c6Acc) = CsvStatementParser.Parse(c6CheckingCsv, SaoPauloTz);
        Assert.True(okC6Acc, errC6Acc);
        Assert.NotNull(c6Acc);
        Assert.Equal("336", c6Acc.BankId);
        Assert.Equal("C6 Bank", c6Acc.InstitutionName);
        Assert.Equal("checking", c6Acc.AccountKind);
        Assert.Equal(-11525L, c6Acc.Transactions[0].AmountCents);
        Assert.Equal(80000L, c6Acc.Transactions[1].AmountCents);

        const string c6CardCsv = """
            Data de Compra;Nome no Cartão;Final do Cartão;Categoria;Descrição;Parcela;Valor (em US$);Cotação (em R$);Valor (em R$)
            16/03/2026;TITULAR DEMO;1234;Alimentação;Restaurante Brisa;Única;0.00;0.00;94,50
            17/03/2026;TITULAR DEMO;1234;Estorno;Estorno Loja Demo;Única;0.00;0.00;-20,00
            """;

        var (okC6Card, errC6Card, c6Card) = CsvStatementParser.Parse(c6CardCsv, SaoPauloTz);
        Assert.True(okC6Card, errC6Card);
        Assert.NotNull(c6Card);
        Assert.Equal("336", c6Card.BankId);
        Assert.Equal("credit_card", c6Card.AccountKind);
        Assert.Equal(-9450L, c6Card.Transactions[0].AmountCents);
        Assert.Equal(2000L, c6Card.Transactions[1].AmountCents);

        const string xpCardCsv = """
            Data;Estabelecimento;Portador;Valor;Parcela
            18/03/2026;Farmacia XPTO;TITULAR DEMO;R$ 55,40;1/1
            """;

        var (okXp, errXp, xp) = CsvStatementParser.Parse(xpCardCsv, SaoPauloTz);
        Assert.True(okXp, errXp);
        Assert.NotNull(xp);
        Assert.Equal("348", xp.BankId);
        Assert.Equal("XP", xp.InstitutionName);
        Assert.Equal("credit_card", xp.AccountKind);
        Assert.Equal(-5540L, xp.Transactions[0].AmountCents);

        const string btgCsv = """
            BTG Pactual
            Data e Hora;Categoria;Transação;Descrição;Valor
            21/03/2026 14:35;Alimentação;Compra no Débito;Padaria Central;-38,90
            """;

        var (okBtg, errBtg, btg) = CsvStatementParser.Parse(btgCsv, SaoPauloTz);
        Assert.True(okBtg, errBtg);
        Assert.NotNull(btg);
        Assert.Equal("208", btg.BankId);
        Assert.Equal("BTG Pactual", btg.InstitutionName);
        Assert.Equal(new DateOnly(2026, 3, 21), btg.Transactions[0].OccurredOn);
        Assert.Equal(-3890L, btg.Transactions[0].AmountCents);
    }

    [Fact]
    public void Deduplication_preserves_legacy_external_ids_while_exposing_normalized_deduplication_key()
    {
        var date = new DateOnly(2026, 3, 20);
        var key1 = StatementIdHelper.ComputeDeduplicationKey(date, -2750L, "COMPRA DEBITO PADARIA CENTRAL");
        var key2 = StatementIdHelper.ComputeDeduplicationKey(date, -2750L, "Padaria Central");
        Assert.Equal(key1, key2);
        Assert.Equal("padaria central", StatementIdHelper.NormalizeMerchantForDeduplication("PIX ENVIADO Padaria Central"));

        const string legacyPixCsv = """
            Data;Descrição;Valor
            20/03/2026;PIX ENVIADO FULANO DEMO;-150,00
            20/03/2026;Pix Transferência Própria;-500,00
            20/03/2026;Total;-35,00
            """;

        var (csvOk, csvErr, csvStmt) = CsvStatementParser.Parse(legacyPixCsv, SaoPauloTz);
        Assert.True(csvOk, csvErr);
        Assert.NotNull(csvStmt);
        Assert.Equal(3, csvStmt.Transactions.Count);
        Assert.Equal(
            $"csv:{StatementIdHelper.ComputeDeterministicHash(date, -15000L, "PIX ENVIADO FULANO DEMO", 0)}",
            csvStmt.Transactions[0].ExternalId);
        Assert.Equal(
            StatementIdHelper.ComputeDeduplicationKey(date, -15000L, "Fulano Demo", 0),
            csvStmt.Transactions[0].DeduplicationKey);
        Assert.Equal(
            $"csv:{StatementIdHelper.ComputeDeterministicHash(date, -50000L, "Pix Transferência Própria", 0)}",
            csvStmt.Transactions[1].ExternalId);
        Assert.Equal("Total", csvStmt.Transactions[2].Description);

        const string twoDescColCsv = """
            Data Lançamento;Histórico;Descrição;Valor;Saldo
            20/03/2026;Compra no débito;Padaria Central;-27,50;1.000,00
            """;

        var (twoColOk, twoColErr, twoColStmt) = CsvStatementParser.Parse(twoDescColCsv, SaoPauloTz);
        Assert.True(twoColOk, twoColErr);
        Assert.NotNull(twoColStmt);
        Assert.Equal(
            $"csv:{StatementIdHelper.ComputeDeterministicHash(date, -2750L, "Compra no débito", 0)}",
            twoColStmt.Transactions[0].ExternalId);
        Assert.Equal(key2, twoColStmt.Transactions[0].DeduplicationKey);

        const string ofxWithoutFitId = """
            <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL
            <BANKTRANLIST>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260320<TRNAMT>-150.00<MEMO>PIX ENVIADO FULANO DEMO</STMTTRN>
            </BANKTRANLIST>
            </STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
            """;

        var (ofxOk, ofxErr, ofxStmt) = OfxStatementParser.Parse(ofxWithoutFitId, SaoPauloTz);
        Assert.True(ofxOk, ofxErr);
        Assert.NotNull(ofxStmt);
        Assert.Equal(
            $"ofx:hash:{StatementIdHelper.ComputeDeterministicHash(date, -15000L, "PIX ENVIADO FULANO DEMO", 0)}",
            ofxStmt.Transactions[0].ExternalId);
        Assert.Equal(
            StatementIdHelper.ComputeDeduplicationKey(date, -15000L, "Fulano Demo", 0),
            ofxStmt.Transactions[0].DeduplicationKey);

        const string sameDayDuplicatesCsv = """
            Data;Descrição;Valor
            20/03/2026;Cafe da Esquina;-12,00
            20/03/2026;Cafe da Esquina;-12,00
            """;

        var (ok, error, statement) = CsvStatementParser.Parse(sameDayDuplicatesCsv, SaoPauloTz);
        Assert.True(ok, error);
        Assert.NotNull(statement);
        Assert.Equal(2, statement.Transactions.Count);
        Assert.NotEqual(statement.Transactions[0].ExternalId, statement.Transactions[1].ExternalId);
        Assert.NotEqual(statement.Transactions[0].DeduplicationKey, statement.Transactions[1].DeduplicationKey);
    }

    [Theory]
    [InlineData("0260", "Nubank")]
    [InlineData("341", "Itaú")]
    [InlineData("077", "Banco Inter")]
    [InlineData("237", "Bradesco")]
    [InlineData("001", "Banco do Brasil")]
    [InlineData("033", "Santander")]
    [InlineData("336", "C6 Bank")]
    [InlineData("348", "XP")]
    [InlineData("208", "BTG Pactual")]
    public void Ofx_maps_all_nine_brazilian_bank_codes_and_preserves_custom_org(string bankId, string expectedInstitution)
    {
        var ofxWithNumericOrg = $"""
            <OFX>
            <SIGNONMSGSRSV1><SONRS><FI><ORG>{bankId}</ORG></FI></SONRS></SIGNONMSGSRSV1>
            <BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL
            <BANKACCTFROM><BANKID>{bankId}</BANKID><ACCTID>00001-0</ACCTID><ACCTTYPE>CHECKING</ACCTTYPE></BANKACCTFROM>
            <BANKTRANLIST>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260320<TRNAMT>-1.234,56<FITID>UNIQ-1<MEMO>Mercado Demo</STMTTRN>
            </BANKTRANLIST>
            </STMTRS></STMTTRNRS></BANKMSGSRSV1>
            </OFX>
            """;

        var (ok, error, statement) = OfxStatementParser.Parse(ofxWithNumericOrg, SaoPauloTz);
        Assert.True(ok, error);
        Assert.NotNull(statement);
        Assert.Equal(expectedInstitution, statement.InstitutionName);
        Assert.Equal(-123456L, statement.Transactions[0].AmountCents);
        Assert.Equal("ofx:UNIQ-1", statement.Transactions[0].ExternalId);
    }

    [Fact]
    public void Ofx_preserves_custom_org_handles_repeated_and_placeholder_fitid_and_rejects_fractional_cents()
    {
        const string ofx = """
            <OFX>
            <SIGNONMSGSRSV1><SONRS><FI><ORG>Banco Fictício Horizonte</ORG></FI></SONRS></SIGNONMSGSRSV1>
            <BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL
            <BANKACCTFROM><BANKID>341</BANKID><ACCTID>99999-1</ACCTID><ACCTTYPE>CHECKING</ACCTTYPE></BANKACCTFROM>
            <BANKTRANLIST>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260320<TRNAMT>-15,00<FITID>DUP-ID<MEMO>Cafe Um</STMTTRN>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260320<TRNAMT>-15,00<FITID>DUP-ID<MEMO>Cafe Um</STMTTRN>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260321<TRNAMT>-20,00<FITID>000000<MEMO>Padaria Dois</STMTTRN>
            <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260322<TRNAMT>-30,00<FITID>N/A<MEMO>Farmacia Tres</STMTTRN>
            <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20260323<TRNAMT>1.500,00<FITID>VALID-UNIQUE-9<MEMO>Transferencia</STMTTRN>
            </BANKTRANLIST>
            </STMTRS></STMTTRNRS></BANKMSGSRSV1>
            </OFX>
            """;

        var (ok, error, statement) = OfxStatementParser.Parse(ofx, SaoPauloTz);
        Assert.True(ok, error);
        Assert.NotNull(statement);
        Assert.Equal("Banco Fictício Horizonte", statement.InstitutionName);
        Assert.Equal(5, statement.Transactions.Count);
        Assert.Equal("ofx:DUP-ID", statement.Transactions[0].ExternalId);
        Assert.Equal("ofx:DUP-ID:dup:2", statement.Transactions[1].ExternalId);
        Assert.StartsWith("ofx:hash:", statement.Transactions[2].ExternalId, StringComparison.Ordinal);
        Assert.StartsWith("ofx:hash:", statement.Transactions[3].ExternalId, StringComparison.Ordinal);
        Assert.Equal("ofx:VALID-UNIQUE-9", statement.Transactions[4].ExternalId);
        Assert.Equal(150000L, statement.Transactions[4].AmountCents);

        const string fractionalOfx = """
            <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL
            <BANKTRANLIST>
            <STMTTRN><DTPOSTED>20260320<TRNAMT>-45,905<FITID>F1<MEMO>Fracao</STMTTRN>
            </BANKTRANLIST>
            </STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
            """;

        var (badOk, badError, _) = OfxStatementParser.Parse(fractionalOfx, SaoPauloTz);
        Assert.False(badOk);
        Assert.Contains("fração de centavo", badError ?? string.Empty);
    }
}
