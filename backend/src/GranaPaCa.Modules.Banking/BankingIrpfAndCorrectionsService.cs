using System.Globalization;
using System.Net;
using System.Text;
using System.Text.Json;
using Dapper;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Categorization.Contracts;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace GranaPaCa.Modules.Banking;

internal sealed class BankingIrpfAndCorrectionsService(
    NpgsqlDataSource dataSource,
    BankingCardsAndTransfersService cardsService,
    IConfiguration configuration) : IBankingInsightsReader, IRepeatedCorrectionReader
{
    private const string IrpfCsvHeader =
        "Data;Estabelecimento;CNPJ;Conta;Banco;Categoria IRPF;Beneficiário;Status;Possui Comprovante;Observações;Valor Dedutível (R$)";

    private static readonly UTF8Encoding Utf8WithBom = new(encoderShouldEmitUTF8Identifier: true);

    private static readonly JsonSerializerOptions DossierJsonOptions = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = true
    };

    private static readonly string[] HealthProbableKeywords =
    [
        "consulta", "clinica", "hospital", "laboratorio", "exame", "medico",
        "odonto", "dentista", "psicolog", "fisioterap", "fonoaudiolog",
        "terapia", "plano de saude", "unimed", "cirurgia", "pediatr"
    ];

    private static readonly string[] HealthReviewKeywords =
    [
        "farmacia", "drogaria", "droga", "otica", "academia", "suplemento", "estetica"
    ];

    private static readonly string[] EducationProbableKeywords =
    [
        "escola", "colegio", "faculdade", "universidade", "creche",
        "ensino", "pos graduacao", "mestrado", "doutorado", "mensalidade escolar", "educacao infantil"
    ];

    private static readonly string[] EducationReviewKeywords =
    [
        "livraria", "papelaria", "udemy", "alura", "coursera", "curso livre",
        "idioma", "ingles", "material escolar", "apostila"
    ];

    private readonly TimeZoneInfo _instanceTimeZone = DateParser.ResolveInstanceTimeZone(configuration);

    public async Task<long> GetSavingsAccountsBalanceCentsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var balances = await connection.QueryAsync<long>(new CommandDefinition(
            """
            SELECT
                COALESCE(
                    (SELECT bs.balance_cents
                     FROM banking.balance_snapshot bs
                     WHERE bs.account_id = a.id
                     ORDER BY bs.captured_at DESC, bs.id DESC
                     LIMIT 1),
                    a.opening_balance_cents
                )
            FROM banking.account a
            WHERE a.household_id = @HouseholdId
              AND a.kind = 'savings'
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken));

        long total = 0;
        foreach (var balance in balances)
        {
            if (balance > 0)
            {
                total = SafeAdd(total, balance);
            }
        }

        return total;
    }

    public async Task<BankingCardInsightsSnapshot> GetCardInsightsAsync(
        Guid householdId,
        DateOnly baseMonthStart,
        int months,
        CancellationToken cancellationToken = default)
    {
        var clampedMonths = Math.Clamp(months, 1, 12);
        var monthParam = baseMonthStart.ToString("yyyy-MM", CultureInfo.InvariantCulture);
        var (statusCode, _, data) = await cardsService.GetCardProjectionAsync(
            householdId,
            clampedMonths,
            monthParam,
            accountId: null,
            cancellationToken);

        if (statusCode != 200 || data is null)
        {
            return new BankingCardInsightsSnapshot(monthParam, 0, 0, 0, [], []);
        }

        var cards = data.Cards
            .Select(c => new BankingCardCycleInsight(
                c.AccountId,
                c.AccountName,
                c.InstitutionName,
                c.ClosingDay,
                c.DueDay,
                c.BestPurchaseDay,
                c.NextClosingOn,
                c.NextDueOn,
                c.IsBestPurchaseWindow,
                c.OpenBillCents))
            .ToList();

        var timeline = data.Timeline
            .Select(t => new BankingFutureMonthCommitment(
                t.Month,
                t.RecordedBillCents,
                t.FutureInstallmentsCents,
                t.ProjectedTotalCents))
            .ToList();

        var totalRemaining = data.ActiveInstallments.Aggregate(0L, (acc, p) => SafeAdd(acc, p.RemainingTotalCents));

        return new BankingCardInsightsSnapshot(
            data.BaseMonth,
            data.EstimatedMonthlyIncomeCents,
            data.ActiveInstallments.Count,
            totalRemaining,
            cards,
            timeline);
    }

    public async Task<BankingIrpfSummaryInsight> GetIrpfSummaryAsync(
        Guid householdId,
        int year,
        CancellationToken cancellationToken = default)
    {
        var effectiveYear = year is >= 1900 and <= 2100
            ? year
            : DateParser.TodayInTimeZone(_instanceTimeZone).Year;

        var (_, _, dossier) = await GetIrpfDossierAsync(householdId, effectiveYear, cancellationToken);
        if (dossier is null)
        {
            return new BankingIrpfSummaryInsight(effectiveYear, 0, 0, 0, 0, 0, 0);
        }

        var totalItems = dossier.ConfirmedItems.Count +
                         dossier.SuggestedProbableItems.Count +
                         dossier.SuggestedReviewNeededItems.Count;

        return new BankingIrpfSummaryInsight(
            dossier.Year,
            dossier.ConfirmedHealthCents,
            dossier.ConfirmedEducationCents,
            dossier.SuggestedProbableTotalCents,
            dossier.SuggestedReviewNeededCents,
            totalItems,
            dossier.MissingReceiptCount);
    }

    public async Task<IReadOnlyList<RepeatedManualCorrectionCandidate>> GetRepeatedManualCorrectionsAsync(
        Guid householdId,
        int minOccurrences,
        CancellationToken cancellationToken = default)
    {
        var effectiveMin = Math.Max(2, minOccurrences);
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var rows = (await connection.QueryAsync<ManualCorrectionSourceRow>(new CommandDefinition(
            """
            SELECT
                te.id AS TransactionId,
                te.original_description AS OriginalDescription,
                te.merchant_cnpj AS MerchantCnpj,
                te.effective_category AS EffectiveCategory,
                te.effective_essentiality AS EffectiveEssentiality,
                te.effective_brand AS EffectiveBrand,
                (
                    (adj_cat.id IS NOT NULL AND adj_cat.undoes_id IS NULL AND adj_cat.new_value IS NOT NULL)
                    OR (adj_ess.id IS NOT NULL AND adj_ess.undoes_id IS NULL AND adj_ess.new_value IS NOT NULL)
                    OR (adj_brand.id IS NOT NULL AND adj_brand.undoes_id IS NULL AND adj_brand.new_value IS NOT NULL)
                ) AS HasActiveClassificationAdjustment
            FROM banking.transaction_effective te
            LEFT JOIN LATERAL (
                SELECT a1.id, a1.new_value, a1.undoes_id
                FROM banking.adjustment a1
                WHERE a1.transaction_id = te.id AND a1.field_name = 'category'
                ORDER BY a1.created_at DESC, a1.id DESC
                LIMIT 1
            ) adj_cat ON true
            LEFT JOIN LATERAL (
                SELECT a2.id, a2.new_value, a2.undoes_id
                FROM banking.adjustment a2
                WHERE a2.transaction_id = te.id AND a2.field_name = 'essentiality'
                ORDER BY a2.created_at DESC, a2.id DESC
                LIMIT 1
            ) adj_ess ON true
            LEFT JOIN LATERAL (
                SELECT a3.id, a3.new_value, a3.undoes_id
                FROM banking.adjustment a3
                WHERE a3.transaction_id = te.id AND a3.field_name = 'brand'
                ORDER BY a3.created_at DESC, a3.id DESC
                LIMIT 1
            ) adj_brand ON true
            WHERE te.household_id = @HouseholdId
              AND te.effective_kind IN ('expense', 'refund', 'income')
            ORDER BY te.occurred_on DESC, te.id DESC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();

        return GroupRepeatedManualCorrections(rows, effectiveMin);
    }

    internal static IReadOnlyList<RepeatedManualCorrectionCandidate> GroupRepeatedManualCorrections(
        IReadOnlyList<ManualCorrectionSourceRow> allTransactions,
        int minOccurrences)
    {
        var effectiveMin = Math.Max(2, minOccurrences);

        var normalizedAll = allTransactions
            .Select(r => (
                Row: r,
                NormalizedCnpj: MerchantNormalizer.NormalizeCnpj(r.MerchantCnpj),
                NormalizedMerchant: MerchantNormalizer.NormalizeDescription(r.OriginalDescription)))
            .Where(x => x.NormalizedCnpj is not null || !string.IsNullOrWhiteSpace(x.NormalizedMerchant))
            .ToList();

        var totalByCnpj = new Dictionary<string, int>(StringComparer.Ordinal);
        var totalByMerchant = new Dictionary<string, int>(StringComparer.Ordinal);

        foreach (var item in normalizedAll)
        {
            if (item.NormalizedCnpj is not null)
            {
                totalByCnpj[item.NormalizedCnpj] = totalByCnpj.GetValueOrDefault(item.NormalizedCnpj) + 1;
            }

            if (!string.IsNullOrWhiteSpace(item.NormalizedMerchant))
            {
                totalByMerchant[item.NormalizedMerchant] = totalByMerchant.GetValueOrDefault(item.NormalizedMerchant) + 1;
            }
        }

        var manualAdjusted = normalizedAll
            .Where(x => x.Row.HasActiveClassificationAdjustment &&
                        (x.Row.EffectiveCategory is not null ||
                         x.Row.EffectiveEssentiality is not null ||
                         !string.IsNullOrWhiteSpace(x.Row.EffectiveBrand)))
            .ToList();

        var grouped = manualAdjusted.GroupBy(x => (
            TargetKey: x.NormalizedCnpj is not null ? $"cnpj:{x.NormalizedCnpj}" : $"merchant:{x.NormalizedMerchant}",
            Category: x.Row.EffectiveCategory ?? string.Empty,
            Essentiality: x.Row.EffectiveEssentiality ?? string.Empty,
            Brand: x.Row.EffectiveBrand?.Trim() ?? string.Empty));

        var results = new List<RepeatedManualCorrectionCandidate>();

        foreach (var group in grouped)
        {
            var distinctTxs = group
                .DistinctBy(x => x.Row.TransactionId)
                .ToList();

            if (distinctTxs.Count < effectiveMin)
            {
                continue;
            }

            var sample = distinctTxs[0];
            var matchCnpj = sample.NormalizedCnpj;
            var merchantNorm = distinctTxs
                .Select(x => x.NormalizedMerchant)
                .FirstOrDefault(m => !string.IsNullOrWhiteSpace(m)) ?? string.Empty;

            var matchingCount = matchCnpj is not null
                ? totalByCnpj.GetValueOrDefault(matchCnpj, distinctTxs.Count)
                : totalByMerchant.GetValueOrDefault(merchantNorm, distinctTxs.Count);

            results.Add(new RepeatedManualCorrectionCandidate(
                matchCnpj,
                merchantNorm,
                sample.Row.OriginalDescription,
                string.IsNullOrEmpty(group.Key.Category) ? null : group.Key.Category,
                string.IsNullOrEmpty(group.Key.Essentiality) ? null : group.Key.Essentiality,
                string.IsNullOrEmpty(group.Key.Brand) ? null : group.Key.Brand,
                distinctTxs.Count,
                matchingCount,
                distinctTxs.Select(x => x.Row.TransactionId).Take(5).ToList()));
        }

        return results
            .OrderByDescending(r => r.ManualCorrectionsCount)
            .ThenByDescending(r => r.MatchingTransactionsCount)
            .ThenBy(r => r.MerchantNormalized, StringComparer.Ordinal)
            .ToList();
    }

    public async Task<(bool Ok, string? Error, IrpfDossierResponse? Data)> GetIrpfDossierAsync(
        Guid householdId,
        int? year,
        CancellationToken cancellationToken)
    {
        var effectiveYear = year ?? DateParser.TodayInTimeZone(_instanceTimeZone).Year;
        if (effectiveYear is < 1900 or > 2100)
        {
            return (false, "Ano-calendário inválido; informe um ano entre 1900 e 2100.", null);
        }

        var yearStart = new DateOnly(effectiveYear, 1, 1);
        var yearEndExclusive = new DateOnly(effectiveYear + 1, 1, 1);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var txs = (await connection.QueryAsync<IrpfSourceTransactionRow>(new CommandDefinition(
            """
            SELECT
                te.id AS TransactionId,
                te.account_id AS AccountId,
                te.account_name AS AccountName,
                te.institution_name AS InstitutionName,
                te.occurred_on AS OccurredOn,
                te.effective_description AS Description,
                te.merchant_cnpj AS MerchantCnpj,
                te.amount_cents AS AmountCents,
                te.effective_kind AS EffectiveKind,
                te.effective_category AS EffectiveCategory
            FROM banking.transaction_effective te
            WHERE te.household_id = @HouseholdId
              AND te.occurred_on >= @From
              AND te.occurred_on < @ToExclusive
              AND te.effective_kind = 'expense'
              AND te.amount_cents < 0
            ORDER BY te.occurred_on ASC, te.id ASC
            """,
            new
            {
                HouseholdId = householdId,
                From = yearStart,
                ToExclusive = yearEndExclusive
            },
            cancellationToken: cancellationToken))).ToList();

        var marks = (await connection.QueryAsync<IrpfDeductionMarkRow>(new CommandDefinition(
            """
            SELECT
                transaction_id AS TransactionId,
                is_deductible AS IsDeductible,
                deduction_category AS DeductionCategory,
                beneficiary_kind AS BeneficiaryKind,
                has_receipt AS HasReceipt,
                notes AS Notes
            FROM banking.irpf_deduction
            WHERE household_id = @HouseholdId
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToDictionary(m => m.TransactionId);

        var dossier = BuildIrpfDossier(effectiveYear, txs, marks);
        return (true, null, dossier);
    }

    public async Task<(int StatusCode, string? Error, string? ErrorCode, IrpfDossierItemDto? Data)> UpsertIrpfDeductionAsync(
        Guid householdId,
        Guid transactionId,
        UpsertIrpfDeductionRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null || transactionId == Guid.Empty)
        {
            return (400, "Informe os dados da marcação de dedutibilidade IRPF.", "invalid_irpf_deduction", null);
        }

        var category = request.DeductionCategory?.Trim().ToLowerInvariant();
        if (category is not ("health" or "education"))
        {
            return (400, "Categoria de dedução inválida; use 'health' ou 'education'.", "invalid_irpf_deduction", null);
        }

        var beneficiary = string.IsNullOrWhiteSpace(request.BeneficiaryKind)
            ? "titular"
            : request.BeneficiaryKind.Trim().ToLowerInvariant();
        if (beneficiary is not ("titular" or "dependent"))
        {
            return (400, "Beneficiário inválido; use 'titular' ou 'dependent'.", "invalid_irpf_deduction", null);
        }

        var notes = string.IsNullOrWhiteSpace(request.Notes) ? null : request.Notes.Trim();
        if (notes is { Length: > 500 })
        {
            return (400, "As observações devem ter no máximo 500 caracteres.", "invalid_irpf_deduction", null);
        }

        var hasReceipt = request.HasReceipt ?? false;

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var tx = await connection.QuerySingleOrDefaultAsync<IrpfSourceTransactionRow>(new CommandDefinition(
            """
            SELECT
                te.id AS TransactionId,
                te.account_id AS AccountId,
                te.account_name AS AccountName,
                te.institution_name AS InstitutionName,
                te.occurred_on AS OccurredOn,
                te.effective_description AS Description,
                te.merchant_cnpj AS MerchantCnpj,
                te.amount_cents AS AmountCents,
                te.effective_kind AS EffectiveKind,
                te.effective_category AS EffectiveCategory
            FROM banking.transaction_effective te
            WHERE te.household_id = @HouseholdId
              AND te.id = @TransactionId
            """,
            new { HouseholdId = householdId, TransactionId = transactionId },
            cancellationToken: cancellationToken));

        if (tx is null)
        {
            return (404, "Transação não encontrada.", "transaction_not_found", null);
        }

        if (!string.Equals(tx.EffectiveKind, "expense", StringComparison.Ordinal) || tx.AmountCents >= 0)
        {
            return (400, "Apenas despesas efetivas podem ser marcadas no dossiê de dedutibilidade IRPF.", "invalid_irpf_deduction", null);
        }

        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO banking.irpf_deduction (
                transaction_id,
                household_id,
                is_deductible,
                deduction_category,
                beneficiary_kind,
                has_receipt,
                notes,
                updated_at
            )
            VALUES (
                @TransactionId,
                @HouseholdId,
                @IsDeductible,
                @DeductionCategory,
                @BeneficiaryKind,
                @HasReceipt,
                @Notes,
                now()
            )
            ON CONFLICT (transaction_id) DO UPDATE
            SET is_deductible = EXCLUDED.is_deductible,
                deduction_category = EXCLUDED.deduction_category,
                beneficiary_kind = EXCLUDED.beneficiary_kind,
                has_receipt = EXCLUDED.has_receipt,
                notes = EXCLUDED.notes,
                updated_at = now()
            WHERE banking.irpf_deduction.household_id = @HouseholdId
            """,
            new
            {
                TransactionId = transactionId,
                HouseholdId = householdId,
                request.IsDeductible,
                DeductionCategory = category,
                BeneficiaryKind = beneficiary,
                HasReceipt = hasReceipt,
                Notes = notes
            },
            cancellationToken: cancellationToken));

        var mark = new IrpfDeductionMarkRow(
            transactionId,
            request.IsDeductible,
            category,
            beneficiary,
            hasReceipt,
            notes);

        var item = ClassifyIrpfTransaction(tx, mark)!;
        return (200, null, null, item);
    }

    public async Task<bool> DeleteIrpfDeductionAsync(
        Guid householdId,
        Guid transactionId,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var affected = await connection.ExecuteAsync(new CommandDefinition(
            """
            DELETE FROM banking.irpf_deduction
            WHERE transaction_id = @TransactionId
              AND household_id = @HouseholdId
            """,
            new { TransactionId = transactionId, HouseholdId = householdId },
            cancellationToken: cancellationToken));

        return affected > 0;
    }

    public async Task<(bool Ok, string? Error, byte[]? Bytes, string FileName)> ExportIrpfJsonAsync(
        Guid householdId,
        int? year,
        CancellationToken cancellationToken)
    {
        var (ok, error, dossier) = await GetIrpfDossierAsync(householdId, year, cancellationToken);
        if (!ok || dossier is null)
        {
            return (false, error, null, string.Empty);
        }

        var bytes = JsonSerializer.SerializeToUtf8Bytes(dossier, DossierJsonOptions);
        return (true, null, bytes, $"granapaca-dossie-irpf-{dossier.Year}.json");
    }

    public async Task<(bool Ok, string? Error, byte[]? Bytes, string FileName)> ExportIrpfCsvAsync(
        Guid householdId,
        int? year,
        CancellationToken cancellationToken)
    {
        var (ok, error, dossier) = await GetIrpfDossierAsync(householdId, year, cancellationToken);
        if (!ok || dossier is null)
        {
            return (false, error, null, string.Empty);
        }

        var bytes = BuildIrpfCsvBytes(dossier);
        return (true, null, bytes, $"granapaca-dossie-irpf-{dossier.Year}.csv");
    }

    public async Task<(bool Ok, string? Error, string? Html)> ExportIrpfHtmlAsync(
        Guid householdId,
        int? year,
        CancellationToken cancellationToken)
    {
        var (ok, error, dossier) = await GetIrpfDossierAsync(householdId, year, cancellationToken);
        if (!ok || dossier is null)
        {
            return (false, error, null);
        }

        var generatedAt = TimeZoneInfo.ConvertTime(DateTimeOffset.UtcNow, _instanceTimeZone)
            .ToString("dd/MM/yyyy 'às' HH:mm", CultureInfo.InvariantCulture);

        var html = BuildIrpfHtml(dossier, generatedAt);
        return (true, null, html);
    }

    internal static IrpfDossierResponse BuildIrpfDossier(
        int year,
        IReadOnlyList<IrpfSourceTransactionRow> transactions,
        IReadOnlyDictionary<Guid, IrpfDeductionMarkRow> marksByTransactionId)
    {
        var confirmed = new List<IrpfDossierItemDto>();
        var probable = new List<IrpfDossierItemDto>();
        var reviewNeeded = new List<IrpfDossierItemDto>();
        var excluded = new List<IrpfDossierItemDto>();

        foreach (var tx in transactions)
        {
            marksByTransactionId.TryGetValue(tx.TransactionId, out var mark);
            var classified = ClassifyIrpfTransaction(tx, mark);
            if (classified is null)
            {
                continue;
            }

            switch (classified.EligibilityStatus)
            {
                case "confirmed":
                    confirmed.Add(classified);
                    break;
                case "suggested_probable":
                    probable.Add(classified);
                    break;
                case "suggested_review_needed":
                    reviewNeeded.Add(classified);
                    break;
                case "excluded":
                    excluded.Add(classified);
                    break;
            }
        }

        long confirmedHealth = confirmed
            .Where(i => i.DeductionCategory == "health")
            .Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
        long confirmedEducation = confirmed
            .Where(i => i.DeductionCategory == "education")
            .Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
        long probableHealth = probable
            .Where(i => i.DeductionCategory == "health")
            .Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
        long probableEducation = probable
            .Where(i => i.DeductionCategory == "education")
            .Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
        long reviewTotal = reviewNeeded.Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
        long excludedTotal = excluded.Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));

        var activeCandidates = confirmed.Concat(probable).Concat(reviewNeeded).ToList();
        var missingReceiptCount = activeCandidates.Count(i => !i.HasReceipt);
        var missingCnpjCount = activeCandidates.Count(i => string.IsNullOrWhiteSpace(i.MerchantCnpj));

        var providerGroups = activeCandidates
            .GroupBy(i => (
                i.DeductionCategory,
                Cnpj: i.MerchantCnpj ?? string.Empty,
                MerchantKey: string.IsNullOrWhiteSpace(i.MerchantCnpj) ? i.MerchantNormalized : i.MerchantCnpj))
            .Select(g =>
            {
                var items = g.ToList();
                var sample = items[0];
                var totalCents = items.Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
                var groupConfirmed = items
                    .Where(i => i.EligibilityStatus == "confirmed")
                    .Aggregate(0L, (acc, i) => SafeAdd(acc, i.AmountCents));
                var groupPending = SafeAdd(totalCents, -groupConfirmed);

                return new IrpfProviderGroupDto(
                    g.Key.DeductionCategory,
                    GetIrpfCategoryLabel(g.Key.DeductionCategory),
                    string.IsNullOrEmpty(g.Key.Cnpj) ? null : g.Key.Cnpj,
                    sample.Description,
                    sample.MerchantNormalized,
                    items.Count,
                    totalCents,
                    groupConfirmed,
                    Math.Max(0L, groupPending),
                    string.IsNullOrEmpty(g.Key.Cnpj),
                    items.Count(i => !i.HasReceipt));
            })
            .OrderByDescending(g => g.ConfirmedCents)
            .ThenByDescending(g => g.TotalCents)
            .ThenBy(g => g.MerchantNormalized, StringComparer.Ordinal)
            .ToList();

        const string capNote =
            "Despesas médicas comprovadas não possuem teto legal de dedução, mas exigem nota fiscal/recibo com CPF/CNPJ do prestador. " +
            "Despesas com instrução formal possuem limite anual legal por beneficiário na declaração completa do IRPF.";

        return new IrpfDossierResponse(
            year,
            confirmedHealth,
            confirmedEducation,
            SafeAdd(confirmedHealth, confirmedEducation),
            probableHealth,
            probableEducation,
            SafeAdd(probableHealth, probableEducation),
            reviewTotal,
            excludedTotal,
            missingReceiptCount,
            missingCnpjCount,
            capNote,
            confirmed,
            probable,
            reviewNeeded,
            excluded,
            providerGroups);
    }

    internal static IrpfDossierItemDto? ClassifyIrpfTransaction(
        IrpfSourceTransactionRow tx,
        IrpfDeductionMarkRow? manualMark)
    {
        if (!string.Equals(tx.EffectiveKind, "expense", StringComparison.Ordinal) || tx.AmountCents >= 0)
        {
            return null;
        }

        var merchantNorm = MerchantNormalizer.NormalizeDescription(tx.Description);
        var normalizedCnpj = MerchantNormalizer.NormalizeCnpj(tx.MerchantCnpj);
        var amountCents = SafeAbs(tx.AmountCents);

        if (manualMark is not null)
        {
            var status = manualMark.IsDeductible ? "confirmed" : "excluded";
            var guidance = manualMark.IsDeductible
                ? (manualMark.HasReceipt
                    ? "Dedução confirmada manualmente com comprovante fiscal registrado."
                    : "Dedução confirmada manualmente; lembre-se de guardar o recibo/nota fiscal com CNPJ ou CPF do prestador.")
                : "Descartada manualmente do dossiê de deduções do IRPF.";

            return new IrpfDossierItemDto(
                tx.TransactionId,
                tx.AccountId,
                tx.AccountName,
                tx.InstitutionName,
                tx.OccurredOn,
                tx.Description,
                merchantNorm,
                normalizedCnpj,
                amountCents,
                manualMark.DeductionCategory,
                GetIrpfCategoryLabel(manualMark.DeductionCategory),
                manualMark.BeneficiaryKind,
                status,
                manualMark.HasReceipt,
                IsManualOverride: true,
                manualMark.Notes,
                guidance);
        }

        string? detectedCategory = null;
        string? detectedStatus = null;
        string? guidanceNote = null;

        if (HealthReviewKeywords.Any(kw => merchantNorm.Contains(kw, StringComparison.Ordinal)))
        {
            detectedCategory = "health";
            detectedStatus = "suggested_review_needed";
            guidanceNote = "Farmácias, óticas e academias em regra não são dedutíveis no IRPF (salvo medicamentos integrados a conta hospitalar). Revise antes de incluir.";
        }
        else if (EducationReviewKeywords.Any(kw => merchantNorm.Contains(kw, StringComparison.Ordinal)))
        {
            detectedCategory = "education";
            detectedStatus = "suggested_review_needed";
            guidanceNote = "Livros, papelaria, idiomas e cursos livres em regra não entram como instrução formal dedutível no IRPF. Revise o comprovante.";
        }
        else if (string.Equals(tx.EffectiveCategory, "health", StringComparison.Ordinal) ||
                 HealthProbableKeywords.Any(kw => merchantNorm.Contains(kw, StringComparison.Ordinal)))
        {
            detectedCategory = "health";
            detectedStatus = "suggested_probable";
            guidanceNote = "Despesa de saúde potencialmente dedutível; confirme o CNPJ/CPF do prestador e a nota fiscal ou informe de reembolso.";
        }
        else if (string.Equals(tx.EffectiveCategory, "education", StringComparison.Ordinal) ||
                 EducationProbableKeywords.Any(kw => merchantNorm.Contains(kw, StringComparison.Ordinal)))
        {
            detectedCategory = "education";
            detectedStatus = "suggested_probable";
            guidanceNote = "Despesa de educação formal potencialmente dedutível (ensino infantil, fundamental, médio, técnico ou superior); confirme a nota fiscal.";
        }

        if (detectedCategory is null || detectedStatus is null || guidanceNote is null)
        {
            return null;
        }

        return new IrpfDossierItemDto(
            tx.TransactionId,
            tx.AccountId,
            tx.AccountName,
            tx.InstitutionName,
            tx.OccurredOn,
            tx.Description,
            merchantNorm,
            normalizedCnpj,
            amountCents,
            detectedCategory,
            GetIrpfCategoryLabel(detectedCategory),
            "titular",
            detectedStatus,
            HasReceipt: false,
            IsManualOverride: false,
            Notes: null,
            guidanceNote);
    }

    internal static byte[] BuildIrpfCsvBytes(IrpfDossierResponse dossier)
    {
        var sb = new StringBuilder(4096);
        sb.Append(IrpfCsvHeader);
        sb.Append("\r\n");

        var allItems = dossier.ConfirmedItems
            .Concat(dossier.SuggestedProbableItems)
            .Concat(dossier.SuggestedReviewNeededItems)
            .Concat(dossier.ExcludedItems)
            .OrderBy(i => i.OccurredOn)
            .ThenBy(i => i.TransactionId)
            .ToList();

        foreach (var item in allItems)
        {
            var textFields = new[]
            {
                item.OccurredOn.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture),
                item.Description,
                item.MerchantCnpj ?? string.Empty,
                item.AccountName,
                item.InstitutionName,
                item.DeductionCategoryLabel,
                item.BeneficiaryKind == "dependent" ? "Dependente" : "Titular",
                GetIrpfStatusLabel(item.EligibilityStatus),
                item.HasReceipt ? "Sim" : "Não",
                item.Notes ?? string.Empty
            };

            for (var i = 0; i < textFields.Length; i++)
            {
                if (i > 0)
                {
                    sb.Append(';');
                }

                sb.Append(BankingExportService.EscapeCsvTextField(textFields[i]));
            }

            sb.Append(';');
            sb.Append(BankingExportService.EscapeCsvField(MoneyConverter.FormatCsvBrl(item.AmountCents)));
            sb.Append("\r\n");
        }

        var preamble = Utf8WithBom.GetPreamble();
        var body = Utf8WithBom.GetBytes(sb.ToString());
        var payload = new byte[preamble.Length + body.Length];
        Buffer.BlockCopy(preamble, 0, payload, 0, preamble.Length);
        Buffer.BlockCopy(body, 0, payload, preamble.Length, body.Length);
        return payload;
    }

    internal static string BuildIrpfHtml(IrpfDossierResponse dossier, string generatedAt)
    {
        var sb = new StringBuilder(8192);
        sb.Append("""
            <!DOCTYPE html>
            <html lang="pt-BR">
            <head>
              <meta charset="utf-8" />
              <meta name="viewport" content="width=device-width, initial-scale=1" />
            """);
        sb.Append($"  <meta http-equiv=\"Content-Security-Policy\" content=\"{BankingExportService.ExportHtmlMetaCsp}\">\n");
        sb.Append($"  <title>GranaPaCá — Dossiê IRPF {dossier.Year}</title>\n");
        sb.Append("""
              <style>
                body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #FAF7F2; color: #1F1B18; margin: 0; padding: 32px 24px; line-height: 1.45; }
                .container { max-width: 980px; margin: 0 auto; }
                header { border-bottom: 2px solid #A0521A; padding-bottom: 12px; margin-bottom: 20px; }
                h1 { margin: 0; font-size: 24px; }
                h2 { margin: 24px 0 10px; font-size: 16px; color: #A0521A; text-transform: uppercase; }
                .subtitle, .note { font-size: 13px; color: #6E655E; }
                .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 12px; margin-bottom: 16px; }
                .card { background: #FFFFFF; border: 1px solid #E6DDD2; border-radius: 10px; padding: 14px; }
                .card-label { font-size: 12px; color: #6E655E; }
                .card-value { font-size: 19px; font-weight: 700; font-variant-numeric: tabular-nums; }
                table { width: 100%; border-collapse: collapse; background: #FFFFFF; border: 1px solid #E6DDD2; font-size: 13px; margin-bottom: 16px; }
                th, td { padding: 8px 10px; border-bottom: 1px solid #E6DDD2; text-align: left; vertical-align: top; }
                th { background: #F4EDE4; color: #6E655E; font-size: 12px; }
                .num { text-align: right; font-variant-numeric: tabular-nums; white-space: nowrap; }
                @media print { body { background: #FFFFFF; padding: 0; } }
              </style>
            </head>
            <body>
              <div class="container">
                <header>
            """);
        sb.Append($"      <h1>GranaPaCá — Dossiê Auxiliar IRPF ({dossier.Year})</h1>\n");
        sb.Append($"      <div class=\"subtitle\">Ano-calendário {dossier.Year} · Gerado em {Html(generatedAt)}</div>\n");
        sb.Append("    </header>\n");
        sb.Append($"    <p class=\"note\">{Html(dossier.EducationAnnualCapWarningNote)}</p>\n");

        sb.Append("    <div class=\"grid\">\n");
        AppendCard(sb, "Saúde confirmada", MoneyConverter.FormatBrl(dossier.ConfirmedHealthCents));
        AppendCard(sb, "Educação confirmada", MoneyConverter.FormatBrl(dossier.ConfirmedEducationCents));
        AppendCard(sb, "Sugestões prováveis", MoneyConverter.FormatBrl(dossier.SuggestedProbableTotalCents));
        AppendCard(sb, "Exigem revisão fiscal", MoneyConverter.FormatBrl(dossier.SuggestedReviewNeededCents));
        sb.Append("    </div>\n");

        sb.Append("    <h2>Resumo por prestador / estabelecimento</h2>\n");
        if (dossier.ProviderGroups.Count == 0)
        {
            sb.Append("    <p class=\"note\">Nenhuma despesa candidata encontrada para este ano-calendário.</p>\n");
        }
        else
        {
            sb.Append("    <table><thead><tr><th>Categoria</th><th>Prestador</th><th>CNPJ</th><th class=\"num\">Qtd.</th><th class=\"num\">Confirmado</th><th class=\"num\">Total</th></tr></thead><tbody>\n");
            foreach (var group in dossier.ProviderGroups)
            {
                sb.Append("      <tr>");
                sb.Append($"<td>{Html(group.DeductionCategoryLabel)}</td>");
                sb.Append($"<td>{Html(group.MerchantDisplayName)}</td>");
                sb.Append($"<td>{Html(group.MerchantCnpj ?? "Pendente")}</td>");
                sb.Append($"<td class=\"num\">{group.TransactionsCount}</td>");
                sb.Append($"<td class=\"num\">{Html(MoneyConverter.FormatBrl(group.ConfirmedCents))}</td>");
                sb.Append($"<td class=\"num\">{Html(MoneyConverter.FormatBrl(group.TotalCents))}</td>");
                sb.Append("</tr>\n");
            }

            sb.Append("    </tbody></table>\n");
        }

        AppendItemsSection(sb, "Itens confirmados para declaração", dossier.ConfirmedItems);
        AppendItemsSection(sb, "Sugestões prováveis (aguardando confirmação)", dossier.SuggestedProbableItems);
        AppendItemsSection(sb, "Itens que exigem revisão de comprovante fiscal", dossier.SuggestedReviewNeededItems);

        sb.Append("  </div>\n</body>\n</html>");
        return sb.ToString();
    }

    private static void AppendCard(StringBuilder sb, string label, string formattedValue)
    {
        sb.Append("      <div class=\"card\">");
        sb.Append($"<div class=\"card-label\">{Html(label)}</div>");
        sb.Append($"<div class=\"card-value\">{Html(formattedValue)}</div>");
        sb.Append("</div>\n");
    }

    private static void AppendItemsSection(StringBuilder sb, string heading, IReadOnlyList<IrpfDossierItemDto> items)
    {
        sb.Append($"    <h2>{Html(heading)}</h2>\n");
        if (items.Count == 0)
        {
            sb.Append("    <p class=\"note\">Nenhum lançamento nesta seção.</p>\n");
            return;
        }

        sb.Append("    <table><thead><tr><th>Data</th><th>Descrição</th><th>CNPJ</th><th>Categoria</th><th>Beneficiário</th><th>Comprovante</th><th>Observações</th><th class=\"num\">Valor</th></tr></thead><tbody>\n");
        foreach (var item in items)
        {
            sb.Append("      <tr>");
            sb.Append($"<td>{Html(item.OccurredOn.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture))}</td>");
            sb.Append($"<td>{Html(item.Description)}</td>");
            sb.Append($"<td>{Html(item.MerchantCnpj ?? "—")}</td>");
            sb.Append($"<td>{Html(item.DeductionCategoryLabel)}</td>");
            sb.Append($"<td>{Html(item.BeneficiaryKind == "dependent" ? "Dependente" : "Titular")}</td>");
            sb.Append($"<td>{Html(item.HasReceipt ? "Sim" : "Não")}</td>");
            sb.Append($"<td>{Html(item.Notes ?? string.Empty)}</td>");
            sb.Append($"<td class=\"num\">{Html(MoneyConverter.FormatBrl(item.AmountCents))}</td>");
            sb.Append("</tr>\n");
        }

        sb.Append("    </tbody></table>\n");
    }

    private static string GetIrpfCategoryLabel(string category) =>
        category == "education" ? "Educação" : "Saúde";

    private static string GetIrpfStatusLabel(string status) => status switch
    {
        "confirmed" => "Confirmado",
        "suggested_probable" => "Sugestão provável",
        "suggested_review_needed" => "Revisar comprovante",
        "excluded" => "Descartado",
        _ => status
    };

    private static string Html(string? text) =>
        string.IsNullOrEmpty(text) ? string.Empty : WebUtility.HtmlEncode(text);

    private static long SafeAbs(long value) =>
        value == long.MinValue ? long.MaxValue : Math.Abs(value);

    private static long SafeAdd(long a, long b)
    {
        try
        {
            return checked(a + b);
        }
        catch (OverflowException)
        {
            return b >= 0 ? long.MaxValue : long.MinValue;
        }
    }
}

internal sealed record ManualCorrectionSourceRow(
    Guid TransactionId,
    string OriginalDescription,
    string? MerchantCnpj,
    string? EffectiveCategory,
    string? EffectiveEssentiality,
    string? EffectiveBrand,
    bool HasActiveClassificationAdjustment);

internal sealed record IrpfSourceTransactionRow(
    Guid TransactionId,
    Guid AccountId,
    string AccountName,
    string InstitutionName,
    DateOnly OccurredOn,
    string Description,
    string? MerchantCnpj,
    long AmountCents,
    string EffectiveKind,
    string? EffectiveCategory);

internal sealed record IrpfDeductionMarkRow(
    Guid TransactionId,
    bool IsDeductible,
    string DeductionCategory,
    string BeneficiaryKind,
    bool HasReceipt,
    string? Notes);

internal sealed record IrpfDossierItemDto(
    Guid TransactionId,
    Guid AccountId,
    string AccountName,
    string InstitutionName,
    DateOnly OccurredOn,
    string Description,
    string MerchantNormalized,
    string? MerchantCnpj,
    long AmountCents,
    string DeductionCategory,
    string DeductionCategoryLabel,
    string BeneficiaryKind,
    string EligibilityStatus,
    bool HasReceipt,
    bool IsManualOverride,
    string? Notes,
    string GuidanceNote);

internal sealed record IrpfProviderGroupDto(
    string DeductionCategory,
    string DeductionCategoryLabel,
    string? MerchantCnpj,
    string MerchantDisplayName,
    string MerchantNormalized,
    int TransactionsCount,
    long TotalCents,
    long ConfirmedCents,
    long PendingReviewCents,
    bool MissingCnpj,
    int MissingReceiptCount);

internal sealed record IrpfDossierResponse(
    int Year,
    long ConfirmedHealthCents,
    long ConfirmedEducationCents,
    long ConfirmedTotalCents,
    long SuggestedProbableHealthCents,
    long SuggestedProbableEducationCents,
    long SuggestedProbableTotalCents,
    long SuggestedReviewNeededCents,
    long ExcludedCents,
    int MissingReceiptCount,
    int MissingCnpjCount,
    string EducationAnnualCapWarningNote,
    IReadOnlyList<IrpfDossierItemDto> ConfirmedItems,
    IReadOnlyList<IrpfDossierItemDto> SuggestedProbableItems,
    IReadOnlyList<IrpfDossierItemDto> SuggestedReviewNeededItems,
    IReadOnlyList<IrpfDossierItemDto> ExcludedItems,
    IReadOnlyList<IrpfProviderGroupDto> ProviderGroups);

internal sealed record UpsertIrpfDeductionRequest(
    bool IsDeductible,
    string? DeductionCategory,
    string? BeneficiaryKind,
    bool? HasReceipt,
    string? Notes);
