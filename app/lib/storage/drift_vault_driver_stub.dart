import 'dart:typed_data';

import 'cache_storage.dart';
import 'local_vault_store.dart';

/// Whether native `drift` + SQLCipher persistence is available on this target.
const bool isDriftSqlCipherSupported = false;

/// Web and non-IO fallback returning an ephemeral [InMemoryVaultDriver] so no
/// native binaries are loaded and no financial data touches browser storage
/// (ADR-008, ADR-031 §5).
VaultDriver createPlatformSqlCipherVaultDriver({
  String? baseDirectoryPath,
  CacheStorage? keyStorage,
  Uint8List? masterKey,
  SqlCipherPragmaPolicy pragmaPolicy = const SqlCipherPragmaPolicy(),
}) => InMemoryVaultDriver(pragmaPolicy: pragmaPolicy);
