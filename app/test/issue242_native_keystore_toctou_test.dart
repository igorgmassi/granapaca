import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/cache_storage_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/native_keystore_storage.dart';

class _FailingPrimaryKeyStorage implements CacheStorage {
  bool failRead = false;
  bool failWrite = false;
  final Map<String, Uint8List> _entries = {};

  @override
  Future<Uint8List?> readBytes(String key) async {
    if (failRead) {
      throw const KeystoreStorageException('Simulated keystore read failure');
    }
    final data = _entries[key];
    return data == null ? null : Uint8List.fromList(data);
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    if (failWrite) {
      throw const KeystoreStorageException('Simulated keystore write failure');
    }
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('issue242_keystore_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Issue #242 native OS keystore & TOCTOU-free POSIX permissions', () {
    test('migrates legacy device_cache.key into native keystore and removes legacy file', () async {
      final legacyDir = Directory('${tempDir.path}/legacy_keystore');
      final legacy = FileCacheStorage(legacyDir, restrictPermissions: true);
      final primary = _FailingPrimaryKeyStorage();
      final migrating = MigratingKeyStorage(primary: primary, legacy: legacy);

      final legacyDek = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      await legacy.writeBytes(EncryptedCacheStore.deviceKeyName, legacyDek);
      expect(
        await File('${legacyDir.path}/${EncryptedCacheStore.deviceKeyName}').exists(),
        isTrue,
      );

      final migrated = await migrating.readBytes(EncryptedCacheStore.deviceKeyName);
      expect(migrated, equals(legacyDek));
      expect(
        await primary.readBytes(EncryptedCacheStore.deviceKeyName),
        equals(legacyDek),
      );
      expect(
        await File('${legacyDir.path}/${EncryptedCacheStore.deviceKeyName}').exists(),
        isFalse,
      );

      final secondRead = await migrating.readBytes(EncryptedCacheStore.deviceKeyName);
      expect(secondRead, equals(legacyDek));
    });

    test('fails closed on native keystore read error without overwriting or recreating key', () async {
      final legacy = InMemoryCacheStorage();
      final primary = _FailingPrimaryKeyStorage();
      final migrating = MigratingKeyStorage(primary: primary, legacy: legacy);

      final legacyDek = Uint8List.fromList(List<int>.filled(32, 0x42));
      await legacy.writeBytes(EncryptedCacheStore.deviceKeyName, legacyDek);
      primary.failRead = true;

      await expectLater(
        migrating.readBytes(EncryptedCacheStore.deviceKeyName),
        throwsA(isA<KeystoreStorageException>()),
      );
      expect(
        await legacy.readBytes(EncryptedCacheStore.deviceKeyName),
        equals(legacyDek),
      );
      expect(primary._entries, isEmpty);
    });

    test('keeps legacy file intact if migration write into native keystore fails', () async {
      final legacy = InMemoryCacheStorage();
      final primary = _FailingPrimaryKeyStorage()..failWrite = true;
      final migrating = MigratingKeyStorage(primary: primary, legacy: legacy);

      final legacyDek = Uint8List.fromList(List<int>.filled(32, 0x7a));
      await legacy.writeBytes(EncryptedCacheStore.deviceKeyName, legacyDek);

      await expectLater(
        migrating.readBytes(EncryptedCacheStore.deviceKeyName),
        throwsA(isA<KeystoreStorageException>()),
      );
      expect(
        await legacy.readBytes(EncryptedCacheStore.deviceKeyName),
        equals(legacyDek),
      );
    });

    test('NativeKeystoreCacheStorage talks to MethodChannel and fails closed on PlatformException', () async {
      const channel = MethodChannel('granapaca.test/secure_keystore');
      final store = <String, Uint8List>{};
      var failRead = false;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            final args = call.arguments as Map<dynamic, dynamic>?;
            switch (call.method) {
              case 'read':
                if (failRead) {
                  throw PlatformException(code: 'KEYSTORE_READ_FAILED');
                }
                return store[args!['key'] as String];
              case 'write':
                store[args!['key'] as String] = Uint8List.fromList(
                  args['value'] as Uint8List,
                );
                return null;
              case 'delete':
                store.remove(args!['key'] as String);
                return null;
              case 'deleteAll':
                store.clear();
                return null;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final keystore = NativeKeystoreCacheStorage(channel: channel);
      final secret = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
      await keystore.writeBytes('device_cache.key', secret);
      expect(await keystore.readBytes('device_cache.key'), equals(secret));

      failRead = true;
      await expectLater(
        keystore.readBytes('device_cache.key'),
        throwsA(isA<KeystoreStorageException>()),
      );
    });

    test('creates POSIX directories as 0700 and sensitive temp/target files as 0600', () async {
      if (Platform.isWindows || Platform.isIOS) return;

      final privateDir = Directory('${tempDir.path}/restricted/keystore');
      await ensurePrivateDirectoryPosix(privateDir, throwOnError: true);
      final dirMode = (await privateDir.stat()).mode & 0x1ff;
      expect(dirMode, equals(0x1c0));

      final tmpFile = File('${privateDir.path}/probe.tmp');
      await createPrivateTempFilePosix(tmpFile, throwOnError: true);
      final tmpMode = (await tmpFile.stat()).mode & 0x1ff;
      expect(tmpMode, equals(0x180));

      final storage = FileCacheStorage(privateDir, restrictPermissions: true);
      await storage.writeBytes(
        EncryptedCacheStore.deviceKeyName,
        Uint8List.fromList(List<int>.filled(32, 9)),
      );
      final targetFile = File(
        '${privateDir.path}/${EncryptedCacheStore.deviceKeyName}',
      );
      final fileMode = (await targetFile.stat()).mode & 0x1ff;
      expect(fileMode, equals(0x180));
    });

    test('migrates wrapped_dek.enc and keeps legacy file on read-back mismatch', () async {
      final legacy = InMemoryCacheStorage();
      final wrapped = Uint8List.fromList([10, 20, 30, 40, 50]);
      await legacy.writeBytes(EncryptedCacheStore.wrappedDekKey, wrapped);

      final corruptPrimary = _CorruptReadBackKeyStorage();
      final failingMigrating = MigratingKeyStorage(
        primary: corruptPrimary,
        legacy: legacy,
      );
      await expectLater(
        failingMigrating.readBytes(EncryptedCacheStore.wrappedDekKey),
        throwsA(isA<KeystoreStorageException>()),
      );
      expect(
        await legacy.readBytes(EncryptedCacheStore.wrappedDekKey),
        equals(wrapped),
      );

      final healthyPrimary = _FailingPrimaryKeyStorage();
      final okMigrating = MigratingKeyStorage(
        primary: healthyPrimary,
        legacy: legacy,
      );
      expect(
        await okMigrating.readBytes(EncryptedCacheStore.wrappedDekKey),
        equals(wrapped),
      );
      expect(
        await legacy.readBytes(EncryptedCacheStore.wrappedDekKey),
        isNull,
      );
    });

    test('NativeKeystoreCacheStorage fails closed on MissingPluginException', () async {
      const channel = MethodChannel('granapaca.test/missing_keystore');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final keystore = NativeKeystoreCacheStorage(channel: channel);
      await expectLater(
        keystore.readBytes(EncryptedCacheStore.deviceKeyName),
        throwsA(isA<KeystoreStorageException>()),
      );
    });
  });
}

class _CorruptReadBackKeyStorage extends _FailingPrimaryKeyStorage {
  @override
  Future<Uint8List?> readBytes(String key) async {
    final stored = await super.readBytes(key);
    if (stored == null) return null;
    final copy = Uint8List.fromList(stored);
    if (copy.isNotEmpty) copy[0] ^= 0xff;
    return copy;
  }
}
