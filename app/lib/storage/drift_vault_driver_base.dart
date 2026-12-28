import 'encrypted_cache.dart';

/// Backend implementation backing a [LocalVaultStore] instance (ADR-031).
enum VaultBackendKind {
  /// Native SQLite database powered by `drift` with SQLCipher encryption.
  driftSqlCipher,

  /// Ephemeral RAM-only fallback (used on Web demo or in-memory tests).
  inMemory,
}

/// Thrown when native SQLCipher encryption is unavailable or inactive,
/// preventing silent downgrade to plaintext SQLite.
class DriftSqlCipherUnavailableException extends CacheIntegrityException {
  const DriftSqlCipherUnavailableException(super.message);
}

/// Non-sensitive SQLCipher runtime verification snapshot for diagnostics and
/// automated tests. Never contains key material.
class VaultCipherDiagnostics {
  const VaultCipherDiagnostics({
    required this.cipherVersion,
    required this.journalMode,
    required this.tempStore,
    required this.cipherMemorySecurity,
    required this.foreignKeys,
    required this.integrityCheck,
  });

  final String cipherVersion;
  final String journalMode;
  final int tempStore;
  final int cipherMemorySecurity;
  final int foreignKeys;
  final String integrityCheck;

  bool get isSqlCipherActive => cipherVersion.trim().isNotEmpty;

  bool get matchesMandatoryPolicy =>
      isSqlCipherActive &&
      journalMode.toLowerCase() == 'wal' &&
      tempStore == 2 &&
      cipherMemorySecurity == 1 &&
      foreignKeys == 1 &&
      integrityCheck.toLowerCase() == 'ok';
}
