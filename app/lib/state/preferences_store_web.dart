import 'dart:convert';
import 'dart:js_interop';

import 'package:material_ui/material_ui.dart';

import 'preferences_store_base.dart';

@JS('window.localStorage.getItem')
external String? _getItem(String key);

@JS('window.localStorage.setItem')
external void _setItem(String key, String value);

/// Browser localStorage-backed preferences store using dart:js_interop.
class WebPreferencesStore implements PreferencesStore {
  WebPreferencesStore() {
    _load();
  }

  static const _storageKey = 'granapaca.preferences.v1';

  bool _hideValues = false;
  ThemeMode _themeMode = ThemeMode.system;
  String? _serverUrl;
  AppLockConfig? _appLockConfig;
  bool _hasActiveServerProfile = false;
  String? _appMode;
  bool _loadFailed = false;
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

  void _load() {
    try {
      final raw = _getItem(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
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
      _loadFailed = true;
    }
  }

  void _save() {
    try {
      _setItem(
        _storageKey,
        jsonEncode({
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
        }),
      );
    } catch (_) {
      // Ignore storage write failures in private mode or non-browser runtimes.
    }
  }

  @override
  bool readHideValues() => _hideValues;

  @override
  Future<void> writeHideValues(bool value) async {
    _hideValues = value;
    _save();
  }

  @override
  ThemeMode readThemeMode() => _themeMode;

  @override
  Future<void> writeThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    _save();
  }

  @override
  String? readServerUrl() => _serverUrl;

  @override
  Future<void> writeServerUrl(String? url) async {
    _serverUrl = (url == null || url.trim().isEmpty) ? null : url.trim();
    _save();
  }

  @override
  AppLockConfig? readAppLockConfig() => _appLockConfig;

  @override
  Future<void> writeAppLockConfig(AppLockConfig? config) async {
    _appLockConfig = config;
    _save();
  }

  @override
  bool readHasActiveServerProfile() => _hasActiveServerProfile;

  @override
  Future<void> writeHasActiveServerProfile(bool value) async {
    _hasActiveServerProfile = value;
    _save();
  }

  @override
  String? readAppMode() => _appMode;

  @override
  Future<void> writeAppMode(String? mode) async {
    _appMode = (mode == null || mode.trim().isEmpty) ? null : mode.trim();
    _save();
  }

  @override
  bool readFloatingPacocaEnabled() => _floatingPacocaEnabled;

  @override
  Future<void> writeFloatingPacocaEnabled(bool value) async {
    _floatingPacocaEnabled = value;
    _save();
  }

  @override
  DockActionStyle readDockActionStyle() => _dockActionStyle;

  @override
  Future<void> writeDockActionStyle(DockActionStyle style) async {
    _dockActionStyle = style;
    _save();
  }

  @override
  bool readDockCompactIcons() => _dockCompactIcons;

  @override
  Future<void> writeDockCompactIcons(bool value) async {
    _dockCompactIcons = value;
    _save();
  }

  @override
  bool readAmbientGlowEnabled() => _ambientGlowEnabled;

  @override
  Future<void> writeAmbientGlowEnabled(bool value) async {
    _ambientGlowEnabled = value;
    _save();
  }

  @override
  bool readReduceAnimations() => _reduceAnimations;

  @override
  Future<void> writeReduceAnimations(bool value) async {
    _reduceAnimations = value;
    _save();
  }

  @override
  bool readHighContrast() => _highContrast;

  @override
  Future<void> writeHighContrast(bool value) async {
    _highContrast = value;
    _save();
  }

  @override
  double readTextScaleFactor() => _textScaleFactor;

  @override
  Future<void> writeTextScaleFactor(double value) async {
    _textScaleFactor = normalizeTextScaleFactor(value);
    _save();
  }

  @override
  bool readGuideTourCompleted() => _guideTourCompleted;

  @override
  Future<void> writeGuideTourCompleted(bool value) async {
    _guideTourCompleted = value;
    _save();
  }

  @override
  bool readHomeChecklistDismissed() => _homeChecklistDismissed;

  @override
  Future<void> writeHomeChecklistDismissed(bool value) async {
    _homeChecklistDismissed = value;
    _save();
  }

  @override
  List<String> readGuideChecklistSteps() =>
      List<String>.unmodifiable(_guideChecklistSteps);

  @override
  Future<void> writeGuideChecklistSteps(List<String> steps) async {
    _guideChecklistSteps = normalizeChecklistStepIds(steps);
    _save();
  }

  @override
  List<String> readGuideChecklistSuppressedSteps() =>
      List<String>.unmodifiable(_guideChecklistSuppressedSteps);

  @override
  Future<void> writeGuideChecklistSuppressedSteps(List<String> steps) async {
    _guideChecklistSuppressedSteps = normalizeChecklistStepIds(steps);
    _save();
  }

  @override
  bool readOsRemindersEnabled() => _osRemindersEnabled;

  @override
  Future<void> writeOsRemindersEnabled(bool value) async {
    _osRemindersEnabled = value;
    _save();
  }
}

PreferencesStore createDefaultPreferencesStore() => WebPreferencesStore();
