part of 'app_state.dart';

extension _AppStateRulesTags on AppState {
  /// Creates a user rule from a transaction correction (RF-26, RF-31).
  /// When in authenticated online server mode, persists via `POST /api/v1/rules`.
  UserRule? _createUserRuleFromTransactionImpl({
    required int txId,
    SpendingCategory? category,
    Essentiality? essentiality,
    TxKind? kind,
  }) {
    if (!canEditTransactions) return null;
    final tx = effectiveById(txId);
    final key = merchantKeyFor(tx.original.description);
    final parts = <String>[
      if (category != null) 'categoria ${category.label}',
      if (essentiality != null) 'essencialidade ${essentiality.label}',
      if (kind != null) 'tipo ${kind.label}',
    ];
    final explanation =
        'Regra criada por você para aplicar ${parts.join(' e ')} em '
        'transações de "${tx.original.description}".';
    final rule = UserRule(
      id: 'user-rule-${_ruleSeq++}',
      merchantKey: key,
      name: tx.original.description,
      explanation: explanation,
      category: category,
      essentiality: essentiality,
      kind: kind,
      isActive: true,
      layer: RuleLayer.user,
    );
    _rules.add(rule);
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer && (category != null || essentiality != null)) {
      _enqueueServerMutation(() async {
        try {
          final persisted = await _apiClient.createRule(
            matchMerchant: tx.original.description,
            name: rule.name,
            explanation: explanation,
            category: category,
            essentiality: essentiality,
          );
          if (persisted.id.isNotEmpty) {
            _ruleLocalToServerId[rule.id] = persisted.id;
          }
          final idx = _rules.indexWhere((r) => r.id == rule.id);
          if (idx != -1) {
            _rules[idx] = persisted;
          } else {
            _rules.add(persisted);
          }
          _recompute();
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _rules.removeWhere((r) => r.id == rule.id);
          _recompute();
          rethrow;
        }
      });
    }
    return rule;
  }

  void _toggleRuleActiveImpl(String ruleId, bool active) {
    if (!canEditTransactions) return;
    final index = _rules.indexWhere((r) => r.id == ruleId);
    if (index == -1) return;
    final previous = _rules[index];
    _rules[index] = previous.copyWith(isActive: active);
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedRuleId = _resolveServerEntityId(
            ruleId,
            _ruleLocalToServerId,
          );
          final updated = await _apiClient.updateRuleActive(
            ruleId: resolvedRuleId,
            isActive: active,
          );
          final idx = _rules.indexWhere(
            (r) => r.id == ruleId || r.id == resolvedRuleId,
          );
          if (idx != -1) {
            _rules[idx] = updated;
          }
          _recompute();
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          final resolved = _ruleLocalToServerId[ruleId] ?? ruleId;
          final idx = _rules.indexWhere(
            (r) => r.id == ruleId || r.id == resolved,
          );
          if (idx != -1) {
            _rules[idx] = previous;
          }
          _recompute();
          rethrow;
        }
      });
    }
  }

  void _deleteRuleImpl(String ruleId) {
    if (!canEditTransactions) return;
    final index = _rules.indexWhere((r) => r.id == ruleId);
    if (index == -1) return;
    final removed = _rules.removeAt(index);
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final resolvedRuleId = _resolveServerEntityId(
            ruleId,
            _ruleLocalToServerId,
          );
          await _apiClient.deleteRule(resolvedRuleId);
          await _persistEncryptedCache();
        } on ApiException {
          _rules.insert(index.clamp(0, _rules.length), removed);
          _recompute();
          rethrow;
        }
      });
    }
  }

  /// Replaces active profile rules from the guide without touching manual
  /// adjustments or user-created rules (RF-08).
  void _applyProfileRulesImpl(
    ProfileAnswers answers,
    List<UserRule> selectedProfileRules,
  ) {
    if (!canEditTransactions) return;
    final previousAnswers = _profileAnswers;
    final previousProfileRules = _rules
        .where((r) => r.layer == RuleLayer.profile)
        .toList(growable: false);

    _profileAnswers = answers;
    _rules.removeWhere((r) => r.layer == RuleLayer.profile);
    _rules.addAll(
      selectedProfileRules.map(
        (r) => r.copyWith(layer: RuleLayer.profile, isActive: true),
      ),
    );
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      final occupations = [
        for (final o in answers.occupations) ?_occupationApiId(o),
      ];
      final homeTraits = [
        for (final h in answers.homeTraits) ?_homeTraitApiId(h),
      ];
      final transportModes = [
        for (final t in answers.transportModes) ?_transportModeApiId(t),
      ];
      final acceptedTemplates = <String>{};
      for (final r in selectedProfileRules) {
        final mapped = _localProfileRuleToServerTemplates[r.id];
        if (mapped != null) {
          acceptedTemplates.addAll(mapped);
        } else if (r.id.isNotEmpty) {
          acceptedTemplates.add(r.id);
        }
      }
      _enqueueServerMutation(() async {
        try {
          final saved = await _apiClient.saveProfileSelection(
            occupations: occupations,
            homeTraits: homeTraits,
            transportModes: transportModes,
            acceptedRuleIds: acceptedTemplates.toList(growable: false),
          );
          _rules.removeWhere((r) => r.layer == RuleLayer.profile);
          _rules.addAll(saved);
          _recompute();
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _profileAnswers = previousAnswers;
          _rules.removeWhere((r) => r.layer == RuleLayer.profile);
          _rules.addAll(previousProfileRules);
          _recompute();
          rethrow;
        }
      });
    }
  }

  void _acceptReceiptConsentImpl() {
    if (!canEditTransactions || _receiptConsentAccepted) return;
    _receiptConsentAccepted = true;
    _recordGuideChecklistStepLocal(AppState.checklistStepBackup);
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          await _apiClient.updateReceiptConsent(itemAnalysisAccepted: true);
        } on ApiException {
          _receiptConsentAccepted = false;
          rethrow;
        }
      });
    }
  }

  void _revokeReceiptConsentImpl() {
    if (!canEditTransactions || !_receiptConsentAccepted) return;
    _receiptConsentAccepted = false;
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          await _apiClient.updateReceiptConsent(itemAnalysisAccepted: false);
        } on ApiException {
          _receiptConsentAccepted = true;
          rethrow;
        }
      });
    }
  }

  /// Imports parsed statement transactions locally (local-device mode, demo
  /// mode preview, or offline fallback) into the active dataset, skipping
  /// duplicates by OFX `<FITID>` or composite signature
  /// `(accountId, date, amountCents, normalizedDescription)`.
  int _importStatementTransactionsImpl(List<Transaction> imported) {
    if (imported.isEmpty) return 0;
    final wasEmpty = _dataset.transactions.isEmpty;
    final knownAccountIds = {for (final a in _dataset.accounts) a.id};

    String compositeKey(String accountId, DateTime date, int cents, String desc) =>
        '$accountId|${date.year}-${date.month}-${date.day}|$cents|'
        '${normalizeText(desc)}';

    final existingFitIds = <String>{};
    final existingSignatures = <String>{};
    for (final existing in _dataset.transactions) {
      final fit = existing.externalFitId?.trim();
      if (fit != null && fit.isNotEmpty) {
        existingFitIds.add('${existing.accountId}|$fit');
      }
      existingSignatures.add(
        compositeKey(
          existing.accountId,
          existing.date,
          existing.amountCents,
          existing.description,
        ),
      );
    }

    final assigned = <Transaction>[];
    for (final tx in imported) {
      var targetAccountId = tx.accountId;
      if (!knownAccountIds.contains(targetAccountId)) {
        _ensureCashAccountExists();
        knownAccountIds.add(AppState.cashAccountId);
        targetAccountId = AppState.cashAccountId;
      }
      final fit = tx.externalFitId?.trim();
      final fitKey = (fit != null && fit.isNotEmpty)
          ? '$targetAccountId|$fit'
          : null;
      final sigKey = compositeKey(
        targetAccountId,
        tx.date,
        tx.amountCents,
        tx.description,
      );
      if ((fitKey != null && existingFitIds.contains(fitKey)) ||
          existingSignatures.contains(sigKey)) {
        continue;
      }
      if (fitKey != null) existingFitIds.add(fitKey);
      existingSignatures.add(sigKey);

      assigned.add(
        Transaction(
          id: _localTxSeq++,
          accountId: targetAccountId,
          date: tx.date,
          description: tx.description,
          amountCents: tx.amountCents,
          kind: tx.kind,
          category: tx.category,
          essentiality: tx.essentiality,
          paymentMethod: tx.paymentMethod,
          tags: tx.tags,
          externalFitId: (fit != null && fit.isNotEmpty) ? fit : null,
        ),
      );
    }
    if (assigned.isEmpty) return 0;
    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: [..._dataset.transactions, ...assigned],
      today: _dataset.today,
    );
    if (wasEmpty && isLocalDeviceMode && _dataset.transactions.isNotEmpty) {
      final latest = _dataset.transactions.first.date;
      _selectedMonth = DateTime(latest.year, latest.month);
      _spendingMonth = _selectedMonth;
      final (from, to) = monthRange(_selectedMonth);
      _historyFilter = TxFilter(from: from, to: to);
    }
    _recompute();
    _evaluateSpendingAlertsForMonth(_spendingMonth);
    _recordGuideChecklistStepLocal(AppState.checklistStepBackup);
    _persistLocalDeviceIfNeeded();
    _notify();
    return assigned.length;
  }

  void _markAlertReadImpl(String alertId) {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index == -1 || _alerts[index].isRead) return;
    final previous = _alerts[index];
    _alerts = [
      for (var i = 0; i < _alerts.length; i++)
        i == index ? _alerts[i].copyWith(isRead: true) : _alerts[i],
    ];
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer && !_isLocalSyntheticId(alertId)) {
      _enqueueServerMutation(() async {
        try {
          await _apiClient.markAlertRead(alertId);
          await _persistEncryptedCache();
        } on ApiException {
          final currentIdx = _alerts.indexWhere((a) => a.id == alertId);
          if (currentIdx != -1) {
            _alerts = [
              for (var i = 0; i < _alerts.length; i++)
                i == currentIdx ? previous : _alerts[i],
            ];
          }
          rethrow;
        }
      });
    }
  }

  void _markAllAlertsReadImpl() {
    final unread = _alerts.where((a) => !a.isRead).toList();
    if (unread.isEmpty) return;
    final previous = List<AppAlert>.from(_alerts);
    _alerts = [
      for (final alert in _alerts)
        alert.isRead ? alert : alert.copyWith(isRead: true),
    ];
    _persistLocalDeviceIfNeeded();
    _notify();

    final serverUnreadIds = [
      for (final alert in unread)
        if (!_isLocalSyntheticId(alert.id)) alert.id,
    ];
    if (_shouldPersistToServer && serverUnreadIds.isNotEmpty) {
      _enqueueServerMutation(() async {
        try {
          for (final id in serverUnreadIds) {
            await _apiClient.markAlertRead(id);
          }
          await _persistEncryptedCache();
        } on ApiException {
          _alerts = previous;
          rethrow;
        }
      });
    }
  }

  void _setSimulateNoConnectionsImpl(bool value) {
    if (_simulateNoConnections == value) return;
    _simulateNoConnections = value;
    _notify();
  }

  /// Imports a CSV or OFX statement using one of the 9 official Brazilian bank
  /// presets (`Nubank`, `Itaú`, `Inter`, `Bradesco`, `BB`, `Santander`, `C6`,
  /// `XP`, `BTG`), creating the bank/account automatically when needed.
  Future<
    ({
      int importedCount,
      Account account,
      ({
        List<Transaction> transactions,
        BrBankPreset? detectedPreset,
        AccountKind? detectedAccountKind,
      })
      parsed,
    })
  >
  _importBrBankPresetStatementImpl({
    required BrBankPreset preset,
    required String content,
    String? targetAccountId,
    AccountKind? accountKind,
  }) async {
    final prelim = parseBrBankStatement(
      content,
      accountId: targetAccountId ?? 'pending-account',
      targetAccountKind: accountKind ?? preset.defaultAccountKind,
      startingId: _localTxSeq,
    );
    final effectiveKind =
        accountKind ?? prelim.detectedAccountKind ?? preset.defaultAccountKind;

    Account account;
    if (targetAccountId != null &&
        _dataset.accounts.any((a) => a.id == targetAccountId)) {
      account = _dataset.account(targetAccountId);
    } else {
      final normPreset = merchantKeyFor(preset.institutionName);
      final existingAcct = _dataset.accounts.where((a) {
        final bank = _dataset.bank(a.bankId);
        return merchantKeyFor(bank.name) == normPreset &&
            a.kind == effectiveKind;
      }).firstOrNull;
      account =
          existingAcct ??
          await addLocalBankAccount(
            bankName: preset.institutionName,
            accountName: effectiveKind == AccountKind.creditCard
                ? 'Cartão ${preset.shortLabel}'
                : 'Conta ${preset.shortLabel}',
            kind: effectiveKind,
            colorValue: preset.colorValue,
          );
    }

    final reparsed = parseBrBankStatement(
      content,
      accountId: account.id,
      targetAccountKind: account.kind,
      startingId: _localTxSeq,
    );

    if (_shouldPersistToServer) {
      final format = looksLikeOfx(content) ? 'ofx' : 'csv';
      try {
        await _apiClient.importStatement(
          format: format,
          content: content,
          institutionName: preset.institutionName,
          accountName: account.name,
          accountKind: account.kind,
        );
      } on ApiException {
        // Fall through so local preview/offline cache still reflects imported rows.
      }
    }

    final importedCount = importStatementTransactions(reparsed.transactions);
    return (
      importedCount: importedCount,
      account: account,
      parsed: reparsed,
    );
  }

  /// Repeated manual classification corrections (`>= 2` distinct transactions
  /// of the same merchant) eligible for 1-tap rule creation.
  List<RuleSuggestionItem> get _repeatedCorrectionRuleSuggestionsImpl {
    final source =
        _serverRuleSuggestions ??
        detectRepeatedCorrectionRuleSuggestions(
          effectiveTransactions: _effectiveTransactions,
          existingRules: _rules,
          cnpjByTxId: _nfceCnpjByTxId,
          dismissedSuggestionKeys: _dismissedRuleSuggestionKeys,
        );
    return source
        .where((s) => !_dismissedRuleSuggestionKeys.contains(s.suggestionKey))
        .toList(growable: false);
  }

  /// Creates an active user rule in 1 tap from a repeated-correction suggestion.
  UserRule? _applyRepeatedCorrectionRuleSuggestionImpl(RuleSuggestionItem item) {
    if (!canEditTransactions) return null;
    final normalizedCnpj = normalizeCnpj(item.matchCnpj);
    final normalizedMerchant =
        (item.merchantNormalized != null &&
            item.merchantNormalized!.trim().isNotEmpty)
        ? item.merchantNormalized!.trim()
        : null;
    final resolvedMerchantKey =
        normalizedMerchant ??
        (normalizedCnpj == null ? merchantKeyFor(item.suggestedName) : '');
    if (resolvedMerchantKey.isEmpty && normalizedCnpj == null) return null;
    final rule = UserRule(
      id: 'user-rule-${_ruleSeq++}',
      merchantKey: resolvedMerchantKey,
      matchCnpj: normalizedCnpj,
      name: item.suggestedName,
      explanation: item.explanation,
      category: item.category,
      essentiality: item.essentiality,
      isActive: true,
      layer: RuleLayer.user,
    );
    _rules.add(rule);
    _dismissedRuleSuggestionKeys.add(item.suggestionKey);
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final persisted = await _apiClient.applyRuleSuggestion(
            matchCnpj: normalizedCnpj,
            merchantNormalized: normalizedMerchant,
            category: item.category,
            essentiality: item.essentiality,
            brand: item.brand,
            name: item.suggestedName,
          );
          if (persisted.id.isNotEmpty) {
            _ruleLocalToServerId[rule.id] = persisted.id;
          }
          final idx = _rules.indexWhere((r) => r.id == rule.id);
          if (idx != -1) {
            _rules[idx] = persisted;
          }
          _recompute();
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _rules.removeWhere((r) => r.id == rule.id);
          _dismissedRuleSuggestionKeys.remove(item.suggestionKey);
          _recompute();
          rethrow;
        }
      });
    }
    return rule;
  }

  void _dismissRepeatedCorrectionRuleSuggestionImpl(String suggestionKey) {
    if (_dismissedRuleSuggestionKeys.add(suggestionKey)) {
      _notify();
    }
  }

  /// Records receipt presence and optional issuer CNPJ on [txId] after NFC-e
  /// parsing/split application so the annual IRPF dossier reflects it.
  void _recordNfceMetadataForTransactionImpl(int txId, {String? issuerCnpj}) {
    _nfceReceiptTxIds.add(txId);
    final normalizedCnpj = normalizeCnpj(issuerCnpj);
    if (normalizedCnpj != null && _nfceCnpjByTxId[txId] != normalizedCnpj) {
      _nfceCnpjByTxId[txId] = normalizedCnpj;
      _recompute();
    }
    _serverIrpfDossier = null;
    _notify();
  }
}
