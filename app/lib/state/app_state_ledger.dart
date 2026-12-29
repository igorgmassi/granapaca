part of 'app_state.dart';

extension _AppStateLedger on AppState {
  /// Adds a local bank/account/card directly on the device (2-tap setup for
  /// non-technical users) and persists immediately when in
  /// [AppMode.localDevice].
  List<Account> get _editableLocalAccountsImpl => [
    for (final acct in _dataset.accounts)
      if (isLocalAccountEditable(acct.id)) acct,
  ];

  bool _isLocalAccountEditableImpl(String accountId) {
    if (isServerMode || accountId == AppState.cashAccountId) return false;
    final exists = _dataset.accounts.any((a) => a.id == accountId);
    if (!exists) return false;
    return isLocalDeviceMode || accountId.startsWith('local-acct-');
  }

  bool _isManualTransactionImpl(int txId) {
    if (isServerMode) return false;
    final tx = _dataset.transactions.where((t) => t.id == txId).firstOrNull;
    if (tx == null) return false;
    return tx.isCashEntry || (isLocalDeviceMode && tx.externalFitId == null);
  }

  Future<Account> _addLocalBankAccountImpl({
    required String bankName,
    required String accountName,
    required AccountKind kind,
    int openingBalanceCents = 0,
    String? lastFourDigits,
    int? colorValue,
  }) async {
    final cleanedBank = bankName.trim().isEmpty ? 'Meu Banco' : bankName.trim();
    final cleanedAccount = accountName.trim().isEmpty
        ? kind.label
        : accountName.trim();
    final normalizedBank = merchantKeyFor(cleanedBank);

    final existingBank = _dataset.banks
        .where((b) => merchantKeyFor(b.name) == normalizedBank)
        .firstOrNull;
    final bankId = existingBank?.id ?? 'local-bank-${_localBankSeq++}';
    final nextBanks = existingBank != null
        ? _dataset.banks
        : [
            ..._dataset.banks,
            Bank(
              bankId,
              cleanedBank,
              colorValue:
                  colorValue ??
                  GranaTokens.bankPalette[_dataset.banks.length %
                      GranaTokens.bankPalette.length],
              lastSyncedLabel: 'Conta local · neste aparelho',
            ),
          ];

    final cleanedDigits = lastFourDigits
        ?.replaceAll(RegExp(r'[^0-9]'), '')
        .trim();
    final validLastFour = (cleanedDigits != null && cleanedDigits.isNotEmpty)
        ? (cleanedDigits.length > 4
              ? cleanedDigits.substring(cleanedDigits.length - 4)
              : cleanedDigits)
        : null;

    final account = Account(
      id: 'local-acct-${_localAccountSeq++}',
      bankId: bankId,
      name: cleanedAccount,
      kind: kind,
      openingBalanceCents: openingBalanceCents,
      lastFourDigits: validLastFour,
      closingDay: kind == AccountKind.creditCard ? 28 : null,
      dueDay: kind == AccountKind.creditCard ? 10 : null,
    );

    _dataset = Dataset(
      banks: nextBanks,
      accounts: [..._dataset.accounts, account],
      transactions: _dataset.transactions,
      today: _dataset.today,
    );
    _recompute();
    _notify();
    await _persistLocalDeviceIfNeeded();
    return account;
  }

  LocalAccountEditSnapshot? _localAccountEditSnapshotImpl(String accountId) {
    if (!isLocalAccountEditable(accountId)) return null;
    final acctIdx = _dataset.accounts.indexWhere((a) => a.id == accountId);
    if (acctIdx < 0) return null;
    final account = _dataset.accounts[acctIdx];
    final bankIdx = _dataset.banks.indexWhere((b) => b.id == account.bankId);
    final bank = bankIdx >= 0 ? _dataset.banks[bankIdx] : null;
    return LocalAccountEditSnapshot(
      account: account,
      accountIndex: acctIdx,
      bank: bank,
      bankIndex: bankIdx,
    );
  }

  Future<Account?> _updateLocalBankAccountImpl({
    required String accountId,
    required String bankName,
    required String accountName,
    required AccountKind kind,
    int openingBalanceCents = 0,
    String? lastFourDigits,
    int? colorValue,
  }) async {
    if (!isLocalAccountEditable(accountId)) return null;
    final acctIdx = _dataset.accounts.indexWhere((a) => a.id == accountId);
    if (acctIdx < 0) return null;
    final existing = _dataset.accounts[acctIdx];
    final oldBank = _dataset.banks
        .where((b) => b.id == existing.bankId)
        .firstOrNull;
    final cleanedBank = bankName.trim().isEmpty
        ? (oldBank?.name ?? 'Meu Banco')
        : bankName.trim();
    final cleanedAccount = accountName.trim().isEmpty
        ? kind.label
        : accountName.trim();
    final normalizedBank = merchantKeyFor(cleanedBank);

    var nextBanks = List<Bank>.from(_dataset.banks);
    var resolvedBankId = existing.bankId;

    final usedByOthers = _dataset.accounts.any(
      (a) => a.id != accountId && a.bankId == existing.bankId,
    );
    if (oldBank != null && merchantKeyFor(oldBank.name) == normalizedBank) {
      if (colorValue != null &&
          oldBank.colorValue != colorValue &&
          !usedByOthers &&
          oldBank.id != AppState.cashBankId) {
        final bankIdx = nextBanks.indexWhere((b) => b.id == oldBank.id);
        if (bankIdx >= 0) {
          nextBanks[bankIdx] = Bank(
            oldBank.id,
            cleanedBank,
            colorValue: colorValue,
            lastSyncedLabel: oldBank.lastSyncedLabel,
            connectionStatus: oldBank.connectionStatus,
            consentDaysRemaining: oldBank.consentDaysRemaining,
          );
        }
      }
    } else {
      final matchingBank = nextBanks
          .where((b) => merchantKeyFor(b.name) == normalizedBank)
          .firstOrNull;
      if (matchingBank != null) {
        resolvedBankId = matchingBank.id;
      } else {
        if (oldBank != null &&
            !usedByOthers &&
            oldBank.id != AppState.cashBankId) {
          final bankIdx = nextBanks.indexWhere((b) => b.id == oldBank.id);
          if (bankIdx >= 0) {
            nextBanks[bankIdx] = Bank(
              oldBank.id,
              cleanedBank,
              colorValue: colorValue ?? oldBank.colorValue,
              lastSyncedLabel: oldBank.lastSyncedLabel,
              connectionStatus: oldBank.connectionStatus,
              consentDaysRemaining: oldBank.consentDaysRemaining,
            );
          }
        } else {
          resolvedBankId = 'local-bank-${_localBankSeq++}';
          nextBanks.add(
            Bank(
              resolvedBankId,
              cleanedBank,
              colorValue:
                  colorValue ??
                  GranaTokens.bankPalette[nextBanks.length %
                      GranaTokens.bankPalette.length],
              lastSyncedLabel: 'Conta local · neste aparelho',
            ),
          );
        }
      }
    }

    final cleanedDigits = lastFourDigits
        ?.replaceAll(RegExp(r'[^0-9]'), '')
        .trim();
    final validLastFour =
        kind == AccountKind.creditCard &&
            cleanedDigits != null &&
            cleanedDigits.isNotEmpty
        ? (cleanedDigits.length > 4
              ? cleanedDigits.substring(cleanedDigits.length - 4)
              : cleanedDigits)
        : null;

    final updated = Account(
      id: existing.id,
      bankId: resolvedBankId,
      name: cleanedAccount,
      kind: kind,
      openingBalanceCents:
          kind == AccountKind.creditCard ? 0 : openingBalanceCents,
      currentBalanceCents: null,
      lastFourDigits: validLastFour,
      closingDay: kind == AccountKind.creditCard
          ? (existing.closingDay ?? 28)
          : null,
      dueDay: kind == AccountKind.creditCard ? (existing.dueDay ?? 10) : null,
    );

    final nextAccounts = List<Account>.from(_dataset.accounts);
    nextAccounts[acctIdx] = updated;

    _dataset = Dataset(
      banks: nextBanks,
      accounts: nextAccounts,
      transactions: _dataset.transactions,
      today: _dataset.today,
    );
    _recompute();
    _notify();
    await _persistLocalDeviceIfNeeded();
    return updated;
  }

  Future<bool> _restoreLocalAccountEditSnapshotImpl(
    LocalAccountEditSnapshot snapshot,
  ) async {
    if (isServerMode) return false;
    final acctIdx = _dataset.accounts.indexWhere(
      (a) => a.id == snapshot.account.id,
    );
    if (acctIdx < 0) return false;
    final currentBankId = _dataset.accounts[acctIdx].bankId;

    final nextBanks = List<Bank>.from(_dataset.banks);
    if (snapshot.bank != null) {
      final existingIdx = nextBanks.indexWhere((b) => b.id == snapshot.bank!.id);
      if (existingIdx >= 0) {
        nextBanks[existingIdx] = snapshot.bank!;
      } else {
        final insertAt = snapshot.bankIndex.clamp(0, nextBanks.length);
        nextBanks.insert(insertAt, snapshot.bank!);
      }
    }

    final nextAccounts = List<Account>.from(_dataset.accounts);
    nextAccounts[acctIdx] = snapshot.account;

    if (currentBankId != snapshot.account.bankId &&
        currentBankId != AppState.cashBankId &&
        !nextAccounts.any((a) => a.bankId == currentBankId)) {
      nextBanks.removeWhere((b) => b.id == currentBankId);
    }

    _dataset = Dataset(
      banks: nextBanks,
      accounts: nextAccounts,
      transactions: _dataset.transactions,
      today: _dataset.today,
    );
    _recompute();
    _notify();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

  Future<DeletedLocalAccountSnapshot?> _deleteLocalBankAccountImpl(
    String accountId,
  ) async {
    if (!isLocalAccountEditable(accountId)) return null;
    final acctIdx = _dataset.accounts.indexWhere((a) => a.id == accountId);
    if (acctIdx < 0) return null;
    final account = _dataset.accounts[acctIdx];

    final txSnapshots = <ManualTransactionSnapshot>[];
    for (var i = 0; i < _dataset.transactions.length; i++) {
      final tx = _dataset.transactions[i];
      if (tx.accountId == accountId) {
        final snap = _captureManualTransactionSnapshot(tx.id);
        if (snap != null) {
          txSnapshots.add(snap);
        }
      }
    }
    final removedTxIds = {for (final s in txSnapshots) s.transaction.id};

    final nextAccounts = _dataset.accounts
        .where((a) => a.id != accountId)
        .toList(growable: false);
    final bankStillUsed = nextAccounts.any((a) => a.bankId == account.bankId);
    Bank? removedBank;
    var removedBankIndex = -1;
    var nextBanks = _dataset.banks;
    if (!bankStillUsed && account.bankId != AppState.cashBankId) {
      removedBankIndex = _dataset.banks.indexWhere(
        (b) => b.id == account.bankId,
      );
      if (removedBankIndex >= 0) {
        removedBank = _dataset.banks[removedBankIndex];
        nextBanks = _dataset.banks
            .where((b) => b.id != account.bankId)
            .toList(growable: false);
      }
    }

    _removeTransactionArtifacts(removedTxIds);
    final nextTransactions = _dataset.transactions
        .where((t) => !removedTxIds.contains(t.id))
        .toList(growable: false);

    if (_spendingAccountId == accountId) {
      _spendingAccountId = null;
    }
    if (removedBank != null && _spendingBankId == removedBank.id) {
      _spendingBankId = null;
    }
    if (_historyFilter.accountId == accountId) {
      _historyFilter = _historyFilter.copyWith(clearAccountId: true);
    }
    if (removedBank != null && _historyFilter.bankId == removedBank.id) {
      _historyFilter = _historyFilter.copyWith(clearBankId: true);
    }

    _dataset = Dataset(
      banks: nextBanks,
      accounts: nextAccounts,
      transactions: nextTransactions,
      today: _dataset.today,
    );
    _recompute();
    _notify();
    await _persistLocalDeviceIfNeeded();
    return DeletedLocalAccountSnapshot(
      account: account,
      accountIndex: acctIdx,
      removedBank: removedBank,
      removedBankIndex: removedBankIndex,
      deletedTransactions: List.unmodifiable(txSnapshots),
    );
  }

  Future<bool> _restoreDeletedLocalAccountImpl(
    DeletedLocalAccountSnapshot snapshot,
  ) async {
    if (isServerMode) return false;
    final nextBanks = List<Bank>.from(_dataset.banks);
    if (snapshot.removedBank != null &&
        !nextBanks.any((b) => b.id == snapshot.removedBank!.id)) {
      final insertBankAt = snapshot.removedBankIndex.clamp(0, nextBanks.length);
      nextBanks.insert(insertBankAt, snapshot.removedBank!);
    }

    final nextAccounts = List<Account>.from(_dataset.accounts);
    if (!nextAccounts.any((a) => a.id == snapshot.account.id)) {
      final insertAcctAt = snapshot.accountIndex.clamp(0, nextAccounts.length);
      nextAccounts.insert(insertAcctAt, snapshot.account);
    }

    final nextTransactions = List<Transaction>.from(_dataset.transactions);
    final sortedTxSnaps = List<ManualTransactionSnapshot>.from(
      snapshot.deletedTransactions,
    )..sort((a, b) => a.index.compareTo(b.index));
    for (final snap in sortedTxSnaps) {
      final existingIdx = nextTransactions.indexWhere(
        (t) => t.id == snap.transaction.id,
      );
      if (existingIdx >= 0) {
        nextTransactions[existingIdx] = snap.transaction;
      } else {
        final insertAt = snap.index.clamp(0, nextTransactions.length);
        nextTransactions.insert(insertAt, snap.transaction);
      }
      _restoreTransactionArtifactsWithoutLinks(snap);
    }

    _dataset = Dataset(
      banks: nextBanks,
      accounts: nextAccounts,
      transactions: nextTransactions,
      today: _dataset.today,
    );
    _restoreTransferLinksIfPresent(sortedTxSnaps);
    _recompute();
    _notify();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

  void _restoreTransferLinksIfPresent(
    Iterable<ManualTransactionSnapshot> snapshots,
  ) {
    final presentTxIds = {for (final t in _dataset.transactions) t.id};
    for (final snap in snapshots) {
      for (final entry in snap.linkedTransferPairs.entries) {
        if (presentTxIds.contains(entry.value.$1) &&
            presentTxIds.contains(entry.value.$2)) {
          _linkedTransferPairsById[entry.key] = entry.value;
        }
      }
    }
  }

  /// Restores a complete JSON backup produced by [buildBackupJson] directly
  /// into encrypted on-device storage ([AppMode.localDevice]).
  /// Returns the number of restored transactions.
  Future<int> _restoreFromBackupJsonImpl(String jsonContent) async {
    final payload = parseBackupJson(jsonContent);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final banksById = <String, Bank>{
      for (final b in payload.banks)
        if (b.id.isNotEmpty) b.id: b,
    };
    final accountsById = <String, Account>{
      for (final a in payload.accounts)
        if (a.id.isNotEmpty) a.id: a,
    };

    // Ensure every account references a known bank and every transaction
    // references a known account so Dataset lookups never fail.
    for (final acct in accountsById.values) {
      if (!banksById.containsKey(acct.bankId)) {
        banksById[acct.bankId] = Bank(
          acct.bankId,
          acct.bankId == AppState.cashBankId ? 'Carteira' : 'Banco restaurado',
          colorValue: GranaTokens.bankPalette[0],
          lastSyncedLabel: 'Restaurado do backup',
        );
      }
    }
    for (final tx in payload.transactions) {
      if (!accountsById.containsKey(tx.accountId)) {
        banksById.putIfAbsent(
          AppState.cashBankId,
          () => const Bank(
            AppState.cashBankId,
            'Carteira',
            colorValue: GranaTokens.cashBankColor,
            lastSyncedLabel: 'Restaurado do backup',
          ),
        );
        accountsById[tx.accountId] = Account(
          id: tx.accountId,
          bankId: AppState.cashBankId,
          name: tx.accountId == AppState.cashAccountId ? 'Carteira' : 'Conta restaurada',
          kind: tx.accountId == AppState.cashAccountId
              ? AccountKind.cash
              : AccountKind.checking,
        );
      }
    }
    if (banksById.isEmpty && accountsById.isEmpty) {
      final clean = AppState._createCleanLocalDataset(today: today);
      for (final b in clean.banks) {
        banksById[b.id] = b;
      }
      for (final a in clean.accounts) {
        accountsById[a.id] = a;
      }
    }

    // Capture full previous state so any persistence failure rolls back
    // atomically without leaving RAM diverged from the encrypted vault on disk.
    final prevMode = _mode;
    final prevOffline = _isOffline;
    final prevServerMemoryClearedOnLock = _serverMemoryClearedOnLock;
    final prevLocalMemoryClearedOnLock = _localMemoryClearedOnLock;
    final prevAuthTokens = _authTokens;
    final prevApiTokens = _apiClient.tokens;
    final prevActiveSessions = List<ActiveSession>.from(_activeSessions);
    final prevTxIdToUuid = Map<int, String>.from(_txIdToUuid);
    final prevSyncedCardBills = List<SyncCardBillItem>.from(_syncedCardBills);
    final prevProfileAnswers = _profileAnswers;
    final prevAiProviderConfig = _aiProviderConfig;
    final prevHasLocalVault = _hasLocalVault;
    final prevSimulateNoConnections = _simulateNoConnections;
    final prevConnections = List<BankConnectionInfo>.from(_serverConnections);
    final prevSyncCursor = _syncCursor;
    final prevLastSyncedAt = _lastSyncedAt;
    final prevOutbox = List<PendingOutboxMutation>.from(_outbox);
    final prevSuggestions = List<AssistantSuggestion>.from(
      _assistantSuggestions,
    );
    final prevAlerts = List<AppAlert>.from(_alerts);
    final prevDataset = _dataset;
    final prevRules = List<UserRule>.from(_rules);
    final prevAdjustments = List<TxAdjustment>.from(_adjustments);
    final prevSplits = <int, List<TxSplit>>{
      for (final e in _splitsByTxId.entries)
        e.key: List<TxSplit>.from(e.value),
    };
    final prevBudgets = List<Budget>.from(_budgets);
    final prevGoals = List<Goal>.from(_goals);
    final prevAlertRules = List<SpendingAlertRule>.from(_spendingAlertRules);
    final prevConsent = _receiptConsentAccepted;
    final prevSelectedMonth = _selectedMonth;
    final prevSpendingMonth = _spendingMonth;
    final prevHistoryFilter = _historyFilter;
    final prevAssistantMessages = List<AssistantMessage>.from(
      _assistantMessages,
    );
    final prevAppModePref = _preferences.readAppMode();
    final prevHasActiveServerProfile = _preferences
        .readHasActiveServerProfile();

    _mode = AppMode.localDevice;
    _isOffline = false;
    _serverMemoryClearedOnLock = false;
    _localMemoryClearedOnLock = false;
    _authTokens = null;
    _apiClient.setTokens(null);
    _activeSessions = const [];
    _txIdToUuid.clear();
    _syncedCardBills = const [];
    _profileAnswers = const ProfileAnswers();
    _aiProviderConfig = const AiProviderConfig();
    _simulateNoConnections = false;
    _serverConnections = [];
    _syncCursor = null;
    _lastSyncedAt = now;
    _outbox.clear();
    _assistantSuggestions.clear();
    _alerts = const [];

    _dataset = Dataset(
      banks: banksById.values.toList(growable: false),
      accounts: accountsById.values.toList(growable: false),
      transactions: payload.transactions,
      today: today,
    );
    _rules
      ..clear()
      ..addAll(payload.rules);
    _adjustments
      ..clear()
      ..addAll(payload.adjustments);
    _splitsByTxId
      ..clear()
      ..addAll(payload.splitsByTxId);
    for (final tx in payload.transactions) {
      if (tx.splits.isNotEmpty && !_splitsByTxId.containsKey(tx.id)) {
        _splitsByTxId[tx.id] = tx.splits;
      }
    }
    if (payload.profileAnswersJson.isNotEmpty) {
      _profileAnswers = _profileAnswersFromJson(payload.profileAnswersJson);
    }
    _budgets
      ..clear()
      ..addAll(payload.budgets);
    _goals
      ..clear()
      ..addAll(payload.goals);
    _spendingAlertRules
      ..clear()
      ..addAll(payload.alertRules);
    _receiptConsentAccepted = payload.receiptConsentAccepted;

    _advanceSequenceCountersFromState();

    final focusDate = _dataset.transactions.isNotEmpty
        ? _dataset.transactions.first.date
        : today;
    _selectedMonth = DateTime(focusDate.year, focusDate.month);
    _spendingMonth = _selectedMonth;
    final (from, to) = monthRange(_selectedMonth);
    _historyFilter = TxFilter(from: from, to: to);
    _seedAssistantWelcome();
    _recompute();

    try {
      await _localPersistChain.catchError((_) {});
      await _persistEncryptedCache(namespaceOverride: AppState.localDeviceNamespace);
      await _preferences.writeHasActiveServerProfile(false);
      await _preferences.writeAppMode(AppMode.localDevice.name);
      _hasLocalVault = true;
      _recordGuideChecklistStepLocal(AppState.checklistStepBackup);
      _notify();
      return payload.transactions.length;
    } catch (_) {
      _mode = prevMode;
      _isOffline = prevOffline;
      _serverMemoryClearedOnLock = prevServerMemoryClearedOnLock;
      _localMemoryClearedOnLock = prevLocalMemoryClearedOnLock;
      _authTokens = prevAuthTokens;
      _apiClient.setTokens(prevApiTokens);
      _activeSessions = prevActiveSessions;
      _txIdToUuid
        ..clear()
        ..addAll(prevTxIdToUuid);
      _syncedCardBills = prevSyncedCardBills;
      _profileAnswers = prevProfileAnswers;
      _aiProviderConfig = prevAiProviderConfig;
      _hasLocalVault = prevHasLocalVault;
      _simulateNoConnections = prevSimulateNoConnections;
      _serverConnections = prevConnections;
      _syncCursor = prevSyncCursor;
      _lastSyncedAt = prevLastSyncedAt;
      _outbox
        ..clear()
        ..addAll(prevOutbox);
      _assistantSuggestions
        ..clear()
        ..addAll(prevSuggestions);
      _alerts = prevAlerts;
      _dataset = prevDataset;
      _rules
        ..clear()
        ..addAll(prevRules);
      _adjustments
        ..clear()
        ..addAll(prevAdjustments);
      _splitsByTxId
        ..clear()
        ..addAll(prevSplits);
      _budgets
        ..clear()
        ..addAll(prevBudgets);
      _goals
        ..clear()
        ..addAll(prevGoals);
      _spendingAlertRules
        ..clear()
        ..addAll(prevAlertRules);
      _receiptConsentAccepted = prevConsent;
      _selectedMonth = prevSelectedMonth;
      _spendingMonth = prevSpendingMonth;
      _historyFilter = prevHistoryFilter;
      _assistantMessages
        ..clear()
        ..addAll(prevAssistantMessages);
      _recompute();
      try {
        await _preferences.writeHasActiveServerProfile(
          prevHasActiveServerProfile,
        );
        await _preferences.writeAppMode(prevAppModePref);
      } catch (_) {}
      _notify();
      rethrow;
    }
  }

  void _recompute() {
    _invalidateWaves1To3ServerSnapshots();
    final accountsById = {for (final a in _dataset.accounts) a.id: a};
    _effectiveTransactions = List.unmodifiable(
      resolveEffectiveTransactions(
        originals: _dataset.transactions,
        rules: _rules,
        adjustments: _adjustments,
        accountsById: accountsById,
        splitsByTxId: _splitsByTxId,
        cnpjByTxId: _nfceCnpjByTxId,
      ),
    );
    _effectiveDataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: [for (final t in _effectiveTransactions) t.toTransaction()],
      today: _dataset.today,
    );
  }

  EffectiveTransaction _effectiveByIdImpl(int txId) =>
      _effectiveTransactions.firstWhere((t) => t.id == txId);

  List<TxAdjustment> _adjustmentsForImpl(int txId) => _adjustments
      .where((a) => a.txId == txId)
      .toList(growable: false)
      .reversed
      .toList(growable: false);

  /// Counts other transactions matching the same normalized original merchant
  /// that do not already have manual adjustments on the target fields.
  int _similarTransactionsCountImpl(
    int txId, {
    bool checkCategory = false,
    bool checkEssentiality = false,
    bool checkKind = false,
  }) {
    final target = effectiveById(txId);
    final key = merchantKeyFor(target.original.description);
    var count = 0;
    for (final other in _effectiveTransactions) {
      if (other.id == txId) continue;
      if (merchantKeyFor(other.original.description) != key) continue;
      final canAffectCategory =
          checkCategory &&
          !other.adjustedFields.contains(AdjustmentField.category);
      final canAffectEssentiality =
          checkEssentiality &&
          !other.adjustedFields.contains(AdjustmentField.essentiality);
      final canAffectKind =
          checkKind && !other.adjustedFields.contains(AdjustmentField.kind);
      if (canAffectCategory ||
          canAffectEssentiality ||
          canAffectKind ||
          (!checkCategory && !checkEssentiality && !checkKind)) {
        count++;
      }
    }
    return count;
  }

  int _ruleMatchCountImpl(UserRule rule) {
    final ruleCnpj = normalizeCnpj(rule.matchCnpj);
    final ruleKey = merchantKeyFor(rule.merchantKey);
    if (ruleCnpj == null && ruleKey.isEmpty) return 0;
    return _dataset.transactions
        .where(
          (t) => ruleMatchesTransaction(
            rule,
            merchantKey: merchantKeyFor(t.description),
            transactionCnpj:
                normalizeCnpj(_nfceCnpjByTxId[t.id]) ??
                extractCnpjFromText(t.description),
          ),
        )
        .length;
  }

  /// Ensures the local physical-cash wallet bank & account exist lazily.
  void _ensureCashAccountExists() {
    final hasCashBank = _dataset.banks.any((b) => b.id == AppState.cashBankId);
    final hasCashAcct = _dataset.accounts.any((a) => a.id == AppState.cashAccountId);
    if (hasCashBank && hasCashAcct) return;

    final nextBanks = [
      ..._dataset.banks,
      if (!hasCashBank)
        const Bank(
          AppState.cashBankId,
          'Dinheiro físico',
          colorValue: GranaTokens.cashBankColor,
          lastSyncedLabel: 'Lançamentos manuais locais',
        ),
    ];
    final nextAccounts = [
      ..._dataset.accounts,
      if (!hasCashAcct)
        const Account(
          id: AppState.cashAccountId,
          bankId: AppState.cashBankId,
          name: 'Carteira (Dinheiro)',
          kind: AccountKind.cash,
        ),
    ];
    _dataset = Dataset(
      banks: nextBanks,
      accounts: nextAccounts,
      transactions: _dataset.transactions,
      today: _dataset.today,
    );
  }

  /// RF-44: Quick-entry for physical cash spending. Works instantaneously in
  /// demo mode, encrypted local-device mode, AND while offline in server mode
  /// by queueing a persisted [PendingOutboxMutation] with idempotent
  /// `clientMutationId` that flushes on the next sync. Validation errors
  /// (HTTP 4xx) are surfaced and never queued.
  Future<EffectiveTransaction> _addCashTransactionImpl({
    required String description,
    required int amountCents,
    required DateTime date,
    SpendingCategory? category,
    Essentiality? essentiality,
    List<String> tags = const [],
    String? clientMutationId,
  }) async {
    _ensureCashAccountExists();
    final cleanedDesc = description.trim().isEmpty
        ? 'Gasto em dinheiro'
        : description.trim();
    final cleanedTags = decodeTags(encodeTags(tags));
    final localId = _localTxSeq++;
    final mutationSeq = _outboxSeq++;
    final trimmedMutationId = clientMutationId?.trim();
    final resolvedClientMutationId =
        (trimmedMutationId != null && trimmedMutationId.isNotEmpty)
        ? trimmedMutationId
        : 'cash-${DateTime.now().microsecondsSinceEpoch}-$mutationSeq';
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final signedAmount = -amountCents.abs();
    var queuedOffline = isServerMode && _isOffline;
    Transaction? serverCreatedTx;

    if (isServerMode && !_isOffline && isAuthenticated) {
      try {
        final created = await _apiClient.createCashTransaction(
          date: normalizedDate,
          description: cleanedDesc,
          amountCents: amountCents.abs(),
          category: category,
          essentiality: essentiality,
          tags: cleanedTags,
          clientMutationId: resolvedClientMutationId,
        );
        final serverTx = created.transaction;
        if (created.serverUuid != null) {
          _txIdToUuid[serverTx.id] = created.serverUuid!;
        }
        var resolvedAccountId = AppState.cashAccountId;
        if (serverTx.accountId.isNotEmpty) {
          resolvedAccountId = serverTx.accountId;
          if (!_dataset.accounts.any((a) => a.id == resolvedAccountId)) {
            final hasOtherSyntheticCashTxs = _dataset.transactions.any(
              (t) => t.accountId == AppState.cashAccountId,
            );
            final nextAccounts = <Account>[
              for (final a in _dataset.accounts)
                if (a.id != AppState.cashAccountId || hasOtherSyntheticCashTxs) a,
              Account(
                id: resolvedAccountId,
                bankId: AppState.cashBankId,
                name: 'Carteira (Dinheiro)',
                kind: AccountKind.cash,
              ),
            ];
            _dataset = Dataset(
              banks: _dataset.banks,
              accounts: nextAccounts,
              transactions: _dataset.transactions,
              today: _dataset.today,
            );
          }
        }
        serverCreatedTx = Transaction(
          id: serverTx.id,
          accountId: resolvedAccountId,
          date: serverTx.date,
          description: serverTx.description,
          amountCents: serverTx.amountCents,
          kind: serverTx.kind,
          category: serverTx.category,
          essentiality: serverTx.essentiality,
          paymentMethod: serverTx.paymentMethod ?? PaymentMethod.cash,
          tags: serverTx.tags,
          isAtypical: serverTx.isAtypical,
          splits: serverTx.splits,
          isCashEntry: true,
          pendingSync: false,
        );
      } on ApiException catch (error) {
        if (AppState._isRetryableOutboxError(error)) {
          if (error.isOffline) {
            _isOffline = true;
          }
          queuedOffline = true;
        } else {
          rethrow;
        }
      }
    }

    final tx =
        serverCreatedTx ??
        Transaction(
          id: localId,
          accountId: AppState.cashAccountId,
          date: normalizedDate,
          description: cleanedDesc,
          amountCents: signedAmount,
          kind: TxKind.expense,
          category: category,
          essentiality: essentiality,
          paymentMethod: PaymentMethod.cash,
          tags: cleanedTags,
          isCashEntry: true,
          pendingSync: queuedOffline,
        );

    if (queuedOffline) {
      _outbox.add(
        PendingOutboxMutation(
          id: 'outbox-$mutationSeq',
          type: OutboxMutationType.cashEntry,
          createdAt: DateTime.now(),
          localTxId: tx.id,
          payload: {
            'clientMutationId': resolvedClientMutationId,
            'date': formatTransactionDate(normalizedDate),
            'description': cleanedDesc,
            'amountCents': amountCents.abs(),
            'category': category?.name,
            'essentiality': essentiality?.name,
            'tags': cleanedTags,
          },
        ),
      );
    }

    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: [
        for (final existing in _dataset.transactions)
          if (existing.id != tx.id) existing,
        tx,
      ],
      today: _dataset.today,
    );
    _recompute();
    _evaluateSpendingAlertsForMonth(DateTime(date.year, date.month));
    if (isServerMode) {
      await _persistEncryptedCache();
    }
    _notify();
    await _persistLocalDeviceIfNeeded();
    return effectiveById(tx.id);
  }

  /// Manual entry for ANY payment method (`Dinheiro`, `Pix`, `Débito`,
  /// `Crédito`, `Boleto`, etc.) into any local account in
  /// [AppMode.localDevice] (or demo mode), persisted encrypted on device.
  Future<EffectiveTransaction> _addManualTransactionImpl({
    required String description,
    required int amountCents,
    required DateTime date,
    required String accountId,
    required PaymentMethod paymentMethod,
    TxKind kind = TxKind.expense,
    SpendingCategory? category,
    Essentiality? essentiality,
    List<String> tags = const [],
    String? seriesId,
  }) async {
    var resolvedAccountId = accountId;
    if (!_dataset.accounts.any((a) => a.id == resolvedAccountId)) {
      _ensureCashAccountExists();
      resolvedAccountId = AppState.cashAccountId;
    }

    final cleanedDesc = description.trim().isEmpty
        ? (kind == TxKind.income ? 'Receita manual' : 'Gasto manual')
        : description.trim();
    final cleanedTags = decodeTags(encodeTags(tags));
    final localId = _localTxSeq++;
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final signedAmount =
        (kind == TxKind.income ||
            kind == TxKind.refund ||
            kind == TxKind.redemption)
        ? amountCents.abs()
        : -amountCents.abs();
    final isExpenseLike = isSpendingKind(kind);

    final tx = Transaction(
      id: localId,
      accountId: resolvedAccountId,
      date: normalizedDate,
      description: cleanedDesc,
      amountCents: signedAmount,
      kind: kind,
      category: isExpenseLike ? category : null,
      essentiality: isExpenseLike ? essentiality : null,
      paymentMethod: paymentMethod,
      tags: cleanedTags,
      isCashEntry:
          paymentMethod == PaymentMethod.cash &&
          resolvedAccountId == AppState.cashAccountId,
      seriesId: (seriesId != null && seriesId.trim().isNotEmpty)
          ? seriesId.trim()
          : null,
    );

    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: [..._dataset.transactions, tx],
      today: _dataset.today,
    );
    _recompute();
    _evaluateSpendingAlertsForMonth(DateTime(date.year, date.month));
    _notify();
    await _persistLocalDeviceIfNeeded();
    return effectiveById(localId);
  }

  ManualTransactionSnapshot? _manualTransactionSnapshotImpl(int txId) {
    if (!isManualTransaction(txId)) return null;
    return _captureManualTransactionSnapshot(txId);
  }

  ManualTransactionSnapshot? _captureManualTransactionSnapshot(int txId) {
    final idx = _dataset.transactions.indexWhere((t) => t.id == txId);
    if (idx < 0) return null;
    final tx = _dataset.transactions[idx];
    final adjustments = [
      for (final a in _adjustments)
        if (a.txId == txId) a,
    ];
    final splits = _splitsByTxId[txId];
    final linkedPairs = <String, (int, int)>{
      for (final entry in _linkedTransferPairsById.entries)
        if (entry.value.$1 == txId || entry.value.$2 == txId)
          entry.key: entry.value,
    };
    return ManualTransactionSnapshot(
      transaction: tx,
      index: idx,
      adjustments: List.unmodifiable(adjustments),
      splits: splits == null ? null : List.unmodifiable(splits),
      irpfMark: _irpfMarksByTxId[txId],
      nfceCnpj: _nfceCnpjByTxId[txId],
      hadNfceReceipt: _nfceReceiptTxIds.contains(txId),
      linkedTransferPairs: Map.unmodifiable(linkedPairs),
    );
  }

  void _removeTransactionArtifacts(Set<int> txIds) {
    if (txIds.isEmpty) return;
    _adjustments.removeWhere((a) => txIds.contains(a.txId));
    for (final txId in txIds) {
      _splitsByTxId.remove(txId);
      _irpfMarksByTxId.remove(txId);
      _nfceCnpjByTxId.remove(txId);
      _nfceReceiptTxIds.remove(txId);
    }
    _linkedTransferPairsById.removeWhere(
      (_, pair) => txIds.contains(pair.$1) || txIds.contains(pair.$2),
    );
  }

  void _restoreTransactionArtifactsWithoutLinks(
    ManualTransactionSnapshot snapshot,
  ) {
    final txId = snapshot.transaction.id;
    _adjustments.removeWhere((a) => a.txId == txId);
    _adjustments.addAll(snapshot.adjustments);
    if (snapshot.splits != null) {
      _splitsByTxId[txId] = List<TxSplit>.from(snapshot.splits!);
    } else {
      _splitsByTxId.remove(txId);
    }
    if (snapshot.irpfMark != null) {
      _irpfMarksByTxId[txId] = snapshot.irpfMark!;
    } else {
      _irpfMarksByTxId.remove(txId);
    }
    if (snapshot.nfceCnpj != null) {
      _nfceCnpjByTxId[txId] = snapshot.nfceCnpj!;
    } else {
      _nfceCnpjByTxId.remove(txId);
    }
    if (snapshot.hadNfceReceipt) {
      _nfceReceiptTxIds.add(txId);
    } else {
      _nfceReceiptTxIds.remove(txId);
    }
  }

  Future<EffectiveTransaction?> _editManualTransactionImpl({
    required int txId,
    required String description,
    required int amountCents,
    required DateTime date,
    required String accountId,
    required PaymentMethod paymentMethod,
    required TxKind kind,
    SpendingCategory? category,
    Essentiality? essentiality,
    List<String>? tags,
    bool? isAtypical,
  }) async {
    if (!isManualTransaction(txId) || amountCents == 0) return null;
    final idx = _dataset.transactions.indexWhere((t) => t.id == txId);
    if (idx < 0) return null;
    final existing = _dataset.transactions[idx];

    final resolvedAccountId = _dataset.accounts.any((a) => a.id == accountId)
        ? accountId
        : existing.accountId;
    final cleanedDesc = description.trim().isEmpty
        ? (kind == TxKind.income ? 'Receita manual' : 'Gasto manual')
        : description.trim();
    final cleanedTags = tags == null
        ? existing.tags
        : decodeTags(encodeTags(tags));
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final signedAmount =
        (kind == TxKind.income ||
            kind == TxKind.refund ||
            kind == TxKind.redemption)
        ? amountCents.abs()
        : -amountCents.abs();
    final isExpenseLike = isSpendingKind(kind);
    final keepSplits =
        isExpenseLike && existing.amountCents.abs() == signedAmount.abs();
    if (!keepSplits) {
      _splitsByTxId.remove(txId);
    }
    _adjustments.removeWhere((a) => a.txId == txId);

    final updated = Transaction(
      id: existing.id,
      accountId: resolvedAccountId,
      date: normalizedDate,
      description: cleanedDesc,
      amountCents: signedAmount,
      kind: kind,
      category: isExpenseLike ? (category ?? existing.category) : null,
      essentiality: isExpenseLike
          ? (essentiality ?? existing.essentiality)
          : null,
      installment: existing.installment,
      installmentCount: existing.installmentCount,
      paymentMethod: paymentMethod,
      tags: cleanedTags,
      isAtypical: isExpenseLike ? (isAtypical ?? existing.isAtypical) : false,
      splits: keepSplits ? existing.splits : const [],
      isCashEntry:
          (!isLocalDeviceMode && existing.isCashEntry) ||
          (paymentMethod == PaymentMethod.cash &&
              resolvedAccountId == AppState.cashAccountId),
      pendingSync: existing.pendingSync,
      externalFitId: existing.externalFitId,
      seriesId: existing.seriesId,
    );

    if (existing.amountCents != updated.amountCents ||
        existing.date != updated.date ||
        existing.accountId != updated.accountId ||
        existing.kind != updated.kind) {
      _linkedTransferPairsById.removeWhere(
        (_, pair) => pair.$1 == txId || pair.$2 == txId,
      );
    }

    final nextTransactions = List<Transaction>.from(_dataset.transactions);
    nextTransactions[idx] = updated;
    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: nextTransactions,
      today: _dataset.today,
    );
    _recompute();

    final resolved = effectiveById(txId);
    final now = DateTime.now();
    var addedRuleOverride = false;
    void ensureOverride(AdjustmentField field, String? oldVal, String? newVal) {
      if (oldVal == newVal) return;
      _adjustments.add(
        TxAdjustment(
          id: 'adj-${_adjustmentSeq++}',
          txId: txId,
          field: field,
          oldValue: oldVal,
          newValue: newVal,
          timestamp: now,
        ),
      );
      addedRuleOverride = true;
    }

    ensureOverride(AdjustmentField.kind, resolved.kind.name, updated.kind.name);
    if (isExpenseLike) {
      if (updated.category != null) {
        ensureOverride(
          AdjustmentField.category,
          resolved.category?.name,
          updated.category!.name,
        );
      }
      if (updated.essentiality != null) {
        ensureOverride(
          AdjustmentField.essentiality,
          resolved.essentiality?.name,
          updated.essentiality!.name,
        );
      }
    }
    if (addedRuleOverride) {
      _recompute();
    }

    _evaluateSpendingAlertsForMonth(normalizedDate);
    _notify();
    await _persistLocalDeviceIfNeeded();
    return effectiveById(txId);
  }

  Future<ManualTransactionSnapshot?> _deleteManualTransactionImpl(int txId) async {
    if (!isManualTransaction(txId)) return null;
    final snapshot = _captureManualTransactionSnapshot(txId);
    if (snapshot == null) return null;

    _removeTransactionArtifacts({txId});
    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: _dataset.transactions
          .where((t) => t.id != txId)
          .toList(growable: false),
      today: _dataset.today,
    );
    _recompute();
    _evaluateSpendingAlertsForMonth(snapshot.transaction.date);
    _notify();
    await _persistLocalDeviceIfNeeded();
    return snapshot;
  }

  List<EffectiveTransaction> _manualSeriesTransactionsImpl(
    int txId, {
    bool fromCurrentOnward = false,
  }) {
    if (!isManualTransaction(txId)) return const [];
    final anchor = _dataset.transactions
        .where((t) => t.id == txId)
        .firstOrNull;
    final seriesId = anchor?.seriesId?.trim();
    if (anchor == null || seriesId == null || seriesId.isEmpty) {
      return const [];
    }
    final matches = _dataset.transactions
        .where((t) {
          if (t.seriesId?.trim() != seriesId) return false;
          if (!(t.isCashEntry || (isLocalDeviceMode && t.externalFitId == null))) {
            return false;
          }
          if (!fromCurrentOnward) return true;
          return t.date.isAfter(anchor.date) ||
              (t.date.isAtSameMomentAs(anchor.date) && t.id >= anchor.id);
        })
        .toList(growable: false)
      ..sort((a, b) {
        final byDate = a.date.compareTo(b.date);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    final effectiveByTxId = {
      for (final e in _effectiveTransactions) e.id: e,
    };
    return [
      for (final tx in matches)
        ?effectiveByTxId[tx.id],
    ];
  }

  Future<List<ManualTransactionSnapshot>> _deleteManualTransactionSeriesFromImpl(
    int txId,
  ) async {
    final targets = manualSeriesTransactions(txId, fromCurrentOnward: true);
    if (targets.isEmpty) return const [];
    final snapshots = <ManualTransactionSnapshot>[];
    final targetIds = <int>{};
    final affectedMonths = <DateTime>{};
    for (final item in targets) {
      final snap = _captureManualTransactionSnapshot(item.id);
      if (snap == null) continue;
      snapshots.add(snap);
      targetIds.add(item.id);
      affectedMonths.add(DateTime(item.date.year, item.date.month));
    }
    if (snapshots.isEmpty) return const [];

    _removeTransactionArtifacts(targetIds);
    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: _dataset.transactions
          .where((t) => !targetIds.contains(t.id))
          .toList(growable: false),
      today: _dataset.today,
    );
    _recompute();
    for (final month in affectedMonths) {
      _evaluateSpendingAlertsForMonth(month);
    }
    _notify();
    await _persistLocalDeviceIfNeeded();
    return snapshots;
  }

  Future<bool> _restoreManualTransactionSnapshotsImpl(
    List<ManualTransactionSnapshot> snapshots,
  ) async {
    if (isServerMode || snapshots.isEmpty) return false;
    final valid = snapshots
        .where(
          (snap) =>
              _dataset.accounts.any((a) => a.id == snap.transaction.accountId),
        )
        .toList(growable: false)
      ..sort((a, b) => a.index.compareTo(b.index));
    if (valid.isEmpty) return false;

    final nextTransactions = List<Transaction>.from(_dataset.transactions);
    final affectedMonths = <DateTime>{};
    for (final snapshot in valid) {
      final existingIdx = nextTransactions.indexWhere(
        (t) => t.id == snapshot.transaction.id,
      );
      if (existingIdx >= 0) {
        nextTransactions[existingIdx] = snapshot.transaction;
      } else {
        final insertAt = snapshot.index.clamp(0, nextTransactions.length);
        nextTransactions.insert(insertAt, snapshot.transaction);
      }
      _restoreTransactionArtifactsWithoutLinks(snapshot);
      affectedMonths.add(
        DateTime(snapshot.transaction.date.year, snapshot.transaction.date.month),
      );
    }

    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: nextTransactions,
      today: _dataset.today,
    );
    _restoreTransferLinksIfPresent(valid);
    _recompute();
    for (final month in affectedMonths) {
      _evaluateSpendingAlertsForMonth(month);
    }
    _notify();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

  Future<bool> _restoreManualTransactionSnapshotImpl(
    ManualTransactionSnapshot snapshot,
  ) async {
    if (isServerMode) return false;
    if (!_dataset.accounts.any((a) => a.id == snapshot.transaction.accountId)) {
      return false;
    }

    final nextTransactions = List<Transaction>.from(_dataset.transactions);
    final existingIdx = nextTransactions.indexWhere(
      (t) => t.id == snapshot.transaction.id,
    );
    if (existingIdx >= 0) {
      nextTransactions[existingIdx] = snapshot.transaction;
    } else {
      final insertAt = snapshot.index.clamp(0, nextTransactions.length);
      nextTransactions.insert(insertAt, snapshot.transaction);
    }

    _restoreTransactionArtifactsWithoutLinks(snapshot);
    _dataset = Dataset(
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: nextTransactions,
      today: _dataset.today,
    );
    _restoreTransferLinksIfPresent([snapshot]);
    _recompute();
    _evaluateSpendingAlertsForMonth(snapshot.transaction.date);
    _notify();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

  /// Appends immutable manual adjustments for only the fields that actually
  /// changed, keeping category and essentiality strictly independent (RF-24,
  /// RF-22, RF-23). Refuses mutations cleanly when in offline server mode
  /// (RF-21). When in authenticated online server mode, persists via
  /// `POST /api/v1/transactions/{id}/adjustments` and reconciles server IDs.
  List<TxAdjustment> _adjustTransactionImpl({
    required int txId,
    SpendingCategory? category,
    bool changeCategory = false,
    Essentiality? essentiality,
    bool changeEssentiality = false,
    TxKind? kind,
    bool changeKind = false,
    String? description,
    bool changeDescription = false,
    PaymentMethod? paymentMethod,
    bool changePaymentMethod = false,
    List<String>? tags,
    bool changeTags = false,
    bool? isAtypical,
    bool changeAtypical = false,
    String? reason,
  }) {
    if (!canEditTransactions) {
      return const [];
    }
    final current = effectiveById(txId);
    final now = DateTime.now();
    final trimmedReason = (reason == null || reason.trim().isEmpty)
        ? null
        : reason.trim();
    final created = <TxAdjustment>[];

    void addField(AdjustmentField field, String? oldVal, String? newVal) {
      if (oldVal == newVal) return;
      final adj = TxAdjustment(
        id: 'adj-${_adjustmentSeq++}',
        txId: txId,
        field: field,
        oldValue: oldVal,
        newValue: newVal,
        reason: trimmedReason,
        timestamp: now,
      );
      _adjustments.add(adj);
      created.add(adj);
    }

    String? cleanedDesc;
    if (changeDescription && description != null) {
      final cleaned = description.trim();
      if (cleaned.isNotEmpty) {
        cleanedDesc = cleaned;
        addField(AdjustmentField.description, current.description, cleaned);
      }
    }
    if (changeKind && kind != null) {
      addField(AdjustmentField.kind, current.kind.name, kind.name);
    }
    if (changeCategory) {
      addField(
        AdjustmentField.category,
        current.category?.name,
        category?.name,
      );
    }
    if (changeEssentiality) {
      addField(
        AdjustmentField.essentiality,
        current.essentiality?.name,
        essentiality?.name,
      );
    }
    if (changePaymentMethod && paymentMethod != null) {
      addField(
        AdjustmentField.paymentMethod,
        current.paymentMethod.name,
        paymentMethod.name,
      );
    }
    if (changeTags && tags != null) {
      final oldEncoded = encodeTags(current.tags);
      final newEncoded = encodeTags(tags);
      addField(AdjustmentField.tags, oldEncoded, newEncoded);
    }
    if (changeAtypical && isAtypical != null) {
      addField(
        AdjustmentField.atypical,
        current.isAtypical ? 'true' : 'false',
        isAtypical ? 'true' : 'false',
      );
    }

    if (created.isNotEmpty) {
      _recompute();
      _evaluateSpendingAlertsForMonth(
        DateTime(current.date.year, current.date.month),
      );
      _persistLocalDeviceIfNeeded();
      _notify();
      if (_shouldPersistToServer) {
        final nonTagAdjustments = created
            .where((a) => a.field != AdjustmentField.tags)
            .toList(growable: false);
        final tagAdjustment = created
            .where((a) => a.field == AdjustmentField.tags)
            .firstOrNull;
        final createdIds = {for (final a in created) a.id};
        final nonTagIds = {for (final a in nonTagAdjustments) a.id};
        final cleanedTags = tags == null ? null : decodeTags(encodeTags(tags));

        _enqueueServerMutation(() async {
          try {
            final serverTxId = _requireServerTxId(txId);
            if (nonTagAdjustments.isNotEmpty) {
              final persisted = await _apiClient.applyTransactionAdjustments(
                transactionId: serverTxId,
                category: changeCategory ? category : null,
                clearCategory: changeCategory && category == null,
                essentiality: changeEssentiality ? essentiality : null,
                clearEssentiality: changeEssentiality && essentiality == null,
                kind: changeKind ? kind : null,
                description: cleanedDesc,
                paymentMethod: changePaymentMethod ? paymentMethod : null,
                isAtypical: changeAtypical ? isAtypical : null,
                reason: trimmedReason,
              );
              if (persisted.isNotEmpty) {
                for (final localAdj in nonTagAdjustments) {
                  final match = persisted
                      .where(
                        (p) => p.txId == localAdj.txId && p.field == localAdj.field,
                      )
                      .firstOrNull;
                  if (match != null && match.id.isNotEmpty) {
                    _adjustmentLocalToServerId[localAdj.id] = match.id;
                  }
                }
                _adjustments.removeWhere((a) => nonTagIds.contains(a.id));
                _adjustments.addAll(persisted);
                _recompute();
              }
            }
            if (tagAdjustment != null && cleanedTags != null) {
              await _apiClient.updateTransactionTags(serverTxId, cleanedTags);
            }
            await _persistEncryptedCache();
            _notify();
          } on ApiException {
            _adjustments.removeWhere((a) => createdIds.contains(a.id));
            _recompute();
            rethrow;
          }
        });
      }
    }
    return created;
  }

  /// Replaces splits on [txId], strictly enforcing exact-cent sum (RN-24,
  /// ADR-013). Passing an empty list clears splits.
  bool _replaceSplitsImpl(int txId, List<TxSplit> splits) {
    if (!canEditTransactions) return false;
    final current = effectiveById(txId);
    final previousSplits = _splitsByTxId[txId];
    if (splits.isEmpty) {
      _splitsByTxId.remove(txId);
      _recompute();
      _persistLocalDeviceIfNeeded();
      _notify();
      if (_shouldPersistToServer) {
        _enqueueServerMutation(() async {
          try {
            final serverTxId = _requireServerTxId(txId);
            await _apiClient.replaceTransactionSplits(
              transactionId: serverTxId,
              transactionAmountCents: current.amountCents,
              splits: const [],
            );
            await _persistEncryptedCache();
          } on ApiException {
            if (previousSplits != null) {
              _splitsByTxId[txId] = previousSplits;
            }
            _recompute();
            rethrow;
          }
        });
      }
      return true;
    }
    if (!validateSplitTotal(current.amountCents, splits)) {
      return false;
    }
    final normalized = [
      for (var i = 0; i < splits.length; i++)
        splits[i].copyWith(
          id: splits[i].id.isEmpty ? 'split-$txId-${i + 1}' : splits[i].id,
          amountCents: splits[i].amountCents.abs(),
        ),
    ];
    _splitsByTxId[txId] = normalized;
    _recompute();
    _evaluateSpendingAlertsForMonth(
      DateTime(current.date.year, current.date.month),
    );
    _persistLocalDeviceIfNeeded();
    _notify();
    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final serverTxId = _requireServerTxId(txId);
          await _apiClient.replaceTransactionSplits(
            transactionId: serverTxId,
            transactionAmountCents: current.amountCents,
            splits: normalized,
          );
          await _persistEncryptedCache();
        } on ApiException {
          if (previousSplits != null) {
            _splitsByTxId[txId] = previousSplits;
          } else {
            _splitsByTxId.remove(txId);
          }
          _recompute();
          rethrow;
        }
      });
    }
    return true;
  }

  /// Applies append-only adjustments in batch across multiple selected
  /// transactions (Bulk Edit). Returns the number of modified transactions.
  int _applyBulkAdjustmentsImpl({
    required Set<int> txIds,
    SpendingCategory? category,
    bool changeCategory = false,
    Essentiality? essentiality,
    bool changeEssentiality = false,
    PaymentMethod? paymentMethod,
    bool changePaymentMethod = false,
    bool? isAtypical,
    bool changeAtypical = false,
    String? reason,
  }) {
    if (!canEditTransactions || txIds.isEmpty) return 0;
    var updatedCount = 0;
    final now = DateTime.now();
    final trimmedReason = (reason == null || reason.trim().isEmpty)
        ? 'Correção em lote'
        : reason.trim();
    final createdIds = <String>{};
    final affectedTxIds = <int>{};

    for (final txId in txIds) {
      final current = effectiveById(txId);
      var changedThis = false;

      void addField(AdjustmentField field, String? oldVal, String? newVal) {
        if (oldVal == newVal) return;
        final id = 'adj-${_adjustmentSeq++}';
        _adjustments.add(
          TxAdjustment(
            id: id,
            txId: txId,
            field: field,
            oldValue: oldVal,
            newValue: newVal,
            reason: trimmedReason,
            timestamp: now,
          ),
        );
        createdIds.add(id);
        changedThis = true;
      }

      if (changeCategory && isSpendingKind(current.kind)) {
        addField(
          AdjustmentField.category,
          current.category?.name,
          category?.name,
        );
      }
      if (changeEssentiality && isSpendingKind(current.kind)) {
        addField(
          AdjustmentField.essentiality,
          current.essentiality?.name,
          essentiality?.name,
        );
      }
      if (changePaymentMethod && paymentMethod != null) {
        addField(
          AdjustmentField.paymentMethod,
          current.paymentMethod.name,
          paymentMethod.name,
        );
      }
      if (changeAtypical && isAtypical != null) {
        addField(
          AdjustmentField.atypical,
          current.isAtypical ? 'true' : 'false',
          isAtypical ? 'true' : 'false',
        );
      }
      if (changedThis) {
        updatedCount++;
        affectedTxIds.add(txId);
      }
    }

    if (updatedCount > 0) {
      _recompute();
      _evaluateSpendingAlertsForMonth(_spendingMonth);
      _persistLocalDeviceIfNeeded();
      _notify();
      if (_shouldPersistToServer) {
        final createdLocalAdjs = [
          for (final a in _adjustments)
            if (createdIds.contains(a.id)) a,
        ];
        _enqueueServerMutation(() async {
          try {
            final serverTxUuids = [
              for (final id in affectedTxIds) _requireServerTxId(id),
            ];
            final persisted = await _apiClient.applyBulkAdjustments(
              transactionIds: serverTxUuids,
              category: changeCategory ? category : null,
              clearCategory: changeCategory && category == null,
              essentiality: changeEssentiality ? essentiality : null,
              clearEssentiality: changeEssentiality && essentiality == null,
              paymentMethod: changePaymentMethod ? paymentMethod : null,
              isAtypical: changeAtypical ? isAtypical : null,
              reason: trimmedReason,
            );
            if (persisted.isNotEmpty) {
              for (final localAdj in createdLocalAdjs) {
                final match = persisted
                    .where(
                      (p) =>
                          p.txId == localAdj.txId && p.field == localAdj.field,
                    )
                    .firstOrNull;
                if (match != null && match.id.isNotEmpty) {
                  _adjustmentLocalToServerId[localAdj.id] = match.id;
                }
              }
              _adjustments.removeWhere((a) => createdIds.contains(a.id));
              _adjustments.addAll(persisted);
              _recompute();
            }
            await _persistEncryptedCache();
            _notify();
          } on ApiException {
            _adjustments.removeWhere((a) => createdIds.contains(a.id));
            _recompute();
            rethrow;
          }
        });
      }
    }
    return updatedCount;
  }

  /// Appends an undo record pointing to [adjustmentId] (ADR-012, RF-25).
  /// When in authenticated online server mode, persists via
  /// `POST /api/v1/transactions/{id}/adjustments/{adjustmentId}/undo`.
  void _undoAdjustmentImpl(String adjustmentId) {
    if (!canEditTransactions) return;
    final index = _adjustments.indexWhere((a) => a.id == adjustmentId);
    if (index == -1) return;
    final target = _adjustments[index];
    if (target.isUndo || undoneIds.contains(target.id)) return;

    final optimistic = TxAdjustment(
      id: 'adj-${_adjustmentSeq++}',
      txId: target.txId,
      field: target.field,
      oldValue: target.newValue,
      newValue: target.oldValue,
      reason: 'Ajuste desfeito',
      timestamp: DateTime.now(),
      undoesId: target.id,
    );
    _adjustments.add(optimistic);
    _recompute();
    _persistLocalDeviceIfNeeded();
    _notify();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        try {
          final serverTxId = _requireServerTxId(target.txId);
          if (target.field == AdjustmentField.tags) {
            // Tags live on transaction_tag, not banking.adjustment; undo by
            // restoring the previous tag set via PUT /transactions/{id}/tags.
            await _apiClient.updateTransactionTags(
              serverTxId,
              decodeTags(target.oldValue),
            );
          } else {
            final resolvedAdjId = _resolveServerEntityId(
              adjustmentId,
              _adjustmentLocalToServerId,
            );
            final persisted = await _apiClient.undoTransactionAdjustment(
              transactionId: serverTxId,
              adjustmentId: resolvedAdjId,
            );
            if (persisted != null) {
              _adjustments.removeWhere((a) => a.id == optimistic.id);
              _adjustments.add(persisted);
              _recompute();
            }
          }
          await _persistEncryptedCache();
          _notify();
        } on ApiException {
          _adjustments.removeWhere((a) => a.id == optimistic.id);
          _recompute();
          rethrow;
        }
      });
    }
  }
}
