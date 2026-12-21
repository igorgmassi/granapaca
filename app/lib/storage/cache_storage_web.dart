import 'dart:js_interop';

import 'cache_storage_base.dart';

const String webCacheKeyPrefix = 'granapaca.cache.v1.';
const String webKeystoreKeyPrefix = 'granapaca.keystore.v1.';

@JS('window.localStorage')
external _BrowserLocalStorage? get _browserLocalStorage;

extension type _BrowserLocalStorage._(JSObject _) implements JSObject {
  external int get length;
  external String? key(int index);
  external String? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

class _WebLocalStorageBackend implements StringKeyValueBackend {
  _BrowserLocalStorage? _tryStorage() {
    try {
      return _browserLocalStorage;
    } catch (_) {
      return null;
    }
  }

  _BrowserLocalStorage _requireStorage() {
    final storage = _tryStorage();
    if (storage != null) return storage;
    throw StateError(
      'Armazenamento local do navegador indisponível. Verifique se o modo privado ou as configurações do navegador bloqueiam o armazenamento.',
    );
  }

  @override
  String? getItem(String key) {
    final storage = _tryStorage();
    if (storage == null) return null;
    try {
      return storage.getItem(key);
    } catch (_) {
      return null;
    }
  }

  @override
  void setItem(String key, String value) {
    final storage = _requireStorage();
    try {
      storage.setItem(key, value);
    } catch (error) {
      final detail = error.toString().toLowerCase();
      if (detail.contains('quota')) {
        throw StateError(
          'Limite de armazenamento local do navegador atingido. Exporte um backup .gpaca e remova dados antigos antes de continuar.',
        );
      }
      throw StateError(
        'Não foi possível salvar os dados cifrados no armazenamento local do navegador.',
      );
    }
  }

  @override
  void removeItem(String key) {
    final storage = _requireStorage();
    try {
      storage.removeItem(key);
    } catch (_) {
      throw StateError(
        'Não foi possível remover os dados do armazenamento local do navegador.',
      );
    }
  }

  @override
  List<String> keys() {
    final storage = _tryStorage();
    if (storage == null) return const [];
    try {
      final count = storage.length;
      final result = <String>[];
      for (var i = 0; i < count; i++) {
        final key = storage.key(i);
        if (key != null) {
          result.add(key);
        }
      }
      return result;
    } catch (_) {
      throw StateError(
        'Não foi possível listar as chaves do armazenamento local do navegador.',
      );
    }
  }
}

/// Persistent browser `localStorage`-backed storage for encrypted snapshots.
CacheStorage createDefaultCacheStorage() => PrefixedStringCacheStorage(
  backend: _WebLocalStorageBackend(),
  prefix: webCacheKeyPrefix,
);

/// Persistent browser `localStorage`-backed storage for key material under an
/// isolated prefix so cache wipes never touch unrelated preferences or keys.
///
/// Without an App Lock PIN the random DEK shares the same browser origin as
/// the ciphertext; enabling a PIN replaces it with a PBKDF2-wrapped envelope.
CacheStorage createDefaultKeyStorage() => PrefixedStringCacheStorage(
  backend: _WebLocalStorageBackend(),
  prefix: webKeystoreKeyPrefix,
);
