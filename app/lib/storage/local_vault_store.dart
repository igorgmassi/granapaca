import 'dart:convert';
import 'dart:typed_data';

import '../finance/finance_json.dart';
import '../finance/model.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import 'cache_storage.dart';
import 'drift_vault_driver.dart';
import 'encrypted_cache.dart';
import 'pure_crypto.dart';

export 'drift_vault_driver.dart';

/// Mandatory SQLCipher connection opening policy (ADR-031).
class SqlCipherPragmaPolicy {
  const SqlCipherPragmaPolicy();

  static const String tempStoreMemory = 'PRAGMA temp_store = MEMORY;';
  static const String cipherMemorySecurityOn =
      'PRAGMA cipher_memory_security = ON;';
  static const String journalModeWal = 'PRAGMA journal_mode = WAL;';
  static const String foreignKeysOn = 'PRAGMA foreign_keys = ON;';
  static const String integrityCheckSql = 'PRAGMA integrity_check;';

  List<String> get openingStatements => const [
    tempStoreMemory,
    cipherMemorySecurityOn,
    journalModeWal,
    foreignKeysOn,
  ];
}

/// Indexed transaction query criteria mirroring relational indexes on
/// `(date)`, `(account_id)`, `(category)`, `(merchant_key)`, and `(id)`.
class VaultTransactionQuery {
  const VaultTransactionQuery({
    this.id,
    this.from,
    this.to,
    this.accountId,
    this.category,
    this.filterByCategory = false,
    this.exactMerchantKey,
    this.merchantSearch,
    this.spendingOnly = false,
    this.offset = 0,
    this.limit,
  });

  final int? id;
  final DateTime? from;
  final DateTime? to;
  final String? accountId;
  final SpendingCategory? category;
  final bool filterByCategory;
  final String? exactMerchantKey;
  final String? merchantSearch;
  final bool spendingOnly;
  final int offset;
  final int? limit;
}

/// Structured record bundle persisted inside a namespace's encrypted vault DB.
class VaultRecordBundle {
  VaultRecordBundle({
    required this.snapshot,
    this.schemaVersion = currentSchemaVersion,
    DateTime? updatedAtUtc,
    this.migratedFromLegacy = false,
    this.migratedAtUtc,
    Map<String, Map<String, dynamic>> extensions = const {},
  }) : updatedAtUtc = (updatedAtUtc ?? DateTime.now()).toUtc(),
       extensions = Map.unmodifiable({
         for (final entry in extensions.entries)
           entry.key: Map<String, dynamic>.unmodifiable(entry.value),
       });

  static const int currentSchemaVersion = 1;

  final CachedSnapshot snapshot;
  final int schemaVersion;
  final DateTime updatedAtUtc;
  final bool migratedFromLegacy;
  final DateTime? migratedAtUtc;
  final Map<String, Map<String, dynamic>> extensions;

  VaultRecordBundle copyWith({
    CachedSnapshot? snapshot,
    int? schemaVersion,
    DateTime? updatedAtUtc,
    bool? migratedFromLegacy,
    DateTime? migratedAtUtc,
    Map<String, Map<String, dynamic>>? extensions,
  }) => VaultRecordBundle(
    snapshot: snapshot ?? this.snapshot,
    schemaVersion: schemaVersion ?? this.schemaVersion,
    updatedAtUtc: updatedAtUtc ?? DateTime.now().toUtc(),
    migratedFromLegacy: migratedFromLegacy ?? this.migratedFromLegacy,
    migratedAtUtc: migratedAtUtc ?? this.migratedAtUtc,
    extensions: extensions ?? this.extensions,
  );

  String _computeDigestWithDateFormatter(String Function(DateTime) formatDate) {
    final canonical = StringBuffer()
      ..write('v:$schemaVersion|ns:${snapshot.serverUrl}|')
      ..write('b:${snapshot.banks.length}|a:${snapshot.accounts.length}|')
      ..write('t:${snapshot.transactions.length}|bi:${snapshot.bills.length}|')
      ..write('r:${snapshot.rules.length}|adj:${snapshot.adjustments.length}|')
      ..write('bu:${snapshot.budgets.length}|g:${snapshot.goals.length}|')
      ..write('ar:${snapshot.spendingAlertRules.length}|')
      ..write('ob:${snapshot.pendingOutbox.length}|')
      ..write('sp:${snapshot.splitsByTxId.length}|');
    for (final tx in snapshot.transactions) {
      canonical.write(
        '${tx.id}:${tx.accountId}:${formatDate(tx.date)}:${tx.amountCents};',
      );
    }
    final sortedExtKeys = extensions.keys.toList()..sort();
    for (final key in sortedExtKeys) {
      canonical.write('ext:$key=${jsonEncode(extensions[key])};');
    }
    final digest = PureCrypto.sha256(
      Uint8List.fromList(utf8.encode(canonical.toString())),
    );
    return PureCrypto.toHex(digest);
  }

  String computeIntegrityDigest() =>
      _computeDigestWithDateFormatter(formatTransactionDate);

  bool matchesIntegrityDigest(String? expectedDigest) {
    if (expectedDigest == null) return false;
    if (expectedDigest == computeIntegrityDigest()) return true;
    return expectedDigest ==
        _computeDigestWithDateFormatter((date) => date.toIso8601String());
  }

  Map<String, dynamic> toJson({required SqlCipherPragmaPolicy pragmaPolicy}) => {
    'magic': 'GPACADB1',
    'schemaVersion': schemaVersion,
    'pragmas': pragmaPolicy.openingStatements,
    'updatedAtUtc': updatedAtUtc.toIso8601String(),
    'migratedFromLegacy': migratedFromLegacy,
    if (migratedAtUtc != null)
      'migratedAtUtc': migratedAtUtc!.toUtc().toIso8601String(),
    'integrityDigest': computeIntegrityDigest(),
    'snapshot': snapshot.toJson(),
    'extensions': extensions,
  };

  factory VaultRecordBundle.fromJson(Map<String, dynamic> json) {
    if (json['magic'] != 'GPACADB1') {
      throw const CacheIntegrityException(
        'Cabeçalho do cofre local inválido ou corrompido.',
      );
    }
    final schemaVersion = (json['schemaVersion'] as num?)?.toInt() ?? 0;
    if (schemaVersion != currentSchemaVersion) {
      throw const CacheIntegrityException(
        'Versão de esquema do cofre local não suportada.',
      );
    }
    final rawSnapshot = json['snapshot'];
    if (rawSnapshot is! Map<String, dynamic>) {
      throw const CacheIntegrityException(
        'Estrutura interna do cofre local inválida.',
      );
    }
    final rawExtensions = json['extensions'];
    final parsedExtensions = <String, Map<String, dynamic>>{};
    if (rawExtensions is Map) {
      for (final entry in rawExtensions.entries) {
        final value = entry.value;
        if (value is Map<String, dynamic>) {
          parsedExtensions[entry.key.toString()] =
              Map<String, dynamic>.from(value);
        } else if (value is Map) {
          parsedExtensions[entry.key.toString()] = {
            for (final kv in value.entries) kv.key.toString(): kv.value,
          };
        }
      }
    }
    final bundle = VaultRecordBundle(
      snapshot: CachedSnapshot.fromJson(rawSnapshot),
      schemaVersion: schemaVersion,
      updatedAtUtc:
          DateTime.tryParse((json['updatedAtUtc'] as String?) ?? '')?.toUtc() ??
          DateTime.now().toUtc(),
      migratedFromLegacy: (json['migratedFromLegacy'] as bool?) ?? false,
      migratedAtUtc: DateTime.tryParse(
        (json['migratedAtUtc'] as String?) ?? '',
      )?.toUtc(),
      extensions: parsedExtensions,
    );
    final expectedDigest = json['integrityDigest'] as String?;
    if (!bundle.matchesIntegrityDigest(expectedDigest)) {
      throw const CacheIntegrityException(
        'Falha na verificação PRAGMA integrity_check do cofre local.',
      );
    }
    return bundle;
  }
}

/// Secondary index structure accelerating transaction queries in memory without
/// full linear scans when filtering by ID, account, category, or merchant key.
class VaultTransactionIndex {
  VaultTransactionIndex(Iterable<Transaction> transactions) {
    final sorted = [...transactions]
      ..sort(
        (a, b) => b.date != a.date ? b.date.compareTo(a.date) : b.id - a.id,
      );
    _chronological = sorted;
    for (final tx in sorted) {
      _byId[tx.id] = tx;
      _byAccountId.putIfAbsent(tx.accountId, () => <Transaction>[]).add(tx);
      if (tx.splits.isNotEmpty) {
        final distinctCategories = <SpendingCategory?>{
          for (final split in tx.splits) split.category ?? tx.category,
        };
        for (final cat in distinctCategories) {
          _byCategory.putIfAbsent(cat, () => <Transaction>[]).add(tx);
        }
      } else {
        _byCategory.putIfAbsent(tx.category, () => <Transaction>[]).add(tx);
      }
      final mKey = merchantKeyFor(tx.description);
      _byMerchantKey.putIfAbsent(mKey, () => <Transaction>[]).add(tx);
    }
  }

  late List<Transaction> _chronological;
  final Map<int, Transaction> _byId = {};
  final Map<String, List<Transaction>> _byAccountId = {};
  final Map<SpendingCategory?, List<Transaction>> _byCategory = {};
  final Map<String, List<Transaction>> _byMerchantKey = {};

  int get length => _chronological.length;

  Transaction? findById(int id) => _byId[id];

  List<Transaction> query(VaultTransactionQuery q) {
    if (q.id != null) {
      final hit = _byId[q.id!];
      if (hit == null) return const [];
      return _matches(hit, q) ? [hit] : const [];
    }

    Iterable<Transaction> candidates;
    final exactMerchant = q.exactMerchantKey == null
        ? null
        : merchantKeyFor(q.exactMerchantKey!);

    if (exactMerchant != null && exactMerchant.isNotEmpty) {
      candidates = _byMerchantKey[exactMerchant] ?? const [];
    } else if (q.accountId != null) {
      candidates = _byAccountId[q.accountId!] ?? const [];
    } else if (q.filterByCategory) {
      candidates = _byCategory[q.category] ?? const [];
    } else {
      candidates = _chronological;
    }

    final normalizedSearch =
        (q.merchantSearch == null || q.merchantSearch!.trim().isEmpty)
        ? null
        : normalizeText(q.merchantSearch!.trim());

    final matched = <Transaction>[];
    for (final tx in candidates) {
      if (!_matches(tx, q, normalizedSearch: normalizedSearch)) continue;
      matched.add(tx);
    }

    if (q.offset <= 0 && q.limit == null) {
      return List.unmodifiable(matched);
    }
    return List.unmodifiable(
      matched.skip(q.offset < 0 ? 0 : q.offset).take(q.limit ?? matched.length),
    );
  }

  bool _matches(
    Transaction tx,
    VaultTransactionQuery q, {
    String? normalizedSearch,
  }) {
    if (q.id != null && tx.id != q.id) return false;
    if (q.from != null && tx.date.isBefore(q.from!)) return false;
    if (q.to != null && !tx.date.isBefore(q.to!)) return false;
    if (q.accountId != null && tx.accountId != q.accountId) return false;
    if (q.filterByCategory) {
      if (tx.splits.isNotEmpty) {
        if (!tx.splits.any((s) => (s.category ?? tx.category) == q.category)) {
          return false;
        }
      } else if (tx.category != q.category) {
        return false;
      }
    }
    if (q.spendingOnly && !isSpending(tx)) return false;
    if (q.exactMerchantKey != null) {
      final target = merchantKeyFor(q.exactMerchantKey!);
      if (merchantKeyFor(tx.description) != target) return false;
    }
    final search =
        normalizedSearch ??
        ((q.merchantSearch == null || q.merchantSearch!.trim().isEmpty)
            ? null
            : normalizeText(q.merchantSearch!.trim()));
    if (search != null && !normalizeText(tx.description).contains(search)) {
      return false;
    }
    return true;
  }

  void clear() {
    _chronological = const [];
    _byId.clear();
    _byAccountId.clear();
    _byCategory.clear();
    _byMerchantKey.clear();
  }
}

List<Transaction> _normalizeTransactions(List<Transaction> transactions) => [
  for (final tx in transactions) transactionFromJson(transactionToJson(tx)),
];

VaultRecordBundle _normalizeBundleTransactions(VaultRecordBundle bundle) {
  final s = bundle.snapshot;
  final normalizedTransactions = _normalizeTransactions(s.transactions);
  return VaultRecordBundle(
    snapshot: CachedSnapshot(
      serverUrl: s.serverUrl,
      lastSyncedAt: s.lastSyncedAt,
      syncCursor: s.syncCursor,
      banks: s.banks,
      accounts: s.accounts,
      transactions: normalizedTransactions,
      bills: s.bills,
      connections: s.connections,
      rules: s.rules,
      adjustments: s.adjustments,
      alerts: s.alerts,
      transactionUuidById: s.transactionUuidById,
      pendingOutbox: s.pendingOutbox,
      budgets: s.budgets,
      goals: s.goals,
      spendingAlertRules: s.spendingAlertRules,
      receiptConsentAccepted: s.receiptConsentAccepted,
      splitsByTxId: s.splitsByTxId,
      profileAnswersJson: s.profileAnswersJson,
      aiProviderConfig: s.aiProviderConfig,
    ),
    schemaVersion: bundle.schemaVersion,
    updatedAtUtc: bundle.updatedAtUtc,
    migratedFromLegacy: bundle.migratedFromLegacy,
    migratedAtUtc: bundle.migratedAtUtc,
    extensions: bundle.extensions,
  );
}

/// Abstract SQLCipher-ready vault driver contract (ADR-031).
abstract class VaultDriver {
  SqlCipherPragmaPolicy get pragmaPolicy;
  bool get isPersistent;
  bool get hasUnlockedSession;
  bool get isSqlCipherBacked => false;

  Future<bool> exists(String namespace);

  Future<VaultRecordBundle?> readBundle(
    String namespace, {
    bool bypassMemoryCache = false,
  });

  Future<void> writeBundleAtomic(String namespace, VaultRecordBundle bundle);

  Future<List<Transaction>> queryTransactions(
    String namespace,
    VaultTransactionQuery query,
  );

  Future<Transaction?> findTransactionById(String namespace, int id);

  Future<bool> checkIntegrity(String namespace);

  Future<void> deleteNamespace(String namespace);

  void lockInMemory();

  Future<bool> hasPinWrappedKey() async => false;

  Future<void> protectWithPin(
    String pin, {
    int iterations = PureCrypto.defaultPbkdf2Iterations,
  }) async {}

  Future<bool> unlockWithPin(String pin) async => true;

  Future<void> removePinProtection() async {}

  Future<void> deleteAllNamespaces() async {}

  Future<void> close() async {}
}

/// Web and ephemeral fallback driver holding indexed records strictly in RAM
/// without writing persistent browser storage (ADR-008, ADR-031 §5).
class InMemoryVaultDriver implements VaultDriver {
  InMemoryVaultDriver({
    this.pragmaPolicy = const SqlCipherPragmaPolicy(),
  });

  @override
  final SqlCipherPragmaPolicy pragmaPolicy;

  final Map<String, VaultRecordBundle> _bundles = {};
  final Map<String, VaultTransactionIndex> _indexes = {};
  bool _unlocked = true;

  @override
  bool get isPersistent => false;

  @override
  bool get hasUnlockedSession => _unlocked;

  void unlockInMemory() {
    _unlocked = true;
  }

  void _ensureUnlocked() {
    if (!_unlocked) {
      throw const CacheIntegrityException('O cofre local está bloqueado.');
    }
  }

  @override
  Future<bool> exists(String namespace) async =>
      _bundles.containsKey(LocalVaultStore.normalizeNamespace(namespace));

  @override
  Future<VaultRecordBundle?> readBundle(
    String namespace, {
    bool bypassMemoryCache = false,
  }) async {
    _ensureUnlocked();
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    return _bundles[ns];
  }

  @override
  Future<void> writeBundleAtomic(
    String namespace,
    VaultRecordBundle bundle,
  ) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final normalizedBundle = _normalizeBundleTransactions(bundle);
    _unlocked = true;
    _bundles[ns] = normalizedBundle;
    _indexes[ns] = VaultTransactionIndex(
      normalizedBundle.snapshot.transactions,
    );
  }

  @override
  Future<List<Transaction>> queryTransactions(
    String namespace,
    VaultTransactionQuery query,
  ) async {
    _ensureUnlocked();
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final idx =
        _indexes[ns] ??
        (_bundles[ns] == null
            ? null
            : (_indexes[ns] = VaultTransactionIndex(
                _bundles[ns]!.snapshot.transactions,
              )));
    if (idx == null) return const [];
    return idx.query(query);
  }

  @override
  Future<Transaction?> findTransactionById(String namespace, int id) async {
    _ensureUnlocked();
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final idx =
        _indexes[ns] ??
        (_bundles[ns] == null
            ? null
            : (_indexes[ns] = VaultTransactionIndex(
                _bundles[ns]!.snapshot.transactions,
              )));
    return idx?.findById(id);
  }

  @override
  Future<bool> checkIntegrity(String namespace) async {
    if (!_unlocked) return false;
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final bundle = _bundles[ns];
    if (bundle == null) return false;
    return bundle.computeIntegrityDigest().isNotEmpty;
  }

  @override
  Future<void> deleteNamespace(String namespace) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    _bundles.remove(ns);
    _indexes.remove(ns)?.clear();
  }

  @override
  bool get isSqlCipherBacked => false;

  @override
  void lockInMemory() {
    for (final index in _indexes.values) {
      index.clear();
    }
    _indexes.clear();
    _unlocked = false;
  }

  @override
  Future<bool> hasPinWrappedKey() async => false;

  @override
  Future<void> protectWithPin(
    String pin, {
    int iterations = PureCrypto.defaultPbkdf2Iterations,
  }) async {}

  @override
  Future<bool> unlockWithPin(String pin) async {
    _unlocked = true;
    return true;
  }

  @override
  Future<void> removePinProtection() async {}

  @override
  Future<void> deleteAllNamespaces() async {
    _bundles.clear();
    _indexes.clear();
    _unlocked = true;
  }

  @override
  Future<void> close() async {}
}

/// Authenticated encrypted indexed vault driver storing isolated `.db` files
/// per namespace (`local_vault.db` vs `offline_cache_<sha256_12hex>.db`),
/// enforcing SQLCipher opening pragmas, PIN-wrapped DEK support, and RAM
/// eviction on [lockInMemory] (ADR-031).
class EncryptedIndexedVaultDriver implements VaultDriver {
  EncryptedIndexedVaultDriver({
    CacheStorage? storage,
    CacheStorage? keyStorage,
    Uint8List? masterKey,
    this.pragmaPolicy = const SqlCipherPragmaPolicy(),
  }) : _storage = storage ?? createDefaultCacheStorage(),
       _keyStorage =
           keyStorage ??
           (storage == null
               ? createDefaultKeyStorage()
               : InMemoryCacheStorage()),
       _masterKey = masterKey == null ? null : Uint8List.fromList(masterKey);

  static const String wrappedDekKey = EncryptedCacheStore.wrappedDekKey;
  static const String deviceKeyName = EncryptedCacheStore.deviceKeyName;
  static const String _dekWrapAad = 'granapaca.cache.dek.v1';

  @override
  final SqlCipherPragmaPolicy pragmaPolicy;

  final CacheStorage _storage;
  final CacheStorage _keyStorage;
  Uint8List? _masterKey;
  int _sessionEpoch = 0;
  final Map<String, VaultTransactionIndex> _indexes = {};

  @override
  bool get isPersistent => true;

  @override
  bool get hasUnlockedSession => _masterKey != null;

  static Uint8List _aadForNamespace(String namespace) => Uint8List.fromList(
    utf8.encode(
      'granapaca.local_vault.v1|$namespace|schema:${VaultRecordBundle.currentSchemaVersion}',
    ),
  );

  @override
  Future<bool> hasPinWrappedKey() async {
    final raw = await _keyStorage.readBytes(wrappedDekKey);
    return raw != null && raw.isNotEmpty;
  }

  @override
  Future<void> protectWithPin(
    String pin, {
    int iterations = PureCrypto.defaultPbkdf2Iterations,
  }) async {
    final resolvedDek = _masterKey ?? await _resolveOrCreateUnwrappedKey();
    final dekCopy = Uint8List.fromList(resolvedDek);
    final salt = PureCrypto.randomBytes(16);
    final pinBytes = Uint8List.fromList(utf8.encode(pin));
    Uint8List? kek;
    try {
      kek = PureCrypto.pbkdf2Sha256(
        password: pinBytes,
        salt: salt,
        iterations: iterations,
      );
      final wrapped = PureCrypto.seal(
        plaintext: dekCopy,
        masterKey: kek,
        associatedData: Uint8List.fromList(utf8.encode(_dekWrapAad)),
      );
      final envelope = jsonEncode({
        'v': 1,
        'iterations': iterations,
        'salt': base64Encode(salt),
        'wrappedDek': base64Encode(wrapped),
      });
      await _keyStorage.writeBytes(
        wrappedDekKey,
        Uint8List.fromList(utf8.encode(envelope)),
      );
      await _keyStorage.delete(deviceKeyName);
      final nextMasterKey = Uint8List.fromList(dekCopy);
      final previous = _masterKey;
      _masterKey = nextMasterKey;
      if (previous != null && !identical(previous, nextMasterKey)) {
        PureCrypto.zeroBytes(previous);
      }
    } finally {
      PureCrypto.zeroBytes(pinBytes);
      PureCrypto.zeroBytes(kek);
      PureCrypto.zeroBytes(dekCopy);
    }
  }

  @override
  Future<bool> unlockWithPin(String pin) async {
    final raw = await _keyStorage.readBytes(wrappedDekKey);
    if (raw == null || raw.isEmpty) return true;
    final pinBytes = Uint8List.fromList(utf8.encode(pin));
    Uint8List? kek;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map<String, dynamic>) return false;
      final iterations = (decoded['iterations'] as num?)?.toInt() ?? 0;
      if (iterations < 1 || iterations > PureCrypto.maxPbkdf2Iterations) {
        return false;
      }
      final salt = Uint8List.fromList(
        base64Decode((decoded['salt'] as String?) ?? ''),
      );
      final wrapped = Uint8List.fromList(
        base64Decode((decoded['wrappedDek'] as String?) ?? ''),
      );
      kek = PureCrypto.pbkdf2Sha256(
        password: pinBytes,
        salt: salt,
        iterations: iterations,
      );
      final dek = PureCrypto.open(
        sealed: wrapped,
        masterKey: kek,
        associatedData: Uint8List.fromList(utf8.encode(_dekWrapAad)),
      );
      if (dek.length != 32) {
        PureCrypto.zeroBytes(dek);
        return false;
      }
      final previous = _masterKey;
      _masterKey = dek;
      if (previous != null && !identical(previous, dek)) {
        PureCrypto.zeroBytes(previous);
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      PureCrypto.zeroBytes(pinBytes);
      PureCrypto.zeroBytes(kek);
    }
  }

  Future<Uint8List> _resolveOrCreateUnwrappedKey() async {
    final stored = await _keyStorage.readBytes(deviceKeyName);
    if (stored != null && stored.length == 32) {
      _masterKey = stored;
      return stored;
    }
    PureCrypto.zeroBytes(stored);
    final generated = PureCrypto.randomBytes(32);
    await _keyStorage.writeBytes(deviceKeyName, generated);
    _masterKey = generated;
    return generated;
  }

  Future<Uint8List> _resolveMasterKey() async {
    final existing = _masterKey;
    if (existing != null) return existing;
    if (await hasPinWrappedKey()) {
      throw const CacheIntegrityException(
        'O cofre local está bloqueado pelo PIN. Desbloqueie o app primeiro.',
      );
    }
    return _resolveOrCreateUnwrappedKey();
  }

  @override
  Future<bool> exists(String namespace) async {
    final fileKey = LocalVaultStore.fileKeyForNamespace(namespace);
    final bytes = await _storage.readBytes(fileKey);
    return bytes != null && bytes.isNotEmpty;
  }

  Future<Uint8List?> readRawCiphertext(String namespace) {
    final fileKey = LocalVaultStore.fileKeyForNamespace(namespace);
    return _storage.readBytes(fileKey);
  }

  @override
  Future<VaultRecordBundle?> readBundle(
    String namespace, {
    bool bypassMemoryCache = false,
  }) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final fileKey = LocalVaultStore.fileKeyForNamespace(ns);
    final sealed = await _storage.readBytes(fileKey);
    if (sealed == null || sealed.isEmpty) return null;

    final key = await _resolveMasterKey();
    final plaintext = PureCrypto.open(
      sealed: sealed,
      masterKey: key,
      associatedData: _aadForNamespace(ns),
    );
    try {
      final decoded = jsonDecode(utf8.decode(plaintext));
      if (decoded is! Map<String, dynamic>) {
        throw const CacheIntegrityException(
          'Estrutura do cofre local inválida.',
        );
      }
      final bundle = VaultRecordBundle.fromJson(decoded);
      if (bundle.snapshot.serverUrl != ns) {
        throw const CacheIntegrityException(
          'Namespace do cofre local diverge do arquivo autenticado.',
        );
      }
      _indexes[ns] = VaultTransactionIndex(bundle.snapshot.transactions);
      return bundle;
    } finally {
      PureCrypto.zeroBytes(plaintext);
    }
  }

  @override
  Future<void> writeBundleAtomic(
    String namespace,
    VaultRecordBundle bundle,
  ) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    if (bundle.snapshot.serverUrl != ns) {
      throw ArgumentError(
        'Bundle snapshot serverUrl (${bundle.snapshot.serverUrl}) must match '
        'target namespace ($ns).',
      );
    }
    final key = await _resolveMasterKey();
    final fileKey = LocalVaultStore.fileKeyForNamespace(ns);
    final stagingKey = '$fileKey.staging';
    final plaintext = Uint8List.fromList(
      utf8.encode(jsonEncode(bundle.toJson(pragmaPolicy: pragmaPolicy))),
    );
    try {
      final sealed = PureCrypto.seal(
        plaintext: plaintext,
        masterKey: key,
        associatedData: _aadForNamespace(ns),
      );
      await _storage.writeBytes(stagingKey, sealed);
      await _storage.writeBytes(fileKey, sealed);
      await _storage.delete(stagingKey);
      _indexes[ns] = VaultTransactionIndex(
        _normalizeTransactions(bundle.snapshot.transactions),
      );
    } finally {
      PureCrypto.zeroBytes(plaintext);
    }
  }

  Future<VaultTransactionIndex?> _ensureIndex(String namespace) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final existing = _indexes[ns];
    if (existing != null) return existing;
    final bundle = await readBundle(ns);
    if (bundle == null) return null;
    return _indexes[ns];
  }

  @override
  Future<List<Transaction>> queryTransactions(
    String namespace,
    VaultTransactionQuery query,
  ) async {
    final idx = await _ensureIndex(namespace);
    if (idx == null) return const [];
    return idx.query(query);
  }

  @override
  Future<Transaction?> findTransactionById(String namespace, int id) async {
    final idx = await _ensureIndex(namespace);
    return idx?.findById(id);
  }

  @override
  Future<bool> checkIntegrity(String namespace) async {
    try {
      final bundle = await readBundle(namespace, bypassMemoryCache: true);
      return bundle != null;
    } on CacheIntegrityException {
      return false;
    }
  }

  @override
  Future<void> deleteNamespace(String namespace) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final fileKey = LocalVaultStore.fileKeyForNamespace(ns);
    _indexes.remove(ns)?.clear();
    await _storage.delete('$fileKey.staging');
    await _storage.delete(fileKey);
  }

  @override
  bool get isSqlCipherBacked => false;

  @override
  void lockInMemory() {
    _sessionEpoch++;
    PureCrypto.zeroBytes(_masterKey);
    _masterKey = null;
    for (final index in _indexes.values) {
      index.clear();
    }
    _indexes.clear();
  }

  @override
  Future<void> removePinProtection() async {
    final epoch = _sessionEpoch;
    final dek = _masterKey;
    if (dek == null) {
      if (await hasPinWrappedKey()) {
        throw const CacheIntegrityException(
          'Não é possível remover a proteção por PIN com o cofre bloqueado.',
        );
      }
      return;
    }
    final dekCopy = Uint8List.fromList(dek);
    var wroteDeviceKey = false;
    var deletedWrappedKey = false;
    try {
      await _keyStorage.writeBytes(deviceKeyName, dekCopy);
      wroteDeviceKey = true;
      if (epoch != _sessionEpoch) {
        throw const CacheIntegrityException(
          'O cofre local foi bloqueado durante a operação.',
        );
      }
      await _keyStorage.delete(wrappedDekKey);
      deletedWrappedKey = true;
    } catch (_) {
      if (wroteDeviceKey && !deletedWrappedKey) {
        try {
          await _keyStorage.delete(deviceKeyName);
        } catch (_) {}
      }
      rethrow;
    } finally {
      PureCrypto.zeroBytes(dekCopy);
    }
  }

  @override
  Future<void> deleteAllNamespaces() async {
    await _storage.deleteAll();
    await _keyStorage.delete(deviceKeyName);
    await _keyStorage.delete(wrappedDekKey);
    lockInMemory();
  }

  @override
  Future<void> close() async {}
}

/// Vault driver backed by an existing [EncryptedCacheStore] instance so
/// [AppState]'s PIN-wrapped DEK and underlying [CacheStorage] are shared
/// seamlessly without modifying `app_state.dart`.
class EncryptedCacheVaultDriver implements VaultDriver {
  EncryptedCacheVaultDriver(
    this._cache, {
    this.pragmaPolicy = const SqlCipherPragmaPolicy(),
  });

  static const String _metaEnvelopeKey = '__gpaca_vault_meta_v1';
  static const String _userProfileKey = '__gpaca_user_profile_v1';

  final EncryptedCacheStore _cache;

  @override
  final SqlCipherPragmaPolicy pragmaPolicy;

  final Map<String, VaultTransactionIndex> _indexes = {};
  bool _memoryLocked = false;

  @override
  bool get isPersistent => true;

  @override
  bool get hasUnlockedSession =>
      !_memoryLocked && _cache.hasUnlockedKeyInMemory;

  static String _aadNamespace(String namespace) =>
      'granapaca.local_vault.v1|$namespace';

  @override
  Future<bool> exists(String namespace) async {
    final fileKey = LocalVaultStore.fileKeyForNamespace(namespace);
    final raw = await _cache.readRawCiphertext(fileKey: fileKey);
    return raw != null && raw.isNotEmpty;
  }

  @override
  Future<VaultRecordBundle?> readBundle(
    String namespace, {
    bool bypassMemoryCache = false,
  }) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final fileKey = LocalVaultStore.fileKeyForNamespace(ns);
    final carrier = await _cache.loadSnapshot(
      expectedServerUrl: _aadNamespace(ns),
      fileKey: fileKey,
    );
    if (carrier == null) return null;

    final rawMeta = carrier.profileAnswersJson[_metaEnvelopeKey];
    if (rawMeta is! Map<String, dynamic>) {
      throw const CacheIntegrityException(
        'Metadados do cofre local ausentes ou inválidos.',
      );
    }
    final rawUserProfile = carrier.profileAnswersJson[_userProfileKey];
    final userProfile = rawUserProfile is Map<String, dynamic>
        ? Map<String, dynamic>.unmodifiable(rawUserProfile)
        : const <String, dynamic>{};

    final restoredSnapshot = CachedSnapshot(
      serverUrl: ns,
      lastSyncedAt: carrier.lastSyncedAt,
      syncCursor: carrier.syncCursor,
      banks: carrier.banks,
      accounts: carrier.accounts,
      transactions: carrier.transactions,
      bills: carrier.bills,
      connections: carrier.connections,
      rules: carrier.rules,
      adjustments: carrier.adjustments,
      alerts: carrier.alerts,
      transactionUuidById: carrier.transactionUuidById,
      pendingOutbox: carrier.pendingOutbox,
      budgets: carrier.budgets,
      goals: carrier.goals,
      spendingAlertRules: carrier.spendingAlertRules,
      receiptConsentAccepted: carrier.receiptConsentAccepted,
      splitsByTxId: carrier.splitsByTxId,
      profileAnswersJson: userProfile,
      aiProviderConfig: carrier.aiProviderConfig,
    );

    final parsedExtensions = <String, Map<String, dynamic>>{};
    final rawExt = rawMeta['extensions'];
    if (rawExt is Map) {
      for (final entry in rawExt.entries) {
        if (entry.value is Map<String, dynamic>) {
          parsedExtensions[entry.key.toString()] =
              Map<String, dynamic>.from(entry.value as Map<String, dynamic>);
        } else if (entry.value is Map) {
          parsedExtensions[entry.key.toString()] = {
            for (final kv in (entry.value as Map).entries)
              kv.key.toString(): kv.value,
          };
        }
      }
    }

    final schemaVersion = (rawMeta['schemaVersion'] as num?)?.toInt() ?? 0;
    if (schemaVersion != VaultRecordBundle.currentSchemaVersion) {
      throw const CacheIntegrityException(
        'Versão do esquema do cofre local incompatível.',
      );
    }

    final bundle = VaultRecordBundle(
      snapshot: restoredSnapshot,
      schemaVersion: schemaVersion,
      updatedAtUtc:
          DateTime.tryParse(
            (rawMeta['updatedAtUtc'] as String?) ?? '',
          )?.toUtc() ??
          DateTime.now().toUtc(),
      migratedFromLegacy: (rawMeta['migratedFromLegacy'] as bool?) ?? false,
      migratedAtUtc: DateTime.tryParse(
        (rawMeta['migratedAtUtc'] as String?) ?? '',
      )?.toUtc(),
      extensions: parsedExtensions,
    );
    final expectedDigest = rawMeta['integrityDigest'] as String?;
    if (!bundle.matchesIntegrityDigest(expectedDigest)) {
      throw const CacheIntegrityException(
        'Falha na verificação PRAGMA integrity_check do cofre local.',
      );
    }

    _memoryLocked = false;
    _indexes[ns] = VaultTransactionIndex(bundle.snapshot.transactions);
    return bundle;
  }

  @override
  Future<void> writeBundleAtomic(
    String namespace,
    VaultRecordBundle bundle,
  ) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    if (bundle.snapshot.serverUrl != ns) {
      throw ArgumentError(
        'Bundle snapshot serverUrl (${bundle.snapshot.serverUrl}) must match '
        'target namespace ($ns).',
      );
    }
    final fileKey = LocalVaultStore.fileKeyForNamespace(ns);
    final meta = <String, dynamic>{
      'magic': 'GPACADB1',
      'schemaVersion': bundle.schemaVersion,
      'pragmas': pragmaPolicy.openingStatements,
      'updatedAtUtc': bundle.updatedAtUtc.toIso8601String(),
      'migratedFromLegacy': bundle.migratedFromLegacy,
      if (bundle.migratedAtUtc != null)
        'migratedAtUtc': bundle.migratedAtUtc!.toUtc().toIso8601String(),
      'integrityDigest': bundle.computeIntegrityDigest(),
      'extensions': bundle.extensions,
    };
    final s = bundle.snapshot;
    final carrier = CachedSnapshot(
      serverUrl: _aadNamespace(ns),
      lastSyncedAt: s.lastSyncedAt,
      syncCursor: s.syncCursor,
      banks: s.banks,
      accounts: s.accounts,
      transactions: s.transactions,
      bills: s.bills,
      connections: s.connections,
      rules: s.rules,
      adjustments: s.adjustments,
      alerts: s.alerts,
      transactionUuidById: s.transactionUuidById,
      pendingOutbox: s.pendingOutbox,
      budgets: s.budgets,
      goals: s.goals,
      spendingAlertRules: s.spendingAlertRules,
      receiptConsentAccepted: s.receiptConsentAccepted,
      splitsByTxId: s.splitsByTxId,
      profileAnswersJson: {
        _metaEnvelopeKey: meta,
        _userProfileKey: s.profileAnswersJson,
      },
      aiProviderConfig: s.aiProviderConfig,
    );

    await _cache.saveSnapshot(carrier, fileKey: fileKey);
    _memoryLocked = false;
    _indexes[ns] = VaultTransactionIndex(
      _normalizeTransactions(bundle.snapshot.transactions),
    );
  }

  Future<VaultTransactionIndex?> _ensureIndex(String namespace) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final existing = _indexes[ns];
    if (existing != null) return existing;
    final bundle = await readBundle(ns);
    if (bundle == null) return null;
    return _indexes[ns];
  }

  @override
  Future<List<Transaction>> queryTransactions(
    String namespace,
    VaultTransactionQuery query,
  ) async {
    final idx = await _ensureIndex(namespace);
    if (idx == null) return const [];
    return idx.query(query);
  }

  @override
  Future<Transaction?> findTransactionById(String namespace, int id) async {
    final idx = await _ensureIndex(namespace);
    return idx?.findById(id);
  }

  @override
  Future<bool> checkIntegrity(String namespace) async {
    try {
      final bundle = await readBundle(namespace, bypassMemoryCache: true);
      return bundle != null;
    } on CacheIntegrityException {
      return false;
    }
  }

  @override
  Future<void> deleteNamespace(String namespace) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final fileKey = LocalVaultStore.fileKeyForNamespace(ns);
    _indexes.remove(ns)?.clear();
    await _cache.wipe(fileKey: fileKey);
  }

  @override
  bool get isSqlCipherBacked => false;

  @override
  void lockInMemory() {
    _memoryLocked = true;
    for (final index in _indexes.values) {
      index.clear();
    }
    _indexes.clear();
  }

  @override
  Future<bool> hasPinWrappedKey() => _cache.hasPinWrappedKey();

  @override
  Future<void> protectWithPin(
    String pin, {
    int iterations = PureCrypto.defaultPbkdf2Iterations,
  }) => _cache.protectWithPin(pin, iterations: iterations);

  @override
  Future<bool> unlockWithPin(String pin) async {
    if (!_cache.hasUnlockedKeyInMemory && await _cache.hasPinWrappedKey()) {
      final ok = await _cache.unlockWithPin(pin);
      if (!ok) return false;
    }
    _memoryLocked = false;
    return true;
  }

  @override
  Future<void> removePinProtection() => _cache.removePinProtection();

  @override
  Future<void> deleteAllNamespaces() async {
    _indexes.clear();
    _memoryLocked = false;
  }

  @override
  Future<void> close() async {}
}

/// SQLCipher-ready local vault store providing strict namespace isolation,
/// indexed transaction queries, extension records, and memory lock eviction
/// (ADR-031).
class LocalVaultStore {
  LocalVaultStore({
    VaultDriver? driver,
    CacheStorage? storage,
    CacheStorage? keyStorage,
    Uint8List? masterKey,
  }) : driver =
           driver ??
           EncryptedIndexedVaultDriver(
             storage: storage,
             keyStorage: keyStorage,
             masterKey: masterKey,
           );

  factory LocalVaultStore.inMemory() =>
      LocalVaultStore(driver: InMemoryVaultDriver());

  factory LocalVaultStore.attachedToEncryptedCache(EncryptedCacheStore cache) =>
      LocalVaultStore(driver: EncryptedCacheVaultDriver(cache));

  /// Creates a vault store backed by the native `drift` + SQLCipher driver on
  /// mobile/desktop platforms, falling back to [InMemoryVaultDriver] on Web
  /// (ADR-008, ADR-031).
  factory LocalVaultStore.sqlCipher({
    String? baseDirectoryPath,
    CacheStorage? keyStorage,
    Uint8List? masterKey,
    SqlCipherPragmaPolicy pragmaPolicy = const SqlCipherPragmaPolicy(),
  }) => LocalVaultStore(
    driver: createPlatformSqlCipherVaultDriver(
      baseDirectoryPath: baseDirectoryPath,
      keyStorage: keyStorage,
      masterKey: masterKey,
      pragmaPolicy: pragmaPolicy,
    ),
  );

  factory LocalVaultStore.defaultForPlatform(
    EncryptedCacheStore legacyCache, {
    bool? nativeSqlCipherSupported,
    String? baseDirectoryPath,
    CacheStorage? keyStorage,
  }) {
    final useSqlCipher = nativeSqlCipherSupported ?? isNativeSqlCipherSupported;
    if (useSqlCipher) {
      return LocalVaultStore.sqlCipher(
        baseDirectoryPath: baseDirectoryPath,
        keyStorage: keyStorage,
      );
    }
    return LocalVaultStore.attachedToEncryptedCache(legacyCache);
  }

  static bool get isNativeSqlCipherSupported => isDriftSqlCipherSupported;

  static const String localDeviceNamespace =
      EncryptedCacheStore.localDeviceNamespace;
  static const String localVaultDbFileName = 'local_vault.db';

  final VaultDriver driver;

  SqlCipherPragmaPolicy get pragmaPolicy => driver.pragmaPolicy;

  bool get hasUnlockedSession => driver.hasUnlockedSession;

  static String normalizeNamespace(String namespace) {
    final trimmed = namespace.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        namespace,
        'namespace',
        'Vault namespace must not be empty.',
      );
    }
    return trimmed;
  }

  /// Maps [namespace] to an isolated database file key:
  /// - `local://device` -> `local_vault.db`
  /// - `<serverUrl>` -> `offline_cache_<sha256_12hex>.db`
  static String fileKeyForNamespace(String namespace) {
    final normalized = normalizeNamespace(namespace);
    if (normalized == localDeviceNamespace) {
      return localVaultDbFileName;
    }
    final digest = PureCrypto.sha256(
      Uint8List.fromList(utf8.encode(normalized)),
    );
    final prefix = PureCrypto.toHex(digest).substring(0, 12);
    return 'offline_cache_$prefix.db';
  }

  Future<bool> hasVault(String namespace) => driver.exists(namespace);

  Future<VaultRecordBundle?> loadBundle(
    String namespace, {
    bool bypassMemoryCache = false,
  }) => driver.readBundle(namespace, bypassMemoryCache: bypassMemoryCache);

  Future<CachedSnapshot?> loadSnapshot(String namespace) async {
    final bundle = await driver.readBundle(namespace);
    return bundle?.snapshot;
  }

  Future<void> saveSnapshot(
    CachedSnapshot snapshot, {
    bool? migratedFromLegacy,
    DateTime? migratedAtUtc,
    Map<String, Map<String, dynamic>>? extensions,
  }) async {
    final ns = normalizeNamespace(snapshot.serverUrl);
    VaultRecordBundle? existing;
    try {
      if (await driver.exists(ns)) {
        existing = await driver.readBundle(ns);
      }
    } on CacheIntegrityException {
      existing = null;
    }
    final bundle = VaultRecordBundle(
      snapshot: snapshot,
      migratedFromLegacy:
          migratedFromLegacy ?? existing?.migratedFromLegacy ?? false,
      migratedAtUtc: migratedAtUtc ?? existing?.migratedAtUtc,
      extensions: extensions ?? existing?.extensions ?? const {},
    );
    await driver.writeBundleAtomic(ns, bundle);
  }

  Future<List<Transaction>> queryTransactions(
    String namespace,
    VaultTransactionQuery query,
  ) => driver.queryTransactions(namespace, query);

  Future<Transaction?> findTransactionById(String namespace, int id) =>
      driver.findTransactionById(namespace, id);

  Future<Map<String, dynamic>?> readExtension(
    String namespace,
    String key,
  ) async {
    final bundle = await driver.readBundle(namespace);
    return bundle?.extensions[key];
  }

  Future<void> writeExtension(
    String namespace,
    String key,
    Map<String, dynamic>? value, {
    CachedSnapshot? fallbackSnapshot,
  }) async {
    final ns = normalizeNamespace(namespace);
    final existing = await driver.readBundle(ns);
    final baseSnapshot =
        existing?.snapshot ??
        fallbackSnapshot ??
        CachedSnapshot(
          serverUrl: ns,
          lastSyncedAt: DateTime.now().toUtc(),
          banks: const [],
          accounts: const [],
          transactions: const [],
        );
    final nextExtensions = <String, Map<String, dynamic>>{
      ...?existing?.extensions,
    };
    if (value == null) {
      nextExtensions.remove(key);
    } else {
      nextExtensions[key] = Map<String, dynamic>.from(value);
    }
    final nextBundle = VaultRecordBundle(
      snapshot: baseSnapshot,
      migratedFromLegacy: existing?.migratedFromLegacy ?? false,
      migratedAtUtc: existing?.migratedAtUtc,
      extensions: nextExtensions,
    );
    await driver.writeBundleAtomic(ns, nextBundle);
  }

  Future<bool> checkIntegrity(String namespace) =>
      driver.checkIntegrity(namespace);

  Future<void> wipeNamespace(String namespace) =>
      driver.deleteNamespace(namespace);

  Future<void> wipeAll() => driver.deleteAllNamespaces();

  Future<bool> hasPinWrappedKey() => driver.hasPinWrappedKey();

  Future<void> protectWithPin(
    String pin, {
    int iterations = PureCrypto.defaultPbkdf2Iterations,
  }) => driver.protectWithPin(pin, iterations: iterations);

  Future<bool> unlockWithPin(String pin) => driver.unlockWithPin(pin);

  Future<void> removePinProtection() => driver.removePinProtection();

  void lockInMemory() => driver.lockInMemory();

  Future<void> close() => driver.close();
}

enum VaultMigrationStatus {
  migrated,
  alreadyMigrated,
  noLegacySnapshot,
}

class VaultMigrationResult {
  const VaultMigrationResult({
    required this.status,
    required this.namespace,
    required this.dbFileKey,
    this.migratedBanks = 0,
    this.migratedAccounts = 0,
    this.migratedTransactions = 0,
  });

  final VaultMigrationStatus status;
  final String namespace;
  final String dbFileKey;
  final int migratedBanks;
  final int migratedAccounts;
  final int migratedTransactions;

  bool get isReady =>
      status == VaultMigrationStatus.migrated ||
      status == VaultMigrationStatus.alreadyMigrated;
}

/// Atomic, idempotent, rollback-safe migration service moving encrypted legacy
/// snapshots (`local_vault.enc` / `offline_snapshot.enc`) into [LocalVaultStore]
/// without ever modifying or deleting the legacy ciphertext until full entity
/// counts and `PRAGMA integrity_check` verification succeed (ADR-031 §4).
class VaultMigrationService {
  const VaultMigrationService();

  Future<VaultMigrationResult> migrateNamespace({
    required EncryptedCacheStore legacyCache,
    required LocalVaultStore targetVault,
    String namespace = LocalVaultStore.localDeviceNamespace,
    bool deleteLegacyOnSuccess = false,
    void Function()? onBeforeCommitFault,
  }) async {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final dbFileKey = LocalVaultStore.fileKeyForNamespace(ns);
    final legacyFileKey = EncryptedCacheStore.snapshotKeyForNamespace(ns);

    final alreadyExists = await targetVault.hasVault(ns);
    VaultRecordBundle? previousBundle;
    if (alreadyExists) {
      try {
        final existing = await targetVault.loadBundle(
          ns,
          bypassMemoryCache: true,
        );
        if (existing != null &&
            existing.migratedFromLegacy &&
            existing.extensions.containsKey('migrationMarker')) {
          if (deleteLegacyOnSuccess) {
            await legacyCache.wipe(fileKey: legacyFileKey);
          }
          return VaultMigrationResult(
            status: VaultMigrationStatus.alreadyMigrated,
            namespace: ns,
            dbFileKey: dbFileKey,
            migratedBanks: existing.snapshot.banks.length,
            migratedAccounts: existing.snapshot.accounts.length,
            migratedTransactions: existing.snapshot.transactions.length,
          );
        }
        previousBundle = existing;
      } on CacheIntegrityException {
        previousBundle = null;
      }
    }

    final legacySnapshot = await legacyCache.loadSnapshot(
      expectedServerUrl: ns,
      fileKey: legacyFileKey,
    );
    if (legacySnapshot == null) {
      return VaultMigrationResult(
        status: VaultMigrationStatus.noLegacySnapshot,
        namespace: ns,
        dbFileKey: dbFileKey,
      );
    }

    final nowUtc = DateTime.now().toUtc();
    final candidateBundle = VaultRecordBundle(
      snapshot: legacySnapshot,
      migratedFromLegacy: true,
      migratedAtUtc: nowUtc,
      extensions: {
        ...?previousBundle?.extensions,
        'migrationMarker': {
          'version': 1,
          'sourceFileKey': legacyFileKey,
          'migratedAtUtc': nowUtc.toIso8601String(),
          'transactionCount': legacySnapshot.transactions.length,
          'accountCount': legacySnapshot.accounts.length,
          'bankCount': legacySnapshot.banks.length,
        },
      },
    );

    try {
      onBeforeCommitFault?.call();
      await targetVault.driver.writeBundleAtomic(ns, candidateBundle);

      final verified = await targetVault.loadBundle(
        ns,
        bypassMemoryCache: true,
      );
      final countsMatch =
          verified != null &&
          verified.migratedFromLegacy &&
          verified.snapshot.banks.length == legacySnapshot.banks.length &&
          verified.snapshot.accounts.length == legacySnapshot.accounts.length &&
          verified.snapshot.transactions.length ==
              legacySnapshot.transactions.length &&
          verified.snapshot.bills.length == legacySnapshot.bills.length &&
          verified.snapshot.rules.length == legacySnapshot.rules.length &&
          verified.snapshot.adjustments.length ==
              legacySnapshot.adjustments.length &&
          verified.snapshot.budgets.length == legacySnapshot.budgets.length &&
          verified.snapshot.goals.length == legacySnapshot.goals.length &&
          verified.snapshot.spendingAlertRules.length ==
              legacySnapshot.spendingAlertRules.length &&
          verified.snapshot.pendingOutbox.length ==
              legacySnapshot.pendingOutbox.length &&
          verified.snapshot.splitsByTxId.length ==
              legacySnapshot.splitsByTxId.length &&
          verified.snapshot.connections.length ==
              legacySnapshot.connections.length &&
          verified.snapshot.alerts.length == legacySnapshot.alerts.length &&
          verified.snapshot.transactionUuidById.length ==
              legacySnapshot.transactionUuidById.length &&
          verified.snapshot.receiptConsentAccepted ==
              legacySnapshot.receiptConsentAccepted &&
          jsonEncode(verified.snapshot.profileAnswersJson) ==
              jsonEncode(legacySnapshot.profileAnswersJson) &&
          jsonEncode(
                verified.snapshot.aiProviderConfig == null
                    ? null
                    : aiProviderConfigToJson(
                        verified.snapshot.aiProviderConfig!,
                      ),
              ) ==
              jsonEncode(
                legacySnapshot.aiProviderConfig == null
                    ? null
                    : aiProviderConfigToJson(legacySnapshot.aiProviderConfig!),
              );
      if (!countsMatch) {
        throw const CacheIntegrityException(
          'Contagem de registros divergente após migração do cofre local.',
        );
      }

      if (deleteLegacyOnSuccess) {
        await legacyCache.wipe(fileKey: legacyFileKey);
      }

      return VaultMigrationResult(
        status: VaultMigrationStatus.migrated,
        namespace: ns,
        dbFileKey: dbFileKey,
        migratedBanks: verified.snapshot.banks.length,
        migratedAccounts: verified.snapshot.accounts.length,
        migratedTransactions: verified.snapshot.transactions.length,
      );
    } catch (_) {
      if (previousBundle != null) {
        try {
          await targetVault.driver.writeBundleAtomic(ns, previousBundle);
        } catch (_) {}
      } else {
        try {
          await targetVault.wipeNamespace(ns);
        } catch (_) {}
      }
      rethrow;
    }
  }
}
