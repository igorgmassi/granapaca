import 'dart:io';
import 'dart:typed_data';

import 'cache_storage_base.dart';

/// File-backed binary cache storage for mobile and desktop platforms.
class FileCacheStorage implements CacheStorage {
  FileCacheStorage(this.directory, {this.restrictPermissions = false});

  final Directory directory;
  final bool restrictPermissions;
  Future<void> _pendingOp = Future<void>.value();

  File _fileFor(String key) {
    final sanitized = key.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File('${directory.path}/$sanitized');
  }

  Future<void> _chmodIfPosix(String mode, String path) async {
    if (!restrictPermissions || Platform.isWindows) return;
    try {
      await Process.run('chmod', [mode, path]);
    } catch (_) {
      // Best-effort POSIX permission hardening.
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pendingOp.catchError((_) {}).then((_) => action());
    _pendingOp = next;
    return next;
  }

  @override
  Future<Uint8List?> readBytes(String key) async {
    await _pendingOp.catchError((_) {});
    final file = _fileFor(key);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) {
    final copy = Uint8List.fromList(data);
    return _enqueue(() async {
      try {
        await directory.create(recursive: true);
        await _chmodIfPosix('700', directory.path);
        final file = _fileFor(key);
        final tmp = File('${file.path}.tmp');
        if (restrictPermissions) {
          await tmp.create(recursive: true);
          await _chmodIfPosix('600', tmp.path);
        }
        await tmp.writeAsBytes(copy, flush: true);
        await _chmodIfPosix('600', tmp.path);
        await tmp.rename(file.path);
        await _chmodIfPosix('600', file.path);
      } finally {
        copy.fillRange(0, copy.length, 0);
      }
    });
  }

  @override
  Future<void> delete(String key) {
    return _enqueue(() async {
      final file = _fileFor(key);
      if (await file.exists()) {
        await file.delete();
      }
    });
  }

  @override
  Future<void> deleteAll() {
    return _enqueue(() async {
      if (await directory.exists()) {
        await for (final entity in directory.list()) {
          if (entity is File) {
            await entity.delete();
          }
        }
      }
    });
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

/// Resolves a persistent private directory for encrypted cache snapshots,
/// refusing silent fallback to shared system temp directories.
String resolveCacheBaseDir({
  Map<String, String>? environment,
  bool? isAndroid,
  String? systemTempPath,
}) {
  final env = environment ?? Platform.environment;
  final envDir = _firstNonEmptyEnv(env, const [
    'XDG_CACHE_HOME',
    'LOCALAPPDATA',
    'APPDATA',
    'XDG_CONFIG_HOME',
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
    'Unable to resolve a persistent private directory for encrypted cache.',
  );
}

/// Resolves a persistent private directory for isolated key material,
/// refusing silent fallback to shared system temp directories.
String resolveKeyBaseDir({
  Map<String, String>? environment,
  bool? isAndroid,
  String? systemTempPath,
}) {
  final env = environment ?? Platform.environment;
  final envDir = _firstNonEmptyEnv(env, const [
    'XDG_DATA_HOME',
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
    'Unable to resolve a persistent private directory for key material.',
  );
}

CacheStorage createDefaultCacheStorage() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryCacheStorage();
  }
  final baseDir = resolveCacheBaseDir();
  return FileCacheStorage(
    Directory('$baseDir/.granapaca/cache'),
    restrictPermissions: true,
  );
}

/// Separate key-material storage located outside the offline snapshot cache
/// directory, with restrictive POSIX permissions (0700/0600).
CacheStorage createDefaultKeyStorage() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryCacheStorage();
  }
  final baseDir = resolveKeyBaseDir();
  return FileCacheStorage(
    Directory('$baseDir/.granapaca/keystore'),
    restrictPermissions: true,
  );
}
