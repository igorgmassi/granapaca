/// Immutable build metadata exposed from `--dart-define` values with safe
/// fallbacks so update checks never crash on local or unconfigured builds.
class AppBuildInfo {
  const AppBuildInfo({
    this.version = defaultVersion,
    this.buildNumber = defaultBuildNumber,
    this.commitSha = defaultCommitSha,
  });

  /// Creates build metadata from compile-time `--dart-define` flags:
  /// `APP_VERSION`, `APP_BUILD_NUMBER`, and `APP_COMMIT_SHA`.
  factory AppBuildInfo.fromEnvironment() => AppBuildInfo.fromRaw(
    rawVersion: _envVersion,
    rawBuildNumber: _envBuildNumber,
    rawCommitSha: _envCommitSha,
  );

  /// Parses raw metadata strings with safe normalization and fallback defaults.
  factory AppBuildInfo.fromRaw({
    String? rawVersion,
    String? rawBuildNumber,
    String? rawCommitSha,
  }) {
    return AppBuildInfo(
      version: normalizeVersion(rawVersion),
      buildNumber: normalizeBuildNumber(rawBuildNumber),
      commitSha: normalizeCommitSha(rawCommitSha),
    );
  }

  static const String _envVersion = String.fromEnvironment('APP_VERSION');
  static const String _envBuildNumber = String.fromEnvironment(
    'APP_BUILD_NUMBER',
  );
  static const String _envCommitSha = String.fromEnvironment('APP_COMMIT_SHA');

  static const String defaultVersion = '1.0.0';
  static const int defaultBuildNumber = 1;
  static const String defaultCommitSha = 'dev';

  static final RegExp _hexShaPattern = RegExp(r'^[0-9a-f]{7,40}$');
  static final RegExp _semverCorePattern = RegExp(
    r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$',
  );

  /// Normalized semantic version string without a leading `v`.
  final String version;

  /// Positive build number matching `pubspec.yaml` / CI build metadata.
  final int buildNumber;

  /// Normalized lowercase commit SHA, or [defaultCommitSha] when unavailable.
  final String commitSha;

  /// Whether [commitSha] looks like a valid 7..40-character hexadecimal hash.
  bool get hasKnownCommitSha => isValidCommitSha(commitSha);

  /// Short (7-character) commit hash for compact UI display, or empty when
  /// [hasKnownCommitSha] is false.
  String get shortCommitSha {
    if (!hasKnownCommitSha) return '';
    return commitSha.length > 7 ? commitSha.substring(0, 7) : commitSha;
  }

  /// Human-friendly build label such as `v1.0.0+1` or `v1.0.0+1 (abc1234)`.
  String get displayLabel {
    final base = 'v$version+$buildNumber';
    final shortSha = shortCommitSha;
    return shortSha.isEmpty ? base : '$base ($shortSha)';
  }

  /// Returns whether [value] is a valid 7..40-character hexadecimal commit hash.
  static bool isValidCommitSha(String value) =>
      _hexShaPattern.hasMatch(value.trim().toLowerCase());

  /// Normalizes a version string, falling back to [defaultVersion] if empty or
  /// malformed.
  static String normalizeVersion(String? raw) {
    final cleaned = _stripLeadingV((raw ?? '').trim());
    if (cleaned.isEmpty || !_semverCorePattern.hasMatch(cleaned)) {
      return defaultVersion;
    }
    final plusIndex = cleaned.indexOf('+');
    return plusIndex >= 0 ? cleaned.substring(0, plusIndex) : cleaned;
  }

  /// Normalizes a build number string, falling back to [defaultBuildNumber] if
  /// missing, non-numeric, or non-positive.
  static int normalizeBuildNumber(String? raw) {
    final parsed = int.tryParse((raw ?? '').trim());
    if (parsed == null || parsed <= 0) {
      return defaultBuildNumber;
    }
    return parsed;
  }

  /// Normalizes a commit SHA string, falling back to [defaultCommitSha] if
  /// missing or not a valid hexadecimal hash.
  static String normalizeCommitSha(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (!isValidCommitSha(normalized)) {
      return defaultCommitSha;
    }
    return normalized;
  }

  /// Checks whether two commit hashes represent the same commit, supporting
  /// prefix comparison when one side is abbreviated (minimum 7 hex characters).
  static bool isSameCommitSha(String first, String second) {
    final a = first.trim().toLowerCase();
    final b = second.trim().toLowerCase();
    if (!isValidCommitSha(a) || !isValidCommitSha(b)) return false;
    return a == b || a.startsWith(b) || b.startsWith(a);
  }

  static String _stripLeadingV(String value) {
    if (value.startsWith('v') || value.startsWith('V')) {
      return value.substring(1);
    }
    return value;
  }
}
