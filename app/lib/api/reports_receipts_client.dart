import 'dart:convert';
import 'dart:typed_data';

import '../storage/file_transfer_helper_base.dart';
import 'api_models.dart';
import 'granapaca_api_client.dart';
import 'http_transport.dart';
import 'receipt_binary_transport.dart';

class ServerReceiptItem {
  const ServerReceiptItem({
    required this.id,
    required this.itemIndex,
    required this.description,
    required this.quantity,
    required this.unitPriceCents,
    required this.totalCents,
    this.suggestedCategory,
  });

  final String id;
  final int itemIndex;
  final String description;
  final double quantity;
  final int unitPriceCents;
  final int totalCents;
  final String? suggestedCategory;

  factory ServerReceiptItem.fromJson(Map<String, dynamic> json) =>
      ServerReceiptItem(
        id: (json['id'] ?? '').toString(),
        itemIndex: (json['itemIndex'] as num?)?.toInt() ?? 0,
        description: (json['description'] ?? '').toString(),
        quantity: (json['quantity'] as num?)?.toDouble() ?? 1.0,
        unitPriceCents: (json['unitPriceCents'] as num?)?.toInt() ?? 0,
        totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
        suggestedCategory: json['suggestedCategory'] as String?,
      );
}

class ServerReceipt {
  const ServerReceipt({
    required this.id,
    this.transactionId,
    required this.fileName,
    required this.contentType,
    required this.fileSizeBytes,
    required this.hasStoredFile,
    this.nfceAccessKey,
    this.issuerName,
    this.issuedOn,
    this.totalCents,
    required this.createdAt,
    this.items = const [],
  });

  final String id;
  final String? transactionId;
  final String fileName;
  final String contentType;
  final int fileSizeBytes;
  final bool hasStoredFile;
  final String? nfceAccessKey;
  final String? issuerName;
  final DateTime? issuedOn;
  final int? totalCents;
  final DateTime createdAt;
  final List<ServerReceiptItem> items;

  ServerReceipt copyWith({String? transactionId}) => ServerReceipt(
    id: id,
    transactionId: transactionId ?? this.transactionId,
    fileName: fileName,
    contentType: contentType,
    fileSizeBytes: fileSizeBytes,
    hasStoredFile: hasStoredFile,
    nfceAccessKey: nfceAccessKey,
    issuerName: issuerName,
    issuedOn: issuedOn,
    totalCents: totalCents,
    createdAt: createdAt,
    items: items,
  );

  factory ServerReceipt.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return ServerReceipt(
      id: (json['id'] ?? '').toString(),
      transactionId: json['transactionId']?.toString(),
      fileName: (json['fileName'] ?? 'comprovante').toString(),
      contentType: (json['contentType'] ?? 'application/octet-stream')
          .toString(),
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      hasStoredFile: (json['hasStoredFile'] as bool?) ?? false,
      nfceAccessKey: json['nfceAccessKey'] as String?,
      issuerName: json['issuerName'] as String?,
      issuedOn: json['issuedOn'] is String
          ? DateTime.tryParse(json['issuedOn'] as String)
          : null,
      totalCents: (json['totalCents'] as num?)?.toInt(),
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now().toUtc(),
      items: List.unmodifiable(
        rawItems.whereType<Map<String, dynamic>>().map(
          ServerReceiptItem.fromJson,
        ),
      ),
    );
  }
}

class DownloadedReceiptFile {
  const DownloadedReceiptFile({
    required this.fileName,
    required this.contentType,
    required this.bytes,
  });

  final String fileName;
  final String contentType;
  final Uint8List bytes;
}

class AppliedReceiptSplit {
  const AppliedReceiptSplit({
    required this.description,
    required this.amountCents,
    this.category,
    this.essentiality,
  });

  final String description;
  final int amountCents;
  final String? category;
  final String? essentiality;

  factory AppliedReceiptSplit.fromJson(Map<String, dynamic> json) =>
      AppliedReceiptSplit(
        description: (json['description'] ?? '').toString(),
        amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
        category: json['category'] as String?,
        essentiality: json['essentiality'] as String?,
      );
}

class ApplyReceiptSplitsResult {
  const ApplyReceiptSplitsResult({
    required this.receiptId,
    required this.transactionId,
    required this.splitsApplied,
    required this.totalCents,
    required this.splits,
  });

  final String receiptId;
  final String transactionId;
  final int splitsApplied;
  final int totalCents;
  final List<AppliedReceiptSplit> splits;

  factory ApplyReceiptSplitsResult.fromJson(Map<String, dynamic> json) {
    final rawSplits = (json['splits'] as List<dynamic>?) ?? const [];
    return ApplyReceiptSplitsResult(
      receiptId: (json['receiptId'] ?? '').toString(),
      transactionId: (json['transactionId'] ?? '').toString(),
      splitsApplied: (json['splitsApplied'] as num?)?.toInt() ?? 0,
      totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
      splits: List.unmodifiable(
        rawSplits.whereType<Map<String, dynamic>>().map(
          AppliedReceiptSplit.fromJson,
        ),
      ),
    );
  }
}

/// Modular cross-platform client for `/api/v1/export/report.html` and server
/// receipt management endpoints (`/api/v1/receipts*`).
class ReportsReceiptsClient {
  ReportsReceiptsClient({
    HttpTransport? transport,
    ReceiptBinaryTransport? binaryTransport,
    required this._baseUrlProvider,
    required this._tokensProvider,
    required this._refreshHandler,
    required this._onTokensChanged,
  }) : _transport = transport ?? createDefaultHttpTransport(),
       _binaryTransport =
           binaryTransport ?? createDefaultReceiptBinaryTransport();

  /// Creates a client bound to an existing [GranaPaCaApiClient] session.
  factory ReportsReceiptsClient.fromApiClient(
    GranaPaCaApiClient apiClient, {
    HttpTransport? transport,
    ReceiptBinaryTransport? binaryTransport,
  }) => ReportsReceiptsClient(
    transport: transport,
    binaryTransport: binaryTransport,
    baseUrlProvider: () => apiClient.baseUrl,
    tokensProvider: () => apiClient.tokens,
    refreshHandler: apiClient.refresh,
    onTokensChanged: apiClient.setTokens,
  );

  final HttpTransport _transport;
  final ReceiptBinaryTransport _binaryTransport;
  final Uri? Function() _baseUrlProvider;
  final AuthTokens? Function() _tokensProvider;
  final Future<AuthTokens> Function(String refreshToken) _refreshHandler;
  final void Function(AuthTokens? tokens) _onTokensChanged;

  static final RegExp _monthPattern = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
  static const int maxReceiptUploadBytes = maxReceiptFileBytes;
  static const Set<String> allowedReceiptContentTypes = {
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
    'application/xml',
    'text/xml',
  };

  /// Validates and formats a [DateTime] into `YYYY-MM`.
  static String formatMonthParam(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-${month.month.toString().padLeft(2, '0')}';

  /// Fetches the standalone monthly HTML report (`GET /api/v1/export/report.html`).
  Future<String> exportMonthlyReportHtml({String? month}) async {
    final trimmedMonth = month?.trim();
    if (trimmedMonth != null && trimmedMonth.isNotEmpty) {
      if (!_monthPattern.hasMatch(trimmedMonth)) {
        throw const ApiException(
          code: 'invalid_report_query',
          message: 'Mês inválido; use o formato YYYY-MM.',
          statusCode: 400,
        );
      }
      final year = int.parse(trimmedMonth.substring(0, 4));
      if (year < 1900 || year > 2100) {
        throw const ApiException(
          code: 'invalid_report_query',
          message: 'Mês inválido; informe um ano entre 1900 e 2100.',
          statusCode: 400,
        );
      }
    }

    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/export/report.html',
      accept: 'text/html, application/problem+json, application/json',
      queryParameters: {
        if (trimmedMonth != null && trimmedMonth.isNotEmpty)
          'month': trimmedMonth,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível gerar o relatório mensal em HTML.',
    );
    return response.body;
  }

  /// Lists encrypted receipts on the server (`GET /api/v1/receipts`).
  Future<List<ServerReceipt>> listReceipts({String? transactionId}) async {
    final trimmedTx = transactionId?.trim();
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/receipts',
      accept: 'application/json, application/problem+json',
      queryParameters: {
        if (trimmedTx != null && trimmedTx.isNotEmpty)
          'transactionId': trimmedTx,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar os comprovantes do servidor.',
    );
    final decoded = _decodeJsonMap(response.body);
    final rawItems = (decoded['items'] as List<dynamic>?) ?? const [];
    return List.unmodifiable(
      rawItems.whereType<Map<String, dynamic>>().map(ServerReceipt.fromJson),
    );
  }

  /// Uploads an encrypted receipt file (`POST /api/v1/receipts`).
  Future<ServerReceipt> uploadReceipt({
    required String fileName,
    required String contentType,
    required Uint8List bytes,
    String? transactionId,
  }) async {
    final safeName = sanitizeTransferFileName(fileName, fallback: 'comprovante');
    final normalizedType = _normalizeReceiptMimeType(contentType, safeName);
    if (!allowedReceiptContentTypes.contains(normalizedType)) {
      throw const ApiException(
        code: 'invalid_receipt_type',
        message:
            'Tipo de arquivo não permitido. Envie imagem (JPEG, PNG, WebP), PDF ou XML.',
        statusCode: 400,
      );
    }
    if (bytes.isEmpty) {
      throw const ApiException(
        code: 'empty_receipt',
        message: 'O arquivo do comprovante está vazio.',
        statusCode: 400,
      );
    }
    if (bytes.length > maxReceiptUploadBytes) {
      throw ApiException(
        code: 'receipt_too_large',
        message:
            'O comprovante excede o limite de ${formatByteSizePtBr(maxReceiptUploadBytes)}.',
        statusCode: 413,
      );
    }

    final trimmedTx = transactionId?.trim();
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/receipts',
      accept: 'application/json, application/problem+json',
      body: {
        if (trimmedTx != null && trimmedTx.isNotEmpty)
          'transactionId': trimmedTx,
        'fileName': safeName,
        'contentType': normalizedType,
        'contentBase64': base64Encode(bytes),
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          response.statusCode == 413
          ? 'O comprovante excede o limite de tamanho aceito pelo servidor.'
          : 'Não foi possível enviar o comprovante para o servidor.',
    );
    return ServerReceipt.fromJson(_decodeJsonMap(response.body));
  }

  /// Downloads decrypted receipt bytes (`GET /api/v1/receipts/{id}/download`).
  Future<DownloadedReceiptFile> downloadReceipt(
    String receiptId, {
    String? fallbackFileName,
    String? fallbackContentType,
  }) async {
    final encodedId = _encodePathSegment(receiptId);
    final response = await _sendAuthorizedBinary(
      path: '/api/v1/receipts/$encodedId/download',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String bodyText = '';
      try {
        bodyText = utf8.decode(response.bytes, allowMalformed: true);
      } catch (_) {}
      _throwIfError(
        HttpTransportResponse(
          statusCode: response.statusCode,
          headers: response.headers,
          body: bodyText,
        ),
        defaultMessage: response.statusCode == 404
            ? 'Comprovante não encontrado no servidor.'
            : 'Não foi possível baixar o comprovante do servidor.',
      );
    }
    final headerName = _extractFileNameFromDisposition(
      response.headers['content-disposition'],
    );
    final rawResolvedName = sanitizeTransferFileName(
      headerName ?? fallbackFileName ?? 'comprovante',
      fallback: 'comprovante',
    );
    final rawContentType = response.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    final candidateType = (rawContentType != null && rawContentType.isNotEmpty)
        ? rawContentType
        : (fallbackContentType?.split(';').first.trim().toLowerCase() ?? '');
    final contentType = allowedReceiptContentTypes.contains(candidateType)
        ? candidateType
        : 'application/octet-stream';
    const safeDownloadExtensions = {
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.pdf',
      '.xml',
    };
    final ext = extensionOfFileName(rawResolvedName);
    final resolvedName =
        contentType == 'application/octet-stream' &&
            ext.isNotEmpty &&
            !safeDownloadExtensions.contains(ext)
        ? '$rawResolvedName.bin'
        : rawResolvedName;

    return DownloadedReceiptFile(
      fileName: resolvedName,
      contentType: contentType,
      bytes: response.bytes,
    );
  }

  /// Deletes a receipt from the server (`DELETE /api/v1/receipts/{id}`).
  Future<void> deleteReceipt(String receiptId) async {
    final encodedId = _encodePathSegment(receiptId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/receipts/$encodedId',
      accept: 'application/json, application/problem+json',
    );
    if (response.statusCode == 204 || response.statusCode == 200) return;
    _throwIfError(
      response,
      defaultMessage: response.statusCode == 404
          ? 'Comprovante não encontrado no servidor.'
          : 'Não foi possível excluir o comprovante no servidor.',
    );
  }

  /// Applies receipt items as exact-cent transaction splits on the server
  /// (`POST /api/v1/receipts/{id}/apply-splits`).
  Future<ApplyReceiptSplitsResult> applyReceiptSplits(
    String receiptId, {
    String? transactionId,
  }) async {
    final encodedId = _encodePathSegment(receiptId);
    final trimmedTx = transactionId?.trim();
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/receipts/$encodedId/apply-splits',
      accept: 'application/json, application/problem+json',
      body: {
        if (trimmedTx != null && trimmedTx.isNotEmpty)
          'transactionId': trimmedTx,
      },
    );
    _throwIfError(
      response,
      defaultMessage: response.statusCode == 404
          ? 'Comprovante ou transação não encontrados no servidor.'
          : 'Não foi possível aplicar a divisão deste comprovante.',
    );
    return ApplyReceiptSplitsResult.fromJson(_decodeJsonMap(response.body));
  }

  String _normalizeReceiptMimeType(String contentType, String fileName) {
    final media = contentType.split(';').first.trim().toLowerCase();
    if (allowedReceiptContentTypes.contains(media)) return media;
    if (media == 'image/jpg') return 'image/jpeg';
    if (media.isEmpty || media == 'application/octet-stream') {
      return inferMimeTypeFromFileName(fileName)
          .split(';')
          .first
          .trim()
          .toLowerCase();
    }
    return media;
  }

  String? _extractFileNameFromDisposition(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final utf8Match = RegExp(
      r"(?:^|;)\s*filename\*\s*=\s*utf-8''([^;]+)",
      caseSensitive: false,
    ).firstMatch(header);
    if (utf8Match != null) {
      final raw = utf8Match.group(1)?.trim() ?? '';
      if (raw.isNotEmpty) {
        try {
          final decoded = Uri.decodeComponent(raw).trim();
          if (decoded.isNotEmpty) return decoded;
        } catch (_) {
          return raw;
        }
      }
    }
    final plainQuoted = RegExp(
      r'(?:^|;)\s*filename\s*=\s*"([^"]*)"',
      caseSensitive: false,
    ).firstMatch(header);
    if (plainQuoted != null) {
      final value = plainQuoted.group(1)?.trim() ?? '';
      return value.isEmpty ? null : value;
    }
    final plainToken = RegExp(
      r'(?:^|;)\s*filename\s*=\s*([^;\s"]+)',
      caseSensitive: false,
    ).firstMatch(header);
    final value = plainToken?.group(1)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  static String _encodePathSegment(String segment) {
    final trimmed = segment.trim();
    if (trimmed.isEmpty ||
        trimmed == '.' ||
        trimmed == '..' ||
        trimmed.contains('/') ||
        trimmed.contains('\\') ||
        trimmed.contains('%') ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed)) {
      throw const ApiException(
        code: 'invalid_path_segment',
        message: 'Identificador de comprovante inválido.',
        statusCode: 400,
      );
    }
    return Uri.encodeComponent(trimmed);
  }

  Uri _buildUri(String path, {Map<String, String>? queryParameters}) {
    final base = _baseUrlProvider();
    if (base == null) {
      throw const ApiException(
        code: 'server_not_configured',
        message: 'Configure primeiro o endereço do seu servidor.',
      );
    }
    final cleanBasePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final cleanSegment = path.startsWith('/') ? path : '/$path';
    final origin = base.replace(path: '', query: null, fragment: null);
    final parsed = Uri.parse('$origin$cleanBasePath$cleanSegment');
    if (queryParameters != null && queryParameters.isNotEmpty) {
      return parsed.replace(queryParameters: queryParameters);
    }
    return parsed;
  }

  Future<BinaryHttpResponse> _sendAuthorizedBinary({
    required String path,
  }) async {
    final current = _tokensProvider();
    if (current == null || current.accessToken.isEmpty) {
      throw const ApiException(
        code: 'unauthenticated',
        message: 'Entre na sua instância para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }

    final uri = _buildUri(path);
    final firstResponse = await _sendRawBinary(
      uri: uri,
      bearerToken: current.accessToken,
    );
    if (firstResponse.statusCode != 401) {
      return firstResponse;
    }

    final latest = _tokensProvider();
    if (latest != null &&
        latest.accessToken.isNotEmpty &&
        latest.accessToken != current.accessToken) {
      return _sendRawBinary(
        uri: uri,
        bearerToken: latest.accessToken,
      );
    }

    if (current.refreshToken.isEmpty) {
      _onTokensChanged(null);
      throw const ApiException(
        code: 'session_expired',
        message: 'Sua sessão expirou. Entre novamente para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }

    final refreshed = await _refreshHandler(current.refreshToken);
    return _sendRawBinary(
      uri: uri,
      bearerToken: refreshed.accessToken,
    );
  }

  Future<BinaryHttpResponse> _sendRawBinary({
    required Uri uri,
    required String bearerToken,
  }) async {
    try {
      return await _binaryTransport.getBytes(
        uri: uri,
        headers: {
          'Accept': '*/*',
          'Authorization': 'Bearer $bearerToken',
        },
        maxBytes: maxReceiptUploadBytes,
      );
    } on UnsupportedError {
      throw const ApiException(
        code: 'web_demo_only',
        message:
            'O download binário de comprovantes não está disponível na demonstração web.',
      );
    } on HttpTransportException catch (error) {
      throw _mapTransportException(error);
    }
  }

  Future<HttpTransportResponse> _sendAuthorized({
    required String method,
    required String path,
    String accept = 'application/json',
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
  }) async {
    final current = _tokensProvider();
    if (current == null || current.accessToken.isEmpty) {
      throw const ApiException(
        code: 'unauthenticated',
        message: 'Entre na sua instância para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }

    final uri = _buildUri(path, queryParameters: queryParameters);
    final firstResponse = await _sendRaw(
      method: method,
      uri: uri,
      accept: accept,
      body: body,
      bearerToken: current.accessToken,
    );
    if (firstResponse.statusCode != 401) {
      return firstResponse;
    }

    final latest = _tokensProvider();
    if (latest != null &&
        latest.accessToken.isNotEmpty &&
        latest.accessToken != current.accessToken) {
      return _sendRaw(
        method: method,
        uri: uri,
        accept: accept,
        body: body,
        bearerToken: latest.accessToken,
      );
    }

    if (current.refreshToken.isEmpty) {
      _onTokensChanged(null);
      throw const ApiException(
        code: 'session_expired',
        message: 'Sua sessão expirou. Entre novamente para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }

    final refreshed = await _refreshHandler(current.refreshToken);
    return _sendRaw(
      method: method,
      uri: uri,
      accept: accept,
      body: body,
      bearerToken: refreshed.accessToken,
    );
  }

  Future<HttpTransportResponse> _sendRaw({
    required String method,
    required Uri uri,
    required String accept,
    Map<String, dynamic>? body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Accept': accept,
      if (body != null) 'Content-Type': 'application/json; charset=utf-8',
      if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
    };
    try {
      return await _transport.send(
        HttpTransportRequest(
          method: method,
          uri: uri,
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        ),
      );
    } on UnsupportedError {
      throw const ApiException(
        code: 'web_demo_only',
        message:
            'No modo demonstração pela web não há conexão com servidores '
            'externos.',
      );
    } on HttpTransportException catch (error) {
      throw _mapTransportException(error);
    }
  }

  ApiException _mapTransportException(HttpTransportException error) {
    switch (error.kind) {
      case HttpTransportErrorKind.tls:
        return const ApiException(
          code: 'tls_error',
          message:
              'Não foi possível validar a conexão segura com esse servidor. '
              'Confira o certificado HTTPS da sua instância.',
        );
      case HttpTransportErrorKind.timeout:
        return const ApiException(
          code: 'timeout',
          message:
              'O servidor demorou demais para responder. Confira se a sua '
              'instância está ligada e tente novamente.',
          isOffline: true,
        );
      case HttpTransportErrorKind.unsupportedWeb:
        return const ApiException(
          code: 'web_demo_only',
          message:
              'No modo demonstração pela web não há conexão com servidores '
              'externos.',
        );
      case HttpTransportErrorKind.network:
        return const ApiException(
          code: 'network_error',
          message:
              'Não conseguimos alcançar esse servidor. Verifique a conexão '
              'com a internet ou com a sua rede privada (como Tailscale).',
          isOffline: true,
        );
    }
  }

  Map<String, dynamic> _decodeJsonMap(String body) {
    if (body.trim().isEmpty) return const <String, dynamic>{};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    throw const ApiException(
      code: 'invalid_json',
      message: 'O servidor enviou uma resposta inesperada.',
    );
  }

  void _throwIfError(
    HttpTransportResponse response, {
    required String defaultMessage,
  }) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;

    String code = 'http_${response.statusCode}';
    String message = defaultMessage;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final problemCode = decoded['code'];
        final serverCode = decoded['error'];
        final problemType = decoded['type'];
        final problemDetail = decoded['detail'];
        final problemTitle = decoded['title'];
        final serverMsg = decoded['message'];

        if (problemCode is String && problemCode.trim().isNotEmpty) {
          code = problemCode.trim();
        } else if (serverCode is String && serverCode.isNotEmpty) {
          code = serverCode;
        } else if (problemType is String &&
            problemType.trim().isNotEmpty &&
            problemType != 'about:blank') {
          code = problemType.trim();
        }

        if (problemDetail is String && problemDetail.trim().isNotEmpty) {
          message = problemDetail.trim();
        } else if (serverMsg is String && serverMsg.trim().isNotEmpty) {
          message = serverMsg.trim();
        } else if (problemTitle is String && problemTitle.trim().isNotEmpty) {
          message = problemTitle.trim();
        }
      }
    } catch (_) {}

    throw ApiException(
      code: code,
      message: message,
      statusCode: response.statusCode,
      isUnauthorized: response.statusCode == 401,
    );
  }
}
