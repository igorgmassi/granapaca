part of 'app_state.dart';

extension _AppStateAssistant on AppState {
  void _seedAssistantWelcome() {
    _assistantMessages
      ..clear()
      ..add(
        AssistantMessage(
          id: 'pacoca-welcome',
          isUser: false,
          text:
              'Olá! Eu sou a Paçoca, sua assistente financeira somente leitura. '
              'Pergunte sobre sobra do mês, categorias, 50/30/20, projeção ou '
              'assinaturas — sempre respondo citando o período e os valores exatos.',
          timestamp: _dataset.today,
          periodLabel: formatMonthYear(_selectedMonth),
        ),
      );
  }

  Future<AssistantMessage> _askAssistantImpl(
    String question, {
    DateTime? month,
  }) async {
    final trimmed = question.trim();
    final targetMonth = month ?? _selectedMonth;
    final userMsg = AssistantMessage(
      id: 'user-${_assistantSeq++}',
      isUser: true,
      text: trimmed,
      timestamp: DateTime.now(),
    );
    _assistantMessages.add(userMsg);
    _isAssistantLoading = true;
    _notify();

    AssistantMessage reply;
    try {
      if (isServerMode && !_isOffline && isAuthenticated) {
        try {
          reply = await _apiClient.askAssistant(
            question: trimmed,
            month: targetMonth,
          );
        } on ApiException {
          reply = answerFinancialQuestion(
            trimmed,
            _effectiveDataset,
            targetMonth,
            budgets: _budgets,
            goals: _goals,
            replyId: 'pacoca-${_assistantSeq++}',
          );
        }
      } else {
        reply = answerFinancialQuestion(
          trimmed,
          _effectiveDataset,
          targetMonth,
          budgets: _budgets,
          goals: _goals,
          replyId: 'pacoca-${_assistantSeq++}',
        );
      }
      _assistantMessages.add(reply);
      return reply;
    } finally {
      _isAssistantLoading = false;
      _notify();
    }
  }

  Future<void> _updateAiProviderConfigImpl(
    AiProviderConfig config, {
    String? apiKey,
    bool clearApiKey = false,
    bool? privacyConsentAccepted,
  }) async {
    final previous = _aiProviderConfig;
    final providerChanged = previous.provider != config.provider;
    final sanitizedEndpoint = config.provider.supportsCustomEndpoint
        ? config.endpointUrl.trim()
        : '';
    if (sanitizedEndpoint.isNotEmpty) {
      GranaPaCaApiClient.validateAiProviderBaseUrl(
        provider: config.provider,
        rawUrl: sanitizedEndpoint,
      );
    }
    final endpointChanged = previous.endpointUrl.trim() != sanitizedEndpoint;
    final trimmedKey = apiKey?.trim() ?? '';
    final hasNewKey = trimmedKey.isNotEmpty;
    final isLocalOrNone =
        config.provider == AiProviderKind.none ||
        config.provider == AiProviderKind.ollama;
    final shouldClearKey =
        clearApiKey ||
        config.provider == AiProviderKind.none ||
        ((providerChanged || endpointChanged) && !hasNewKey);
    final sanitizedModel = config.provider == AiProviderKind.none
        ? ''
        : config.model.trim();
    final nextHasApiKey = isLocalOrNone
        ? false
        : hasNewKey
        ? true
        : (shouldClearKey ? false : previous.hasApiKey);
    final nextConsent = config.provider == AiProviderKind.none
        ? false
        : (privacyConsentAccepted ??
              (config.privacyConsentAccepted || previous.privacyConsentAccepted));

    var nextConfig = AiProviderConfig(
      provider: config.provider,
      model: sanitizedModel,
      endpointUrl: sanitizedEndpoint,
      hasApiKey: nextHasApiKey,
      privacyConsentAccepted: nextConsent,
    );

    if (isServerMode && !_isOffline && isAuthenticated) {
      nextConfig = await _apiClient.updateAiProviderConfig(
        nextConfig,
        apiKey: hasNewKey ? trimmedKey : null,
        clearApiKey: shouldClearKey,
        privacyConsentAccepted: privacyConsentAccepted ??
            (nextConfig.provider != AiProviderKind.none && nextConsent
                ? true
                : null),
      );
    }
    _aiProviderConfig = nextConfig;
    _notify();
    if (isServerMode) {
      await _persistEncryptedCache();
    }
    await _persistLocalDeviceIfNeeded();
  }

  /// Explicitly confirms a low-confidence Paçoca suggestion and creates a
  /// user classification rule.
  UserRule? _confirmAssistantSuggestionImpl(String suggestionId) {
    if (!canEditTransactions) return null;
    final idx = _assistantSuggestions.indexWhere((s) => s.id == suggestionId);
    if (idx == -1) return null;
    final sugg = _assistantSuggestions[idx];
    if (sugg.resolved) return null;

    final rule = UserRule(
      id: 'user-rule-${_ruleSeq++}',
      merchantKey: sugg.merchantKey,
      name: sugg.merchantDisplay,
      explanation:
          'Regra confirmada na Paçoca para ${sugg.suggestedCategory.label} · '
          '${sugg.suggestedEssentiality.label}.',
      category: sugg.suggestedCategory,
      essentiality: sugg.suggestedEssentiality,
      isActive: true,
      layer: RuleLayer.user,
    );
    _rules.add(rule);
    _assistantSuggestions[idx] = sugg.copyWith(resolved: true, accepted: true);
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          await _apiClient.decideAssistantSuggestion(
            suggestionId: suggestionId,
            confirm: true,
          );
          final persistedRule = await _apiClient.createRule(
            matchMerchant: sugg.merchantDisplay,
            name: rule.name,
            explanation: rule.explanation,
            category: sugg.suggestedCategory,
            essentiality: sugg.suggestedEssentiality,
          );
          if (persistedRule.id.isNotEmpty) {
            _ruleLocalToServerId[rule.id] = persistedRule.id;
          }
          final rIdx = _rules.indexWhere((r) => r.id == rule.id);
          if (rIdx != -1) {
            _rules[rIdx] = persistedRule;
          }
          _recompute();
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _rules.removeWhere((r) => r.id == rule.id);
          final sIdx = _assistantSuggestions.indexWhere(
            (s) => s.id == suggestionId,
          );
          if (sIdx != -1) {
            _assistantSuggestions[sIdx] = sugg;
          }
          _recompute();
          rethrow;
        }
      });
    }
    return rule;
  }

  /// Dismisses a low-confidence suggestion without creating any rule.
  void _dismissAssistantSuggestionImpl(String suggestionId) {
    if (!canEditTransactions) return;
    final idx = _assistantSuggestions.indexWhere((s) => s.id == suggestionId);
    if (idx == -1) return;
    final previous = _assistantSuggestions[idx];
    if (previous.resolved) return;
    _assistantSuggestions[idx] = previous.copyWith(
      resolved: true,
      accepted: false,
    );
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          await _apiClient.decideAssistantSuggestion(
            suggestionId: suggestionId,
            confirm: false,
          );
        } on ApiException {
          final sIdx = _assistantSuggestions.indexWhere(
            (s) => s.id == suggestionId,
          );
          if (sIdx != -1) {
            _assistantSuggestions[sIdx] = previous;
          }
          rethrow;
        }
      });
    }
  }

  /// Deterministic Monthly Closing ("Resumo da Toca") for [month].
  MonthlyClosingReport _monthlyClosingReportForImpl([DateTime? month]) =>
      buildMonthlyClosingReport(
        dataset: _dataset,
        effectiveTransactions: _effectiveTransactions,
        month: month ?? _selectedMonth,
        syncedCardBills: syncedCardBillsAsCardBills,
      );

  /// Posts the deterministic Monthly Closing ("Resumo da Toca") directly into
  /// Paçoca's conversation feed, citing exact period figures.
  Future<MonthlyClosingReport> _sendMonthlyClosingToPacocaImpl({
    DateTime? month,
  }) async {
    final targetMonth = month ?? _selectedMonth;
    _assistantMessages.add(
      AssistantMessage(
        id: 'user-${_assistantSeq++}',
        isUser: true,
        text: 'Fechamento comentado de ${formatMonthYear(targetMonth)}',
        timestamp: DateTime.now(),
      ),
    );
    _isAssistantLoading = true;
    _notify();

    try {
      MonthlyClosingReport report;
      if (_shouldPersistToServer) {
        try {
          report = await _apiClient.fetchMonthlyClosing(month: targetMonth);
        } on ApiException {
          report = monthlyClosingReportFor(targetMonth);
        }
      } else {
        report = monthlyClosingReportFor(targetMonth);
      }

      final highlightsSuffix = report.highlights.isEmpty
          ? ''
          : '\n• ${report.highlights.join('\n• ')}';
      _assistantMessages.add(
        AssistantMessage(
          id: 'pacoca-${_assistantSeq++}',
          isUser: false,
          text: '${report.summaryText}$highlightsSuffix',
          timestamp: DateTime.now(),
          periodLabel: formatMonthYear(targetMonth),
          citedFigures: [
            for (final c in report.numbersCited) '${c.label}: ${c.formatted}',
          ],
        ),
      );
      return report;
    } finally {
      _isAssistantLoading = false;
      _notify();
    }
  }

  /// Runs the deterministic "Cabe no bolso?" purchase simulator (`1..48`
  /// installments, exact cent sum) and optionally posts the summary to Paçoca.
  Future<PurchaseSimulationReport> _simulatePurchaseInPacocaImpl({
    required String description,
    required int totalAmountCents,
    required int installments,
    DateTime? firstChargeMonth,
    SpendingCategory? category,
    Essentiality? essentiality,
    bool postToChat = true,
  }) async {
    final cleanDesc = description.trim().isEmpty
        ? 'Compra simulada'
        : description.trim();
    final clampedInst = installments.clamp(1, 48);
    final startMonth = firstChargeMonth ?? _selectedMonth;

    if (postToChat) {
      _assistantMessages.add(
        AssistantMessage(
          id: 'user-${_assistantSeq++}',
          isUser: true,
          text:
              'Cabe no bolso? $cleanDesc de ${formatBrl(totalAmountCents)} em '
              '${clampedInst}x',
          timestamp: DateTime.now(),
        ),
      );
      _isAssistantLoading = true;
      _notify();
    }

    try {
      PurchaseSimulationReport report;
      if (_shouldPersistToServer) {
        try {
          report = await _apiClient.simulatePurchase(
            description: cleanDesc,
            totalAmountCents: totalAmountCents,
            installments: clampedInst,
            firstChargeMonth:
                '${startMonth.year}-${startMonth.month.toString().padLeft(2, '0')}',
            category: category,
            essentiality: essentiality,
          );
        } on ApiException {
          report = simulateInstallmentPurchase(
            description: cleanDesc,
            totalAmountCents: totalAmountCents,
            installments: clampedInst,
            dataset: _dataset,
            effectiveTransactions: _effectiveTransactions,
            goals: _goals,
            budgets: _budgets,
            firstChargeMonth: startMonth,
            category: category,
            syncedCardBills: syncedCardBillsAsCardBills,
          );
        }
      } else {
        report = simulateInstallmentPurchase(
          description: cleanDesc,
          totalAmountCents: totalAmountCents,
          installments: clampedInst,
          dataset: _dataset,
          effectiveTransactions: _effectiveTransactions,
          goals: _goals,
          budgets: _budgets,
          firstChargeMonth: startMonth,
          category: category,
          syncedCardBills: syncedCardBillsAsCardBills,
        );
      }

      _lastPurchaseSimulation = report;
      if (postToChat) {
        final worstLeftover = report.monthlyTimeline.isEmpty
            ? 0
            : report.monthlyTimeline
                  .map((m) => m.projectedLeftoverAfterPurchaseCents)
                  .reduce((a, b) => a < b ? a : b);
        _assistantMessages.add(
          AssistantMessage(
            id: 'pacoca-${_assistantSeq++}',
            isUser: false,
            text: '[${report.verdictLabel}] ${report.summaryText}',
            timestamp: DateTime.now(),
            periodLabel: formatMonthYear(startMonth),
            citedFigures: [
              'Total: ${formatBrl(report.totalAmountCents)} (${report.installments}x)',
              '1ª parcela: ${formatBrl(report.firstInstallmentCents)}',
              'Menor folga: ${formatBrl(worstLeftover)}',
              if (report.monthsToSaveInCash > 0)
                'À vista poupando: ${report.monthsToSaveInCash} mês(es)',
            ],
          ),
        );
      }
      return report;
    } finally {
      _isAssistantLoading = false;
      _notify();
    }
  }
}
