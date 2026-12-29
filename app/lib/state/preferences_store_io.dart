import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'preferences_store_base.dart';

/// File-backed preferences store for desktop and mobile platforms.
class FilePreferencesStore implements PreferencesStore {
  FilePreferencesStore(this.file) {
    _load();
  }

  final File file;
  bool _hideValues = false;
  ThemeMode _themeMode = ThemeMode.system;
  String? _serverUrl;
  AppLockConfig? _appLockConfig;
  bool _hasActiveServerProfile = false;
  String? _appMode;
  bool _loadFailed = false;
  Future<void> _pendingWrite = Future<void>.value();
  bool _floatingPacocaEnabled = true;
  DockActionStyle _dockActionStyle = DockActionStyle.integratedPearl;
  bool _dockCompactIcons = false;
  bool _ambientGlowEnabled = true;
  bool _reduceAnimations = false;
  bool _highContrast = false;
  double _textScaleFactor = 1.0;
  bool _guideTourCompleted = false;
  bool _homeChecklistDismissed = false;
  List<String> _guideChecklistSteps = const [];
  List<String> _guideChecklistSuppressedSteps = const [];
  bool _osRemindersEnabled = false;

  @override
  bool get hasLoadError => _loadFailed;

  /// Waits for any queued atomic write to complete (useful in tests).
  Future<void> flush() => _pendingWrite;

  void _load() {
    try {
      if (!file.existsSync()) return;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) {
        _loadFailed = true;
        return;
      }
      final hide = decoded['hideValues'];
      if (hide is bool) _hideValues = hide;
      final theme = decoded['themeMode'];
      if (theme is String) {
        for (final m in ThemeMode.values) {
          if (m.name == theme) {
            _themeMode = m;
            break;
          }
        }
      }
      final url = decoded['serverUrl'];
      if (url is String && url.trim().isNotEmpty) {
        _serverUrl = url.trim();
      }
      final lockJson = decoded['appLockConfig'];
      if (lockJson is Map<String, dynamic>) {
        _appLockConfig = AppLockConfig.fromJson(lockJson);
      }
      final activeServer = decoded['hasActiveServerProfile'];
      if (activeServer is bool) {
        _hasActiveServerProfile = activeServer;
      }
      final mode = decoded['appMode'];
      if (mode is String && mode.trim().isNotEmpty) {
        _appMode = mode.trim();
      }
      final floatingPacoca = decoded['floatingPacocaEnabled'];
      if (floatingPacoca is bool) {
        _floatingPacocaEnabled = floatingPacoca;
      }
      final dockStyle = decoded['dockActionStyle'];
      if (dockStyle is String) {
        for (final s in DockActionStyle.values) {
          if (s.name == dockStyle) {
            _dockActionStyle = s;
            break;
          }
        }
      }
      final dockCompact = decoded['dockCompactIcons'];
      if (dockCompact is bool) _dockCompactIcons = dockCompact;
      final ambientGlow = decoded['ambientGlowEnabled'];
      if (ambientGlow is bool) _ambientGlowEnabled = ambientGlow;
      final reduceAnim = decoded['reduceAnimations'];
      if (reduceAnim is bool) _reduceAnimations = reduceAnim;
      final highContrast = decoded['highContrast'];
      if (highContrast is bool) _highContrast = highContrast;
      final textScale = decoded['textScaleFactor'];
      if (textScale is num) {
        _textScaleFactor = normalizeTextScaleFactor(textScale.toDouble());
      }
      final tourCompleted = decoded['guideTourCompleted'];
      if (tourCompleted is bool) {
        _guideTourCompleted = tourCompleted;
      }
      final checklistDismissed = decoded['homeChecklistDismissed'];
      if (checklistDismissed is bool) {
        _homeChecklistDismissed = checklistDismissed;
      }
      final checklistSteps = decoded['guideChecklistSteps'];
      if (checklistSteps is List) {
        _guideChecklistSteps = normalizeChecklistStepIds(checklistSteps);
      }
      final suppressedSteps = decoded['guideChecklistSuppressedSteps'];
      if (suppressedSteps is List) {
        _guideChecklistSuppressedSteps = normalizeChecklistStepIds(
          suppressedSteps,
        );
      }
      final osReminders = decoded['osRemindersEnabled'];
      if (osReminders is bool) {
        _osRemindersEnabled = osReminders;
      }
    } catch (_) {
      // Preserve the file on disk and flag load error so startup can fail
      // closed when a PIN-wrapped vault key exists.
      _loadFailed = true;
    }
  }

  Future<void> _chmodIfPosix(String mode, String path) async {
    if (Platform.isWindows) return;
    try {
      await Process.run('chmod', [mode, path]);
    } catch (_) {
      // Best-effort POSIX permission hardening.
    }
  }

  Future<void> _save() {
    final payload = jsonEncode({
      'hideValues': _hideValues,
      'themeMode': _themeMode.name,
      'serverUrl': _serverUrl,
      'appLockConfig': _appLockConfig?.toJson(),
      'hasActiveServerProfile': _hasActiveServerProfile,
      'appMode': _appMode,
      'floatingPacocaEnabled': _floatingPacocaEnabled,
      'dockActionStyle': _dockActionStyle.name,
      'dockCompactIcons': _dockCompactIcons,
      'ambientGlowEnabled': _ambientGlowEnabled,
      'reduceAnimations': _reduceAnimations,
      'highContrast': _highContrast,
      'textScaleFactor': _textScaleFactor,
      'guideTourCompleted': _guideTourCompleted,
      'homeChecklistDismissed': _homeChecklistDismissed,
      'guideChecklistSteps': _guideChecklistSteps,
      'guideChecklistSuppressedSteps': _guideChecklistSuppressedSteps,
      'osRemindersEnabled': _osRemindersEnabled,
    });
    _pendingWrite = _pendingWrite
        .catchError((_) {})
        .then((_) => _writeAtomically(payload));
    return _pendingWrite;
  }

  Future<void> _writeAtomically(String payload) async {
    try {
      await file.parent.create(recursive: true);
      await _chmodIfPosix('700', file.parent.path);
      final tmp = File('${file.path}.tmp');
      await tmp.create(recursive: true);
      await _chmodIfPosix('600', tmp.path);
      await tmp.writeAsString(payload, flush: true);
      await _chmodIfPosix('600', tmp.path);
      await tmp.rename(file.path);
      await _chmodIfPosix('600', file.path);
      _loadFailed = false;
    } catch (_) {
      // Ignore write failures on restricted sandboxes.
    }
  }

  @override
  bool readHideValues() => _hideValues;

  @override
  Future<void> writeHideValues(bool value) async {
    _hideValues = value;
    await _save();
  }

  @override
  ThemeMode readThemeMode() => _themeMode;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _save();
  }

  @override
  String? readServerUrl() => _serverUrl;

  @override
  Future<void> writeServerUrl(String? url) async {
    _serverUrl = (url == null || url.trim().isEmpty) ? null : url.trim();
    await _save();
  }

  @override
  AppLockConfig? readAppLockConfig() => _appLockConfig;

  @override
  Future<void> writeAppLockConfig(AppLockConfig? config) async {
    _appLockConfig = config;
    await _save();
  }

  @override
  bool readHasActiveServerProfile() => _hasActiveServerProfile;

  @override
  Future<void> writeHasActiveServerProfile(bool value) async {
    _hasActiveServerProfile = value;
    await _save();
  }

  @override
  String? readAppMode() => _appMode;

  @override
  Future<void> writeAppMode(String? mode) async {
    _appMode = (mode == null || mode.trim().isEmpty) ? null : mode.trim();
    await _save();
  }

  @override
  bool readFloatingPacocaEnabled() => _floatingPacocaEnabled;

  @override
  Future<void> writeFloatingPacocaEnabled(bool value) async {
    _floatingPacocaEnabled = value;
    await _save();
  }

  @override
  DockActionStyle readDockActionStyle() => _dockActionStyle;

  @override
  Future<void> writeDockActionStyle(DockActionStyle style) async {
    _dockActionStyle = style;
    await _save();
  }

  @override
  bool readDockCompactIcons() => _dockCompactIcons;

  @override
  Future<void> writeDockCompactIcons(bool value) async {
    _dockCompactIcons = value;
    await _save();
  }

  @override
  bool readAmbientGlowEnabled() => _ambientGlowEnabled;

  @override
  Future<void> writeAmbientGlowEnabled(bool value) async {
    _ambientGlowEnabled = value;
    await _save();
  }

  @override
  bool readReduceAnimations() => _reduceAnimations;

  @override
  Future<void> writeReduceAnimations(bool value) async {
    _reduceAnimations = value;
    await _save();
  }

  @override
  bool readHighContrast() => _highContrast;

  @override
  Future<void> writeHighContrast(bool value) async {
    _highContrast = value;
    await _save();
  }

  @override
  double readTextScaleFactor() => _textScaleFactor;

  @override
  Future<void> writeTextScaleFactor(double value) async {
    _textScaleFactor = normalizeTextScaleFactor(value);
    await _save();
  }

  @override
  bool readGuideTourCompleted() => _guideTourCompleted;

  @override
  Future<void> writeGuideTourCompleted(bool value) async {
    _guideTourCompleted = value;
    await _save();
  }

  @override
  bool readHomeChecklistDismissed() => _homeChecklistDismissed;

  @override
  Future<void> writeHomeChecklistDismissed(bool value) async {
    _homeChecklistDismissed = value;
    await _save();
  }

  @override
  List<String> readGuideChecklistSteps() =>
      List<String>.unmodifiable(_guideChecklistSteps);

  @override
  Future<void> writeGuideChecklistSteps(List<String> steps) async {
    _guideChecklistSteps = normalizeChecklistStepIds(steps);
    await _save();
  }

  @override
  List<String> readGuideChecklistSuppressedSteps() =>
      List<String>.unmodifiable(_guideChecklistSuppressedSteps);

  @override
  Future<void> writeGuideChecklistSuppressedSteps(List<String> steps) async {
    _guideChecklistSuppressedSteps = normalizeChecklistStepIds(steps);
    await _save();
  }

  @override
  bool readOsRemindersEnabled() => _osRemindersEnabled;

  @override
  Future<void> writeOsRemindersEnabled(bool value) async {
    _osRemindersEnabled = value;
    await _save();
  }
}

String? _firstNonEmptyEnv(Map<String, String> env, List<String> keys) {
  for (final key in keys) {
    final value = env[key]?.trim();
    if (value != null && value.isNotEmpty) {
      return value;
    }
  }
  return null;
}

String? _androidPrivateFilesDir(String? systemTempPath) {
  if (systemTempPath == null || systemTempPath.trim().isEmpty) return null;
  final normalized = systemTempPath.replaceAll('\\', '/');
  if (normalized.endsWith('/cache') && normalized.contains('/data/')) {
    return '${normalized.substring(0, normalized.length - '/cache'.length)}/files';
  }
  return null;
}

/// Resolves a persistent private directory for preferences without silently
/// falling back to a shared system temp directory.
String resolvePreferencesBaseDir({
  Map<String, String>? environment,
  bool? isAndroid,
  String? systemTempPath,
}) {
  final env = environment ?? Platform.environment;
  final envDir = _firstNonEmptyEnv(env, const [
    'XDG_CONFIG_HOME',
    'APPDATA',
    'LOCALAPPDATA',
    'HOME',
    'USERPROFILE',
  ]);
  if (envDir != null) return envDir;

  if (isAndroid ?? Platform.isAndroid) {
    final androidFiles = _androidPrivateFilesDir(
      systemTempPath ?? Directory.systemTemp.path,
    );
    if (androidFiles != null) return androidFiles;
  }

  throw StateError(
    'Unable to resolve a persistent private directory for local preferences.',
  );
}

PreferencesStore createDefaultPreferencesStore() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryPreferencesStore();
  }
  final baseDir = resolvePreferencesBaseDir();
  return FilePreferencesStore(File('$baseDir/.granapaca/preferences.json'));
}
