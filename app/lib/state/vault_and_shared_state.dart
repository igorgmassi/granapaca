import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/shared_expenses.dart';
import '../finance/taxonomy.dart';
import '../services/local_reminders.dart';
import '../storage/cache_storage.dart';
import '../storage/encrypted_cache.dart';
import '../storage/gpaca_backup_codec.dart';
import '../storage/local_vault_store.dart';
import 'app_state.dart';

/// Binds a [VaultAndSharedController] to each [AppState] instance via [Expando]
/// so ADR-031 (`LocalVaultStore`), ADR-032 (`.gpaca` + shared household
/// expenses), and local deterministic reminders integrate cleanly without
/// modifying `app_state.dart`.
abstract final class VaultAndSharedScope {
  static final Expando<VaultAndSharedController> _controllers =
      Expando<VaultAndSharedController>('VaultAndSharedController');

  static void attach(AppState state, VaultAndSharedController controller) {
    final previous = _controllers[state];
    _controllers[state] = controller;
    if (previous != null && !identical(previous, controller)) {
      previous.dispose();
    }
  }

  static VaultAndSharedController forState(
    AppState state, {
    bool autoHydrate = true,
  }) {
    var controller = _controllers[state];
    if (controller == null) {
      controller = VaultAndSharedController(state);
      _controllers[state] = controller;
      if (autoHydrate) {
        unawaited(controller.ensureHydrated());
      }
    }
    return controller;
  }
}

class VaultAndSharedController extends ChangeNotifier {
  VaultAndSharedController(
    this.state, {
    LocalVaultStore? localVaultStore,
    LocalNotificationService? notificationService,
    bool? nativeSqlCipherSupported,
    String? baseDirectoryPath,
    CacheStorage? keyStorage,
    DateTime Function()? clock,
  }) : _nativeSqlCipherSupported =
           nativeSqlCipherSupported ??
           LocalVaultStore.isNativeSqlCipherSupported,
       _ownsLocalVaultStore =
           localVaultStore == null &&
           (nativeSqlCipherSupported != null ||
               baseDirectoryPath != null ||
               keyStorage != null ||
               state.primaryVault == null),
       _notificationService =
           notificationService ?? createDefaultLocalNotificationService(),
       localVaultStore =
           localVaultStore ??
           ((nativeSqlCipherSupported == null &&
                   baseDirectoryPath == null &&
                   keyStorage == null &&
                   state.primaryVault != null)
               ? state.primaryVault!
               : LocalVaultStore.defaultForPlatform(
                   state.encryptedCache,
                   nativeSqlCipherSupported: nativeSqlCipherSupported,
                   baseDirectoryPath: baseDirectoryPath,
                   keyStorage: keyStorage ?? state.encryptedCache.keyStorage,
                 )),
       _clock = clock ?? DateTime.now {
    if (this.localVaultStore.driver.isSqlCipherBacked) {
      _attachedToAppState =
          !identical(this.localVaultStore, state.primaryVault);
      if (_attachedToAppState) {
        _previousAppStateVault = state.attachPrimaryVault(this.localVaultStore);
      }
    }
    _notificationSync = LocalReminderNotificationSync(_notificationService);
    _osRemindersEnabled = state.preferencesStore.readOsRemindersEnabled();
    _wasLocked = state.appLock.isLocked;
    _hydratedNamespace = activeNamespace;
    state.appLock.addListener(_handleAppLockChanged);
    state.addListener(_handleAppStateChanged);
    state.registerVaultLifecycle(
      onPinUnlock: _handlePinUnlocked,
      onWipe: _handleWipeRequested,
    );
  }

  static const String demoShowcaseNamespace = 'demo://showcase';
  static const String _extSharedExpenses = 'sharedExpenses';
  static const String _extVaultMetadata = 'vaultMetadata';

  final AppState state;
  final LocalVaultStore localVaultStore;
  final LocalNotificationService _notificationService;
  late final LocalReminderNotificationSync _notificationSync;
  final bool _nativeSqlCipherSupported;
  final bool _ownsLocalVaultStore;
  final DateTime Function() _clock;
  final VaultMigrationService _migrationService = const VaultMigrationService();
  bool _attachedToAppState = false;
  LocalVaultStore? _previousAppStateVault;

  bool _disposed = false;
  bool _wasLocked = false;
  bool _hydrated = false;
  String? _hydratedNamespace;
  bool _liveDemoRemindersEnabled = false;
  bool _osRemindersEnabled = false;
  bool _osNotificationBusy = false;
  LocalNotificationPermissionStatus _osNotificationPermissionStatus =
      LocalNotificationPermissionStatus.notDetermined;
  String? _osNotificationsNotice;
  Future<void>? _ongoingHydration;

  VaultMigrationResult? _lastMigrationResult;
  SharedExpensesState _sharedExpenses = const SharedExpensesState();
  DateTime? _lastGpacaBackupAtUtc;
  final Set<String> _readReminderIds = <String>{};
  final Set<String> _dismissedReminderIds = <String>{};

  bool get isHydrated => _hydrated;
  VaultMigrationResult? get lastMigrationResult => _lastMigrationResult;
  SharedExpensesState get sharedExpenses => _sharedExpenses;
  DateTime? get lastGpacaBackupAtUtc => _lastGpacaBackupAtUtc;
  Set<String> get readReminderIds => Set.unmodifiable(_readReminderIds);
  Set<String> get dismissedReminderIds =>
      Set.unmodifiable(_dismissedReminderIds);
  bool get osNotificationsSupported => _notificationService.isSupported;
  bool get osNotificationsEnabled => _osRemindersEnabled;
  bool get osNotificationBusy => _osNotificationBusy;
  LocalNotificationPermissionStatus get osNotificationPermissionStatus =>
      _osNotificationPermissionStatus;
  String? get osNotificationsNotice => _osNotificationsNotice;
  Set<String> get scheduledOsReminderIds => _notificationSync.scheduledIds;

  String get activeNamespace {
    if (state.isDemoMode) {
      return demoShowcaseNamespace;
    }
    if (state.isServerMode &&
        state.serverUrl != null &&
        state.serverUrl!.trim().isNotEmpty) {
      return state.serverUrl!.trim();
    }
    return LocalVaultStore.localDeviceNamespace;
  }

  String get activeVaultDbFileName =>
      LocalVaultStore.fileKeyForNamespace(activeNamespace);

  bool get usesNativeSqlCipher =>
      _nativeSqlCipherSupported && localVaultStore.driver.isSqlCipherBacked;

  String get vaultStorageTitle {
    if (usesNativeSqlCipher) return 'Cofre local indexado (SQLCipher)';
    if (!_nativeSqlCipherSupported) {
      return 'Armazenamento cifrado no navegador';
    }
    if (localVaultStore.driver is InMemoryVaultDriver) {
      return 'Cofre local em memória';
    }
    return 'Cofre local cifrado (arquivo)';
  }

  String get vaultStorageSubtitlePrefix {
    if (usesNativeSqlCipher) {
      return 'Banco isolado ($activeVaultDbFileName) · temp_store = MEMORY';
    }
    if (!_nativeSqlCipherSupported) {
      return 'Armazenamento cifrado local do navegador';
    }
    return 'Armazenamento isolado ($activeVaultDbFileName)';
  }

  bool get isBackupOverdue {
    final today = state.effectiveDataset.today;
    final todayDay = DateTime(today.year, today.month, today.day);
    final last = _lastGpacaBackupAtUtc;
    if (last == null) {
      return (state.isLocalDeviceMode || _sharedExpenses.enabled) &&
          state.effectiveDataset.transactions.isNotEmpty;
    }
    final local = last.toLocal();
    final lastDay = DateTime(local.year, local.month, local.day);
    return todayDay.difference(lastDay).inDays > 14;
  }

  void setLiveDemoRemindersEnabled(bool enabled) {
    if (_liveDemoRemindersEnabled == enabled) return;
    _liveDemoRemindersEnabled = enabled;
    _safeNotifyListeners();
  }

  void _clearInMemoryExtensions({String? nextNamespace}) {
    _sharedExpenses = const SharedExpensesState();
    _lastGpacaBackupAtUtc = null;
    _readReminderIds.clear();
    _dismissedReminderIds.clear();
    _lastMigrationResult = null;
    _hydrated = false;
    _hydratedNamespace = nextNamespace;
  }

  void _handleAppLockChanged() {
    final nowLocked = state.appLock.isLocked;
    if (nowLocked && !_wasLocked) {
      localVaultStore.lockInMemory();
      _clearInMemoryExtensions();
      _safeNotifyListeners();
    } else if (!nowLocked && _wasLocked) {
      final drv = localVaultStore.driver;
      if (drv is InMemoryVaultDriver) {
        drv.unlockInMemory();
        unawaited(ensureHydrated(force: true));
      } else if (!drv.isSqlCipherBacked || drv.hasUnlockedSession) {
        unawaited(ensureHydrated(force: true));
      }
    }
    _wasLocked = nowLocked;
  }

  Future<bool> _handlePinUnlocked(String pin) async {
    if (_disposed) return false;
    final unlocked = localVaultStore.hasUnlockedSession
        ? true
        : await localVaultStore.unlockWithPin(pin);
    if (!unlocked) return false;
    if (!_disposed && !state.appLock.isLocked) {
      await ensureHydrated(force: true);
    }
    return true;
  }

  Future<void> _handleWipeRequested({required bool serverOnly}) async {
    if (!identical(localVaultStore, state.primaryVault)) {
      if (serverOnly) {
        final url = state.serverUrl?.trim();
        if (url != null && url.isNotEmpty) {
          await localVaultStore.wipeNamespace(url);
        }
      } else {
        await localVaultStore.wipeAll();
      }
    }
    if (!serverOnly) {
      _osRemindersEnabled = false;
      _osNotificationsNotice = null;
      await _notificationSync.cancelAll();
      await state.preferencesStore.writeOsRemindersEnabled(false);
    }
    if (_disposed) return;
    _clearInMemoryExtensions(nextNamespace: activeNamespace);
    _safeNotifyListeners();
  }

  void _handleAppStateChanged() {
    if (_disposed) return;
    if (!state.appLock.isLocked) {
      final currentNs = activeNamespace;
      if (currentNs != _hydratedNamespace) {
        _clearInMemoryExtensions(nextNamespace: currentNs);
        _safeNotifyListeners();
        unawaited(ensureHydrated(force: true));
        return;
      }
      if (!_hydrated) {
        unawaited(ensureHydrated(force: true));
      }
    }
    _safeNotifyListeners();
  }

  void _safeNotifyListeners() {
    if (_disposed || !hasListeners) return;
    try {
      notifyListeners();
    } catch (_) {}
  }

  void _detachListeners() {
    _disposed = true;
    _notificationService.dispose();
    state.clearVaultLifecycle(
      onPinUnlock: _handlePinUnlocked,
      onWipe: _handleWipeRequested,
    );
    if (_attachedToAppState) {
      state.detachPrimaryVault(
        localVaultStore,
        restoreTo: _previousAppStateVault,
      );
      _attachedToAppState = false;
      _previousAppStateVault = null;
    }
    try {
      state.appLock.removeListener(_handleAppLockChanged);
    } catch (_) {}
    try {
      state.removeListener(_handleAppStateChanged);
    } catch (_) {}
  }

  Future<void> disposeAsync() async {
    if (!_disposed) {
      _detachListeners();
      super.dispose();
    }
    if (_ownsLocalVaultStore) {
      await localVaultStore.driver.close();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _detachListeners();
    if (_ownsLocalVaultStore) {
      unawaited(localVaultStore.driver.close());
    }
    super.dispose();
  }

  /// Runs transparent, idempotent legacy->LocalVault migration and loads
  /// persisted shared-expense & backup metadata from the encrypted vault.
  Future<void> ensureHydrated({bool force = false}) {
    if (_hydrated && !force) return Future<void>.value();
    final inFlight = _ongoingHydration;
    if (inFlight != null && !force) return inFlight;

    final future = _performHydration();
    _ongoingHydration = future;
    return future.whenComplete(() {
      if (identical(_ongoingHydration, future)) {
        _ongoingHydration = null;
      }
    });
  }

  Future<void> _performHydration() async {
    if (_disposed || state.appLock.isLocked) return;
    final targetNamespace = activeNamespace;
    final hadInMemoryData =
        _sharedExpenses.enabled ||
        _sharedExpenses.entries.isNotEmpty ||
        _sharedExpenses.settlements.isNotEmpty ||
        _lastGpacaBackupAtUtc != null ||
        _readReminderIds.isNotEmpty ||
        _dismissedReminderIds.isNotEmpty ||
        _lastMigrationResult != null;
    _clearInMemoryExtensions(nextNamespace: targetNamespace);
    var changed = hadInMemoryData;

    if (targetNamespace == demoShowcaseNamespace) {
      _hydrated = true;
      _hydratedNamespace = targetNamespace;
      if (changed) {
        _safeNotifyListeners();
      }
      return;
    }

    try {
      final drv = localVaultStore.driver;
      if (drv is InMemoryVaultDriver && !drv.hasUnlockedSession) {
        drv.unlockInMemory();
      }
      final isWebExtensionsOnly =
          drv is EncryptedCacheVaultDriver && state.primaryVault == null;
      if (!isWebExtensionsOnly) {
        final migration = await _migrationService.migrateNamespace(
          legacyCache: state.encryptedCache,
          targetVault: localVaultStore,
          namespace: targetNamespace,
          deleteLegacyOnSuccess:
              identical(localVaultStore, state.primaryVault) &&
              drv.isSqlCipherBacked,
        );
        if (_disposed) return;
        _lastMigrationResult = migration;
        if (migration.status != VaultMigrationStatus.noLegacySnapshot) {
          changed = true;
        }
      }

      final bundle = await localVaultStore.loadBundle(targetNamespace);
      if (_disposed) return;
      if (bundle != null) {
        final rawShared = bundle.extensions[_extSharedExpenses];
        if (rawShared != null) {
          try {
            _sharedExpenses = SharedExpensesState.fromJsonStrict(rawShared);
            changed = true;
          } on FormatException {
            // Ignore malformed extension rather than breaking startup.
          }
        }
        final rawMeta = bundle.extensions[_extVaultMetadata];
        if (rawMeta != null) {
          final parsedLast = DateTime.tryParse(
            (rawMeta['lastGpacaBackupAtUtc'] as String?) ?? '',
          )?.toUtc();
          if (parsedLast != null) {
            _lastGpacaBackupAtUtc = parsedLast;
            changed = true;
          }
          final rawRead = rawMeta['readReminderIds'];
          if (rawRead is List && rawRead.isNotEmpty) {
            _readReminderIds.addAll(rawRead.map((e) => e.toString()));
            changed = true;
          }
          final rawDismissed = rawMeta['dismissedReminderIds'];
          if (rawDismissed is List && rawDismissed.isNotEmpty) {
            _dismissedReminderIds.addAll(rawDismissed.map((e) => e.toString()));
            changed = true;
          }
        }
      }
      if (activeNamespace != targetNamespace || state.appLock.isLocked) {
        return;
      }
      _hydratedNamespace = targetNamespace;
      _hydrated = true;
      if (changed) {
        _safeNotifyListeners();
      }
    } on CacheIntegrityException {
      // Locked behind PIN or empty key storage; wait until unlocked.
    } catch (_) {}
  }

  CachedSnapshot _buildSnapshotFromAppState(String namespace) {
    final splitsByTxId = <int, List<TxSplit>>{
      for (final tx in state.effectiveTransactions)
        if (tx.splits.isNotEmpty) tx.id: tx.splits,
    };
    final pa = state.profileAnswers;
    final profileJson = pa.isEmpty
        ? const <String, dynamic>{}
        : <String, dynamic>{
            'occupations': [for (final o in pa.occupations) o.name],
            'homeTraits': [for (final h in pa.homeTraits) h.name],
            'transportModes': [for (final t in pa.transportModes) t.name],
          };
    return CachedSnapshot(
      serverUrl: namespace,
      lastSyncedAt: state.lastSyncedAt ?? _clock().toUtc(),
      syncCursor: state.syncCursor,
      banks: state.originalDataset.banks,
      accounts: state.originalDataset.accounts,
      transactions: state.originalDataset.transactions,
      connections: state.connections,
      rules: state.rules,
      adjustments: state.adjustments,
      alerts: [for (final a in state.alerts) a.toSyncItem()],
      pendingOutbox: state.pendingOutbox,
      budgets: state.budgets,
      goals: state.goals,
      spendingAlertRules: state.spendingAlertRules,
      receiptConsentAccepted: state.receiptConsentAccepted,
      splitsByTxId: splitsByTxId,
      profileAnswersJson: profileJson,
      aiProviderConfig: state.aiProviderConfig,
    );
  }

  Future<void> _persistExtensionsToVault() async {
    if (state.appLock.isLocked) return;
    final ns = activeNamespace;
    _hydratedNamespace = ns;
    _hydrated = true;
    if (ns == demoShowcaseNamespace) return;
    final isWebExtensionsOnly =
        localVaultStore.driver is EncryptedCacheVaultDriver &&
        state.primaryVault == null;
    final fallbackSnapshot = isWebExtensionsOnly
        ? CachedSnapshot(
            serverUrl: ns,
            lastSyncedAt: state.lastSyncedAt ?? _clock().toUtc(),
            banks: const [],
            accounts: const [],
            transactions: const [],
          )
        : _buildSnapshotFromAppState(ns);
    try {
      VaultRecordBundle? existing;
      if (await localVaultStore.hasVault(ns)) {
        existing = await localVaultStore.loadBundle(ns);
      }
      final nextExtensions = <String, Map<String, dynamic>>{
        ...?existing?.extensions,
        _extSharedExpenses: _sharedExpenses.toJson(),
        _extVaultMetadata: {
          if (_lastGpacaBackupAtUtc != null)
            'lastGpacaBackupAtUtc': _lastGpacaBackupAtUtc!
                .toUtc()
                .toIso8601String(),
          'readReminderIds': _readReminderIds.toList(growable: false),
          'dismissedReminderIds': _dismissedReminderIds.toList(growable: false),
        },
      };
      await localVaultStore.saveSnapshot(
        fallbackSnapshot,
        migratedFromLegacy: existing?.migratedFromLegacy ?? false,
        migratedAtUtc: existing?.migratedAtUtc,
        extensions: nextExtensions,
      );
    } catch (_) {
      // In demo or locked state without active key storage, keep state in RAM.
    }
  }

  // ---- Deterministic Local Reminders & Alerts Integration ----

  List<LocalReminder> evaluateReminders({DateTime? todayOverride}) {
    final defaultRead = state.isDemoMode && !_liveDemoRemindersEnabled;
    return evaluateLocalReminders(
      dataset: state.effectiveDataset,
      referenceMonth: state.spendingMonth,
      todayOverride: todayOverride,
      syncedCardBills: state.syncedCardBillsAsCardBills,
      budgets: state.budgets,
      lastGpacaBackupAtUtc: _lastGpacaBackupAtUtc,
      isLocalDeviceMode: state.isLocalDeviceMode,
      sharedExpensesEnabled: _sharedExpenses.enabled,
      readReminderIds: _readReminderIds,
      dismissedReminderIds: _dismissedReminderIds,
      defaultRead: defaultRead,
    );
  }

  List<AppAlert> mergedAlerts({DateTime? todayOverride}) {
    final coreAlerts = state.alerts;
    final seenIds = <String>{for (final a in coreAlerts) a.id};
    final localAlerts = <AppAlert>[
      for (final rem in evaluateReminders(todayOverride: todayOverride))
        if (seenIds.add(rem.id)) rem.toAppAlert(),
    ];
    return List.unmodifiable([...coreAlerts, ...localAlerts]);
  }

  void markAlertOrReminderRead(String id) {
    if (state.alerts.any((a) => a.id == id)) {
      state.markAlertRead(id);
    }
    if (_readReminderIds.add(id)) {
      unawaited(_persistExtensionsToVault());
      if (_osRemindersEnabled) {
        unawaited(_notificationSync.cancelReminder(id));
      }
      notifyListeners();
    }
  }

  void markAllAlertsAndRemindersRead({DateTime? todayOverride}) {
    state.markAllAlertsRead();
    var added = false;
    for (final rem in evaluateReminders(todayOverride: todayOverride)) {
      if (_readReminderIds.add(rem.id)) {
        added = true;
        if (_osRemindersEnabled) {
          unawaited(_notificationSync.cancelReminder(rem.id));
        }
      }
    }
    if (added) {
      unawaited(_persistExtensionsToVault());
      notifyListeners();
    }
  }

  void dismissLocalReminder(String id) {
    if (_dismissedReminderIds.add(id)) {
      unawaited(_persistExtensionsToVault());
      if (_osRemindersEnabled) {
        unawaited(_notificationSync.cancelReminder(id));
      }
      notifyListeners();
    }
  }

  Future<void> refreshOsNotificationStatus() async {
    if (_disposed) return;
    if (!_notificationService.isSupported) {
      _osNotificationPermissionStatus =
          LocalNotificationPermissionStatus.unavailable;
      _safeNotifyListeners();
      return;
    }
    final status = await _notificationService.getPermissionStatus();
    if (_disposed) return;
    _osNotificationPermissionStatus = status;
    if (status != LocalNotificationPermissionStatus.granted &&
        _osRemindersEnabled) {
      _osRemindersEnabled = false;
      await state.preferencesStore.writeOsRemindersEnabled(false);
      await _notificationSync.cancelAll();
    }
    _safeNotifyListeners();
  }

  Future<LocalNotificationPermissionStatus> setOsNotificationsEnabled(
    bool enabled, {
    DateTime? todayOverride,
  }) async {
    if (_disposed || _osNotificationBusy) {
      return _osNotificationPermissionStatus;
    }
    _osNotificationBusy = true;
    _osNotificationsNotice = null;
    _safeNotifyListeners();

    try {
      if (!enabled) {
        _osRemindersEnabled = false;
        await state.preferencesStore.writeOsRemindersEnabled(false);
        await _notificationSync.cancelAll();
        if (_disposed) return LocalNotificationPermissionStatus.unavailable;
        _osNotificationsNotice =
            'Notificações locais desativadas e lembretes agendados cancelados.';
        return _osNotificationPermissionStatus;
      }

      if (!_notificationService.isSupported) {
        _osNotificationPermissionStatus =
            LocalNotificationPermissionStatus.unavailable;
        _osRemindersEnabled = false;
        await state.preferencesStore.writeOsRemindersEnabled(false);
        if (_disposed) return LocalNotificationPermissionStatus.unavailable;
        _osNotificationsNotice =
            'Notificações locais do sistema estão disponíveis no Android e iOS. '
            'Aqui os lembretes continuam visíveis em Alertas.';
        return LocalNotificationPermissionStatus.unavailable;
      }

      final permission = await _notificationService.requestPermission();
      if (_disposed) return LocalNotificationPermissionStatus.unavailable;
      _osNotificationPermissionStatus = permission;

      if (permission != LocalNotificationPermissionStatus.granted) {
        _osRemindersEnabled = false;
        await state.preferencesStore.writeOsRemindersEnabled(false);
        if (_disposed) return LocalNotificationPermissionStatus.unavailable;
        _osNotificationsNotice =
            permission == LocalNotificationPermissionStatus.unavailable
            ? 'Notificações locais indisponíveis neste dispositivo.'
            : 'Permissão negada no sistema. Os lembretes continuam disponíveis '
                  'aqui na tela de Alertas.';
        return permission;
      }

      _osRemindersEnabled = true;
      await state.preferencesStore.writeOsRemindersEnabled(true);
      if (_disposed) return permission;
      final report = await _notificationSync.sync(
        reminders: evaluateReminders(todayOverride: todayOverride),
        enabled: true,
      );
      if (_disposed) return permission;
      switch (report.status) {
        case LocalNotificationScheduleStatus.denied:
          _osRemindersEnabled = false;
          _osNotificationPermissionStatus =
              LocalNotificationPermissionStatus.denied;
          await state.preferencesStore.writeOsRemindersEnabled(false);
          if (_disposed) return LocalNotificationPermissionStatus.denied;
          _osNotificationsNotice =
              'Permissão negada no sistema. Os lembretes continuam '
              'disponíveis aqui na tela de Alertas.';
          return LocalNotificationPermissionStatus.denied;
        case LocalNotificationScheduleStatus.unavailable:
          _osRemindersEnabled = false;
          _osNotificationPermissionStatus =
              LocalNotificationPermissionStatus.unavailable;
          await state.preferencesStore.writeOsRemindersEnabled(false);
          if (_disposed) return LocalNotificationPermissionStatus.unavailable;
          _osNotificationsNotice =
              'Notificações locais indisponíveis neste dispositivo.';
          return LocalNotificationPermissionStatus.unavailable;
        case LocalNotificationScheduleStatus.failed:
          _osNotificationsNotice = report.scheduledIds.isEmpty
              ? 'Não foi possível agendar os lembretes locais agora.'
              : '${report.scheduledIds.length} lembrete(s) agendado(s), mas '
                    'houve falha ao agendar os demais.';
        case LocalNotificationScheduleStatus.scheduled:
        case LocalNotificationScheduleStatus.cancelled:
          _osNotificationsNotice = report.scheduledIds.isEmpty
              ? 'Notificações locais ativadas. Avisaremos sem exibir valores '
                    'na tela bloqueada.'
              : '${report.scheduledIds.length} lembrete(s) agendado(s) sem '
                    'exibir valores na tela bloqueada.';
      }
      return permission;
    } finally {
      _osNotificationBusy = false;
      _safeNotifyListeners();
    }
  }

  Future<LocalReminderSyncReport> syncOsNotifications({
    DateTime? todayOverride,
  }) async {
    if (_disposed || !_osRemindersEnabled) {
      return const LocalReminderSyncReport(
        status: LocalNotificationScheduleStatus.cancelled,
        scheduledIds: [],
        cancelledIds: [],
      );
    }
    return _notificationSync.sync(
      reminders: evaluateReminders(todayOverride: todayOverride),
      enabled: _osRemindersEnabled,
    );
  }

  // ---- Encrypted Portable .gpaca Backup (ADR-032) ----

  String _buildCoreBackupJsonFromState(DateTime exportedAtUtc) {
    final splitsByTxId = <int, List<TxSplit>>{
      for (final tx in state.effectiveTransactions)
        if (tx.splits.isNotEmpty) tx.id: tx.splits,
    };
    final pa = state.profileAnswers;
    final profileJson = pa.isEmpty
        ? const <String, dynamic>{}
        : <String, dynamic>{
            'occupations': [for (final o in pa.occupations) o.name],
            'homeTraits': [for (final h in pa.homeTraits) h.name],
            'transportModes': [for (final t in pa.transportModes) t.name],
          };
    return buildBackupJson(
      dataset: state.originalDataset,
      rules: state.rules,
      adjustments: state.adjustments,
      budgets: state.budgets,
      goals: state.goals,
      alertRules: state.spendingAlertRules,
      modeLabel: state.mode.name,
      splitsByTxId: splitsByTxId,
      profileAnswersJson: profileJson,
      receiptConsentAccepted: state.receiptConsentAccepted,
      exportedAt: exportedAtUtc,
    );
  }

  /// Exports the full local vault + shared expenses state into an authenticated
  /// compressed `.gpaca` v1 armored package protected by [passphrase].
  Future<String> exportGpacaArmored({
    required String passphrase,
    int iterations = GpacaBackupCodec.minProductionIterations,
    bool allowTestIterations = false,
    DateTime? nowUtc,
  }) async {
    final ts = (nowUtc ?? _clock()).toUtc();
    final coreJsonText = _buildCoreBackupJsonFromState(ts);
    final coreDecoded = jsonDecode(coreJsonText) as Map<String, dynamic>;
    final envelopePayload = <String, dynamic>{
      'app': 'GranaPaCa',
      'gpacaPayloadVersion': 1,
      'exportedAtUtc': ts.toIso8601String(),
      'coreBackup': coreDecoded,
      'sharedExpenses': _sharedExpenses.toJson(),
    };

    final armored = GpacaBackupCodec.encodeArmored(
      payload: envelopePayload,
      passphrase: passphrase,
      kind: GpacaPackageKind.fullBackup,
      iterations: iterations,
      allowTestIterations: allowTestIterations,
      createdAtUtc: ts,
    );

    _lastGpacaBackupAtUtc = ts;
    _dismissedReminderIds.remove('local-rem-backup-gpaca');
    if (_osRemindersEnabled) {
      unawaited(_notificationSync.cancelReminder('local-rem-backup-gpaca'));
    }
    await _persistExtensionsToVault();
    notifyListeners();
    return armored;
  }

  /// Atomically authenticates, decrypts, validates in staging, and restores a
  /// `.gpaca` v1 full backup into [AppState] and [LocalVaultStore]. Any wrong
  /// passphrase, tampered header/ciphertext byte, or invalid record throws
  /// [GpacaBackupException] without modifying 1 byte of the active state.
  Future<int> restoreGpacaArmored({
    required String armoredInput,
    required String passphrase,
    bool allowTestIterations = false,
  }) async {
    final decoded = GpacaBackupCodec.decodeArmored(
      armored: armoredInput,
      passphrase: passphrase,
      expectedKind: GpacaPackageKind.fullBackup,
      allowTestIterations: allowTestIterations,
    );

    if (decoded.payload['app'] != 'GranaPaCa' ||
        (decoded.payload['gpacaPayloadVersion'] as num?)?.toInt() != 1) {
      throw const GpacaBackupException(
        'Estrutura de backup .gpaca incompatível com esta versão do GranaPaCá.',
      );
    }

    final rawCore = decoded.payload['coreBackup'];
    if (rawCore is! Map<String, dynamic>) {
      throw const GpacaBackupException(
        'Seção principal de dados ausente no arquivo .gpaca.',
      );
    }

    final String stagedCoreJson = jsonEncode(rawCore);
    try {
      parseBackupJson(stagedCoreJson);
    } on FormatException catch (error) {
      throw GpacaBackupException(error.message);
    }

    SharedExpensesState stagedShared = const SharedExpensesState();
    final rawShared = decoded.payload['sharedExpenses'];
    if (rawShared != null) {
      if (rawShared is! Map<String, dynamic>) {
        throw const GpacaBackupException(
          'Seção de despesas compartilhadas inválida no arquivo .gpaca.',
        );
      }
      try {
        stagedShared = SharedExpensesState.fromJsonStrict(rawShared);
      } on FormatException catch (error) {
        throw GpacaBackupException(error.message);
      }
    }

    final prevShared = _sharedExpenses;
    final prevLastBackup = _lastGpacaBackupAtUtc;
    try {
      final restoredCount = await state.restoreFromBackupJson(stagedCoreJson);
      _sharedExpenses = stagedShared;
      _lastGpacaBackupAtUtc = decoded.header.createdAtUtc;
      if (_osRemindersEnabled) {
        unawaited(_notificationSync.cancelReminder('local-rem-backup-gpaca'));
      }
      await _persistExtensionsToVault();
      notifyListeners();
      return restoredCount;
    } catch (error) {
      _sharedExpenses = prevShared;
      _lastGpacaBackupAtUtc = prevLastBackup;
      if (error is GpacaBackupException) rethrow;
      if (error is FormatException) {
        throw GpacaBackupException(error.message);
      }
      throw const GpacaBackupException(
        'Não foi possível concluir a restauração atômica do arquivo .gpaca.',
      );
    }
  }

  // ---- Shared Household Expenses (Casal / Casa — ADR-032) ----

  Future<void> setSharedExpensesEnabled(bool enabled) async {
    if (_sharedExpenses.enabled == enabled) return;
    _sharedExpenses = _sharedExpenses.copyWith(enabled: enabled);
    await _persistExtensionsToVault();
    notifyListeners();
  }

  Future<void> configureSharedHousehold({
    SharedSplitMode? splitMode,
    String? nameA,
    int? incomeACents,
    String? nameB,
    int? incomeBCents,
    bool recalculateExisting = true,
  }) async {
    final nextA = _sharedExpenses.participantA.copyWith(
      displayName: (nameA != null && nameA.trim().isNotEmpty)
          ? nameA.trim()
          : null,
      monthlyIncomeCents: incomeACents,
    );
    final nextB = _sharedExpenses.participantB.copyWith(
      displayName: (nameB != null && nameB.trim().isNotEmpty)
          ? nameB.trim()
          : null,
      monthlyIncomeCents: incomeBCents,
    );
    var next = _sharedExpenses.copyWith(
      participantA: nextA,
      participantB: nextB,
      splitMode: splitMode,
    );
    if (recalculateExisting) {
      next = next.recalculateActiveEntryShares(nowUtc: _clock().toUtc());
    }
    _sharedExpenses = next;
    await _persistExtensionsToVault();
    notifyListeners();
  }

  Future<SharedExpenseEntry> addSharedExpense({
    required String description,
    required int amountCents,
    required DateTime date,
    required String payerId,
    SpendingCategory? category,
    int? linkedTransactionId,
    SharedSplitMode? splitModeOverride,
    String? customEntryUuid,
  }) async {
    final cleanedDesc = description.trim();
    if (cleanedDesc.isEmpty) {
      throw ArgumentError('Informe uma descrição para a despesa compartilhada.');
    }
    if (amountCents <= 0 || amountCents > maxSafeCents) {
      throw ArgumentError('Informe um valor positivo válido em centavos.');
    }
    final normalizedPayer = payerId == sharedParticipantBId
        ? sharedParticipantBId
        : sharedParticipantAId;
    final modeUsed = splitModeOverride ?? _sharedExpenses.splitMode;
    final split = computeExactSharedSplit(
      amountCents: amountCents,
      mode: modeUsed,
      incomeACents: _sharedExpenses.participantA.monthlyIncomeCents,
      incomeBCents: _sharedExpenses.participantB.monthlyIncomeCents,
      payerId: normalizedPayer,
    );
    final normalizedDay = DateTime(date.year, date.month, date.day);
    final sameDayOccurrence = _sharedExpenses.entries
        .where(
          (e) =>
              !e.isDeleted &&
              e.date == normalizedDay &&
              e.amountCents == amountCents &&
              e.payerId == normalizedPayer &&
              e.description.toLowerCase() == cleanedDesc.toLowerCase(),
        )
        .length;
    final nowUtc = _clock().toUtc();
    final entry = SharedExpenseEntry(
      entryUuid: customEntryUuid ?? generateSharedUuidV7(nowUtc: nowUtc),
      dedupKey: computeSharedEntryDedupKey(
        date: normalizedDay,
        amountCents: amountCents,
        payerId: normalizedPayer,
        description: cleanedDesc,
        occurrenceIndex: sameDayOccurrence,
      ),
      date: normalizedDay,
      description: cleanedDesc,
      amountCents: amountCents,
      payerId: normalizedPayer,
      shareACents: split.shareACents,
      shareBCents: split.shareBCents,
      updatedAtUtc: nowUtc,
      category: category,
      linkedTransactionId: linkedTransactionId,
      splitModeUsed: modeUsed,
    );

    _sharedExpenses = _sharedExpenses.copyWith(
      enabled: true,
      entries: [..._sharedExpenses.entries, entry],
    );
    await _persistExtensionsToVault();
    notifyListeners();
    return entry;
  }

  Future<void> removeSharedExpense(String entryUuid) async {
    final nowUtc = _clock().toUtc();
    final nextEntries = [
      for (final entry in _sharedExpenses.entries)
        entry.entryUuid == entryUuid
            ? entry.copyWith(isDeleted: true, updatedAtUtc: nowUtc)
            : entry,
    ];
    _sharedExpenses = _sharedExpenses.copyWith(entries: nextEntries);
    await _persistExtensionsToVault();
    notifyListeners();
  }

  /// Records a monthly settlement transfer between participants without adding
  /// any category expense transaction (ADR-014, ADR-032).
  Future<SharedSettlementRecord> recordMonthlySettlement({
    required DateTime month,
    String? fromParticipantId,
    String? toParticipantId,
    int? amountCents,
    String note = 'Acerto mensal',
  }) async {
    final summary = _sharedExpenses.computeMonthlySummary(month);
    final resolvedFrom = fromParticipantId ?? summary.debtorId;
    final resolvedTo = toParticipantId ?? summary.creditorId;
    final resolvedAmount = amountCents ?? summary.remainingDueCents;

    if (resolvedFrom == null ||
        resolvedTo == null ||
        resolvedFrom == resolvedTo ||
        resolvedAmount <= 0) {
      throw StateError(
        'Não há saldo pendente para quitar neste mês.',
      );
    }

    final nowUtc = _clock().toUtc();
    final settlement = SharedSettlementRecord(
      settlementUuid: generateSharedUuidV7(nowUtc: nowUtc),
      monthKey: SharedExpensesState.formatMonthKey(month),
      date: state.effectiveDataset.today,
      fromParticipantId: resolvedFrom,
      toParticipantId: resolvedTo,
      amountCents: resolvedAmount,
      updatedAtUtc: nowUtc,
      note: note.trim().isEmpty ? 'Acerto mensal' : note.trim(),
    );

    _sharedExpenses = _sharedExpenses.copyWith(
      settlements: [..._sharedExpenses.settlements, settlement],
    );
    await _persistExtensionsToVault();
    notifyListeners();
    return settlement;
  }

  SharedMonthlySettlementSummary monthlySummary([DateTime? month]) =>
      _sharedExpenses.computeMonthlySummary(month ?? state.spendingMonth);

  /// Exports an encrypted `.gpaca` delta package (`kind: shared_delta`) for
  /// local-first share-sheet exchange between household members.
  Future<String> exportSharedDeltaArmored({
    required String passphrase,
    DateTime? month,
    int iterations = GpacaBackupCodec.minProductionIterations,
    bool allowTestIterations = false,
    DateTime? nowUtc,
  }) async {
    final ts = (nowUtc ?? _clock()).toUtc();
    final deltaPayload = _sharedExpenses.buildDeltaPayload(
      month: month,
      exportedAtUtc: ts,
    );
    return GpacaBackupCodec.encodeArmored(
      payload: deltaPayload,
      passphrase: passphrase,
      kind: GpacaPackageKind.sharedDelta,
      iterations: iterations,
      allowTestIterations: allowTestIterations,
      createdAtUtc: ts,
    );
  }

  /// Authenticates, decrypts, and idempotently merges a `.gpaca` shared delta
  /// package without duplicating already-imported UUIDv7 / dedupKey items.
  Future<SharedDeltaMergeResult> importSharedDeltaArmored({
    required String armoredInput,
    required String passphrase,
    bool allowTestIterations = false,
  }) async {
    final decoded = GpacaBackupCodec.decodeArmored(
      armored: armoredInput,
      passphrase: passphrase,
      expectedKind: GpacaPackageKind.sharedDelta,
      allowTestIterations: allowTestIterations,
    );

    final (SharedExpensesState nextState, SharedDeltaMergeResult result) = () {
      try {
        return _sharedExpenses.mergeDeltaPayload(decoded.payload);
      } on FormatException catch (error) {
        throw GpacaBackupException(error.message);
      }
    }();

    _sharedExpenses = nextState;
    await _persistExtensionsToVault();
    notifyListeners();
    return result;
  }
}
