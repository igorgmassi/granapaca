using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Dapper;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Categorization.Contracts;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace GranaPaCa.Modules.Banking;

internal sealed partial class BankingCardsAndTransfersService(
    NpgsqlDataSource dataSource,
    IConfiguration configuration)
{
    private readonly TimeZoneInfo _instanceTimeZone = DateParser.ResolveInstanceTimeZone(configuration);

    public async Task<(int StatusCode, string? Error, CardProjectionResponse? Data)> GetCardProjectionAsync(
        Guid householdId,
        int? months,
        string? month,
        Guid? accountId,
        CancellationToken cancellationToken)
    {
        var effectiveMonths = months ?? 12;
        if (effectiveMonths is < 1 or > 12)
        {
            return (400, "O parâmetro months deve estar entre 1 e 12.", null);
        }

        if (accountId.HasValue && accountId.Value == Guid.Empty)
        {
            return (400, "Identificador de cartão inválido.", null);
        }

        var today = DateParser.TodayInTimeZone(_instanceTimeZone);
        if (!TryParseMonthOrCurrent(month, today, out var baseMonthStart))
        {
            return (400, "Mês inválido; use o formato YYYY-MM.", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var allCards = (await connection.QueryAsync<CardAccountInput>(new CommandDefinition(
            """
            SELECT
                a.id AS AccountId,
                a.name AS AccountName,
                c.institution_name AS InstitutionName,
                a.last_four_digits AS LastFourDigits,
                COALESCE(
                    (SELECT bs.balance_cents
                     FROM banking.balance_snapshot bs
                     WHERE bs.account_id = a.id
                     ORDER BY bs.captured_at DESC, bs.id DESC
                     LIMIT 1),
                    a.opening_balance_cents
                ) AS CurrentBalanceCents
            FROM banking.account a
            JOIN banking.connection c ON c.id = a.connection_id
            WHERE a.household_id = @HouseholdId
              AND a.kind = 'credit_card'
            ORDER BY a.created_at ASC, a.id ASC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();

        if (accountId.HasValue)
        {
            allCards = allCards.Where(c => c.AccountId == accountId.Value).ToList();
            if (allCards.Count == 0)
            {
                return (404, "Cartão de crédito não encontrado.", null);
            }
        }

        var incomeLookbackStart = baseMonthStart.AddMonths(-2);
        var incomeLookbackEnd = baseMonthStart.AddMonths(1);

        var monthlyIncomes = (await connection.QueryAsync<MonthlyIncomeRow>(new CommandDefinition(
            """
            SELECT
                EXTRACT(YEAR FROM occurred_on)::int AS Year,
                EXTRACT(MONTH FROM occurred_on)::int AS Month,
                COALESCE(SUM(amount_cents), 0)::bigint AS TotalIncomeCents
            FROM banking.transaction_effective
            WHERE household_id = @HouseholdId
              AND effective_kind = 'income'
              AND amount_cents > 0
              AND occurred_on >= @From
              AND occurred_on < @ToExclusive
            GROUP BY EXTRACT(YEAR FROM occurred_on), EXTRACT(MONTH FROM occurred_on)
            """,
            new
            {
                HouseholdId = householdId,
                From = incomeLookbackStart,
                ToExclusive = incomeLookbackEnd
            },
            cancellationToken: cancellationToken))).ToList();

        var estimatedMonthlyIncomeCents = ComputeEstimatedMonthlyIncome(monthlyIncomes.Select(m => m.TotalIncomeCents).ToList());

        var cardIds = allCards.Select(c => c.AccountId).ToArray();
        var bills = cardIds.Length == 0
            ? []
            : (await connection.QueryAsync<CardBillInput>(new CommandDefinition(
                """
                SELECT
                    cb.id AS BillId,
                    cb.account_id AS AccountId,
                    a.name AS AccountName,
                    cb.period_month AS PeriodMonth,
                    cb.closing_on AS ClosingOn,
                    cb.due_on AS DueOn,
                    cb.total_cents AS TotalCents,
                    cb.is_open AS IsOpen
                FROM banking.card_bill cb
                JOIN banking.account a ON a.id = cb.account_id
                WHERE cb.account_id = ANY(@CardIds)
                ORDER BY cb.period_month DESC, cb.closing_on DESC, cb.id ASC
                """,
                new { CardIds = cardIds },
                cancellationToken: cancellationToken))).ToList();

        var cardTransactions = cardIds.Length == 0
            ? []
            : (await connection.QueryAsync<CardTransactionInput>(new CommandDefinition(
                """
                SELECT
                    te.id AS TransactionId,
                    te.account_id AS AccountId,
                    te.occurred_on AS OccurredOn,
                    te.purchase_on AS PurchaseOn,
                    te.effective_description AS Description,
                    te.amount_cents AS AmountCents,
                    te.effective_kind AS EffectiveKind,
                    te.bill_id AS BillId,
                    te.installment_number AS InstallmentNumber,
                    te.installment_total AS InstallmentTotal
                FROM banking.transaction_effective te
                WHERE te.household_id = @HouseholdId
                  AND te.account_id = ANY(@CardIds)
                ORDER BY te.occurred_on ASC, te.id ASC
                """,
                new { HouseholdId = householdId, CardIds = cardIds },
                cancellationToken: cancellationToken))).ToList();

        var bankCardPayments = (await connection.QueryAsync<BankCardPaymentInput>(new CommandDefinition(
            """
            SELECT
                te.id AS TransactionId,
                te.occurred_on AS OccurredOn,
                te.amount_cents AS AmountCents
            FROM banking.transaction_effective te
            WHERE te.household_id = @HouseholdId
              AND te.account_kind <> 'credit_card'
              AND te.effective_kind = 'card_payment'
              AND te.amount_cents < 0
            ORDER BY te.occurred_on ASC, te.id ASC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();

        var referenceDate = ResolveCycleReferenceDate(baseMonthStart, today);
        var projection = BuildCardProjection(
            baseMonthStart,
            effectiveMonths,
            referenceDate,
            estimatedMonthlyIncomeCents,
            allCards,
            bills,
            cardTransactions,
            bankCardPayments);

        return (200, null, projection);
    }

    public async Task<(bool Ok, string? Error, InternalTransfersOverviewResponse? Data)> GetTransfersOverviewAsync(
        Guid householdId,
        string? from,
        string? to,
        CancellationToken cancellationToken)
    {
        DateOnly? fromDate = null;
        if (!string.IsNullOrWhiteSpace(from))
        {
            if (!DateOnly.TryParseExact(from.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedFrom))
            {
                return (false, "Data inicial inválida; use o formato YYYY-MM-DD.", null);
            }

            fromDate = parsedFrom;
        }

        DateOnly? toDate = null;
        if (!string.IsNullOrWhiteSpace(to))
        {
            if (!DateOnly.TryParseExact(to.Trim(), "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedTo))
            {
                return (false, "Data final inválida; use o formato YYYY-MM-DD.", null);
            }

            toDate = parsedTo;
        }

        if (fromDate.HasValue && toDate.HasValue && fromDate.Value > toDate.Value)
        {
            return (false, "A data inicial não pode ser posterior à data final.", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var overview = await LoadTransfersOverviewCoreAsync(connection, householdId, fromDate, toDate, cancellationToken);
        return (true, null, overview);
    }

    public async Task<DetectTransfersResponse> DetectTransfersAsync(
        Guid householdId,
        BankingSyncService syncService,
        CancellationToken cancellationToken)
    {
        var (_, newlyLinked) = await syncService.DetectAndLinkTransfersAsync(householdId, cancellationToken);
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var overview = await LoadTransfersOverviewCoreAsync(connection, householdId, null, null, cancellationToken);
        return new DetectTransfersResponse(newlyLinked, overview.LinkedCount, overview.CandidatesCount);
    }

    public async Task<(int StatusCode, string? Error, string? ErrorCode, LinkedTransferPairDto? Data)> CreateTransferLinkAsync(
        Guid householdId,
        CreateTransferLinkRequest? request,
        BankingSyncService syncService,
        CancellationToken cancellationToken)
    {
        if (request is null ||
            request.OutflowTransactionId == Guid.Empty ||
            request.InflowTransactionId == Guid.Empty)
        {
            return (400, "Informe outflowTransactionId e inflowTransactionId válidos.", "invalid_transfer_link", null);
        }

        if (request.OutflowTransactionId == request.InflowTransactionId)
        {
            return (400, "As transações de saída e entrada devem ser distintas.", "invalid_transfer_link", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var txs = (await connection.QueryAsync<TransferTxRow>(new CommandDefinition(
            """
            SELECT
                id AS TransactionId,
                account_id AS AccountId,
                account_name AS AccountName,
                account_kind AS AccountKind,
                institution_name AS InstitutionName,
                occurred_on AS OccurredOn,
                effective_description AS Description,
                amount_cents AS AmountCents,
                effective_kind AS EffectiveKind,
                classified_kind AS ClassifiedKind
            FROM banking.transaction_effective
            WHERE household_id = @HouseholdId
              AND id = ANY(@Ids)
            """,
            new
            {
                HouseholdId = householdId,
                Ids = new[] { request.OutflowTransactionId, request.InflowTransactionId }
            },
            cancellationToken: cancellationToken))).ToDictionary(t => t.TransactionId);

        if (!txs.TryGetValue(request.OutflowTransactionId, out var outTx) ||
            !txs.TryGetValue(request.InflowTransactionId, out var inTx))
        {
            return (404, "Uma ou ambas as transações não foram encontradas.", "transaction_not_found", null);
        }

        if (outTx.AccountId == inTx.AccountId)
        {
            return (400, "A transferência interna exige duas contas distintas da família.", "invalid_transfer_link", null);
        }

        if (string.Equals(outTx.AccountKind, "credit_card", StringComparison.Ordinal) ||
            string.Equals(inTx.AccountKind, "credit_card", StringComparison.Ordinal))
        {
            return (400, "Compras ou créditos de cartão de crédito não podem ser vinculados como transferência entre contas.", "invalid_transfer_link", null);
        }

        if (outTx.AmountCents >= 0 || outTx.AmountCents == long.MinValue || inTx.AmountCents != -outTx.AmountCents)
        {
            return (400, "A transação de saída deve ser negativa e a de entrada deve ter exatamente o mesmo valor positivo em centavos.", "invalid_transfer_link", null);
        }

        var existingConflict = await connection.QuerySingleOrDefaultAsync<Guid?>(new CommandDefinition(
            """
            SELECT id
            FROM banking.transfer_link
            WHERE household_id = @HouseholdId
              AND is_active = true
              AND (
                  outflow_transaction_id IN (@OutId, @InId)
                  OR inflow_transaction_id IN (@OutId, @InId)
              )
            LIMIT 1
            """,
            new
            {
                HouseholdId = householdId,
                OutId = outTx.TransactionId,
                InId = inTx.TransactionId
            },
            cancellationToken: cancellationToken));

        if (existingConflict.HasValue)
        {
            return (409, "Uma das transações já possui vínculo ativo de transferência interna.", "transfer_already_linked", null);
        }

        var linkId = Guid.CreateVersion7();
        DateTimeOffset linkedAt;

        try
        {
            await using var dbTx = await connection.BeginTransactionAsync(cancellationToken);

            linkedAt = await connection.ExecuteScalarAsync<DateTimeOffset>(new CommandDefinition(
                """
                INSERT INTO banking.transfer_link (
                    id,
                    household_id,
                    outflow_transaction_id,
                    inflow_transaction_id,
                    is_active
                )
                VALUES (
                    @Id,
                    @HouseholdId,
                    @OutflowId,
                    @InflowId,
                    true
                )
                RETURNING linked_at
                """,
                new
                {
                    Id = linkId,
                    HouseholdId = householdId,
                    OutflowId = outTx.TransactionId,
                    InflowId = inTx.TransactionId
                },
                transaction: dbTx,
                cancellationToken: cancellationToken));

            await connection.ExecuteAsync(new CommandDefinition(
                """
                UPDATE banking.transaction
                SET updated_at = now()
                WHERE household_id = @HouseholdId
                  AND id IN (@OutflowId, @InflowId)
                """,
                new
                {
                    HouseholdId = householdId,
                    OutflowId = outTx.TransactionId,
                    InflowId = inTx.TransactionId
                },
                transaction: dbTx,
                cancellationToken: cancellationToken));

            await dbTx.CommitAsync(cancellationToken);
        }
        catch (PostgresException pgEx) when (pgEx.SqlState == PostgresErrorCodes.UniqueViolation)
        {
            return (409, "Uma das transações já possui vínculo ativo de transferência interna.", "transfer_already_linked", null);
        }

        await syncService.ReclassifyHouseholdAsync(householdId, cancellationToken);

        var dto = new LinkedTransferPairDto(
            linkId,
            linkedAt,
            inTx.AmountCents,
            MapLeg(outTx),
            MapLeg(inTx));

        return (201, null, null, dto);
    }

    public async Task<bool> DeleteTransferLinkAsync(
        Guid householdId,
        Guid linkId,
        BankingSyncService syncService,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await using var dbTx = await connection.BeginTransactionAsync(cancellationToken);

        var existing = await connection.QuerySingleOrDefaultAsync<ActiveLinkRow>(new CommandDefinition(
            """
            UPDATE banking.transfer_link
            SET is_active = false
            WHERE id = @LinkId
              AND household_id = @HouseholdId
              AND is_active = true
            RETURNING
                id AS LinkId,
                linked_at AS LinkedAt,
                outflow_transaction_id AS OutflowTransactionId,
                inflow_transaction_id AS InflowTransactionId
            """,
            new { LinkId = linkId, HouseholdId = householdId },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        if (existing is null)
        {
            await dbTx.RollbackAsync(cancellationToken);
            return false;
        }

        await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE banking.transaction
            SET updated_at = now()
            WHERE household_id = @HouseholdId
              AND id IN (@OutflowId, @InflowId)
            """,
            new
            {
                HouseholdId = householdId,
                OutflowId = existing.OutflowTransactionId,
                InflowId = existing.InflowTransactionId
            },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        await dbTx.CommitAsync(cancellationToken);

        await syncService.ReclassifyHouseholdAsync(householdId, cancellationToken);
        return true;
    }

    public async Task<(int StatusCode, string? Error, string? ErrorCode, MarkOwnTransferResponse? Data)> MarkOwnTransferAsync(
        Guid householdId,
        MarkOwnTransferRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null || request.TransactionId == Guid.Empty)
        {
            return (400, "Informe um transactionId válido.", "invalid_transfer_mark", null);
        }

        var reason = string.IsNullOrWhiteSpace(request.Reason)
            ? (request.IsOwnTransfer ? "Marcada como transferência entre contas próprias." : "Desmarcada como transferência entre contas próprias.")
            : request.Reason.Trim();

        if (reason.Length > 500)
        {
            return (400, "O motivo deve ter no máximo 500 caracteres.", "invalid_transfer_mark", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);

        var tx = await connection.QuerySingleOrDefaultAsync<TransferTxRow>(new CommandDefinition(
            """
            SELECT
                id AS TransactionId,
                account_id AS AccountId,
                account_name AS AccountName,
                account_kind AS AccountKind,
                institution_name AS InstitutionName,
                occurred_on AS OccurredOn,
                effective_description AS Description,
                amount_cents AS AmountCents,
                effective_kind AS EffectiveKind,
                classified_kind AS ClassifiedKind
            FROM banking.transaction_effective
            WHERE household_id = @HouseholdId
              AND id = @TransactionId
            """,
            new { HouseholdId = householdId, request.TransactionId },
            cancellationToken: cancellationToken));

        if (tx is null)
        {
            return (404, "Transação não encontrada.", "transaction_not_found", null);
        }

        if (string.Equals(tx.AccountKind, "credit_card", StringComparison.Ordinal))
        {
            return (400, "Lançamentos de cartão de crédito não podem ser marcados como transferência entre contas próprias.", "invalid_transfer_mark", null);
        }

        if (!request.IsOwnTransfer)
        {
            var hasActiveLink = await connection.QuerySingleOrDefaultAsync<Guid?>(new CommandDefinition(
                """
                SELECT id
                FROM banking.transfer_link
                WHERE household_id = @HouseholdId
                  AND is_active = true
                  AND (outflow_transaction_id = @TransactionId OR inflow_transaction_id = @TransactionId)
                LIMIT 1
                """,
                new { HouseholdId = householdId, request.TransactionId },
                cancellationToken: cancellationToken));

            if (hasActiveLink.HasValue)
            {
                return (400, "Esta transação faz parte de um vínculo ativo de transferência; remova o vínculo antes de desmarcá-la.", "invalid_transfer_mark", null);
            }
        }

        var targetKind = request.IsOwnTransfer
            ? "own_transfer"
            : (!string.IsNullOrWhiteSpace(tx.ClassifiedKind) && !string.Equals(tx.ClassifiedKind, "own_transfer", StringComparison.Ordinal)
                ? tx.ClassifiedKind
                : (tx.AmountCents < 0 ? "expense" : "income"));

        var adjustmentId = Guid.CreateVersion7();

        await using var dbTx = await connection.BeginTransactionAsync(cancellationToken);

        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO banking.adjustment (
                id,
                transaction_id,
                field_name,
                old_value,
                new_value,
                reason
            )
            VALUES (
                @Id,
                @TransactionId,
                'kind',
                @OldValue,
                @NewValue,
                @Reason
            )
            """,
            new
            {
                Id = adjustmentId,
                tx.TransactionId,
                OldValue = tx.EffectiveKind,
                NewValue = targetKind,
                Reason = reason
            },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE banking.transaction
            SET updated_at = now()
            WHERE id = @TransactionId
              AND household_id = @HouseholdId
            """,
            new { tx.TransactionId, HouseholdId = householdId },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        await dbTx.CommitAsync(cancellationToken);

        return (200, null, null, new MarkOwnTransferResponse(tx.TransactionId, targetKind, adjustmentId));
    }

    private static async Task<InternalTransfersOverviewResponse> LoadTransfersOverviewCoreAsync(
        NpgsqlConnection connection,
        Guid householdId,
        DateOnly? fromDate,
        DateOnly? toDate,
        CancellationToken cancellationToken)
    {
        var where = new StringBuilder("WHERE household_id = @HouseholdId");
        var parameters = new DynamicParameters();
        parameters.Add("HouseholdId", householdId);

        if (fromDate.HasValue)
        {
            where.Append(" AND occurred_on >= @From");
            parameters.Add("From", fromDate.Value);
        }

        if (toDate.HasValue)
        {
            where.Append(" AND occurred_on <= @To");
            parameters.Add("To", toDate.Value);
        }

        var allTxs = (await connection.QueryAsync<TransferTxRow>(new CommandDefinition(
            $"""
            SELECT
                id AS TransactionId,
                account_id AS AccountId,
                account_name AS AccountName,
                account_kind AS AccountKind,
                institution_name AS InstitutionName,
                occurred_on AS OccurredOn,
                effective_description AS Description,
                amount_cents AS AmountCents,
                effective_kind AS EffectiveKind,
                classified_kind AS ClassifiedKind
            FROM banking.transaction_effective
            {where}
            ORDER BY occurred_on DESC, id DESC
            """,
            parameters,
            cancellationToken: cancellationToken))).ToList();

        var links = (await connection.QueryAsync<ActiveLinkRow>(new CommandDefinition(
            """
            SELECT
                id AS LinkId,
                linked_at AS LinkedAt,
                outflow_transaction_id AS OutflowTransactionId,
                inflow_transaction_id AS InflowTransactionId
            FROM banking.transfer_link
            WHERE household_id = @HouseholdId
              AND is_active = true
            ORDER BY linked_at DESC, id DESC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();

        return BuildTransfersOverview(allTxs, links);
    }

    internal static InternalTransfersOverviewResponse BuildTransfersOverview(
        IReadOnlyList<TransferTxRow> transactions,
        IReadOnlyList<ActiveLinkRow> activeLinks)
    {
        var txById = transactions.ToDictionary(t => t.TransactionId);
        var linkedTxIds = new HashSet<Guid>();
        var linkedPairs = new List<LinkedTransferPairDto>();

        foreach (var link in activeLinks)
        {
            var hasOut = txById.TryGetValue(link.OutflowTransactionId, out var outTx);
            var hasIn = txById.TryGetValue(link.InflowTransactionId, out var inTx);
            if (!hasOut || !hasIn || outTx is null || inTx is null)
            {
                continue;
            }

            linkedTxIds.Add(outTx.TransactionId);
            linkedTxIds.Add(inTx.TransactionId);
            linkedPairs.Add(new LinkedTransferPairDto(
                link.LinkId,
                link.LinkedAt,
                SafeAbs(outTx.AmountCents),
                MapLeg(outTx),
                MapLeg(inTx)));
        }

        long neutralizedOutflowCents = 0;
        long neutralizedInflowCents = 0;
        var markedSingleCount = 0;

        foreach (var tx in transactions)
        {
            if (!string.Equals(tx.EffectiveKind, "own_transfer", StringComparison.Ordinal))
            {
                continue;
            }

            if (tx.AmountCents < 0)
            {
                neutralizedOutflowCents = SafeAdd(neutralizedOutflowCents, SafeAbs(tx.AmountCents));
            }
            else if (tx.AmountCents > 0)
            {
                neutralizedInflowCents = SafeAdd(neutralizedInflowCents, tx.AmountCents);
            }

            if (!linkedTxIds.Contains(tx.TransactionId))
            {
                markedSingleCount++;
            }
        }

        var unlinkedNonCard = transactions
            .Where(t => !linkedTxIds.Contains(t.TransactionId) &&
                        t.AccountKind is not ("credit_card" or "cash") &&
                        t.EffectiveKind is "expense" or "income")
            .OrderBy(t => t.OccurredOn)
            .ThenBy(t => t.TransactionId)
            .ToList();

        var outflows = unlinkedNonCard.Where(t => t.AmountCents < 0 && t.AmountCents != long.MinValue).ToList();
        var inflows = unlinkedNonCard.Where(t => t.AmountCents > 0).ToList();
        var pairedCandidateIds = new HashSet<Guid>();
        var candidates = new List<TransferCandidateDto>();

        foreach (var outTx in outflows)
        {
            if (pairedCandidateIds.Contains(outTx.TransactionId))
            {
                continue;
            }

            var match = inflows
                .Where(inTx => !pairedCandidateIds.Contains(inTx.TransactionId) &&
                               inTx.AccountId != outTx.AccountId &&
                               inTx.AmountCents == -outTx.AmountCents &&
                               Math.Abs(inTx.OccurredOn.DayNumber - outTx.OccurredOn.DayNumber) <= 3)
                .OrderBy(inTx => Math.Abs(inTx.OccurredOn.DayNumber - outTx.OccurredOn.DayNumber))
                .ThenBy(inTx => inTx.TransactionId)
                .FirstOrDefault();

            if (match is not null)
            {
                pairedCandidateIds.Add(outTx.TransactionId);
                pairedCandidateIds.Add(match.TransactionId);
                var dayDiff = Math.Abs(match.OccurredOn.DayNumber - outTx.OccurredOn.DayNumber);
                candidates.Add(new TransferCandidateDto(
                    "pair",
                    match.AmountCents,
                    dayDiff,
                    dayDiff == 0
                        ? "Saída e entrada de mesmo valor no mesmo dia entre contas distintas."
                        : $"Saída e entrada de mesmo valor com diferença de {dayDiff} dia(s) entre contas distintas.",
                    MapLeg(outTx),
                    MapLeg(match)));
            }
        }

        foreach (var tx in unlinkedNonCard)
        {
            if (pairedCandidateIds.Contains(tx.TransactionId))
            {
                continue;
            }

            if (BankingSyncService.IsTransferCandidateDescription(tx.Description))
            {
                var norm = MerchantNormalizer.NormalizeDescription(tx.Description);
                if (norm.Contains("propria", StringComparison.Ordinal) ||
                    norm.Contains("mesma titularidade", StringComparison.Ordinal) ||
                    norm.Contains("poupanca", StringComparison.Ordinal) ||
                    norm.Contains("conta corrente", StringComparison.Ordinal) ||
                    norm.Contains("transferencia", StringComparison.Ordinal))
                {
                    candidates.Add(new TransferCandidateDto(
                        "single_hint",
                        SafeAbs(tx.AmountCents),
                        null,
                        "Descrição sugere transferência entre contas próprias sem contraparte sincronizada.",
                        tx.AmountCents < 0 ? MapLeg(tx) : null,
                        tx.AmountCents > 0 ? MapLeg(tx) : null));
                }
            }
        }

        return new InternalTransfersOverviewResponse(
            linkedPairs.Count,
            markedSingleCount,
            candidates.Count,
            neutralizedOutflowCents,
            neutralizedInflowCents,
            linkedPairs,
            candidates);
    }

    internal static CardProjectionResponse BuildCardProjection(
        DateOnly baseMonthStart,
        int monthsProjected,
        DateOnly referenceDate,
        long estimatedMonthlyIncomeCents,
        IReadOnlyList<CardAccountInput> cards,
        IReadOnlyList<CardBillInput> bills,
        IReadOnlyList<CardTransactionInput> cardTransactions,
        IReadOnlyList<BankCardPaymentInput> bankCardPayments)
    {
        var baseMonthLabel = baseMonthStart.ToString("yyyy-MM", CultureInfo.InvariantCulture);
        var billsById = bills.ToDictionary(b => b.BillId);
        var billsByCard = bills
            .GroupBy(b => b.AccountId)
            .ToDictionary(g => g.Key, g => g.OrderByDescending(b => b.PeriodMonth).ThenByDescending(b => b.ClosingOn).ToList());

        var cardDtos = new List<CardCycleProjectionDto>(cards.Count);
        foreach (var card in cards)
        {
            var cardBills = billsByCard.GetValueOrDefault(card.AccountId) ?? [];
            var latestBill = cardBills.FirstOrDefault();
            var closingDay = latestBill?.ClosingOn.Day ?? 25;
            var dueDay = latestBill?.DueOn.Day ?? 5;
            var openBillCents = cardBills.Where(b => b.IsOpen).Aggregate(0L, (acc, b) => SafeAdd(acc, Math.Max(0L, b.TotalCents)));
            if (openBillCents == 0 && cardBills.Count == 0 && card.CurrentBalanceCents < 0)
            {
                openBillCents = SafeAbs(card.CurrentBalanceCents);
            }

            var cycle = ComputeCardCycle(closingDay, dueDay, referenceDate);
            cardDtos.Add(new CardCycleProjectionDto(
                card.AccountId,
                card.AccountName,
                card.InstitutionName,
                card.LastFourDigits,
                openBillCents,
                card.CurrentBalanceCents,
                cycle.ClosingDay,
                cycle.DueDay,
                cycle.BestPurchaseDay,
                cycle.NextClosingOn,
                cycle.NextDueOn,
                cycle.DaysUntilNextClosing,
                cycle.IsBestPurchaseWindow,
                cycle.PurchaseWindowAdvice));
        }

        var cardsById = cards.ToDictionary(c => c.AccountId);
        var plans = DeduplicateInstallmentPlans(baseMonthStart, cardsById, billsById, cardTransactions);

        var activeInstallments = plans
            .Select(p => p.Dto)
            .OrderByDescending(p => p.RemainingTotalCents)
            .ThenBy(p => p.NextInstallmentMonth, StringComparer.Ordinal)
            .ThenBy(p => p.MerchantNormalized, StringComparer.Ordinal)
            .ToList();

        var recordedByCardAndMonth = new Dictionary<(Guid AccountId, DateOnly Month), long>();
        foreach (var bill in bills)
        {
            var m = new DateOnly(bill.PeriodMonth.Year, bill.PeriodMonth.Month, 1);
            var key = (bill.AccountId, m);
            recordedByCardAndMonth[key] = SafeAdd(recordedByCardAndMonth.GetValueOrDefault(key), Math.Max(0L, bill.TotalCents));
        }

        var timeline = new List<CardProjectionMonthDto>(monthsProjected);
        for (var offset = 0; offset < monthsProjected; offset++)
        {
            var monthDate = baseMonthStart.AddMonths(offset);
            var monthLabel = monthDate.ToString("yyyy-MM", CultureInfo.InvariantCulture);

            long recordedBillCents = 0;
            long futureInstallmentsCents = 0;

            foreach (var card in cards)
            {
                var cardRecorded = recordedByCardAndMonth.GetValueOrDefault((card.AccountId, monthDate), 0L);
                recordedBillCents = SafeAdd(recordedBillCents, cardRecorded);

                if (cardRecorded > 0)
                {
                    continue;
                }

                foreach (var plan in plans)
                {
                    if (plan.Dto.AccountId != card.AccountId)
                    {
                        continue;
                    }

                    var monthsFromFirst = ((monthDate.Year - plan.AnchorFirstMonth.Year) * 12) +
                        (monthDate.Month - plan.AnchorFirstMonth.Month);
                    var installmentIndex = monthsFromFirst + 1;

                    if (installmentIndex > plan.Dto.CurrentInstallment &&
                        installmentIndex <= plan.Dto.InstallmentTotal)
                    {
                        futureInstallmentsCents = SafeAdd(futureInstallmentsCents, plan.Dto.InstallmentAmountCents);
                    }
                }
            }

            var projectedTotalCents = SafeAdd(recordedBillCents, futureInstallmentsCents);
            var commitmentPercent = estimatedMonthlyIncomeCents > 0
                ? Math.Round(projectedTotalCents * 100m / estimatedMonthlyIncomeCents, 2, MidpointRounding.AwayFromZero)
                : 0m;

            var commitmentStatus = estimatedMonthlyIncomeCents <= 0
                ? "unknown"
                : commitmentPercent <= 30m
                    ? "healthy"
                    : commitmentPercent <= 50m
                        ? "attention"
                        : "high";

            timeline.Add(new CardProjectionMonthDto(
                monthLabel,
                recordedBillCents,
                futureInstallmentsCents,
                projectedTotalCents,
                estimatedMonthlyIncomeCents,
                commitmentPercent,
                commitmentStatus));
        }

        var reconciliation = BuildReconciliation(referenceDate, bills, cardTransactions, bankCardPayments);

        return new CardProjectionResponse(
            baseMonthLabel,
            monthsProjected,
            estimatedMonthlyIncomeCents,
            cardDtos,
            activeInstallments,
            timeline,
            reconciliation);
    }

    internal static CardCycleResult ComputeCardCycle(int closingDay, int dueDay, DateOnly referenceDate)
    {
        var safeClosing = Math.Clamp(closingDay, 1, 31);
        var safeDue = Math.Clamp(dueDay, 1, 31);
        var bestPurchaseDay = safeClosing >= 31 ? 1 : safeClosing + 1;

        var thisMonthClosing = ClampDate(referenceDate.Year, referenceDate.Month, safeClosing);
        DateOnly nextClosingOn;
        DateOnly lastClosingOn;

        if (thisMonthClosing >= referenceDate)
        {
            nextClosingOn = thisMonthClosing;
            var prevMonth = new DateOnly(referenceDate.Year, referenceDate.Month, 1).AddMonths(-1);
            lastClosingOn = ClampDate(prevMonth.Year, prevMonth.Month, safeClosing);
        }
        else
        {
            lastClosingOn = thisMonthClosing;
            var nextMonth = new DateOnly(referenceDate.Year, referenceDate.Month, 1).AddMonths(1);
            nextClosingOn = ClampDate(nextMonth.Year, nextMonth.Month, safeClosing);
        }

        var nextClosingMonthStart = new DateOnly(nextClosingOn.Year, nextClosingOn.Month, 1);
        var dueMonthStart = safeDue > safeClosing
            ? nextClosingMonthStart
            : nextClosingMonthStart.AddMonths(1);
        var nextDueOn = ClampDate(dueMonthStart.Year, dueMonthStart.Month, safeDue);

        var daysUntilNextClosing = nextClosingOn.DayNumber - referenceDate.DayNumber;
        var daysSinceLastClosing = referenceDate.DayNumber - lastClosingOn.DayNumber;
        var isBestPurchaseWindow = daysSinceLastClosing is >= 1 and <= 5;

        var advice = isBestPurchaseWindow
            ? $"Janela ideal ativa: a fatura fechou recentemente (dia {safeClosing}); compras agora ganham máximo prazo até o vencimento."
            : $"Melhor dia de compra: dia {bestPurchaseDay} (logo após o fechamento no dia {safeClosing}), ganhando máximo prazo até o vencimento seguinte.";

        return new CardCycleResult(
            safeClosing,
            safeDue,
            bestPurchaseDay,
            nextClosingOn,
            nextDueOn,
            daysUntilNextClosing,
            isBestPurchaseWindow,
            advice);
    }

    internal static string StripInstallmentSuffix(string description)
    {
        if (string.IsNullOrWhiteSpace(description))
        {
            return string.Empty;
        }

        var cleaned = TrailingInstallmentRegex().Replace(description.Trim(), string.Empty).Trim();
        return string.IsNullOrWhiteSpace(cleaned) ? description.Trim() : cleaned;
    }

    private static List<ResolvedInstallmentPlan> DeduplicateInstallmentPlans(
        DateOnly baseMonthStart,
        IReadOnlyDictionary<Guid, CardAccountInput> cardsById,
        IReadOnlyDictionary<Guid, CardBillInput> billsById,
        IReadOnlyList<CardTransactionInput> cardTransactions)
    {
        var observations = new List<(
            Guid AccountId,
            string BaseDescription,
            string BaseNormalized,
            DateOnly? PurchaseOn,
            long InstallmentAmountCents,
            int InstallmentNumber,
            int InstallmentTotal,
            DateOnly CompetenceMonth,
            DateOnly AnchorFirstMonth)>();

        foreach (var tx in cardTransactions)
        {
            if (!string.Equals(tx.EffectiveKind, "expense", StringComparison.Ordinal) ||
                tx.AmountCents >= 0 ||
                tx.InstallmentTotal is null or <= 1 ||
                tx.InstallmentNumber is null or < 1 ||
                tx.InstallmentNumber.Value > tx.InstallmentTotal.Value ||
                !cardsById.ContainsKey(tx.AccountId))
            {
                continue;
            }

            DateOnly competenceMonth;
            if (tx.BillId.HasValue && billsById.TryGetValue(tx.BillId.Value, out var bill))
            {
                competenceMonth = new DateOnly(bill.PeriodMonth.Year, bill.PeriodMonth.Month, 1);
            }
            else
            {
                competenceMonth = new DateOnly(tx.OccurredOn.Year, tx.OccurredOn.Month, 1);
            }

            if (competenceMonth > baseMonthStart)
            {
                continue;
            }

            var baseDesc = StripInstallmentSuffix(tx.Description);
            var baseNorm = MerchantNormalizer.NormalizeDescription(baseDesc);
            if (string.IsNullOrWhiteSpace(baseNorm))
            {
                baseNorm = baseDesc.ToLowerInvariant();
            }

            var amountCents = SafeAbs(tx.AmountCents);
            var anchorFirstMonth = competenceMonth.AddMonths(-(tx.InstallmentNumber.Value - 1));

            observations.Add((
                tx.AccountId,
                baseDesc,
                baseNorm,
                tx.PurchaseOn,
                amountCents,
                tx.InstallmentNumber.Value,
                tx.InstallmentTotal.Value,
                competenceMonth,
                anchorFirstMonth));
        }

        var plans = new List<ResolvedInstallmentPlan>();

        var grouped = observations
            .GroupBy(o => (
                o.AccountId,
                o.BaseNormalized,
                o.InstallmentTotal,
                o.AnchorFirstMonth))
            .SelectMany(g => ClusterByAmount(g.ToList(), o => o.InstallmentAmountCents, g.Key.InstallmentTotal)
                .Select(items => new { g.Key, Items = items }));

        foreach (var group in grouped)
        {
            var latestObs = group.Items
                .OrderByDescending(o => o.InstallmentNumber)
                .ThenByDescending(o => o.CompetenceMonth)
                .First();

            var currentInstallment = latestObs.InstallmentNumber;
            var remainingInstallments = latestObs.InstallmentTotal - currentInstallment;
            if (remainingInstallments <= 0)
            {
                continue;
            }

            var lastInstallmentMonthDate = group.Key.AnchorFirstMonth.AddMonths(latestObs.InstallmentTotal - 1);
            if (lastInstallmentMonthDate < baseMonthStart)
            {
                continue;
            }

            var nextInstallmentNumber = currentInstallment + 1;
            var nextInstallmentMonthDate = group.Key.AnchorFirstMonth.AddMonths(nextInstallmentNumber - 1);
            var purchaseOn = group.Items.Select(o => o.PurchaseOn).FirstOrDefault(p => p.HasValue);
            var card = cardsById[group.Key.AccountId];

            var remainingTotalCents = SafeMultiply(latestObs.InstallmentAmountCents, remainingInstallments);

            var dto = new ActiveInstallmentPlanDto(
                card.AccountId,
                card.AccountName,
                card.InstitutionName,
                latestObs.BaseDescription,
                group.Key.BaseNormalized,
                purchaseOn,
                latestObs.InstallmentAmountCents,
                currentInstallment,
                latestObs.InstallmentTotal,
                remainingInstallments,
                remainingTotalCents,
                nextInstallmentMonthDate.ToString("yyyy-MM", CultureInfo.InvariantCulture),
                lastInstallmentMonthDate.ToString("yyyy-MM", CultureInfo.InvariantCulture));

            plans.Add(new ResolvedInstallmentPlan(group.Key.AnchorFirstMonth, dto));
        }

        return plans;
    }

    private static List<List<T>> ClusterByAmount<T>(List<T> items, Func<T, long> amount, long toleranceCents)
    {
        var clusters = new List<List<T>>();
        var anchors = new List<long>();

        foreach (var item in items.OrderBy(amount))
        {
            var value = amount(item);
            var index = anchors.FindIndex(a => Math.Abs(a - value) <= toleranceCents);
            if (index < 0)
            {
                anchors.Add(value);
                clusters.Add([item]);
            }
            else
            {
                clusters[index].Add(item);
            }
        }

        return clusters;
    }

    private static CardReconciliationSummaryDto BuildReconciliation(
        DateOnly referenceDate,
        IReadOnlyList<CardBillInput> bills,
        IReadOnlyList<CardTransactionInput> cardTransactions,
        IReadOnlyList<BankCardPaymentInput> bankCardPayments)
    {
        var cardPaymentInflows = cardTransactions
            .Where(t => string.Equals(t.EffectiveKind, "card_payment", StringComparison.Ordinal) && t.AmountCents > 0)
            .OrderBy(t => t.OccurredOn)
            .ThenBy(t => t.TransactionId)
            .ToList();

        var usedCardInflows = new HashSet<Guid>();
        var pairedPaymentsCount = 0;
        var unpairedBankPaymentsCount = 0;
        long excludedCardPaymentsCents = 0;

        foreach (var bankDebit in bankCardPayments)
        {
            var debitAbs = SafeAbs(bankDebit.AmountCents);
            excludedCardPaymentsCents = SafeAdd(excludedCardPaymentsCents, debitAbs);

            var match = cardPaymentInflows
                .Where(inflow => !usedCardInflows.Contains(inflow.TransactionId) &&
                                 inflow.AmountCents == debitAbs &&
                                 Math.Abs(inflow.OccurredOn.DayNumber - bankDebit.OccurredOn.DayNumber) <= 3)
                .OrderBy(inflow => Math.Abs(inflow.OccurredOn.DayNumber - bankDebit.OccurredOn.DayNumber))
                .ThenBy(inflow => inflow.TransactionId)
                .FirstOrDefault();

            if (match is not null)
            {
                usedCardInflows.Add(match.TransactionId);
                pairedPaymentsCount++;
            }
            else
            {
                unpairedBankPaymentsCount++;
            }
        }

        var availableCardInflowsByAccount = cardPaymentInflows
            .GroupBy(t => t.AccountId)
            .ToDictionary(g => g.Key, g => g.ToList());
        var consumedBillPaymentIds = new HashSet<Guid>();

        var chronologicalBills = bills
            .OrderBy(b => b.PeriodMonth)
            .ThenBy(b => b.DueOn)
            .ToList();

        var reconciledByBillId = new Dictionary<Guid, CardBillReconciliationDto>(bills.Count);

        foreach (var bill in chronologicalBills)
        {
            var totalCents = Math.Max(0L, bill.TotalCents);
            long paidCents = 0;

            if (availableCardInflowsByAccount.TryGetValue(bill.AccountId, out var accountInflows))
            {
                var matchingPayments = accountInflows
                    .Where(p => !consumedBillPaymentIds.Contains(p.TransactionId) &&
                                p.OccurredOn >= bill.ClosingOn &&
                                p.OccurredOn <= bill.DueOn.AddDays(20))
                    .OrderBy(p => Math.Abs(p.AmountCents - totalCents))
                    .ThenBy(p => Math.Abs(p.OccurredOn.DayNumber - bill.DueOn.DayNumber))
                    .ToList();

                foreach (var payment in matchingPayments)
                {
                    if (paidCents >= totalCents)
                    {
                        break;
                    }

                    consumedBillPaymentIds.Add(payment.TransactionId);
                    paidCents = SafeAdd(paidCents, payment.AmountCents);
                }
            }

            var clampedPaid = Math.Min(totalCents, paidCents);
            var remainingCents = Math.Max(0L, totalCents - clampedPaid);

            string status;
            if (bill.IsOpen)
            {
                status = clampedPaid >= totalCents && totalCents > 0 ? "paid" : "open";
            }
            else if (remainingCents == 0)
            {
                status = "paid";
            }
            else if (clampedPaid > 0)
            {
                status = "partial";
            }
            else
            {
                status = bill.DueOn < referenceDate ? "overdue" : "closed";
            }

            reconciledByBillId[bill.BillId] = new CardBillReconciliationDto(
                bill.BillId,
                bill.AccountId,
                bill.AccountName,
                bill.PeriodMonth,
                bill.DueOn,
                totalCents,
                clampedPaid,
                remainingCents,
                bill.IsOpen,
                status);
        }

        var orderedBills = bills
            .OrderByDescending(b => b.PeriodMonth)
            .ThenByDescending(b => b.DueOn)
            .Select(b => reconciledByBillId[b.BillId])
            .ToList();

        return new CardReconciliationSummaryDto(
            excludedCardPaymentsCents,
            pairedPaymentsCount,
            unpairedBankPaymentsCount,
            orderedBills);
    }

    internal static long ComputeEstimatedMonthlyIncome(IReadOnlyList<long> monthlyPositiveIncomes)
    {
        var nonZero = monthlyPositiveIncomes.Where(v => v > 0).ToList();
        if (nonZero.Count == 0)
        {
            return 0;
        }

        var average = nonZero.Average(v => (decimal)v);
        return decimal.ToInt64(Math.Round(average, 0, MidpointRounding.AwayFromZero));
    }

    internal static bool TryParseMonthOrCurrent(string? month, DateOnly today, out DateOnly monthStart)
    {
        if (string.IsNullOrWhiteSpace(month))
        {
            monthStart = new DateOnly(today.Year, today.Month, 1);
            return true;
        }

        if (DateOnly.TryParseExact(
            month.Trim() + "-01",
            "yyyy-MM-dd",
            CultureInfo.InvariantCulture,
            DateTimeStyles.None,
            out monthStart) &&
            monthStart.Year is >= 1900 and <= 2100)
        {
            return true;
        }

        monthStart = default;
        return false;
    }

    private static DateOnly ResolveCycleReferenceDate(DateOnly baseMonthStart, DateOnly today)
    {
        var baseMonthEnd = new DateOnly(
            baseMonthStart.Year,
            baseMonthStart.Month,
            DateTime.DaysInMonth(baseMonthStart.Year, baseMonthStart.Month));

        if (today >= baseMonthStart && today <= baseMonthEnd)
        {
            return today;
        }

        return today < baseMonthStart ? baseMonthStart : today;
    }

    private static DateOnly ClampDate(int year, int month, int desiredDay)
    {
        var maxDay = DateTime.DaysInMonth(year, month);
        return new DateOnly(year, month, Math.Clamp(desiredDay, 1, maxDay));
    }

    private static TransferLegDto MapLeg(TransferTxRow tx) =>
        new(
            tx.TransactionId,
            tx.AccountId,
            tx.AccountName,
            tx.InstitutionName,
            tx.OccurredOn,
            tx.Description,
            tx.AmountCents);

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

    private static long SafeMultiply(long a, int b)
    {
        try
        {
            return checked(a * b);
        }
        catch (OverflowException)
        {
            return long.MaxValue;
        }
    }

    [GeneratedRegex(@"(?:\s*[-–]\s*)?(?:\(\s*\d{1,2}\s*/\s*\d{1,2}\s*\)|(?:parc(?:ela)?\.?\s*)?\b\d{1,2}\s*(?:/|de)\s*\d{1,2})\s*$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, matchTimeoutMilliseconds: 1000)]
    private static partial Regex TrailingInstallmentRegex();

    private sealed record MonthlyIncomeRow(int Year, int Month, long TotalIncomeCents);

    private sealed record ResolvedInstallmentPlan(DateOnly AnchorFirstMonth, ActiveInstallmentPlanDto Dto);
}

internal sealed record CardAccountInput(
    Guid AccountId,
    string AccountName,
    string InstitutionName,
    string? LastFourDigits,
    long CurrentBalanceCents);

internal sealed record CardBillInput(
    Guid BillId,
    Guid AccountId,
    string AccountName,
    DateOnly PeriodMonth,
    DateOnly ClosingOn,
    DateOnly DueOn,
    long TotalCents,
    bool IsOpen);

internal sealed record CardTransactionInput(
    Guid TransactionId,
    Guid AccountId,
    DateOnly OccurredOn,
    DateOnly? PurchaseOn,
    string Description,
    long AmountCents,
    string EffectiveKind,
    Guid? BillId,
    int? InstallmentNumber,
    int? InstallmentTotal);

internal sealed record BankCardPaymentInput(
    Guid TransactionId,
    DateOnly OccurredOn,
    long AmountCents);

internal sealed record CardCycleResult(
    int ClosingDay,
    int DueDay,
    int BestPurchaseDay,
    DateOnly NextClosingOn,
    DateOnly NextDueOn,
    int DaysUntilNextClosing,
    bool IsBestPurchaseWindow,
    string PurchaseWindowAdvice);

internal sealed record CardCycleProjectionDto(
    Guid AccountId,
    string AccountName,
    string InstitutionName,
    string? LastFourDigits,
    long OpenBillCents,
    long CurrentBalanceCents,
    int ClosingDay,
    int DueDay,
    int BestPurchaseDay,
    DateOnly NextClosingOn,
    DateOnly NextDueOn,
    int DaysUntilNextClosing,
    bool IsBestPurchaseWindow,
    string PurchaseWindowAdvice);

internal sealed record ActiveInstallmentPlanDto(
    Guid AccountId,
    string AccountName,
    string InstitutionName,
    string Description,
    string MerchantNormalized,
    DateOnly? PurchaseOn,
    long InstallmentAmountCents,
    int CurrentInstallment,
    int InstallmentTotal,
    int RemainingInstallments,
    long RemainingTotalCents,
    string NextInstallmentMonth,
    string LastInstallmentMonth);

internal sealed record CardProjectionMonthDto(
    string Month,
    long RecordedBillCents,
    long FutureInstallmentsCents,
    long ProjectedTotalCents,
    long EstimatedIncomeCents,
    decimal IncomeCommitmentPercent,
    string CommitmentStatus);

internal sealed record CardBillReconciliationDto(
    Guid BillId,
    Guid AccountId,
    string AccountName,
    DateOnly PeriodMonth,
    DateOnly DueOn,
    long TotalCents,
    long PaidCents,
    long RemainingCents,
    bool IsOpen,
    string Status);

internal sealed record CardReconciliationSummaryDto(
    long ExcludedCardPaymentsCents,
    int PairedPaymentsCount,
    int UnpairedBankPaymentsCount,
    IReadOnlyList<CardBillReconciliationDto> Bills);

internal sealed record CardProjectionResponse(
    string BaseMonth,
    int MonthsProjected,
    long EstimatedMonthlyIncomeCents,
    IReadOnlyList<CardCycleProjectionDto> Cards,
    IReadOnlyList<ActiveInstallmentPlanDto> ActiveInstallments,
    IReadOnlyList<CardProjectionMonthDto> Timeline,
    CardReconciliationSummaryDto Reconciliation);

internal sealed record TransferTxRow(
    Guid TransactionId,
    Guid AccountId,
    string AccountName,
    string AccountKind,
    string InstitutionName,
    DateOnly OccurredOn,
    string Description,
    long AmountCents,
    string EffectiveKind,
    string? ClassifiedKind);

internal sealed record ActiveLinkRow(
    Guid LinkId,
    DateTimeOffset LinkedAt,
    Guid OutflowTransactionId,
    Guid InflowTransactionId);

internal sealed record TransferLegDto(
    Guid TransactionId,
    Guid AccountId,
    string AccountName,
    string InstitutionName,
    DateOnly OccurredOn,
    string Description,
    long AmountCents);

internal sealed record LinkedTransferPairDto(
    Guid LinkId,
    DateTimeOffset LinkedAt,
    long AmountCents,
    TransferLegDto Outflow,
    TransferLegDto Inflow);

internal sealed record TransferCandidateDto(
    string CandidateKind,
    long AmountCents,
    int? DayDifference,
    string Reason,
    TransferLegDto? Outflow,
    TransferLegDto? Inflow);

internal sealed record InternalTransfersOverviewResponse(
    int LinkedCount,
    int MarkedSingleCount,
    int CandidatesCount,
    long NeutralizedOutflowCents,
    long NeutralizedInflowCents,
    IReadOnlyList<LinkedTransferPairDto> LinkedPairs,
    IReadOnlyList<TransferCandidateDto> Candidates);

internal sealed record DetectTransfersResponse(
    int NewlyLinkedCount,
    int TotalActiveLinks,
    int RemainingCandidatesCount);

internal sealed record CreateTransferLinkRequest(
    Guid OutflowTransactionId,
    Guid InflowTransactionId);

internal sealed record MarkOwnTransferRequest(
    Guid TransactionId,
    bool IsOwnTransfer,
    string? Reason);

internal sealed record MarkOwnTransferResponse(
    Guid TransactionId,
    string EffectiveKind,
    Guid AdjustmentId);
