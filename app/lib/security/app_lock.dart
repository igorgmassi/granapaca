import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/pure_crypto.dart';
import 'app_lock_store.dart';
import 'biometric_authenticator.dart';

export 'biometric_auth_base.dart';

enum ExternalActivityScope {
  nfceCamera,
  filePicker,
  fileSave,
  apkInstaller,
  installPermissionSettings,
}

class ExternalActivityToken {
  ExternalActivityToken._({
    required this.scope,
    required this.expiresAt,
    required this._onRelease,
    required this._onRetainForLaunch,
    bool initiallyReleased = false,
  }) : _released = initiallyReleased;

  final ExternalActivityScope scope;
  final DateTime expiresAt;
  final void Function({required bool revokeGrace}) _onRelease;
  final void Function() _onRetainForLaunch;
  bool _released;

  bool get isReleased => _released;

  void release({bool revokeGrace = false}) {
    if (_released) return;
    _released = true;
    _onRelease(revokeGrace: revokeGrace);
  }

  void retainForExternalLaunch() {
    if (_released) return;
    _released = true;
    _onRetainForLaunch();
  }
}

class _ExternalActivityEntry {
  const _ExternalActivityEntry({
    required this.id,
    required this.scope,
    required this.expiresAt,
  });

  final int id;
  final ExternalActivityScope scope;
  final DateTime expiresAt;
}

/// Manages local app lock state: 6-digit PIN (stored ONLY as salted
/// PBKDF2-HMAC-SHA256 hash), optional biometric hook with automatic fallback
/// to PIN, inactivity timeout (default 2 minutes per RNF-10), and 5-attempt
/// lockout that clears the active session (RF-04).
class AppLockController extends ChangeNotifier {
  AppLockController({
    BiometricAuthenticator? biometricAuthenticator,
    this._preferencesStore,
    DateTime Function()? clock,
    this.onLockoutSessionCleared,
    this.onPinConfigured,
    this.onPinUnlocked,
    this.onBiometricUnlocked,
    this.onLockDisabled,
    this.onLocked,
    this.isLocalOnlyMode,
    this.isPinRequiredForVault,
    this._inactivityTimeout = defaultInactivityTimeout,
    this._hashIterations = defaultHashIterations,
  }) : _biometricAuthenticator =
           biometricAuthenticator ?? createDefaultBiometricAuthenticator(),
       _clock = clock ?? DateTime.now {
    if (_hashIterations < 1) {
      throw ArgumentError.value(
        _hashIterations,
        'hashIterations',
        'Hash iterations must be at least 1.',
      );
    }
    if (_preferencesStore != null) {
      _loadFromPreferences(_preferencesStore!);
    }
  }

  static const int pinLength = 6;
  static const int maxFailedAttempts = 5;
  static const Duration defaultInactivityTimeout = Duration(minutes: 2);
  static const Duration maxCooldownDuration = Duration(seconds: 480);
  static const Duration defaultMaxExternalActivityDuration = Duration(minutes: 5);
  static const Duration maxExternalActivityDurationCeiling = Duration(minutes: 10);
  static const Duration defaultReturnGraceDuration = Duration(seconds: 5);
  static const Duration defaultLaunchPendingWindow = Duration(seconds: 10);
  static const int defaultHashIterations = PureCrypto.defaultPbkdf2Iterations;
  static const int _legacyHashIterations = 5000;

  final BiometricAuthenticator _biometricAuthenticator;
  AppLockConfigStore? _preferencesStore;
  final DateTime Function() _clock;
  final int _hashIterations;

  /// Invoked immediately after [maxFailedAttempts] consecutive wrong PINs so
  /// [AppState] clears the session and forces full re-login (RF-04).
  VoidCallback? onLockoutSessionCleared;

  /// Invoked when the user sets a new PIN so the encrypted cache can wrap its
  /// DEK with a PBKDF2-derived KEK.
  FutureOr<void> Function(String pin)? onPinConfigured;

  /// Invoked when the user unlocks with a valid PIN so the encrypted cache can
  /// unwrap its DEK and restore offline data.
  void Function(String pin)? onPinUnlocked;

  /// Optional async vault-unlock hook awaited BEFORE transitioning
  /// [isLocked] to `false` in [verifyPinAsync], eliminating any frame where
  /// protected screens are exposed before the DEK unwrap succeeds.
  Future<bool> Function(String pin)? onPinUnlockAsync;

  /// Invoked after successful OS biometric unlock.
  VoidCallback? onBiometricUnlocked;

  /// Invoked when app lock is disabled.
  FutureOr<void> Function()? onLockDisabled;

  /// Invoked whenever the controller transitions into the locked state.
  VoidCallback? onLocked;

  /// Returns true when the app is running in zero-server `AppMode.localDevice`
  /// mode (or exploring demo mode while an encrypted local vault exists),
  /// where 5 failed PIN attempts must apply progressive cooldown instead of
  /// silently wiping the user's only copy of local financial data.
  bool Function()? isLocalOnlyMode;

  /// Returns true when a PIN-wrapped DEK exists on disk and is not currently
  /// unlocked in memory, requiring PIN entry instead of biometric bypass.
  Future<bool> Function()? isPinRequiredForVault;

  bool _isEnabled = false;
  bool _isLocked = false;
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  bool _lockedOut = false;
  bool _pinRequiredForVault = false;
  bool _pinConfigCorrupted = false;
  bool _disposed = false;
  int _biometricRequestId = 0;
  int _unlockEpoch = 0;
  Duration _inactivityTimeout;
  String? _pinHash;
  int _failedAttempts = 0;
  int _lockoutRounds = 0;
  DateTime? _cooldownUntil;
  DateTime? _backgroundedAt;
  bool _backgroundedDuringExternalActivity = false;
  bool _backgroundedForRetainedLaunch = false;
  DateTime? _backgroundedExternalExpiresAt;
  DateTime? _returnGraceExpiresAt;
  DateTime? _launchGraceStartExpiresAt;
  DateTime? _launchGraceFlowExpiresAt;
  int _nextExternalActivityId = 0;
  final Map<int, _ExternalActivityEntry> _activeExternalActivities = {};
  String? _unlockErrorNotice;

  bool get isEnabled => _isEnabled;
  bool get isLocked => _isLocked;
  bool get hasPin => _pinHash != null && _pinHash!.isNotEmpty;
  bool get biometricEnabled => _biometricEnabled;
  bool get biometricAvailable => _biometricAvailable;
  bool get requiresPinToUnlock => _pinRequiredForVault;
  bool get pinConfigCorrupted => _pinConfigCorrupted;
  String? get unlockErrorNotice => _unlockErrorNotice;
  int get unlockEpoch => _unlockEpoch;
  bool get canUseBiometrics =>
      _biometricEnabled &&
      _biometricAvailable &&
      !_pinRequiredForVault &&
      !_pinConfigCorrupted;
  bool get lockedOut => _lockedOut;
  Duration get inactivityTimeout => _inactivityTimeout;
  int get hashIterations => _hashIterations;
  int get failedAttempts => _failedAttempts;
  int get lockoutRounds => _lockoutRounds;
  Duration get remainingCooldown {
    final until = _cooldownUntil;
    if (until == null) return Duration.zero;
    final diff = until.difference(_clock());
    if (diff.isNegative) return Duration.zero;
    return diff > maxCooldownDuration ? maxCooldownDuration : diff;
  }

  bool get isInCooldown => remainingCooldown > Duration.zero;
  int get remainingAttempts =>
      (maxFailedAttempts - _failedAttempts).clamp(0, maxFailedAttempts);

  int get activeExternalActivityCount {
    final now = _clock();
    return _activeExternalActivities.values
        .where((entry) => now.isBefore(entry.expiresAt))
        .length;
  }

  bool get isAutoLockSuspended {
    final now = _clock();
    if (_activeExternalActivities.values.any(
      (entry) => now.isBefore(entry.expiresAt),
    )) {
      return true;
    }
    final launchStart = _launchGraceStartExpiresAt;
    if (launchStart != null && now.isBefore(launchStart)) {
      return true;
    }
    final returnGrace = _returnGraceExpiresAt;
    if (returnGrace != null && now.isBefore(returnGrace)) {
      return true;
    }
    return false;
  }

  ExternalActivityToken acquireExternalActivity(
    ExternalActivityScope scope, {
    Duration maxDuration = defaultMaxExternalActivityDuration,
  }) {
    final now = _clock();
    _pruneExpiredExternalActivities(now);
    if (_disposed ||
        !_isEnabled ||
        _isLocked ||
        (!hasPin && !_pinConfigCorrupted) ||
        maxDuration <= Duration.zero) {
      return ExternalActivityToken._(
        scope: scope,
        expiresAt: now,
        onRelease: ({required bool revokeGrace}) {},
        onRetainForLaunch: () {},
        initiallyReleased: true,
      );
    }
    final effectiveDuration = maxDuration > maxExternalActivityDurationCeiling
        ? maxExternalActivityDurationCeiling
        : maxDuration;
    final id = ++_nextExternalActivityId;
    final expiresAt = now.add(effectiveDuration);
    _activeExternalActivities[id] = _ExternalActivityEntry(
      id: id,
      scope: scope,
      expiresAt: expiresAt,
    );
    return ExternalActivityToken._(
      scope: scope,
      expiresAt: expiresAt,
      onRelease: ({required bool revokeGrace}) =>
          _releaseExternalActivity(id, revokeGrace: revokeGrace),
      onRetainForLaunch: () => _retainExternalActivityForLaunch(id),
    );
  }

  Future<T> runWithExternalActivity<T>(
    ExternalActivityScope scope,
    Future<T> Function() action, {
    Duration maxDuration = defaultMaxExternalActivityDuration,
    bool Function(Object error)? preserveReturnGraceOnError,
  }) async {
    final token = acquireExternalActivity(scope, maxDuration: maxDuration);
    var revokeGrace = false;
    try {
      return await action();
    } catch (error) {
      revokeGrace = !(preserveReturnGraceOnError?.call(error) ?? false);
      rethrow;
    } finally {
      token.release(revokeGrace: revokeGrace);
    }
  }

  void _pruneExpiredExternalActivities(DateTime now) {
    _activeExternalActivities.removeWhere(
      (_, entry) => !now.isBefore(entry.expiresAt),
    );
    final launchStart = _launchGraceStartExpiresAt;
    if (launchStart != null && !now.isBefore(launchStart)) {
      _launchGraceStartExpiresAt = null;
      _launchGraceFlowExpiresAt = null;
    }
    final returnGrace = _returnGraceExpiresAt;
    if (returnGrace != null && !now.isBefore(returnGrace)) {
      _returnGraceExpiresAt = null;
    }
  }

  DateTime? _maxActiveExpiry() {
    DateTime? latest;
    for (final entry in _activeExternalActivities.values) {
      if (latest == null || entry.expiresAt.isAfter(latest)) {
        latest = entry.expiresAt;
      }
    }
    return latest;
  }

  void _clearExternalActivities() {
    _activeExternalActivities.clear();
    _backgroundedDuringExternalActivity = false;
    _backgroundedForRetainedLaunch = false;
    _backgroundedExternalExpiresAt = null;
    _returnGraceExpiresAt = null;
    _launchGraceStartExpiresAt = null;
    _launchGraceFlowExpiresAt = null;
  }

  void _releaseExternalActivity(int id, {required bool revokeGrace}) {
    final entry = _activeExternalActivities.remove(id);
    if (entry == null) return;
    final now = _clock();
    _pruneExpiredExternalActivities(now);
    final hasRemainingActive = _activeExternalActivities.isNotEmpty;
    if (revokeGrace) {
      if (!hasRemainingActive && !_backgroundedForRetainedLaunch) {
        _returnGraceExpiresAt = null;
        _backgroundedDuringExternalActivity = false;
        _backgroundedExternalExpiresAt = null;
      }
      return;
    }
    if (hasRemainingActive) {
      if (_backgroundedAt != null && _backgroundedDuringExternalActivity) {
        final remainingMax = _maxActiveExpiry();
        if (!_backgroundedForRetainedLaunch) {
          _backgroundedExternalExpiresAt = remainingMax;
        } else if (remainingMax != null &&
            (_backgroundedExternalExpiresAt == null ||
                remainingMax.isAfter(_backgroundedExternalExpiresAt!))) {
          _backgroundedExternalExpiresAt = remainingMax;
        }
      }
      return;
    }
    if (_backgroundedAt != null &&
        _backgroundedDuringExternalActivity &&
        !_backgroundedForRetainedLaunch &&
        now.isBefore(entry.expiresAt)) {
      final returnWindowEnd = now.add(defaultReturnGraceDuration);
      _returnGraceExpiresAt = returnWindowEnd.isAfter(entry.expiresAt)
          ? entry.expiresAt
          : returnWindowEnd;
      _backgroundedExternalExpiresAt = entry.expiresAt;
    }
  }

  void _retainExternalActivityForLaunch(int id) {
    final entry = _activeExternalActivities.remove(id);
    if (entry == null) return;
    final now = _clock();
    _pruneExpiredExternalActivities(now);
    if (_disposed ||
        !_isEnabled ||
        _isLocked ||
        (!hasPin && !_pinConfigCorrupted) ||
        !now.isBefore(entry.expiresAt)) {
      if (_activeExternalActivities.isEmpty && !_backgroundedForRetainedLaunch) {
        _returnGraceExpiresAt = null;
        _backgroundedDuringExternalActivity = false;
        _backgroundedExternalExpiresAt = null;
      }
      return;
    }
    if (_backgroundedAt != null && _backgroundedDuringExternalActivity) {
      _backgroundedForRetainedLaunch = true;
      final remainingMax = _maxActiveExpiry();
      _backgroundedExternalExpiresAt =
          (remainingMax != null && remainingMax.isAfter(entry.expiresAt))
          ? remainingMax
          : entry.expiresAt;
      _launchGraceStartExpiresAt = null;
      _launchGraceFlowExpiresAt = null;
      return;
    }
    final startLimit = now.add(defaultLaunchPendingWindow);
    final cappedStartLimit = startLimit.isAfter(entry.expiresAt)
        ? entry.expiresAt
        : startLimit;
    if (_launchGraceStartExpiresAt == null ||
        cappedStartLimit.isAfter(_launchGraceStartExpiresAt!)) {
      _launchGraceStartExpiresAt = cappedStartLimit;
    }
    if (_launchGraceFlowExpiresAt == null ||
        entry.expiresAt.isAfter(_launchGraceFlowExpiresAt!)) {
      _launchGraceFlowExpiresAt = entry.expiresAt;
    }
  }

  /// Exposed for security audits/tests verifying that only a salted hash is
  /// ever held in memory or persisted — never the plaintext PIN.
  String? get storedPinHash => _pinHash;

  /// Attaches a [PreferencesStore] after construction (if not already bound)
  /// and restores any persisted lock configuration on cold start.
  void attachPreferencesStore(AppLockConfigStore store) {
    if (_preferencesStore != null) return;
    _preferencesStore = store;
    if (!_isEnabled && !hasPin) {
      _loadFromPreferences(store);
    }
  }

  void _loadFromPreferences(AppLockConfigStore store) {
    final saved = store.readAppLockConfig();
    if (saved == null ||
        !saved.isEnabled ||
        saved.pinHash == null ||
        saved.pinHash!.isEmpty) {
      return;
    }
    _isEnabled = true;
    _pinHash = saved.pinHash;
    _biometricEnabled = saved.biometricEnabled;
    _pinConfigCorrupted = false;
    if (saved.inactivityTimeoutSeconds > 0) {
      _inactivityTimeout = Duration(seconds: saved.inactivityTimeoutSeconds);
    }
    _failedAttempts = saved.failedAttempts.clamp(0, maxFailedAttempts - 1);
    _lockoutRounds = saved.lockoutRounds < 0 ? 0 : saved.lockoutRounds;
    final savedCooldownMs = saved.cooldownUntilEpochMs;
    if (savedCooldownMs != null && savedCooldownMs > 0) {
      final now = _clock();
      final parsedUntil = DateTime.fromMillisecondsSinceEpoch(savedCooldownMs);
      final maxAllowedUntil = now.add(maxCooldownDuration);
      if (parsedUntil.isAfter(now)) {
        _cooldownUntil = parsedUntil.isAfter(maxAllowedUntil)
            ? maxAllowedUntil
            : parsedUntil;
        _lockedOut = true;
      } else {
        _cooldownUntil = null;
        _lockedOut = _lockoutRounds > 0;
      }
    } else {
      _cooldownUntil = null;
      _lockedOut = _lockoutRounds > 0;
    }
    _isLocked = true;
  }

  Future<void> _persistConfigAsync() async {
    final store = _preferencesStore;
    if (store == null) return;
    if (_isEnabled && hasPin) {
      await store.writeAppLockConfig(
        AppLockConfig(
          isEnabled: true,
          pinHash: _pinHash,
          biometricEnabled: _biometricEnabled,
          inactivityTimeoutSeconds: _inactivityTimeout.inSeconds,
          failedAttempts: _failedAttempts,
          lockoutRounds: _lockoutRounds,
          cooldownUntilEpochMs: _cooldownUntil?.millisecondsSinceEpoch,
        ),
      );
    } else if (!_pinConfigCorrupted) {
      await store.writeAppLockConfig(null);
    }
  }

  void _persistConfig() {
    unawaited(_persistConfigAsync());
  }

  Future<void> _refreshPinRequiredForVault() async {
    try {
      _pinRequiredForVault = (await isPinRequiredForVault?.call()) ?? false;
    } catch (_) {
      _pinRequiredForVault = true;
    }
  }

  /// Checks biometric hardware capability and locks on cold start if enabled.
  Future<void> initialize() async {
    try {
      _biometricAvailable = await _biometricAuthenticator.isAvailable();
    } catch (_) {
      _biometricAvailable = false;
    }
    if (_disposed) return;
    await _refreshPinRequiredForVault();
    if (_disposed) return;
    if (_isEnabled && (hasPin || _pinConfigCorrupted)) {
      _isLocked = true;
    }
    _safeNotifyListeners();
  }

  /// Forces a fail-closed locked state when a PIN-wrapped vault key exists on
  /// disk but `AppLockConfig` is missing or unreadable (e.g. corrupt
  /// `preferences.json`), preventing silent bypass into an unlocked app.
  void forceLockForCorruptedConfig() {
    cancelPendingBiometric();
    _clearExternalActivities();
    _unlockEpoch++;
    _isEnabled = true;
    _isLocked = true;
    _lockedOut = true;
    _pinConfigCorrupted = true;
    _pinRequiredForVault = true;
    _biometricEnabled = false;
    _pinHash = null;
    _unlockErrorNotice = null;
    notifyListeners();
  }

  /// Re-locks the app fail-closed when vault key unwrapping fails after the
  /// PIN hash matched (for example, corrupted, missing, or desynchronized
  /// `wrapped_dek.enc`).
  void forceLockAfterUnlockFailure({String? notice, int? expectedEpoch}) {
    if (_disposed || !_isEnabled || !hasPin) return;
    if (expectedEpoch != null && expectedEpoch != _unlockEpoch) return;
    cancelPendingBiometric();
    _clearExternalActivities();
    _unlockEpoch++;
    _isLocked = true;
    _pinRequiredForVault = true;
    _unlockErrorNotice =
        notice ??
        'Não foi possível destravar o cofre local protegido por PIN. '
            'O app foi mantido bloqueado por segurança.';
    onLocked?.call();
    _safeNotifyListeners();
  }

  void clearUnlockErrorNotice() {
    if (_unlockErrorNotice == null) return;
    _unlockErrorNotice = null;
    _safeNotifyListeners();
  }

  /// Validates and configures a 6-digit PIN hashed with a fresh random salt.
  Future<void> configurePin(
    String pin, {
    bool enableBiometric = false,
  }) async {
    if (!isValidPinFormat(pin)) {
      throw ArgumentError('O PIN precisa ter exatamente $pinLength dígitos.');
    }
    try {
      _biometricAvailable = await _biometricAuthenticator.isAvailable();
    } catch (_) {
      _biometricAvailable = false;
    }
    if (_disposed) return;
    _unlockEpoch++;
    _pinHash = _hashPin(pin);
    _isEnabled = true;
    _biometricEnabled = enableBiometric && _biometricAvailable;
    _failedAttempts = 0;
    _lockoutRounds = 0;
    _cooldownUntil = null;
    _lockedOut = false;
    _pinConfigCorrupted = false;
    _pinRequiredForVault = false;
    _unlockErrorNotice = null;
    _isLocked = false;
    _backgroundedAt = null;
    _clearExternalActivities();
    await _persistConfigAsync();
    await onPinConfigured?.call(pin);
    _safeNotifyListeners();
  }

  /// Disables app lock and clears stored PIN hash after unwrapping vault key.
  Future<void> disableLock() async {
    cancelPendingBiometric();
    _clearExternalActivities();
    await onLockDisabled?.call();
    if (_disposed) return;
    _unlockEpoch++;
    _isEnabled = false;
    _isLocked = false;
    _biometricEnabled = false;
    _pinHash = null;
    _failedAttempts = 0;
    _lockoutRounds = 0;
    _cooldownUntil = null;
    _lockedOut = false;
    _pinConfigCorrupted = false;
    _pinRequiredForVault = false;
    _unlockErrorNotice = null;
    _backgroundedAt = null;
    _clearExternalActivities();
    await _persistConfigAsync();
    _safeNotifyListeners();
  }

  /// Clears lock state and persisted config without invoking [onLockDisabled].
  /// Used on explicit logout or full vault wipe so an unwrapped device key is
  /// never transiently written to disk.
  Future<void> resetAndDisable() async {
    cancelPendingBiometric();
    _clearExternalActivities();
    _unlockEpoch++;
    _isEnabled = false;
    _isLocked = false;
    _biometricEnabled = false;
    _pinHash = null;
    _failedAttempts = 0;
    _lockoutRounds = 0;
    _cooldownUntil = null;
    _lockedOut = false;
    _pinConfigCorrupted = false;
    _pinRequiredForVault = false;
    _unlockErrorNotice = null;
    _backgroundedAt = null;
    await _preferencesStore?.writeAppLockConfig(null);
    _safeNotifyListeners();
  }

  void setInactivityTimeout(Duration timeout) {
    if (timeout <= Duration.zero) return;
    _inactivityTimeout = timeout;
    _persistConfig();
    notifyListeners();
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    try {
      _biometricAvailable = await _biometricAuthenticator.isAvailable();
    } catch (_) {
      _biometricAvailable = false;
    }
    if (_disposed) return;
    _biometricEnabled = enabled && _biometricAvailable;
    if (!_biometricEnabled) {
      cancelPendingBiometric();
    }
    await _persistConfigAsync();
    _safeNotifyListeners();
  }

  /// Aborts any active biometric prompt so stale OS callbacks are ignored.
  void cancelPendingBiometric() {
    _biometricRequestId++;
    final auth = _biometricAuthenticator;
    if (auth is CancellableBiometricAuthenticator) {
      auth.cancel();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _unlockEpoch++;
    _clearExternalActivities();
    cancelPendingBiometric();
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void lockNow() {
    if (!_isEnabled || (!hasPin && !_pinConfigCorrupted)) return;
    cancelPendingBiometric();
    _clearExternalActivities();
    _backgroundedAt = null;
    _unlockEpoch++;
    _isLocked = true;
    _lockedOut = false;
    onLocked?.call();
    unawaited(_refreshPinRequiredForVault().then((_) => _safeNotifyListeners()));
    notifyListeners();
  }

  void clearLockoutNotice() {
    if (!_lockedOut) return;
    _lockedOut = false;
    notifyListeners();
  }

  /// Tracks background/foreground transitions to lock automatically once
  /// [inactivityTimeout] has elapsed (RNF-10, RF-04).
  void handleLifecycleState(AppLifecycleState state) {
    if (!_isEnabled || (!hasPin && !_pinConfigCorrupted)) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        final now = _clock();
        _pruneExpiredExternalActivities(now);
        if (_backgroundedAt == null) {
          _backgroundedAt = now;
          final activeMaxExpiry = _maxActiveExpiry();
          final launchStart = _launchGraceStartExpiresAt;
          final launchFlowExpiry = _launchGraceFlowExpiresAt;
          if (activeMaxExpiry != null) {
            _backgroundedDuringExternalActivity = true;
            _backgroundedForRetainedLaunch = false;
            _backgroundedExternalExpiresAt =
                (launchFlowExpiry != null &&
                    launchStart != null &&
                    now.isBefore(launchStart) &&
                    launchFlowExpiry.isAfter(activeMaxExpiry))
                ? launchFlowExpiry
                : activeMaxExpiry;
            if (launchStart != null && now.isBefore(launchStart)) {
              _backgroundedForRetainedLaunch = true;
              _launchGraceStartExpiresAt = null;
              _launchGraceFlowExpiresAt = null;
            }
          } else if (launchStart != null &&
              launchFlowExpiry != null &&
              now.isBefore(launchStart)) {
            _backgroundedDuringExternalActivity = true;
            _backgroundedForRetainedLaunch = true;
            _backgroundedExternalExpiresAt = launchFlowExpiry;
            _launchGraceStartExpiresAt = null;
            _launchGraceFlowExpiresAt = null;
          } else {
            _backgroundedDuringExternalActivity = false;
            _backgroundedForRetainedLaunch = false;
            _backgroundedExternalExpiresAt = null;
            _returnGraceExpiresAt = null;
          }
        }
      case AppLifecycleState.resumed:
        final now = _clock();
        _pruneExpiredExternalActivities(now);
        final since = _backgroundedAt;
        final wasExternal = _backgroundedDuringExternalActivity;
        final retainedLaunch = _backgroundedForRetainedLaunch;
        final externalExpiresAt = _backgroundedExternalExpiresAt;
        final returnGrace = _returnGraceExpiresAt;
        final hasValidActiveToken = _activeExternalActivities.isNotEmpty;
        final hasValidReturnGrace =
            returnGrace != null && now.isBefore(returnGrace);
        _backgroundedAt = null;
        _backgroundedDuringExternalActivity = false;
        _backgroundedForRetainedLaunch = false;
        _backgroundedExternalExpiresAt = null;
        _returnGraceExpiresAt = null;
        _launchGraceStartExpiresAt = null;
        _launchGraceFlowExpiresAt = null;
        if (since == null) return;
        final elapsed = now.difference(since);
        final withinExternalWindow =
            wasExternal &&
            externalExpiresAt != null &&
            now.isBefore(externalExpiresAt) &&
            !elapsed.isNegative &&
            elapsed < maxExternalActivityDurationCeiling &&
            (hasValidActiveToken || hasValidReturnGrace || retainedLaunch);
        if (!withinExternalWindow && elapsed >= _inactivityTimeout) {
          cancelPendingBiometric();
          _clearExternalActivities();
          _isLocked = true;
          onLocked?.call();
          unawaited(
            _refreshPinRequiredForVault().then((_) => _safeNotifyListeners()),
          );
          notifyListeners();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Attempts to unlock with [pin].
  ///
  /// - In server mode (RF-04): after [maxFailedAttempts] consecutive failures,
  ///   clears the session & offline cache via [onLockoutSessionCleared] and
  ///   forces full re-login.
  /// - In local-only device mode (ADR-030): after [maxFailedAttempts] failures,
  ///   keeps the app locked with DEK evicted from RAM and enforces a progressive
  ///   cooldown (30s, 60s, 120s, 240s, 480s) without destroying the user's only
  ///   copy of encrypted local data.
  bool verifyPin(String pin) {
    final stored = _pinHash;
    if (_pinConfigCorrupted || stored == null || !isValidPinFormat(pin)) {
      return false;
    }
    if (isInCooldown) {
      notifyListeners();
      return false;
    }

    if (_matchesHash(pin, stored)) {
      cancelPendingBiometric();
      _clearExternalActivities();
      _unlockEpoch++;
      _failedAttempts = 0;
      _lockoutRounds = 0;
      _cooldownUntil = null;
      _isLocked = false;
      _lockedOut = false;
      _pinRequiredForVault = false;
      _unlockErrorNotice = null;
      // Transparently upgrade legacy unversioned hashes to versioned PBKDF2.
      if (!stored.startsWith('v1:')) {
        _pinHash = _hashPin(pin);
      }
      _persistConfig();
      onPinUnlocked?.call(pin);
      notifyListeners();
      return true;
    }

    _failedAttempts++;
    if (_failedAttempts >= maxFailedAttempts) {
      cancelPendingBiometric();
      _clearExternalActivities();
      final localOnly = isLocalOnlyMode?.call() ?? false;
      if (localOnly) {
        _lockedOut = true;
        _isLocked = true;
        _failedAttempts = 0;
        _lockoutRounds++;
        final exponent = (_lockoutRounds - 1).clamp(0, 4);
        final cooldownSeconds = 30 * (1 << exponent);
        _cooldownUntil = _clock().add(Duration(seconds: cooldownSeconds));
        _persistConfig();
        onLocked?.call();
        notifyListeners();
        return false;
      }

      _lockedOut = true;
      _isLocked = false;
      _isEnabled = false;
      _biometricEnabled = false;
      _pinHash = null;
      _failedAttempts = 0;
      _lockoutRounds = 0;
      _cooldownUntil = null;
      _pinRequiredForVault = false;
      _backgroundedAt = null;
      _persistConfig();
      onLockoutSessionCleared?.call();
      notifyListeners();
      return false;
    }

    _persistConfig();
    notifyListeners();
    return false;
  }

  /// Verifies [pin] and awaits [onPinUnlockAsync] BEFORE exposing unlocked
  /// screens, keeping [isLocked] `true` if vault unwrapping fails or throws.
  Future<bool> verifyPinAsync(String pin) async {
    final stored = _pinHash;
    if (_disposed ||
        _pinConfigCorrupted ||
        stored == null ||
        !isValidPinFormat(pin)) {
      return false;
    }
    if (isInCooldown) {
      notifyListeners();
      return false;
    }
    final asyncUnlock = onPinUnlockAsync;
    if (asyncUnlock == null) {
      return verifyPin(pin);
    }
    if (_matchesHash(pin, stored)) {
      cancelPendingBiometric();
      final attemptEpoch = ++_unlockEpoch;
      bool unlocked;
      try {
        unlocked = await asyncUnlock(pin);
      } catch (_) {
        unlocked = false;
      }
      if (_disposed || !_isEnabled || !hasPin || attemptEpoch != _unlockEpoch) {
        return false;
      }
      if (!unlocked) {
        _isLocked = true;
        _pinRequiredForVault = true;
        _unlockErrorNotice ??=
            'Não foi possível destravar o cofre local protegido por PIN. '
            'O app foi mantido bloqueado por segurança.';
        onLocked?.call();
        _safeNotifyListeners();
        return false;
      }
      _failedAttempts = 0;
      _lockoutRounds = 0;
      _cooldownUntil = null;
      _isLocked = false;
      _lockedOut = false;
      _pinRequiredForVault = false;
      _unlockErrorNotice = null;
      _clearExternalActivities();
      if (!stored.startsWith('v1:')) {
        _pinHash = _hashPin(pin);
      }
      await _persistConfigAsync();
      if (_disposed || attemptEpoch != _unlockEpoch) {
        return false;
      }
      _safeNotifyListeners();
      return true;
    }
    return verifyPin(pin);
  }

  /// Attempts biometric unlock; any non-success outcome (or a locked PIN-wrapped
  /// vault key on cold start) leaves the screen locked so the user falls back
  /// smoothly to PIN entry.
  Future<BiometricAuthResult> tryBiometricUnlock() async {
    if (_disposed) return BiometricAuthResult.cancelled;
    if (!_isLocked) return BiometricAuthResult.authenticated;
    if (_pinConfigCorrupted) {
      _safeNotifyListeners();
      return BiometricAuthResult.unavailable;
    }
    if (isInCooldown) {
      _safeNotifyListeners();
      return BiometricAuthResult.failed;
    }
    final requestId = ++_biometricRequestId;
    await _refreshPinRequiredForVault();
    if (_disposed || requestId != _biometricRequestId || !_isLocked) {
      return BiometricAuthResult.cancelled;
    }
    if (_pinRequiredForVault) {
      _safeNotifyListeners();
      return BiometricAuthResult.unavailable;
    }
    try {
      _biometricAvailable = await _biometricAuthenticator.isAvailable();
    } catch (_) {
      _biometricAvailable = false;
    }
    if (_disposed || requestId != _biometricRequestId || !_isLocked) {
      return BiometricAuthResult.cancelled;
    }
    if (!_biometricEnabled || !_biometricAvailable) {
      _safeNotifyListeners();
      return BiometricAuthResult.unavailable;
    }
    final BiometricAuthResult result;
    try {
      result = await _biometricAuthenticator.authenticate(
        localizedReason: 'Desbloqueie o GranaPaCá para acessar suas finanças',
      );
    } catch (_) {
      return BiometricAuthResult.failed;
    }
    if (_disposed || requestId != _biometricRequestId || !_isLocked) {
      return BiometricAuthResult.cancelled;
    }
    if (result == BiometricAuthResult.authenticated) {
      if (_pinConfigCorrupted || !_biometricEnabled) {
        _safeNotifyListeners();
        return BiometricAuthResult.unavailable;
      }
      if (isInCooldown) {
        _safeNotifyListeners();
        return BiometricAuthResult.failed;
      }
      await _refreshPinRequiredForVault();
      if (_disposed || requestId != _biometricRequestId || !_isLocked) {
        return BiometricAuthResult.cancelled;
      }
      if (_pinRequiredForVault) {
        _safeNotifyListeners();
        return BiometricAuthResult.unavailable;
      }
      _failedAttempts = 0;
      _lockoutRounds = 0;
      _cooldownUntil = null;
      _isLocked = false;
      _lockedOut = false;
      _unlockErrorNotice = null;
      _clearExternalActivities();
      await _persistConfigAsync();
      if (_disposed || requestId != _biometricRequestId) {
        return BiometricAuthResult.cancelled;
      }
      onBiometricUnlocked?.call();
      _safeNotifyListeners();
    }
    return result;
  }

  static bool isValidPinFormat(String pin) =>
      pin.length == pinLength && RegExp(r'^\d{6}$').hasMatch(pin);

  String _hashPin(String pin) {
    final salt = PureCrypto.randomBytes(16);
    final pinBytes = Uint8List.fromList(utf8.encode(pin));
    Uint8List? derived;
    try {
      derived = PureCrypto.pbkdf2Sha256(
        password: pinBytes,
        salt: salt,
        iterations: _hashIterations,
      );
      return 'v1:$_hashIterations:${base64Encode(salt)}:${base64Encode(derived)}';
    } finally {
      PureCrypto.zeroBytes(pinBytes);
      PureCrypto.zeroBytes(derived);
    }
  }

  bool _matchesHash(String pin, String encoded) {
    final parts = encoded.split(':');
    final pinBytes = Uint8List.fromList(utf8.encode(pin));
    try {
      if (parts.length == 4 && parts[0] == 'v1') {
        final iterations = int.tryParse(parts[1]);
        if (iterations == null || iterations < 1) return false;
        final salt = Uint8List.fromList(base64Decode(parts[2]));
        final expected = Uint8List.fromList(base64Decode(parts[3]));
        Uint8List? computed;
        try {
          computed = PureCrypto.pbkdf2Sha256(
            password: pinBytes,
            salt: salt,
            iterations: iterations,
          );
          return PureCrypto.constantTimeEquals(computed, expected);
        } finally {
          PureCrypto.zeroBytes(computed);
          PureCrypto.zeroBytes(expected);
        }
      }

      if (parts.length == 2) {
        final salt = Uint8List.fromList(base64Decode(parts[0]));
        final expected = Uint8List.fromList(base64Decode(parts[1]));
        try {
          final candidates = <int>{_hashIterations, _legacyHashIterations};
          for (final iter in candidates) {
            Uint8List? computed;
            try {
              computed = PureCrypto.pbkdf2Sha256(
                password: pinBytes,
                salt: salt,
                iterations: iter,
              );
              if (PureCrypto.constantTimeEquals(computed, expected)) {
                return true;
              }
            } finally {
              PureCrypto.zeroBytes(computed);
            }
          }
          return false;
        } finally {
          PureCrypto.zeroBytes(expected);
        }
      }

      return false;
    } catch (_) {
      return false;
    } finally {
      PureCrypto.zeroBytes(pinBytes);
    }
  }
}
