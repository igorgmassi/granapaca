import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api_models.dart';
import '../api/granapaca_api_client.dart';
import '../demo/demo_data.dart';
import '../finance/cards_transfers_engine.dart';
import '../finance/irpf_nfce_engine.dart';
import '../finance/model.dart';
import '../finance/planning_pacoca_engine.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../security/app_lock.dart';
import '../storage/encrypted_cache.dart';
import '../storage/local_vault_store.dart';
import '../theme/grana_theme.dart';
import 'demo_profiles.dart';
import 'preferences_store.dart';

export 'preferences_store.dart'
    show
        DockActionStyle,
        normalizeTextScaleFactor,
        supportedTextScaleFactors;


part 'app_state_security.dart';
part 'app_state_sync.dart';
part 'app_state_ledger.dart';
part 'app_state_rules_tags.dart';
part 'app_state_planning_irpf.dart';
part 'app_state_cards_transfers.dart';
part 'app_state_assistant.dart';
part 'app_state_preferences.dart';
enum AlertTarget { connections, bankAurora, spending, settings }

enum AppMode { demo, localDevice, server }

class AppAlert {
  const AppAlert({
    required this.id,
    required this.title,
    required this.body,
    required this.dateLabel,
    required this.target,
    this.targetBankId,
    this.isRead = false,
  });

  final String id;
  final String title;
  final String body;
  final String dateLabel;
  final AlertTarget target;
  final String? targetBankId;
  final bool isRead;

  AppAlert copyWith({bool? isRead, String? targetBankId}) => AppAlert(
    id: id,
    title: title,
    body: body,
    dateLabel: dateLabel,
    target: target,
    targetBankId: targetBankId ?? this.targetBankId,
    isRead: isRead ?? this.isRead,
  );

  SyncAlertItem toSyncItem() => SyncAlertItem(
    id: id,
    title: title,
    body: body,
    dateLabel: dateLabel,
    targetKey: (target == AlertTarget.bankAurora &&
            targetBankId != null &&
            targetBankId!.isNotEmpty)
        ? '/banks/$targetBankId'
        : target.name,
    isRead: isRead,
  );

  static AppAlert fromSyncItem(SyncAlertItem item) {
    final rawTarget = item.targetKey.trim();
    final normalizedTarget = rawTarget.toLowerCase();
    String? targetBankId;
    if (normalizedTarget.startsWith('/banks/')) {
      final remainder = rawTarget.substring('/banks/'.length).trim();
      final firstSegment = remainder.split('/').first.trim();
      if (firstSegment.isNotEmpty) {
        targetBankId = firstSegment;
      }
    } else if (normalizedTarget == 'bankaurora') {
      targetBankId = 'aurora';
    }
    final target = switch (normalizedTarget) {
      'spending' || '/spending' || 'gastos' => AlertTarget.spending,
      'settings' || '/settings' || 'backup' => AlertTarget.settings,
      'bankaurora' => AlertTarget.bankAurora,
      _ when normalizedTarget.startsWith('/banks/') => AlertTarget.bankAurora,
      _ => AlertTarget.connections,
    };
    return AppAlert(
      id: item.id,
      title: item.title,
      body: item.body,
      dateLabel: item.dateLabel,
      target: target,
      targetBankId: targetBankId,
      isRead: item.isRead,
    );
  }
}

/// Application state covering demo mode, zero-server encrypted local-device
/// mode, self-hosted server authentication, encrypted offline cache + cursor
/// delta sync, cash offline outbox, app lock, bank connections, transaction
/// classification / splits / bulk edits, planning (budgets, goals, alert
/// rules), receipts consent, and Paçoca chat.
class AppState extends ChangeNotifier {
  AppState({
    Dataset? dataset,
    PreferencesStore? preferencesStore,
    GranaPaCaApiClient? apiClient,
    EncryptedCacheStore? encryptedCache,
    LocalVaultStore? localVaultStore,
    AppLockController? appLock,
    this._simulateNoConnections = false,
    AppMode? initialMode,
    String? initialServerUrl,
    List<BankConnectionInfo>? initialConnections,
    bool initialOffline = false,
    DateTime? initialLastSyncedAt,
  }) : _hasExplicitDataset = dataset != null,
       _preferences = preferencesStore ?? createDefaultPreferencesStore(),
       _apiClient = apiClient ?? GranaPaCaApiClient(),
       _encryptedCache = encryptedCache ?? EncryptedCacheStore(),
       _appLock = appLock ?? AppLockController(),
       _isOffline = initialOffline,
       _lastSyncedAt = initialLastSyncedAt {
    if (localVaultStore != null) {
      _primaryVault = localVaultStore;
    } else if (encryptedCache == null &&
        LocalVaultStore.isNativeSqlCipherSupported) {
      final candidate = LocalVaultStore.defaultForPlatform(
        _encryptedCache,
        keyStorage: _encryptedCache.keyStorage,
      );
      if (candidate.driver.isSqlCipherBacked) {
        _primaryVault = candidate;
        _ownedDefaultVault = candidate;
      }
    }
    _hideValues = _preferences.readHideValues();
    _themeMode = _preferences.readThemeMode();
    _floatingPacocaEnabled = _preferences.readFloatingPacocaEnabled();
    _dockActionStyle = _preferences.readDockActionStyle();
    _dockCompactIcons = _preferences.readDockCompactIcons();
    _ambientGlowEnabled = _preferences.readAmbientGlowEnabled();
    _reduceAnimations = _preferences.readReduceAnimations();
    _highContrast = _preferences.readHighContrast();
    _textScaleFactor = normalizeTextScaleFactor(
      _preferences.readTextScaleFactor(),
    );
    _guideTourCompleted = _preferences.readGuideTourCompleted();
    _homeChecklistDismissed = _preferences.readHomeChecklistDismissed();
    _guideChecklistSteps = Set<String>.from(
      _preferences.readGuideChecklistSteps(),
    );
    _guideChecklistSuppressedSteps = Set<String>.from(
      _preferences.readGuideChecklistSuppressedSteps(),
    );
    _serverUrl = initialServerUrl ?? _preferences.readServerUrl();
    final savedMode = _preferences.readAppMode();
    _mode =
        initialMode ??
        (savedMode == AppMode.localDevice.name
            ? AppMode.localDevice
            : (_serverUrl != null && _serverUrl!.trim().isNotEmpty)
            ? AppMode.server
            : AppMode.demo);
    if (_mode == AppMode.localDevice) {
      _isOffline = false;
    }
    _dataset =
        dataset ??
        (_mode == AppMode.server
            ? Dataset(
                banks: const [],
                accounts: const [],
                transactions: const [],
                today: DateTime.now(),
              )
            : _mode == AppMode.localDevice
            ? _createCleanLocalDataset()
            : demoDataset());
    if (_serverUrl != null) {
      final parsed = Uri.tryParse(_serverUrl!);
      if (parsed != null) {
        _apiClient.setBaseUrl(parsed);
      }
    }
    _appLock.attachPreferencesStore(_preferences);
    _apiClient.onTokensChanged = _handleTokensChanged;
    _appLock.isLocalOnlyMode = () =>
        _mode == AppMode.localDevice ||
        (_mode == AppMode.demo && _hasLocalVault);
    _appLock.isPinRequiredForVault = () async =>
        await _hasPinWrappedKey() && !_hasUnlockedVaultKeyInMemory();
    _appLock.onLockoutSessionCleared = _handleLockoutSessionCleared;
    _appLock.onPinConfigured = _handlePinConfigured;
    _appLock.onPinUnlocked = _handlePinUnlocked;
    _appLock.onPinUnlockAsync = _handlePinUnlockAsync;
    _appLock.onBiometricUnlocked = _handleBiometricUnlocked;
    _appLock.onLockDisabled = _handleLockDisabled;
    _appLock.onLocked = _handleAppLocked;
    _appLock.addListener(notifyListeners);

    if (initialConnections != null) {
      _serverConnections = List<BankConnectionInfo>.from(initialConnections);
    } else if (_mode == AppMode.demo) {
      _serverConnections = _demoConnectionsFromDataset(_dataset);
    } else {
      _serverConnections = [];
    }

    _selectedMonth = DateTime(_dataset.today.year, _dataset.today.month);
    _spendingMonth = _selectedMonth;
    final (from, to) = monthRange(_selectedMonth);
    _historyFilter = TxFilter(from: from, to: to);
    _alerts = _mode == AppMode.demo ? _defaultDemoAlerts() : const [];

    if (_mode == AppMode.demo) {
      _seedDemoPlanningAndAssistant();
    } else {
      _seedAssistantWelcome();
    }
    _recompute();
  }

  static const int historyPageSize = 25;
  static const String cashBankId = 'cash-wallet-bank';
  static const String cashAccountId = 'cash-wallet';

  /// Cryptographic AAD namespace isolating on-device encrypted storage from
  /// any self-hosted server URL.
  static const String localDeviceNamespace = 'local://device';

  /// Clear pt-BR warning when attempting to edit bank transactions while
  /// offline (RF-21).
  static const String offlineEditBlockedMessage =
      'Você está sem conexão. Corrigir transações exige conexão com o seu '
      'servidor.';

  static Dataset _createCleanLocalDataset({
    DateTime? today,
    int walletOpeningBalanceCents = 0,
  }) {
    final now = today ?? DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    return Dataset(
      banks: const [
        Bank(
          cashBankId,
          'Carteira',
          colorValue: GranaTokens.cashBankColor,
          lastSyncedLabel: 'Salvo cifrado neste aparelho',
        ),
      ],
      accounts: [
        Account(
          id: cashAccountId,
          bankId: cashBankId,
          name: 'Carteira',
          kind: AccountKind.cash,
          openingBalanceCents: walletOpeningBalanceCents,
        ),
      ],
      transactions: const [],
      today: day,
    );
  }

  final bool _hasExplicitDataset;
  late Dataset _dataset;
  final PreferencesStore _preferences;
  final GranaPaCaApiClient _apiClient;
  final EncryptedCacheStore _encryptedCache;
  final AppLockController _appLock;
  LocalVaultStore? _primaryVault;
  LocalVaultStore? _ownedDefaultVault;
  Future<bool> Function(String pin)? _vaultPinUnlockHandler;
  Future<void> Function({required bool serverOnly})? _vaultWipeHandler;

  /// Active single source of truth for native SQLCipher persistence, or `null`
  /// when running on Web (`EncryptedCacheStore` over `localStorage`).
  LocalVaultStore? get primaryVault => _primaryVault;

  /// Binds an external [LocalVaultStore] (for example, a SQLCipher vault owned
  /// by `VaultAndSharedController`) as the single persistence backend for this
  /// [AppState], returning the previously attached store so callers can restore
  /// it cleanly on dispose.
  LocalVaultStore? attachPrimaryVault(LocalVaultStore? vault) {
    final previous = _primaryVault;
    _primaryVault = vault;
    return previous;
  }

  /// Restores [restoreTo] if [expected] is still the currently attached vault.
  void detachPrimaryVault(
    LocalVaultStore expected, {
    LocalVaultStore? restoreTo,
  }) {
    if (identical(_primaryVault, expected)) {
      _primaryVault = restoreTo;
    }
  }

  void registerVaultLifecycle({
    required Future<bool> Function(String pin) onPinUnlock,
    required Future<void> Function({required bool serverOnly}) onWipe,
  }) {
    _vaultPinUnlockHandler = onPinUnlock;
    _vaultWipeHandler = onWipe;
  }

  void clearVaultLifecycle({
    required Future<bool> Function(String pin) onPinUnlock,
    required Future<void> Function({required bool serverOnly}) onWipe,
  }) {
    if (identical(_vaultPinUnlockHandler, onPinUnlock)) {
      _vaultPinUnlockHandler = null;
    }
    if (identical(_vaultWipeHandler, onWipe)) {
      _vaultWipeHandler = null;
    }
  }

  late AppMode _mode;
  String? _serverUrl;
  ServerInfo? _serverInfo;
  AuthTokens? _authTokens;
  List<ActiveSession> _activeSessions = const [];
  late List<BankConnectionInfo> _serverConnections;
  bool _isOffline;
  DateTime? _lastSyncedAt;
  String? _syncCursor;
  bool _isSyncing = false;
  bool _isRestoringOfflineCache = false;
  String? _sessionClearedNotice;
  String? _lastMutationError;
  String? _lastPersistenceError;
  bool _hasLocalVault = false;
  bool _serverMemoryClearedOnLock = false;
  bool _localMemoryClearedOnLock = false;
  bool _disposed = false;
  Future<int>? _ongoingOutboxFlush;
  final Map<int, String> _txIdToUuid = {};
  final Map<String, String> _ruleLocalToServerId = {};
  final Map<String, String> _budgetLocalToServerId = {};
  final Map<String, String> _goalLocalToServerId = {};
  final Map<String, String> _alertRuleLocalToServerId = {};
  final Map<String, String> _adjustmentLocalToServerId = {};
  List<SyncCardBillItem> _syncedCardBills = const [];
  Future<void> _mutationChain = Future<void>.value();
  Future<void> _localPersistChain = Future<void>.value();

  late bool _hideValues;
  late ThemeMode _themeMode;
  late bool _floatingPacocaEnabled;
  late DockActionStyle _dockActionStyle;
  late bool _dockCompactIcons;
  late bool _ambientGlowEnabled;
  late bool _reduceAnimations;
  late bool _highContrast;
  late double _textScaleFactor;
  late bool _guideTourCompleted;
  late bool _homeChecklistDismissed;
  late Set<String> _guideChecklistSteps;
  late Set<String> _guideChecklistSuppressedSteps;
  int _selectedTab = 0;
  late DateTime _selectedMonth;
  late TxFilter _historyFilter;
  int _historyVisibleCount = historyPageSize;

  late DateTime _spendingMonth;
  String? _spendingBankId;
  String? _spendingAccountId;

  ProfileAnswers _profileAnswers = const ProfileAnswers();
  final List<UserRule> _rules = [];
  final List<TxAdjustment> _adjustments = [];
  final Map<int, List<TxSplit>> _splitsByTxId = {};
  final List<PendingOutboxMutation> _outbox = [];
  late List<AppAlert> _alerts;
  bool _simulateNoConnections;

  // Planning state
  final List<Budget> _budgets = [];
  final List<Goal> _goals = [];
  final List<SpendingAlertRule> _spendingAlertRules = [];

  // Assistant ("Paçoca") state
  final List<AssistantMessage> _assistantMessages = [];
  AiProviderConfig _aiProviderConfig = const AiProviderConfig();
  List<AiProviderPreset> _aiProviderPresets = const [];
  final List<AssistantSuggestion> _assistantSuggestions = [];
  bool _isAssistantLoading = false;

  // Receipts consent state
  bool _receiptConsentAccepted = false;

  // Waves 1–3 (`ORD-0005`): cards, transfers, subscriptions, reserve, Paçoca & IRPF
  int _cardProjectionMonths = 6;
  CardProjectionReport? _serverCardProjection;
  final Map<String, (int, int)> _linkedTransferPairsById = {};
  final Set<String> _dismissedTransferKeys = {};
  InternalTransfersOverview? _serverTransfersOverview;
  final Map<String, SubscriptionPreference> _subscriptionPreferences = {};
  SubscriptionsRadarReport? _serverSubscriptionsRadar;
  int _emergencyReserveTargetMonths = 6;
  String? _emergencyReserveLinkedGoalId;
  bool _emergencyReserveIncludeSavings = true;
  int? _emergencyReserveMonthlyContributionCents;
  EmergencyReserveReport? _serverEmergencyReserve;
  final Set<String> _dismissedRuleSuggestionKeys = {};
  List<RuleSuggestionItem>? _serverRuleSuggestions;
  int? _selectedIrpfYear;
  final Map<int, IrpfDeductionMark> _irpfMarksByTxId = {};
  final Map<int, String> _nfceCnpjByTxId = {};
  final Set<int> _nfceReceiptTxIds = {};
  IrpfDossierReport? _serverIrpfDossier;
  PurchaseSimulationReport? _lastPurchaseSimulation;
  int _transferLinkSeq = 1;

  int _adjustmentSeq = 1;
  int _ruleSeq = 1;
  int _localTxSeq = 100000;
  int _outboxSeq = 1;
  int _planningSeq = 1;
  int _assistantSeq = 1;
  int _localBankSeq = 1;
  int _localAccountSeq = 1;

  late List<EffectiveTransaction> _effectiveTransactions;
  late Dataset _effectiveDataset;

  @override
  void dispose() {
    _disposed = true;
    _appLock.removeListener(notifyListeners);
    _appLock.dispose();
    final owned = _ownedDefaultVault;
    _ownedDefaultVault = null;
    if (identical(_primaryVault, owned)) {
      _primaryVault = null;
    }
    if (owned != null) {
      unawaited(owned.close());
    }
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _notify() => notifyListeners();

  Dataset get originalDataset => _dataset;
  Dataset get effectiveDataset => _effectiveDataset;
  List<EffectiveTransaction> get effectiveTransactions =>
      _effectiveTransactions;
  GranaPaCaApiClient get apiClient => _apiClient;
  EncryptedCacheStore get encryptedCache => _encryptedCache;
  AppLockController get appLock => _appLock;
  PreferencesStore get preferencesStore => _preferences;

  AppMode get mode => _mode;
  bool get isDemoMode => _mode == AppMode.demo;
  bool get isLocalDeviceMode => _mode == AppMode.localDevice;
  bool get isServerMode => _mode == AppMode.server;
  String? get serverUrl => _serverUrl;
  ServerInfo? get serverInfo => _serverInfo;
  AuthTokens? get authTokens => _authTokens ?? _apiClient.tokens;
  OwnerSummary? get currentOwner => authTokens?.owner;
  bool get isAuthenticated => authTokens != null;
  List<ActiveSession> get activeSessions => List.unmodifiable(_activeSessions);
  List<BankConnectionInfo> get connections =>
      List.unmodifiable(_serverConnections);
  bool get isOffline => _isOffline;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get syncCursor => _syncCursor;
  bool get isSyncing => _isSyncing;
  bool get isRestoringOfflineCache => _isRestoringOfflineCache;
  String? get sessionClearedNotice => _sessionClearedNotice;
  String? get lastMutationError => _lastMutationError;
  String? get lastPersistenceError => _lastPersistenceError;
  List<SyncCardBillItem> get syncedCardBills =>
      List.unmodifiable(_syncedCardBills);
  List<CardBill> get syncedCardBillsAsCardBills => List.unmodifiable([
    for (final b in _syncedCardBills) b.toCardBill(),
  ]);
  List<AiProviderPreset> get aiProviderPresets =>
      List.unmodifiable(_aiProviderPresets);

  void clearLastMutationError() {
    if (_lastMutationError == null) return;
    _lastMutationError = null;
    notifyListeners();
  }

  void clearLastPersistenceError() {
    if (_lastPersistenceError == null) return;
    _lastPersistenceError = null;
    notifyListeners();
  }

  /// Waits for all queued server-mode mutations (adjustments/rules/planning)
  /// to finish.
  Future<void> flushPendingMutations() => _mutationChain;

  /// Resolves the backend UUID for a local integer transaction ID, if known.
  String? transactionUuidFor(int txId) => _txIdToUuid[txId];

  static bool _isRetryableOutboxError(ApiException error) =>
      error.isOffline || error.statusCode == null || error.statusCode! >= 500;

  /// Cold-start initialization: initializes app lock hardware checks and
  /// restores either the encrypted offline server cache or the encrypted
  /// local-device vault when unlocked (RF-04, RF-21, ADR-030).
  Future<void> initialize() async {
    var localVaultReadFailed = false;
    try {
      _hasLocalVault = await _hasAnyLocalVault();
    } catch (_) {
      localVaultReadFailed = true;
      _hasLocalVault = false;
      _lastPersistenceError =
          'Não foi possível acessar o armazenamento local cifrado neste aparelho.';
      _safeNotifyListeners();
    }
    var hasWrappedKey = false;
    try {
      hasWrappedKey = await _hasPinWrappedKey();
    } catch (_) {
      _lastPersistenceError ??=
          'Não foi possível verificar a chave protegida por PIN neste aparelho.';
      _safeNotifyListeners();
    }
    if (hasWrappedKey && (!_appLock.isEnabled || !_appLock.hasPin)) {
      _appLock.forceLockForCorruptedConfig();
    }
    await _appLock.initialize();
    if (_appLock.isLocked) return;
    if (_mode == AppMode.server &&
        !isAuthenticated &&
        !_isOffline &&
        _preferences.readHasActiveServerProfile()) {
      await restoreFromEncryptedCache(markOffline: true);
    } else if (_mode == AppMode.localDevice &&
        !_hasExplicitDataset &&
        !localVaultReadFailed) {
      await restoreLocalDeviceFromCache();
    }
  }

  /// Editing bank transactions is disabled in server mode while offline (RF-21).
  /// Local-device mode and demo mode always allow full editing.
  bool get canEditTransactions => !(isServerMode && _isOffline);

  bool get hideValues => _hideValues;
  ThemeMode get themeMode => _themeMode;
  bool get floatingPacocaEnabled => _floatingPacocaEnabled;
  DockActionStyle get dockActionStyle => _dockActionStyle;
  bool get dockCompactIcons => _dockCompactIcons;
  bool get ambientGlowEnabled => _ambientGlowEnabled;
  bool get reduceAnimations => _reduceAnimations;
  bool get highContrast => _highContrast;
  double get textScaleFactor => _textScaleFactor;
  bool get guideTourCompleted => _guideTourCompleted;
  bool get homeChecklistDismissed => _homeChecklistDismissed;

  static const String checklistStepAccount = 'account';
  static const String checklistStepEntry = 'entry';
  static const String checklistStepBackup = 'backup';

  bool _autoDetectedChecklistStep(String stepId) => switch (stepId) {
    checklistStepAccount =>
      !isDemoMode && _dataset.banks.any((b) => b.id != cashBankId),
    checklistStepEntry => !isDemoMode && _dataset.transactions.isNotEmpty,
    checklistStepBackup => _receiptConsentAccepted,
    _ => false,
  };

  bool _isChecklistStepDone(String stepId) {
    if (_guideChecklistSteps.contains(stepId)) return true;
    if (_guideChecklistSuppressedSteps.contains(stepId)) return false;
    return _autoDetectedChecklistStep(stepId);
  }

  bool get guideChecklistStepAccountDone =>
      _isChecklistStepDone(checklistStepAccount);

  bool get guideChecklistStepEntryDone =>
      _isChecklistStepDone(checklistStepEntry);

  bool get guideChecklistStepBackupDone =>
      _isChecklistStepDone(checklistStepBackup);

  int get guideChecklistCompletedCount =>
      (guideChecklistStepAccountDone ? 1 : 0) +
      (guideChecklistStepEntryDone ? 1 : 0) +
      (guideChecklistStepBackupDone ? 1 : 0);

  int get guideChecklistTotalCount => 3;
  int get selectedTab => _selectedTab;
  DateTime get selectedMonth => _selectedMonth;
  TxFilter get historyFilter => _historyFilter;
  int get historyVisibleCount => _historyVisibleCount;
  DateTime get spendingMonth => _spendingMonth;
  String? get spendingBankId => _spendingBankId;
  String? get spendingAccountId => _spendingAccountId;
  ProfileAnswers get profileAnswers => _profileAnswers;
  List<UserRule> get rules => List.unmodifiable(_rules);
  List<TxAdjustment> get adjustments => List.unmodifiable(_adjustments);
  List<AppAlert> get alerts => List.unmodifiable(_alerts);
  bool get simulateNoConnections => _simulateNoConnections;

  List<PendingOutboxMutation> get pendingOutbox => List.unmodifiable(_outbox);
  int get pendingOutboxCount => _outbox.length;

  List<Budget> get budgets => List.unmodifiable(_budgets);
  List<Goal> get goals => List.unmodifiable(_goals);
  List<SpendingAlertRule> get spendingAlertRules =>
      List.unmodifiable(_spendingAlertRules);

  List<AssistantMessage> get assistantMessages =>
      List.unmodifiable(_assistantMessages);
  AiProviderConfig get aiProviderConfig => _aiProviderConfig;
  List<AssistantSuggestion> get assistantSuggestions =>
      List.unmodifiable(_assistantSuggestions);
  List<AssistantSuggestion> get pendingAssistantSuggestions =>
      _assistantSuggestions.where((s) => !s.resolved).toList(growable: false);
  bool get isAssistantLoading => _isAssistantLoading;

  bool get receiptConsentAccepted => _receiptConsentAccepted;

  int get unreadAlertCount => _alerts.where((a) => !a.isRead).length;

  /// Sorted unique tags present across all effective transactions (RF-23).
  List<String> get allTags {
    final map = <String, String>{};
    for (final tx in _effectiveTransactions) {
      for (final tag in tx.tags) {
        final key = normalizeText(tag);
        map.putIfAbsent(key, () => tag);
      }
    }
    final list = map.values.toList()..sort();
    return List.unmodifiable(list);
  }

  /// Uncategorized expenses grouped by normalized merchant name (RF-31).
  List<ReviewQueueGroup> get reviewQueueGroups => reviewQueue([
    for (final t in _effectiveTransactions) t.toTransaction(),
  ]);

  int get reviewQueueTransactionCount =>
      reviewQueueGroups.fold(0, (sum, g) => sum + g.count);

  /// Available months: fixed showcase months in demo mode, or dynamic months
  /// derived from synced transactions in server mode.
  List<DateTime> get availableMonths {
    if (isDemoMode) {
      return [
        DateTime(2026, 1),
        DateTime(2026, 2),
        DateTime(2026, 3),
        DateTime(2026, 4),
      ];
    }
    final months = <DateTime>{
      DateTime(_dataset.today.year, _dataset.today.month),
      for (final t in _dataset.transactions) DateTime(t.date.year, t.date.month),
    }.toList()..sort();
    return months;
  }


  /// Explicit double-confirmed reset for users who forgot their PIN in
  /// zero-server `AppMode.localDevice` mode: wipes the encrypted vault,
  /// disables PIN lock, and starts a clean local workspace.
  Future<void> resetLocalVaultAfterForgottenPin() async => _resetLocalVaultAfterForgottenPinImpl();

  void clearSessionClearedNotice() => _clearSessionClearedNoticeImpl();

  /// RF-01: validates [rawUrl] via `/api/v1/server-info` and persists it ONLY
  /// after verification succeeds. When changing from a previously configured
  /// server URL, ends the active session and wipes the encrypted local cache.
  Future<ServerInfo> validateAndConnectServer(String rawUrl) async => _validateAndConnectServerImpl(rawUrl);

  /// Switches cleanly into zero-server encrypted on-device mode
  /// (`AppMode.localDevice`), initializing a clean personal workspace with a
  /// `"Carteira"` cash account plus an optional initial bank account, and
  /// immediately persisting the authenticated ciphertext in
  /// [EncryptedCacheStore] under [localDeviceNamespace].
  Future<void> startLocalDeviceMode({
    String? initialBankName,
    String? initialAccountName,
    int openingBalanceCents = 0,
  }) async => _startLocalDeviceModeImpl(initialBankName: initialBankName, initialAccountName: initialAccountName, openingBalanceCents: openingBalanceCents);

  /// Restores the encrypted local-device workspace saved under
  /// [localDeviceNamespace] on startup or restart.
  Future<bool> restoreLocalDeviceFromCache() async => _restoreLocalDeviceFromCacheImpl();

  /// Adds a local bank/account/card directly on the device (2-tap setup for
  /// non-technical users) and persists immediately when in
  /// [AppMode.localDevice].
  List<Account> get editableLocalAccounts => _editableLocalAccountsImpl;

  bool isLocalAccountEditable(String accountId) => _isLocalAccountEditableImpl(accountId);

  bool isManualTransaction(int txId) => _isManualTransactionImpl(txId);

  Future<Account> addLocalBankAccount({
    required String bankName,
    required String accountName,
    required AccountKind kind,
    int openingBalanceCents = 0,
    String? lastFourDigits,
    int? colorValue,
  }) async => _addLocalBankAccountImpl(bankName: bankName, accountName: accountName, kind: kind, openingBalanceCents: openingBalanceCents, lastFourDigits: lastFourDigits, colorValue: colorValue);

  LocalAccountEditSnapshot? localAccountEditSnapshot(String accountId) => _localAccountEditSnapshotImpl(accountId);

  Future<Account?> updateLocalBankAccount({
    required String accountId,
    required String bankName,
    required String accountName,
    required AccountKind kind,
    int openingBalanceCents = 0,
    String? lastFourDigits,
    int? colorValue,
  }) async => _updateLocalBankAccountImpl(accountId: accountId, bankName: bankName, accountName: accountName, kind: kind, openingBalanceCents: openingBalanceCents, lastFourDigits: lastFourDigits, colorValue: colorValue);

  Future<bool> restoreLocalAccountEditSnapshot(
    LocalAccountEditSnapshot snapshot,
  ) async => _restoreLocalAccountEditSnapshotImpl(snapshot);

  Future<DeletedLocalAccountSnapshot?> deleteLocalBankAccount(
    String accountId,
  ) async => _deleteLocalBankAccountImpl(accountId);

  Future<bool> restoreDeletedLocalAccount(
    DeletedLocalAccountSnapshot snapshot,
  ) async => _restoreDeletedLocalAccountImpl(snapshot);

  /// Restores a complete JSON backup produced by [buildBackupJson] directly
  /// into encrypted on-device storage ([AppMode.localDevice]).
  /// Returns the number of restored transactions.
  Future<int> restoreFromBackupJson(String jsonContent) async => _restoreFromBackupJsonImpl(jsonContent);

  /// Waits for any queued local-device encrypted persistence write to complete.
  Future<void> flushLocalPersistence() => _localPersistChain;

  /// Switches back into Demo Mode with deterministic fictitious data (RF-63).
  void enterDemoMode() => _enterDemoModeImpl();

  /// RF-02: creates the single owner account on a newly validated instance.
  Future<SetupOwnerResult> setupOwner({
    required String email,
    required String displayName,
    required String password,
    String? householdName,
  }) async => _setupOwnerImpl(email: email, displayName: displayName, password: password, householdName: householdName);

  /// RF-03: logs in against the configured server.
  Future<LoginResult> login({
    required String email,
    required String password,
    String? totpCode,
    String? recoveryCode,
    String? deviceName,
  }) async => _loginImpl(email: email, password: password, totpCode: totpCode, recoveryCode: recoveryCode, deviceName: deviceName);

  Future<TotpSetupData> beginTotpSetup(String pendingToken) => _beginTotpSetupImpl(pendingToken);

  Future<TotpConfirmResult> confirmTotp(
    String pendingToken,
    String code,
  ) async => _confirmTotpImpl(pendingToken, code);

  /// RF-03: loads active sessions for Settings.
  Future<List<ActiveSession>> loadActiveSessions() async => _loadActiveSessionsImpl();

  /// RF-03: revokes one active device session.
  Future<void> revokeActiveSession(String sessionId) async => _revokeActiveSessionImpl(sessionId);

  /// RF-03: signs out of the current session, clears in-memory financial data,
  /// disables local App Lock so keys are never re-created unwrapped silently,
  /// and wipes the encrypted offline cache.
  Future<void> logout() async => _logoutImpl();

  /// Permanently purges the owner account and all household data on the
  /// self-hosted server (`POST /api/v1/account/purge`), then clears all local
  /// state, App Lock, and encrypted caches.
  Future<void> purgeAccount({
    required String password,
    required String totpCode,
    required String confirmationText,
  }) async => _purgeAccountImpl(password: password, totpCode: totpCode, confirmationText: confirmationText);

  /// RF-12: registers a Pluggy item ID and triggers an immediate sync.
  Future<SyncConnectionsResult> connectPluggyAndSync({
    String? externalItemId,
    String? institutionName,
  }) async => _connectPluggyAndSyncImpl(externalItemId: externalItemId, institutionName: institutionName);

  /// RF-14: refreshes the list of bank connections from the server.
  Future<List<BankConnectionInfo>> refreshConnections() async => _refreshConnectionsImpl();

  /// RF-44: replays pending offline cash-entry mutations to the server using
  /// idempotent `clientMutationId`, replacing synthetic local IDs with the
  /// canonical server transaction so subsequent delta sync never duplicates it.
  Future<int> flushPendingOutbox() => _flushPendingOutboxImpl();

  /// RF-13, RF-21 & RF-44: flushes pending offline cash entries, pulls
  /// incremental changes using the saved cursor, saves the updated encrypted
  /// offline snapshot, or gracefully falls back to the encrypted cache when
  /// the server is unreachable.
  Future<bool> syncFromServer({bool triggerBankSync = false}) async => _syncFromServerImpl(triggerBankSync: triggerBankSync);

  /// RF-21: loads the last synced encrypted snapshot for the configured server.
  Future<bool> restoreFromEncryptedCache({bool markOffline = true}) async => _restoreFromEncryptedCacheImpl(markOffline: markOffline);

  EffectiveTransaction effectiveById(int txId) => _effectiveByIdImpl(txId);

  List<TxAdjustment> adjustmentsFor(int txId) => _adjustmentsForImpl(txId);

  Set<String> get undoneIds => undoneAdjustmentIds(_adjustments);

  /// Counts other transactions matching the same normalized original merchant
  /// that do not already have manual adjustments on the target fields.
  int similarTransactionsCount(
    int txId, {
    bool checkCategory = false,
    bool checkEssentiality = false,
    bool checkKind = false,
  }) => _similarTransactionsCountImpl(txId, checkCategory: checkCategory, checkEssentiality: checkEssentiality, checkKind: checkKind);

  int ruleMatchCount(UserRule rule) => _ruleMatchCountImpl(rule);

  Future<void> setHideValues(bool value) async => _setHideValuesImpl(value);

  Future<void> toggleHideValues() => setHideValues(!_hideValues);

  Future<void> setThemeMode(ThemeMode mode) async => _setThemeModeImpl(mode);

  Future<void> setFloatingPacocaEnabled(bool value) async => _setFloatingPacocaEnabledImpl(value);

  Future<void> setDockActionStyle(DockActionStyle style) async => _setDockActionStyleImpl(style);

  Future<void> setDockCompactIcons(bool value) async => _setDockCompactIconsImpl(value);

  Future<void> setAmbientGlowEnabled(bool value) async => _setAmbientGlowEnabledImpl(value);

  Future<void> setReduceAnimations(bool value) async => _setReduceAnimationsImpl(value);

  Future<void> setHighContrast(bool value) async => _setHighContrastImpl(value);

  Future<void> setTextScaleFactor(double value) async => _setTextScaleFactorImpl(value);

  Future<void> setGuideTourCompleted(bool value) async => _setGuideTourCompletedImpl(value);

  Future<void> setHomeChecklistDismissed(bool value) async => _setHomeChecklistDismissedImpl(value);

  Future<void> markGuideChecklistStep(
    String stepId, {
    bool done = true,
  }) async => _markGuideChecklistStepImpl(stepId, done: done);

  Future<void> resetGuideChecklist() async => _resetGuideChecklistImpl();

  void selectTab(int index) => _selectTabImpl(index);

  void selectMonth(DateTime month) => _selectMonthImpl(month);

  void updateHistoryFilter(TxFilter filter) => _updateHistoryFilterImpl(filter);

  void clearHistoryFilters() => _clearHistoryFiltersImpl();

  void openHistoryWithFilter(TxFilter filter) => _openHistoryWithFilterImpl(filter);

  void loadMoreHistory() => _loadMoreHistoryImpl();

  void setSpendingFilters({
    DateTime? month,
    String? bankId,
    bool clearBank = false,
    String? accountId,
    bool clearAccount = false,
  }) => _setSpendingFiltersImpl(month: month, bankId: bankId, clearBank: clearBank, accountId: accountId, clearAccount: clearAccount);

  /// RF-44: Quick-entry for physical cash spending. Works instantaneously in
  /// demo mode, encrypted local-device mode, AND while offline in server mode
  /// by queueing a persisted [PendingOutboxMutation] with idempotent
  /// `clientMutationId` that flushes on the next sync. Validation errors
  /// (HTTP 4xx) are surfaced and never queued.
  Future<EffectiveTransaction> addCashTransaction({
    required String description,
    required int amountCents,
    required DateTime date,
    SpendingCategory? category,
    Essentiality? essentiality,
    List<String> tags = const [],
    String? clientMutationId,
  }) async => _addCashTransactionImpl(description: description, amountCents: amountCents, date: date, category: category, essentiality: essentiality, tags: tags, clientMutationId: clientMutationId);

  /// Manual entry for ANY payment method (`Dinheiro`, `Pix`, `Débito`,
  /// `Crédito`, `Boleto`, etc.) into any local account in
  /// [AppMode.localDevice] (or demo mode), persisted encrypted on device.
  Future<EffectiveTransaction> addManualTransaction({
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
  }) async => _addManualTransactionImpl(description: description, amountCents: amountCents, date: date, accountId: accountId, paymentMethod: paymentMethod, kind: kind, category: category, essentiality: essentiality, tags: tags, seriesId: seriesId);

  ManualTransactionSnapshot? manualTransactionSnapshot(int txId) => _manualTransactionSnapshotImpl(txId);

  Future<EffectiveTransaction?> editManualTransaction({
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
  }) async => _editManualTransactionImpl(txId: txId, description: description, amountCents: amountCents, date: date, accountId: accountId, paymentMethod: paymentMethod, kind: kind, category: category, essentiality: essentiality, tags: tags, isAtypical: isAtypical);

  Future<ManualTransactionSnapshot?> deleteManualTransaction(int txId) async => _deleteManualTransactionImpl(txId);

  List<EffectiveTransaction> manualSeriesTransactions(
    int txId, {
    bool fromCurrentOnward = false,
  }) => _manualSeriesTransactionsImpl(txId, fromCurrentOnward: fromCurrentOnward);

  Future<List<ManualTransactionSnapshot>> deleteManualTransactionSeriesFrom(
    int txId,
  ) async => _deleteManualTransactionSeriesFromImpl(txId);

  Future<bool> restoreManualTransactionSnapshots(
    List<ManualTransactionSnapshot> snapshots,
  ) async => _restoreManualTransactionSnapshotsImpl(snapshots);

  Future<bool> restoreManualTransactionSnapshot(
    ManualTransactionSnapshot snapshot,
  ) async => _restoreManualTransactionSnapshotImpl(snapshot);

  /// Appends immutable manual adjustments for only the fields that actually
  /// changed, keeping category and essentiality strictly independent (RF-24,
  /// RF-22, RF-23). Refuses mutations cleanly when in offline server mode
  /// (RF-21). When in authenticated online server mode, persists via
  /// `POST /api/v1/transactions/{id}/adjustments` and reconciles server IDs.
  List<TxAdjustment> adjustTransaction({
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
  }) => _adjustTransactionImpl(txId: txId, category: category, changeCategory: changeCategory, essentiality: essentiality, changeEssentiality: changeEssentiality, kind: kind, changeKind: changeKind, description: description, changeDescription: changeDescription, paymentMethod: paymentMethod, changePaymentMethod: changePaymentMethod, tags: tags, changeTags: changeTags, isAtypical: isAtypical, changeAtypical: changeAtypical, reason: reason);

  /// Replaces splits on [txId], strictly enforcing exact-cent sum (RN-24,
  /// ADR-013). Passing an empty list clears splits.
  bool replaceSplits(int txId, List<TxSplit> splits) => _replaceSplitsImpl(txId, splits);

  /// Applies append-only adjustments in batch across multiple selected
  /// transactions (Bulk Edit). Returns the number of modified transactions.
  int applyBulkAdjustments({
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
  }) => _applyBulkAdjustmentsImpl(txIds: txIds, category: category, changeCategory: changeCategory, essentiality: essentiality, changeEssentiality: changeEssentiality, paymentMethod: paymentMethod, changePaymentMethod: changePaymentMethod, isAtypical: isAtypical, changeAtypical: changeAtypical, reason: reason);

  /// Appends an undo record pointing to [adjustmentId] (ADR-012, RF-25).
  /// When in authenticated online server mode, persists via
  /// `POST /api/v1/transactions/{id}/adjustments/{adjustmentId}/undo`.
  void undoAdjustment(String adjustmentId) => _undoAdjustmentImpl(adjustmentId);

  /// Creates a user rule from a transaction correction (RF-26, RF-31).
  /// When in authenticated online server mode, persists via `POST /api/v1/rules`.
  UserRule? createUserRuleFromTransaction({
    required int txId,
    SpendingCategory? category,
    Essentiality? essentiality,
    TxKind? kind,
  }) => _createUserRuleFromTransactionImpl(txId: txId, category: category, essentiality: essentiality, kind: kind);

  void toggleRuleActive(String ruleId, bool active) => _toggleRuleActiveImpl(ruleId, active);

  void deleteRule(String ruleId) => _deleteRuleImpl(ruleId);

  /// Replaces active profile rules from the guide without touching manual
  /// adjustments or user-created rules (RF-08).
  void applyProfileRules(
    ProfileAnswers answers,
    List<UserRule> selectedProfileRules,
  ) => _applyProfileRulesImpl(answers, selectedProfileRules);

  void upsertBudget({
    required SpendingCategory category,
    required int limitCents,
    double alertThreshold = 0.8,
  }) => _upsertBudgetImpl(category: category, limitCents: limitCents, alertThreshold: alertThreshold);

  void deleteBudget(String budgetId) => _deleteBudgetImpl(budgetId);

  Goal? addGoal({
    required String name,
    required int targetCents,
    int currentCents = 0,
    DateTime? targetDate,
  }) => _addGoalImpl(name: name, targetCents: targetCents, currentCents: currentCents, targetDate: targetDate);

  void contributeToGoal(String goalId, int amountCents) => _contributeToGoalImpl(goalId, amountCents);

  void deleteGoal(String goalId) => _deleteGoalImpl(goalId);

  /// Parses a natural-language alert expression, registers the rule, and
  /// immediately raises an in-app alert if the active spending month already
  /// exceeds the threshold.
  SpendingAlertRule? addSpendingAlertRuleFromText(String rawExpression) => _addSpendingAlertRuleFromTextImpl(rawExpression);

  void toggleSpendingAlertRule(String ruleId, bool active) => _toggleSpendingAlertRuleImpl(ruleId, active);

  void deleteSpendingAlertRule(String ruleId) => _deleteSpendingAlertRuleImpl(ruleId);

  Future<AssistantMessage> askAssistant(
    String question, {
    DateTime? month,
  }) async => _askAssistantImpl(question, month: month);

  Future<void> updateAiProviderConfig(
    AiProviderConfig config, {
    String? apiKey,
    bool clearApiKey = false,
    bool? privacyConsentAccepted,
  }) async => _updateAiProviderConfigImpl(config, apiKey: apiKey, clearApiKey: clearApiKey, privacyConsentAccepted: privacyConsentAccepted);

  /// Explicitly confirms a low-confidence Paçoca suggestion and creates a
  /// user classification rule.
  UserRule? confirmAssistantSuggestion(String suggestionId) => _confirmAssistantSuggestionImpl(suggestionId);

  /// Dismisses a low-confidence suggestion without creating any rule.
  void dismissAssistantSuggestion(String suggestionId) => _dismissAssistantSuggestionImpl(suggestionId);

  void acceptReceiptConsent() => _acceptReceiptConsentImpl();

  void revokeReceiptConsent() => _revokeReceiptConsentImpl();

  /// Imports parsed statement transactions locally (local-device mode, demo
  /// mode preview, or offline fallback) into the active dataset, skipping
  /// duplicates by OFX `<FITID>` or composite signature
  /// `(accountId, date, amountCents, normalizedDescription)`.
  int importStatementTransactions(List<Transaction> imported) => _importStatementTransactionsImpl(imported);

  void markAlertRead(String alertId) => _markAlertReadImpl(alertId);

  void markAllAlertsRead() => _markAllAlertsReadImpl();

  void setSimulateNoConnections(bool value) => _setSimulateNoConnectionsImpl(value);

  /// Selected projection horizon for credit cards (`6` or `12` months).
  int get cardProjectionMonths => _cardProjectionMonths;

  void setCardProjectionMonths(int months) => _setCardProjectionMonthsImpl(months);

  /// Computes (or returns cached server) 6–12 month credit card projection
  /// without double counting open bills and `card_payment` settlements.
  CardProjectionReport cardProjectionFor({
    int? months,
    String? accountId,
    DateTime? baseMonth,
  }) => _cardProjectionForImpl(months: months, accountId: accountId, baseMonth: baseMonth);

  Future<CardProjectionReport> refreshCardProjectionFromServer({
    int? months,
    String? accountId,
  }) async => _refreshCardProjectionFromServerImpl(months: months, accountId: accountId);

  /// Overview of linked `own_transfer` pairs and `+/- 3` day cross-account
  /// candidates with zero inflated income/spending.
  InternalTransfersOverview get internalTransfersOverview => _internalTransfersOverviewImpl;

  Future<InternalTransfersOverview> refreshTransfersFromServer() async => _refreshTransfersFromServerImpl();

  /// Links a detected `+/- 3` day cross-account candidate pair in 1 tap and
  /// neutralizes both legs as `TxKind.ownTransfer`.
  String? linkTransferCandidate(TransferCandidatePair candidate) => _linkTransferCandidateImpl(candidate);

  /// Unlinks an internal transfer pair, restoring original expense/income kind
  /// when it had been marked as `own_transfer`.
  void unlinkTransferPair(String linkId) => _unlinkTransferPairImpl(linkId);

  /// Marks or unmarks an individual transaction leg as `TxKind.ownTransfer`.
  void markTransactionAsOwnTransfer(
    int txId, {
    bool isOwnTransfer = true,
    String? reason,
  }) => _markTransactionAsOwnTransferImpl(txId, isOwnTransfer: isOwnTransfer, reason: reason);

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
  importBrBankPresetStatement({
    required BrBankPreset preset,
    required String content,
    String? targetAccountId,
    AccountKind? accountKind,
  }) async => _importBrBankPresetStatementImpl(preset: preset, content: content, targetAccountId: targetAccountId, accountKind: accountKind);

  /// Evolved Subscriptions Radar with silent price-increase alerts and
  /// chronological due calendar.
  SubscriptionsRadarReport get subscriptionsRadar => _subscriptionsRadarImpl;

  Map<String, SubscriptionPreference> get subscriptionPreferences =>
      Map.unmodifiable(_subscriptionPreferences);

  void setSubscriptionPreference({
    required String merchantNormalized,
    required String status,
    int? expectedDay,
    String? notes,
  }) => _setSubscriptionPreferenceImpl(merchantNormalized: merchantNormalized, status: status, expectedDay: expectedDay, notes: notes);

  /// Guided Emergency Reserve (`3 / 6 / 12` months strictly on
  /// `Essentiality.essential` spending).
  EmergencyReserveReport get emergencyReserveReport => _emergencyReserveReportImpl;

  /// Classifies financial goals into short, medium, and long-term buckets with
  /// judgment-free monthly saving suggestions.
  List<GoalHorizonPlan> get goalHorizonPlans =>
      classifyGoalsByHorizon(_goals, _effectiveDataset.today);

  void configureEmergencyReserve({
    int? targetMonths,
    String? linkedGoalId,
    bool? includeSavingsAccounts,
    int? monthlyContributionCents,
    bool createGoalIfMissing = false,
  }) => _configureEmergencyReserveImpl(targetMonths: targetMonths, linkedGoalId: linkedGoalId, includeSavingsAccounts: includeSavingsAccounts, monthlyContributionCents: monthlyContributionCents, createGoalIfMissing: createGoalIfMissing);

  /// Deterministic Monthly Closing ("Resumo da Toca") for [month].
  MonthlyClosingReport monthlyClosingReportFor([DateTime? month]) => _monthlyClosingReportForImpl(month);

  /// Posts the deterministic Monthly Closing ("Resumo da Toca") directly into
  /// Paçoca's conversation feed, citing exact period figures.
  Future<MonthlyClosingReport> sendMonthlyClosingToPacoca({
    DateTime? month,
  }) async => _sendMonthlyClosingToPacocaImpl(month: month);

  PurchaseSimulationReport? get lastPurchaseSimulation =>
      _lastPurchaseSimulation;

  /// Runs the deterministic "Cabe no bolso?" purchase simulator (`1..48`
  /// installments, exact cent sum) and optionally posts the summary to Paçoca.
  Future<PurchaseSimulationReport> simulatePurchaseInPacoca({
    required String description,
    required int totalAmountCents,
    required int installments,
    DateTime? firstChargeMonth,
    SpendingCategory? category,
    Essentiality? essentiality,
    bool postToChat = true,
  }) async => _simulatePurchaseInPacocaImpl(description: description, totalAmountCents: totalAmountCents, installments: installments, firstChargeMonth: firstChargeMonth, category: category, essentiality: essentiality, postToChat: postToChat);

  /// Repeated manual classification corrections (`>= 2` distinct transactions
  /// of the same merchant) eligible for 1-tap rule creation.
  List<RuleSuggestionItem> get repeatedCorrectionRuleSuggestions => _repeatedCorrectionRuleSuggestionsImpl;

  /// Creates an active user rule in 1 tap from a repeated-correction suggestion.
  UserRule? applyRepeatedCorrectionRuleSuggestion(RuleSuggestionItem item) => _applyRepeatedCorrectionRuleSuggestionImpl(item);

  void dismissRepeatedCorrectionRuleSuggestion(String suggestionKey) => _dismissRepeatedCorrectionRuleSuggestionImpl(suggestionKey);

  /// Records receipt presence and optional issuer CNPJ on [txId] after NFC-e
  /// parsing/split application so the annual IRPF dossier reflects it.
  void recordNfceMetadataForTransaction(int txId, {String? issuerCnpj}) => _recordNfceMetadataForTransactionImpl(txId, issuerCnpj: issuerCnpj);

  /// Active calendar year for the Annual IRPF Dossier.
  int get selectedIrpfYear => _selectedIrpfYear ?? _selectedMonth.year;

  List<int> get availableIrpfYears => _availableIrpfYearsImpl;

  void setIrpfYear(int year) => _setIrpfYearImpl(year);

  /// Annual IRPF dossier (`Saúde` & `Educação`) for [selectedIrpfYear].
  IrpfDossierReport get irpfDossierReport => _irpfDossierReportImpl;

  void upsertIrpfDeductionMark({
    required int txId,
    required bool isDeductible,
    required String deductionCategory,
    String beneficiaryKind = 'titular',
    bool hasReceipt = false,
    String? notes,
  }) => _upsertIrpfDeductionMarkImpl(txId: txId, isDeductible: isDeductible, deductionCategory: deductionCategory, beneficiaryKind: beneficiaryKind, hasReceipt: hasReceipt, notes: notes);

  void clearIrpfDeductionMark(int txId) => _clearIrpfDeductionMarkImpl(txId);

  /// Generates the Annual IRPF Dossier export in `json`, `csv`, or `html`
  /// format (online server endpoint with deterministic local fallback).
  Future<String> generateIrpfExport(String format) async => _generateIrpfExportImpl(format);
}

class ManualTransactionSnapshot {
  const ManualTransactionSnapshot({
    required this.transaction,
    required this.index,
    required this.adjustments,
    required this.splits,
    required this.irpfMark,
    required this.nfceCnpj,
    required this.hadNfceReceipt,
    required this.linkedTransferPairs,
  });

  final Transaction transaction;
  final int index;
  final List<TxAdjustment> adjustments;
  final List<TxSplit>? splits;
  final IrpfDeductionMark? irpfMark;
  final String? nfceCnpj;
  final bool hadNfceReceipt;
  final Map<String, (int, int)> linkedTransferPairs;
}

class LocalAccountEditSnapshot {
  const LocalAccountEditSnapshot({
    required this.account,
    required this.accountIndex,
    required this.bank,
    required this.bankIndex,
  });

  final Account account;
  final int accountIndex;
  final Bank? bank;
  final int bankIndex;
}

class DeletedLocalAccountSnapshot {
  const DeletedLocalAccountSnapshot({
    required this.account,
    required this.accountIndex,
    required this.removedBank,
    required this.removedBankIndex,
    required this.deletedTransactions,
  });

  final Account account;
  final int accountIndex;
  final Bank? removedBank;
  final int removedBankIndex;
  final List<ManualTransactionSnapshot> deletedTransactions;
}

/// InheritedNotifier scope exposing [AppState] throughout the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in widget tree');
    return scope!.notifier!;
  }

  static AppState? readMaybe(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()?.notifier;
}
