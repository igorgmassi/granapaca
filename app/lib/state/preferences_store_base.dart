import 'package:material_ui/material_ui.dart';

/// Visual style for the centerpiece "+" quick-actions button on the mobile
/// floating navigation dock.
enum DockActionStyle {
  /// Flush pearl-ivory orb nested cleanly inside the Liquid Glass pill.
  integratedPearl,

  /// Elevated Flame Orange orb protruding slightly above the dock with a
  /// sculpted cutout ring (classic centerpiece style).
  elevatedFlame,
}

/// Persisted non-secret metadata for local App Lock (RF-04).
///
/// Stores ONLY the salted PBKDF2 hash (`v1:<iter>:<salt>:<hash>` or legacy
/// `salt:hash`), never the plaintext PIN.
class AppLockConfig {
  const AppLockConfig({
    required this.isEnabled,
    this.pinHash,
    this.biometricEnabled = false,
    this.inactivityTimeoutSeconds = 120,
    this.failedAttempts = 0,
    this.lockoutRounds = 0,
    this.cooldownUntilEpochMs,
  });

  final bool isEnabled;
  final String? pinHash;
  final bool biometricEnabled;
  final int inactivityTimeoutSeconds;
  final int failedAttempts;
  final int lockoutRounds;
  final int? cooldownUntilEpochMs;

  factory AppLockConfig.fromJson(Map<String, dynamic> json) => AppLockConfig(
    isEnabled: (json['isEnabled'] as bool?) ?? false,
    pinHash: json['pinHash'] as String?,
    biometricEnabled: (json['biometricEnabled'] as bool?) ?? false,
    inactivityTimeoutSeconds:
        (json['inactivityTimeoutSeconds'] as num?)?.toInt() ?? 120,
    failedAttempts: ((json['failedAttempts'] as num?)?.toInt() ?? 0).clamp(
      0,
      1000,
    ),
    lockoutRounds: ((json['lockoutRounds'] as num?)?.toInt() ?? 0).clamp(
      0,
      1000,
    ),
    cooldownUntilEpochMs: (json['cooldownUntilEpochMs'] as num?)?.toInt(),
  );

  Map<String, dynamic> toJson() => {
    'isEnabled': isEnabled,
    'pinHash': pinHash,
    'biometricEnabled': biometricEnabled,
    'inactivityTimeoutSeconds': inactivityTimeoutSeconds,
    'failedAttempts': failedAttempts,
    'lockoutRounds': lockoutRounds,
    if (cooldownUntilEpochMs != null)
      'cooldownUntilEpochMs': cooldownUntilEpochMs,
  };
}

/// Persistence contract for lightweight UI preferences (RF-01, RF-04, RF-05).
abstract class PreferencesStore {
  /// Whether the underlying preference file existed but failed to parse.
  bool get hasLoadError => false;

  bool readHideValues();
  Future<void> writeHideValues(bool value);

  ThemeMode readThemeMode();
  Future<void> writeThemeMode(ThemeMode mode);

  String? readServerUrl();
  Future<void> writeServerUrl(String? url);

  AppLockConfig? readAppLockConfig();
  Future<void> writeAppLockConfig(AppLockConfig? config);

  bool readHasActiveServerProfile();
  Future<void> writeHasActiveServerProfile(bool value);

  String? readAppMode();
  Future<void> writeAppMode(String? mode);

  bool readFloatingPacocaEnabled();
  Future<void> writeFloatingPacocaEnabled(bool value);

  DockActionStyle readDockActionStyle();
  Future<void> writeDockActionStyle(DockActionStyle style);

  bool readDockCompactIcons();
  Future<void> writeDockCompactIcons(bool value);

  bool readAmbientGlowEnabled();
  Future<void> writeAmbientGlowEnabled(bool value);

  bool readReduceAnimations();
  Future<void> writeReduceAnimations(bool value);
}

/// In-memory store used on web and for deterministic restart tests.
class InMemoryPreferencesStore implements PreferencesStore {
  InMemoryPreferencesStore({
    this._hideValues = false,
    this._themeMode = ThemeMode.system,
    this._serverUrl,
    this._appLockConfig,
    this._hasActiveServerProfile = false,
    this._appMode,
    this._floatingPacocaEnabled = true,
    this._dockActionStyle = DockActionStyle.integratedPearl,
    this._dockCompactIcons = false,
    this._ambientGlowEnabled = true,
    this._reduceAnimations = false,
  });

  bool _hideValues;
  ThemeMode _themeMode;
  String? _serverUrl;
  AppLockConfig? _appLockConfig;
  bool _hasActiveServerProfile;
  String? _appMode;
  bool _floatingPacocaEnabled;
  DockActionStyle _dockActionStyle;
  bool _dockCompactIcons;
  bool _ambientGlowEnabled;
  bool _reduceAnimations;

  @override
  bool get hasLoadError => false;

  @override
  bool readHideValues() => _hideValues;

  @override
  Future<void> writeHideValues(bool value) async {
    _hideValues = value;
  }

  @override
  ThemeMode readThemeMode() => _themeMode;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {
    _themeMode = mode;
  }

  @override
  String? readServerUrl() => _serverUrl;

  @override
  Future<void> writeServerUrl(String? url) async {
    _serverUrl = url;
  }

  @override
  AppLockConfig? readAppLockConfig() => _appLockConfig;

  @override
  Future<void> writeAppLockConfig(AppLockConfig? config) async {
    _appLockConfig = config;
  }

  @override
  bool readHasActiveServerProfile() => _hasActiveServerProfile;

  @override
  Future<void> writeHasActiveServerProfile(bool value) async {
    _hasActiveServerProfile = value;
  }

  @override
  String? readAppMode() => _appMode;

  @override
  Future<void> writeAppMode(String? mode) async {
    _appMode = mode;
  }

  @override
  bool readFloatingPacocaEnabled() => _floatingPacocaEnabled;

  @override
  Future<void> writeFloatingPacocaEnabled(bool value) async {
    _floatingPacocaEnabled = value;
  }

  @override
  DockActionStyle readDockActionStyle() => _dockActionStyle;

  @override
  Future<void> writeDockActionStyle(DockActionStyle style) async {
    _dockActionStyle = style;
  }

  @override
  bool readDockCompactIcons() => _dockCompactIcons;

  @override
  Future<void> writeDockCompactIcons(bool value) async {
    _dockCompactIcons = value;
  }

  @override
  bool readAmbientGlowEnabled() => _ambientGlowEnabled;

  @override
  Future<void> writeAmbientGlowEnabled(bool value) async {
    _ambientGlowEnabled = value;
  }

  @override
  bool readReduceAnimations() => _reduceAnimations;

  @override
  Future<void> writeReduceAnimations(bool value) async {
    _reduceAnimations = value;
  }
}
