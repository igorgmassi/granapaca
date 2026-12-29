import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/drift_vault_driver_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/file_transfer_helper_base.dart';
import 'package:granapaca/storage/gpaca_backup_codec.dart';
import 'package:granapaca/storage/local_vault_store.dart';
import 'package:granapaca/storage/pure_crypto.dart';

void main() {
  group('PureCrypto vectors after intermediate buffer zeroization', () {
    test('SHA-256 matches NIST vectors including multi-block messages', () {
      expect(
        PureCrypto.toHex(PureCrypto.sha256(Uint8List(0))),
        equals(
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        ),
      );
      expect(
        PureCrypto.toHex(PureCrypto.sha256(Uint8List.fromList(utf8.encode('abc')))),
        equals(
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
        ),
      );
      expect(
        PureCrypto.toHex(
          PureCrypto.sha256(
            Uint8List.fromList(
              utf8.encode(
                'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
              ),
            ),
          ),
        ),
        equals(
          '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
        ),
      );
    });

    test('HMAC-SHA256 matches RFC 4231 test cases including key > 64 bytes', () {
      final key2 = Uint8List.fromList(utf8.encode('Jefe'));
      final msg2 = Uint8List.fromList(
        utf8.encode('what do ya want for nothing?'),
      );
      expect(
        PureCrypto.toHex(PureCrypto.hmacSha256(key2, msg2)),
        equals(
          '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843',
        ),
      );

      final key6 = Uint8List(131)..fillRange(0, 131, 0xAA);
      final msg6 = Uint8List.fromList(
        utf8.encode(
          'Test Using Larger Than Block-Size Key - Hash Key First',
        ),
      );
      expect(
        PureCrypto.toHex(PureCrypto.hmacSha256(key6, msg6)),
        equals(
          '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54',
        ),
      );
    });

    test('PBKDF2-HMAC-SHA256 matches known 32-byte vector', () {
      final derived = PureCrypto.pbkdf2Sha256(
        password: Uint8List.fromList(utf8.encode('password')),
        salt: Uint8List.fromList(utf8.encode('salt0123456789ab')),
        iterations: 2,
      );
      expect(
        PureCrypto.toHex(derived),
        equals(
          'd6c435d8c8845ccba5f8a6dfc1990f1f8abc83314c8ab28844cbe8821a8d4d87',
        ),
      );
    });

    test('seal and open roundtrip cleanly across multiple keystream blocks and reject tampering', () {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final nonce = Uint8List.fromList(List<int>.generate(16, (i) => 0xA0 + i));
      final aad = Uint8List.fromList(utf8.encode('granapaca-aad-v1'));
      final plaintext = Uint8List.fromList(
        List<int>.generate(160, (i) => (i * 7 + 13) & 0xFF),
      );

      final sealed = PureCrypto.seal(
        plaintext: plaintext,
        masterKey: key,
        associatedData: aad,
        nonceOverride: nonce,
      );
      final opened = PureCrypto.open(
        sealed: sealed,
        masterKey: key,
        associatedData: aad,
      );
      expect(opened, equals(plaintext));

      final tampered = Uint8List.fromList(sealed);
      tampered[tampered.length - 1] ^= 0x01;
      expect(
        () => PureCrypto.open(
          sealed: tampered,
          masterKey: key,
          associatedData: aad,
        ),
        throwsA(isA<CacheIntegrityException>()),
      );
    });
  });

  group('GpacaBackupCodec.decodeArmored pre-decode size limits', () {
    test('maxArmoredBase64Chars aligns with maxGpacaBackupBytes', () {
      expect(
        GpacaBackupCodec.maxArmoredBase64Chars,
        equals(((maxGpacaBackupBytes + 2) ~/ 3) * 4),
      );
      expect(
        GpacaBackupCodec.maxAllowedIterations,
        equals(PureCrypto.maxPbkdf2Iterations),
      );
    });

    test('rejects armored strings exceeding base64 and raw input caps before decoding', () {
      final overBase64 = '${GpacaBackupCodec.armorPrefix}${'A' * (GpacaBackupCodec.maxArmoredBase64Chars + 4)}';
      expect(
        () => GpacaBackupCodec.decodeArmored(
          armored: overBase64,
          passphrase: 'senha-segura-123',
        ),
        throwsA(
          isA<GpacaBackupException>().having(
            (e) => e.message,
            'message',
            contains('25 MB'),
          ),
        ),
      );

      final overRawWithWhitespace =
          '${GpacaBackupCodec.armorPrefix}${' ' * (GpacaBackupCodec.maxArmoredRawInputChars + 1)}A';
      expect(
        () => GpacaBackupCodec.decodeArmored(
          armored: overRawWithWhitespace,
          passphrase: 'senha-segura-123',
        ),
        throwsA(
          isA<GpacaBackupException>().having(
            (e) => e.message,
            'message',
            contains('25 MB'),
          ),
        ),
      );

      final exactBase64OverDecodedBytes =
          '${GpacaBackupCodec.armorPrefix}${'A' * GpacaBackupCodec.maxArmoredBase64Chars}';
      expect(
        () => GpacaBackupCodec.decodeArmored(
          armored: exactBase64OverDecodedBytes,
          passphrase: 'senha-segura-123',
        ),
        throwsA(
          isA<GpacaBackupException>().having(
            (e) => e.message,
            'message',
            contains('25 MB'),
          ),
        ),
      );

      expect(
        () => GpacaBackupCodec.decodeArmored(
          armored: '${GpacaBackupCodec.armorPrefix}   ',
          passphrase: 'senha-segura-123',
        ),
        throwsA(
          isA<GpacaBackupException>().having(
            (e) => e.message,
            'message',
            contains('Cole o conteúdo'),
          ),
        ),
      );
    });
  });

  group('unlockWithPin rejects excessive PBKDF2 iterations immediately', () {
    Future<void> seedWrappedDek(CacheStorage keyStorage, int iterations) async {
      final envelope = jsonEncode({
        'v': 1,
        'iterations': iterations,
        'salt': base64Encode(List<int>.filled(16, 7)),
        'wrappedDek': base64Encode(List<int>.filled(64, 9)),
      });
      await keyStorage.writeBytes(
        EncryptedCacheStore.wrappedDekKey,
        Uint8List.fromList(utf8.encode(envelope)),
      );
    }

    test('EncryptedCacheStore rejects iterations above maxPbkdf2Iterations and below 1', () async {
      final keyStorage = InMemoryCacheStorage();
      final store = EncryptedCacheStore(
        storage: InMemoryCacheStorage(),
        keyStorage: keyStorage,
      );

      await seedWrappedDek(keyStorage, PureCrypto.maxPbkdf2Iterations + 1);
      expect(await store.unlockWithPin('123456'), isFalse);

      await seedWrappedDek(keyStorage, 999999999);
      expect(await store.unlockWithPin('123456'), isFalse);

      await seedWrappedDek(keyStorage, 0);
      expect(await store.unlockWithPin('123456'), isFalse);

      final overflowJson =
          '{"v":1,"iterations":1e309,"salt":"${base64Encode(List<int>.filled(16, 7))}","wrappedDek":"${base64Encode(List<int>.filled(64, 9))}"}';
      await keyStorage.writeBytes(
        EncryptedCacheStore.wrappedDekKey,
        Uint8List.fromList(utf8.encode(overflowJson)),
      );
      expect(await store.unlockWithPin('123456'), isFalse);
    });

    test('EncryptedIndexedVaultDriver rejects iterations above maxPbkdf2Iterations', () async {
      final keyStorage = InMemoryCacheStorage();
      final driver = EncryptedIndexedVaultDriver(
        storage: InMemoryCacheStorage(),
        keyStorage: keyStorage,
      );
      addTearDown(driver.close);

      await seedWrappedDek(keyStorage, PureCrypto.maxPbkdf2Iterations + 1);
      expect(await driver.unlockWithPin('123456'), isFalse);
    });

    test('DriftSqlCipherVaultDriver rejects iterations above maxPbkdf2Iterations', () async {
      final tempDir = await Directory.systemTemp.createTemp('gpaca_iter_cap_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final keyStorage = InMemoryCacheStorage();
      final driver = DriftSqlCipherVaultDriver(
        baseDirectory: tempDir,
        keyStorage: keyStorage,
      );
      addTearDown(driver.close);

      await seedWrappedDek(keyStorage, PureCrypto.maxPbkdf2Iterations + 1);
      expect(await driver.unlockWithPin('123456'), isFalse);
    });
  });
}
