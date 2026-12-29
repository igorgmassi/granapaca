import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../finance/finance_json.dart';
import '../finance/model.dart';
import '../finance/queries.dart';
import 'cache_storage_base.dart';
import 'cache_storage_io.dart';
import 'encrypted_cache.dart';
import 'local_vault_store.dart';
import 'pure_crypto.dart';

/// Whether native `drift` + SQLCipher persistence is available on this target.
const bool isDriftSqlCipherSupported = true;

/// Creates the native [DriftSqlCipherVaultDriver] on mobile and desktop
/// platforms. Inside `FLUTTER_TEST` without an explicit [baseDirectoryPath],
/// falls back to [InMemoryVaultDriver] so unrelated widget tests never write
/// under the developer's home directory (matching [createDefaultCacheStorage]).
VaultDriver createPlatformSqlCipherVaultDriver({
  String? baseDirectoryPath,
  CacheStorage? keyStorage,
  Uint8List? masterKey,
  SqlCipherPragmaPolicy pragmaPolicy = const SqlCipherPragmaPolicy(),
}) {
  if (baseDirectoryPath == null &&
      Platform.environment.containsKey('FLUTTER_TEST')) {
    return InMemoryVaultDriver(pragmaPolicy: pragmaPolicy);
  }
  return DriftSqlCipherVaultDriver(
    baseDirectory: baseDirectoryPath == null
        ? null
        : Directory(baseDirectoryPath),
    keyStorage: keyStorage,
    masterKey: masterKey,
    pragmaPolicy: pragmaPolicy,
  );
}

/// Relational `drift` database persisted inside a SQLCipher-encrypted file
/// (ADR-031). Monetary amounts are stored as `INTEGER` cents (ADR-013) and
/// timestamps as ISO-8601 `TEXT` (ADR-015) alongside microsecond epoch keys
/// for exact timezone-safe range indexing.
class DriftVaultDatabase extends GeneratedDatabase {
  DriftVaultDatabase(super.executor) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  static const int currentSchemaVersion = 1;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await _createSchemaV1();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 1) {
        await _createSchemaV1();
      }
    },
    beforeOpen: (OpeningDetails details) async {
      await customStatement(SqlCipherPragmaPolicy.foreignKeysOn);
    },
  );

  Future<void> _createSchemaV1() async {
    const ddl = <String>[
      '''
      CREATE TABLE IF NOT EXISTS vault_meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS banks (
        id TEXT PRIMARY KEY,
        sort_order INTEGER NOT NULL,
        name TEXT NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY,
        sort_order INTEGER NOT NULL,
        bank_id TEXT NOT NULL REFERENCES banks(id) ON DELETE CASCADE,
        kind TEXT NOT NULL,
        name TEXT NOT NULL,
        opening_balance_cents INTEGER,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS transactions (
        id INTEGER PRIMARY KEY,
        sort_order INTEGER NOT NULL,
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        tx_date TEXT NOT NULL,
        tx_epoch_us INTEGER NOT NULL,
        description TEXT NOT NULL,
        merchant_key TEXT NOT NULL,
        normalized_description TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        kind TEXT NOT NULL,
        category TEXT,
        has_splits INTEGER NOT NULL DEFAULT 0,
        is_spending INTEGER NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS transaction_splits (
        tx_id INTEGER NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        sort_order INTEGER NOT NULL,
        id TEXT NOT NULL,
        effective_category TEXT,
        amount_cents INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        PRIMARY KEY (tx_id, sort_order)
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS snapshot_splits (
        tx_id INTEGER NOT NULL,
        sort_order INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        PRIMARY KEY (tx_id, sort_order)
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS card_bills (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        sort_order INTEGER NOT NULL,
        year INTEGER NOT NULL,
        month INTEGER NOT NULL,
        closing_date TEXT NOT NULL,
        due_date TEXT NOT NULL,
        total_cents INTEGER NOT NULL,
        is_open INTEGER NOT NULL,
        PRIMARY KEY (account_id, year, month)
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS bank_connections (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS user_rules (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        merchant_key TEXT NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS adjustments (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        tx_id INTEGER NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS alerts (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS transaction_uuids (
        tx_id INTEGER PRIMARY KEY,
        uuid TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS pending_outbox (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS budgets (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        category TEXT NOT NULL,
        limit_cents INTEGER NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS goals (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        target_cents INTEGER NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS spending_alert_rules (
        seq INTEGER PRIMARY KEY,
        id TEXT NOT NULL,
        payload_json TEXT NOT NULL
      );
      ''',
      '''
      CREATE TABLE IF NOT EXISTS vault_extensions (
        key TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL
      );
      ''',
      'CREATE INDEX IF NOT EXISTS idx_transactions_date_id '
          'ON transactions (tx_epoch_us DESC, id DESC);',
      'CREATE INDEX IF NOT EXISTS idx_transactions_account_date '
          'ON transactions (account_id, tx_epoch_us DESC, id DESC);',
      'CREATE INDEX IF NOT EXISTS idx_transactions_category '
          'ON transactions (category, tx_epoch_us DESC, id DESC);',
      'CREATE INDEX IF NOT EXISTS idx_transactions_merchant_key '
          'ON transactions (merchant_key, tx_epoch_us DESC, id DESC);',
      'CREATE INDEX IF NOT EXISTS idx_transaction_splits_category '
          'ON transaction_splits (effective_category, tx_id);',
      'CREATE INDEX IF NOT EXISTS idx_user_rules_merchant_key '
          'ON user_rules (merchant_key);',
    ];
    for (final statement in ddl) {
      await customStatement(statement);
    }
  }
}

/// Native `drift` + SQLCipher [VaultDriver] enforcing page-level encryption,
/// fail-closed `PRAGMA cipher_version` verification, isolated `.db` files per
/// namespace, PIN-wrapped DEK compatibility, ACID transactions, SQL-indexed
/// queries, and immediate RAM eviction on [lockInMemory] (ADR-031).
class DriftSqlCipherVaultDriver implements VaultDriver {
  DriftSqlCipherVaultDriver({
    Directory? baseDirectory,
    CacheStorage? keyStorage,
    Uint8List? masterKey,
    this.pragmaPolicy = const SqlCipherPragmaPolicy(),
    this.restrictPermissions = true,
  }) : _explicitBaseDirectory = baseDirectory,
       _keyStorage =
           keyStorage ??
           (baseDirectory == null
               ? createDefaultKeyStorage()
               : InMemoryCacheStorage()),
       _masterKey = _validatedKeyCopy(masterKey);

  static const String wrappedDekKey = EncryptedCacheStore.wrappedDekKey;
  static const String deviceKeyName = EncryptedCacheStore.deviceKeyName;
  static const String _dekWrapAad = 'granapaca.cache.dek.v1';

  static const String _metaMagic = 'magic';
  static const String _metaSchemaVersion = 'schema_version';
  static const String _metaServerUrl = 'server_url';
  static const String _metaLastSyncedAt = 'last_synced_at';
  static const String _metaSyncCursor = 'sync_cursor';
  static const String _metaReceiptConsent = 'receipt_consent_accepted';
  static const String _metaUpdatedAtUtc = 'updated_at_utc';
  static const String _metaMigratedFromLegacy = 'migrated_from_legacy';
  static const String _metaMigratedAtUtc = 'migrated_at_utc';
  static const String _metaIntegrityDigest = 'integrity_digest';
  static const String _metaProfileAnswers = 'profile_answers_json';
  static const String _metaAiProviderConfig = 'ai_provider_config_json';
  static const String _metaPragmas = 'pragmas_json';

  static Uint8List? _validatedKeyCopy(Uint8List? key) {
    if (key == null) return null;
    if (key.length != 32) {
      throw ArgumentError.value(
        key.length,
        'masterKey.length',
        'SQLCipher master key must be exactly 32 bytes (256 bits).',
      );
    }
    return Uint8List.fromList(key);
  }

  @override
  final SqlCipherPragmaPolicy pragmaPolicy;

  final Directory? _explicitBaseDirectory;
  final CacheStorage _keyStorage;
  final bool restrictPermissions;

  Uint8List? _masterKey;
  int _sessionEpoch = 0;
  final Map<String, DriftVaultDatabase> _openDbs = {};
  final Map<String, Future<void>> _namespaceQueue = {};

  @override
  bool get isPersistent => true;

  @override
  bool get hasUnlockedSession => _masterKey != null;

  @override
  bool get isSqlCipherBacked => true;

  Directory _resolveBaseDirectory() {
    final explicit = _explicitBaseDirectory;
    if (explicit != null) return explicit;
    final baseDir = resolveCacheBaseDir();
    return Directory('$baseDir${Platform.pathSeparator}.granapaca${Platform.pathSeparator}vault');
  }

  /// Resolves the isolated SQLCipher database file path for [namespace].
  File databaseFileForNamespace(String namespace) {
    final fileKey = LocalVaultStore.fileKeyForNamespace(namespace);
    if (!RegExp(r'^[a-z0-9_]+\.db$').hasMatch(fileKey)) {
      throw ArgumentError('Invalid vault database file key.');
    }
    final dir = _resolveBaseDirectory();
    return File('${dir.path}${Platform.pathSeparator}$fileKey');
  }

  Future<void> _chmodIfPosix(String mode, String path) async {
    if (!restrictPermissions || Platform.isWindows) return;
    try {
      await Process.run('chmod', [mode, path]);
    } catch (_) {}
  }

  Future<void> _hardenDbFiles(File dbFile) async {
    if (!restrictPermissions || Platform.isWindows) return;
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final candidate = File('${dbFile.path}$suffix');
      if (await candidate.exists()) {
        await _chmodIfPosix('600', candidate.path);
      }
    }
  }

  Future<T> _runSerialized<T>(String namespace, Future<T> Function() action) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final prev = _namespaceQueue[ns] ?? Future<void>.value();
    final completer = Completer<T>();
    late final Future<void> next;
    next = prev.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (err, stack) {
        completer.completeError(err, stack);
      } finally {
        if (identical(_namespaceQueue[ns], next)) {
          _namespaceQueue.remove(ns);
        }
      }
    });
    _namespaceQueue[ns] = next;
    return completer.future;
  }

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
    final epoch = _sessionEpoch;
    final resolvedDek =
        _masterKey ?? await _resolveOrCreateUnwrappedKey(epoch: epoch);
    _ensureSameSession(epoch);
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
      _ensureSameSession(epoch);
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
    final epoch = _sessionEpoch;
    final raw = await _keyStorage.readBytes(wrappedDekKey);
    if (epoch != _sessionEpoch) return false;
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
      if (epoch != _sessionEpoch) {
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
      _ensureSameSession(epoch);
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

  Future<Uint8List> _resolveOrCreateUnwrappedKey({required int epoch}) async {
    final stored = await _keyStorage.readBytes(deviceKeyName);
    if (epoch != _sessionEpoch) {
      PureCrypto.zeroBytes(stored);
      throw const CacheIntegrityException(
        'O cofre local foi bloqueado durante a operação.',
      );
    }
    if (stored != null && stored.length == 32) {
      _masterKey = stored;
      return stored;
    }
    PureCrypto.zeroBytes(stored);
    final generated = PureCrypto.randomBytes(32);
    await _keyStorage.writeBytes(deviceKeyName, generated);
    if (epoch != _sessionEpoch) {
      PureCrypto.zeroBytes(generated);
      throw const CacheIntegrityException(
        'O cofre local foi bloqueado durante a operação.',
      );
    }
    _masterKey = generated;
    return generated;
  }

  Future<Uint8List> _resolveMasterKey({required int epoch}) async {
    final existing = _masterKey;
    if (existing != null) return existing;
    if (await hasPinWrappedKey()) {
      throw const CacheIntegrityException(
        'O cofre local está bloqueado pelo PIN. Desbloqueie o app primeiro.',
      );
    }
    _ensureSameSession(epoch);
    return _resolveOrCreateUnwrappedKey(epoch: epoch);
  }

  void _ensureSameSession(int epoch) {
    if (epoch != _sessionEpoch) {
      throw const CacheIntegrityException(
        'O cofre local foi bloqueado durante a operação.',
      );
    }
  }

  DriftVaultDatabase _createDatabaseForFile(File dbFile, Uint8List keyCopy) {
    final keyHex = PureCrypto.toHex(keyCopy);
    final executor = NativeDatabase(
      dbFile,
      setup: (rawDb) {
        final cipherRows = rawDb.select('PRAGMA cipher_version;');
        final cipherVersion = cipherRows.isEmpty
            ? ''
            : (cipherRows.first.columnAt(0)?.toString().trim() ?? '');
        if (cipherVersion.isEmpty) {
          throw const DriftSqlCipherUnavailableException(
            'Biblioteca nativa SQLCipher indisponível; abertura em texto claro bloqueada.',
          );
        }
        rawDb.execute(SqlCipherPragmaPolicy.cipherMemorySecurityOn);
        rawDb.execute('PRAGMA key = "x\'$keyHex\'";');
        for (final statement in pragmaPolicy.openingStatements) {
          if (statement == SqlCipherPragmaPolicy.cipherMemorySecurityOn) {
            continue;
          }
          rawDb.execute(statement);
        }
        rawDb.select('SELECT count(*) FROM sqlite_master;');
      },
    );
    return DriftVaultDatabase(executor);
  }

  Future<DriftVaultDatabase> _openDatabase(
    String ns, {
    required int epoch,
    required bool forceReopen,
    required bool createIfMissing,
  }) async {
    _ensureSameSession(epoch);
    final existing = _openDbs[ns];
    if (existing != null && !forceReopen) {
      return existing;
    }
    if (existing != null) {
      _openDbs.remove(ns);
      try {
        await existing.close();
      } catch (_) {}
      _ensureSameSession(epoch);
    }

    final dbFile = databaseFileForNamespace(ns);
    if (!createIfMissing && !await dbFile.exists()) {
      throw const _MissingVaultFileException();
    }
    await dbFile.parent.create(recursive: true);
    await _chmodIfPosix('700', dbFile.parent.path);

    final key = await _resolveMasterKey(epoch: epoch);
    _ensureSameSession(epoch);
    final keyCopy = Uint8List.fromList(key);
    DriftVaultDatabase? db;
    try {
      db = _createDatabaseForFile(dbFile, keyCopy);
      await db.customSelect('SELECT 1;').getSingle();
      _ensureSameSession(epoch);
      await _hardenDbFiles(dbFile);
      _openDbs[ns] = db;
      return db;
    } on DriftSqlCipherUnavailableException {
      await _safeClose(db);
      rethrow;
    } on CacheIntegrityException {
      await _safeClose(db);
      rethrow;
    } catch (error) {
      await _safeClose(db);
      if (error is SqliteException ||
          error.toString().contains('SqliteException')) {
        throw const CacheIntegrityException(
          'Não foi possível abrir o cofre SQLCipher (chave inválida ou arquivo corrompido).',
        );
      }
      rethrow;
    } finally {
      PureCrypto.zeroBytes(keyCopy);
    }
  }

  Future<void> _safeClose(DriftVaultDatabase? db) async {
    if (db == null) return;
    try {
      await db.close();
    } catch (_) {}
  }

  Future<void> _closeAndRemoveFiles(String ns) async {
    final existing = _openDbs.remove(ns);
    await _safeClose(existing);
    final dbFile = databaseFileForNamespace(ns);
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final candidate = File('${dbFile.path}$suffix');
      if (await candidate.exists()) {
        await candidate.delete();
      }
    }
  }

  @override
  Future<bool> exists(String namespace) async {
    final file = databaseFileForNamespace(namespace);
    return await file.exists() && await file.length() > 0;
  }

  Future<bool> _verifySqliteIntegrity(DriftVaultDatabase db) async {
    final rows = await db
        .customSelect(SqlCipherPragmaPolicy.integrityCheckSql)
        .get();
    if (rows.length != 1) return false;
    final status = rows.first.data.values.first?.toString().trim().toLowerCase();
    return status == 'ok';
  }

  static int _parsePragmaInt(Object? raw) {
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? -1;
    return -1;
  }

  /// Reads non-sensitive SQLCipher runtime diagnostics verifying active cipher
  /// engine and mandatory ADR-031 pragmas for [namespace].
  Future<VaultCipherDiagnostics> readCipherDiagnostics(String namespace) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final epoch = _sessionEpoch;
    return _runSerialized(ns, () async {
      final db = await _openDatabase(
        ns,
        epoch: epoch,
        forceReopen: false,
        createIfMissing: false,
      );
      final cipherRow = await db
          .customSelect('PRAGMA cipher_version;')
          .getSingle();
      final journalRow = await db
          .customSelect('PRAGMA journal_mode;')
          .getSingle();
      final tempStoreRow = await db
          .customSelect('PRAGMA temp_store;')
          .getSingle();
      final memSecRow = await db
          .customSelect('PRAGMA cipher_memory_security;')
          .getSingle();
      final fkRow = await db.customSelect('PRAGMA foreign_keys;').getSingle();
      final integrityRows = await db
          .customSelect(SqlCipherPragmaPolicy.integrityCheckSql)
          .get();
      final integrity = integrityRows.length == 1
          ? (integrityRows.first.data.values.first?.toString().trim() ?? '')
          : 'error';
      return VaultCipherDiagnostics(
        cipherVersion: cipherRow.data.values.first?.toString().trim() ?? '',
        journalMode: journalRow.data.values.first?.toString().trim() ?? '',
        tempStore: _parsePragmaInt(tempStoreRow.data.values.first),
        cipherMemorySecurity: _parsePragmaInt(memSecRow.data.values.first),
        foreignKeys: _parsePragmaInt(fkRow.data.values.first),
        integrityCheck: integrity,
      );
    });
  }

  @override
  Future<VaultRecordBundle?> readBundle(
    String namespace, {
    bool bypassMemoryCache = false,
  }) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final epoch = _sessionEpoch;
    return _runSerialized(ns, () async {
      final file = databaseFileForNamespace(ns);
      if (!await file.exists() || await file.length() == 0) {
        return null;
      }
      final DriftVaultDatabase db;
      try {
        db = await _openDatabase(
          ns,
          epoch: epoch,
          forceReopen: bypassMemoryCache,
          createIfMissing: false,
        );
      } on _MissingVaultFileException {
        return null;
      }

      try {
        if (bypassMemoryCache && !await _verifySqliteIntegrity(db)) {
          throw const CacheIntegrityException(
            'Falha na verificação PRAGMA integrity_check do cofre SQLCipher.',
          );
        }
        return await _readBundleFromDb(db, ns);
      } on CacheIntegrityException {
        if (bypassMemoryCache) {
          final removed = _openDbs.remove(ns);
          await _safeClose(removed);
        }
        rethrow;
      } on FormatException {
        if (bypassMemoryCache) {
          final removed = _openDbs.remove(ns);
          await _safeClose(removed);
        }
        throw const CacheIntegrityException(
          'Estrutura interna do registro SQLCipher corrompida.',
        );
      } on SqliteException {
        if (bypassMemoryCache) {
          final removed = _openDbs.remove(ns);
          await _safeClose(removed);
        }
        throw const CacheIntegrityException(
          'Falha de leitura ou integridade no cofre SQLCipher.',
        );
      }
    });
  }

  Future<VaultRecordBundle?> _readBundleFromDb(
    DriftVaultDatabase db,
    String ns,
  ) async {
    return db.transaction(() async {
      final metaRows = await db
          .customSelect('SELECT key, value FROM vault_meta;')
          .get();
      if (metaRows.isEmpty) return null;
      final meta = <String, String>{
        for (final row in metaRows)
          row.read<String>('key'): row.read<String>('value'),
      };
      if (meta[_metaMagic] != 'GPACADB1') {
        throw const CacheIntegrityException(
          'Cabeçalho do cofre local inválido ou corrompido.',
        );
      }
      final schemaVersion = int.tryParse(meta[_metaSchemaVersion] ?? '') ?? 0;
      if (schemaVersion != VaultRecordBundle.currentSchemaVersion) {
        throw const CacheIntegrityException(
          'Versão de esquema do cofre local não suportada.',
        );
      }
      final serverUrl = meta[_metaServerUrl] ?? '';
      if (serverUrl != ns) {
        throw const CacheIntegrityException(
          'Namespace do cofre local diverge do banco autenticado.',
        );
      }

      final bankRows = await db
          .customSelect('SELECT payload_json FROM banks ORDER BY sort_order;')
          .get();
      final banks = [
        for (final row in bankRows)
          bankFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final accountRows = await db
          .customSelect(
            'SELECT payload_json FROM accounts ORDER BY sort_order;',
          )
          .get();
      final accounts = [
        for (final row in accountRows)
          accountFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final txRows = await db
          .customSelect(
            'SELECT payload_json FROM transactions ORDER BY sort_order;',
          )
          .get();
      final transactions = [
        for (final row in txRows)
          transactionFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final billRows = await db
          .customSelect(
            'SELECT account_id, year, month, closing_date, due_date, total_cents, is_open '
            'FROM card_bills ORDER BY sort_order;',
          )
          .get();
      final bills = [
        for (final row in billRows)
          CachedCardBill(
            accountId: row.read<String>('account_id'),
            year: row.read<int>('year'),
            month: row.read<int>('month'),
            closingDate:
                DateTime.tryParse(row.read<String>('closing_date')) ??
                DateTime(2026, 1, 28),
            dueDate:
                DateTime.tryParse(row.read<String>('due_date')) ??
                DateTime(2026, 2, 10),
            totalCents: row.read<int>('total_cents'),
            isOpen: row.read<int>('is_open') != 0,
          ),
      ];

      final connRows = await db
          .customSelect(
            'SELECT payload_json FROM bank_connections ORDER BY seq;',
          )
          .get();
      final connections = [
        for (final row in connRows)
          BankConnectionInfo.fromJson(
            _decodeJsonMap(row.read<String>('payload_json')),
          ),
      ];

      final ruleRows = await db
          .customSelect('SELECT payload_json FROM user_rules ORDER BY seq;')
          .get();
      final rules = [
        for (final row in ruleRows)
          userRuleFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final adjRows = await db
          .customSelect('SELECT payload_json FROM adjustments ORDER BY seq;')
          .get();
      final adjustments = [
        for (final row in adjRows)
          adjustmentFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final alertRows = await db
          .customSelect('SELECT payload_json FROM alerts ORDER BY seq;')
          .get();
      final alerts = [
        for (final row in alertRows)
          SyncAlertItem.fromJson(
            _decodeJsonMap(row.read<String>('payload_json')),
          ),
      ];

      final uuidRows = await db
          .customSelect(
            'SELECT tx_id, uuid FROM transaction_uuids ORDER BY tx_id;',
          )
          .get();
      final transactionUuidById = <int, String>{
        for (final row in uuidRows)
          row.read<int>('tx_id'): row.read<String>('uuid'),
      };

      final outboxRows = await db
          .customSelect('SELECT payload_json FROM pending_outbox ORDER BY seq;')
          .get();
      final pendingOutbox = [
        for (final row in outboxRows)
          outboxMutationFromJson(
            _decodeJsonMap(row.read<String>('payload_json')),
          ),
      ];

      final budgetRows = await db
          .customSelect('SELECT payload_json FROM budgets ORDER BY seq;')
          .get();
      final budgets = [
        for (final row in budgetRows)
          budgetFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final goalRows = await db
          .customSelect('SELECT payload_json FROM goals ORDER BY seq;')
          .get();
      final goals = [
        for (final row in goalRows)
          goalFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
      ];

      final spendingAlertRows = await db
          .customSelect(
            'SELECT payload_json FROM spending_alert_rules ORDER BY seq;',
          )
          .get();
      final spendingAlertRules = [
        for (final row in spendingAlertRows)
          spendingAlertRuleFromJson(
            _decodeJsonMap(row.read<String>('payload_json')),
          ),
      ];

      final splitRows = await db
          .customSelect(
            'SELECT tx_id, payload_json FROM snapshot_splits '
            'ORDER BY tx_id, sort_order;',
          )
          .get();
      final splitsByTxId = <int, List<TxSplit>>{};
      for (final row in splitRows) {
        final txId = row.read<int>('tx_id');
        splitsByTxId
            .putIfAbsent(txId, () => <TxSplit>[])
            .add(
              txSplitFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
            );
      }

      final extRows = await db
          .customSelect(
            'SELECT key, payload_json FROM vault_extensions ORDER BY key;',
          )
          .get();
      final extensions = <String, Map<String, dynamic>>{
        for (final row in extRows)
          row.read<String>('key'): _decodeJsonMap(
            row.read<String>('payload_json'),
          ),
      };

      final profileRaw = meta[_metaProfileAnswers];
      final profileAnswers = profileRaw == null || profileRaw.isEmpty
          ? const <String, dynamic>{}
          : Map<String, dynamic>.unmodifiable(_decodeJsonMap(profileRaw));

      final aiRaw = meta[_metaAiProviderConfig];
      final aiProviderConfig = aiRaw == null || aiRaw.isEmpty
          ? null
          : aiProviderConfigFromJson(_decodeJsonMap(aiRaw));

      final snapshot = CachedSnapshot(
        serverUrl: serverUrl,
        lastSyncedAt:
            DateTime.tryParse(meta[_metaLastSyncedAt] ?? '') ?? DateTime.now(),
        syncCursor: meta[_metaSyncCursor],
        banks: List.unmodifiable(banks),
        accounts: List.unmodifiable(accounts),
        transactions: List.unmodifiable(transactions),
        bills: List.unmodifiable(bills),
        connections: List.unmodifiable(connections),
        rules: List.unmodifiable(rules),
        adjustments: List.unmodifiable(adjustments),
        alerts: List.unmodifiable(alerts),
        transactionUuidById: Map.unmodifiable(transactionUuidById),
        pendingOutbox: List.unmodifiable(pendingOutbox),
        budgets: List.unmodifiable(budgets),
        goals: List.unmodifiable(goals),
        spendingAlertRules: List.unmodifiable(spendingAlertRules),
        receiptConsentAccepted: meta[_metaReceiptConsent] == '1',
        splitsByTxId: Map.unmodifiable({
          for (final entry in splitsByTxId.entries)
            entry.key: List<TxSplit>.unmodifiable(entry.value),
        }),
        profileAnswersJson: profileAnswers,
        aiProviderConfig: aiProviderConfig,
      );

      final bundle = VaultRecordBundle(
        snapshot: snapshot,
        schemaVersion: schemaVersion,
        updatedAtUtc:
            DateTime.tryParse(meta[_metaUpdatedAtUtc] ?? '')?.toUtc() ??
            DateTime.now().toUtc(),
        migratedFromLegacy: meta[_metaMigratedFromLegacy] == '1',
        migratedAtUtc: meta[_metaMigratedAtUtc] == null
            ? null
            : DateTime.tryParse(meta[_metaMigratedAtUtc]!)?.toUtc(),
        extensions: extensions,
      );

      final expectedDigest = meta[_metaIntegrityDigest];
      if (!bundle.matchesIntegrityDigest(expectedDigest)) {
        throw const CacheIntegrityException(
          'Falha na verificação PRAGMA integrity_check do cofre local.',
        );
      }
      return bundle;
    });
  }

  Map<String, dynamic> _decodeJsonMap(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const CacheIntegrityException(
        'Estrutura interna do registro SQLCipher corrompida.',
      );
    }
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return {for (final entry in decoded.entries) entry.key.toString(): entry.value};
    }
    throw const CacheIntegrityException(
      'Estrutura interna do registro SQLCipher inválida.',
    );
  }

  @override
  Future<void> writeBundleAtomic(String namespace, VaultRecordBundle bundle) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    if (bundle.snapshot.serverUrl != ns) {
      throw ArgumentError(
        'Bundle snapshot serverUrl (${bundle.snapshot.serverUrl}) must match '
        'target namespace ($ns).',
      );
    }
    final epoch = _sessionEpoch;
    return _runSerialized(ns, () async {
      final dbFile = databaseFileForNamespace(ns);
      final existedBefore = await dbFile.exists() && await dbFile.length() > 0;
      try {
        final db = await _openDatabase(
          ns,
          epoch: epoch,
          forceReopen: false,
          createIfMissing: true,
        );
        await db.transaction(() async {
          await _replaceAllRows(db, ns, bundle);
        });
        await _hardenDbFiles(dbFile);
      } catch (error) {
        if (!existedBefore) {
          await _closeAndRemoveFiles(ns);
        }
        if (error is SqliteException) {
          throw const CacheIntegrityException(
            'Falha transacional ao gravar o cofre SQLCipher.',
          );
        }
        rethrow;
      }
    });
  }

  Future<void> _replaceAllRows(
    DriftVaultDatabase db,
    String ns,
    VaultRecordBundle bundle,
  ) async {
    const deleteOrder = <String>[
      'transaction_splits',
      'snapshot_splits',
      'card_bills',
      'transactions',
      'accounts',
      'banks',
      'bank_connections',
      'user_rules',
      'adjustments',
      'alerts',
      'transaction_uuids',
      'pending_outbox',
      'budgets',
      'goals',
      'spending_alert_rules',
      'vault_extensions',
      'vault_meta',
    ];
    for (final table in deleteOrder) {
      await db.customStatement('DELETE FROM $table;');
    }

    final s = bundle.snapshot;
    final persistedTransactions = [
      for (final tx in s.transactions)
        transactionFromJson(transactionToJson(tx)),
    ];
    final persistedSplitsByTxId = Map<int, List<TxSplit>>.unmodifiable({
      for (final entry in s.splitsByTxId.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value,
    });
    final canonicalBundle = VaultRecordBundle(
      snapshot: CachedSnapshot(
        serverUrl: s.serverUrl,
        lastSyncedAt: s.lastSyncedAt,
        syncCursor: s.syncCursor,
        banks: s.banks,
        accounts: s.accounts,
        transactions: persistedTransactions,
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
        splitsByTxId: persistedSplitsByTxId,
        profileAnswersJson: s.profileAnswersJson,
        aiProviderConfig: s.aiProviderConfig,
      ),
      schemaVersion: bundle.schemaVersion,
      updatedAtUtc: bundle.updatedAtUtc,
      migratedFromLegacy: bundle.migratedFromLegacy,
      migratedAtUtc: bundle.migratedAtUtc,
      extensions: bundle.extensions,
    );
    final metaEntries = <String, String?>{
      _metaMagic: 'GPACADB1',
      _metaSchemaVersion: canonicalBundle.schemaVersion.toString(),
      _metaServerUrl: ns,
      _metaLastSyncedAt: s.lastSyncedAt.toIso8601String(),
      _metaSyncCursor: s.syncCursor,
      _metaReceiptConsent: s.receiptConsentAccepted ? '1' : '0',
      _metaUpdatedAtUtc: canonicalBundle.updatedAtUtc.toIso8601String(),
      _metaMigratedFromLegacy: canonicalBundle.migratedFromLegacy ? '1' : '0',
      _metaMigratedAtUtc: canonicalBundle.migratedAtUtc
          ?.toUtc()
          .toIso8601String(),
      _metaIntegrityDigest: canonicalBundle.computeIntegrityDigest(),
      _metaProfileAnswers: jsonEncode(s.profileAnswersJson),
      _metaAiProviderConfig: s.aiProviderConfig == null
          ? null
          : jsonEncode(aiProviderConfigToJson(s.aiProviderConfig!)),
      _metaPragmas: jsonEncode(pragmaPolicy.openingStatements),
    };
    for (final entry in metaEntries.entries) {
      final value = entry.value;
      if (value == null) continue;
      await db.customInsert(
        'INSERT INTO vault_meta (key, value) VALUES (?, ?);',
        variables: [Variable.withString(entry.key), Variable.withString(value)],
      );
    }

    for (var i = 0; i < s.banks.length; i++) {
      final b = s.banks[i];
      await db.customInsert(
        'INSERT INTO banks (id, sort_order, name, payload_json) '
        'VALUES (?, ?, ?, ?);',
        variables: [
          Variable.withString(b.id),
          Variable.withInt(i),
          Variable.withString(b.name),
          Variable.withString(jsonEncode(bankToJson(b))),
        ],
      );
    }

    for (var i = 0; i < s.accounts.length; i++) {
      final a = s.accounts[i];
      await db.customInsert(
        'INSERT INTO accounts '
        '(id, sort_order, bank_id, kind, name, opening_balance_cents, payload_json) '
        'VALUES (?, ?, ?, ?, ?, ?, ?);',
        variables: [
          Variable.withString(a.id),
          Variable.withInt(i),
          Variable.withString(a.bankId),
          Variable.withString(a.kind.name),
          Variable.withString(a.name),
          Variable<int>(a.openingBalanceCents),
          Variable.withString(jsonEncode(accountToJson(a))),
        ],
      );
    }

    for (var i = 0; i < persistedTransactions.length; i++) {
      final tx = persistedTransactions[i];
      await db.customInsert(
        'INSERT INTO transactions '
        '(id, sort_order, account_id, tx_date, tx_epoch_us, description, '
        'merchant_key, normalized_description, amount_cents, kind, category, '
        'has_splits, is_spending, payload_json) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);',
        variables: [
          Variable.withInt(tx.id),
          Variable.withInt(i),
          Variable.withString(tx.accountId),
          Variable.withString(formatTransactionDate(tx.date)),
          Variable.withInt(tx.date.microsecondsSinceEpoch),
          Variable.withString(tx.description),
          Variable.withString(merchantKeyFor(tx.description)),
          Variable.withString(normalizeText(tx.description)),
          Variable.withInt(tx.amountCents),
          Variable.withString(tx.kind.name),
          Variable<String>(tx.category?.name),
          Variable.withInt(tx.splits.isNotEmpty ? 1 : 0),
          Variable.withInt(isSpending(tx) ? 1 : 0),
          Variable.withString(jsonEncode(transactionToJson(tx))),
        ],
      );

      for (var j = 0; j < tx.splits.length; j++) {
        final split = tx.splits[j];
        final effectiveCat = (split.category ?? tx.category)?.name;
        await db.customInsert(
          'INSERT INTO transaction_splits '
          '(tx_id, sort_order, id, effective_category, amount_cents, payload_json) '
          'VALUES (?, ?, ?, ?, ?, ?);',
          variables: [
            Variable.withInt(tx.id),
            Variable.withInt(j),
            Variable.withString(split.id),
            Variable<String>(effectiveCat),
            Variable.withInt(split.amountCents),
            Variable.withString(jsonEncode(txSplitToJson(split))),
          ],
        );
      }
    }

    for (final entry in persistedSplitsByTxId.entries) {
      for (var j = 0; j < entry.value.length; j++) {
        await db.customInsert(
          'INSERT INTO snapshot_splits (tx_id, sort_order, payload_json) '
          'VALUES (?, ?, ?);',
          variables: [
            Variable.withInt(entry.key),
            Variable.withInt(j),
            Variable.withString(jsonEncode(txSplitToJson(entry.value[j]))),
          ],
        );
      }
    }

    for (var i = 0; i < s.bills.length; i++) {
      final bill = s.bills[i];
      await db.customInsert(
        'INSERT INTO card_bills '
        '(account_id, sort_order, year, month, closing_date, due_date, total_cents, is_open) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
        variables: [
          Variable.withString(bill.accountId),
          Variable.withInt(i),
          Variable.withInt(bill.year),
          Variable.withInt(bill.month),
          Variable.withString(bill.closingDate.toIso8601String()),
          Variable.withString(bill.dueDate.toIso8601String()),
          Variable.withInt(bill.totalCents),
          Variable.withInt(bill.isOpen ? 1 : 0),
        ],
      );
    }

    for (var i = 0; i < s.connections.length; i++) {
      final conn = s.connections[i];
      await db.customInsert(
        'INSERT INTO bank_connections (seq, id, payload_json) '
        'VALUES (?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(conn.id),
          Variable.withString(jsonEncode(conn.toJson())),
        ],
      );
    }

    for (var i = 0; i < s.rules.length; i++) {
      final rule = s.rules[i];
      await db.customInsert(
        'INSERT INTO user_rules (seq, id, merchant_key, payload_json) '
        'VALUES (?, ?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(rule.id),
          Variable.withString(rule.merchantKey),
          Variable.withString(jsonEncode(userRuleToJson(rule))),
        ],
      );
    }

    for (var i = 0; i < s.adjustments.length; i++) {
      final adj = s.adjustments[i];
      await db.customInsert(
        'INSERT INTO adjustments (seq, id, tx_id, payload_json) '
        'VALUES (?, ?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(adj.id),
          Variable.withInt(adj.txId),
          Variable.withString(jsonEncode(adjustmentToJson(adj))),
        ],
      );
    }

    for (var i = 0; i < s.alerts.length; i++) {
      final alert = s.alerts[i];
      await db.customInsert(
        'INSERT INTO alerts (seq, id, payload_json) VALUES (?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(alert.id),
          Variable.withString(jsonEncode(alert.toJson())),
        ],
      );
    }

    for (final entry in s.transactionUuidById.entries) {
      await db.customInsert(
        'INSERT INTO transaction_uuids (tx_id, uuid) VALUES (?, ?);',
        variables: [
          Variable.withInt(entry.key),
          Variable.withString(entry.value),
        ],
      );
    }

    for (var i = 0; i < s.pendingOutbox.length; i++) {
      final item = s.pendingOutbox[i];
      await db.customInsert(
        'INSERT INTO pending_outbox (seq, id, payload_json) VALUES (?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(item.id),
          Variable.withString(jsonEncode(outboxMutationToJson(item))),
        ],
      );
    }

    for (var i = 0; i < s.budgets.length; i++) {
      final budget = s.budgets[i];
      await db.customInsert(
        'INSERT INTO budgets (seq, id, category, limit_cents, payload_json) '
        'VALUES (?, ?, ?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(budget.id),
          Variable.withString(budget.category.name),
          Variable.withInt(budget.limitCents),
          Variable.withString(jsonEncode(budgetToJson(budget))),
        ],
      );
    }

    for (var i = 0; i < s.goals.length; i++) {
      final goal = s.goals[i];
      await db.customInsert(
        'INSERT INTO goals (seq, id, target_cents, payload_json) '
        'VALUES (?, ?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(goal.id),
          Variable.withInt(goal.targetCents),
          Variable.withString(jsonEncode(goalToJson(goal))),
        ],
      );
    }

    for (var i = 0; i < s.spendingAlertRules.length; i++) {
      final alertRule = s.spendingAlertRules[i];
      await db.customInsert(
        'INSERT INTO spending_alert_rules (seq, id, payload_json) '
        'VALUES (?, ?, ?);',
        variables: [
          Variable.withInt(i),
          Variable.withString(alertRule.id),
          Variable.withString(jsonEncode(spendingAlertRuleToJson(alertRule))),
        ],
      );
    }

    final sortedExtKeys = bundle.extensions.keys.toList()..sort();
    for (final key in sortedExtKeys) {
      await db.customInsert(
        'INSERT INTO vault_extensions (key, payload_json) VALUES (?, ?);',
        variables: [
          Variable.withString(key),
          Variable.withString(jsonEncode(bundle.extensions[key])),
        ],
      );
    }
  }

  static String _escapeLike(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  @override
  Future<List<Transaction>> queryTransactions(
    String namespace,
    VaultTransactionQuery query,
  ) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final epoch = _sessionEpoch;
    return _runSerialized(ns, () async {
      final file = databaseFileForNamespace(ns);
      if (!await file.exists() || await file.length() == 0) {
        return const [];
      }
      if (query.limit != null && query.limit! <= 0) {
        return const [];
      }
      final DriftVaultDatabase db;
      try {
        db = await _openDatabase(
          ns,
          epoch: epoch,
          forceReopen: false,
          createIfMissing: false,
        );
      } on _MissingVaultFileException {
        return const [];
      }

      final clauses = <String>[];
      final variables = <Variable<Object>>[];

      if (query.id != null) {
        clauses.add('t.id = ?');
        variables.add(Variable.withInt(query.id!));
      }
      if (query.from != null) {
        clauses.add('t.tx_epoch_us >= ?');
        variables.add(Variable.withInt(query.from!.microsecondsSinceEpoch));
      }
      if (query.to != null) {
        clauses.add('t.tx_epoch_us < ?');
        variables.add(Variable.withInt(query.to!.microsecondsSinceEpoch));
      }
      if (query.accountId != null) {
        clauses.add('t.account_id = ?');
        variables.add(Variable.withString(query.accountId!));
      }
      if (query.filterByCategory) {
        final categoryName = query.category?.name;
        if (categoryName == null) {
          clauses.add(
            '((t.has_splits = 0 AND t.category IS NULL) OR '
            '(t.has_splits = 1 AND EXISTS ('
            'SELECT 1 FROM transaction_splits s '
            'WHERE s.tx_id = t.id AND s.effective_category IS NULL)))',
          );
        } else {
          clauses.add(
            '((t.has_splits = 0 AND t.category = ?) OR '
            '(t.has_splits = 1 AND EXISTS ('
            'SELECT 1 FROM transaction_splits s '
            'WHERE s.tx_id = t.id AND s.effective_category = ?)))',
          );
          variables
            ..add(Variable.withString(categoryName))
            ..add(Variable.withString(categoryName));
        }
      }
      if (query.spendingOnly) {
        clauses.add('t.is_spending = 1');
      }
      if (query.exactMerchantKey != null) {
        clauses.add('t.merchant_key = ?');
        variables.add(Variable.withString(merchantKeyFor(query.exactMerchantKey!)));
      }
      final trimmedSearch = query.merchantSearch?.trim();
      if (trimmedSearch != null && trimmedSearch.isNotEmpty) {
        final escaped = _escapeLike(normalizeText(trimmedSearch));
        clauses.add(r"t.normalized_description LIKE ? ESCAPE '\'");
        variables.add(Variable.withString('%$escaped%'));
      }

      final sql = StringBuffer(
        'SELECT t.payload_json FROM transactions t',
      );
      if (clauses.isNotEmpty) {
        sql.write(' WHERE ${clauses.join(' AND ')}');
      }
      sql.write(' ORDER BY t.tx_epoch_us DESC, t.id DESC');

      final safeOffset = query.offset < 0 ? 0 : query.offset;
      if (query.limit != null) {
        sql.write(' LIMIT ? OFFSET ?');
        variables
          ..add(Variable.withInt(query.limit!))
          ..add(Variable.withInt(safeOffset));
      } else if (safeOffset > 0) {
        sql.write(' LIMIT -1 OFFSET ?');
        variables.add(Variable.withInt(safeOffset));
      }
      sql.write(';');

      try {
        final rows = await db
            .customSelect(sql.toString(), variables: variables)
            .get();
        return List<Transaction>.unmodifiable([
          for (final row in rows)
            transactionFromJson(_decodeJsonMap(row.read<String>('payload_json'))),
        ]);
      } on SqliteException {
        throw const CacheIntegrityException(
          'Falha ao consultar o cofre SQLCipher.',
        );
      }
    });
  }

  @override
  Future<Transaction?> findTransactionById(String namespace, int id) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    final epoch = _sessionEpoch;
    return _runSerialized(ns, () async {
      final file = databaseFileForNamespace(ns);
      if (!await file.exists() || await file.length() == 0) {
        return null;
      }
      final DriftVaultDatabase db;
      try {
        db = await _openDatabase(
          ns,
          epoch: epoch,
          forceReopen: false,
          createIfMissing: false,
        );
      } on _MissingVaultFileException {
        return null;
      }
      try {
        final row = await db
            .customSelect(
              'SELECT payload_json FROM transactions WHERE id = ? LIMIT 1;',
              variables: [Variable.withInt(id)],
            )
            .getSingleOrNull();
        if (row == null) return null;
        return transactionFromJson(
          _decodeJsonMap(row.read<String>('payload_json')),
        );
      } on SqliteException {
        throw const CacheIntegrityException(
          'Falha ao buscar transação no cofre SQLCipher.',
        );
      }
    });
  }

  @override
  Future<bool> checkIntegrity(String namespace) async {
    try {
      final bundle = await readBundle(namespace, bypassMemoryCache: true);
      return bundle != null;
    } on CacheIntegrityException {
      return false;
    } on SqliteException {
      return false;
    }
  }

  @override
  Future<void> deleteNamespace(String namespace) {
    final ns = LocalVaultStore.normalizeNamespace(namespace);
    return _runSerialized(ns, () async {
      await _closeAndRemoveFiles(ns);
    });
  }

  @override
  void lockInMemory() {
    _sessionEpoch++;
    PureCrypto.zeroBytes(_masterKey);
    _masterKey = null;
    final entries = Map<String, DriftVaultDatabase>.from(_openDbs);
    _openDbs.clear();
    for (final entry in entries.entries) {
      final ns = entry.key;
      final db = entry.value;
      final prev = _namespaceQueue[ns] ?? Future<void>.value();
      _namespaceQueue[ns] = prev.catchError((_) {}).then((_) async {
        await _safeClose(db);
      });
    }
  }

  @override
  Future<void> deleteAllNamespaces() async {
    await close();
    await _keyStorage.delete(deviceKeyName);
    await _keyStorage.delete(wrappedDekKey);
    final dir = _resolveBaseDirectory();
    if (!await dir.exists()) return;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.db') ||
          name.endsWith('.db-wal') ||
          name.endsWith('.db-shm') ||
          name.endsWith('.db-journal')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  /// Closes all open SQLCipher connections and zeroes the in-memory key.
  @override
  Future<void> close() async {
    lockInMemory();
    final pending = _namespaceQueue.values.toList(growable: false);
    if (pending.isNotEmpty) {
      await Future.wait(pending.map((f) => f.catchError((_) {})));
    }
  }
}

class _MissingVaultFileException implements Exception {
  const _MissingVaultFileException();
}
