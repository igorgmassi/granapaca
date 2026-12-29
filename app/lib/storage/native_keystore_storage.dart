import 'package:flutter/services.dart';

import 'cache_storage_base.dart';
import 'pure_crypto.dart';

/// Raised when the native OS keystore fails to read, write, or verify key
/// material. Callers must fail closed and never recreate or overwrite a new
/// key after this exception.
class KeystoreStorageException extends CacheIntegrityException {
  const KeystoreStorageException(super.message);
}

/// Platform-backed [CacheStorage] storing key material in Android Keystore
/// (AES-256-GCM wrapped blobs in `noBackupFilesDir`) or iOS Keychain
/// (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
class NativeKeystoreCacheStorage implements CacheStorage {
  NativeKeystoreCacheStorage({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName =
      'io.github.igorgmassi.granapaca/secure_keystore';

  final MethodChannel _channel;

  @override
  Future<Uint8List?> readBytes(String key) async {
    try {
      final result = await _channel.invokeMethod<Uint8List>('read', {
        'key': key,
      });
      if (result == null) return null;
      return Uint8List.fromList(result);
    } on MissingPluginException {
      throw const KeystoreStorageException(
        'Keystore nativo do sistema indisponível neste dispositivo.',
      );
    } on PlatformException {
      throw const KeystoreStorageException(
        'Falha ao ler a chave do cofre no keystore nativo do sistema.',
      );
    }
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    final copy = Uint8List.fromList(data);
    try {
      await _channel.invokeMethod<void>('write', {
        'key': key,
        'value': copy,
      });
    } on MissingPluginException {
      throw const KeystoreStorageException(
        'Keystore nativo do sistema indisponível neste dispositivo.',
      );
    } on PlatformException {
      throw const KeystoreStorageException(
        'Falha ao gravar a chave do cofre no keystore nativo do sistema.',
      );
    } finally {
      PureCrypto.zeroBytes(copy);
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _channel.invokeMethod<void>('delete', {'key': key});
    } on MissingPluginException {
      throw const KeystoreStorageException(
        'Keystore nativo do sistema indisponível neste dispositivo.',
      );
    } on PlatformException {
      throw const KeystoreStorageException(
        'Falha ao remover a chave do cofre no keystore nativo do sistema.',
      );
    }
  }

  @override
  Future<void> deleteAll() async {
    try {
      await _channel.invokeMethod<void>('deleteAll');
    } on MissingPluginException {
      throw const KeystoreStorageException(
        'Keystore nativo do sistema indisponível neste dispositivo.',
      );
    } on PlatformException {
      throw const KeystoreStorageException(
        'Falha ao limpar o keystore nativo do sistema.',
      );
    }
  }
}

/// Fail-closed migrating [CacheStorage] that stores key material exclusively
/// in [primary] (native OS keystore) and performs idempotent migration from
/// [legacy] (file-based keystore), deleting legacy files only after verified
/// read-back.
class MigratingKeyStorage implements CacheStorage {
  MigratingKeyStorage({
    required this._primary,
    required this._legacy,
  });

  final CacheStorage _primary;
  final CacheStorage _legacy;
  Future<void> _pendingOp = Future<void>.value();

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _pendingOp.catchError((_) {}).then((_) => action());
    _pendingOp = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  @override
  Future<Uint8List?> readBytes(String key) {
    return _enqueue(() async {
      final primaryBytes = await _primary.readBytes(key);
      if (primaryBytes != null) {
        await _safeDeleteLegacy(key);
        return primaryBytes;
      }

      final legacyBytes = await _legacy.readBytes(key);
      if (legacyBytes == null || legacyBytes.isEmpty) {
        return legacyBytes;
      }

      final candidate = Uint8List.fromList(legacyBytes);
      Uint8List? verified;
      try {
        await _primary.writeBytes(key, candidate);
        verified = await _primary.readBytes(key);
        if (verified == null || !PureCrypto.constantTimeEquals(verified, candidate)) {
          throw const KeystoreStorageException(
            'Verificação pós-migração da chave no keystore nativo falhou.',
          );
        }
        await _legacy.delete(key);
        return Uint8List.fromList(candidate);
      } finally {
        PureCrypto.zeroBytes(verified);
        PureCrypto.zeroBytes(candidate);
        PureCrypto.zeroBytes(legacyBytes);
      }
    });
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) {
    final copy = Uint8List.fromList(data);
    return _enqueue(() async {
      try {
        await _primary.writeBytes(key, copy);
        await _safeDeleteLegacy(key);
      } finally {
        PureCrypto.zeroBytes(copy);
      }
    });
  }

  @override
  Future<void> delete(String key) {
    return _enqueue(() async {
      await _primary.delete(key);
      await _legacy.delete(key);
    });
  }

  @override
  Future<void> deleteAll() {
    return _enqueue(() async {
      await _primary.deleteAll();
      await _legacy.deleteAll();
    });
  }

  Future<void> _safeDeleteLegacy(String key) async {
    try {
      await _legacy.delete(key);
    } catch (_) {}
  }
}
