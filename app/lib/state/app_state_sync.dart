part of 'app_state.dart';

List<AppAlert> _defaultDemoAlerts() => const [
  AppAlert(
    id: 'alert-aurora-consent',
    title: 'Autorização do Banco Aurora vence em 15 dias',
    body:
        'Renove a permissão somente leitura pelo Meu Pluggy na sua instância '
        'para manter o extrato e as faturas atualizados.',
    dateLabel: '28/03/2026',
    target: AlertTarget.bankAurora,
    targetBankId: 'aurora',
  ),
  AppAlert(
    id: 'alert-card-bill',
    title: 'Fatura de março do Cartão Aurora fecha hoje',
    body:
        'A fatura aberta soma 9 compras, incluindo a parcela 5 de 10 de '
        'Notebook Loja Byte.',
    dateLabel: '28/03/2026',
    target: AlertTarget.bankAurora,
    targetBankId: 'aurora',
  ),
];

List<BankConnectionInfo> _demoConnectionsFromDataset(Dataset data) {
  final today = data.today;
  return [
    for (final b in data.banks)
      BankConnectionInfo(
        id: b.id,
        provider: 'demo',
        externalItemId: 'demo-${b.id}',
        institutionName: b.name,
        brandColor:
            '#${(b.colorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
        status: switch (b.connectionStatus) {
          ConnectionStatus.connected => BankConnectionStatus.upToDate,
          ConnectionStatus.expiringSoon => BankConnectionStatus.upToDate,
          ConnectionStatus.needsReconnect => BankConnectionStatus.expired,
        },
        lastSyncedAt: DateTime(today.year, today.month, today.day, 8, 15),
        consentExpiresAt: b.consentDaysRemaining == null
            ? null
            : today.add(Duration(days: b.consentDaysRemaining!)),
        expiringSoon:
            b.consentDaysRemaining != null && b.consentDaysRemaining! <= 30,
      ),
  ];
}

bool _isStorageQuotaError(Object error) {
  final text = error.toString();
  return RegExp(
    r'quota|ns_error_dom_quota_reached|no space left|enospc|'
    r'espaço insuficiente|armazenamento cheio|limite de armazenamento',
    caseSensitive: false,
  ).hasMatch(text);
}

Map<String, dynamic> _profileAnswersToJson(ProfileAnswers answers) => {
  'occupations': [for (final o in answers.occupations) o.name],
  'homeTraits': [for (final h in answers.homeTraits) h.name],
  'transportModes': [for (final t in answers.transportModes) t.name],
};

ProfileAnswers _profileAnswersFromJson(Map<String, dynamic> json) {
  final occNames = ((json['occupations'] as List<dynamic>?) ?? const [])
      .map((e) => e.toString())
      .toSet();
  final homeNames = ((json['homeTraits'] as List<dynamic>?) ?? const [])
      .map((e) => e.toString())
      .toSet();
  final transportNames =
      ((json['transportModes'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toSet();
  return ProfileAnswers(
    occupations: {
      for (final o in ProfileOccupation.values)
        if (occNames.contains(o.name)) o,
    },
    homeTraits: {
      for (final h in HomeTrait.values)
        if (homeNames.contains(h.name)) h,
    },
    transportModes: {
      for (final t in TransportMode.values)
        if (transportNames.contains(t.name)) t,
    },
  );
}

bool _isLocalSyntheticId(String id) {
  final trimmed = id.trim();
  return trimmed.isEmpty ||
      RegExp(r'^(user-rule|budget|goal|alert-rule|adj)-\d+$').hasMatch(trimmed) ||
      trimmed.startsWith('profile-') ||
      trimmed.startsWith('custom-');
}

String? _occupationApiId(ProfileOccupation occ) => switch (occ) {
  ProfileOccupation.remoteWork || ProfileOccupation.developer => 'desenvolvedor',
  ProfileOccupation.workVehicle || ProfileOccupation.rideshareDriver => 'motorista-de-app',
  ProfileOccupation.designer => 'designer',
  ProfileOccupation.studiesAndCourses || ProfileOccupation.student => 'estudante',
  ProfileOccupation.teacher => 'professor',
  ProfileOccupation.mealsAtWork || ProfileOccupation.noWorkExpenses => null,
};

String? _homeTraitApiId(HomeTrait trait) => switch (trait) {
  HomeTrait.quickSoloMeals || HomeTrait.livesAlone => 'casa-sozinho',
  HomeTrait.familyGroceries || HomeTrait.withFamily => 'casa-familia',
  HomeTrait.continuousHealth || HomeTrait.hasChildren => 'casa-filhos',
  HomeTrait.petsCare || HomeTrait.hasPets => 'casa-pets',
  HomeTrait.gymAndWellness => null,
};

String? _transportModeApiId(TransportMode mode) => switch (mode) {
  TransportMode.ownVehicle || TransportMode.carOrMotorcycle => 'transporte-carro-moto',
  TransportMode.publicTransit => 'transporte-publico',
  TransportMode.rideshareApps || TransportMode.rideshare => 'transporte-aplicativo',
  TransportMode.bikeOrWalk => 'transporte-bicicleta-ape',
  TransportMode.noTransportSpend => null,
};

const Map<String, List<String>> _localProfileRuleToServerTemplates = {
  'profile-remote-internet': [
    'dev-internet-estavel',
    'dev-ferramentas-nuvem',
    'dev-internet',
    'dev-cloud-tools',
  ],
  'profile-remote-equipment': [
    'dev-equipamento-escritorio',
    'dev-educacao-tecnica',
    'dev-hardware',
    'dev-education',
  ],
  'profile-work-fuel': [
    'driver-combustivel',
    'driver-manutencao-veiculo',
    'driver-plano-dados',
    'driver-lavagem-estetica',
    'driver-fuel',
    'driver-maintenance',
    'driver-mobile',
  ],
  'profile-study-books': [
    'student-mensalidade-cursos',
    'student-livros-materiais',
    'student-internet-estudo',
    'student-education',
    'student-internet',
  ],
  'profile-solo-bakery': [
    'solo-contas-moradia',
    'solo-mercado-essencial',
    'solo-refeicoes-praticas',
    'home-solo-market',
    'home-solo-delivery',
  ],
  'profile-home-market': [
    'family-mercado-mensal',
    'family-saude-plano',
    'home-family-market',
  ],
  'profile-home-maintenance': [
    'family-moradia-compartilhada',
    'home-family-housing',
  ],
  'profile-health-pharmacy': [
    'kids-escola-creche',
    'kids-saude-pediatria',
    'kids-alimentacao-lanches',
    'kids-atividades-extras',
    'home-kids-education',
    'home-kids-health',
  ],
  'profile-vehicle-fuel': [
    'vehicle-combustivel',
    'vehicle-manutencao-seguro',
    'vehicle-pedagio-estacionamento',
    'vehicle-lavagem',
    'transport-own-vehicle',
  ],
  'profile-rideshare-daily': [
    'ridehail-corridas-rotina',
    'ridehail-assinatura-desconto',
    'transport-app-rides',
  ],
  'profile-no-transport-rideshare': [
    'active-manutencao-bike',
    'active-calcados-equipamentos',
    'active-transporte-alternativo',
    'transport-bike',
    'transport-bike-apps',
  ],
  'profile-dev-internet': [
    'dev-internet-estavel',
    'dev-ferramentas-nuvem',
    'dev-internet',
    'dev-cloud-tools',
  ],
  'profile-dev-notebook': [
    'dev-equipamento-escritorio',
    'dev-educacao-tecnica',
    'dev-hardware',
    'dev-education',
  ],
  'profile-driver-fuel': [
    'driver-combustivel',
    'driver-manutencao-veiculo',
    'driver-plano-dados',
    'driver-lavagem-estetica',
    'driver-fuel',
    'driver-maintenance',
    'driver-mobile',
  ],
  'profile-designer-notebook': [
    'designer-ferramentas-criativas',
    'designer-internet-armazenamento',
    'designer-software',
    'designer-internet',
    'designer-hardware',
  ],
  'profile-designer-books': [
    'designer-cursos-referencias',
    'designer-materiais-impressao',
  ],
  'profile-student-books': [
    'student-mensalidade-cursos',
    'student-livros-materiais',
    'student-internet-estudo',
    'student-education',
    'student-internet',
  ],
  'profile-student-rideshare': [
    'student-transporte-aulas',
    'student-transport',
  ],
  'profile-teacher-books': [
    'teacher-livros-didaticos',
    'teacher-formacao-continuada',
    'teacher-saude-voz',
    'teacher-materials',
    'teacher-health',
  ],
  'profile-teacher-internet': [
    'teacher-internet-aulas',
    'teacher-internet',
  ],
  'profile-alone-bakery': [
    'solo-contas-moradia',
    'solo-mercado-essencial',
    'solo-refeicoes-praticas',
    'home-solo-market',
    'home-solo-delivery',
  ],
  'profile-family-market': [
    'family-mercado-mensal',
    'family-saude-plano',
    'home-family-market',
  ],
  'profile-family-home': [
    'family-moradia-compartilhada',
    'home-family-housing',
  ],
  'profile-children-pharmacy': [
    'kids-escola-creche',
    'kids-saude-pediatria',
    'kids-alimentacao-lanches',
    'kids-atividades-extras',
    'home-kids-education',
    'home-kids-health',
  ],
  'profile-pets-care': [
    'pets-racao-petshop',
    'pets-veterinario',
    'pets-banho-tosa',
    'home-pets-care',
  ],
  'profile-car-fuel': [
    'vehicle-combustivel',
    'vehicle-manutencao-seguro',
    'vehicle-pedagio-estacionamento',
    'vehicle-lavagem',
    'transport-own-vehicle',
  ],
  'profile-transit-fuel': [
    'transit-passagens-recarga',
    'transit-corrida-apoio',
    'transport-public',
    'transport-public-apps',
  ],
  'profile-rideshare-app': [
    'ridehail-corridas-rotina',
    'ridehail-assinatura-desconto',
    'transport-app-rides',
  ],
  'profile-bike-rideshare': [
    'active-manutencao-bike',
    'active-calcados-equipamentos',
    'active-transporte-alternativo',
    'transport-bike',
    'transport-bike-apps',
  ],
  'profile-bike-gym': [
    'active-manutencao-bike',
    'active-calcados-equipamentos',
    'active-transporte-alternativo',
    'transport-bike',
    'transport-bike-apps',
  ],
};

extension _AppStateSync on AppState {
  Future<void> _persistLocalDeviceIfNeeded() {
    if (!isLocalDeviceMode) return Future<void>.value();
    _lastSyncedAt = DateTime.now();
    _localPersistChain = _localPersistChain.catchError((_) {}).then((_) async {
      try {
        await _persistEncryptedCache(namespaceOverride: AppState.localDeviceNamespace);
        _hasLocalVault = true;
        if (_lastPersistenceError != null) {
          _lastPersistenceError = null;
          _safeNotifyListeners();
        }
      } catch (error) {
        if (error is CacheIntegrityException) {
          _lastPersistenceError = error.message;
        } else if (_isStorageQuotaError(error)) {
          _lastPersistenceError =
              'Espaço de armazenamento esgotado (quota excedida) neste aparelho. '
              'Exporte um backup .gpaca e libere espaço para continuar salvando.';
        } else {
          _lastPersistenceError =
              'Não foi possível salvar os dados locais cifrados neste aparelho.';
        }
        _lastMutationError = _lastPersistenceError;
        _safeNotifyListeners();
      }
    });
    return _localPersistChain;
  }

  void _advanceSequenceCountersFromState() {
    var maxTx = _localTxSeq;
    for (final t in _dataset.transactions) {
      if (t.id >= maxTx) maxTx = t.id + 1;
    }
    for (final m in _outbox) {
      if (m.localTxId >= maxTx) maxTx = m.localTxId + 1;
    }
    _localTxSeq = maxTx;

    int nextSeqFromIds(Iterable<String> ids, String prefix, int current) {
      var next = current;
      for (final id in ids) {
        if (id.startsWith(prefix)) {
          final parsed = int.tryParse(id.substring(prefix.length));
          if (parsed != null && parsed >= next) next = parsed + 1;
        }
      }
      return next;
    }

    _outboxSeq = nextSeqFromIds(
      _outbox.map((m) => m.id),
      'outbox-',
      _outboxSeq,
    );

    _adjustmentSeq = nextSeqFromIds(
      _adjustments.map((a) => a.id),
      'adj-',
      _adjustmentSeq,
    );
    _ruleSeq = nextSeqFromIds(
      _rules.map((r) => r.id),
      'user-rule-',
      _ruleSeq,
    );
    _planningSeq = nextSeqFromIds(
      [
        ..._budgets.map((b) => b.id),
        ..._goals.map((g) => g.id),
        ..._spendingAlertRules.map((a) => a.id),
      ],
      'budget-',
      _planningSeq,
    );
    _planningSeq = nextSeqFromIds(
      _goals.map((g) => g.id),
      'goal-',
      _planningSeq,
    );
    _planningSeq = nextSeqFromIds(
      _spendingAlertRules.map((a) => a.id),
      'alert-rule-',
      _planningSeq,
    );
    _localBankSeq = nextSeqFromIds(
      _dataset.banks.map((b) => b.id),
      'local-bank-',
      _localBankSeq,
    );
    _localAccountSeq = nextSeqFromIds(
      _dataset.accounts.map((a) => a.id),
      'local-acct-',
      _localAccountSeq,
    );
  }

  /// Switches back into Demo Mode with deterministic fictitious data (RF-63).
  void _enterDemoModeImpl() {
    _mode = AppMode.demo;
    _isOffline = false;
    _serverMemoryClearedOnLock = false;
    _localMemoryClearedOnLock = false;
    _authTokens = null;
    _apiClient.setTokens(null);
    _activeSessions = const [];
    _dataset = demoDataset();
    _serverConnections = _demoConnectionsFromDataset(_dataset);
    _syncedCardBills = const [];
    _alerts = _defaultDemoAlerts();
    _rules.clear();
    _adjustments.clear();
    _txIdToUuid.clear();
    _splitsByTxId.clear();
    _outbox.clear();
    _profileAnswers = const ProfileAnswers();
    _aiProviderConfig = const AiProviderConfig();
    _receiptConsentAccepted = false;
    _selectedMonth = DateTime(_dataset.today.year, _dataset.today.month);
    _spendingMonth = _selectedMonth;
    final (from, to) = monthRange(_selectedMonth);
    _historyFilter = TxFilter(from: from, to: to);
    unawaited(_preferences.writeHasActiveServerProfile(false));
    _seedDemoPlanningAndAssistant();
    _recompute();
    unawaited(_preferences.writeAppMode(AppMode.demo.name));
    _notify();
  }

  /// RF-02: creates the single owner account on a newly validated instance.
  Future<SetupOwnerResult> _setupOwnerImpl({
    required String email,
    required String displayName,
    required String password,
    String? householdName,
  }) async {
    final result = await _apiClient.setupOwner(
      email: email,
      displayName: displayName,
      password: password,
      householdName: householdName,
    );
    if (_serverInfo != null) {
      _serverInfo = ServerInfo(
        app: _serverInfo!.app,
        version: _serverInfo!.version,
        apiVersion: _serverInfo!.apiVersion,
        ownerConfigured: true,
        providerMode: _serverInfo!.providerMode,
      );
    }
    _notify();
    return result;
  }

  /// RF-03: logs in against the configured server.
  Future<LoginResult> _loginImpl({
    required String email,
    required String password,
    String? totpCode,
    String? recoveryCode,
    String? deviceName,
  }) async {
    _sessionClearedNotice = null;
    final result = await _apiClient.login(
      email: email,
      password: password,
      totpCode: totpCode,
      recoveryCode: recoveryCode,
      deviceName: deviceName,
    );
    if (!result.isTotpSetupRequired && result.tokens != null) {
      _authTokens = result.tokens;
      _mode = AppMode.server;
      _isOffline = false;
      _simulateNoConnections = false;
      await _preferences.writeHasActiveServerProfile(true);
      _notify();
    }
    return result;
  }

  Future<TotpSetupData> _beginTotpSetupImpl(String pendingToken) =>
      _apiClient.beginTotpSetup(pendingToken);

  Future<TotpConfirmResult> _confirmTotpImpl(
    String pendingToken,
    String code,
  ) async {
    final result = await _apiClient.confirmTotp(pendingToken, code);
    _authTokens = result.tokens;
    _mode = AppMode.server;
    _isOffline = false;
    _simulateNoConnections = false;
    await _preferences.writeHasActiveServerProfile(true);
    _notify();
    return result;
  }

  /// RF-03: loads active sessions for Settings.
  Future<List<ActiveSession>> _loadActiveSessionsImpl() async {
    final sessions = await _apiClient.listSessions();
    _activeSessions = sessions;
    _notify();
    return sessions;
  }

  /// RF-03: revokes one active device session.
  Future<void> _revokeActiveSessionImpl(String sessionId) async {
    await _apiClient.revokeSession(sessionId);
    _activeSessions = _activeSessions
        .where((s) => s.id != sessionId)
        .toList(growable: false);
    _notify();
  }

  /// RF-03: signs out of the current session, clears in-memory financial data,
  /// disables local App Lock so keys are never re-created unwrapped silently,
  /// and wipes the encrypted offline cache.
  Future<void> _logoutImpl() async {
    await _apiClient.logout();
    _clearServerSessionData();
    await _appLock.resetAndDisable();
    await _wipeAllVaults();
    await (_vaultWipeHandler?.call(serverOnly: false) ?? Future<void>.value());
    _hasLocalVault = false;
    await _preferences.writeHasActiveServerProfile(false);
    _notify();
  }

  /// Permanently purges the owner account and all household data on the
  /// self-hosted server (`POST /api/v1/account/purge`), then clears all local
  /// state, App Lock, and encrypted caches.
  Future<void> _purgeAccountImpl({
    required String password,
    required String totpCode,
    required String confirmationText,
  }) async {
    await _apiClient.purgeAccount(
      password: password,
      totpCode: totpCode,
      confirmationText: confirmationText,
    );
    _clearServerSessionData();
    await _appLock.resetAndDisable();
    await _wipeAllVaults();
    await (_vaultWipeHandler?.call(serverOnly: false) ?? Future<void>.value());
    _hasLocalVault = false;
    await _preferences.writeHasActiveServerProfile(false);
    _notify();
  }

  /// RF-12: registers a Pluggy item ID and triggers an immediate sync.
  Future<SyncConnectionsResult> _connectPluggyAndSyncImpl({
    String? externalItemId,
    String? institutionName,
  }) async {
    if (externalItemId != null && externalItemId.trim().isNotEmpty) {
      await _apiClient.registerPluggyConnection(
        externalItemId.trim(),
        institutionName: institutionName,
      );
    }
    final result = await _apiClient.syncConnections();
    await refreshConnections();
    return result;
  }

  /// RF-14: refreshes the list of bank connections from the server.
  Future<List<BankConnectionInfo>> _refreshConnectionsImpl() async {
    if (!isServerMode) return connections;
    try {
      final items = await _apiClient.fetchConnections();
      _serverConnections = List<BankConnectionInfo>.from(items);
      _isOffline = false;
      _notify();
      return items;
    } on ApiException catch (error) {
      if (error.isOffline) {
        _isOffline = true;
        _notify();
      }
      rethrow;
    }
  }

  /// RF-44: replays pending offline cash-entry mutations to the server using
  /// idempotent `clientMutationId`, replacing synthetic local IDs with the
  /// canonical server transaction so subsequent delta sync never duplicates it.
  Future<int> _flushPendingOutboxImpl() {
    final inFlight = _ongoingOutboxFlush;
    if (inFlight != null) return inFlight;

    final future = _performFlushPendingOutbox();
    _ongoingOutboxFlush = future;
    return future.whenComplete(() {
      if (identical(_ongoingOutboxFlush, future)) {
        _ongoingOutboxFlush = null;
      }
    });
  }

  Future<int> _performFlushPendingOutbox() async {
    if (!isServerMode || _outbox.isEmpty || !isAuthenticated) return 0;
    var flushed = 0;
    final snapshot = List<PendingOutboxMutation>.of(_outbox);
    final processedIds = <String>{};
    final replacedByLocalId = <int, Transaction>{};
    final droppedLocalIds = <int>{};

    for (final mutation in snapshot) {
      if (mutation.type == OutboxMutationType.cashEntry) {
        try {
          final p = mutation.payload;
          final clientMutationId =
              (p['clientMutationId'] as String?) ?? mutation.id;
          final created = await _apiClient.createCashTransaction(
            date: parseStrictTransactionDate(p['date'] as String),
            description: p['description'] as String,
            amountCents: (p['amountCents'] as num).toInt(),
            category: parseSpendingCategory(p['category'] as String?),
            essentiality: parseEssentiality(p['essentiality'] as String?),
            tags: ((p['tags'] as List<dynamic>?) ?? const [])
                .map((e) => e.toString())
                .toList(growable: false),
            clientMutationId: clientMutationId,
          );
          final serverTx = created.transaction;
          if (created.serverUuid != null) {
            _txIdToUuid[serverTx.id] = created.serverUuid!;
          }
          final resolvedAccountId =
              serverTx.accountId.isNotEmpty &&
                  _dataset.accounts.any((a) => a.id == serverTx.accountId)
              ? serverTx.accountId
              : AppState.cashAccountId;
          flushed++;
          processedIds.add(mutation.id);
          replacedByLocalId[mutation.localTxId] = Transaction(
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
          } else {
            // Non-retryable 4xx validation error: drop from outbox and surface.
            _lastMutationError = error.message;
            processedIds.add(mutation.id);
            droppedLocalIds.add(mutation.localTxId);
          }
        }
      }
    }

    if (processedIds.isNotEmpty) {
      _outbox.removeWhere((m) => processedIds.contains(m.id));
    }

    if (replacedByLocalId.isNotEmpty || droppedLocalIds.isNotEmpty) {
      final serverIdsAdded = <int>{};
      final updatedTxs = <Transaction>[];
      for (final t in _dataset.transactions) {
        if (droppedLocalIds.contains(t.id)) {
          continue;
        }
        final replacement = replacedByLocalId[t.id];
        if (replacement != null) {
          if (serverIdsAdded.add(replacement.id)) {
            updatedTxs.add(replacement);
          }
          continue;
        }
        if (serverIdsAdded.add(t.id)) {
          updatedTxs.add(t);
        }
      }
      for (final replacement in replacedByLocalId.values) {
        if (serverIdsAdded.add(replacement.id)) {
          updatedTxs.add(replacement);
        }
      }
      _dataset = Dataset(
        banks: _dataset.banks,
        accounts: _dataset.accounts,
        transactions: updatedTxs,
        today: _dataset.today,
      );
      _recompute();
      await _persistEncryptedCache();
      _notify();
    }
    return flushed;
  }

  /// RF-13, RF-21 & RF-44: flushes pending offline cash entries, pulls
  /// incremental changes using the saved cursor, saves the updated encrypted
  /// offline snapshot, or gracefully falls back to the encrypted cache when
  /// the server is unreachable.
  Future<bool> _syncFromServerImpl({bool triggerBankSync = false}) async {
    if (!isServerMode) return false;
    if (_isSyncing) return false;
    _isSyncing = true;
    _notify();

    try {
      await flushPendingOutbox();
      if (triggerBankSync) {
        await _apiClient.syncConnections();
      }
      const maxSyncPages = 50;
      var pagesFetched = 0;
      while (pagesFetched < maxSyncPages) {
        final previousCursor = _syncCursor;
        SyncChangesResponse delta;
        try {
          delta = await _apiClient.fetchSyncChanges(cursor: _syncCursor);
        } on ApiException catch (error) {
          if (error.fullResyncRequired && _syncCursor != null) {
            _syncCursor = null;
            delta = await _apiClient.fetchSyncChanges(cursor: null);
          } else {
            rethrow;
          }
        }
        if (delta.fullResyncRequired && _syncCursor != null) {
          _syncCursor = null;
          delta = await _apiClient.fetchSyncChanges(cursor: null);
        }
        _applySyncDelta(delta);
        pagesFetched++;
        if (!delta.hasMore) break;
        final next = delta.nextCursor;
        if (next == null || next.isEmpty || next == previousCursor) break;
      }
      await _hydrateServerModulesBestEffort();
      _isOffline = false;
      await _preferences.writeHasActiveServerProfile(true);
      await _persistEncryptedCache();
      return true;
    } on ApiException catch (error) {
      if (error.isOffline) {
        _isOffline = true;
        await restoreFromEncryptedCache();
        return false;
      }
      rethrow;
    } finally {
      _isSyncing = false;
      _notify();
    }
  }

  /// RF-21: loads the last synced encrypted snapshot for the configured server.
  Future<bool> _restoreFromEncryptedCacheImpl({
    bool markOffline = true,
    int? expectedUnlockEpoch,
  }) async {
    final url = _serverUrl;
    if (url == null || url.isEmpty) return false;
    try {
      final vault = _primaryVault;
      if (vault != null) {
        await _migrateLegacyVaultIfNeeded(url);
      }
      final snapshot = vault != null
          ? await vault.loadSnapshot(url)
          : await _encryptedCache.loadSnapshot(expectedServerUrl: url);
      if (_disposed ||
          (expectedUnlockEpoch != null
              ? expectedUnlockEpoch != _appLock.unlockEpoch
              : _appLock.isLocked)) {
        return false;
      }
      if (snapshot == null) return false;

      _mode = AppMode.server;
      _dataset = snapshot.toDataset();
      _lastSyncedAt = snapshot.lastSyncedAt;
      _syncCursor = snapshot.syncCursor;
      _serverConnections = List<BankConnectionInfo>.from(snapshot.connections);
      _syncedCardBills = [
        for (var i = 0; i < snapshot.bills.length; i++)
          SyncCardBillItem(
            id:
                'cached-bill-$i-${snapshot.bills[i].accountId}-'
                '${snapshot.bills[i].year}-${snapshot.bills[i].month}',
            accountId: snapshot.bills[i].accountId,
            year: snapshot.bills[i].year,
            month: snapshot.bills[i].month,
            closingDate: snapshot.bills[i].closingDate,
            dueDate: snapshot.bills[i].dueDate,
            totalCents: snapshot.bills[i].totalCents,
            isOpen: snapshot.bills[i].isOpen,
          ),
      ];
      _txIdToUuid
        ..clear()
        ..addAll(snapshot.transactionUuidById);
      _rules
        ..clear()
        ..addAll(snapshot.rules);
      _adjustments
        ..clear()
        ..addAll(snapshot.adjustments);
      _outbox
        ..clear()
        ..addAll(snapshot.pendingOutbox);
      _splitsByTxId
        ..clear()
        ..addAll(snapshot.splitsByTxId);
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
      if (snapshot.alerts.isNotEmpty) {
        _alerts = snapshot.alerts
            .where((a) => !a.isResolved)
            .map(AppAlert.fromSyncItem)
            .toList(growable: false);
      }
      _advanceSequenceCountersFromState();
      if (markOffline) {
        _isOffline = true;
      }
      if (_dataset.transactions.isNotEmpty) {
        final latestDate = _latestTransactionDate(_dataset.transactions);
        _selectedMonth = DateTime(latestDate.year, latestDate.month);
      } else {
        _selectedMonth = DateTime(_dataset.today.year, _dataset.today.month);
      }
      _spendingMonth = _selectedMonth;
      final (from, to) = monthRange(_selectedMonth);
      _historyFilter = TxFilter(from: from, to: to);
      if (_assistantMessages.isEmpty) {
        _seedAssistantWelcome();
      }
      _recompute();
      _safeNotifyListeners();
      return true;
    } on CacheIntegrityException {
      if (await _hasPinWrappedKey() && !_hasUnlockedVaultKeyInMemory()) {
        return false;
      }
      await _wipeServerVault();
      return false;
    }
  }

  DateTime _latestTransactionDate(List<Transaction> transactions) {
    var latest = transactions.first.date;
    for (final tx in transactions) {
      if (tx.date.isAfter(latest)) {
        latest = tx.date;
      }
    }
    return latest;
  }

  void _applySyncDelta(SyncChangesResponse delta) {
    final mergedBanks = <String, Bank>{
      if (!delta.isFullSync)
        for (final b in _dataset.banks) b.id: b,
      for (final b in delta.banks) b.id: b,
    };
    final mergedAccounts = <String, Account>{
      if (!delta.isFullSync)
        for (final a in _dataset.accounts) a.id: a,
      for (final a in delta.accounts) a.id: a,
    };
    final pendingOutboxTxIds = {for (final m in _outbox) m.localTxId};
    final mergedTxs = <int, Transaction>{
      if (!delta.isFullSync)
        for (final t in _dataset.transactions) t.id: t,
      for (final t in delta.transactions) t.id: t,
    };
    if (delta.isFullSync && pendingOutboxTxIds.isNotEmpty) {
      for (final t in _dataset.transactions) {
        if (!pendingOutboxTxIds.contains(t.id)) continue;
        mergedTxs[t.id] = t;
        if (!mergedAccounts.containsKey(t.accountId)) {
          final acct = _dataset.accounts
              .where((a) => a.id == t.accountId)
              .firstOrNull;
          if (acct != null) {
            mergedAccounts[acct.id] = acct;
            if (!mergedBanks.containsKey(acct.bankId)) {
              final bank = _dataset.banks
                  .where((b) => b.id == acct.bankId)
                  .firstOrNull;
              if (bank != null) {
                mergedBanks[bank.id] = bank;
              }
            }
          }
        }
      }
    }
    if (delta.isFullSync) {
      _txIdToUuid.clear();
      _splitsByTxId.clear();
    }
    _txIdToUuid.addAll(delta.transactionUuidById);
    for (final tx in delta.transactions) {
      if (tx.splits.isNotEmpty) {
        _splitsByTxId[tx.id] = List.unmodifiable(tx.splits);
      } else {
        _splitsByTxId.remove(tx.id);
      }
    }
    for (final removedId in delta.removedTransactionIds) {
      if (pendingOutboxTxIds.contains(removedId)) continue;
      mergedTxs.remove(removedId);
      _txIdToUuid.remove(removedId);
      _splitsByTxId.remove(removedId);
    }

    if (delta.isFullSync) {
      _serverConnections = List<BankConnectionInfo>.from(delta.connections);
    } else if (delta.connections.isNotEmpty) {
      final mergedConns = <String, BankConnectionInfo>{
        for (final c in _serverConnections) c.id: c,
        for (final c in delta.connections) c.id: c,
      };
      _serverConnections = mergedConns.values.toList();
    }

    if (delta.isFullSync) {
      _syncedCardBills = List<SyncCardBillItem>.from(delta.cardBills);
    } else if (delta.cardBills.isNotEmpty) {
      final mergedBills = <String, SyncCardBillItem>{
        for (final b in _syncedCardBills) b.id: b,
        for (final b in delta.cardBills) b.id: b,
      };
      _syncedCardBills = mergedBills.values.toList(growable: false);
    }

    if (delta.isFullSync) {
      _rules
        ..clear()
        ..addAll(delta.rules);
    } else if (delta.rules.isNotEmpty) {
      final mergedRules = <String, UserRule>{
        for (final r in _rules) r.id: r,
        for (final r in delta.rules) r.id: r,
      };
      _rules
        ..clear()
        ..addAll(mergedRules.values);
    }
    if (delta.removedRuleIds.isNotEmpty) {
      final removedSet = delta.removedRuleIds.toSet();
      _rules.removeWhere((r) => removedSet.contains(r.id));
    }

    if (delta.isFullSync) {
      _adjustments
        ..clear()
        ..addAll(delta.adjustments);
    } else if (delta.adjustments.isNotEmpty) {
      final mergedAdjs = <String, TxAdjustment>{
        for (final a in _adjustments) a.id: a,
        for (final a in delta.adjustments) a.id: a,
      };
      _adjustments
        ..clear()
        ..addAll(mergedAdjs.values);
    }

    if (delta.isFullSync) {
      _alerts = delta.alerts
          .where((a) => !a.isResolved)
          .map(AppAlert.fromSyncItem)
          .toList(growable: false);
    } else if (delta.alerts.isNotEmpty) {
      final mergedAlerts = <String, AppAlert>{
        for (final a in _alerts) a.id: a,
      };
      for (final item in delta.alerts) {
        if (item.isResolved) {
          mergedAlerts.remove(item.id);
        } else {
          mergedAlerts[item.id] = AppAlert.fromSyncItem(item);
        }
      }
      _alerts = mergedAlerts.values.toList(growable: false);
    }

    _lastSyncedAt = delta.syncedAt;
    if (delta.nextCursor != null) {
      _syncCursor = delta.nextCursor;
    }

    // Guarantee referential integrity so partial deltas never leave orphaned
    // accountId / bankId references that could crash Dataset lookups.
    for (final acct in mergedAccounts.values) {
      if (!mergedBanks.containsKey(acct.bankId)) {
        mergedBanks[acct.bankId] = Bank(
          acct.bankId,
          acct.bankId == AppState.cashBankId ? 'Carteira' : 'Banco',
          colorValue: acct.bankId == AppState.cashBankId
              ? GranaTokens.cashBankColor
              : GranaTokens.bankPalette[0],
          lastSyncedLabel: 'Sincronizado recentemente',
        );
      }
    }
    for (final tx in mergedTxs.values) {
      if (!mergedAccounts.containsKey(tx.accountId)) {
        mergedBanks.putIfAbsent(
          AppState.cashBankId,
          () => const Bank(
            AppState.cashBankId,
            'Carteira',
            colorValue: GranaTokens.cashBankColor,
            lastSyncedLabel: 'Sincronizado recentemente',
          ),
        );
        mergedAccounts[tx.accountId] = Account(
          id: tx.accountId,
          bankId: AppState.cashBankId,
          name: tx.accountId == AppState.cashAccountId ? 'Carteira' : 'Conta',
          kind: tx.accountId == AppState.cashAccountId || tx.isCashEntry
              ? AccountKind.cash
              : AccountKind.checking,
        );
      }
    }

    final today = DateTime(
      delta.syncedAt.year,
      delta.syncedAt.month,
      delta.syncedAt.day,
    );
    _dataset = Dataset(
      banks: mergedBanks.values.toList(growable: false),
      accounts: mergedAccounts.values.toList(growable: false),
      transactions: mergedTxs.values.toList(growable: false),
      today: today,
    );

    if (_dataset.transactions.isNotEmpty) {
      final latestDate = _latestTransactionDate(_dataset.transactions);
      _selectedMonth = DateTime(latestDate.year, latestDate.month);
      _spendingMonth = _selectedMonth;
      final (from, to) = monthRange(_selectedMonth);
      _historyFilter = TxFilter(from: from, to: to);
    }
    _recompute();
  }

  /// Best-effort hydration of server modules outside `/api/v1/sync/changes`
  /// (planning overview, receipts consent, AI provider config/presets,
  /// Paçoca suggestions, and chat history). Individual failures are absorbed
  /// so partial/older servers or offline endpoints never break core sync.
  Future<void> _hydrateServerModulesBestEffort() async {
    try {
      final overview = await _apiClient.fetchPlanningOverview(
        month: _spendingMonth,
      );
      if (overview.hasBudgets) {
        _budgets
          ..clear()
          ..addAll(overview.budgets);
      }
      if (overview.hasGoals) {
        _goals
          ..clear()
          ..addAll(overview.goals);
      }
      if (overview.hasAlertRules) {
        _spendingAlertRules
          ..clear()
          ..addAll(overview.alertRules);
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final consent = await _apiClient.fetchReceiptConsent();
      if (consent.hasDecided || consent.itemAnalysisAccepted) {
        _receiptConsentAccepted = consent.itemAnalysisAccepted;
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final config = await _apiClient.fetchAiProviderConfig();
      _aiProviderConfig = config;
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final presets = await _apiClient.fetchAiProviderPresets();
      if (presets.isNotEmpty) {
        _aiProviderPresets = List.unmodifiable(presets);
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final suggestions = await _apiClient.fetchAssistantSuggestions();
      _assistantSuggestions
        ..clear()
        ..addAll(suggestions);
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final history = await _apiClient.fetchAssistantHistory();
      if (history.isNotEmpty) {
        _assistantMessages
          ..clear()
          ..addAll(history);
      } else if (_assistantMessages.isEmpty) {
        _seedAssistantWelcome();
      }
    } on ApiException {
      if (_assistantMessages.isEmpty) {
        _seedAssistantWelcome();
      }
    }

    var hasValidTransferDetection = false;
    var detectionReportsZero = false;
    try {
      final detection = await _apiClient.detectInternalTransfers();
      hasValidTransferDetection =
          detection.containsKey('newlyLinkedCount') ||
          detection.containsKey('totalActiveLinks') ||
          detection.containsKey('remainingCandidatesCount');
      if (hasValidTransferDetection) {
        final activeLinks =
            (detection['totalActiveLinks'] as num?)?.toInt() ?? 0;
        final remainingCandidates =
            (detection['remainingCandidatesCount'] as num?)?.toInt() ?? 0;
        detectionReportsZero = activeLinks == 0 && remainingCandidates == 0;
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final overview = await _apiClient.fetchInternalTransfers();
      final hasOverviewContent =
          overview.linkedCount > 0 ||
          overview.markedSingleCount > 0 ||
          overview.candidatesCount > 0 ||
          overview.neutralizedOutflowCents > 0 ||
          overview.neutralizedInflowCents > 0 ||
          overview.linkedPairs.isNotEmpty ||
          overview.candidates.isNotEmpty;
      if (hasOverviewContent) {
        _serverTransfersOverview = overview;
      } else if (hasValidTransferDetection && detectionReportsZero) {
        _serverTransfersOverview = null;
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final radar = await _apiClient.fetchSubscriptionsRadar(
        month: _spendingMonth,
      );
      if (radar.month.isNotEmpty) {
        _serverSubscriptionsRadar = radar;
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final reserve = await _apiClient.fetchEmergencyReserve();
      final hasReserveContent =
          reserve.tiers.isNotEmpty ||
          reserve.monthsAnalyzed > 0 ||
          reserve.monthlyEssentialBaselineCents > 0 ||
          reserve.targetCents > 0 ||
          reserve.currentReserveCents > 0 ||
          reserve.savingsAccountsBalanceCents > 0 ||
          reserve.linkedGoalId != null;
      if (hasReserveContent) {
        _serverEmergencyReserve = reserve;
        if (const {3, 6, 12}.contains(reserve.selectedTargetMonths)) {
          _emergencyReserveTargetMonths = reserve.selectedTargetMonths;
        }
        _emergencyReserveLinkedGoalId = reserve.linkedGoalId;
        _emergencyReserveIncludeSavings = reserve.includeSavingsAccounts;
        _emergencyReserveMonthlyContributionCents =
            reserve.monthlyContributionCents;
      }
    } on ApiException {
      // Best-effort hydration.
    }

    try {
      final targetYear = selectedIrpfYear;
      final dossier = await _apiClient.fetchIrpfDossier(year: targetYear);
      final hasDossierContent =
          dossier.confirmedTotalCents > 0 ||
          dossier.suggestedProbableTotalCents > 0 ||
          dossier.suggestedReviewNeededCents > 0 ||
          dossier.excludedCents > 0 ||
          dossier.missingReceiptCount > 0 ||
          dossier.missingCnpjCount > 0 ||
          dossier.confirmedItems.isNotEmpty ||
          dossier.suggestedProbableItems.isNotEmpty ||
          dossier.suggestedReviewNeededItems.isNotEmpty ||
          dossier.excludedItems.isNotEmpty ||
          dossier.providerGroups.isNotEmpty;
      if (dossier.year == targetYear && hasDossierContent) {
        _serverIrpfDossier = dossier;
      } else {
        _serverIrpfDossier = null;
      }
    } on ApiException {
      // Best-effort hydration.
    }
  }

  Future<void> _persistEncryptedCache({String? namespaceOverride}) async {
    final namespace = namespaceOverride ?? _serverUrl;
    if (namespace == null || namespace.isEmpty) return;

    final serverBills = syncedCardBillsAsCardBills;
    final derivedBills = <CachedCardBill>[];
    for (final acct in _dataset.accounts) {
      if (acct.kind == AccountKind.creditCard) {
        for (final bill in cardBills(
          _dataset,
          acct.id,
          syncedCardBills: serverBills,
        )) {
          derivedBills.add(
            CachedCardBill(
              accountId: bill.accountId,
              year: bill.year,
              month: bill.month,
              closingDate: bill.closingDate,
              dueDate: bill.dueDate,
              totalCents: bill.totalCents,
              isOpen: bill.isOpen,
            ),
          );
        }
      }
    }

    final snapshot = CachedSnapshot(
      serverUrl: namespace,
      lastSyncedAt: _lastSyncedAt ?? DateTime.now(),
      syncCursor: _syncCursor,
      banks: _dataset.banks,
      accounts: _dataset.accounts,
      transactions: _dataset.transactions,
      bills: derivedBills,
      connections: _serverConnections,
      rules: _rules,
      adjustments: _adjustments,
      alerts: [for (final a in _alerts) a.toSyncItem()],
      transactionUuidById: Map<int, String>.from(_txIdToUuid),
      pendingOutbox: List<PendingOutboxMutation>.from(_outbox),
      budgets: _budgets,
      goals: _goals,
      spendingAlertRules: _spendingAlertRules,
      receiptConsentAccepted: _receiptConsentAccepted,
      splitsByTxId: _splitsByTxId,
      profileAnswersJson: _profileAnswersToJson(_profileAnswers),
      aiProviderConfig: _aiProviderConfig,
    );
    final vault = _primaryVault;
    if (vault != null) {
      await vault.saveSnapshot(snapshot);
      if (namespace == AppState.localDeviceNamespace) {
        await _encryptedCache.wipeLocalVault();
      } else {
        await _encryptedCache.wipe();
      }
      return;
    }
    await _encryptedCache.saveSnapshot(snapshot);
  }

  bool get _shouldPersistToServer =>
      isServerMode && isAuthenticated && !_isOffline;

  String _requireServerTxId(int txId) {
    final mapped = _txIdToUuid[txId];
    if (mapped == null || mapped.trim().isEmpty) {
      throw const ApiException(
        code: 'unsynced_transaction',
        message:
            'Esta transação ainda não foi sincronizada com o servidor. '
            'Sincronize antes de editar.',
      );
    }
    return mapped;
  }

  String _resolveServerEntityId(
    String id,
    Map<String, String> localToServer,
  ) {
    final resolved = localToServer[id] ?? id;
    if (_isLocalSyntheticId(resolved)) {
      throw const ApiException(
        code: 'unsynced_entity',
        message:
            'Aguarde a sincronização com o servidor concluir antes de alterar '
            'este item.',
      );
    }
    return resolved;
  }

  void _enqueueServerMutation(Future<void> Function() task) {
    _mutationChain = _mutationChain.then((_) async {
      try {
        _lastMutationError = null;
        await task();
      } on ApiException catch (error) {
        _lastMutationError = error.message;
        if (error.isOffline) {
          _isOffline = true;
        }
        _notify();
      }
    });
  }
}
