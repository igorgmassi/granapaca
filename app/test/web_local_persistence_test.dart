import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/local_vault_store.dart';

class _FakeBrowserStorageBackend implements StringKeyValueBackend {
  _FakeBrowserStorageBackend(this.store, {this.onSetItem});

  final Map<String, String> store;
  final void Function(String key, String value)? onSetItem;

  @override
  String? getItem(String key) => store[key];

  @override
  void setItem(String key, String value) {
    if (onSetItem != null) {
      onSetItem!(key, value);
    }
    store[key] = value;
  }

  @override
  void removeItem(String key) {
    store.remove(key);
  }

  @override
  List<String> keys() => store.keys.toList(growable: false);
}

CachedSnapshot _sampleLocalSnapshot() {
  return CachedSnapshot(
    serverUrl: EncryptedCacheStore.localDeviceNamespace,
    lastSyncedAt: DateTime.utc(2026, 12, 21, 14, 0),
    banks: const [Bank('bank-exemplo', 'Banco Exemplo')],
    accounts: const [
      Account(
        id: 'acc-corrente',
        bankId: 'bank-exemplo',
        name: 'Conta Corrente Ficticia',
        kind: AccountKind.checking,
        openingBalanceCents: 150000,
      ),
    ],
    transactions: [
      Transaction(
        id: 1,
        accountId: 'acc-corrente',
        date: DateTime(2026, 12, 20),
        description: 'Padaria do Bairro Exemplo',
        amountCents: -2450,
        kind: TxKind.expense,
        category: SpendingCategory.food,
      ),
    ],
  );
}

void main() {
  const cachePrefix = 'granapaca.cache.v1.';
  const keystorePrefix = 'granapaca.keystore.v1.';
  const preferencesKey = 'granapaca.preferences.v1';

  test('rejects empty prefix', () {
    final backend = _FakeBrowserStorageBackend({});
    expect(
      () => PrefixedStringCacheStorage(backend: backend, prefix: ''),
      throwsArgumentError,
    );
  });

  test('writes, reads, isolates, sanitizes, and deletes keys', () async {
    final backingMap = <String, String>{
      preferencesKey: '{"appMode":"localDevice"}',
    };
    final cache = PrefixedStringCacheStorage(
      backend: _FakeBrowserStorageBackend(backingMap),
      prefix: cachePrefix,
    );
    final keystore = PrefixedStringCacheStorage(
      backend: _FakeBrowserStorageBackend(backingMap),
      prefix: keystorePrefix,
    );

    final input = Uint8List.fromList([1, 2, 3, 4, 250]);
    await cache.writeBytes('slot/a:b', input);
    input[0] = 99;

    final readBack = await cache.readBytes('slot/a:b');
    expect(readBack, Uint8List.fromList([1, 2, 3, 4, 250]));
    expect(backingMap.containsKey('${cachePrefix}slot_a_b'), isTrue);

    await cache.writeBytes('empty.bin', Uint8List(0));
    expect(await cache.readBytes('empty.bin'), Uint8List(0));

    await keystore.writeBytes('device_cache.key', Uint8List.fromList([7, 8]));
    expect(await cache.readBytes('device_cache.key'), isNull);

    await cache.delete('slot/a:b');
    expect(await cache.readBytes('slot/a:b'), isNull);

    await cache.deleteAll();
    expect(await cache.readBytes('empty.bin'), isNull);
    expect(await keystore.readBytes('device_cache.key'), Uint8List.fromList([7, 8]));
    expect(backingMap[preferencesKey], '{"appMode":"localDevice"}');
  });

  test('encrypted local snapshot survives simulated reload without plaintext', () async {
    final backingMap = <String, String>{
      preferencesKey: '{"appMode":"localDevice"}',
    };
    final firstSession = EncryptedCacheStore(
      storage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: cachePrefix,
      ),
      keyStorage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: keystorePrefix,
      ),
    );

    final snapshot = _sampleLocalSnapshot();
    await firstSession.saveSnapshot(snapshot);

    final rawCacheValue = backingMap['$cachePrefix${EncryptedCacheStore.localVaultKey}'];
    expect(rawCacheValue, isNotNull);
    final rawCacheBytes = base64Decode(rawCacheValue!);
    final rawText = latin1.decode(rawCacheBytes);
    expect(rawText, isNot(contains('Banco Exemplo')));
    expect(rawText, isNot(contains('Conta Corrente Ficticia')));
    expect(rawText, isNot(contains('Padaria do Bairro Exemplo')));
    expect(rawText, isNot(contains('local://device')));
    expect(rawCacheValue, isNot(contains('Padaria')));

    final reloadedSession = EncryptedCacheStore(
      storage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: cachePrefix,
      ),
      keyStorage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: keystorePrefix,
      ),
    );

    expect(await reloadedSession.hasLocalVault(), isTrue);
    final restored = await reloadedSession.loadSnapshot(
      expectedServerUrl: EncryptedCacheStore.localDeviceNamespace,
    );
    expect(restored, isNotNull);
    expect(restored!.banks.single.name, 'Banco Exemplo');
    expect(restored.accounts.single.name, 'Conta Corrente Ficticia');
    expect(restored.accounts.single.openingBalanceCents, 150000);
    expect(restored.transactions.single.description, 'Padaria do Bairro Exemplo');
    expect(restored.transactions.single.amountCents, -2450);

    await reloadedSession.wipeLocalVault();
    expect(await reloadedSession.hasLocalVault(), isFalse);
    expect(
      backingMap.containsKey('$keystorePrefix${EncryptedCacheStore.deviceKeyName}'),
      isTrue,
    );

    await reloadedSession.wipeAll();
    expect(
      backingMap.containsKey('$keystorePrefix${EncryptedCacheStore.deviceKeyName}'),
      isFalse,
    );
    expect(backingMap[preferencesKey], '{"appMode":"localDevice"}');
  });

  test('PIN-protected vault removes unwrapped DEK and survives reload', () async {
    final backingMap = <String, String>{};
    final firstSession = EncryptedCacheStore(
      storage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: cachePrefix,
      ),
      keyStorage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: keystorePrefix,
      ),
    );

    await firstSession.saveSnapshot(_sampleLocalSnapshot());
    await firstSession.protectWithPin('482910', iterations: 1000);
    expect(
      backingMap.containsKey('$keystorePrefix${EncryptedCacheStore.deviceKeyName}'),
      isFalse,
    );
    expect(
      backingMap.containsKey('$keystorePrefix${EncryptedCacheStore.wrappedDekKey}'),
      isTrue,
    );

    final wrappedRaw = backingMap[
      '$keystorePrefix${EncryptedCacheStore.wrappedDekKey}'
    ]!;
    expect(utf8.decode(base64Decode(wrappedRaw)), isNot(contains('482910')));

    final reloadedSession = EncryptedCacheStore(
      storage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: cachePrefix,
      ),
      keyStorage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: keystorePrefix,
      ),
    );

    expect(await reloadedSession.hasPinWrappedKey(), isTrue);
    expect(
      () => reloadedSession.loadSnapshot(
        expectedServerUrl: EncryptedCacheStore.localDeviceNamespace,
      ),
      throwsA(isA<CacheIntegrityException>()),
    );
    expect(await reloadedSession.unlockWithPin('000000'), isFalse);
    expect(await reloadedSession.unlockWithPin('482910'), isTrue);

    final restored = await reloadedSession.loadSnapshot(
      expectedServerUrl: EncryptedCacheStore.localDeviceNamespace,
    );
    expect(restored?.transactions.single.description, 'Padaria do Bairro Exemplo');

    await reloadedSession.removePinProtection();
    expect(await reloadedSession.hasPinWrappedKey(), isFalse);
    expect(
      backingMap.containsKey('$keystorePrefix${EncryptedCacheStore.deviceKeyName}'),
      isTrue,
    );
  });

  test('LocalVaultStore survives simulated reload and cleans staging key', () async {
    final backingMap = <String, String>{};
    final firstVault = LocalVaultStore(
      storage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: cachePrefix,
      ),
      keyStorage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: keystorePrefix,
      ),
    );

    await firstVault.saveSnapshot(_sampleLocalSnapshot());
    expect(
      backingMap.keys.any((key) => key.endsWith('.staging')),
      isFalse,
    );

    final reloadedVault = LocalVaultStore(
      storage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: cachePrefix,
      ),
      keyStorage: PrefixedStringCacheStorage(
        backend: _FakeBrowserStorageBackend(backingMap),
        prefix: keystorePrefix,
      ),
    );

    final bundle = await reloadedVault.loadBundle(
      EncryptedCacheStore.localDeviceNamespace,
    );
    expect(bundle, isNotNull);
    expect(bundle!.snapshot.accounts.single.id, 'acc-corrente');
    expect(bundle.snapshot.transactions.single.amountCents, -2450);
  });

  test('propagates write failure instead of silently dropping data', () async {
    final backingMap = <String, String>{};
    final cache = PrefixedStringCacheStorage(
      backend: _FakeBrowserStorageBackend(
        backingMap,
        onSetItem: (_, _) {
          throw StateError('QuotaExceededError');
        },
      ),
      prefix: cachePrefix,
    );

    await expectLater(
      cache.writeBytes('local_vault.enc', Uint8List.fromList([1, 2, 3])),
      throwsA(isA<StateError>()),
    );
  });

  test('throws CacheIntegrityException when stored base64 is corrupted', () async {
    final backingMap = <String, String>{
      '${cachePrefix}local_vault.enc': '***not-base64***',
    };
    final cache = PrefixedStringCacheStorage(
      backend: _FakeBrowserStorageBackend(backingMap),
      prefix: cachePrefix,
    );

    await expectLater(
      cache.readBytes('local_vault.enc'),
      throwsA(isA<CacheIntegrityException>()),
    );
  });
}
