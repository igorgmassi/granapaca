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
import '../theme/grana_theme.dart';
import 'demo_profiles.dart';
import 'preferences_store.dart';

export 'preferences_store.dart'
    show
        DockActionStyle,
        normalizeTextScaleFactor,
        supportedTextScaleFactors;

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
        await _encryptedCache.hasPinWrappedKey() &&
        !_encryptedCache.hasUnlockedKeyInMemory;
    _appLock.onLockoutSessionCleared = _handleLockoutSessionCleared;
    _appLock.onPinConfigured = _handlePinConfigured;
    _appLock.onPinUnlocked = _handlePinUnlocked;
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
  Future<void> Function(String pin)? _vaultPinUnlockHandler;
  Future<void> Function({required bool serverOnly})? _vaultWipeHandler;

  void registerVaultLifecycle({
    required Future<void> Function(String pin) onPinUnlock,
    required Future<void> Function({required bool serverOnly}) onWipe,
  }) {
    _vaultPinUnlockHandler = onPinUnlock;
    _vaultWipeHandler = onWipe;
  }

  void clearVaultLifecycle({
    required Future<void> Function(String pin) onPinUnlock,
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
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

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
      _hasLocalVault = await _encryptedCache.hasLocalVault();
    } catch (_) {
      localVaultReadFailed = true;
      _hasLocalVault = false;
      _lastPersistenceError =
          'Não foi possível acessar o armazenamento local cifrado neste aparelho.';
      _safeNotifyListeners();
    }
    var hasWrappedKey = false;
    try {
      hasWrappedKey = await _encryptedCache.hasPinWrappedKey();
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

  static List<AppAlert> _defaultDemoAlerts() => const [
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

  static List<BankConnectionInfo> _demoConnectionsFromDataset(Dataset data) {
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

  void _handleTokensChanged(AuthTokens? tokens) {
    _authTokens = tokens;
    notifyListeners();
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
    notifyListeners();
  }

  /// Explicit double-confirmed reset for users who forgot their PIN in
  /// zero-server `AppMode.localDevice` mode: wipes the encrypted vault,
  /// disables PIN lock, and starts a clean local workspace.
  Future<void> resetLocalVaultAfterForgottenPin() async {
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

  void clearSessionClearedNotice() {
    if (_sessionClearedNotice == null) return;
    _sessionClearedNotice = null;
    notifyListeners();
  }

  /// RF-01: validates [rawUrl] via `/api/v1/server-info` and persists it ONLY
  /// after verification succeeds. When changing from a previously configured
  /// server URL, ends the active session and wipes the encrypted local cache.
  Future<ServerInfo> validateAndConnectServer(String rawUrl) async {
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
    notifyListeners();
    return info;
  }

  /// Switches cleanly into zero-server encrypted on-device mode
  /// (`AppMode.localDevice`), initializing a clean personal workspace with a
  /// `"Carteira"` cash account plus an optional initial bank account, and
  /// immediately persisting the authenticated ciphertext in
  /// [EncryptedCacheStore] under [localDeviceNamespace].
  Future<void> startLocalDeviceMode({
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

    _dataset = _createCleanLocalDataset(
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
    notifyListeners();
  }

  /// Restores the encrypted local-device workspace saved under
  /// [localDeviceNamespace] on startup or restart.
  Future<bool> restoreLocalDeviceFromCache() async {
    try {
      final snapshot = await _encryptedCache.loadSnapshot(
        expectedServerUrl: localDeviceNamespace,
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
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Adds a local bank/account/card directly on the device (2-tap setup for
  /// non-technical users) and persists immediately when in
  /// [AppMode.localDevice].
  List<Account> get editableLocalAccounts => [
    for (final acct in _dataset.accounts)
      if (isLocalAccountEditable(acct.id)) acct,
  ];

  bool isLocalAccountEditable(String accountId) {
    if (isServerMode || accountId == cashAccountId) return false;
    final exists = _dataset.accounts.any((a) => a.id == accountId);
    if (!exists) return false;
    return isLocalDeviceMode || accountId.startsWith('local-acct-');
  }

  bool isManualTransaction(int txId) {
    if (isServerMode) return false;
    final tx = _dataset.transactions.where((t) => t.id == txId).firstOrNull;
    if (tx == null) return false;
    return tx.isCashEntry || (isLocalDeviceMode && tx.externalFitId == null);
  }

  Future<Account> addLocalBankAccount({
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return account;
  }

  LocalAccountEditSnapshot? localAccountEditSnapshot(String accountId) {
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

  Future<Account?> updateLocalBankAccount({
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
          oldBank.id != cashBankId) {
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
            oldBank.id != cashBankId) {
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return updated;
  }

  Future<bool> restoreLocalAccountEditSnapshot(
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
        currentBankId != cashBankId &&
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

  Future<DeletedLocalAccountSnapshot?> deleteLocalBankAccount(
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
    if (!bankStillUsed && account.bankId != cashBankId) {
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return DeletedLocalAccountSnapshot(
      account: account,
      accountIndex: acctIdx,
      removedBank: removedBank,
      removedBankIndex: removedBankIndex,
      deletedTransactions: List.unmodifiable(txSnapshots),
    );
  }

  Future<bool> restoreDeletedLocalAccount(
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
    notifyListeners();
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
  Future<int> restoreFromBackupJson(String jsonContent) async {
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
          acct.bankId == cashBankId ? 'Carteira' : 'Banco restaurado',
          colorValue: GranaTokens.bankPalette[0],
          lastSyncedLabel: 'Restaurado do backup',
        );
      }
    }
    for (final tx in payload.transactions) {
      if (!accountsById.containsKey(tx.accountId)) {
        banksById.putIfAbsent(
          cashBankId,
          () => const Bank(
            cashBankId,
            'Carteira',
            colorValue: GranaTokens.cashBankColor,
            lastSyncedLabel: 'Restaurado do backup',
          ),
        );
        accountsById[tx.accountId] = Account(
          id: tx.accountId,
          bankId: cashBankId,
          name: tx.accountId == cashAccountId ? 'Carteira' : 'Conta restaurada',
          kind: tx.accountId == cashAccountId
              ? AccountKind.cash
              : AccountKind.checking,
        );
      }
    }
    if (banksById.isEmpty && accountsById.isEmpty) {
      final clean = _createCleanLocalDataset(today: today);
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
      await _persistEncryptedCache(namespaceOverride: localDeviceNamespace);
      await _preferences.writeHasActiveServerProfile(false);
      await _preferences.writeAppMode(AppMode.localDevice.name);
      _hasLocalVault = true;
      _recordGuideChecklistStepLocal(checklistStepBackup);
      notifyListeners();
      return payload.transactions.length;
    } catch (_) {
      _mode = prevMode;
      _isOffline = prevOffline;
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
      notifyListeners();
      rethrow;
    }
  }

  /// Waits for any queued local-device encrypted persistence write to complete.
  Future<void> flushLocalPersistence() => _localPersistChain;

  Future<void> _persistLocalDeviceIfNeeded() {
    if (!isLocalDeviceMode) return Future<void>.value();
    _lastSyncedAt = DateTime.now();
    _localPersistChain = _localPersistChain.catchError((_) {}).then((_) async {
      try {
        await _persistEncryptedCache(namespaceOverride: localDeviceNamespace);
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

  static bool _isStorageQuotaError(Object error) {
    final text = error.toString();
    return RegExp(
      r'quota|ns_error_dom_quota_reached|no space left|enospc|'
      r'espaço insuficiente|armazenamento cheio|limite de armazenamento',
      caseSensitive: false,
    ).hasMatch(text);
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

  static Map<String, dynamic> _profileAnswersToJson(ProfileAnswers answers) => {
    'occupations': [for (final o in answers.occupations) o.name],
    'homeTraits': [for (final h in answers.homeTraits) h.name],
    'transportModes': [for (final t in answers.transportModes) t.name],
  };

  static ProfileAnswers _profileAnswersFromJson(Map<String, dynamic> json) {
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

  /// Switches back into Demo Mode with deterministic fictitious data (RF-63).
  void enterDemoMode() {
    _mode = AppMode.demo;
    _isOffline = false;
    _serverMemoryClearedOnLock = false;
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
    notifyListeners();
  }

  /// RF-02: creates the single owner account on a newly validated instance.
  Future<SetupOwnerResult> setupOwner({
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
    notifyListeners();
    return result;
  }

  /// RF-03: logs in against the configured server.
  Future<LoginResult> login({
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
      notifyListeners();
    }
    return result;
  }

  Future<TotpSetupData> beginTotpSetup(String pendingToken) =>
      _apiClient.beginTotpSetup(pendingToken);

  Future<TotpConfirmResult> confirmTotp(
    String pendingToken,
    String code,
  ) async {
    final result = await _apiClient.confirmTotp(pendingToken, code);
    _authTokens = result.tokens;
    _mode = AppMode.server;
    _isOffline = false;
    _simulateNoConnections = false;
    await _preferences.writeHasActiveServerProfile(true);
    notifyListeners();
    return result;
  }

  /// RF-03: loads active sessions for Settings.
  Future<List<ActiveSession>> loadActiveSessions() async {
    final sessions = await _apiClient.listSessions();
    _activeSessions = sessions;
    notifyListeners();
    return sessions;
  }

  /// RF-03: revokes one active device session.
  Future<void> revokeActiveSession(String sessionId) async {
    await _apiClient.revokeSession(sessionId);
    _activeSessions = _activeSessions
        .where((s) => s.id != sessionId)
        .toList(growable: false);
    notifyListeners();
  }

  /// RF-03: signs out of the current session, clears in-memory financial data,
  /// disables local App Lock so keys are never re-created unwrapped silently,
  /// and wipes the encrypted offline cache.
  Future<void> logout() async {
    await _apiClient.logout();
    _clearServerSessionData();
    await _appLock.resetAndDisable();
    await _encryptedCache.wipeAll();
    await (_vaultWipeHandler?.call(serverOnly: false) ?? Future<void>.value());
    _hasLocalVault = false;
    await _preferences.writeHasActiveServerProfile(false);
    notifyListeners();
  }

  /// Permanently purges the owner account and all household data on the
  /// self-hosted server (`POST /api/v1/account/purge`), then clears all local
  /// state, App Lock, and encrypted caches.
  Future<void> purgeAccount({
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
    await _encryptedCache.wipeAll();
    await (_vaultWipeHandler?.call(serverOnly: false) ?? Future<void>.value());
    _hasLocalVault = false;
    await _preferences.writeHasActiveServerProfile(false);
    notifyListeners();
  }

  /// RF-12: registers a Pluggy item ID and triggers an immediate sync.
  Future<SyncConnectionsResult> connectPluggyAndSync({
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
  Future<List<BankConnectionInfo>> refreshConnections() async {
    if (!isServerMode) return connections;
    try {
      final items = await _apiClient.fetchConnections();
      _serverConnections = List<BankConnectionInfo>.from(items);
      _isOffline = false;
      notifyListeners();
      return items;
    } on ApiException catch (error) {
      if (error.isOffline) {
        _isOffline = true;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// RF-44: replays pending offline cash-entry mutations to the server using
  /// idempotent `clientMutationId`, replacing synthetic local IDs with the
  /// canonical server transaction so subsequent delta sync never duplicates it.
  Future<int> flushPendingOutbox() {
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
              : cashAccountId;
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
          if (_isRetryableOutboxError(error)) {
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
      notifyListeners();
    }
    return flushed;
  }

  /// RF-13, RF-21 & RF-44: flushes pending offline cash entries, pulls
  /// incremental changes using the saved cursor, saves the updated encrypted
  /// offline snapshot, or gracefully falls back to the encrypted cache when
  /// the server is unreachable.
  Future<bool> syncFromServer({bool triggerBankSync = false}) async {
    if (!isServerMode) return false;
    if (_isSyncing) return false;
    _isSyncing = true;
    notifyListeners();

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
      notifyListeners();
    }
  }

  /// RF-21: loads the last synced encrypted snapshot for the configured server.
  Future<bool> restoreFromEncryptedCache({bool markOffline = true}) async {
    final url = _serverUrl;
    if (url == null || url.isEmpty) return false;
    try {
      final snapshot = await _encryptedCache.loadSnapshot(
        expectedServerUrl: url,
      );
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
      if (await _encryptedCache.hasPinWrappedKey() &&
          !_encryptedCache.hasUnlockedKeyInMemory) {
        return false;
      }
      await _encryptedCache.wipe();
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
          acct.bankId == cashBankId ? 'Carteira' : 'Banco',
          colorValue: acct.bankId == cashBankId
              ? GranaTokens.cashBankColor
              : GranaTokens.bankPalette[0],
          lastSyncedLabel: 'Sincronizado recentemente',
        );
      }
    }
    for (final tx in mergedTxs.values) {
      if (!mergedAccounts.containsKey(tx.accountId)) {
        mergedBanks.putIfAbsent(
          cashBankId,
          () => const Bank(
            cashBankId,
            'Carteira',
            colorValue: GranaTokens.cashBankColor,
            lastSyncedLabel: 'Sincronizado recentemente',
          ),
        );
        mergedAccounts[tx.accountId] = Account(
          id: tx.accountId,
          bankId: cashBankId,
          name: tx.accountId == cashAccountId ? 'Carteira' : 'Conta',
          kind: tx.accountId == cashAccountId || tx.isCashEntry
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
    await _encryptedCache.saveSnapshot(snapshot);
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

  EffectiveTransaction effectiveById(int txId) =>
      _effectiveTransactions.firstWhere((t) => t.id == txId);

  List<TxAdjustment> adjustmentsFor(int txId) => _adjustments
      .where((a) => a.txId == txId)
      .toList(growable: false)
      .reversed
      .toList(growable: false);

  Set<String> get undoneIds => undoneAdjustmentIds(_adjustments);

  /// Counts other transactions matching the same normalized original merchant
  /// that do not already have manual adjustments on the target fields.
  int similarTransactionsCount(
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

  int ruleMatchCount(UserRule rule) {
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

  Future<void> setHideValues(bool value) async {
    if (_hideValues == value) return;
    _hideValues = value;
    notifyListeners();
    await _preferences.writeHideValues(value);
  }

  Future<void> toggleHideValues() => setHideValues(!_hideValues);

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _preferences.writeThemeMode(mode);
  }

  Future<void> setFloatingPacocaEnabled(bool value) async {
    if (_floatingPacocaEnabled == value) return;
    _floatingPacocaEnabled = value;
    notifyListeners();
    await _preferences.writeFloatingPacocaEnabled(value);
  }

  Future<void> setDockActionStyle(DockActionStyle style) async {
    if (_dockActionStyle == style) return;
    _dockActionStyle = style;
    notifyListeners();
    await _preferences.writeDockActionStyle(style);
  }

  Future<void> setDockCompactIcons(bool value) async {
    if (_dockCompactIcons == value) return;
    _dockCompactIcons = value;
    notifyListeners();
    await _preferences.writeDockCompactIcons(value);
  }

  Future<void> setAmbientGlowEnabled(bool value) async {
    if (_ambientGlowEnabled == value) return;
    _ambientGlowEnabled = value;
    notifyListeners();
    await _preferences.writeAmbientGlowEnabled(value);
  }

  Future<void> setReduceAnimations(bool value) async {
    if (_reduceAnimations == value) return;
    _reduceAnimations = value;
    notifyListeners();
    await _preferences.writeReduceAnimations(value);
  }

  Future<void> setHighContrast(bool value) async {
    if (_highContrast == value) return;
    _highContrast = value;
    notifyListeners();
    await _preferences.writeHighContrast(value);
  }

  Future<void> setTextScaleFactor(double value) async {
    final normalized = normalizeTextScaleFactor(value);
    if (_textScaleFactor == normalized) return;
    _textScaleFactor = normalized;
    notifyListeners();
    await _preferences.writeTextScaleFactor(normalized);
  }

  Future<void> setGuideTourCompleted(bool value) async {
    if (_guideTourCompleted == value) return;
    _guideTourCompleted = value;
    notifyListeners();
    await _preferences.writeGuideTourCompleted(value);
  }

  Future<void> setHomeChecklistDismissed(bool value) async {
    if (_homeChecklistDismissed == value) return;
    _homeChecklistDismissed = value;
    notifyListeners();
    await _preferences.writeHomeChecklistDismissed(value);
  }

  bool _recordGuideChecklistStepLocal(String stepId) {
    final suppressedChanged = _guideChecklistSuppressedSteps.remove(stepId);
    final stepsChanged = _guideChecklistSteps.add(stepId);
    if (!suppressedChanged && !stepsChanged) return false;
    if (stepsChanged) {
      unawaited(
        _preferences.writeGuideChecklistSteps(
          _guideChecklistSteps.toList(growable: false),
        ),
      );
    }
    if (suppressedChanged) {
      unawaited(
        _preferences.writeGuideChecklistSuppressedSteps(
          _guideChecklistSuppressedSteps.toList(growable: false),
        ),
      );
    }
    return true;
  }

  Future<void> markGuideChecklistStep(
    String stepId, {
    bool done = true,
  }) async {
    final wasDone = _isChecklistStepDone(stepId);
    var stepsChanged = false;
    var suppressedChanged = false;
    if (done) {
      suppressedChanged = _guideChecklistSuppressedSteps.remove(stepId);
      stepsChanged = _guideChecklistSteps.add(stepId);
    } else {
      stepsChanged = _guideChecklistSteps.remove(stepId);
      if (_autoDetectedChecklistStep(stepId)) {
        suppressedChanged = _guideChecklistSuppressedSteps.add(stepId);
      }
    }
    if (wasDone == done && !stepsChanged && !suppressedChanged) return;
    notifyListeners();
    if (stepsChanged) {
      await _preferences.writeGuideChecklistSteps(
        _guideChecklistSteps.toList(growable: false),
      );
    }
    if (suppressedChanged) {
      await _preferences.writeGuideChecklistSuppressedSteps(
        _guideChecklistSuppressedSteps.toList(growable: false),
      );
    }
  }

  Future<void> resetGuideChecklist() async {
    final nextSuppressed = <String>{
      for (final stepId in const [
        checklistStepAccount,
        checklistStepEntry,
        checklistStepBackup,
      ])
        if (_autoDetectedChecklistStep(stepId)) stepId,
    };
    final stepsChanged = _guideChecklistSteps.isNotEmpty;
    final suppressedChanged =
        nextSuppressed.length != _guideChecklistSuppressedSteps.length ||
        !nextSuppressed.containsAll(_guideChecklistSuppressedSteps);
    final dismissedChanged = _homeChecklistDismissed;
    if (!stepsChanged &&
        !suppressedChanged &&
        !dismissedChanged &&
        guideChecklistCompletedCount == 0) {
      return;
    }
    _guideChecklistSteps.clear();
    _guideChecklistSuppressedSteps
      ..clear()
      ..addAll(nextSuppressed);
    _homeChecklistDismissed = false;
    notifyListeners();
    await _preferences.writeGuideChecklistSteps(const []);
    await _preferences.writeGuideChecklistSuppressedSteps(
      _guideChecklistSuppressedSteps.toList(growable: false),
    );
    await _preferences.writeHomeChecklistDismissed(false);
  }

  void selectTab(int index) {
    if (_selectedTab == index) return;
    _selectedTab = index;
    notifyListeners();
  }

  void selectMonth(DateTime month) {
    final normalized = DateTime(month.year, month.month);
    if (_selectedMonth == normalized) return;
    _selectedMonth = normalized;
    notifyListeners();
  }

  void updateHistoryFilter(TxFilter filter) {
    _historyFilter = filter;
    _historyVisibleCount = historyPageSize;
    notifyListeners();
  }

  void clearHistoryFilters() {
    _historyFilter = const TxFilter();
    _historyVisibleCount = historyPageSize;
    notifyListeners();
  }

  void openHistoryWithFilter(TxFilter filter) {
    _historyFilter = filter;
    _historyVisibleCount = historyPageSize;
    _selectedTab = 1;
    notifyListeners();
  }

  void loadMoreHistory() {
    _historyVisibleCount += historyPageSize;
    notifyListeners();
  }

  void setSpendingFilters({
    DateTime? month,
    String? bankId,
    bool clearBank = false,
    String? accountId,
    bool clearAccount = false,
  }) {
    if (month != null) {
      _spendingMonth = DateTime(month.year, month.month);
    }
    if (clearBank) {
      _spendingBankId = null;
    } else if (bankId != null) {
      _spendingBankId = bankId;
    }
    if (clearAccount) {
      _spendingAccountId = null;
    } else if (accountId != null) {
      _spendingAccountId = accountId;
    }
    // Keep account selection consistent with bank selection.
    if (_spendingAccountId != null && _spendingBankId != null) {
      final acct = _dataset.account(_spendingAccountId!);
      if (acct.bankId != _spendingBankId) {
        _spendingAccountId = null;
      }
    }
    notifyListeners();
  }

  bool get _shouldPersistToServer =>
      isServerMode && isAuthenticated && !_isOffline;

  static bool _isLocalSyntheticId(String id) {
    final trimmed = id.trim();
    return trimmed.isEmpty ||
        RegExp(r'^(user-rule|budget|goal|alert-rule|adj)-\d+$').hasMatch(trimmed) ||
        trimmed.startsWith('profile-') ||
        trimmed.startsWith('custom-');
  }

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

  static String? _occupationApiId(ProfileOccupation occ) => switch (occ) {
    ProfileOccupation.remoteWork || ProfileOccupation.developer => 'desenvolvedor',
    ProfileOccupation.workVehicle || ProfileOccupation.rideshareDriver => 'motorista-de-app',
    ProfileOccupation.designer => 'designer',
    ProfileOccupation.studiesAndCourses || ProfileOccupation.student => 'estudante',
    ProfileOccupation.teacher => 'professor',
    ProfileOccupation.mealsAtWork || ProfileOccupation.noWorkExpenses => null,
  };

  static String? _homeTraitApiId(HomeTrait trait) => switch (trait) {
    HomeTrait.quickSoloMeals || HomeTrait.livesAlone => 'casa-sozinho',
    HomeTrait.familyGroceries || HomeTrait.withFamily => 'casa-familia',
    HomeTrait.continuousHealth || HomeTrait.hasChildren => 'casa-filhos',
    HomeTrait.petsCare || HomeTrait.hasPets => 'casa-pets',
    HomeTrait.gymAndWellness => null,
  };

  static String? _transportModeApiId(TransportMode mode) => switch (mode) {
    TransportMode.ownVehicle || TransportMode.carOrMotorcycle => 'transporte-carro-moto',
    TransportMode.publicTransit => 'transporte-publico',
    TransportMode.rideshareApps || TransportMode.rideshare => 'transporte-aplicativo',
    TransportMode.bikeOrWalk => 'transporte-bicicleta-ape',
    TransportMode.noTransportSpend => null,
  };

  static const Map<String, List<String>> _localProfileRuleToServerTemplates = {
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
        notifyListeners();
      }
    });
  }

  /// Ensures the local physical-cash wallet bank & account exist lazily.
  void _ensureCashAccountExists() {
    final hasCashBank = _dataset.banks.any((b) => b.id == cashBankId);
    final hasCashAcct = _dataset.accounts.any((a) => a.id == cashAccountId);
    if (hasCashBank && hasCashAcct) return;

    final nextBanks = [
      ..._dataset.banks,
      if (!hasCashBank)
        const Bank(
          cashBankId,
          'Dinheiro físico',
          colorValue: GranaTokens.cashBankColor,
          lastSyncedLabel: 'Lançamentos manuais locais',
        ),
    ];
    final nextAccounts = [
      ..._dataset.accounts,
      if (!hasCashAcct)
        const Account(
          id: cashAccountId,
          bankId: cashBankId,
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
  Future<EffectiveTransaction> addCashTransaction({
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
        var resolvedAccountId = cashAccountId;
        if (serverTx.accountId.isNotEmpty) {
          resolvedAccountId = serverTx.accountId;
          if (!_dataset.accounts.any((a) => a.id == resolvedAccountId)) {
            final hasOtherSyntheticCashTxs = _dataset.transactions.any(
              (t) => t.accountId == cashAccountId,
            );
            final nextAccounts = <Account>[
              for (final a in _dataset.accounts)
                if (a.id != cashAccountId || hasOtherSyntheticCashTxs) a,
              Account(
                id: resolvedAccountId,
                bankId: cashBankId,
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
        if (_isRetryableOutboxError(error)) {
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
          accountId: cashAccountId,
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return effectiveById(tx.id);
  }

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
  }) async {
    var resolvedAccountId = accountId;
    if (!_dataset.accounts.any((a) => a.id == resolvedAccountId)) {
      _ensureCashAccountExists();
      resolvedAccountId = cashAccountId;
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
          resolvedAccountId == cashAccountId,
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return effectiveById(localId);
  }

  ManualTransactionSnapshot? manualTransactionSnapshot(int txId) {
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
              resolvedAccountId == cashAccountId),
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return effectiveById(txId);
  }

  Future<ManualTransactionSnapshot?> deleteManualTransaction(int txId) async {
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return snapshot;
  }

  List<EffectiveTransaction> manualSeriesTransactions(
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

  Future<List<ManualTransactionSnapshot>> deleteManualTransactionSeriesFrom(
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return snapshots;
  }

  Future<bool> restoreManualTransactionSnapshots(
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

  Future<bool> restoreManualTransactionSnapshot(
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
    notifyListeners();
    await _persistLocalDeviceIfNeeded();
    return true;
  }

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
      notifyListeners();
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
            notifyListeners();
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
  bool replaceSplits(int txId, List<TxSplit> splits) {
    if (!canEditTransactions) return false;
    final current = effectiveById(txId);
    final previousSplits = _splitsByTxId[txId];
    if (splits.isEmpty) {
      _splitsByTxId.remove(txId);
      _recompute();
      _persistLocalDeviceIfNeeded();
      notifyListeners();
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
    notifyListeners();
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
      notifyListeners();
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
            notifyListeners();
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
  void undoAdjustment(String adjustmentId) {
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
    notifyListeners();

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
          notifyListeners();
        } on ApiException {
          _adjustments.removeWhere((a) => a.id == optimistic.id);
          _recompute();
          rethrow;
        }
      });
    }
  }

  /// Creates a user rule from a transaction correction (RF-26, RF-31).
  /// When in authenticated online server mode, persists via `POST /api/v1/rules`.
  UserRule? createUserRuleFromTransaction({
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
    notifyListeners();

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
          notifyListeners();
        } on ApiException {
          _rules.removeWhere((r) => r.id == rule.id);
          _recompute();
          rethrow;
        }
      });
    }
    return rule;
  }

  void toggleRuleActive(String ruleId, bool active) {
    if (!canEditTransactions) return;
    final index = _rules.indexWhere((r) => r.id == ruleId);
    if (index == -1) return;
    final previous = _rules[index];
    _rules[index] = previous.copyWith(isActive: active);
    _recompute();
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
          notifyListeners();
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

  void deleteRule(String ruleId) {
    if (!canEditTransactions) return;
    final index = _rules.indexWhere((r) => r.id == ruleId);
    if (index == -1) return;
    final removed = _rules.removeAt(index);
    _recompute();
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
  void applyProfileRules(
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
    notifyListeners();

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
          notifyListeners();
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

  // ---- Planning: Budgets, Goals & Custom Spending Alerts ----

  void upsertBudget({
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
    notifyListeners();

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
          notifyListeners();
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

  void deleteBudget(String budgetId) {
    if (!canEditTransactions) return;
    final index = _budgets.indexWhere((b) => b.id == budgetId);
    if (index == -1) return;
    final removed = _budgets.removeAt(index);
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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

  Goal? addGoal({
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
    notifyListeners();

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
          notifyListeners();
        } on ApiException {
          _goals.removeWhere((g) => g.id == goal.id);
          rethrow;
        }
      });
    }
    return goal;
  }

  void contributeToGoal(String goalId, int amountCents) {
    if (!canEditTransactions || amountCents <= 0) return;
    final idx = _goals.indexWhere((g) => g.id == goalId);
    if (idx == -1) return;
    final previous = _goals[idx];
    _goals[idx] = previous.copyWith(
      currentCents: previous.currentCents + amountCents,
    );
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
          notifyListeners();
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

  void deleteGoal(String goalId) {
    if (!canEditTransactions) return;
    final index = _goals.indexWhere((g) => g.id == goalId);
    if (index == -1) return;
    final removed = _goals.removeAt(index);
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
  SpendingAlertRule? addSpendingAlertRuleFromText(String rawExpression) {
    if (!canEditTransactions) return null;
    final parsed = parseSpendingAlertRule(
      rawExpression,
      id: 'alert-rule-${_planningSeq++}',
    );
    if (parsed == null) return null;
    _spendingAlertRules.add(parsed);
    _evaluateSpendingAlertsForMonth(_spendingMonth);
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
          notifyListeners();
        } on ApiException {
          _spendingAlertRules.removeWhere((r) => r.id == parsed.id);
          rethrow;
        }
      });
    }
    return parsed;
  }

  void toggleSpendingAlertRule(String ruleId, bool active) {
    if (!canEditTransactions) return;
    final idx = _spendingAlertRules.indexWhere((r) => r.id == ruleId);
    if (idx == -1) return;
    final previous = _spendingAlertRules[idx];
    _spendingAlertRules[idx] = previous.copyWith(isActive: active);
    if (active) {
      _evaluateSpendingAlertsForMonth(_spendingMonth);
    }
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
          notifyListeners();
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

  void deleteSpendingAlertRule(String ruleId) {
    if (!canEditTransactions) return;
    final index = _spendingAlertRules.indexWhere((r) => r.id == ruleId);
    if (index == -1) return;
    final removed = _spendingAlertRules.removeAt(index);
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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

  // ---- Paçoca Assistant ----

  Future<AssistantMessage> askAssistant(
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
    notifyListeners();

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
      notifyListeners();
    }
  }

  Future<void> updateAiProviderConfig(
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
    notifyListeners();
    if (isServerMode) {
      await _persistEncryptedCache();
    }
    await _persistLocalDeviceIfNeeded();
  }

  /// Explicitly confirms a low-confidence Paçoca suggestion and creates a
  /// user classification rule.
  UserRule? confirmAssistantSuggestion(String suggestionId) {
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
    notifyListeners();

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
          notifyListeners();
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
  void dismissAssistantSuggestion(String suggestionId) {
    if (!canEditTransactions) return;
    final idx = _assistantSuggestions.indexWhere((s) => s.id == suggestionId);
    if (idx == -1) return;
    final previous = _assistantSuggestions[idx];
    if (previous.resolved) return;
    _assistantSuggestions[idx] = previous.copyWith(
      resolved: true,
      accepted: false,
    );
    notifyListeners();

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

  // ---- Receipts Consent & Statement Import ----

  void acceptReceiptConsent() {
    if (!canEditTransactions || _receiptConsentAccepted) return;
    _receiptConsentAccepted = true;
    _recordGuideChecklistStepLocal(checklistStepBackup);
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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

  void revokeReceiptConsent() {
    if (!canEditTransactions || !_receiptConsentAccepted) return;
    _receiptConsentAccepted = false;
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
  int importStatementTransactions(List<Transaction> imported) {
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
        knownAccountIds.add(cashAccountId);
        targetAccountId = cashAccountId;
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
    _recordGuideChecklistStepLocal(checklistStepBackup);
    _persistLocalDeviceIfNeeded();
    notifyListeners();
    return assigned.length;
  }

  void markAlertRead(String alertId) {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index == -1 || _alerts[index].isRead) return;
    final previous = _alerts[index];
    _alerts = [
      for (var i = 0; i < _alerts.length; i++)
        i == index ? _alerts[i].copyWith(isRead: true) : _alerts[i],
    ];
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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

  void markAllAlertsRead() {
    final unread = _alerts.where((a) => !a.isRead).toList();
    if (unread.isEmpty) return;
    final previous = List<AppAlert>.from(_alerts);
    _alerts = [
      for (final alert in _alerts)
        alert.isRead ? alert : alert.copyWith(isRead: true),
    ];
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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

  void setSimulateNoConnections(bool value) {
    if (_simulateNoConnections == value) return;
    _simulateNoConnections = value;
    notifyListeners();
  }

  // ---- ORD-0005 / Waves 1–3 Core Finance, Planning, Paçoca & IRPF ----

  void _invalidateWaves1To3ServerSnapshots() {
    _serverCardProjection = null;
    _serverTransfersOverview = null;
    _serverSubscriptionsRadar = null;
    _serverEmergencyReserve = null;
    _serverRuleSuggestions = null;
    _serverIrpfDossier = null;
  }

  void _clearWaves1To3TransientState() {
    _invalidateWaves1To3ServerSnapshots();
    _linkedTransferPairsById.clear();
    _dismissedTransferKeys.clear();
    _subscriptionPreferences.clear();
    _emergencyReserveTargetMonths = 6;
    _emergencyReserveLinkedGoalId = null;
    _emergencyReserveIncludeSavings = true;
    _emergencyReserveMonthlyContributionCents = null;
    _dismissedRuleSuggestionKeys.clear();
    _selectedIrpfYear = null;
    _irpfMarksByTxId.clear();
    _nfceCnpjByTxId.clear();
    _nfceReceiptTxIds.clear();
    _lastPurchaseSimulation = null;
  }

  /// Selected projection horizon for credit cards (`6` or `12` months).
  int get cardProjectionMonths => _cardProjectionMonths;

  void setCardProjectionMonths(int months) {
    final normalized = months >= 12 ? 12 : 6;
    if (_cardProjectionMonths == normalized) return;
    _cardProjectionMonths = normalized;
    _serverCardProjection = null;
    notifyListeners();
  }

  /// Computes (or returns cached server) 6–12 month credit card projection
  /// without double counting open bills and `card_payment` settlements.
  CardProjectionReport cardProjectionFor({
    int? months,
    String? accountId,
    DateTime? baseMonth,
  }) {
    final targetMonths = (months ?? _cardProjectionMonths).clamp(1, 12);
    if (accountId == null &&
        baseMonth == null &&
        targetMonths == _cardProjectionMonths &&
        _serverCardProjection != null) {
      return _serverCardProjection!;
    }
    return projectCreditCards(
      dataset: _dataset,
      effectiveTransactions: _effectiveTransactions,
      baseMonth: baseMonth ?? _selectedMonth,
      months: targetMonths,
      accountId: accountId,
      syncedCardBills: syncedCardBillsAsCardBills,
    );
  }

  Future<CardProjectionReport> refreshCardProjectionFromServer({
    int? months,
    String? accountId,
  }) async {
    final targetMonths = (months ?? _cardProjectionMonths).clamp(1, 12);
    if (!_shouldPersistToServer) {
      return cardProjectionFor(months: targetMonths, accountId: accountId);
    }
    final report = await _apiClient.fetchCardProjection(
      months: targetMonths,
      month: _selectedMonth,
      accountId: accountId,
    );
    if (accountId == null && targetMonths == _cardProjectionMonths) {
      _serverCardProjection = report;
      notifyListeners();
    }
    return report;
  }

  /// Overview of linked `own_transfer` pairs and `+/- 3` day cross-account
  /// candidates with zero inflated income/spending.
  InternalTransfersOverview get internalTransfersOverview {
    if (_serverTransfersOverview != null) return _serverTransfersOverview!;
    return analyzeInternalTransfers(
      dataset: _dataset,
      effectiveTransactions: _effectiveTransactions,
      manualTransferLinks: _linkedTransferPairsById,
      dismissedTransferKeys: _dismissedTransferKeys,
    );
  }

  Future<InternalTransfersOverview> refreshTransfersFromServer() async {
    if (!_shouldPersistToServer) return internalTransfersOverview;
    final overview = await _apiClient.fetchInternalTransfers();
    _serverTransfersOverview = overview;
    notifyListeners();
    return overview;
  }

  /// Links a detected `+/- 3` day cross-account candidate pair in 1 tap and
  /// neutralizes both legs as `TxKind.ownTransfer`.
  String? linkTransferCandidate(TransferCandidatePair candidate) {
    if (!canEditTransactions) return null;
    final outId = int.tryParse(candidate.outflow.transactionId);
    final inflowLeg = candidate.inflow;
    final inId = inflowLeg == null
        ? null
        : int.tryParse(inflowLeg.transactionId);
    if (outId == null) return null;
    if (inId == null) {
      markTransactionAsOwnTransfer(outId, isOwnTransfer: true);
      return 'single-$outId';
    }

    final linkId = 'link-local-${_transferLinkSeq++}';
    _linkedTransferPairsById[linkId] = (outId, inId);
    _dismissedTransferKeys.remove('$outId:$inId');

    adjustTransaction(
      txId: outId,
      kind: TxKind.ownTransfer,
      changeKind: true,
      reason: 'Transferência entre contas próprias vinculada',
    );
    adjustTransaction(
      txId: inId,
      kind: TxKind.ownTransfer,
      changeKind: true,
      reason: 'Transferência entre contas próprias vinculada',
    );
    _serverTransfersOverview = null;
    notifyListeners();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        final outUuid = _txIdToUuid[outId];
        final inUuid = _txIdToUuid[inId];
        if (outUuid != null && inUuid != null) {
          await _apiClient.linkInternalTransfer(
            outflowTransactionId: outUuid,
            inflowTransactionId: inUuid,
          );
          _serverTransfersOverview = await _apiClient.fetchInternalTransfers();
          notifyListeners();
        }
      });
    }
    return linkId;
  }

  /// Unlinks an internal transfer pair, restoring original expense/income kind
  /// when it had been marked as `own_transfer`.
  void unlinkTransferPair(String linkId) {
    if (!canEditTransactions) return;
    int? outId;
    int? inId;
    final explicit = _linkedTransferPairsById.remove(linkId);
    if (explicit != null) {
      outId = explicit.$1;
      inId = explicit.$2;
    } else {
      final pair = internalTransfersOverview.linkedPairs
          .where((p) => p.linkId == linkId)
          .firstOrNull;
      outId = pair == null ? null : int.tryParse(pair.outflow.transactionId);
      inId = pair == null ? null : int.tryParse(pair.inflow.transactionId);
    }

    if (outId != null && inId != null) {
      _dismissedTransferKeys.add('$outId:$inId');
    }

    if (outId != null) {
      final orig = _dataset.transactions.where((t) => t.id == outId).firstOrNull;
      final restoreKind = (orig != null && orig.kind != TxKind.ownTransfer)
          ? orig.kind
          : TxKind.expense;
      adjustTransaction(
        txId: outId,
        kind: restoreKind,
        changeKind: true,
        reason: 'Vínculo de transferência interna removido',
      );
    }
    if (inId != null) {
      final orig = _dataset.transactions.where((t) => t.id == inId).firstOrNull;
      final restoreKind = (orig != null && orig.kind != TxKind.ownTransfer)
          ? orig.kind
          : TxKind.income;
      adjustTransaction(
        txId: inId,
        kind: restoreKind,
        changeKind: true,
        reason: 'Vínculo de transferência interna removido',
      );
    }

    _serverTransfersOverview = null;
    notifyListeners();

    if (_shouldPersistToServer &&
        !linkId.startsWith('link-local-') &&
        !linkId.startsWith('auto-')) {
      _enqueueServerMutation(() async {
        await _apiClient.unlinkInternalTransfer(linkId);
        _serverTransfersOverview = await _apiClient.fetchInternalTransfers();
        notifyListeners();
      });
    }
  }

  /// Marks or unmarks an individual transaction leg as `TxKind.ownTransfer`.
  void markTransactionAsOwnTransfer(
    int txId, {
    bool isOwnTransfer = true,
    String? reason,
  }) {
    if (!canEditTransactions) return;
    final current = effectiveById(txId);
    final nextKind = isOwnTransfer
        ? TxKind.ownTransfer
        : (current.amountCents < 0 ? TxKind.expense : TxKind.income);
    if (!isOwnTransfer) {
      _dismissedTransferKeys.add('$txId:single');
    } else {
      _dismissedTransferKeys.remove('$txId:single');
    }
    adjustTransaction(
      txId: txId,
      kind: nextKind,
      changeKind: true,
      reason: reason ?? 'Marcação manual de transferência entre contas próprias',
    );
    _serverTransfersOverview = null;
    notifyListeners();

    if (_shouldPersistToServer) {
      final uuid = _txIdToUuid[txId];
      if (uuid != null) {
        _enqueueServerMutation(() async {
          await _apiClient.markOwnTransfer(
            transactionId: uuid,
            isOwnTransfer: isOwnTransfer,
            reason: reason,
          );
        });
      }
    }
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
  importBrBankPresetStatement({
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

  /// Evolved Subscriptions Radar with silent price-increase alerts and
  /// chronological due calendar.
  SubscriptionsRadarReport get subscriptionsRadar {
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

  Map<String, SubscriptionPreference> get subscriptionPreferences =>
      Map.unmodifiable(_subscriptionPreferences);

  void setSubscriptionPreference({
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
    notifyListeners();

    if (_shouldPersistToServer) {
      _enqueueServerMutation(() async {
        await _apiClient.updateSubscriptionPreference(pref);
      });
    }
  }

  /// Guided Emergency Reserve (`3 / 6 / 12` months strictly on
  /// `Essentiality.essential` spending).
  EmergencyReserveReport get emergencyReserveReport {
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
    notifyListeners();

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
        notifyListeners();
      });
    }
  }

  /// Deterministic Monthly Closing ("Resumo da Toca") for [month].
  MonthlyClosingReport monthlyClosingReportFor([DateTime? month]) =>
      buildMonthlyClosingReport(
        dataset: _dataset,
        effectiveTransactions: _effectiveTransactions,
        month: month ?? _selectedMonth,
        syncedCardBills: syncedCardBillsAsCardBills,
      );

  /// Posts the deterministic Monthly Closing ("Resumo da Toca") directly into
  /// Paçoca's conversation feed, citing exact period figures.
  Future<MonthlyClosingReport> sendMonthlyClosingToPacoca({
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
    notifyListeners();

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
      notifyListeners();
    }
  }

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
      notifyListeners();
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
      notifyListeners();
    }
  }

  /// Repeated manual classification corrections (`>= 2` distinct transactions
  /// of the same merchant) eligible for 1-tap rule creation.
  List<RuleSuggestionItem> get repeatedCorrectionRuleSuggestions {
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
  UserRule? applyRepeatedCorrectionRuleSuggestion(RuleSuggestionItem item) {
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
    notifyListeners();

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
          notifyListeners();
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

  void dismissRepeatedCorrectionRuleSuggestion(String suggestionKey) {
    if (_dismissedRuleSuggestionKeys.add(suggestionKey)) {
      notifyListeners();
    }
  }

  /// Records receipt presence and optional issuer CNPJ on [txId] after NFC-e
  /// parsing/split application so the annual IRPF dossier reflects it.
  void recordNfceMetadataForTransaction(int txId, {String? issuerCnpj}) {
    _nfceReceiptTxIds.add(txId);
    final normalizedCnpj = normalizeCnpj(issuerCnpj);
    if (normalizedCnpj != null && _nfceCnpjByTxId[txId] != normalizedCnpj) {
      _nfceCnpjByTxId[txId] = normalizedCnpj;
      _recompute();
    }
    _serverIrpfDossier = null;
    notifyListeners();
  }

  /// Active calendar year for the Annual IRPF Dossier.
  int get selectedIrpfYear => _selectedIrpfYear ?? _selectedMonth.year;

  List<int> get availableIrpfYears {
    final years = <int>{
      _dataset.today.year,
      _selectedMonth.year,
      for (final t in _dataset.transactions) t.date.year,
    }.toList()..sort((a, b) => b.compareTo(a));
    return years;
  }

  void setIrpfYear(int year) {
    if (year < 1900 || year > 2100 || selectedIrpfYear == year) return;
    _selectedIrpfYear = year;
    _serverIrpfDossier = null;
    notifyListeners();
  }

  /// Annual IRPF dossier (`Saúde` & `Educação`) for [selectedIrpfYear].
  IrpfDossierReport get irpfDossierReport {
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

  void upsertIrpfDeductionMark({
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
    notifyListeners();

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

  void clearIrpfDeductionMark(int txId) {
    if (!canEditTransactions) return;
    if (_irpfMarksByTxId.remove(txId) == null) return;
    _serverIrpfDossier = null;
    _persistLocalDeviceIfNeeded();
    notifyListeners();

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
  Future<String> generateIrpfExport(String format) async {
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
}
