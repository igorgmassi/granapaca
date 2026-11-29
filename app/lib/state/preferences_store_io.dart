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
  bool _floatingPacocaEnabled = true;
  DockActionStyle _dockActionStyle = DockActionStyle.integratedPearl;
  bool _dockCompactIcons = false;
  bool _ambientGlowEnabled = true;
  bool _reduceAnimations = false;

  void _load() {
    try {
      if (!file.existsSync()) return;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return;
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
    } catch (_) {
      // Ignore corrupt or unreadable local preference files safely.
    }
  }

  Future<void> _save() async {
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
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
        }),
      );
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
}

PreferencesStore createDefaultPreferencesStore() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryPreferencesStore();
  }
  final baseDir =
      Platform.environment['XDG_CONFIG_HOME'] ??
      Platform.environment['HOME'] ??
      Platform.environment['APPDATA'] ??
      Platform.environment['LOCALAPPDATA'] ??
      Platform.environment['USERPROFILE'] ??
      Directory.systemTemp.path;
  return FilePreferencesStore(File('$baseDir/.granapaca/preferences.json'));
}
