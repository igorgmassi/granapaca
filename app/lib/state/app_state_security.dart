part of 'app_state.dart';

extension _AppStateSecurity on AppState {
  Future<bool> _hasAnyLocalVault() async {
    final vault = _primaryVault;
    if (vault != null && await vault.hasVault(AppState.localDeviceNamespace)) {
      return true;
    }
    return _encryptedCache.hasLocalVault();
  }

  Future<bool> _hasPinWrappedKey() async {
    final vault = _primaryVault;
    if (vault != null) {
      return vault.hasPinWrappedKey();
    }
    return _encryptedCache.hasPinWrappedKey();
  }

  bool _hasUnlockedVaultKeyInMemory() {
    final vault = _primaryVault;
    if (vault != null) {
      return vault.hasUnlockedSession;
    }
    return _encryptedCache.hasUnlockedKeyInMemory;
  }

  Future<void> _wipeServerVault() async {
    final vault = _primaryVault;
    final url = _serverUrl?.trim();
    if (vault != null && url != null && url.isNotEmpty) {
      await vault.wipeNamespace(url);
    }
    await _encryptedCache.wipe();
  }

  Future<void> _wipeAllVaults() async {
    final vault = _primaryVault;
    if (vault != null) {
      await vault.wipeAll();
    }
    await _encryptedCache.wipeAll();
  }

  Future<void> _migrateLegacyVaultIfNeeded(
    String namespace, {
    String? pin,
  }) async {
    final vault = _primaryVault;
    if (vault == null) return;
    final hasLegacy = namespace == AppState.localDeviceNamespace
        ? await _encryptedCache.hasLocalVault()
        : await _encryptedCache.hasServerSnapshot();
    if (!hasLegacy) return;
    var unlockedForMigration = false;
    try {
      if (pin != null &&
          !_encryptedCache.hasUnlockedKeyInMemory &&
          await _encryptedCache.hasPinWrappedKey()) {
        unlockedForMigration = await _encryptedCache.unlockWithPin(pin);
        if (!unlockedForMigration) return;
      }
      await const VaultMigrationService().migrateNamespace(
        legacyCache: _encryptedCache,
        targetVault: vault,
        namespace: namespace,
        deleteLegacyOnSuccess: true,
      );
    } on CacheIntegrityException {
      return;
    } finally {
      if (unlockedForMigration) {
        _encryptedCache.lockInMemory();
      }
    }
  }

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
    _localMemoryClearedOnLock = false;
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

  void _clearInMemoryLocalDataForLock() {
    _serverConnections = [];
    _syncedCardBills = const [];
    _rules.clear();
    _adjustments.clear();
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
    _historyFilter = const TxFilter();
    _spendingBankId = null;
    _spendingAccountId = null;
    _lastSyncedAt = null;
    _syncCursor = null;
    _lastMutationError = null;
    _lastPersistenceError = null;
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
      unawaited(_wipeServerVault());
    } else {
      unawaited(_wipeAllVaults());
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
    await _wipeAllVaults();
    await (_vaultWipeHandler?.call(serverOnly: false) ?? Future<void>.value());
    _hasLocalVault = false;
    await _appLock.resetAndDisable();
    await startLocalDeviceMode();
  }

  Future<void> _handlePinConfigured(String pin) async {
    final vault = _primaryVault;
    if (vault != null) {
      await vault.protectWithPin(pin, iterations: _appLock.hashIterations);
      _encryptedCache.lockInMemory();
    } else {
      await _encryptedCache.protectWithPin(
        pin,
        iterations: _appLock.hashIterations,
      );
    }
    if (_mode == AppMode.localDevice && !_localMemoryClearedOnLock) {
      await _persistLocalDeviceIfNeeded();
    }
  }

  Future<bool> _handlePinUnlockAsync(String pin) async {
    final shouldRestoreServer =
        _mode == AppMode.server &&
        (_serverMemoryClearedOnLock ||
            (!isAuthenticated &&
                !_isOffline &&
                _preferences.readHasActiveServerProfile()));
    final shouldRestoreLocal =
        _mode == AppMode.localDevice &&
        (_localMemoryClearedOnLock || !_hasExplicitDataset);
    if (shouldRestoreServer || shouldRestoreLocal) {
      _isRestoringOfflineCache = true;
    }
    return _completePinUnlock(
      pin,
      shouldRestoreServer: shouldRestoreServer,
      shouldRestoreLocal: shouldRestoreLocal,
      attemptEpoch: _appLock.unlockEpoch,
      relockOnFailure: false,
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
        _mode == AppMode.localDevice &&
        (_localMemoryClearedOnLock || !_hasExplicitDataset);
    if (shouldRestoreServer || shouldRestoreLocal) {
      _isRestoringOfflineCache = true;
    }
    unawaited(
      _completePinUnlock(
        pin,
        shouldRestoreServer: shouldRestoreServer,
        shouldRestoreLocal: shouldRestoreLocal,
        attemptEpoch: _appLock.unlockEpoch,
        relockOnFailure: true,
      ),
    );
  }

  Future<bool> _completePinUnlock(
    String pin, {
    required bool shouldRestoreServer,
    required bool shouldRestoreLocal,
    required int attemptEpoch,
    required bool relockOnFailure,
  }) async {
    void failClosed(String notice) {
      _appLock.forceLockAfterUnlockFailure(
        notice: notice,
        expectedEpoch: attemptEpoch,
      );
    }

    try {
      final vault = _primaryVault;
      final requiresWrappedKey =
          (_hasLocalVault || _mode == AppMode.localDevice) &&
          _appLock.isEnabled &&
          _appLock.hasPin;
      if (requiresWrappedKey) {
        final bool hasWrapped;
        try {
          hasWrapped = await _hasPinWrappedKey();
        } catch (_) {
          failClosed(
            'Não foi possível ler ou decifrar a chave do cofre local. '
            'O app permaneceu bloqueado por segurança.',
          );
          return false;
        }
        if (_disposed || attemptEpoch != _appLock.unlockEpoch) return false;
        if (!hasWrapped) {
          failClosed(
            'A chave protegida do cofre local está ausente ou indisponível. '
            'O app permaneceu bloqueado por segurança.',
          );
          return false;
        }
      }

      final bool cacheUnlocked;
      try {
        cacheUnlocked = vault != null
            ? await vault.unlockWithPin(pin)
            : await _encryptedCache.unlockWithPin(pin);
      } catch (_) {
        failClosed(
          'Não foi possível ler ou decifrar a chave do cofre local. '
          'O app permaneceu bloqueado por segurança.',
        );
        return false;
      }
      if (_disposed || attemptEpoch != _appLock.unlockEpoch) return false;
      if (!cacheUnlocked) {
        failClosed(
          'Chave do cofre local inválida ou corrompida. '
          'O app permaneceu bloqueado por segurança.',
        );
        return false;
      }
      if (relockOnFailure && _appLock.isLocked) return false;
      if (shouldRestoreServer && _mode == AppMode.server) {
        final url = _serverUrl;
        if (url != null && url.isNotEmpty) {
          await _migrateLegacyVaultIfNeeded(url, pin: pin);
        }
        if (_disposed || attemptEpoch != _appLock.unlockEpoch) return false;
      } else if (shouldRestoreLocal && _mode == AppMode.localDevice) {
        await _migrateLegacyVaultIfNeeded(
          AppState.localDeviceNamespace,
          pin: pin,
        );
        if (_disposed || attemptEpoch != _appLock.unlockEpoch) return false;
      }
      if (relockOnFailure && _appLock.isLocked) return false;
      final bool vaultHandlerOk;
      try {
        vaultHandlerOk = await (_vaultPinUnlockHandler?.call(pin) ??
            Future<bool>.value(true));
      } catch (_) {
        failClosed(
          'Falha ao reabrir o cofre local protegido por PIN. '
          'O app permaneceu bloqueado por segurança.',
        );
        return false;
      }
      if (_disposed || attemptEpoch != _appLock.unlockEpoch) return false;
      if (!vaultHandlerOk) {
        failClosed(
          'Falha ao validar a chave do cofre local. '
          'O app permaneceu bloqueado por segurança.',
        );
        return false;
      }
      if (relockOnFailure && _appLock.isLocked) return false;
      if (shouldRestoreServer && _mode == AppMode.server) {
        _serverMemoryClearedOnLock = false;
        if (!isAuthenticated && !_isOffline) {
          await _restoreFromEncryptedCacheImpl(
            markOffline: true,
            expectedUnlockEpoch: attemptEpoch,
          );
        }
      } else if (shouldRestoreLocal && _mode == AppMode.localDevice) {
        final restored = await _restoreLocalDeviceFromCacheImpl(
          expectedUnlockEpoch: attemptEpoch,
        );
        if (restored) {
          _localMemoryClearedOnLock = false;
        }
      }
      return true;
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
        _mode == AppMode.localDevice &&
        (_localMemoryClearedOnLock || !_hasExplicitDataset);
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
    final attemptEpoch = _appLock.unlockEpoch;
    try {
      final bool hasWrapped;
      try {
        hasWrapped = await _hasPinWrappedKey();
      } catch (_) {
        _appLock.forceLockAfterUnlockFailure(
          notice:
              'Não foi possível verificar a chave do cofre local. '
              'O app foi mantido bloqueado por segurança.',
          expectedEpoch: attemptEpoch,
        );
        return;
      }
      if (_disposed || attemptEpoch != _appLock.unlockEpoch) return;
      if (hasWrapped && !_hasUnlockedVaultKeyInMemory()) {
        _appLock.lockNow();
        return;
      }
      if (_disposed || _appLock.isLocked) return;
      if (shouldRestoreServer && _mode == AppMode.server) {
        _serverMemoryClearedOnLock = false;
        if (!isAuthenticated && !_isOffline) {
          await restoreFromEncryptedCache(markOffline: true);
        }
      } else if (shouldRestoreLocal && _mode == AppMode.localDevice) {
        final restored = await restoreLocalDeviceFromCache();
        if (restored) {
          _localMemoryClearedOnLock = false;
        }
      }
    } finally {
      if (_isRestoringOfflineCache) {
        _isRestoringOfflineCache = false;
        _safeNotifyListeners();
      }
    }
  }

  Future<void> _handleLockDisabled() async {
    final vault = _primaryVault;
    if (vault != null) {
      await vault.removePinProtection();
      _encryptedCache.lockInMemory();
      return;
    }
    await _encryptedCache.removePinProtection();
  }

  void _handleAppLocked() {
    // Always evict and zero the DEK from RAM when locked, even when biometrics
    // are enabled (APP-H02).
    _primaryVault?.lockInMemory();
    _encryptedCache.lockInMemory();
    if (_mode == AppMode.server) {
      _serverMemoryClearedOnLock = true;
      _clearInMemoryServerDataForLock();
    } else if (_mode == AppMode.localDevice) {
      _localMemoryClearedOnLock = true;
      _clearInMemoryLocalDataForLock();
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
      await _wipeServerVault();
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
    _localMemoryClearedOnLock = false;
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
    _hasLocalVault = await _hasAnyLocalVault();
    _notify();
  }

  /// Restores the encrypted local-device workspace saved under
  /// [localDeviceNamespace] on startup or restart.
  Future<bool> _restoreLocalDeviceFromCacheImpl({
    int? expectedUnlockEpoch,
  }) async {
    try {
      final vault = _primaryVault;
      if (vault != null) {
        await _migrateLegacyVaultIfNeeded(AppState.localDeviceNamespace);
      }
      final snapshot = vault != null
          ? await vault.loadSnapshot(AppState.localDeviceNamespace)
          : await _encryptedCache.loadSnapshot(
              expectedServerUrl: AppState.localDeviceNamespace,
            );
      if (_disposed ||
          (expectedUnlockEpoch != null
              ? expectedUnlockEpoch != _appLock.unlockEpoch
              : _appLock.isLocked)) {
        return false;
      }
      if (snapshot == null) return false;

      _hasLocalVault = true;
      _mode = AppMode.localDevice;
      _localMemoryClearedOnLock = false;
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
