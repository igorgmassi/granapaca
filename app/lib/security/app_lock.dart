import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../state/preferences_store_base.dart';
import '../storage/pure_crypto.dart';

/// Outcome of an OS biometric unlock prompt.
enum BiometricAuthResult { authenticated, cancelled, unavailable, failed }

/// Injectable biometric verification contract so native OS authenticators and
/// deterministic tests share the exact same interface without third-party
/// native plugins (RF-04).
abstract class BiometricAuthenticator {
  Future<bool> isAvailable();

  Future<BiometricAuthResult> authenticate({required String localizedReason});
}

/// Safe cross-platform default when device biometrics are unavailable.
class UnavailableBiometricAuthenticator implements BiometricAuthenticator {
  const UnavailableBiometricAuthenticator();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<BiometricAuthResult> authenticate({
    required String localizedReason,
  }) async => BiometricAuthResult.unavailable;
}

/// Manages local app lock state: 6-digit PIN (stored ONLY as salted
/// PBKDF2-HMAC-SHA256 hash), optional biometric hook with automatic fallback
/// to PIN, inactivity timeout (default 2 minutes per RNF-10), and 5-attempt
/// lockout that clears the active session (RF-04).
class AppLockController extends ChangeNotifier {
  AppLockController({
    BiometricAuthenticator? biometricAuthenticator,
    PreferencesStore? preferencesStore,
    DateTime Function()? clock,
    this.onLockoutSessionCleared,
    this.onPinConfigured,
    this.onPinUnlocked,
    this.onBiometricUnlocked,
    this.onLockDisabled,
    this.onLocked,
    this.isLocalOnlyMode,
    this.isPinRequiredForVault,
    Duration inactivityTimeout = defaultInactivityTimeout,
    int hashIterations = defaultHashIterations,
  }) : _biometricAuthenticator =
           biometricAuthenticator ?? const UnavailableBiometricAuthenticator(),
       _preferencesStore = preferencesStore,
       _clock = clock ?? DateTime.now,
       _inactivityTimeout = inactivityTimeout,
       _hashIterations = hashIterations {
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
  static const int defaultHashIterations = PureCrypto.defaultPbkdf2Iterations;
  static const int _legacyHashIterations = 5000;

  final BiometricAuthenticator _biometricAuthenticator;
  PreferencesStore? _preferencesStore;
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
  Duration _inactivityTimeout;
  String? _pinHash;
  int _failedAttempts = 0;
  int _lockoutRounds = 0;
  DateTime? _cooldownUntil;
  DateTime? _backgroundedAt;

  bool get isEnabled => _isEnabled;
  bool get isLocked => _isLocked;
  bool get hasPin => _pinHash != null && _pinHash!.isNotEmpty;
  bool get biometricEnabled => _biometricEnabled;
  bool get biometricAvailable => _biometricAvailable;
  bool get requiresPinToUnlock => _pinRequiredForVault;
  bool get pinConfigCorrupted => _pinConfigCorrupted;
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

  /// Exposed for security audits/tests verifying that only a salted hash is
  /// ever held in memory or persisted — never the plaintext PIN.
  String? get storedPinHash => _pinHash;

  /// Attaches a [PreferencesStore] after construction (if not already bound)
  /// and restores any persisted lock configuration on cold start.
  void attachPreferencesStore(PreferencesStore store) {
    if (_preferencesStore != null) return;
    _preferencesStore = store;
    if (!_isEnabled && !hasPin) {
      _loadFromPreferences(store);
    }
  }

  void _loadFromPreferences(PreferencesStore store) {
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
    await _refreshPinRequiredForVault();
    if (_isEnabled && (hasPin || _pinConfigCorrupted)) {
      _isLocked = true;
    }
    notifyListeners();
  }

  /// Forces a fail-closed locked state when a PIN-wrapped vault key exists on
  /// disk but `AppLockConfig` is missing or unreadable (e.g. corrupt
  /// `preferences.json`), preventing silent bypass into an unlocked app.
  void forceLockForCorruptedConfig() {
    _isEnabled = true;
    _isLocked = true;
    _lockedOut = true;
    _pinConfigCorrupted = true;
    _pinRequiredForVault = true;
    _biometricEnabled = false;
    _pinHash = null;
    notifyListeners();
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
    _pinHash = _hashPin(pin);
    _isEnabled = true;
    _biometricEnabled = enableBiometric && _biometricAvailable;
    _failedAttempts = 0;
    _lockoutRounds = 0;
    _cooldownUntil = null;
    _lockedOut = false;
    _pinConfigCorrupted = false;
    _pinRequiredForVault = false;
    _isLocked = false;
    _backgroundedAt = null;
    await _persistConfigAsync();
    await onPinConfigured?.call(pin);
    notifyListeners();
  }

  /// Disables app lock and clears stored PIN hash after unwrapping vault key.
  Future<void> disableLock() async {
    await onLockDisabled?.call();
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
    _backgroundedAt = null;
    await _persistConfigAsync();
    notifyListeners();
  }

  /// Clears lock state and persisted config without invoking [onLockDisabled].
  /// Used on explicit logout or full vault wipe so an unwrapped device key is
  /// never transiently written to disk.
  Future<void> resetAndDisable() async {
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
    _backgroundedAt = null;
    await _preferencesStore?.writeAppLockConfig(null);
    notifyListeners();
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
    _biometricEnabled = enabled && _biometricAvailable;
    await _persistConfigAsync();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void lockNow() {
    if (!_isEnabled || (!hasPin && !_pinConfigCorrupted)) return;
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
        _backgroundedAt ??= _clock();
      case AppLifecycleState.resumed:
        final since = _backgroundedAt;
        _backgroundedAt = null;
        if (since != null && _clock().difference(since) >= _inactivityTimeout) {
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
      _failedAttempts = 0;
      _lockoutRounds = 0;
      _cooldownUntil = null;
      _isLocked = false;
      _lockedOut = false;
      _pinRequiredForVault = false;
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

  /// Attempts biometric unlock; any non-success outcome (or a locked PIN-wrapped
  /// vault key on cold start) leaves the screen locked so the user falls back
  /// smoothly to PIN entry.
  Future<BiometricAuthResult> tryBiometricUnlock() async {
    if (!_isLocked) return BiometricAuthResult.authenticated;
    if (_pinConfigCorrupted) {
      notifyListeners();
      return BiometricAuthResult.unavailable;
    }
    if (isInCooldown) {
      notifyListeners();
      return BiometricAuthResult.failed;
    }
    await _refreshPinRequiredForVault();
    if (_pinRequiredForVault) {
      notifyListeners();
      return BiometricAuthResult.unavailable;
    }
    try {
      _biometricAvailable = await _biometricAuthenticator.isAvailable();
    } catch (_) {
      _biometricAvailable = false;
    }
    if (!_biometricEnabled || !_biometricAvailable) {
      notifyListeners();
      return BiometricAuthResult.unavailable;
    }
    final result = await _biometricAuthenticator.authenticate(
      localizedReason: 'Desbloqueie o GranaPaCá para acessar suas finanças',
    );
    if (result == BiometricAuthResult.authenticated) {
      _failedAttempts = 0;
      _lockoutRounds = 0;
      _cooldownUntil = null;
      _isLocked = false;
      _lockedOut = false;
      await _persistConfigAsync();
      onBiometricUnlocked?.call();
      notifyListeners();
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
