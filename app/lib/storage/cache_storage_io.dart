import 'dart:io';
import 'dart:typed_data';

import 'cache_storage_base.dart';
import 'native_keystore_storage.dart';

/// Creates [directory] with mode `0700` before any sensitive file is placed
/// inside it. Skips process spawning on Windows and sandboxed iOS containers.
Future<void> ensurePrivateDirectoryPosix(
  Directory directory, {
  bool throwOnError = true,
}) async {
  if (Platform.isWindows || Platform.isIOS) {
    await directory.create(recursive: true);
    return;
  }
  try {
    final absPath = directory.absolute.path;
    if (!await directory.exists()) {
      final mkdirResult = await Process.run(
        'mkdir',
        ['-m', '700', '-p', absPath],
      );
      if (mkdirResult.exitCode != 0 && throwOnError) {
        throw FileSystemException(
          'Unable to create private directory with mode 0700.',
          absPath,
        );
      }
    }
    final chmodResult = await Process.run('chmod', ['700', absPath]);
    if (chmodResult.exitCode != 0 && throwOnError) {
      throw FileSystemException(
        'Unable to enforce mode 0700 on private directory.',
        directory.path,
      );
    }
  } on FileSystemException {
    rethrow;
  } catch (error) {
    if (throwOnError) {
      throw FileSystemException(
        'Unable to enforce POSIX directory permissions: $error',
        directory.path,
      );
    }
  }
}

/// Atomically creates an empty regular temp file with mode `0600` using
/// `umask 077` and `noclobber` (`set -C`) before any sensitive bytes are
/// written, avoiding the `0644` -> `chmod 600` TOCTOU window.
Future<void> createPrivateTempFilePosix(
  File tmpFile, {
  bool throwOnError = true,
}) async {
  if (Platform.isWindows || Platform.isIOS) {
    await tmpFile.create(recursive: true);
    return;
  }
  try {
    if (await tmpFile.exists()) {
      await tmpFile.delete();
    }
    final result = await Process.run(
      'sh',
      ['-c', r'umask 077 && (set -C; : > "$1")', '--', tmpFile.path],
    );
    if (result.exitCode != 0 && throwOnError) {
      throw FileSystemException(
        'Unable to create private file with mode 0600.',
        tmpFile.path,
      );
    }
  } on FileSystemException {
    rethrow;
  } catch (error) {
    if (throwOnError) {
      throw FileSystemException(
        'Unable to enforce POSIX file permissions: $error',
        tmpFile.path,
      );
    }
  }
}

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
    if (!restrictPermissions || Platform.isWindows || Platform.isIOS) return;
    final absPath = File(path).absolute.path;
    final result = await Process.run('chmod', [mode, absPath]);
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Unable to enforce POSIX mode $mode.',
        path,
      );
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
        if (restrictPermissions) {
          await ensurePrivateDirectoryPosix(directory, throwOnError: true);
        } else {
          await directory.create(recursive: true);
        }
        final file = _fileFor(key);
        final tmp = File('${file.path}.tmp');
        if (restrictPermissions) {
          await createPrivateTempFilePosix(tmp, throwOnError: true);
        }
        await tmp.writeAsBytes(copy, flush: true);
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

/// Separate key-material storage backed by the OS native keystore on Android
/// and iOS (with transparent idempotent migration from legacy file storage),
/// and by POSIX-hardened `0700`/`0600` file storage on desktop platforms.
CacheStorage createDefaultKeyStorage() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryCacheStorage();
  }
  final baseDir = resolveKeyBaseDir();
  final legacyStorage = FileCacheStorage(
    Directory('$baseDir/.granapaca/keystore'),
    restrictPermissions: true,
  );
  if (Platform.isAndroid || Platform.isIOS) {
    return MigratingKeyStorage(
      primary: NativeKeystoreCacheStorage(),
      legacy: legacyStorage,
    );
  }
  return legacyStorage;
}
