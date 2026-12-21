import 'dart:convert';
import 'dart:typed_data';

import 'pure_crypto.dart';

/// Platform-neutral binary key-value storage abstraction for encrypted local
/// cache files (RF-21).
abstract class CacheStorage {
  Future<Uint8List?> readBytes(String key);
  Future<void> writeBytes(String key, Uint8List data);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// Synchronous string key-value backing store adapted by
/// [PrefixedStringCacheStorage] (for example, browser `localStorage`).
abstract class StringKeyValueBackend {
  String? getItem(String key);
  void setItem(String key, String value);
  void removeItem(String key);
  List<String> keys();
}

/// Namespaced binary [CacheStorage] backed by a [StringKeyValueBackend] using
/// base64 encoding.
///
/// Key prefixes isolate encrypted snapshot blobs from key-material entries and
/// unrelated preferences sharing the same backing store. Write failures
/// propagate instead of being swallowed so data loss is never silent.
class PrefixedStringCacheStorage implements CacheStorage {
  PrefixedStringCacheStorage({
    required this._backend,
    required this._prefix,
  }) {
    if (_prefix.isEmpty) {
      throw ArgumentError.value(
        _prefix,
        'prefix',
        'Storage key prefix must not be empty.',
      );
    }
  }

  final StringKeyValueBackend _backend;
  final String _prefix;

  String get prefix => _prefix;

  String _fullKeyFor(String key) {
    final sanitized = key.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return '$_prefix$sanitized';
  }

  @override
  Future<Uint8List?> readBytes(String key) async {
    final raw = _backend.getItem(_fullKeyFor(key));
    if (raw == null) return null;
    if (raw.isEmpty) return Uint8List(0);
    try {
      return Uint8List.fromList(base64Decode(raw));
    } on FormatException {
      throw const CacheIntegrityException(
        'Não foi possível decodificar os dados cifrados do armazenamento local.',
      );
    }
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    final encoded = base64Encode(data);
    _backend.setItem(_fullKeyFor(key), encoded);
  }

  @override
  Future<void> delete(String key) async {
    _backend.removeItem(_fullKeyFor(key));
  }

  @override
  Future<void> deleteAll() async {
    final keysToRemove = _backend
        .keys()
        .where((key) => key.startsWith(_prefix))
        .toList(growable: false);
    for (final key in keysToRemove) {
      _backend.removeItem(key);
    }
  }
}

/// In-memory cache storage used in tests and non-browser/non-IO fallbacks.
class InMemoryCacheStorage implements CacheStorage {
  final Map<String, Uint8List> _entries = {};

  Map<String, Uint8List> get entries => Map.unmodifiable(_entries);

  @override
  Future<Uint8List?> readBytes(String key) async {
    final data = _entries[key];
    return data == null ? null : Uint8List.fromList(data);
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    _entries[key] = Uint8List.fromList(data);
  }

  @override
  Future<void> delete(String key) async {
    _entries.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _entries.clear();
  }
}
