part of 'app_state.dart';

extension _AppStatePlanningIrpf on AppState {
  void _seedDemoPlanningAndAssistant() {
    _budgets
      ..clear()
      ..addAll(const [
        Budget(
          id: 'budget-demo-food',
          category: SpendingCategory.food,
          limitCents: 120000,
          alertThreshold: 0.8,
        ),
        Budget(
          id: 'budget-demo-housing',
          category: SpendingCategory.housing,
          limitCents: 200000,
          alertThreshold: 0.85,
        ),
        Budget(
          id: 'budget-demo-transport',
          category: SpendingCategory.transport,
          limitCents: 35000,
          alertThreshold: 0.8,
        ),
      ]);

    _goals
      ..clear()
      ..addAll([
        Goal(
          id: 'goal-demo-emergency',
          name: 'Reserva de emergência',
          targetCents: 1800000,
          currentCents: 1500000,
          targetDate: DateTime(2026, 12, 31),
        ),
        Goal(
          id: 'goal-demo-trip',
          name: 'Viagem em família',
          targetCents: 600000,
          currentCents: 240000,
          targetDate: DateTime(2027, 7, 1),
        ),
      ]);

    // Seed one calm rule that is NOT exceeded in March so default unread alerts
    // remain strictly 2 on startup.
    _spendingAlertRules
      ..clear()
      ..add(
        const SpendingAlertRule(
          id: 'alert-rule-demo-leisure',
          rawExpression: 'me avise quando lazer passar de R\$ 300',
          label: 'Lazer > R\$ 300,00',
          thresholdCents: 30000,
          category: SpendingCategory.leisure,
        ),
      );

    _assistantSuggestions
      ..clear()
      ..addAll(const [
        AssistantSuggestion(
          id: 'sugg-demo-1',
          merchantKey: 'loja tudo pra casa',
          merchantDisplay: 'Loja Tudo pra Casa',
          suggestedCategory: SpendingCategory.housing,
          suggestedEssentiality: Essentiality.important,
          confidence: 0.64,
          explanation:
              'Aparece mensalmente com itens domésticos. Confirme se deseja '
              'criar uma regra para classificar como Moradia · Importante.',
        ),
        AssistantSuggestion(
          id: 'sugg-demo-2',
          merchantKey: 'corrida de app',
          merchantDisplay: 'Corrida de app',
          suggestedCategory: SpendingCategory.transport,
          suggestedEssentiality: Essentiality.flexible,
          confidence: 0.58,
          explanation:
              'Classificação sugerida com confiança média (58%). Nenhuma regra '
              'é criada automaticamente sem sua confirmação.',
        ),
      ]);

    _seedAssistantWelcome();
  }

  void _upsertBudgetImpl({
    required SpendingCategory category,
    required int limitCents,
    double alertThreshold = 0.8,
  }) {
    if (!canEditTransactions || limitCents <= 0) return;
    final existingIdx = _budgets.indexWhere((b) => b.category == category);
    final previous = existingIdx >= 0 ? _budgets[existingIdx] : null;
    final optimistic = previous != null
        ? previous.copyWith(
            limitCents: limitCents,
            alertThreshold: alertThreshold,
          )
        : Budget(
            id: 'budget-${_planningSeq++}',
            category: category,
            limitCents: limitCents,
            alertThreshold: alertThreshold,
          );
    if (existingIdx >= 0) {
      _budgets[existingIdx] = optimistic;
    } else {
      _budgets.add(optimistic);
    }
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final persisted = await _apiClient.upsertBudget(optimistic);
          if (persisted.id.isNotEmpty) {
            _budgetLocalToServerId[optimistic.id] = persisted.id;
          }
          final idx = _budgets.indexWhere((b) => b.id == optimistic.id);
          if (idx != -1) {
            _budgets[idx] = persisted;
          }
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          final idx = _budgets.indexWhere((b) => b.id == optimistic.id);
          if (previous != null) {
            if (idx != -1) {
              _budgets[idx] = previous;
            } else {
              _budgets.add(previous);
            }
          } else if (idx != -1) {
            _budgets.removeAt(idx);
          }
          rethrow;
        }
      });
    }
  }

  void _deleteBudgetImpl(String budgetId) {
    if (!canEditTransactions) return;
    final index = _budgets.indexWhere((b) => b.id == budgetId);
    if (index == -1) return;
    final removed = _budgets.removeAt(index);
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedId = _resolveServerEntityId(
            budgetId,
            _budgetLocalToServerId,
          );
          await _apiClient.deleteBudget(resolvedId);
          await _persistEncryptedCache();
        } on ApiException {
          _budgets.insert(index.clamp(0, _budgets.length), removed);
          rethrow;
        }
      });
    }
  }

  Goal? _addGoalImpl({
    required String name,
    required int targetCents,
    int currentCents = 0,
    DateTime? targetDate,
  }) {
    if (!canEditTransactions) return null;
    final goal = Goal(
      id: 'goal-${_planningSeq++}',
      name: name.trim(),
      targetCents: targetCents,
      currentCents: currentCents,
      targetDate: targetDate,
    );
    _goals.add(goal);
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final persisted = await _apiClient.createGoal(goal);
          if (persisted.id.isNotEmpty) {
            _goalLocalToServerId[goal.id] = persisted.id;
          }
          final idx = _goals.indexWhere((g) => g.id == goal.id);
          if (idx != -1) {
            _goals[idx] = persisted;
          }
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _goals.removeWhere((g) => g.id == goal.id);
          rethrow;
        }
      });
    }
    return goal;
  }

  void _contributeToGoalImpl(String goalId, int amountCents) {
    if (!canEditTransactions || amountCents <= 0) return;
    final idx = _goals.indexWhere((g) => g.id == goalId);
    if (idx == -1) return;
    final previous = _goals[idx];
    _goals[idx] = previous.copyWith(
      currentCents: previous.currentCents + amountCents,
    );
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedId = _resolveServerEntityId(
            goalId,
            _goalLocalToServerId,
          );
          final persisted = await _apiClient.contributeGoal(
            resolvedId,
            amountCents,
          );
          final currentIdx = _goals.indexWhere(
            (g) => g.id == goalId || g.id == resolvedId,
          );
          if (currentIdx != -1) {
            _goals[currentIdx] = persisted;
          }
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          final resolved = _goalLocalToServerId[goalId] ?? goalId;
          final currentIdx = _goals.indexWhere(
            (g) => g.id == goalId || g.id == resolved,
          );
          if (currentIdx != -1) {
            _goals[currentIdx] = previous;
          }
          rethrow;
        }
      });
    }
  }

  void _deleteGoalImpl(String goalId) {
    if (!canEditTransactions) return;
    final index = _goals.indexWhere((g) => g.id == goalId);
    if (index == -1) return;
    final removed = _goals.removeAt(index);
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedId = _resolveServerEntityId(
            goalId,
            _goalLocalToServerId,
          );
          await _apiClient.deleteGoal(resolvedId);
          await _persistEncryptedCache();
        } on ApiException {
          _goals.insert(index.clamp(0, _goals.length), removed);
          rethrow;
        }
      });
    }
  }

  /// Parses a natural-language alert expression, registers the rule, and
  /// immediately raises an in-app alert if the active spending month already
  /// exceeds the threshold.
  SpendingAlertRule? _addSpendingAlertRuleFromTextImpl(String rawExpression) {
    if (!canEditTransactions) return null;
    final parsed = parseSpendingAlertRule(
      rawExpression,
      id: 'alert-rule-${_planningSeq++}',
    );
    if (parsed == null) return null;
    _spendingAlertRules.add(parsed);
    _evaluateSpendingAlertsForMonth(_spendingMonth);
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final persisted = await _apiClient.createSpendingAlertRule(parsed);
          if (persisted.id.isNotEmpty) {
            _alertRuleLocalToServerId[parsed.id] = persisted.id;
          }
          final idx = _spendingAlertRules.indexWhere((r) => r.id == parsed.id);
          if (idx != -1) {
            _spendingAlertRules[idx] = persisted;
          }
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _spendingAlertRules.removeWhere((r) => r.id == parsed.id);
          rethrow;
        }
      });
    }
    return parsed;
  }

  void _toggleSpendingAlertRuleImpl(String ruleId, bool active) {
    if (!canEditTransactions) return;
    final idx = _spendingAlertRules.indexWhere((r) => r.id == ruleId);
    if (idx == -1) return;
    final previous = _spendingAlertRules[idx];
    _spendingAlertRules[idx] = previous.copyWith(isActive: active);
    if (active) {
      _evaluateSpendingAlertsForMonth(_spendingMonth);
    }
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedId = _resolveServerEntityId(
            ruleId,
            _alertRuleLocalToServerId,
          );
          final persisted = await _apiClient.toggleSpendingAlertRule(
            resolvedId,
            active,
          );
          final currentIdx = _spendingAlertRules.indexWhere(
            (r) => r.id == ruleId || r.id == resolvedId,
          );
          if (currentIdx != -1) {
            _spendingAlertRules[currentIdx] = persisted;
          }
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          final resolved = _alertRuleLocalToServerId[ruleId] ?? ruleId;
          final currentIdx = _spendingAlertRules.indexWhere(
            (r) => r.id == ruleId || r.id == resolved,
          );
          if (currentIdx != -1) {
            _spendingAlertRules[currentIdx] = previous;
          }
          rethrow;
        }
      });
    }
  }

  void _deleteSpendingAlertRuleImpl(String ruleId) {
    if (!canEditTransactions) return;
    final index = _spendingAlertRules.indexWhere((r) => r.id == ruleId);
    if (index == -1) return;
    final removed = _spendingAlertRules.removeAt(index);
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedId = _resolveServerEntityId(
            ruleId,
            _alertRuleLocalToServerId,
          );
          await _apiClient.deleteSpendingAlertRule(resolvedId);
          await _persistEncryptedCache();
        } on ApiException {
          _spendingAlertRules.insert(
            index.clamp(0, _spendingAlertRules.length),
            removed,
          );
          rethrow;
        }
      });
    }
  }

  void _evaluateSpendingAlertsForMonth(DateTime month) {
    final plainTxs = _effectiveDataset.transactions;
    final monthKey = '${month.year}-${month.month.toString().padLeft(2, '0')}';

    for (final rule in _spendingAlertRules) {
      if (!rule.isActive) continue;
      final eval = evaluateSpendingAlertRule(rule, plainTxs, month);
      if (!eval.triggered) continue;

      final alertId = 'custom-${rule.id}-$monthKey';
      if (_alerts.any((a) => a.id == alertId)) continue;

      _alerts = [
        AppAlert(
          id: alertId,
          title: 'Alerta atingido: ${rule.label}',
          body:
              'Em ${formatMonthYear(month)}, o gasto acumulado chegou a '
              '${formatBrl(eval.currentCents)}, acima do limite de '
              '${formatBrl(rule.thresholdCents)} (${rule.label}).',
          dateLabel: formatFullDate(_dataset.today),
          target: AlertTarget.spending,
        ),
        ..._alerts,
      ];
    }
  }

  /// Evolved Subscriptions Radar with silent price-increase alerts and
  /// chronological due calendar.
  SubscriptionsRadarReport get _subscriptionsRadarImpl {
    final activeMonthKey =
        '${_spendingMonth.year}-${_spendingMonth.month.toString().padLeft(2, '0')}';
    if (_serverSubscriptionsRadar != null &&
        _serverSubscriptionsRadar!.month == activeMonthKey) {
      return _serverSubscriptionsRadar!;
    }
    return buildSubscriptionsRadar(
      transactions: _effectiveDataset.transactions,
      month: _spendingMonth,
      today: _effectiveDataset.today,
      preferences: _subscriptionPreferences,
    );
  }

  void _setSubscriptionPreferenceImpl({
    required String merchantNormalized,
    required String status,
    int? expectedDay,
    String? notes,
  }) {
    if (!canEditTransactions) return;
    final key = merchantKeyFor(merchantNormalized);
    if (key.isEmpty) return;
    final pref = SubscriptionPreference(
      merchantNormalized: key,
      status: status,
      expectedDay: expectedDay,
      notes: notes,
    );
    _subscriptionPreferences[key] = pref;
    _serverSubscriptionsRadar = null;
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        await _apiClient.updateSubscriptionPreference(pref);
      });
    }
  }

  /// Guided Emergency Reserve (`3 / 6 / 12` months strictly on
  /// `Essentiality.essential` spending).
  EmergencyReserveReport get _emergencyReserveReportImpl {
    if (_serverEmergencyReserve != null) return _serverEmergencyReserve!;
    final resolvedGoalId =
        _emergencyReserveLinkedGoalId ??
        _goals
            .where(
              (g) =>
                  normalizeText(g.name).contains('reserva') ||
                  normalizeText(g.name).contains('emergencia'),
            )
            .firstOrNull
            ?.id;
    return buildEmergencyReserveReport(
      dataset: _effectiveDataset,
      effectiveTransactions: _effectiveTransactions,
      goals: _goals,
      selectedTargetMonths: _emergencyReserveTargetMonths,
      linkedGoalId: resolvedGoalId,
      includeSavingsAccounts: _emergencyReserveIncludeSavings,
      monthlyContributionCents: _emergencyReserveMonthlyContributionCents,
    );
  }

  void _configureEmergencyReserveImpl({
    int? targetMonths,
    String? linkedGoalId,
    bool? includeSavingsAccounts,
    int? monthlyContributionCents,
    bool createGoalIfMissing = false,
  }) {
    if (!canEditTransactions) return;
    if (targetMonths != null && const {3, 6, 12}.contains(targetMonths)) {
      _emergencyReserveTargetMonths = targetMonths;
    }
    if (linkedGoalId != null) {
      _emergencyReserveLinkedGoalId = linkedGoalId;
    }
    if (includeSavingsAccounts != null) {
      _emergencyReserveIncludeSavings = includeSavingsAccounts;
    }
    if (monthlyContributionCents != null) {
      _emergencyReserveMonthlyContributionCents = monthlyContributionCents;
    }

    if (createGoalIfMissing) {
      final preview = buildEmergencyReserveReport(
        dataset: _effectiveDataset,
        effectiveTransactions: _effectiveTransactions,
        goals: _goals,
        selectedTargetMonths: _emergencyReserveTargetMonths,
        linkedGoalId: _emergencyReserveLinkedGoalId,
        includeSavingsAccounts: _emergencyReserveIncludeSavings,
        monthlyContributionCents: _emergencyReserveMonthlyContributionCents,
      );
      if (preview.linkedGoalId == null) {
        final target = preview.targetCents > 0 ? preview.targetCents : 600000;
        final created = addGoal(
          name: 'Reserva de emergência (${_emergencyReserveTargetMonths}m)',
          targetCents: target,
          currentCents: 0,
        );
        if (created != null) {
          _emergencyReserveLinkedGoalId = created.id;
        }
      }
    }

    _serverEmergencyReserve = null;
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        final updated = await _apiClient.updateEmergencyReserve(
          targetMonths: _emergencyReserveTargetMonths,
          goalId: _emergencyReserveLinkedGoalId,
          createGoalIfMissing: createGoalIfMissing,
          includeSavingsAccounts: _emergencyReserveIncludeSavings,
          monthlyContributionCents: _emergencyReserveMonthlyContributionCents,
        );
        _serverEmergencyReserve = updated;
        _notify();
      });
    }
  }

  List<int> get _availableIrpfYearsImpl {
    final years = <int>{
      _dataset.today.year,
      _selectedMonth.year,
      for (final t in _dataset.transactions) t.date.year,
    }.toList()..sort((a, b) => b.compareTo(a));
    return years;
  }

  void _setIrpfYearImpl(int year) {
    if (year < 1900 || year > 2100 || selectedIrpfYear == year) return;
    _selectedIrpfYear = year;
    _serverIrpfDossier = null;
    _notify();
  }

  /// Annual IRPF dossier (`Saúde` & `Educação`) for [selectedIrpfYear].
  IrpfDossierReport get _irpfDossierReportImpl {
    if (_serverIrpfDossier != null &&
        _serverIrpfDossier!.year == selectedIrpfYear) {
      return _serverIrpfDossier!;
    }
    return buildIrpfDossier(
      dataset: _effectiveDataset,
      effectiveTransactions: _effectiveTransactions,
      year: selectedIrpfYear,
      manualMarksByTxId: _irpfMarksByTxId,
      cnpjByTxId: _nfceCnpjByTxId,
      receiptTxIds: _nfceReceiptTxIds,
      txUuidById: _txIdToUuid,
    );
  }

  void _upsertIrpfDeductionMarkImpl({
    required int txId,
    required bool isDeductible,
    required String deductionCategory,
    String beneficiaryKind = 'titular',
    bool hasReceipt = false,
    String? notes,
  }) {
    if (!canEditTransactions) return;
    final normalizedCat = deductionCategory == 'education'
        ? 'education'
        : 'health';
    final normalizedBeneficiary = beneficiaryKind == 'dependent'
        ? 'dependent'
        : 'titular';
    _irpfMarksByTxId[txId] = IrpfDeductionMark(
      txId: txId,
      isDeductible: isDeductible,
      deductionCategory: normalizedCat,
      beneficiaryKind: normalizedBeneficiary,
      hasReceipt: hasReceipt,
      notes: notes,
    );
    _serverIrpfDossier = null;
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      final uuid = _txIdToUuid[txId];
      if (uuid != null) {
        _enqueueServerMutation(() async {
          await _apiClient.upsertIrpfDeduction(
            transactionId: uuid,
            isDeductible: isDeductible,
            deductionCategory: normalizedCat,
            beneficiaryKind: normalizedBeneficiary,
            hasReceipt: hasReceipt,
            notes: notes,
          );
        });
      }
    }
  }

  void _clearIrpfDeductionMarkImpl(int txId) {
    if (!canEditTransactions) return;
    if (_irpfMarksByTxId.remove(txId) == null) return;
    _serverIrpfDossier = null;
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      final uuid = _txIdToUuid[txId];
      if (uuid != null) {
        _enqueueServerMutation(() async {
          await _apiClient.deleteIrpfDeduction(uuid);
        });
      }
    }
  }

  /// Generates the Annual IRPF Dossier export in `json`, `csv`, or `html`
  /// format (online server endpoint with deterministic local fallback).
  Future<String> _generateIrpfExportImpl(String format) async {
    final normalized = switch (format.trim().toLowerCase()) {
      'csv' => 'csv',
      'html' => 'html',
      _ => 'json',
    };
    if (_shouldPersistToServer) {
      try {
        return await _apiClient.exportIrpfDossier(
          format: normalized,
          year: selectedIrpfYear,
        );
      } on ApiException {
        // Fallback to local deterministic exporter.
      }
    }
    final report = irpfDossierReport;
    return switch (normalized) {
      'csv' => exportIrpfDossierCsv(report),
      'html' => exportIrpfDossierHtml(report),
      _ => exportIrpfDossierJson(report),
    };
  }
}
