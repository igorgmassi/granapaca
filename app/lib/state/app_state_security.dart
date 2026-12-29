part of 'app_state.dart';

extension _AppStateSecurity on AppState {
  void _handleTokensChanged(AuthTokens? tokens) {
    _authTokens = tokens;
    _notify();
  }

  void _clearServerSessionData() {
    _authTokens = null;
    _apiClient.setTokens(null);
    _serverInfo = null;
    _activeSessions = const [];
    _isOffline = false;
    _serverMemoryClearedOnLock = false;
    _syncCursor = null;
    _lastSyncedAt = null;
    _serverConnections = [];
    _syncedCardBills = const [];
    _rules.clear();
    _adjustments.clear();
    _txIdToUuid.clear();
    _ruleLocalToServerId.clear();
    _budgetLocalToServerId.clear();
    _goalLocalToServerId.clear();
    _alertRuleLocalToServerId.clear();
    _adjustmentLocalToServerId.clear();
    _splitsByTxId.clear();
    _outbox.clear();
    _budgets.clear();
    _goals.clear();
    _spendingAlertRules.clear();
    _assistantSuggestions.clear();
    _assistantMessages.clear();
    _aiProviderConfig = const AiProviderConfig();
    _aiProviderPresets = const [];
    _profileAnswers = const ProfileAnswers();
    _receiptConsentAccepted = false;
    _clearWaves1To3TransientState();
    _alerts = const [];
    _dataset = Dataset(
      banks: const [],
      accounts: const [],
      transactions: const [],
      today: DateTime.now(),
    );
    _recompute();
  }

  void _clearInMemoryServerDataForLock() {
    _authTokens = null;
    _apiClient.setTokens(null);
    _activeSessions = const [];
    _isOffline = false;
    _syncCursor = null;
    _lastSyncedAt = null;
    _serverConnections = [];
    _syncedCardBills = const [];
    _rules.clear();
    _adjustments.clear();
    _txIdToUuid.clear();
    _ruleLocalToServerId.clear();
    _budgetLocalToServerId.clear();
    _goalLocalToServerId.clear();
    _alertRuleLocalToServerId.clear();
    _adjustmentLocalToServerId.clear();
    _splitsByTxId.clear();
    _outbox.clear();
    _budgets.clear();
    _goals.clear();
    _spendingAlertRules.clear();
    _assistantSuggestions.clear();
    _assistantMessages.clear();
    _aiProviderConfig = const AiProviderConfig();
    _aiProviderPresets = const [];
    _profileAnswers = const ProfileAnswers();
    _receiptConsentAccepted = false;
    _clearWaves1To3TransientState();
    _alerts = const [];
    _dataset = Dataset(
      banks: const [],
      accounts: const [],
      transactions: const [],
      today: DateTime.now(),
    );
    _recompute();
  }

  void _handleLockoutSessionCleared() {
    _clearServerSessionData();
    if (_serverUrl != null && _serverUrl!.trim().isNotEmpty) {
      _mode = AppMode.server;
    }
    _sessionClearedNotice =
        'Limite de 5 tentativas incorretas atingido. Por segurança, sua sessão '
        'e o cache offline foram encerrados e você precisa entrar novamente.';
    if (_hasLocalVault) {
      unawaited(_encryptedCache.wipe());
    } else {
      unawaited(_encryptedCache.wipeAll());
    }
    final wipeHandler = _vaultWipeHandler;
    if (wipeHandler != null) {
      unawaited(wipeHandler(serverOnly: _hasLocalVault));
    }
    unawaited(_preferences.writeHasActiveServerProfile(false));
    _notify();
  }

  /// Explicit double-confirmed reset for users who forgot their PIN in
  /// zero-server `AppMode.localDevice` mode: wipes the encrypted vault,
  /// disables PIN lock, and starts a clean local workspace.
  Future<void> _resetLocalVaultAfterForgottenPinImpl() async {
    await _encryptedCache.wipeAll();
    await (_vaultWipeHandler?.call(serverOnly: false) ?? Future<void>.value());
    _hasLocalVault = false;
    await _appLock.resetAndDisable();
    await startLocalDeviceMode();
  }

  Future<void> _handlePinConfigured(String pin) async {
    await _encryptedCache.protectWithPin(
      pin,
      iterations: _appLock.hashIterations,
    );
  }

  void _handlePinUnlocked(String pin) {
    final shouldRestoreServer =
        _mode == AppMode.server &&
        (_serverMemoryClearedOnLock ||
            (!isAuthenticated &&
                !_isOffline &&
                _preferences.readHasActiveServerProfile()));
    final shouldRestoreLocal =
        _mode == AppMode.localDevice && !_hasExplicitDataset;
    if (shouldRestoreServer || shouldRestoreLocal) {
      _isRestoringOfflineCache = true;
    }
    unawaited(
      _completePinUnlock(
        pin,
        shouldRestoreServer: shouldRestoreServer,
        shouldRestoreLocal: shouldRestoreLocal,
      ),
    );
  }

  Future<void> _completePinUnlock(
    String pin, {
    required bool shouldRestoreServer,
    required bool shouldRestoreLocal,
  }) async {
    try {
      final cacheUnlocked = await _encryptedCache.unlockWithPin(pin);
      if (!cacheUnlocked) return;
      await (_vaultPinUnlockHandler?.call(pin) ?? Future<void>.value());
      if (shouldRestoreServer) {
        _serverMemoryClearedOnLock = false;
        if (!isAuthenticated && !_isOffline) {
          await restoreFromEncryptedCache(markOffline: true);
        }
      } else if (shouldRestoreLocal && _mode == AppMode.localDevice) {
        await restoreLocalDeviceFromCache();
      }
    } finally {
      if (_isRestoringOfflineCache) {
        _isRestoringOfflineCache = false;
        _safeNotifyListeners();
      }
    }
  }

  void _handleBiometricUnlocked() {
    final shouldRestoreServer =
        _mode == AppMode.server &&
        (_serverMemoryClearedOnLock ||
            (!isAuthenticated &&
                !_isOffline &&
                _preferences.readHasActiveServerProfile()));
    final shouldRestoreLocal =
        _mode == AppMode.localDevice && !_hasExplicitDataset;
    if (shouldRestoreServer || shouldRestoreLocal) {
      _isRestoringOfflineCache = true;
      unawaited(
        _completeBiometricRestore(
          shouldRestoreServer: shouldRestoreServer,
          shouldRestoreLocal: shouldRestoreLocal,
        ),
      );
    }
  }

  Future<void> _completeBiometricRestore({
    required bool shouldRestoreServer,
    required bool shouldRestoreLocal,
  }) async {
    try {
      if (await _encryptedCache.hasPinWrappedKey() &&
          !_encryptedCache.hasUnlockedKeyInMemory) {
        _appLock.lockNow();
        return;
      }
      if (shouldRestoreServer) {
        _serverMemoryClearedOnLock = false;
        if (!isAuthenticated && !_isOffline) {
          await restoreFromEncryptedCache(markOffline: true);
        }
      } else if (shouldRestoreLocal && _mode == AppMode.localDevice) {
        await restoreLocalDeviceFromCache();
      }
    } finally {
      if (_isRestoringOfflineCache) {
        _isRestoringOfflineCache = false;
        _safeNotifyListeners();
      }
    }
  }

  Future<void> _handleLockDisabled() async {
    await _encryptedCache.removePinProtection();
  }

  void _handleAppLocked() {
    // Always evict and zero the DEK from RAM when locked, even when biometrics
    // are enabled (APP-H02).
    _encryptedCache.lockInMemory();
    if (_mode == AppMode.server) {
      _serverMemoryClearedOnLock = true;
      _clearInMemoryServerDataForLock();
    }
  }

  void _clearSessionClearedNoticeImpl() {
    if (_sessionClearedNotice == null) return;
    _sessionClearedNotice = null;
    _notify();
  }

  /// RF-01: validates [rawUrl] via `/api/v1/server-info` and persists it ONLY
  /// after verification succeeds. When changing from a previously configured
  /// server URL, ends the active session and wipes the encrypted local cache.
  Future<ServerInfo> _validateAndConnectServerImpl(String rawUrl) async {
    final normalized = GranaPaCaApiClient.normalizeServerUrl(rawUrl);
    final info = await _apiClient.fetchServerInfo(normalized);
    final normalizedString = normalized.toString();

    final isSwitchingServer =
        _serverUrl != null && _serverUrl != normalizedString;
    final leavingDemo = _mode == AppMode.demo;
    final leavingLocalDevice = _mode == AppMode.localDevice;
    if (isSwitchingServer || leavingLocalDevice) {
      await _apiClient.logout();
      await _encryptedCache.wipe();
      _authTokens = null;
      _activeSessions = const [];
    }
    if (isSwitchingServer || leavingDemo || leavingLocalDevice) {
      _syncCursor = null;
      _lastSyncedAt = null;
      _serverConnections = [];
      _syncedCardBills = const [];
      _rules.clear();
      _adjustments.clear();
      _txIdToUuid.clear();
      _splitsByTxId.clear();
      _outbox.clear();
      _budgets.clear();
      _goals.clear();
      _spendingAlertRules.clear();
      _assistantSuggestions.clear();
      _alerts = const [];
      _profileAnswers = const ProfileAnswers();
      _receiptConsentAccepted = false;
      _clearWaves1To3TransientState();
      _dataset = Dataset(
        banks: const [],
        accounts: const [],
        transactions: const [],
        today: DateTime.now(),
      );
      _seedAssistantWelcome();
      _recompute();
    }

    _serverUrl = normalizedString;
    _serverInfo = info;
    _mode = AppMode.server;
    _isOffline = false;
    _apiClient.setBaseUrl(normalized);
    await _preferences.writeServerUrl(normalizedString);
    await _preferences.writeAppMode(AppMode.server.name);
    _notify();
    return info;
  }

  /// Switches cleanly into zero-server encrypted on-device mode
  /// (`AppMode.localDevice`), initializing a clean personal workspace with a
  /// `"Carteira"` cash account plus an optional initial bank account, and
  /// immediately persisting the authenticated ciphertext in
  /// [EncryptedCacheStore] under [localDeviceNamespace].
  Future<void> _startLocalDeviceModeImpl({
    String? initialBankName,
    String? initialAccountName,
    int openingBalanceCents = 0,
  }) async {
    final hasInitialBank =
        initialBankName != null && initialBankName.trim().isNotEmpty;
    final now = DateTime.now();

    _mode = AppMode.localDevice;
    _isOffline = false;
    _serverMemoryClearedOnLock = false;
    _authTokens = null;
    _apiClient.setTokens(null);
    _serverInfo = null;
    _activeSessions = const [];
    _simulateNoConnections = false;
    _serverConnections = [];
    _syncedCardBills = const [];
    _txIdToUuid.clear();
    _syncCursor = null;
    _lastSyncedAt = now;
    _sessionClearedNotice = null;
    _rules.clear();
    _adjustments.clear();
    _splitsByTxId.clear();
    _outbox.clear();
    _budgets.clear();
    _goals.clear();
    _spendingAlertRules.clear();
    _assistantSuggestions.clear();
    _alerts = const [];
    _profileAnswers = const ProfileAnswers();
    _receiptConsentAccepted = false;
    _aiProviderConfig = const AiProviderConfig();
    _clearWaves1To3TransientState();

    _dataset = AppState._createCleanLocalDataset(
      today: now,
      walletOpeningBalanceCents: hasInitialBank ? 0 : openingBalanceCents,
    );

    if (hasInitialBank) {
      final cleanBank = initialBankName.trim();
      final cleanAccount =
          (initialAccountName == null || initialAccountName.trim().isEmpty)
          ? 'Conta corrente'
          : initialAccountName.trim();
      final bankId = 'local-bank-${_localBankSeq++}';
      final acctId = 'local-acct-${_localAccountSeq++}';
      final color = GranaTokens.bankPalette[0];
      _dataset = Dataset(
        banks: [
          ..._dataset.banks,
          Bank(
            bankId,
            cleanBank,
            colorValue: color,
            lastSyncedLabel: 'Conta local · neste aparelho',
          ),
        ],
        accounts: [
          ..._dataset.accounts,
          Account(
            id: acctId,
            bankId: bankId,
            name: cleanAccount,
            kind: AccountKind.checking,
            openingBalanceCents: openingBalanceCents,
          ),
        ],
        transactions: const [],
        today: _dataset.today,
      );
    }

    _selectedMonth = DateTime(_dataset.today.year, _dataset.today.month);
    _spendingMonth = _selectedMonth;
    final (from, to) = monthRange(_selectedMonth);
    _historyFilter = TxFilter(from: from, to: to);
    _seedAssistantWelcome();
    _recompute();

    await _preferences.writeHasActiveServerProfile(false);
    await _preferences.writeAppMode(AppMode.localDevice.name);
    await _persistLocalDeviceIfNeeded();
    _hasLocalVault = await _encryptedCache.hasLocalVault();
    _notify();
  }

  /// Restores the encrypted local-device workspace saved under
  /// [localDeviceNamespace] on startup or restart.
  Future<bool> _restoreLocalDeviceFromCacheImpl() async {
    try {
      final snapshot = await _encryptedCache.loadSnapshot(
        expectedServerUrl: AppState.localDeviceNamespace,
      );
      if (snapshot == null) return false;

      _hasLocalVault = true;
      _mode = AppMode.localDevice;
      _isOffline = false;
      _simulateNoConnections = false;
      _dataset = snapshot.toDataset();
      _lastSyncedAt = snapshot.lastSyncedAt;
      _syncCursor = null;
      _serverConnections = List<BankConnectionInfo>.from(snapshot.connections);
      _rules
        ..clear()
        ..addAll(snapshot.rules);
      _adjustments
        ..clear()
        ..addAll(snapshot.adjustments);
      _splitsByTxId
        ..clear()
        ..addAll(snapshot.splitsByTxId);
      for (final tx in _dataset.transactions) {
        if (tx.splits.isNotEmpty && !_splitsByTxId.containsKey(tx.id)) {
          _splitsByTxId[tx.id] = tx.splits;
        }
      }
      _budgets
        ..clear()
        ..addAll(snapshot.budgets);
      _goals
        ..clear()
        ..addAll(snapshot.goals);
      _spendingAlertRules
        ..clear()
        ..addAll(snapshot.spendingAlertRules);
      _receiptConsentAccepted = snapshot.receiptConsentAccepted;
      _profileAnswers = _profileAnswersFromJson(snapshot.profileAnswersJson);
      _aiProviderConfig = snapshot.aiProviderConfig ?? const AiProviderConfig();
      _alerts = snapshot.alerts
          .map(AppAlert.fromSyncItem)
          .toList(growable: false);

      _advanceSequenceCountersFromState();

      final focusDate = _dataset.transactions.isNotEmpty
          ? _dataset.transactions.first.date
          : _dataset.today;
      _selectedMonth = DateTime(focusDate.year, focusDate.month);
      _spendingMonth = _selectedMonth;
      final (from, to) = monthRange(_selectedMonth);
      _historyFilter = TxFilter(from: from, to: to);
      _seedAssistantWelcome();
      _recompute();
      _notify();
      return true;
    } catch (_) {
      return false;
    }
  }
}
