import 'dart:convert';

import 'api_models.dart';
import 'granapaca_api_client.dart';
import 'http_transport.dart';

/// Modular cross-platform client for `/api/v1/export/report.html` and server
/// receipt management endpoints (`/api/v1/receipts*`).
class ReportsReceiptsClient {
  ReportsReceiptsClient({
    HttpTransport? transport,
    required this._baseUrlProvider,
    required this._tokensProvider,
    required this._refreshHandler,
    required this._onTokensChanged,
  }) : _transport = transport ?? createDefaultHttpTransport();

  /// Creates a client bound to an existing [GranaPaCaApiClient] session.
  factory ReportsReceiptsClient.fromApiClient(
    GranaPaCaApiClient apiClient, {
    HttpTransport? transport,
  }) => ReportsReceiptsClient(
    transport: transport,
    baseUrlProvider: () => apiClient.baseUrl,
    tokensProvider: () => apiClient.tokens,
    refreshHandler: apiClient.refresh,
    onTokensChanged: apiClient.setTokens,
  );

  final HttpTransport _transport;
  final Uri? Function() _baseUrlProvider;
  final AuthTokens? Function() _tokensProvider;
  final Future<AuthTokens> Function(String refreshToken) _refreshHandler;
  final void Function(AuthTokens? tokens) _onTokensChanged;

  static final RegExp _monthPattern = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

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
      switch (error.kind) {
        case HttpTransportErrorKind.tls:
          throw const ApiException(
            code: 'tls_error',
            message:
                'Não foi possível validar a conexão segura com esse servidor. '
                'Confira o certificado HTTPS da sua instância.',
          );
        case HttpTransportErrorKind.timeout:
          throw const ApiException(
            code: 'timeout',
            message:
                'O servidor demorou demais para responder. Confira se a sua '
                'instância está ligada e tente novamente.',
            isOffline: true,
          );
        case HttpTransportErrorKind.unsupportedWeb:
          throw const ApiException(
            code: 'web_demo_only',
            message:
                'No modo demonstração pela web não há conexão com servidores '
                'externos.',
          );
        case HttpTransportErrorKind.network:
          throw const ApiException(
            code: 'network_error',
            message:
                'Não conseguimos alcançar esse servidor. Verifique a conexão '
                'com a internet ou com a sua rede privada (como Tailscale).',
            isOffline: true,
          );
      }
    }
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
