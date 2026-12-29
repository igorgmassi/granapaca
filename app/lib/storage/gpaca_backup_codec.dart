import 'dart:convert';
import 'dart:typed_data';

import 'file_transfer_helper_base.dart';
import 'gpaca_gzip.dart';
import 'pure_crypto.dart';

/// Friendly pt-BR exception thrown whenever `.gpaca` encoding, authentication,
/// decompression, or structural validation fails (ADR-032).
class GpacaBackupException implements Exception {
  const GpacaBackupException(this.message);

  final String message;

  @override
  String toString() => 'GpacaBackupException: $message';
}

/// Package discriminator embedded inside the authenticated `.gpaca` AAD header
/// so a shared-expense delta can never be restored as a full vault backup or
/// vice-versa.
enum GpacaPackageKind {
  fullBackup('full_backup'),
  sharedDelta('shared_delta');

  const GpacaPackageKind(this.wireValue);

  final String wireValue;

  static GpacaPackageKind? tryParse(String? raw) {
    for (final kind in GpacaPackageKind.values) {
      if (kind.wireValue == raw) return kind;
    }
    return null;
  }
}

/// Parsed and authenticated `.gpaca` v1 header metadata.
class GpacaHeader {
  const GpacaHeader({
    required this.magic,
    required this.formatVersion,
    required this.schemaVersion,
    required this.kind,
    required this.kdf,
    required this.iterations,
    required this.cipher,
    required this.compression,
    required this.saltBase64,
    required this.createdAtUtc,
  });

  final String magic;
  final int formatVersion;
  final int schemaVersion;
  final GpacaPackageKind kind;
  final String kdf;
  final int iterations;
  final String cipher;
  final String compression;
  final String saltBase64;
  final DateTime createdAtUtc;

  Map<String, dynamic> toCanonicalJson() => {
    'magic': magic,
    'formatVersion': formatVersion,
    'schemaVersion': schemaVersion,
    'kind': kind.wireValue,
    'kdf': kdf,
    'kdfParams': {'iterations': iterations},
    'cipher': cipher,
    'compression': compression,
    'salt': saltBase64,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
  };
}

class GpacaDecodedEnvelope {
  const GpacaDecodedEnvelope({
    required this.header,
    required this.jsonText,
    required this.payload,
  });

  final GpacaHeader header;
  final String jsonText;
  final Map<String, dynamic> payload;
}

/// Portable encrypted `.gpaca` v1 codec binding the full header prefix as AAD,
/// enforcing anti-downgrade KDF iteration bounds, optional gzip compression
/// via conditional IO export, and strict secret zeroization (ADR-032).
abstract final class GpacaBackupCodec {
  static const String magicAscii = 'GPACA';
  static const String armorPrefix = 'GPACA1:';
  static const int currentFormatVersion = 1;
  static const int currentSchemaVersion = 1;
  static const String kdfId = 'pbkdf2-hmac-sha256';
  static const String cipherId = 'purecrypto-hmac-sha256-ctr-etm-v1';
  static const String compressionGzip = 'gzip';
  static const String compressionNone = 'none';
  static const int minPassphraseLength = 8;
  static const int minProductionIterations =
      PureCrypto.defaultPbkdf2Iterations;
  static const int minTestIterations = 1000;
  static const int maxAllowedIterations = PureCrypto.maxPbkdf2Iterations;
  static const int maxArmoredBase64Chars =
      ((maxGpacaBackupBytes + 2) ~/ 3) * 4;
  static const int maxArmoredRawInputChars =
      maxArmoredBase64Chars + (maxArmoredBase64Chars ~/ 16);
  static const int _prefixFixedLength = 10; // 5 magic + 1 ver + 4 headerLen
  static const int _maxHeaderBytes = 16 * 1024;
  static const int _maxDecompressedBytes = 32 * 1024 * 1024;

  static final Uint8List _magicBytes = Uint8List.fromList(
    const [0x47, 0x50, 0x41, 0x43, 0x41],
  );

  static void validatePassphraseForExport(String passphrase) {
    if (passphrase.trim().length < minPassphraseLength) {
      throw const GpacaBackupException(
        'Escolha uma frase-senha com pelo menos 8 caracteres para cifrar o arquivo .gpaca.',
      );
    }
  }

  /// Encodes [payload] into an authenticated binary `.gpaca` v1 envelope.
  static Uint8List encodeBytes({
    required Map<String, dynamic> payload,
    required String passphrase,
    GpacaPackageKind kind = GpacaPackageKind.fullBackup,
    bool preferGzip = true,
    int iterations = minProductionIterations,
    bool allowTestIterations = false,
    DateTime? createdAtUtc,
  }) {
    validatePassphraseForExport(passphrase);
    final minIter = allowTestIterations
        ? minTestIterations
        : minProductionIterations;
    if (iterations < minIter || iterations > maxAllowedIterations) {
      throw const GpacaBackupException(
        'Parâmetros de derivação de chave inválidos para gerar o arquivo .gpaca.',
      );
    }

    final useGzip = preferGzip && isGpacaGzipSupported;
    final compression = useGzip ? compressionGzip : compressionNone;
    final salt = PureCrypto.randomBytes(16);
    final header = GpacaHeader(
      magic: magicAscii,
      formatVersion: currentFormatVersion,
      schemaVersion: currentSchemaVersion,
      kind: kind,
      kdf: kdfId,
      iterations: iterations,
      cipher: cipherId,
      compression: compression,
      saltBase64: base64Encode(salt),
      createdAtUtc: (createdAtUtc ?? DateTime.now()).toUtc(),
    );

    final headerBytes = Uint8List.fromList(
      utf8.encode(jsonEncode(header.toCanonicalJson())),
    );
    final prefix = Uint8List(_prefixFixedLength + headerBytes.length);
    prefix.setRange(0, 5, _magicBytes);
    prefix[5] = currentFormatVersion;
    final hLen = headerBytes.length;
    prefix[6] = (hLen >>> 24) & 0xFF;
    prefix[7] = (hLen >>> 16) & 0xFF;
    prefix[8] = (hLen >>> 8) & 0xFF;
    prefix[9] = hLen & 0xFF;
    prefix.setRange(_prefixFixedLength, prefix.length, headerBytes);

    final passBytes = Uint8List.fromList(utf8.encode(passphrase));
    Uint8List? rawJsonBytes;
    Uint8List? bodyBytes;
    Uint8List? derivedKey;
    try {
      rawJsonBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
      bodyBytes = useGzip ? gpacaGzipEncode(rawJsonBytes) : rawJsonBytes;
      derivedKey = PureCrypto.pbkdf2Sha256(
        password: passBytes,
        salt: salt,
        iterations: iterations,
      );
      final sealed = PureCrypto.seal(
        plaintext: bodyBytes,
        masterKey: derivedKey,
        associatedData: prefix,
      );
      final out = Uint8List(prefix.length + sealed.length);
      out.setRange(0, prefix.length, prefix);
      out.setRange(prefix.length, out.length, sealed);
      return out;
    } finally {
      PureCrypto.zeroBytes(passBytes);
      PureCrypto.zeroBytes(derivedKey);
      if (bodyBytes != null && !identical(bodyBytes, rawJsonBytes)) {
        PureCrypto.zeroBytes(bodyBytes);
      }
      PureCrypto.zeroBytes(rawJsonBytes);
    }
  }

  /// Authenticates, decrypts, decompresses, and parses a binary `.gpaca` v1
  /// envelope, rejecting wrong passphrases, AAD/ciphertext tampering, KDF
  /// downgrades, or package-kind mismatches.
  static GpacaDecodedEnvelope decodeBytes({
    required Uint8List bytes,
    required String passphrase,
    GpacaPackageKind expectedKind = GpacaPackageKind.fullBackup,
    bool allowTestIterations = false,
  }) {
    if (passphrase.isEmpty) {
      throw const GpacaBackupException(
        'Informe a frase-senha para abrir o arquivo .gpaca.',
      );
    }
    if (bytes.length < _prefixFixedLength + 49) {
      throw const GpacaBackupException(
        'Arquivo .gpaca incompleto ou inválido.',
      );
    }
    for (var i = 0; i < 5; i++) {
      if (bytes[i] != _magicBytes[i]) {
        throw const GpacaBackupException(
          'Formato inválido: o arquivo não possui assinatura GPACA.',
        );
      }
    }
    final formatVersion = bytes[5];
    if (formatVersion != currentFormatVersion) {
      throw const GpacaBackupException(
        'Versão do arquivo .gpaca não suportada por este aplicativo.',
      );
    }
    final headerLen =
        ((bytes[6] << 24) | (bytes[7] << 16) | (bytes[8] << 8) | bytes[9]) &
        0xFFFFFFFF;
    if (headerLen <= 0 ||
        headerLen > _maxHeaderBytes ||
        _prefixFixedLength + headerLen >= bytes.length) {
      throw const GpacaBackupException(
        'Cabeçalho do arquivo .gpaca corrompido ou fora do limite seguro.',
      );
    }

    final prefixAad = Uint8List.sublistView(
      bytes,
      0,
      _prefixFixedLength + headerLen,
    );
    final headerSlice = Uint8List.sublistView(
      bytes,
      _prefixFixedLength,
      _prefixFixedLength + headerLen,
    );
    final sealedSlice = Uint8List.sublistView(
      bytes,
      _prefixFixedLength + headerLen,
    );

    final Map<String, dynamic> rawHeader;
    try {
      final decodedHeader = jsonDecode(utf8.decode(headerSlice));
      if (decodedHeader is! Map<String, dynamic>) {
        throw const FormatException('Header is not a JSON object');
      }
      rawHeader = decodedHeader;
    } catch (_) {
      throw const GpacaBackupException(
        'Cabeçalho do arquivo .gpaca ilegível ou adulterado.',
      );
    }

    if (rawHeader['magic'] != magicAscii ||
        (rawHeader['formatVersion'] as num?)?.toInt() != currentFormatVersion) {
      throw const GpacaBackupException(
        'Metadados de versão do arquivo .gpaca inconsistentes.',
      );
    }
    final schemaVersion = (rawHeader['schemaVersion'] as num?)?.toInt() ?? 0;
    if (schemaVersion != currentSchemaVersion) {
      throw const GpacaBackupException(
        'Versão de dados do arquivo .gpaca incompatível.',
      );
    }

    final parsedKind = GpacaPackageKind.tryParse(rawHeader['kind'] as String?);
    if (parsedKind == null) {
      throw const GpacaBackupException(
        'Tipo de pacote .gpaca desconhecido.',
      );
    }
    if (parsedKind != expectedKind) {
      if (expectedKind == GpacaPackageKind.fullBackup) {
        throw const GpacaBackupException(
          'Este pacote é um delta de despesas compartilhadas, não um backup completo (.gpaca). Use a seção de Despesas compartilhadas para importá-lo.',
        );
      }
      throw const GpacaBackupException(
        'Este arquivo é um backup completo (.gpaca), não um pacote delta de despesas compartilhadas.',
      );
    }

    final kdf = rawHeader['kdf'] as String?;
    if (kdf != kdfId) {
      throw const GpacaBackupException(
        'Algoritmo de derivação de chave do arquivo .gpaca não suportado.',
      );
    }
    final kdfParams = rawHeader['kdfParams'];
    if (kdfParams is! Map<String, dynamic>) {
      throw const GpacaBackupException(
        'Parâmetros de derivação de chave ausentes no arquivo .gpaca.',
      );
    }
    final iterations = (kdfParams['iterations'] as num?)?.toInt() ?? 0;
    final minAllowed = allowTestIterations
        ? minTestIterations
        : minProductionIterations;
    if (iterations < minAllowed || iterations > maxAllowedIterations) {
      throw const GpacaBackupException(
        'Parâmetros de segurança do arquivo .gpaca abaixo do piso mínimo ou inválidos.',
      );
    }

    final cipher = rawHeader['cipher'] as String?;
    if (cipher != cipherId) {
      throw const GpacaBackupException(
        'Algoritmo de cifra autenticada do arquivo .gpaca não suportado.',
      );
    }

    final compression = rawHeader['compression'] as String?;
    if (compression != compressionGzip && compression != compressionNone) {
      throw const GpacaBackupException(
        'Modo de compressão do arquivo .gpaca não suportado.',
      );
    }

    final rawSalt = rawHeader['salt'] as String?;
    if (rawSalt == null || rawSalt.isEmpty) {
      throw const GpacaBackupException('Salt ausente no cabeçalho .gpaca.');
    }
    final Uint8List salt;
    try {
      salt = Uint8List.fromList(base64Decode(rawSalt));
    } catch (_) {
      throw const GpacaBackupException('Salt inválido no cabeçalho .gpaca.');
    }
    if (salt.length < PureCrypto.minPbkdf2SaltLength || salt.length > 64) {
      throw const GpacaBackupException(
        'Tamanho de salt inválido no cabeçalho .gpaca.',
      );
    }

    final rawCreatedAt = rawHeader['createdAtUtc'] as String?;
    final createdAtUtc = rawCreatedAt == null
        ? null
        : DateTime.tryParse(rawCreatedAt)?.toUtc();
    if (createdAtUtc == null) {
      throw const GpacaBackupException(
        'Data de criação inválida no cabeçalho .gpaca.',
      );
    }

    final passBytes = Uint8List.fromList(utf8.encode(passphrase));
    Uint8List? derivedKey;
    Uint8List? openedBytes;
    Uint8List? plainUtf8Bytes;
    try {
      derivedKey = PureCrypto.pbkdf2Sha256(
        password: passBytes,
        salt: salt,
        iterations: iterations,
      );
      try {
        openedBytes = PureCrypto.open(
          sealed: sealedSlice,
          masterKey: derivedKey,
          associatedData: prefixAad,
        );
      } on CacheIntegrityException {
        throw const GpacaBackupException(
          'Frase-senha incorreta ou arquivo .gpaca adulterado.',
        );
      }

      try {
        plainUtf8Bytes = compression == compressionGzip
            ? gpacaGzipDecode(
                openedBytes,
                maxOutputBytes: _maxDecompressedBytes,
              )
            : openedBytes;
      } on FormatException catch (error) {
        throw GpacaBackupException(error.message);
      }

      final String jsonText;
      final Object? decodedPayload;
      try {
        jsonText = utf8.decode(plainUtf8Bytes);
        decodedPayload = jsonDecode(jsonText);
      } catch (_) {
        throw const GpacaBackupException(
          'Conteúdo interno do arquivo .gpaca corrompido.',
        );
      }
      if (decodedPayload is! Map<String, dynamic>) {
        throw const GpacaBackupException(
          'Estrutura de dados interna do arquivo .gpaca inválida.',
        );
      }

      return GpacaDecodedEnvelope(
        header: GpacaHeader(
          magic: magicAscii,
          formatVersion: formatVersion,
          schemaVersion: schemaVersion,
          kind: parsedKind,
          kdf: kdfId,
          iterations: iterations,
          cipher: cipherId,
          compression: compression!,
          saltBase64: rawSalt,
          createdAtUtc: createdAtUtc,
        ),
        jsonText: jsonText,
        payload: decodedPayload,
      );
    } finally {
      PureCrypto.zeroBytes(passBytes);
      PureCrypto.zeroBytes(derivedKey);
      if (plainUtf8Bytes != null && !identical(plainUtf8Bytes, openedBytes)) {
        PureCrypto.zeroBytes(plainUtf8Bytes);
      }
      PureCrypto.zeroBytes(openedBytes);
    }
  }

  /// Encodes [payload] as a portable armored string (`GPACA1:<base64>`).
  static String encodeArmored({
    required Map<String, dynamic> payload,
    required String passphrase,
    GpacaPackageKind kind = GpacaPackageKind.fullBackup,
    bool preferGzip = true,
    int iterations = minProductionIterations,
    bool allowTestIterations = false,
    DateTime? createdAtUtc,
  }) {
    final binary = encodeBytes(
      payload: payload,
      passphrase: passphrase,
      kind: kind,
      preferGzip: preferGzip,
      iterations: iterations,
      allowTestIterations: allowTestIterations,
      createdAtUtc: createdAtUtc,
    );
    return '$armorPrefix${base64Encode(binary)}';
  }

  /// Decodes a portable armored string (`GPACA1:<base64>` or raw base64).
  static GpacaDecodedEnvelope decodeArmored({
    required String armored,
    required String passphrase,
    GpacaPackageKind expectedKind = GpacaPackageKind.fullBackup,
    bool allowTestIterations = false,
  }) {
    var cleaned = armored.trim();
    if (cleaned.isEmpty) {
      throw const GpacaBackupException(
        'Cole o conteúdo do arquivo .gpaca para continuar.',
      );
    }
    if (cleaned.startsWith(armorPrefix)) {
      cleaned = cleaned.substring(armorPrefix.length);
    }
    if (cleaned.length > maxArmoredRawInputChars) {
      throw const GpacaBackupException(
        'O pacote .gpaca excede o limite máximo de 25 MB.',
      );
    }
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) {
      throw const GpacaBackupException(
        'Cole o conteúdo do arquivo .gpaca para continuar.',
      );
    }
    if (cleaned.length > maxArmoredBase64Chars) {
      throw const GpacaBackupException(
        'O pacote .gpaca excede o limite máximo de 25 MB.',
      );
    }
    final Uint8List rawBytes;
    try {
      rawBytes = Uint8List.fromList(base64Decode(cleaned));
    } catch (_) {
      throw const GpacaBackupException(
        'Conteúdo .gpaca inválido. Verifique se copiou o pacote completo.',
      );
    }
    if (rawBytes.length > maxGpacaBackupBytes) {
      throw const GpacaBackupException(
        'O pacote .gpaca excede o limite máximo de 25 MB.',
      );
    }
    return decodeBytes(
      bytes: rawBytes,
      passphrase: passphrase,
      expectedKind: expectedKind,
      allowTestIterations: allowTestIterations,
    );
  }
}
