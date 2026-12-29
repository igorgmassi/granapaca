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

abstract interface class AppLockConfigStore {
  AppLockConfig? readAppLockConfig();
  Future<void> writeAppLockConfig(AppLockConfig? config);
}
