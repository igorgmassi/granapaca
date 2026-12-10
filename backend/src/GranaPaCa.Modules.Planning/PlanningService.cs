using System.Globalization;
using Dapper;
using GranaPaCa.Modules.Alerts.Contracts;
using GranaPaCa.Modules.Banking.Contracts;
using GranaPaCa.Modules.Categorization.Contracts;
using GranaPaCa.Modules.Planning.Contracts;
using Microsoft.Extensions.Configuration;
using Npgsql;

namespace GranaPaCa.Modules.Planning;

internal sealed class PlanningService(
    NpgsqlDataSource dataSource,
    IBankingAnalyticsReader bankingReader,
    IAlertPublisher alertPublisher,
    IConfiguration configuration,
    IBankingInsightsReader? bankingInsights = null)
    : IPlanningReader, IPlanningAlertEvaluator, IPlanningBackupReader, IPlanningPurgeService, IPlanningInsightsReader
{
    private static readonly string[] SubscriptionUnusedKeywords =
    [
        "streaming", "cine", "netflix", "spotify", "prime", "disney", "hbo", "max",
        "youtube", "icloud", "academia", "clube", "assinatura", "globoplay", "deezer",
        "canva", "audible", "kindle", "gympass", "totalpass", "smart fit", "smartfit"
    ];

    private static readonly IReadOnlyDictionary<string, string[]> KeywordSynonyms =
        new Dictionary<string, string[]>(StringComparer.Ordinal)
        {
            ["delivery"] = ["delivery", "ifood", "rappi", "aiqfome", "uber eats", "ubereats", "ze delivery", "restaurante"],
            ["mercado"] = ["mercado", "supermercado", "hipermercado", "atacadao", "assai", "hortifruti"],
            ["farmacia"] = ["farmacia", "drogaria", "droga"],
            ["transporte"] = ["uber", "99", "corrida", "posto", "combustivel", "estacionamento"]
        };

    private readonly TimeZoneInfo _instanceTimeZone = PlanningFormatting.ResolveInstanceTimeZone(configuration);

    public async Task<PlanningSnapshot> GetSnapshotAsync(
        Guid householdId,
        DateOnly monthStart,
        CancellationToken cancellationToken = default)
    {
        var normalizedMonth = new DateOnly(monthStart.Year, monthStart.Month, 1);
        var monthLabel = normalizedMonth.ToString("yyyy-MM", CultureInfo.InvariantCulture);

        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, normalizedMonth, cancellationToken);
        var rule503020 = ComputeRule503020(metrics);
        var projection = ComputeProjection(normalizedMonth, monthLabel, metrics);

        var sixMonthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            normalizedMonth.AddMonths(-5),
            normalizedMonth.AddMonths(1),
            cancellationToken);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var preferences = await LoadSubscriptionPreferencesAsync(connection, householdId, cancellationToken);
        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var referenceDate = ResolveReferenceDateForMonth(normalizedMonth, today);
        var radar = BuildSubscriptionsRadar(monthLabel, normalizedMonth, referenceDate, sixMonthTxs, preferences);

        var activeBudgetsCount = await connection.ExecuteScalarAsync<int>(new CommandDefinition(
            "SELECT COUNT(*)::int FROM planning.budget WHERE household_id = @HouseholdId AND is_active = true",
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken));

        var activeGoalsCount = await connection.ExecuteScalarAsync<int>(new CommandDefinition(
            "SELECT COUNT(*)::int FROM planning.goal WHERE household_id = @HouseholdId AND is_completed = false",
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken));

        return new PlanningSnapshot(
            monthLabel,
            projection.ProjectedMonthEndSpentCents,
            rule503020.NeedsCents,
            rule503020.WantsCents,
            rule503020.SavingsCents,
            activeBudgetsCount,
            activeGoalsCount,
            radar.ActiveCount);
    }

    public async Task EvaluateCurrentMonthAlertsAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        await EvaluateAlertsAsync(householdId, month: null, cancellationToken);
    }

    public async Task<PlanningBackupData> GetBackupDataAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(connection);
        ArgumentNullException.ThrowIfNull(transaction);

        var budgets = (await connection.QueryAsync<PlanningBackupBudgetDto>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                category AS Category,
                month_limit_cents AS MonthLimitCents,
                alert_threshold_percent AS AlertThresholdPercent,
                is_active AS IsActive,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            FROM planning.budget
            WHERE household_id = @HouseholdId
            ORDER BY category ASC
            """,
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken))).ToList();

        var goals = (await connection.QueryAsync<PlanningBackupGoalDto>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                name AS Name,
                target_cents AS TargetCents,
                current_cents AS CurrentCents,
                target_date AS TargetDate,
                is_completed AS IsCompleted,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            FROM planning.goal
            WHERE household_id = @HouseholdId
            ORDER BY is_completed ASC, target_date ASC NULLS LAST, created_at DESC
            """,
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken))).ToList();

        var alertRules = (await connection.QueryAsync<PlanningBackupAlertRuleDto>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                expression AS Expression,
                category AS Category,
                merchant_keyword AS MerchantKeyword,
                limit_cents AS LimitCents,
                is_active AS IsActive,
                created_at AS CreatedAt
            FROM planning.spending_alert_rule
            WHERE household_id = @HouseholdId
            ORDER BY created_at DESC, id DESC
            """,
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken))).ToList();

        return new PlanningBackupData(budgets, goals, alertRules);
    }

    public async Task PurgeHouseholdAsync(
        Guid householdId,
        NpgsqlConnection connection,
        NpgsqlTransaction transaction,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(connection);
        ArgumentNullException.ThrowIfNull(transaction);

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.emergency_reserve WHERE household_id = @HouseholdId",
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.subscription_preference WHERE household_id = @HouseholdId",
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.spending_alert_rule WHERE household_id = @HouseholdId",
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.goal WHERE household_id = @HouseholdId",
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));

        await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.budget WHERE household_id = @HouseholdId",
            new { HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));
    }

    public async Task<(bool Ok, string? Error, PlanningOverviewResponse? Data)> GetOverviewAsync(
        Guid householdId,
        string? month,
        CancellationToken cancellationToken)
    {
        if (!PlanningFormatting.TryParseMonth(month, _instanceTimeZone, out var monthStart, out var monthLabel))
        {
            return (false, "Mês inválido; use o formato YYYY-MM.", null);
        }

        var prevMonthStart = monthStart.AddMonths(-1);
        var monthEndExclusive = monthStart.AddMonths(1);

        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, monthStart, cancellationToken);
        var prevMetrics = await bankingReader.GetMonthMetricsAsync(householdId, prevMonthStart, cancellationToken);
        var sixMonthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            monthStart.AddMonths(-5),
            monthEndExclusive,
            cancellationToken);

        var currentMonthTxs = sixMonthTxs
            .Where(t => t.OccurredOn >= monthStart && t.OccurredOn < monthEndExclusive)
            .ToList();

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var budgetRows = await LoadBudgetsAsync(connection, householdId, cancellationToken);
        var goalRows = await LoadGoalsAsync(connection, householdId, cancellationToken);
        var ruleRows = await LoadAlertRulesAsync(connection, householdId, cancellationToken);
        var preferences = await LoadSubscriptionPreferencesAsync(connection, householdId, cancellationToken);

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var referenceDate = ResolveReferenceDateForMonth(monthStart, today);

        var rule503020 = ComputeRule503020(metrics);
        var projection = ComputeProjection(monthStart, monthLabel, metrics);
        var mom = ComputeMonthOverMonth(monthLabel, prevMonthStart, metrics, prevMetrics);
        var heatmap = ComputeCalendarHeatmap(monthStart, metrics);
        var radar = BuildSubscriptionsRadar(monthLabel, monthStart, referenceDate, sixMonthTxs, preferences);
        var subscriptions = radar.Subscriptions.ToList();

        var budgets = budgetRows.Select(row => MapBudget(row, metrics)).ToList();
        var goals = goalRows.Select(row => MapGoal(row, today)).ToList();
        var alertRules = ruleRows.Select(row => MapAlertRule(row, metrics, currentMonthTxs)).ToList();

        var subMonthlyTotal = SafeSum(subscriptions.Select(s => s.EstimatedMonthlyCents));
        var subAnnualTotal = SafeSum(subscriptions.Select(s => s.EstimatedAnnualCents));

        var response = new PlanningOverviewResponse(
            monthLabel,
            rule503020,
            projection,
            mom,
            heatmap,
            budgets,
            goals,
            subscriptions,
            subMonthlyTotal,
            subAnnualTotal,
            alertRules);

        return (true, null, response);
    }

    public async Task<(bool Ok, string? Error, BudgetsListResponse? Data)> GetBudgetsAsync(
        Guid householdId,
        string? month,
        CancellationToken cancellationToken)
    {
        if (!PlanningFormatting.TryParseMonth(month, _instanceTimeZone, out var monthStart, out var monthLabel))
        {
            return (false, "Mês inválido; use o formato YYYY-MM.", null);
        }

        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, monthStart, cancellationToken);
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var rows = await LoadBudgetsAsync(connection, householdId, cancellationToken);
        var items = rows.Select(row => MapBudget(row, metrics)).ToList();
        return (true, null, new BudgetsListResponse(monthLabel, items));
    }

    public async Task<(bool Ok, string? Error, BudgetDto? Data)> UpsertBudgetAsync(
        Guid householdId,
        UpsertBudgetRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null)
        {
            return (false, "Informe os dados do orçamento.", null);
        }

        if (!PlanningFormatting.TryNormalizeCategory(request.Category, out var category))
        {
            return (false, "Categoria inválida para o orçamento.", null);
        }

        if (request.MonthLimitCents <= 0)
        {
            return (false, "O limite mensal do orçamento deve ser maior que zero.", null);
        }

        var threshold = request.AlertThresholdPercent ?? 80;
        if (threshold is < 1 or > 100)
        {
            return (false, "O percentual de alerta deve estar entre 1 e 100.", null);
        }

        var isActive = request.IsActive ?? true;

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var saved = await connection.QuerySingleAsync<BudgetRow>(new CommandDefinition(
            """
            INSERT INTO planning.budget (
                id,
                household_id,
                category,
                month_limit_cents,
                alert_threshold_percent,
                is_active
            )
            VALUES (
                @Id,
                @HouseholdId,
                @Category,
                @MonthLimitCents,
                @AlertThresholdPercent,
                @IsActive
            )
            ON CONFLICT (household_id, category) DO UPDATE
            SET month_limit_cents = EXCLUDED.month_limit_cents,
                alert_threshold_percent = EXCLUDED.alert_threshold_percent,
                is_active = EXCLUDED.is_active,
                updated_at = now()
            RETURNING
                id AS Id,
                category AS Category,
                month_limit_cents AS MonthLimitCents,
                alert_threshold_percent AS AlertThresholdPercent,
                is_active AS IsActive,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            """,
            new
            {
                Id = Guid.CreateVersion7(),
                HouseholdId = householdId,
                Category = category,
                request.MonthLimitCents,
                AlertThresholdPercent = threshold,
                IsActive = isActive
            },
            cancellationToken: cancellationToken));

        if (!isActive)
        {
            await alertPublisher.ResolveByPrefixAsync(householdId, $"planning:budget:{category}:", cancellationToken);
        }

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var currentMonth = new DateOnly(today.Year, today.Month, 1);
        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, currentMonth, cancellationToken);
        return (true, null, MapBudget(saved, metrics));
    }

    public async Task<bool> DeleteBudgetAsync(
        Guid householdId,
        Guid budgetId,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var deletedCategory = await connection.QuerySingleOrDefaultAsync<string?>(new CommandDefinition(
            """
            DELETE FROM planning.budget
            WHERE id = @Id AND household_id = @HouseholdId
            RETURNING category
            """,
            new { Id = budgetId, HouseholdId = householdId },
            cancellationToken: cancellationToken));

        if (deletedCategory is null)
        {
            return false;
        }

        await alertPublisher.ResolveByPrefixAsync(householdId, $"planning:budget:{deletedCategory}:", cancellationToken);
        return true;
    }

    public async Task<GoalsListResponse> GetGoalsAsync(
        Guid householdId,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var rows = await LoadGoalsAsync(connection, householdId, cancellationToken);
        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        return new GoalsListResponse(rows.Select(row => MapGoal(row, today)).ToList());
    }

    public async Task<(bool Ok, string? Error, GoalDto? Data)> CreateGoalAsync(
        Guid householdId,
        CreateGoalRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null || string.IsNullOrWhiteSpace(request.Name))
        {
            return (false, "Informe um nome para a meta.", null);
        }

        var name = request.Name.Trim();
        if (name.Length > 120)
        {
            return (false, "O nome da meta deve ter no máximo 120 caracteres.", null);
        }

        if (request.TargetCents <= 0)
        {
            return (false, "O valor alvo da meta deve ser maior que zero.", null);
        }

        var currentCents = request.CurrentCents ?? 0;
        if (currentCents < 0)
        {
            return (false, "O valor acumulado da meta não pode ser negativo.", null);
        }

        var isCompleted = currentCents >= request.TargetCents;

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var saved = await connection.QuerySingleAsync<GoalRow>(new CommandDefinition(
            """
            INSERT INTO planning.goal (
                id,
                household_id,
                name,
                target_cents,
                current_cents,
                target_date,
                is_completed
            )
            VALUES (
                @Id,
                @HouseholdId,
                @Name,
                @TargetCents,
                @CurrentCents,
                @TargetDate,
                @IsCompleted
            )
            RETURNING
                id AS Id,
                name AS Name,
                target_cents AS TargetCents,
                current_cents AS CurrentCents,
                target_date AS TargetDate,
                is_completed AS IsCompleted,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            """,
            new
            {
                Id = Guid.CreateVersion7(),
                HouseholdId = householdId,
                Name = name,
                request.TargetCents,
                CurrentCents = currentCents,
                request.TargetDate,
                IsCompleted = isCompleted
            },
            cancellationToken: cancellationToken));

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        return (true, null, MapGoal(saved, today));
    }

    public async Task<(int StatusCode, string? Error, GoalDto? Data)> UpdateGoalAsync(
        Guid householdId,
        Guid goalId,
        UpdateGoalRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null)
        {
            return (400, "Informe ao menos um campo para atualizar a meta.", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await using var dbTx = await connection.BeginTransactionAsync(cancellationToken);

        var existing = await connection.QuerySingleOrDefaultAsync<GoalRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                name AS Name,
                target_cents AS TargetCents,
                current_cents AS CurrentCents,
                target_date AS TargetDate,
                is_completed AS IsCompleted,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            FROM planning.goal
            WHERE id = @Id AND household_id = @HouseholdId
            FOR UPDATE
            """,
            new { Id = goalId, HouseholdId = householdId },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        if (existing is null)
        {
            await dbTx.RollbackAsync(cancellationToken);
            return (404, "Meta não encontrada.", null);
        }

        var name = existing.Name;
        if (request.Name is not null)
        {
            name = request.Name.Trim();
            if (name.Length == 0 || name.Length > 120)
            {
                await dbTx.RollbackAsync(cancellationToken);
                return (400, "O nome da meta deve ter entre 1 e 120 caracteres.", null);
            }
        }

        var targetCents = request.TargetCents ?? existing.TargetCents;
        if (targetCents <= 0)
        {
            await dbTx.RollbackAsync(cancellationToken);
            return (400, "O valor alvo da meta deve ser maior que zero.", null);
        }

        var currentCents = existing.CurrentCents;
        if (request.CurrentCents.HasValue)
        {
            currentCents = request.CurrentCents.Value;
        }
        else if (request.AddCents.HasValue)
        {
            try
            {
                currentCents = checked(existing.CurrentCents + request.AddCents.Value);
            }
            catch (OverflowException)
            {
                await dbTx.RollbackAsync(cancellationToken);
                return (400, "O valor acumulado da meta excede o limite suportado.", null);
            }
        }

        if (currentCents < 0)
        {
            await dbTx.RollbackAsync(cancellationToken);
            return (400, "O valor acumulado da meta não pode ser negativo.", null);
        }

        var targetDate = request.ClearTargetDate == true
            ? null
            : request.TargetDate ?? existing.TargetDate;

        var isCompleted = request.IsCompleted ?? (currentCents >= targetCents);

        var updated = await connection.QuerySingleAsync<GoalRow>(new CommandDefinition(
            """
            UPDATE planning.goal
            SET name = @Name,
                target_cents = @TargetCents,
                current_cents = @CurrentCents,
                target_date = @TargetDate,
                is_completed = @IsCompleted,
                updated_at = now()
            WHERE id = @Id AND household_id = @HouseholdId
            RETURNING
                id AS Id,
                name AS Name,
                target_cents AS TargetCents,
                current_cents AS CurrentCents,
                target_date AS TargetDate,
                is_completed AS IsCompleted,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            """,
            new
            {
                Id = goalId,
                HouseholdId = householdId,
                Name = name,
                TargetCents = targetCents,
                CurrentCents = currentCents,
                TargetDate = targetDate,
                IsCompleted = isCompleted
            },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        await dbTx.CommitAsync(cancellationToken);

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        return (200, null, MapGoal(updated, today));
    }

    public async Task<bool> DeleteGoalAsync(
        Guid householdId,
        Guid goalId,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var affected = await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.goal WHERE id = @Id AND household_id = @HouseholdId",
            new { Id = goalId, HouseholdId = householdId },
            cancellationToken: cancellationToken));

        return affected > 0;
    }

    public async Task<(bool Ok, string? Error, SpendingAlertRulesListResponse? Data)> GetAlertRulesAsync(
        Guid householdId,
        string? month,
        CancellationToken cancellationToken)
    {
        if (!PlanningFormatting.TryParseMonth(month, _instanceTimeZone, out var monthStart, out var monthLabel))
        {
            return (false, "Mês inválido; use o formato YYYY-MM.", null);
        }

        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, monthStart, cancellationToken);
        var monthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            monthStart,
            monthStart.AddMonths(1),
            cancellationToken);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var rows = await LoadAlertRulesAsync(connection, householdId, cancellationToken);
        var items = rows.Select(row => MapAlertRule(row, metrics, monthTxs)).ToList();
        return (true, null, new SpendingAlertRulesListResponse(monthLabel, items));
    }

    public async Task<(bool Ok, string? Error, SpendingAlertRuleDto? Data)> CreateAlertRuleAsync(
        Guid householdId,
        CreateSpendingAlertRuleRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null)
        {
            return (false, "Informe os dados da regra de alerta.", null);
        }

        string? category = null;
        if (!string.IsNullOrWhiteSpace(request.Category))
        {
            if (!PlanningFormatting.TryNormalizeCategory(request.Category, out var normalizedCat))
            {
                return (false, "Categoria inválida para a regra de alerta.", null);
            }

            category = normalizedCat;
        }

        var merchantKeyword = string.IsNullOrWhiteSpace(request.MerchantKeyword)
            ? null
            : MerchantNormalizer.NormalizeDescription(request.MerchantKeyword);
        if (string.IsNullOrWhiteSpace(merchantKeyword))
        {
            merchantKeyword = null;
        }
        else if (merchantKeyword.Length > 120)
        {
            return (false, "O termo da regra de alerta deve ter no máximo 120 caracteres.", null);
        }

        var limitCents = request.LimitCents;
        var expression = request.Expression?.Trim();
        if (expression is { Length: > SpendingAlertExpressionParser.MaxExpressionLength })
        {
            return (false, $"A expressão da regra de alerta deve ter no máximo {SpendingAlertExpressionParser.MaxExpressionLength} caracteres.", null);
        }

        if (!string.IsNullOrWhiteSpace(expression) &&
            (limitCents is null || (category is null && merchantKeyword is null)))
        {
            if (SpendingAlertExpressionParser.TryParse(expression, out var parsed) && parsed is not null)
            {
                category ??= parsed.Category;
                merchantKeyword ??= parsed.MerchantKeyword;
                limitCents ??= parsed.LimitCents;
            }
            else if (limitCents is null && SpendingAlertExpressionParser.TryExtractAmountCents(expression, out var parsedCents))
            {
                limitCents = parsedCents;
            }
        }

        if (limitCents is null || limitCents <= 0)
        {
            return (false, "Informe um valor limite maior que zero (ex.: 'me avise quando delivery passar de R$ 300').", null);
        }

        if (category is null && merchantKeyword is null)
        {
            return (false, "Não foi possível identificar a categoria ou termo da regra de alerta.", null);
        }

        if (string.IsNullOrWhiteSpace(expression))
        {
            var subject = merchantKeyword ?? PlanningFormatting.GetCategoryLabel(category!);
            expression = $"Me avise quando {subject} passar de {PlanningFormatting.FormatBrl(limitCents.Value)}";
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var saved = await connection.QuerySingleAsync<SpendingAlertRuleRow>(new CommandDefinition(
            """
            INSERT INTO planning.spending_alert_rule (
                id,
                household_id,
                expression,
                category,
                merchant_keyword,
                limit_cents,
                is_active
            )
            VALUES (
                @Id,
                @HouseholdId,
                @Expression,
                @Category,
                @MerchantKeyword,
                @LimitCents,
                true
            )
            RETURNING
                id AS Id,
                expression AS Expression,
                category AS Category,
                merchant_keyword AS MerchantKeyword,
                limit_cents AS LimitCents,
                is_active AS IsActive,
                created_at AS CreatedAt
            """,
            new
            {
                Id = Guid.CreateVersion7(),
                HouseholdId = householdId,
                Expression = expression,
                Category = category,
                MerchantKeyword = merchantKeyword,
                LimitCents = limitCents.Value
            },
            cancellationToken: cancellationToken));

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var currentMonth = new DateOnly(today.Year, today.Month, 1);
        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, currentMonth, cancellationToken);
        var monthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            currentMonth,
            currentMonth.AddMonths(1),
            cancellationToken);

        return (true, null, MapAlertRule(saved, metrics, monthTxs));
    }

    public async Task<(int StatusCode, string? Error, SpendingAlertRuleDto? Data)> UpdateAlertRuleAsync(
        Guid householdId,
        Guid ruleId,
        UpdateSpendingAlertRuleRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null ||
            (request.IsActive is null &&
             request.Expression is null &&
             request.Category is null &&
             request.MerchantKeyword is null &&
             request.LimitCents is null))
        {
            return (400, "Informe ao menos um campo para atualizar a regra de alerta.", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var existing = await connection.QuerySingleOrDefaultAsync<SpendingAlertRuleRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                expression AS Expression,
                category AS Category,
                merchant_keyword AS MerchantKeyword,
                limit_cents AS LimitCents,
                is_active AS IsActive,
                created_at AS CreatedAt
            FROM planning.spending_alert_rule
            WHERE id = @Id AND household_id = @HouseholdId
            """,
            new { Id = ruleId, HouseholdId = householdId },
            cancellationToken: cancellationToken));

        if (existing is null)
        {
            return (404, "Regra de alerta não encontrada.", null);
        }

        var expression = existing.Expression;
        var category = existing.Category;
        var merchantKeyword = existing.MerchantKeyword;
        var limitCents = existing.LimitCents;
        var isActive = request.IsActive ?? existing.IsActive;

        if (request.Expression is not null)
        {
            var trimmed = request.Expression.Trim();
            if (trimmed.Length == 0 || trimmed.Length > SpendingAlertExpressionParser.MaxExpressionLength)
            {
                return (400, $"A expressão da regra de alerta deve ter entre 1 e {SpendingAlertExpressionParser.MaxExpressionLength} caracteres.", null);
            }

            expression = trimmed;
            if (SpendingAlertExpressionParser.TryParse(trimmed, out var parsed) && parsed is not null)
            {
                category = parsed.Category;
                merchantKeyword = parsed.MerchantKeyword;
                limitCents = parsed.LimitCents;
            }
            else if (request.Category is null && request.MerchantKeyword is null && request.LimitCents is null)
            {
                return (400, "Não foi possível interpretar a expressão da regra de alerta.", null);
            }
        }

        if (request.Category is not null)
        {
            if (string.IsNullOrWhiteSpace(request.Category))
            {
                category = null;
            }
            else if (PlanningFormatting.TryNormalizeCategory(request.Category, out var normalizedCat))
            {
                category = normalizedCat;
            }
            else
            {
                return (400, "Categoria inválida para a regra de alerta.", null);
            }
        }

        if (request.MerchantKeyword is not null)
        {
            var normalizedKeyword = MerchantNormalizer.NormalizeDescription(request.MerchantKeyword);
            if (normalizedKeyword.Length > 120)
            {
                return (400, "O termo da regra de alerta deve ter no máximo 120 caracteres.", null);
            }

            merchantKeyword = string.IsNullOrWhiteSpace(normalizedKeyword) ? null : normalizedKeyword;
        }

        if (request.LimitCents.HasValue)
        {
            limitCents = request.LimitCents.Value;
        }

        if (limitCents <= 0)
        {
            return (400, "Informe um valor limite maior que zero.", null);
        }

        if (category is null && merchantKeyword is null)
        {
            return (400, "Informe uma categoria ou termo para a regra de alerta.", null);
        }

        var updated = await connection.QuerySingleAsync<SpendingAlertRuleRow>(new CommandDefinition(
            """
            UPDATE planning.spending_alert_rule
            SET expression = @Expression,
                category = @Category,
                merchant_keyword = @MerchantKeyword,
                limit_cents = @LimitCents,
                is_active = @IsActive
            WHERE id = @Id AND household_id = @HouseholdId
            RETURNING
                id AS Id,
                expression AS Expression,
                category AS Category,
                merchant_keyword AS MerchantKeyword,
                limit_cents AS LimitCents,
                is_active AS IsActive,
                created_at AS CreatedAt
            """,
            new
            {
                Id = ruleId,
                HouseholdId = householdId,
                Expression = expression,
                Category = category,
                MerchantKeyword = merchantKeyword,
                LimitCents = limitCents,
                IsActive = isActive
            },
            cancellationToken: cancellationToken));

        if (!isActive)
        {
            await alertPublisher.ResolveByPrefixAsync(householdId, $"planning:rule:{ruleId:N}:", cancellationToken);
        }

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var currentMonth = new DateOnly(today.Year, today.Month, 1);
        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, currentMonth, cancellationToken);
        var monthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            currentMonth,
            currentMonth.AddMonths(1),
            cancellationToken);

        return (200, null, MapAlertRule(updated, metrics, monthTxs));
    }

    public async Task<bool> DeleteAlertRuleAsync(
        Guid householdId,
        Guid ruleId,
        CancellationToken cancellationToken)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var affected = await connection.ExecuteAsync(new CommandDefinition(
            "DELETE FROM planning.spending_alert_rule WHERE id = @Id AND household_id = @HouseholdId",
            new { Id = ruleId, HouseholdId = householdId },
            cancellationToken: cancellationToken));

        if (affected == 0)
        {
            return false;
        }

        await alertPublisher.ResolveByPrefixAsync(householdId, $"planning:rule:{ruleId:N}:", cancellationToken);
        return true;
    }

    public async Task<(bool Ok, string? Error, EvaluateAlertsResponse? Data)> EvaluateAlertsAsync(
        Guid householdId,
        string? month,
        CancellationToken cancellationToken)
    {
        if (!PlanningFormatting.TryParseMonth(month, _instanceTimeZone, out var monthStart, out var monthLabel))
        {
            return (false, "Mês inválido; use o formato YYYY-MM.", null);
        }

        var metrics = await bankingReader.GetMonthMetricsAsync(householdId, monthStart, cancellationToken);
        var sixMonthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            monthStart.AddMonths(-5),
            monthStart.AddMonths(1),
            cancellationToken);
        var monthTxs = sixMonthTxs
            .Where(t => t.OccurredOn >= monthStart && t.OccurredOn < monthStart.AddMonths(1))
            .ToList();

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var budgets = (await LoadBudgetsAsync(connection, householdId, cancellationToken))
            .Where(b => b.IsActive)
            .ToList();
        var rules = (await LoadAlertRulesAsync(connection, householdId, cancellationToken))
            .Where(r => r.IsActive)
            .ToList();
        var preferences = await LoadSubscriptionPreferencesAsync(connection, householdId, cancellationToken);

        var raised = 0;
        var resolved = 0;
        var triggered = new List<TriggeredPlanningAlertDto>();

        foreach (var budget in budgets)
        {
            var spentCents = metrics.SpentByCategoryCents.GetValueOrDefault(budget.Category, 0L);
            var usedPercent = budget.MonthLimitCents > 0
                ? Math.Round(spentCents * 100m / budget.MonthLimitCents, 2, MidpointRounding.AwayFromZero)
                : 0m;

            var legacyDedupKey = $"planning:budget:{budget.Category}:{monthLabel}";
            var thresholdDedupKey = $"planning:budget:{budget.Category}:{monthLabel}:threshold";
            var exceededDedupKey = $"planning:budget:{budget.Category}:{monthLabel}:exceeded";
            var categoryLabel = PlanningFormatting.GetCategoryLabel(budget.Category);

            if (spentCents > budget.MonthLimitCents)
            {
                var title = $"Orçamento de {categoryLabel} ultrapassado";
                var message =
                    $"Em {monthLabel}, {categoryLabel} chegou a {PlanningFormatting.FormatBrl(spentCents)}, acima do limite de {PlanningFormatting.FormatBrl(budget.MonthLimitCents)}.";

                await alertPublisher.ResolveAsync(householdId, thresholdDedupKey, cancellationToken);
                await alertPublisher.ResolveAsync(householdId, legacyDedupKey, cancellationToken);
                await alertPublisher.RaiseAsync(
                    new AlertRequest(
                        householdId,
                        exceededDedupKey,
                        "budget_exceeded",
                        "warning",
                        title,
                        message,
                        $"/planning?month={monthLabel}"),
                    cancellationToken);

                raised++;
                triggered.Add(new TriggeredPlanningAlertDto(
                    exceededDedupKey,
                    "budget_exceeded",
                    "warning",
                    title,
                    message,
                    spentCents,
                    budget.MonthLimitCents));
            }
            else if (usedPercent >= budget.AlertThresholdPercent)
            {
                var title = $"Orçamento de {categoryLabel} em {Math.Round(usedPercent, 0, MidpointRounding.AwayFromZero)}%";
                var message =
                    $"Em {monthLabel}, {categoryLabel} já consumiu {PlanningFormatting.FormatBrl(spentCents)} de {PlanningFormatting.FormatBrl(budget.MonthLimitCents)}.";

                await alertPublisher.ResolveAsync(householdId, exceededDedupKey, cancellationToken);
                await alertPublisher.ResolveAsync(householdId, legacyDedupKey, cancellationToken);
                await alertPublisher.RaiseAsync(
                    new AlertRequest(
                        householdId,
                        thresholdDedupKey,
                        "budget_threshold",
                        "warning",
                        title,
                        message,
                        $"/planning?month={monthLabel}"),
                    cancellationToken);

                raised++;
                triggered.Add(new TriggeredPlanningAlertDto(
                    thresholdDedupKey,
                    "budget_threshold",
                    "warning",
                    title,
                    message,
                    spentCents,
                    budget.MonthLimitCents));
            }
            else
            {
                await alertPublisher.ResolveAsync(householdId, thresholdDedupKey, cancellationToken);
                await alertPublisher.ResolveAsync(householdId, exceededDedupKey, cancellationToken);
                await alertPublisher.ResolveAsync(householdId, legacyDedupKey, cancellationToken);
                resolved++;
            }
        }

        foreach (var rule in rules)
        {
            var spentCents = ComputeAlertRuleSpentCents(rule, metrics, monthTxs);
            var dedupKey = $"planning:rule:{rule.Id:N}:{monthLabel}";

            if (spentCents >= rule.LimitCents)
            {
                var subject = rule.MerchantKeyword ?? PlanningFormatting.GetCategoryLabel(rule.Category ?? "other");
                var title = $"Alerta de gasto: {subject}";
                var message =
                    $"Em {monthLabel}, os gastos com {subject} atingiram {PlanningFormatting.FormatBrl(spentCents)}, superando o limite configurado de {PlanningFormatting.FormatBrl(rule.LimitCents)} ({rule.Expression}).";

                await alertPublisher.RaiseAsync(
                    new AlertRequest(
                        householdId,
                        dedupKey,
                        "spending_rule",
                        "warning",
                        title,
                        message,
                        $"/planning?month={monthLabel}"),
                    cancellationToken);

                raised++;
                triggered.Add(new TriggeredPlanningAlertDto(
                    dedupKey,
                    "spending_rule",
                    "warning",
                    title,
                    message,
                    spentCents,
                    rule.LimitCents));
            }
            else
            {
                await alertPublisher.ResolveAsync(householdId, dedupKey, cancellationToken);
                resolved++;
            }
        }

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var referenceDate = ResolveReferenceDateForMonth(monthStart, today);
        var radar = BuildSubscriptionsRadar(monthLabel, monthStart, referenceDate, sixMonthTxs, preferences);
        var monthEndExclusive = monthStart.AddMonths(1);

        foreach (var increase in radar.PriceIncreases)
        {
            var dedupKey = $"planning:sub-increase:{increase.MerchantNormalized}:{monthLabel}";
            if (increase.DetectedOn >= monthStart && increase.DetectedOn < monthEndExclusive)
            {
                var pctText = increase.IncreasePercent.ToString("0.##", CultureInfo.InvariantCulture).Replace('.', ',');
                var title = $"Aumento silencioso: {increase.DisplayName}";
                var message =
                    $"Em {monthLabel}, {increase.DisplayName} subiu de {PlanningFormatting.FormatBrl(increase.PreviousAmountCents)} para {PlanningFormatting.FormatBrl(increase.CurrentAmountCents)} (+{pctText}%, impacto anual de {PlanningFormatting.FormatBrl(increase.AnnualImpactCents)}).";

                await alertPublisher.RaiseAsync(
                    new AlertRequest(
                        householdId,
                        dedupKey,
                        "subscription_price_increase",
                        "warning",
                        title,
                        message,
                        $"/planning?month={monthLabel}"),
                    cancellationToken);

                raised++;
                triggered.Add(new TriggeredPlanningAlertDto(
                    dedupKey,
                    "subscription_price_increase",
                    "warning",
                    title,
                    message,
                    increase.CurrentAmountCents,
                    increase.PreviousAmountCents));
            }
        }

        return (true, null, new EvaluateAlertsResponse(
            monthLabel,
            budgets.Count,
            rules.Count,
            raised,
            resolved,
            triggered));
    }

    public async Task<(bool Ok, string? Error, SubscriptionsRadarResponse? Data)> GetSubscriptionsRadarAsync(
        Guid householdId,
        string? month,
        CancellationToken cancellationToken)
    {
        if (!PlanningFormatting.TryParseMonth(month, _instanceTimeZone, out var monthStart, out var monthLabel))
        {
            return (false, "Mês inválido; use o formato YYYY-MM.", null);
        }

        var sixMonthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            monthStart.AddMonths(-5),
            monthStart.AddMonths(1),
            cancellationToken);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var preferences = await LoadSubscriptionPreferencesAsync(connection, householdId, cancellationToken);
        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var referenceDate = ResolveReferenceDateForMonth(monthStart, today);

        var radar = BuildSubscriptionsRadar(monthLabel, monthStart, referenceDate, sixMonthTxs, preferences);
        return (true, null, radar);
    }

    public async Task<(bool Ok, string? Error, SubscriptionPreferenceDto? Data)> UpsertSubscriptionPreferenceAsync(
        Guid householdId,
        UpsertSubscriptionPreferenceRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null || string.IsNullOrWhiteSpace(request.MerchantNormalized))
        {
            return (false, "Informe o identificador normalizado do estabelecimento.", null);
        }

        var merchantNormalized = MerchantNormalizer.NormalizeDescription(request.MerchantNormalized);
        if (string.IsNullOrWhiteSpace(merchantNormalized) || merchantNormalized.Length > 120)
        {
            return (false, "O nome normalizado do estabelecimento deve ter entre 1 e 120 caracteres.", null);
        }

        var status = request.Status?.Trim().ToLowerInvariant();
        if (status is not ("confirmed" or "ignored" or "canceled"))
        {
            return (false, "Status inválido; use 'confirmed', 'ignored' ou 'canceled'.", null);
        }

        if (request.ExpectedDay.HasValue && request.ExpectedDay.Value is < 1 or > 31)
        {
            return (false, "O dia esperado de cobrança deve estar entre 1 e 31.", null);
        }

        var notes = string.IsNullOrWhiteSpace(request.Notes) ? null : request.Notes.Trim();
        if (notes is { Length: > 500 })
        {
            return (false, "As observações devem ter no máximo 500 caracteres.", null);
        }

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var saved = await connection.QuerySingleAsync<SubscriptionPreferenceRow>(new CommandDefinition(
            """
            INSERT INTO planning.subscription_preference (
                id,
                household_id,
                merchant_normalized,
                status,
                expected_day,
                notes,
                updated_at
            )
            VALUES (
                @Id,
                @HouseholdId,
                @MerchantNormalized,
                @Status,
                @ExpectedDay,
                @Notes,
                now()
            )
            ON CONFLICT (household_id, merchant_normalized) DO UPDATE
            SET status = EXCLUDED.status,
                expected_day = EXCLUDED.expected_day,
                notes = EXCLUDED.notes,
                updated_at = now()
            RETURNING
                id AS Id,
                merchant_normalized AS MerchantNormalized,
                status AS Status,
                expected_day AS ExpectedDay,
                notes AS Notes,
                updated_at AS UpdatedAt
            """,
            new
            {
                Id = Guid.CreateVersion7(),
                HouseholdId = householdId,
                MerchantNormalized = merchantNormalized,
                Status = status,
                request.ExpectedDay,
                Notes = notes
            },
            cancellationToken: cancellationToken));

        if (status is "ignored" or "canceled")
        {
            await alertPublisher.ResolveByPrefixAsync(
                householdId,
                $"planning:sub-increase:{merchantNormalized}:",
                cancellationToken);
        }

        return (true, null, new SubscriptionPreferenceDto(
            saved.Id,
            saved.MerchantNormalized,
            saved.Status,
            saved.ExpectedDay,
            saved.Notes,
            saved.UpdatedAt));
    }

    public async Task<EmergencyReserveResponse> GetEmergencyReserveAsync(
        Guid householdId,
        CancellationToken cancellationToken)
    {
        var (essentialMonths, savingsBalanceCents) = await LoadEmergencyReserveInputsAsync(householdId, cancellationToken);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var configRow = await LoadEmergencyReserveConfigAsync(connection, householdId, cancellationToken);
        GoalRow? linkedGoal = null;
        if (configRow?.LinkedGoalId is { } linkedId)
        {
            linkedGoal = await LoadGoalByIdAsync(connection, householdId, linkedId, cancellationToken);
        }

        return BuildEmergencyReserve(
            essentialMonths,
            savingsBalanceCents,
            configRow?.TargetMonths ?? 6,
            configRow?.IncludeSavingsAccounts ?? true,
            configRow?.MonthlyContributionCents,
            linkedGoal?.Id,
            linkedGoal?.Name,
            linkedGoal?.CurrentCents ?? 0L);
    }

    public async Task<(int StatusCode, string? Error, string? ErrorCode, EmergencyReserveResponse? Data)> UpsertEmergencyReserveAsync(
        Guid householdId,
        UpsertEmergencyReserveRequest? request,
        CancellationToken cancellationToken)
    {
        if (request is null || request.TargetMonths is not (3 or 6 or 12))
        {
            return (400, "O prazo da reserva de emergência deve ser 3, 6 ou 12 meses.", "invalid_emergency_reserve", null);
        }

        if (request.MonthlyContributionCents is < 0)
        {
            return (400, "O aporte mensal planejado não pode ser negativo.", "invalid_emergency_reserve", null);
        }

        var includeSavings = request.IncludeSavingsAccounts ?? true;
        var (essentialMonths, savingsBalanceCents) = await LoadEmergencyReserveInputsAsync(householdId, cancellationToken);
        var baselineCents = ComputeEssentialBaselineCents(essentialMonths);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        await using var dbTx = await connection.BeginTransactionAsync(cancellationToken);

        GoalRow? linkedGoal = null;
        if (request.GoalId.HasValue && request.GoalId.Value != Guid.Empty)
        {
            linkedGoal = await LoadGoalByIdAsync(connection, householdId, request.GoalId.Value, cancellationToken, dbTx);
            if (linkedGoal is null)
            {
                await dbTx.RollbackAsync(cancellationToken);
                return (404, "Meta vinculada não encontrada.", "goal_not_found", null);
            }
        }
        else if (request.CreateGoalIfMissing == true)
        {
            linkedGoal = await connection.QuerySingleOrDefaultAsync<GoalRow>(new CommandDefinition(
                """
                SELECT
                    id AS Id,
                    name AS Name,
                    target_cents AS TargetCents,
                    current_cents AS CurrentCents,
                    target_date AS TargetDate,
                    is_completed AS IsCompleted,
                    created_at AS CreatedAt,
                    updated_at AS UpdatedAt
                FROM planning.goal
                WHERE household_id = @HouseholdId
                  AND lower(name) = lower('Reserva de Emergência')
                ORDER BY is_completed ASC, created_at DESC
                LIMIT 1
                """,
                new { HouseholdId = householdId },
                transaction: dbTx,
                cancellationToken: cancellationToken));

            var targetGoalCents = Math.Max(100L, SafeDecimalToInt64((decimal)baselineCents * request.TargetMonths));
            if (linkedGoal is null)
            {
                linkedGoal = await connection.QuerySingleAsync<GoalRow>(new CommandDefinition(
                    """
                    INSERT INTO planning.goal (
                        id,
                        household_id,
                        name,
                        target_cents,
                        current_cents,
                        target_date,
                        is_completed
                    )
                    VALUES (
                        @Id,
                        @HouseholdId,
                        'Reserva de Emergência',
                        @TargetCents,
                        0,
                        NULL,
                        false
                    )
                    RETURNING
                        id AS Id,
                        name AS Name,
                        target_cents AS TargetCents,
                        current_cents AS CurrentCents,
                        target_date AS TargetDate,
                        is_completed AS IsCompleted,
                        created_at AS CreatedAt,
                        updated_at AS UpdatedAt
                    """,
                    new
                    {
                        Id = Guid.CreateVersion7(),
                        HouseholdId = householdId,
                        TargetCents = targetGoalCents
                    },
                    transaction: dbTx,
                    cancellationToken: cancellationToken));
            }
        }

        await connection.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO planning.emergency_reserve (
                household_id,
                target_months,
                linked_goal_id,
                include_savings_accounts,
                monthly_contribution_cents,
                updated_at
            )
            VALUES (
                @HouseholdId,
                @TargetMonths,
                @LinkedGoalId,
                @IncludeSavingsAccounts,
                @MonthlyContributionCents,
                now()
            )
            ON CONFLICT (household_id) DO UPDATE
            SET target_months = EXCLUDED.target_months,
                linked_goal_id = EXCLUDED.linked_goal_id,
                include_savings_accounts = EXCLUDED.include_savings_accounts,
                monthly_contribution_cents = EXCLUDED.monthly_contribution_cents,
                updated_at = now()
            """,
            new
            {
                HouseholdId = householdId,
                request.TargetMonths,
                LinkedGoalId = linkedGoal?.Id,
                IncludeSavingsAccounts = includeSavings,
                request.MonthlyContributionCents
            },
            transaction: dbTx,
            cancellationToken: cancellationToken));

        await dbTx.CommitAsync(cancellationToken);

        var response = BuildEmergencyReserve(
            essentialMonths,
            savingsBalanceCents,
            request.TargetMonths,
            includeSavings,
            request.MonthlyContributionCents,
            linkedGoal?.Id,
            linkedGoal?.Name,
            linkedGoal?.CurrentCents ?? 0L);

        return (200, null, null, response);
    }

    public async Task<PlanningCommitmentsSnapshot> GetCommitmentsSnapshotAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var goals = await LoadGoalsAsync(connection, householdId, cancellationToken);
        var budgets = await LoadBudgetsAsync(connection, householdId, cancellationToken);

        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        long activeGoalsMonthly = 0;
        var activeGoalsCount = 0;

        foreach (var row in goals.Where(g => !g.IsCompleted))
        {
            activeGoalsCount++;
            var dto = MapGoal(row, today);
            if (dto.SuggestedMonthlyCents is > 0)
            {
                activeGoalsMonthly = SafeAdd(activeGoalsMonthly, dto.SuggestedMonthlyCents.Value);
            }
            else if (dto.RemainingCents > 0)
            {
                activeGoalsMonthly = SafeAdd(activeGoalsMonthly, decimal.ToInt64(Math.Ceiling(dto.RemainingCents / 12m)));
            }
        }

        var activeBudgets = budgets
            .Where(b => b.IsActive)
            .ToDictionary(b => b.Category, b => b.MonthLimitCents, StringComparer.Ordinal);

        return new PlanningCommitmentsSnapshot(activeGoalsMonthly, activeGoalsCount, activeBudgets);
    }

    public async Task<PlanningSubscriptionsInsight> GetSubscriptionsInsightAsync(
        Guid householdId,
        DateOnly monthStart,
        CancellationToken cancellationToken = default)
    {
        var normalizedMonth = new DateOnly(monthStart.Year, monthStart.Month, 1);
        var monthLabel = normalizedMonth.ToString("yyyy-MM", CultureInfo.InvariantCulture);
        var sixMonthTxs = await bankingReader.GetTransactionsInRangeAsync(
            householdId,
            normalizedMonth.AddMonths(-5),
            normalizedMonth.AddMonths(1),
            cancellationToken);

        await using var connection = await dataSource.OpenConnectionAsync(cancellationToken);
        var preferences = await LoadSubscriptionPreferencesAsync(connection, householdId, cancellationToken);
        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var referenceDate = ResolveReferenceDateForMonth(normalizedMonth, today);
        var radar = BuildSubscriptionsRadar(monthLabel, normalizedMonth, referenceDate, sixMonthTxs, preferences);

        var increases = radar.PriceIncreases
            .Select(i => new PlanningSubscriptionIncreaseInsight(
                i.DisplayName,
                i.PreviousAmountCents,
                i.CurrentAmountCents,
                i.IncreaseCents,
                i.IncreasePercent,
                i.AnnualImpactCents))
            .ToList();

        return new PlanningSubscriptionsInsight(
            monthLabel,
            radar.ActiveCount,
            radar.MonthlyTotalCents,
            radar.AnnualTotalCents,
            increases);
    }

    public async Task<PlanningEmergencyReserveInsight> GetEmergencyReserveInsightAsync(
        Guid householdId,
        CancellationToken cancellationToken = default)
    {
        var reserve = await GetEmergencyReserveAsync(householdId, cancellationToken);
        return new PlanningEmergencyReserveInsight(
            reserve.MonthlyEssentialBaselineCents,
            reserve.SelectedTargetMonths,
            reserve.TargetCents,
            reserve.CurrentReserveCents,
            reserve.MissingCents,
            reserve.CoveredMonths,
            reserve.ProgressPercent);
    }

    private async Task<(IReadOnlyList<long> EssentialMonths, long SavingsBalanceCents)> LoadEmergencyReserveInputsAsync(
        Guid householdId,
        CancellationToken cancellationToken)
    {
        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var currentMonth = new DateOnly(today.Year, today.Month, 1);

        var anchorMonth = currentMonth;
        var currentMetrics = await bankingReader.GetMonthMetricsAsync(householdId, currentMonth, cancellationToken);
        if (currentMetrics.SpentCents == 0 && currentMetrics.ReceivedCents == 0)
        {
            var recent = await bankingReader.GetTransactionsInRangeAsync(
                householdId,
                currentMonth.AddMonths(-24),
                currentMonth.AddMonths(1),
                cancellationToken);
            if (recent.Count > 0)
            {
                var latestDate = recent.Max(t => t.OccurredOn);
                anchorMonth = new DateOnly(latestDate.Year, latestDate.Month, 1);
            }
        }

        var essentialPerActiveMonth = new List<long>(3);
        for (var offset = 0; offset < 3; offset++)
        {
            var m = anchorMonth.AddMonths(-offset);
            var metrics = offset == 0 && anchorMonth == currentMonth
                ? currentMetrics
                : await bankingReader.GetMonthMetricsAsync(householdId, m, cancellationToken);

            if (metrics.SpentCents > 0 || metrics.ReceivedCents > 0)
            {
                essentialPerActiveMonth.Add(Math.Max(0L, metrics.EssentialSpentCents));
            }
        }

        var savingsBalance = bankingInsights is not null
            ? await bankingInsights.GetSavingsAccountsBalanceCentsAsync(householdId, cancellationToken)
            : 0L;

        return (essentialPerActiveMonth, savingsBalance);
    }

    internal static EmergencyReserveResponse BuildEmergencyReserve(
        IReadOnlyList<long> monthlyEssentialSamplesCents,
        long savingsAccountsBalanceCents,
        int selectedTargetMonths,
        bool includeSavingsAccounts,
        long? monthlyContributionCents,
        Guid? linkedGoalId,
        string? linkedGoalName,
        long linkedGoalCurrentCents)
    {
        var safeTargetMonths = selectedTargetMonths is 3 or 6 or 12 ? selectedTargetMonths : 6;
        var monthsAnalyzed = monthlyEssentialSamplesCents.Count;
        var baselineCents = ComputeEssentialBaselineCents(monthlyEssentialSamplesCents);

        var safeSavings = Math.Max(0L, savingsAccountsBalanceCents);
        var safeGoalCurrent = linkedGoalId.HasValue ? Math.Max(0L, linkedGoalCurrentCents) : 0L;
        var currentReserveCents = SafeAdd(includeSavingsAccounts ? safeSavings : 0L, safeGoalCurrent);

        var targetCents = SafeDecimalToInt64((decimal)baselineCents * safeTargetMonths);
        var missingCents = Math.Max(0L, SafeSubtract(targetCents, currentReserveCents));

        var progressPercent = targetCents > 0
            ? Math.Round(currentReserveCents * 100m / targetCents, 2, MidpointRounding.AwayFromZero)
            : (currentReserveCents > 0 ? 100m : 0m);

        var coveredMonths = baselineCents > 0
            ? Math.Round((decimal)currentReserveCents / baselineCents, 2, MidpointRounding.AwayFromZero)
            : 0m;

        long suggestedMonthlyCents = 0;
        if (missingCents > 0)
        {
            suggestedMonthlyCents = monthlyContributionCents is > 0
                ? monthlyContributionCents.Value
                : decimal.ToInt64(Math.Ceiling(missingCents / 12m));
        }

        var defaultPaceCents = monthlyContributionCents is > 0
            ? monthlyContributionCents.Value
            : suggestedMonthlyCents > 0
                ? suggestedMonthlyCents
                : (baselineCents > 0 ? decimal.ToInt64(Math.Ceiling(baselineCents * 0.25m)) : 0L);

        var estimatedMonthsToTarget = missingCents == 0
            ? 0
            : (defaultPaceCents > 0 ? (int)Math.Ceiling((decimal)missingCents / defaultPaceCents) : 0);

        (int Months, string Label, string Profile)[] tierSpecs =
        [
            (3, "3 meses (colchão inicial)", "Renda muito estável ou primeira etapa da reserva"),
            (6, "6 meses (recomendado)", "CLT e famílias com custos fixos moderados"),
            (12, "12 meses (proteção ampliada)", "Autônomos, PJ ou renda variável")
        ];

        var tiers = new List<EmergencyReserveTierDto>(tierSpecs.Length);
        foreach (var (tierMonths, label, profile) in tierSpecs)
        {
            var tierTarget = SafeDecimalToInt64((decimal)baselineCents * tierMonths);
            var tierMissing = Math.Max(0L, SafeSubtract(tierTarget, currentReserveCents));
            var tierProgress = tierTarget > 0
                ? Math.Min(100m, Math.Round(currentReserveCents * 100m / tierTarget, 2, MidpointRounding.AwayFromZero))
                : (currentReserveCents > 0 ? 100m : 0m);
            var isReached = tierTarget > 0 && currentReserveCents >= tierTarget;
            var tierPace = monthlyContributionCents is > 0
                ? monthlyContributionCents.Value
                : (tierMissing > 0 ? decimal.ToInt64(Math.Ceiling(tierMissing / 12m)) : 0L);
            var tierMonthsToReach = tierMissing == 0
                ? 0
                : (tierPace > 0 ? (int)Math.Ceiling((decimal)tierMissing / tierPace) : 0);

            tiers.Add(new EmergencyReserveTierDto(
                tierMonths,
                label,
                profile,
                tierTarget,
                tierMissing,
                tierProgress,
                isReached,
                tierMonthsToReach));
        }

        return new EmergencyReserveResponse(
            baselineCents,
            monthsAnalyzed,
            safeTargetMonths,
            targetCents,
            currentReserveCents,
            missingCents,
            progressPercent,
            coveredMonths,
            safeSavings,
            linkedGoalId,
            linkedGoalName,
            includeSavingsAccounts,
            monthlyContributionCents,
            suggestedMonthlyCents,
            estimatedMonthsToTarget,
            tiers);
    }

    internal static long ComputeEssentialBaselineCents(IReadOnlyList<long> monthlyEssentialSamplesCents)
    {
        if (monthlyEssentialSamplesCents.Count == 0)
        {
            return 0;
        }

        var avg = monthlyEssentialSamplesCents.Average(v => (decimal)Math.Max(0L, v));
        return SafeDecimalToInt64(Math.Round(avg, 0, MidpointRounding.AwayFromZero));
    }

    private static Rule503020Dto ComputeRule503020(BankingMonthMetrics metrics)
    {
        var needsCents = Math.Max(0L, metrics.EssentialSpentCents);
        var wantsCents = Math.Max(0L, metrics.ImportantSpentCents + metrics.FlexibleSpentCents);
        var savingsCents = Math.Max(0L, metrics.LeftoverCents);
        var unclassifiedSpentCents = Math.Max(0L, metrics.SpentCents - (needsCents + wantsCents));

        var baseCents = metrics.ReceivedCents > 0
            ? metrics.ReceivedCents
            : needsCents + wantsCents + savingsCents;

        decimal needsPct = 0m;
        decimal wantsPct = 0m;
        decimal savingsPct = 0m;

        if (baseCents > 0)
        {
            needsPct = Math.Round(needsCents * 100m / baseCents, 2, MidpointRounding.AwayFromZero);
            wantsPct = Math.Round(wantsCents * 100m / baseCents, 2, MidpointRounding.AwayFromZero);
            savingsPct = Math.Round(savingsCents * 100m / baseCents, 2, MidpointRounding.AwayFromZero);
        }

        return new Rule503020Dto(
            needsCents,
            wantsCents,
            savingsCents,
            baseCents,
            unclassifiedSpentCents,
            needsPct,
            wantsPct,
            savingsPct,
            50m,
            30m,
            20m);
    }

    private MonthProjectionDto ComputeProjection(
        DateOnly monthStart,
        string monthLabel,
        BankingMonthMetrics metrics)
    {
        var today = PlanningFormatting.TodayInTimeZone(_instanceTimeZone);
        var daysInMonth = DateTime.DaysInMonth(monthStart.Year, monthStart.Month);

        var regularSpentCents = Math.Max(0L, metrics.SpentCents - metrics.AtypicalSpentCents);
        var atypicalSpentCents = Math.Max(0L, metrics.AtypicalSpentCents);

        int elapsedDays;
        bool isClosedMonth;
        if (monthStart.Year < today.Year || (monthStart.Year == today.Year && monthStart.Month < today.Month))
        {
            elapsedDays = daysInMonth;
            isClosedMonth = true;
        }
        else if (monthStart.Year == today.Year && monthStart.Month == today.Month)
        {
            elapsedDays = Math.Clamp(today.Day, 1, daysInMonth);
            isClosedMonth = false;
        }
        else
        {
            elapsedDays = 0;
            isClosedMonth = false;
        }

        var remainingDays = Math.Max(0, daysInMonth - elapsedDays);

        long dailyAverageCents;
        long projectedMonthEndSpentCents;
        if (elapsedDays > 0)
        {
            var dailyAverageDecimal = (decimal)regularSpentCents / elapsedDays;
            dailyAverageCents = SafeDecimalToInt64(Math.Round(dailyAverageDecimal, 0, MidpointRounding.AwayFromZero));
            if (isClosedMonth)
            {
                projectedMonthEndSpentCents = metrics.SpentCents;
            }
            else
            {
                var projectedRegular = SafeDecimalToInt64(Math.Round(dailyAverageDecimal * daysInMonth, 0, MidpointRounding.AwayFromZero));
                projectedMonthEndSpentCents = SafeAdd(projectedRegular, atypicalSpentCents);
            }
        }
        else
        {
            dailyAverageCents = 0;
            projectedMonthEndSpentCents = metrics.SpentCents;
        }

        var projectedLeftoverCents = SafeSubtract(metrics.ReceivedCents, projectedMonthEndSpentCents);

        return new MonthProjectionDto(
            monthLabel,
            metrics.SpentCents,
            regularSpentCents,
            atypicalSpentCents,
            dailyAverageCents,
            projectedMonthEndSpentCents,
            projectedLeftoverCents,
            elapsedDays,
            daysInMonth,
            remainingDays,
            isClosedMonth);
    }

    private static MonthOverMonthDto ComputeMonthOverMonth(
        string currentMonthLabel,
        DateOnly prevMonthStart,
        BankingMonthMetrics current,
        BankingMonthMetrics previous)
    {
        var prevLabel = prevMonthStart.ToString("yyyy-MM", CultureInfo.InvariantCulture);
        var spentDeltaCents = current.SpentCents - previous.SpentCents;
        var spentDeltaPercent = ComputeDeltaPercent(current.SpentCents, previous.SpentCents);

        var allCategories = current.SpentByCategoryCents.Keys
            .Union(previous.SpentByCategoryCents.Keys, StringComparer.Ordinal)
            .ToList();

        var categoryDeltas = allCategories
            .Select(category =>
            {
                var curr = current.SpentByCategoryCents.GetValueOrDefault(category, 0L);
                var prev = previous.SpentByCategoryCents.GetValueOrDefault(category, 0L);
                var delta = curr - prev;
                var deltaPct = ComputeDeltaPercent(curr, prev);
                return new CategoryDeltaDto(
                    category,
                    PlanningFormatting.GetCategoryLabel(category),
                    curr,
                    prev,
                    delta,
                    deltaPct);
            })
            .OrderByDescending(d => SafeAbs(d.DeltaCents))
            .ThenByDescending(d => d.CurrentSpentCents)
            .ToList();

        return new MonthOverMonthDto(
            currentMonthLabel,
            prevLabel,
            current.SpentCents,
            previous.SpentCents,
            spentDeltaCents,
            spentDeltaPercent,
            current.ReceivedCents,
            previous.ReceivedCents,
            current.ReceivedCents - previous.ReceivedCents,
            current.LeftoverCents,
            previous.LeftoverCents,
            current.LeftoverCents - previous.LeftoverCents,
            categoryDeltas);
    }

    private static decimal ComputeDeltaPercent(long current, long previous)
    {
        if (previous > 0)
        {
            return Math.Round((current - previous) * 100m / previous, 2, MidpointRounding.AwayFromZero);
        }

        return current > 0 ? 100m : 0m;
    }

    private static List<CalendarHeatmapDayDto> ComputeCalendarHeatmap(
        DateOnly monthStart,
        BankingMonthMetrics metrics)
    {
        var daysInMonth = DateTime.DaysInMonth(monthStart.Year, monthStart.Month);
        var rawDays = new List<(DateOnly Date, long SpentCents)>(daysInMonth);
        long maxSpent = 0;

        for (var day = 1; day <= daysInMonth; day++)
        {
            var date = new DateOnly(monthStart.Year, monthStart.Month, day);
            var spent = metrics.DailySpendingCents.TryGetValue(date, out var value)
                ? Math.Max(0L, value)
                : 0L;
            if (spent > maxSpent)
            {
                maxSpent = spent;
            }

            rawDays.Add((date, spent));
        }

        var result = new List<CalendarHeatmapDayDto>(daysInMonth);
        foreach (var (date, spent) in rawDays)
        {
            var intensity = 0;
            if (spent > 0 && maxSpent > 0)
            {
                var ratio = (decimal)spent / maxSpent;
                intensity = ratio <= 0.20m ? 1
                    : ratio <= 0.40m ? 2
                    : ratio <= 0.60m ? 3
                    : ratio <= 0.80m ? 4
                    : 5;
            }

            result.Add(new CalendarHeatmapDayDto(date, spent, intensity));
        }

        return result;
    }

    internal static List<DetectedSubscriptionDto> DetectSubscriptions(
        IReadOnlyList<BankingTransactionFact> transactions,
        DateOnly referenceMonthStart) =>
        BuildSubscriptionsRadar(
            referenceMonthStart.ToString("yyyy-MM", CultureInfo.InvariantCulture),
            referenceMonthStart,
            new DateOnly(
                referenceMonthStart.Year,
                referenceMonthStart.Month,
                DateTime.DaysInMonth(referenceMonthStart.Year, referenceMonthStart.Month)),
            transactions,
            new Dictionary<string, SubscriptionPreferenceRow>(StringComparer.Ordinal))
            .Subscriptions
            .ToList();

    internal static SubscriptionsRadarResponse BuildSubscriptionsRadar(
        string monthLabel,
        DateOnly referenceMonthStart,
        DateOnly referenceDate,
        IReadOnlyList<BankingTransactionFact> transactions,
        IReadOnlyDictionary<string, SubscriptionPreferenceRow> preferences)
    {
        var grouped = transactions
            .Where(t => string.Equals(t.Kind, "expense", StringComparison.OrdinalIgnoreCase) && t.AmountCents < 0)
            .Select(t => (Tx: t, Normalized: MerchantNormalizer.NormalizeDescription(t.Description)))
            .Where(x => !string.IsNullOrWhiteSpace(x.Normalized))
            .GroupBy(x => x.Normalized, StringComparer.Ordinal);

        var detected = new List<DetectedSubscriptionDto>();
        var priceIncreases = new List<SubscriptionPriceIncreaseDto>();
        var dueCalendar = new List<SubscriptionDueCalendarItemDto>();
        var ignoredMerchants = preferences.Values
            .Where(p => p.Status is "ignored" or "canceled")
            .Select(p => p.MerchantNormalized)
            .ToHashSet(StringComparer.Ordinal);

        foreach (var group in grouped)
        {
            preferences.TryGetValue(group.Key, out var pref);
            if (pref is not null && pref.Status is "ignored" or "canceled")
            {
                ignoredMerchants.Add(group.Key);
                continue;
            }

            var isConfirmed = pref is not null && string.Equals(pref.Status, "confirmed", StringComparison.Ordinal);
            var items = group.Select(x => x.Tx).OrderBy(x => x.OccurredOn).ToList();
            var byMonth = items
                .GroupBy(t => (t.OccurredOn.Year, t.OccurredOn.Month))
                .OrderBy(g => g.Key.Year)
                .ThenBy(g => g.Key.Month)
                .ToList();

            if (byMonth.Count < 2 && !isConfirmed)
            {
                continue;
            }

            if (!isConfirmed)
            {
                var maxChargesInSingleMonth = byMonth.Max(m => m.Count());
                var avgChargesPerMonth = (decimal)items.Count / byMonth.Count;
                if (maxChargesInSingleMonth > 2 || avgChargesPerMonth > 1.5m)
                {
                    continue;
                }
            }

            var latest = items[^1];
            var category = items
                .Where(t => !string.IsNullOrWhiteSpace(t.Category))
                .GroupBy(t => t.Category!, StringComparer.Ordinal)
                .OrderByDescending(g => g.Count())
                .Select(g => g.Key)
                .FirstOrDefault() ?? "services";

            var matchesSubscriptionKeyword = SubscriptionUnusedKeywords.Any(kw =>
                group.Key.Contains(kw, StringComparison.Ordinal));

            var monthlyRepresentatives = byMonth
                .Select(m => m.OrderBy(t => t.OccurredOn).Last())
                .ToList();

            var monthlyAmounts = monthlyRepresentatives
                .Select(t => SafeAbs(t.AmountCents))
                .ToList();

            if (!isConfirmed && !IsRecurringAmountSeries(
                monthlyAmounts,
                monthlyRepresentatives,
                matchesSubscriptionKeyword,
                category))
            {
                continue;
            }

            var currentAmountCents = monthlyAmounts[^1];
            long? previousAmountCents = monthlyAmounts.Count >= 2 ? monthlyAmounts[^2] : null;
            var priceChangeCents = previousAmountCents.HasValue
                ? SafeSubtract(currentAmountCents, previousAmountCents.Value)
                : 0L;
            var priceChangePercent = previousAmountCents is > 0
                ? Math.Round(priceChangeCents * 100m / previousAmountCents.Value, 2, MidpointRounding.AwayFromZero)
                : 0m;

            var hasPriceIncrease = previousAmountCents is > 0 &&
                                   priceChangeCents >= 100 &&
                                   priceChangePercent >= 3.0m;

            var absAllCharges = items.Select(t => SafeAbs(t.AmountCents)).ToList();
            var estimatedMonthlyCents = hasPriceIncrease
                ? currentAmountCents
                : SafeDecimalToInt64(Math.Round(
                    absAllCharges.Average(a => (decimal)a),
                    0,
                    MidpointRounding.AwayFromZero));
            var estimatedAnnualCents = SafeDecimalToInt64((decimal)estimatedMonthlyCents * 12m);

            var averageDay = decimal.ToInt32(Math.Round(
                items.Average(t => (decimal)t.OccurredOn.Day),
                0,
                MidpointRounding.AwayFromZero));

            var expectedDay = Math.Clamp(pref?.ExpectedDay ?? averageDay, 1, 31);
            var nextChargeMonth = new DateOnly(latest.OccurredOn.Year, latest.OccurredOn.Month, 1).AddMonths(1);
            var nextExpectedOn = new DateOnly(
                nextChargeMonth.Year,
                nextChargeMonth.Month,
                Math.Min(expectedDay, DateTime.DaysInMonth(nextChargeMonth.Year, nextChargeMonth.Month)));
            var daysUntilNextCharge = nextExpectedOn.DayNumber - referenceDate.DayNumber;

            var chargedInReferenceMonth = byMonth.Any(m =>
                m.Key.Year == referenceMonthStart.Year && m.Key.Month == referenceMonthStart.Month);

            var possiblyUnused = false;
            string? unusedReason = null;

            if (!chargedInReferenceMonth && byMonth.Count >= 2)
            {
                possiblyUnused = true;
                unusedReason = "Cobrada nos meses anteriores sem registro neste mês; vale conferir se continua ativa.";
            }
            else if (!isConfirmed &&
                     (matchesSubscriptionKeyword ||
                      (category is "services" or "leisure" or "other" && byMonth.Count >= 3)))
            {
                possiblyUnused = true;
                unusedReason = "Cobrança recorrente automática; revise se ainda utiliza este serviço.";
            }

            var subDto = new DetectedSubscriptionDto(
                group.Key,
                latest.Description,
                category,
                PlanningFormatting.GetCategoryLabel(category),
                estimatedMonthlyCents,
                estimatedAnnualCents,
                items.Count,
                byMonth.Count,
                latest.OccurredOn,
                averageDay,
                possiblyUnused,
                unusedReason,
                previousAmountCents,
                currentAmountCents,
                priceChangeCents,
                priceChangePercent,
                hasPriceIncrease,
                nextExpectedOn,
                daysUntilNextCharge,
                "monthly",
                pref?.Status);

            detected.Add(subDto);

            if (hasPriceIncrease && previousAmountCents.HasValue)
            {
                var annualImpact = SafeDecimalToInt64((decimal)priceChangeCents * 12m);
                priceIncreases.Add(new SubscriptionPriceIncreaseDto(
                    group.Key,
                    latest.Description,
                    previousAmountCents.Value,
                    currentAmountCents,
                    priceChangeCents,
                    priceChangePercent,
                    annualImpact,
                    latest.OccurredOn));
            }

            var dueStatus = daysUntilNextCharge < 0
                ? "overdue"
                : daysUntilNextCharge == 0
                    ? "due_today"
                    : daysUntilNextCharge <= 3
                        ? "due_soon"
                        : "upcoming";

            dueCalendar.Add(new SubscriptionDueCalendarItemDto(
                group.Key,
                latest.Description,
                nextExpectedOn,
                daysUntilNextCharge,
                currentAmountCents,
                dueStatus));
        }

        var orderedSubs = detected
            .OrderByDescending(s => s.EstimatedMonthlyCents)
            .ThenBy(s => s.MerchantNormalized, StringComparer.Ordinal)
            .ToList();

        var orderedIncreases = priceIncreases
            .OrderByDescending(p => p.AnnualImpactCents)
            .ThenByDescending(p => p.IncreasePercent)
            .ThenBy(p => p.MerchantNormalized, StringComparer.Ordinal)
            .ToList();

        var orderedCalendar = dueCalendar
            .OrderBy(c => c.ExpectedOn)
            .ThenBy(c => c.MerchantNormalized, StringComparer.Ordinal)
            .ToList();

        var monthlyTotalCents = SafeSum(orderedSubs.Select(s => s.EstimatedMonthlyCents));
        var annualTotalCents = SafeSum(orderedSubs.Select(s => s.EstimatedAnnualCents));
        var annualizedIncreaseImpactCents = SafeSum(orderedIncreases.Select(p => p.AnnualImpactCents));

        return new SubscriptionsRadarResponse(
            monthLabel,
            monthlyTotalCents,
            annualTotalCents,
            orderedSubs.Count,
            orderedIncreases.Count,
            annualizedIncreaseImpactCents,
            orderedSubs,
            orderedIncreases,
            orderedCalendar,
            ignoredMerchants.OrderBy(m => m, StringComparer.Ordinal).ToList());
    }

    private static bool IsRecurringAmountSeries(
        IReadOnlyList<long> monthlyAmounts,
        IReadOnlyList<BankingTransactionFact> monthlyRepresentatives,
        bool matchesSubscriptionKeyword,
        string category)
    {
        if (monthlyAmounts.Count < 2)
        {
            return false;
        }

        var sortedAll = monthlyAmounts.OrderBy(a => a).ToList();
        var medianAll = sortedAll[sortedAll.Count / 2];
        if (medianAll <= 0)
        {
            return false;
        }

        var fullTolerance = medianAll * 0.15m;
        if (sortedAll.All(amount => Math.Abs((decimal)amount - medianAll) <= fullTolerance))
        {
            return true;
        }

        var priorSorted = monthlyAmounts.Take(monthlyAmounts.Count - 1).OrderBy(a => a).ToList();
        var priorMedian = priorSorted[priorSorted.Count / 2];
        if (priorMedian <= 0)
        {
            return false;
        }

        var priorStable = priorSorted.All(amount => Math.Abs((decimal)amount - priorMedian) <= priorMedian * 0.15m);
        if (!priorStable)
        {
            return false;
        }

        var latestAmount = monthlyAmounts[^1];
        if (latestAmount < priorMedian * 0.50m || latestAmount > priorMedian * 3.00m)
        {
            return false;
        }

        if (monthlyAmounts.Count == 2)
        {
            var dayDiff = Math.Abs(monthlyRepresentatives[1].OccurredOn.Day - monthlyRepresentatives[0].OccurredOn.Day);
            return dayDiff <= 6 ||
                   matchesSubscriptionKeyword ||
                   string.Equals(category, "services", StringComparison.Ordinal);
        }

        return true;
    }

    private static DateOnly ResolveReferenceDateForMonth(DateOnly monthStart, DateOnly today)
    {
        var monthEnd = new DateOnly(
            monthStart.Year,
            monthStart.Month,
            DateTime.DaysInMonth(monthStart.Year, monthStart.Month));

        if (today < monthStart)
        {
            return monthStart;
        }

        return today <= monthEnd ? today : monthEnd;
    }

    private static BudgetDto MapBudget(BudgetRow row, BankingMonthMetrics metrics)
    {
        var spentCents = metrics.SpentByCategoryCents.GetValueOrDefault(row.Category, 0L);
        var remainingCents = row.MonthLimitCents - spentCents;
        var usedPercent = row.MonthLimitCents > 0
            ? Math.Round(spentCents * 100m / row.MonthLimitCents, 2, MidpointRounding.AwayFromZero)
            : 0m;

        var status = spentCents > row.MonthLimitCents
            ? "exceeded"
            : usedPercent >= row.AlertThresholdPercent
                ? "warning"
                : "ok";

        return new BudgetDto(
            row.Id,
            row.Category,
            PlanningFormatting.GetCategoryLabel(row.Category),
            row.MonthLimitCents,
            row.AlertThresholdPercent,
            row.IsActive,
            spentCents,
            remainingCents,
            usedPercent,
            status,
            row.CreatedAt,
            row.UpdatedAt);
    }

    private static GoalDto MapGoal(GoalRow row, DateOnly today)
    {
        var remainingCents = Math.Max(0L, row.TargetCents - row.CurrentCents);
        var progressPercent = row.TargetCents > 0
            ? Math.Round(row.CurrentCents * 100m / row.TargetCents, 2, MidpointRounding.AwayFromZero)
            : 0m;

        long? suggestedMonthlyCents = null;
        if (!row.IsCompleted && remainingCents > 0 && row.TargetDate.HasValue)
        {
            var monthsRemaining = ((row.TargetDate.Value.Year - today.Year) * 12) +
                (row.TargetDate.Value.Month - today.Month);
            if (monthsRemaining <= 0)
            {
                suggestedMonthlyCents = remainingCents;
            }
            else
            {
                suggestedMonthlyCents = decimal.ToInt64(Math.Ceiling((decimal)remainingCents / monthsRemaining));
            }
        }

        return new GoalDto(
            row.Id,
            row.Name,
            row.TargetCents,
            row.CurrentCents,
            remainingCents,
            progressPercent,
            row.TargetDate,
            suggestedMonthlyCents,
            row.IsCompleted,
            row.CreatedAt,
            row.UpdatedAt);
    }

    private static SpendingAlertRuleDto MapAlertRule(
        SpendingAlertRuleRow row,
        BankingMonthMetrics metrics,
        IReadOnlyList<BankingTransactionFact> monthTransactions)
    {
        var spentCents = ComputeAlertRuleSpentCents(row, metrics, monthTransactions);
        return new SpendingAlertRuleDto(
            row.Id,
            row.Expression,
            row.Category,
            row.Category is null ? null : PlanningFormatting.GetCategoryLabel(row.Category),
            row.MerchantKeyword,
            row.LimitCents,
            row.IsActive,
            spentCents,
            row.IsActive && spentCents >= row.LimitCents,
            row.CreatedAt);
    }

    private static long ComputeAlertRuleSpentCents(
        SpendingAlertRuleRow rule,
        BankingMonthMetrics metrics,
        IReadOnlyList<BankingTransactionFact> monthTransactions)
    {
        if (!string.IsNullOrWhiteSpace(rule.Category) && string.IsNullOrWhiteSpace(rule.MerchantKeyword))
        {
            return Math.Max(0L, metrics.SpentByCategoryCents.GetValueOrDefault(rule.Category, 0L));
        }

        var normalizedKeyword = string.IsNullOrWhiteSpace(rule.MerchantKeyword)
            ? null
            : MerchantNormalizer.NormalizeDescription(rule.MerchantKeyword);

        var terms = normalizedKeyword is not null && KeywordSynonyms.TryGetValue(normalizedKeyword, out var synonyms)
            ? synonyms
            : normalizedKeyword is not null
                ? [normalizedKeyword]
                : [];

        long totalCents = 0;
        foreach (var tx in monthTransactions)
        {
            if (tx.Kind is not ("expense" or "refund"))
            {
                continue;
            }

            var txDescriptionMatched = terms.Length == 0 || MatchesTerms(tx.Description, tx.Tags, terms);

            if (tx.Splits is { Count: > 0 })
            {
                foreach (var split in tx.Splits)
                {
                    var splitCategory = split.Category ?? tx.Category;
                    if (!string.IsNullOrWhiteSpace(rule.Category) &&
                        !string.Equals(splitCategory, rule.Category, StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }

                    if (terms.Length > 0 && !txDescriptionMatched && !MatchesTerms(split.Description, [], terms))
                    {
                        continue;
                    }

                    totalCents = SafeAdd(totalCents, SafeNegate(split.AmountCents));
                }

                continue;
            }

            if (!string.IsNullOrWhiteSpace(rule.Category) &&
                !string.Equals(tx.Category, rule.Category, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            if (!txDescriptionMatched)
            {
                continue;
            }

            totalCents = SafeAdd(totalCents, SafeNegate(tx.AmountCents));
        }

        return Math.Max(0L, totalCents);
    }

    private static bool MatchesTerms(string description, IReadOnlyList<string> tags, string[] terms)
    {
        var normalizedDesc = MerchantNormalizer.NormalizeDescription(description);
        if (terms.Any(term => normalizedDesc.Contains(term, StringComparison.Ordinal)))
        {
            return true;
        }

        if (tags.Count > 0)
        {
            return tags.Any(tag =>
            {
                var normTag = MerchantNormalizer.NormalizeDescription(tag);
                return terms.Any(term => normTag.Contains(term, StringComparison.Ordinal));
            });
        }

        return false;
    }

    private static long SafeAbs(long value) =>
        value == long.MinValue ? long.MaxValue : Math.Abs(value);

    private static long SafeNegate(long value) =>
        value == long.MinValue ? long.MaxValue : -value;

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

    private static long SafeSubtract(long a, long b)
    {
        try
        {
            return checked(a - b);
        }
        catch (OverflowException)
        {
            return b < 0 ? long.MaxValue : long.MinValue;
        }
    }

    private static long SafeSum(IEnumerable<long> values)
    {
        long total = 0;
        foreach (var value in values)
        {
            total = SafeAdd(total, value);
        }

        return total;
    }

    private static long SafeDecimalToInt64(decimal value)
    {
        if (value >= long.MaxValue)
        {
            return long.MaxValue;
        }

        if (value <= long.MinValue)
        {
            return long.MinValue;
        }

        return decimal.ToInt64(value);
    }

    private static async Task<List<BudgetRow>> LoadBudgetsAsync(
        NpgsqlConnection connection,
        Guid householdId,
        CancellationToken cancellationToken)
    {
        return (await connection.QueryAsync<BudgetRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                category AS Category,
                month_limit_cents AS MonthLimitCents,
                alert_threshold_percent AS AlertThresholdPercent,
                is_active AS IsActive,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            FROM planning.budget
            WHERE household_id = @HouseholdId
            ORDER BY category ASC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();
    }

    private static async Task<List<GoalRow>> LoadGoalsAsync(
        NpgsqlConnection connection,
        Guid householdId,
        CancellationToken cancellationToken)
    {
        return (await connection.QueryAsync<GoalRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                name AS Name,
                target_cents AS TargetCents,
                current_cents AS CurrentCents,
                target_date AS TargetDate,
                is_completed AS IsCompleted,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            FROM planning.goal
            WHERE household_id = @HouseholdId
            ORDER BY is_completed ASC, target_date ASC NULLS LAST, created_at DESC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();
    }

    private static async Task<List<SpendingAlertRuleRow>> LoadAlertRulesAsync(
        NpgsqlConnection connection,
        Guid householdId,
        CancellationToken cancellationToken)
    {
        return (await connection.QueryAsync<SpendingAlertRuleRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                expression AS Expression,
                category AS Category,
                merchant_keyword AS MerchantKeyword,
                limit_cents AS LimitCents,
                is_active AS IsActive,
                created_at AS CreatedAt
            FROM planning.spending_alert_rule
            WHERE household_id = @HouseholdId
            ORDER BY created_at DESC, id DESC
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken))).ToList();
    }

    private static async Task<Dictionary<string, SubscriptionPreferenceRow>> LoadSubscriptionPreferencesAsync(
        NpgsqlConnection connection,
        Guid householdId,
        CancellationToken cancellationToken)
    {
        var rows = await connection.QueryAsync<SubscriptionPreferenceRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                merchant_normalized AS MerchantNormalized,
                status AS Status,
                expected_day AS ExpectedDay,
                notes AS Notes,
                updated_at AS UpdatedAt
            FROM planning.subscription_preference
            WHERE household_id = @HouseholdId
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken));

        return rows.ToDictionary(r => r.MerchantNormalized, StringComparer.Ordinal);
    }

    private static async Task<EmergencyReserveConfigRow?> LoadEmergencyReserveConfigAsync(
        NpgsqlConnection connection,
        Guid householdId,
        CancellationToken cancellationToken)
    {
        return await connection.QuerySingleOrDefaultAsync<EmergencyReserveConfigRow>(new CommandDefinition(
            """
            SELECT
                target_months AS TargetMonths,
                linked_goal_id AS LinkedGoalId,
                include_savings_accounts AS IncludeSavingsAccounts,
                monthly_contribution_cents AS MonthlyContributionCents
            FROM planning.emergency_reserve
            WHERE household_id = @HouseholdId
            """,
            new { HouseholdId = householdId },
            cancellationToken: cancellationToken));
    }

    private static async Task<GoalRow?> LoadGoalByIdAsync(
        NpgsqlConnection connection,
        Guid householdId,
        Guid goalId,
        CancellationToken cancellationToken,
        NpgsqlTransaction? transaction = null)
    {
        return await connection.QuerySingleOrDefaultAsync<GoalRow>(new CommandDefinition(
            """
            SELECT
                id AS Id,
                name AS Name,
                target_cents AS TargetCents,
                current_cents AS CurrentCents,
                target_date AS TargetDate,
                is_completed AS IsCompleted,
                created_at AS CreatedAt,
                updated_at AS UpdatedAt
            FROM planning.goal
            WHERE id = @GoalId
              AND household_id = @HouseholdId
            """,
            new { GoalId = goalId, HouseholdId = householdId },
            transaction: transaction,
            cancellationToken: cancellationToken));
    }

    private sealed record BudgetRow(
        Guid Id,
        string Category,
        long MonthLimitCents,
        int AlertThresholdPercent,
        bool IsActive,
        DateTimeOffset CreatedAt,
        DateTimeOffset UpdatedAt);

    private sealed record GoalRow(
        Guid Id,
        string Name,
        long TargetCents,
        long CurrentCents,
        DateOnly? TargetDate,
        bool IsCompleted,
        DateTimeOffset CreatedAt,
        DateTimeOffset UpdatedAt);

    private sealed record SpendingAlertRuleRow(
        Guid Id,
        string Expression,
        string? Category,
        string? MerchantKeyword,
        long LimitCents,
        bool IsActive,
        DateTimeOffset CreatedAt);

    internal sealed record SubscriptionPreferenceRow(
        Guid Id,
        string MerchantNormalized,
        string Status,
        int? ExpectedDay,
        string? Notes,
        DateTimeOffset UpdatedAt);

    private sealed record EmergencyReserveConfigRow(
        int TargetMonths,
        Guid? LinkedGoalId,
        bool IncludeSavingsAccounts,
        long? MonthlyContributionCents);
}
