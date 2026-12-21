import 'dart:convert';

import '../finance/cards_transfers_engine.dart';
import '../finance/irpf_nfce_engine.dart';
import '../finance/model.dart';
import '../finance/planning_pacoca_engine.dart';
import '../finance/taxonomy.dart';
import 'api_models.dart';
import 'http_transport.dart';

/// Cross-platform, zero-dependency HTTP client for the GranaPaCá self-hosted
/// `/api/v1/*` backend (RF-01, RF-02, RF-03, RF-12, RF-13, RF-14, RF-21).
class GranaPaCaApiClient {
  GranaPaCaApiClient({
    HttpTransport? transport,
    this._baseUrl,
    AuthTokens? initialTokens,
    this.onTokensChanged,
  }) : _transport = transport ?? createDefaultHttpTransport(),
       _tokens = initialTokens;

  final HttpTransport _transport;
  Uri? _baseUrl;
  AuthTokens? _tokens;
  Future<AuthTokens>? _ongoingRefresh;

  /// Callback triggered whenever access/refresh tokens rotate or are cleared.
  void Function(AuthTokens? tokens)? onTokensChanged;

  bool get isTransportSupported => _transport.isSupported;
  Uri? get baseUrl => _baseUrl;
  AuthTokens? get tokens => _tokens;
  bool get isAuthenticated => _tokens != null && _tokens!.accessToken.isNotEmpty;

  void setBaseUrl(Uri? uri) {
    _baseUrl = uri;
  }

  void setTokens(AuthTokens? tokens) {
    _tokens = tokens;
    onTokensChanged?.call(tokens);
  }

  static bool _isLoopbackHost(String host) {
    final normalized = host.toLowerCase().trim();
    return normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '::1' ||
        normalized == '[::1]';
  }

  /// Validates and normalizes a user-provided server URL (RF-01).
  ///
  /// Enforces HTTPS for all remote hosts; plain HTTP is allowed exclusively
  /// for local loopback addresses (`localhost`, `127.0.0.1`, `::1`).
  static Uri normalizeServerUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const ApiException(
        code: 'invalid_url',
        message: 'Informe o endereço do seu servidor GranaPaCá.',
      );
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null ||
        !(parsed.scheme == 'https' || parsed.scheme == 'http') ||
        parsed.host.isEmpty) {
      throw const ApiException(
        code: 'invalid_url',
        message:
            'Use um endereço completo começando com https:// '
            '(por exemplo, https://financas.minha-rede.ts.net).',
      );
    }
    if (parsed.userInfo.isNotEmpty) {
      throw const ApiException(
        code: 'invalid_url',
        message: 'O endereço do servidor não pode conter credenciais na URL.',
      );
    }
    if (parsed.scheme == 'http' && !_isLoopbackHost(parsed.host)) {
      throw const ApiException(
        code: 'insecure_http_not_allowed',
        message:
            'Use https:// para conectar a servidores fora deste aparelho. '
            'http:// só é permitido para localhost, 127.0.0.1 ou ::1.',
      );
    }
    final normalizedPath = parsed.path.endsWith('/')
        ? parsed.path.substring(0, parsed.path.length - 1)
        : parsed.path;
    return parsed.replace(
      path: normalizedPath,
      query: null,
      fragment: null,
    );
  }

  static String _encodePathSegment(String segment) {
    final trimmed = segment.trim();
    if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') {
      throw const ApiException(
        code: 'invalid_path_segment',
        message: 'Identificador de recurso inválido.',
      );
    }
    return Uri.encodeComponent(trimmed);
  }

  Uri _buildUri(
    String path, {
    Uri? overrideBaseUrl,
    Map<String, String>? queryParameters,
  }) {
    final base = overrideBaseUrl ?? _baseUrl;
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

  /// RF-01: verifies that [baseUrl] points to a compatible GranaPaCá instance.
  Future<ServerInfo> fetchServerInfo(Uri baseUrl) async {
    final response = await _sendRaw(
      method: 'GET',
      uri: _buildUri('/api/v1/server-info', overrideBaseUrl: baseUrl),
    );
    if (response.statusCode != 200) {
      throw ApiException(
        code: 'not_granapaca_server',
        message:
            'Esse endereço respondeu, mas não parece ser uma instância do '
            'GranaPaCá. Confira a URL informada.',
        statusCode: response.statusCode,
      );
    }
    final map = _decodeJsonMap(
      response.body,
      fallbackMessage:
          'Esse endereço não devolveu uma resposta válida do GranaPaCá.',
    );
    final info = ServerInfo.fromJson(map);
    if (info.app != 'GranaPaCa') {
      throw const ApiException(
        code: 'not_granapaca_server',
        message:
            'O servidor encontrado não é uma instância do GranaPaCá. '
            'Confira o endereço digitado.',
      );
    }
    if (info.apiVersion != 1) {
      throw const ApiException(
        code: 'incompatible_api_version',
        message:
            'A versão desse servidor não é compatível com esta versão do app. '
            'Atualize o app ou o servidor para continuar.',
      );
    }
    return info;
  }

  /// RF-02: creates the single owner account on a fresh instance.
  Future<SetupOwnerResult> setupOwner({
    required String email,
    required String displayName,
    required String password,
    String? householdName,
    String? timezone,
  }) async {
    final response = await _sendRaw(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/setup'),
      body: {
        'email': email.trim(),
        'displayName': displayName.trim(),
        'password': password,
        'householdName': householdName,
        'timezone': timezone,
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível criar a conta proprietária neste momento.',
    );
    final map = _decodeJsonMap(response.body);
    return SetupOwnerResult.fromJson(map);
  }

  /// RF-03: authenticates with password + optional TOTP or recovery code.
  Future<LoginResult> login({
    required String email,
    required String password,
    String? totpCode,
    String? recoveryCode,
    String? deviceName,
  }) async {
    final response = await _sendRaw(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/login'),
      body: {
        'email': email.trim(),
        'password': password,
        if (totpCode != null && totpCode.trim().isNotEmpty)
          'totpCode': totpCode.trim(),
        if (recoveryCode != null && recoveryCode.trim().isNotEmpty)
          'recoveryCode': recoveryCode.trim(),
        if (deviceName != null && deviceName.trim().isNotEmpty)
          'deviceName': deviceName.trim(),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'E-mail, senha ou código de verificação inválidos.',
    );
    final map = _decodeJsonMap(response.body);
    final status = (map['status'] as String?) ?? '';
    if (status == 'totp_setup_required') {
      final pendingToken = (map['pendingToken'] as String?) ?? '';
      if (pendingToken.isEmpty) {
        throw const ApiException(
          code: 'invalid_response',
          message: 'Não foi possível iniciar a configuração do autenticador.',
        );
      }
      return LoginResult.totpSetupRequired(pendingToken);
    }
    if (status == 'authenticated') {
      final tokens = AuthTokens.fromJson(map);
      setTokens(tokens);
      return LoginResult.authenticated(tokens);
    }
    throw const ApiException(
      code: 'unexpected_login_status',
      message: 'Resposta inesperada do servidor ao entrar.',
    );
  }

  /// RF-03: begins mandatory TOTP 2FA enrollment for a pending login.
  Future<TotpSetupData> beginTotpSetup(String pendingToken) async {
    final response = await _sendRaw(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/totp/setup'),
      body: {'pendingToken': pendingToken},
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível gerar a chave do autenticador. Tente entrar novamente.',
    );
    return TotpSetupData.fromJson(_decodeJsonMap(response.body));
  }

  /// RF-03: verifies the first 6-digit TOTP code, enables 2FA, and returns
  /// the 8 one-time recovery codes alongside session tokens.
  Future<TotpConfirmResult> confirmTotp(
    String pendingToken,
    String code,
  ) async {
    final response = await _sendRaw(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/totp/confirm'),
      body: {'pendingToken': pendingToken, 'totpCode': code.trim()},
    );
    _throwIfError(
      response,
      defaultMessage:
          'Código do autenticador inválido. Confira o código de 6 dígitos e tente novamente.',
    );
    final result = TotpConfirmResult.fromJson(_decodeJsonMap(response.body));
    setTokens(result.tokens);
    return result;
  }

  /// ADR-019: rotates refresh + access tokens.
  Future<AuthTokens> refresh(String refreshToken) async {
    final inFlight = _ongoingRefresh;
    if (inFlight != null) return inFlight;

    final future = _performRefresh(refreshToken);
    _ongoingRefresh = future;
    try {
      return await future;
    } finally {
      if (identical(_ongoingRefresh, future)) {
        _ongoingRefresh = null;
      }
    }
  }

  Future<AuthTokens> _performRefresh(String refreshToken) async {
    final response = await _sendRaw(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/refresh'),
      body: {'refreshToken': refreshToken},
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      setTokens(null);
      throw const ApiException(
        code: 'session_expired',
        message: 'Sua sessão expirou. Entre novamente para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível renovar a sua sessão.',
    );
    final rotated = AuthTokens.fromJson(_decodeJsonMap(response.body));
    setTokens(rotated);
    return rotated;
  }

  /// RF-03: revokes the current session on the server and clears local tokens.
  Future<void> logout() async {
    final current = _tokens;
    try {
      if (current != null && current.accessToken.isNotEmpty) {
        await _sendRaw(
          method: 'POST',
          uri: _buildUri('/api/v1/auth/logout'),
          bearerToken: current.accessToken,
        );
      }
    } catch (_) {
      // Always clear local session even if the server is temporarily offline.
    } finally {
      setTokens(null);
    }
  }

  /// RF-03: lists active device sessions for the authenticated owner.
  Future<List<ActiveSession>> listSessions() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/auth/sessions',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar as sessões ativas.',
    );
    final decoded = _decodeJsonDynamic(response.body);
    final list = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic>
              ? (decoded['items'] as List<dynamic>? ?? const [])
              : const []);
    return list
        .whereType<Map<String, dynamic>>()
        .map(ActiveSession.fromJson)
        .toList(growable: false);
  }

  /// RF-03: revokes a specific session by id.
  Future<void> revokeSession(String sessionId) async {
    final encodedId = _encodePathSegment(sessionId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/auth/sessions/$encodedId',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível encerrar a sessão selecionada.',
    );
  }

  /// RF-12 & RF-13: triggers bank synchronization on the server.
  Future<SyncConnectionsResult> syncConnections() async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/connections/sync',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível sincronizar suas conexões bancárias.',
    );
    return SyncConnectionsResult.fromJson(_decodeJsonMap(response.body));
  }

  /// RF-12: registers a Pluggy item ID with the self-hosted backend.
  Future<BankConnectionInfo> registerPluggyConnection(
    String itemId, {
    String? institutionName,
    String? brandColor,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/connections/pluggy',
      body: {
        'externalItemId': itemId.trim(),
        if (institutionName != null && institutionName.trim().isNotEmpty)
          'institutionName': institutionName.trim(),
        if (brandColor != null && brandColor.trim().isNotEmpty)
          'brandColor': brandColor.trim(),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível vincular essa conexão do Meu Pluggy.',
    );
    return BankConnectionInfo.fromJson(_decodeJsonMap(response.body));
  }

  /// RF-14: fetches all configured bank connections and their health/expiry.
  Future<List<BankConnectionInfo>> fetchConnections() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/connections',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar as conexões bancárias.',
    );
    final decoded = _decodeJsonDynamic(response.body);
    final list = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic>
              ? (decoded['items'] as List<dynamic>? ?? const [])
              : const []);
    return list
        .whereType<Map<String, dynamic>>()
        .map(BankConnectionInfo.fromJson)
        .toList(growable: false);
  }

  /// RF-21: incremental delta synchronization using an opaque server cursor.
  Future<SyncChangesResponse> fetchSyncChanges({
    String? cursor,
    int? limit,
  }) async {
    final query = <String, String>{
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (limit != null && limit > 0) 'limit': '$limit',
    };
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/sync/changes',
      queryParameters: query.isNotEmpty ? query : null,
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível buscar as atualizações do servidor.',
    );
    return SyncChangesResponse.fromJson(_decodeJsonMap(response.body));
  }

  /// RF-24 & RF-31: persists manual transaction adjustments on the backend
  /// (`POST /api/v1/transactions/{id}/adjustments`).
  Future<List<TxAdjustment>> applyTransactionAdjustments({
    required String transactionId,
    SpendingCategory? category,
    bool clearCategory = false,
    Essentiality? essentiality,
    bool clearEssentiality = false,
    TxKind? kind,
    String? description,
    PaymentMethod? paymentMethod,
    bool? isAtypical,
    String? reason,
  }) async {
    final body = <String, dynamic>{
      if (category != null) 'category': category.name,
      if (clearCategory) 'clearCategory': true,
      if (essentiality != null) 'essentiality': essentiality.name,
      if (clearEssentiality) 'clearEssentiality': true,
      if (kind != null) 'kind': txKindToApiString(kind),
      if (description != null && description.trim().isNotEmpty)
        'description': description.trim(),
      if (paymentMethod != null) 'paymentMethod': paymentMethod.name,
      'isAtypical': ?isAtypical,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };
    final encodedTxId = _encodePathSegment(transactionId);
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transactions/$encodedTxId/adjustments',
      body: body,
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível salvar a correção no servidor.',
    );
    final map = _decodeJsonMap(response.body);
    final fallbackTxId = stableTransactionId(transactionId);
    final applied = (map['appliedAdjustments'] as List<dynamic>?) ?? const [];
    return applied
        .whereType<Map<String, dynamic>>()
        .map((j) => adjustmentFromJson(j, fallbackTxId: fallbackTxId))
        .toList(growable: false);
  }

  /// RF-25: appends an undo record on the backend
  /// (`POST /api/v1/transactions/{id}/adjustments/{adjustmentId}/undo`).
  Future<TxAdjustment?> undoTransactionAdjustment({
    required String transactionId,
    required String adjustmentId,
  }) async {
    final encodedTxId = _encodePathSegment(transactionId);
    final encodedAdjId = _encodePathSegment(adjustmentId);
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transactions/$encodedTxId/adjustments/$encodedAdjId/undo',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível desfazer o ajuste no servidor.',
    );
    final map = _decodeJsonMap(response.body);
    final raw = map['adjustment'];
    if (raw is Map<String, dynamic>) {
      return adjustmentFromJson(
        raw,
        fallbackTxId: stableTransactionId(transactionId),
      );
    }
    return null;
  }

  /// RF-26 & RF-31: creates a user classification rule on the backend
  /// (`POST /api/v1/rules`).
  Future<UserRule> createRule({
    required String matchMerchant,
    required String name,
    required String explanation,
    SpendingCategory? category,
    Essentiality? essentiality,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/rules',
      body: {
        'name': name,
        'explanation': explanation,
        'matchMerchant': matchMerchant,
        if (category != null) 'category': category.name,
        if (essentiality != null) 'essentiality': essentiality.name,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível salvar a regra no servidor.',
    );
    return userRuleFromJson(_decodeJsonMap(response.body));
  }

  /// RF-27: activates or deactivates a classification rule on the backend
  /// (`PATCH /api/v1/rules/{id}`).
  Future<UserRule> updateRuleActive({
    required String ruleId,
    required bool isActive,
  }) async {
    final encodedRuleId = _encodePathSegment(ruleId);
    final response = await _sendAuthorized(
      method: 'PATCH',
      path: '/api/v1/rules/$encodedRuleId',
      body: {'isActive': isActive},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível atualizar a regra no servidor.',
    );
    return userRuleFromJson(_decodeJsonMap(response.body));
  }

  /// RF-27: removes a classification rule on the backend
  /// (`DELETE /api/v1/rules/{id}`).
  Future<void> deleteRule(String ruleId) async {
    final encodedRuleId = _encodePathSegment(ruleId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/rules/$encodedRuleId',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível remover a regra no servidor.',
    );
  }

  /// RF-44: records a physical-cash expense on the self-hosted server
  /// (`POST /api/v1/transactions/cash`) with idempotency via [clientMutationId].
  Future<({Transaction transaction, String? serverUuid})> createCashTransaction({
    required DateTime date,
    required String description,
    required int amountCents,
    TxKind kind = TxKind.expense,
    SpendingCategory? category,
    Essentiality? essentiality,
    List<String> tags = const [],
    String? clientMutationId,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transactions/cash',
      body: {
        'occurredOn': date.toIso8601String().substring(0, 10),
        'description': description.trim(),
        'amountCents': -amountCents.abs(),
        'kind': txKindToApiString(kind),
        if (category != null) 'category': category.name,
        if (essentiality != null) 'essentiality': essentiality.name,
        if (tags.isNotEmpty) 'tags': tags,
        if (clientMutationId != null && clientMutationId.trim().isNotEmpty)
          'clientMutationId': clientMutationId.trim(),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível registrar o gasto em dinheiro no servidor.',
    );
    final map = _decodeJsonMap(response.body);
    final rawId = map['id']?.toString();
    final tx = transactionFromJson(map);
    return (
      transaction: tx,
      serverUuid: (rawId != null && rawId.isNotEmpty) ? rawId : null,
    );
  }

  /// RF-23: replaces tags attached to a transaction
  /// (`PUT /api/v1/transactions/{id}/tags`).
  Future<void> updateTransactionTags(
    String transactionId,
    List<String> tags,
  ) async {
    final encodedTxId = _encodePathSegment(transactionId);
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/transactions/$encodedTxId/tags',
      body: {'tags': tags},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível atualizar as tags da transação.',
    );
  }

  /// RN-24: replaces transaction splits enforcing exact-cent signed total on
  /// server (`PUT /api/v1/transactions/{id}/splits` with `parts` payload).
  Future<void> replaceTransactionSplits({
    required String transactionId,
    required int transactionAmountCents,
    required List<TxSplit> splits,
  }) async {
    final sign = transactionAmountCents < 0 ? -1 : 1;
    final encodedTxId = _encodePathSegment(transactionId);
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/transactions/$encodedTxId/splits',
      body: {
        'parts': [
          for (final s in splits)
            {
              'description': s.description,
              'amountCents': sign * s.amountCents.abs(),
              if (s.category != null) 'category': s.category!.name,
              if (s.essentiality != null) 'essentiality': s.essentiality!.name,
            },
        ],
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível salvar a divisão da transação.',
    );
  }

  /// Applies bulk adjustments across multiple transaction UUIDs and returns
  /// the persisted server adjustment records (`POST /api/v1/transactions/bulk-adjustments`).
  Future<List<TxAdjustment>> applyBulkAdjustments({
    required List<String> transactionIds,
    SpendingCategory? category,
    bool clearCategory = false,
    Essentiality? essentiality,
    bool clearEssentiality = false,
    PaymentMethod? paymentMethod,
    bool? isAtypical,
    String? reason,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transactions/bulk-adjustments',
      body: {
        'transactionIds': transactionIds,
        if (category != null) 'category': category.name,
        if (clearCategory) 'clearCategory': true,
        if (essentiality != null) 'essentiality': essentiality.name,
        if (clearEssentiality) 'clearEssentiality': true,
        if (paymentMethod != null) 'paymentMethod': paymentMethod.name,
        'isAtypical': ?isAtypical,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível aplicar a correção em lote.',
    );
    if (response.body.trim().isEmpty) return const [];
    final map = _decodeJsonMap(response.body);
    final raw = (map['adjustments'] as List<dynamic>?) ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(adjustmentFromJson)
        .toList(growable: false);
  }

  /// Fetches planning overview (budgets, goals, spending alert rules) for
  /// [month] (`GET /api/v1/planning/overview`).
  Future<PlanningOverviewData> fetchPlanningOverview({DateTime? month}) async {
    final query = month == null
        ? null
        : {
            'month':
                '${month.year}-${month.month.toString().padLeft(2, '0')}',
          };
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/planning/overview',
      queryParameters: query,
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar o planejamento no servidor.',
    );
    return PlanningOverviewData.fromJson(_decodeJsonMap(response.body));
  }

  /// Creates or updates a monthly category budget on the server
  /// (`PUT /api/v1/planning/budgets`).
  Future<Budget> upsertBudget(Budget budget) async {
    final thresholdPercent = (budget.alertThreshold * 100).round().clamp(1, 100);
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/planning/budgets',
      body: {
        'category': budget.category.name,
        'monthLimitCents': budget.limitCents,
        'alertThresholdPercent': thresholdPercent,
        'isActive': true,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível salvar o orçamento.',
    );
    return budgetFromApiJson(_decodeJsonMap(response.body), fallback: budget);
  }

  /// Removes a monthly budget on the server
  /// (`DELETE /api/v1/planning/budgets/{id}`).
  Future<void> deleteBudget(String budgetId) async {
    final encodedId = _encodePathSegment(budgetId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/planning/budgets/$encodedId',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível remover o orçamento.',
    );
  }

  /// Creates a financial goal on the server (`POST /api/v1/planning/goals`).
  Future<Goal> createGoal(Goal goal) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/planning/goals',
      body: {
        'name': goal.name,
        'targetCents': goal.targetCents,
        'currentCents': goal.currentCents,
        if (goal.targetDate != null)
          'targetDate': goal.targetDate!.toIso8601String().substring(0, 10),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível criar a meta financeira.',
    );
    return goalFromApiJson(_decodeJsonMap(response.body), fallback: goal);
  }

  /// Records a contribution toward an existing financial goal
  /// (`PATCH /api/v1/planning/goals/{id}` with `addCents`).
  Future<Goal> contributeGoal(String goalId, int amountCents) async {
    final encodedId = _encodePathSegment(goalId);
    final response = await _sendAuthorized(
      method: 'PATCH',
      path: '/api/v1/planning/goals/$encodedId',
      body: {'addCents': amountCents},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível registrar o aporte na meta.',
    );
    return goalFromApiJson(_decodeJsonMap(response.body));
  }

  /// Removes a financial goal on the server
  /// (`DELETE /api/v1/planning/goals/{id}`).
  Future<void> deleteGoal(String goalId) async {
    final encodedId = _encodePathSegment(goalId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/planning/goals/$encodedId',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível remover a meta financeira.',
    );
  }

  /// Registers a custom spending alert threshold rule on the server
  /// (`POST /api/v1/planning/alert-rules`).
  Future<SpendingAlertRule> createSpendingAlertRule(
    SpendingAlertRule rule,
  ) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/planning/alert-rules',
      body: {
        'expression': rule.rawExpression,
        if (rule.category != null) 'category': rule.category!.name,
        if (rule.keyword != null && rule.keyword!.trim().isNotEmpty)
          'merchantKeyword': rule.keyword!.trim(),
        'limitCents': rule.thresholdCents,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível criar o alerta de gasto.',
    );
    return spendingAlertRuleFromApiJson(
      _decodeJsonMap(response.body),
      fallback: rule,
    );
  }

  /// Activates or deactivates a custom spending alert rule on the server
  /// (`PATCH /api/v1/planning/alert-rules/{id}`).
  Future<SpendingAlertRule> toggleSpendingAlertRule(
    String ruleId,
    bool isActive,
  ) async {
    final encodedId = _encodePathSegment(ruleId);
    final response = await _sendAuthorized(
      method: 'PATCH',
      path: '/api/v1/planning/alert-rules/$encodedId',
      body: {'isActive': isActive},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível atualizar a regra de alerta.',
    );
    return spendingAlertRuleFromApiJson(_decodeJsonMap(response.body));
  }

  /// Removes a custom spending alert rule on the server
  /// (`DELETE /api/v1/planning/alert-rules/{id}`).
  Future<void> deleteSpendingAlertRule(String ruleId) async {
    final encodedId = _encodePathSegment(ruleId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/planning/alert-rules/$encodedId',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível remover a regra de alerta.',
    );
  }

  /// Reads receipt item-analysis consent from the server
  /// (`GET /api/v1/receipts/consent`).
  Future<ReceiptConsentData> fetchReceiptConsent() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/receipts/consent',
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível carregar o consentimento de leitura de notas.',
    );
    return ReceiptConsentData.fromJson(_decodeJsonMap(response.body));
  }

  /// Saves receipt item-analysis consent on the server
  /// (`PUT /api/v1/receipts/consent`).
  Future<void> updateReceiptConsent({
    required bool itemAnalysisAccepted,
    bool dietaryNotesAccepted = false,
  }) async {
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/receipts/consent',
      body: {
        'itemAnalysisAccepted': itemAnalysisAccepted,
        'dietaryNotesAccepted': dietaryNotesAccepted,
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível salvar o consentimento de leitura de notas.',
    );
  }

  /// Submits an NFC-e XML or SEFAZ QR URL for server parsing and linking
  /// (`POST /api/v1/receipts/nfce/parse`).
  Future<Map<String, dynamic>> submitNfceReceipt({
    required String rawInput,
    String? transactionId,
    bool save = true,
  }) async {
    final trimmed = rawInput.trim();
    final isXml = trimmed.startsWith('<');
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/receipts/nfce/parse',
      body: {
        if (isXml) 'xml': trimmed else 'qrUrl': trimmed,
        if (transactionId != null && transactionId.trim().isNotEmpty)
          'transactionId': transactionId.trim(),
        'save': save,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível processar a nota fiscal no servidor.',
    );
    return _decodeJsonMap(response.body);
  }

  /// Imports an OFX or CSV bank statement on the server
  /// (`POST /api/v1/imports/ofx` or `POST /api/v1/imports/csv`).
  Future<Map<String, dynamic>> importStatement({
    required String format,
    required String content,
    required String institutionName,
    required String accountName,
    AccountKind accountKind = AccountKind.checking,
  }) async {
    final normalizedFormat = format.toLowerCase().trim() == 'ofx'
        ? 'ofx'
        : 'csv';
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/imports/$normalizedFormat',
      body: {
        'institutionName': institutionName.trim(),
        'accountName': accountName.trim(),
        'accountKind': accountKindToApiString(accountKind),
        'content': content,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível importar o arquivo de extrato.',
    );
    return _decodeJsonMap(response.body);
  }

  /// Downloads an RFC 4180 CSV export from the server
  /// (`GET /api/v1/export/transactions.csv`).
  Future<String> exportTransactionsCsv({DateTime? from, DateTime? to}) async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/export/transactions.csv',
      queryParameters: {
        if (from != null) 'from': from.toIso8601String().substring(0, 10),
        if (to != null) 'to': to.toIso8601String().substring(0, 10),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível exportar o arquivo CSV.',
    );
    return response.body;
  }

  /// Downloads a full JSON backup from the server
  /// (`GET /api/v1/export/backup.json`).
  Future<String> exportBackupJson() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/export/backup.json',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível gerar o backup JSON.',
    );
    return response.body;
  }

  /// Sends a read-only question to Paçoca assistant on the self-hosted server
  /// (`POST /api/v1/assistant/chat`).
  Future<AssistantMessage> askAssistant({
    required String question,
    required DateTime month,
  }) async {
    final monthParam =
        '${month.year}-${month.month.toString().padLeft(2, '0')}';
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/assistant/chat',
      body: {'message': question.trim(), 'month': monthParam},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível consultar a Paçoca no servidor agora.',
    );
    final map = _decodeJsonMap(response.body);
    return assistantMessageFromApiJson(map);
  }

  /// Fetches recent Paçoca chat history from the server
  /// (`GET /api/v1/assistant/history`).
  Future<List<AssistantMessage>> fetchAssistantHistory() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/assistant/history',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar o histórico da Paçoca.',
    );
    final map = _decodeJsonMap(response.body);
    final items = (map['items'] as List<dynamic>?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(assistantMessageFromApiJson)
        .toList(growable: false);
  }

  /// Fetches low-confidence categorization suggestions from the server
  /// (`GET /api/v1/assistant/suggestions`).
  Future<List<AssistantSuggestion>> fetchAssistantSuggestions() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/assistant/suggestions',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar as sugestões da Paçoca.',
    );
    final map = _decodeJsonMap(response.body);
    final items = (map['items'] as List<dynamic>?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(assistantSuggestionFromApiJson)
        .toList(growable: false);
  }

  /// Fetches the server-side categorization profile catalog and current
  /// household selection (`GET /api/v1/profiles/catalog`).
  Future<ProfileCatalogResponse> fetchProfileCatalog() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/profiles/catalog',
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível carregar o catálogo de perfis no servidor.',
    );
    return ProfileCatalogResponse.fromJson(_decodeJsonMap(response.body));
  }

  /// Previews the profile rules generated for a given profile selection
  /// without saving (`POST /api/v1/profiles/preview`).
  Future<List<ProfileRuleTemplateDto>> previewProfileRules({
    required List<String> occupations,
    required List<String> homeTraits,
    required List<String> transportModes,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/profiles/preview',
      body: {
        'occupations': occupations,
        'homeTraits': homeTraits,
        'transportModes': transportModes,
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível gerar a prévia de regras para este perfil.',
    );
    final map = _decodeJsonMap(response.body);
    final rawRules = (map['rules'] as List<dynamic>?) ?? const [];
    return rawRules
        .whereType<Map<String, dynamic>>()
        .map(ProfileRuleTemplateDto.fromJson)
        .toList(growable: false);
  }

  /// Persists the guided profile selection and returns saved profile rules
  /// (`PUT /api/v1/profiles`).
  Future<List<UserRule>> saveProfileSelection({
    required List<String> occupations,
    required List<String> homeTraits,
    required List<String> transportModes,
    List<String>? acceptedRuleIds,
  }) async {
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/profiles',
      body: {
        'occupations': occupations,
        'homeTraits': homeTraits,
        'transportModes': transportModes,
        'acceptedRuleIds': ?acceptedRuleIds,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível salvar as regras do perfil no servidor.',
    );
    final map = _decodeJsonMap(response.body);
    final rawRules = (map['savedRules'] as List<dynamic>?) ?? const [];
    return rawRules
        .whereType<Map<String, dynamic>>()
        .map(userRuleFromJson)
        .toList(growable: false);
  }

  /// Marks an alert as read on the server (`POST /api/v1/alerts/{id}/read`).
  Future<void> markAlertRead(String alertId) async {
    final encodedId = _encodePathSegment(alertId);
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/alerts/$encodedId/read',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível marcar o alerta como lido.',
    );
  }

  /// Permanently purges the owner account and all household data on the
  /// self-hosted server (`POST /api/v1/account/purge`).
  Future<void> purgeAccount({
    required String password,
    required String totpCode,
    required String confirmationText,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/account/purge',
      body: {
        'password': password,
        'totpCode': totpCode.trim(),
        'confirmationText': confirmationText.trim(),
      },
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      setTokens(null);
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível apagar a conta no servidor.',
    );
  }

  /// Validates an optional AI provider endpoint URL client-side matching
  /// backend `#69` (`AssistantService.TryValidateProviderBaseUrl`):
  /// - Blocks userinfo, metadata/link-local (`169.254.*`, `fe80::*`, `0.0.0.0`,
  ///   `metadata.google.internal`).
  /// - Permits `http://` ONLY for `ollama` and `openai_compatible` when
  ///   targeting loopback or a private/local network host.
  /// - Requires `https://` for every external/public host and all cloud-only
  ///   providers (`google`, `groq`, `openrouter`, `openai`, `anthropic`).
  static Uri validateAiProviderBaseUrl({
    required AiProviderKind provider,
    required String rawUrl,
  }) {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const ApiException(
        code: 'invalid_ai_endpoint',
        message: 'Informe uma URL válida começando com https:// (ou http:// em rede local).',
      );
    }
    if (uri.userInfo.isNotEmpty) {
      throw const ApiException(
        code: 'invalid_ai_endpoint',
        message: 'O endereço do provedor de IA não pode conter credenciais na URL.',
      );
    }

    final host = uri.host.toLowerCase();
    if (_isBlockedMetadataOrLinkLocalHost(host)) {
      throw const ApiException(
        code: 'blocked_ai_endpoint',
        message: 'Este endereço de rede não é permitido como provedor de IA.',
      );
    }

    final isLocalOrPrivate = _isLoopbackOrPrivateHost(host);
    if (!provider.allowsLocalHttp && isLocalOrPrivate) {
      throw const ApiException(
        code: 'blocked_ai_endpoint',
        message: 'Provedores em nuvem não podem apontar para endereços locais ou privados.',
      );
    }
    if (uri.scheme != 'https') {
      if (!(provider.allowsLocalHttp && isLocalOrPrivate)) {
        throw const ApiException(
          code: 'insecure_ai_endpoint',
          message:
              'Conexões externas com provedores de IA exigem HTTPS (https://). '
              'HTTP sem criptografia só é permitido para Ollama ou endpoint '
              'compatível rodando em localhost/rede privada.',
        );
      }
    }
    return uri;
  }

  static List<int>? _parseIpv4Octets(String host) {
    final ipv4 = RegExp(
      r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$',
    ).firstMatch(host);
    if (ipv4 == null) return null;
    final a = int.parse(ipv4.group(1)!);
    final b = int.parse(ipv4.group(2)!);
    final c = int.parse(ipv4.group(3)!);
    final d = int.parse(ipv4.group(4)!);
    if (a > 255 || b > 255 || c > 255 || d > 255) return null;
    return [a, b, c, d];
  }

  static List<int>? _parseIpv6Bytes(String rawHost) {
    var host = rawHost.trim().toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    final zoneIdx = host.indexOf('%');
    if (zoneIdx != -1) {
      host = host.substring(0, zoneIdx);
    }
    if (!host.contains(':')) return null;

    final lastColon = host.lastIndexOf(':');
    final tail = host.substring(lastColon + 1);
    if (tail.contains('.')) {
      final ipv4 = _parseIpv4Octets(tail);
      if (ipv4 == null) return null;
      final hi = ((ipv4[0] << 8) | ipv4[1]).toRadixString(16);
      final lo = ((ipv4[2] << 8) | ipv4[3]).toRadixString(16);
      host = '${host.substring(0, lastColon + 1)}$hi:$lo';
    }

    final halves = host.split('::');
    if (halves.length > 2) return null;

    List<int>? parseGroups(String part) {
      if (part.isEmpty) return <int>[];
      final tokens = part.split(':');
      final groups = <int>[];
      for (final token in tokens) {
        if (token.isEmpty || token.length > 4) return null;
        final val = int.tryParse(token, radix: 16);
        if (val == null || val < 0 || val > 0xFFFF) return null;
        groups.add(val);
      }
      return groups;
    }

    final left = parseGroups(halves[0]);
    if (left == null) return null;
    final List<int> groups;
    if (halves.length == 1) {
      if (left.length != 8) return null;
      groups = left;
    } else {
      final right = parseGroups(halves[1]);
      if (right == null) return null;
      final missing = 8 - left.length - right.length;
      if (missing < 1) return null;
      groups = [...left, ...List<int>.filled(missing, 0), ...right];
    }

    final bytes = <int>[];
    for (final g in groups) {
      bytes.add((g >> 8) & 0xFF);
      bytes.add(g & 0xFF);
    }
    return bytes;
  }

  static bool _isIpv4MetadataOrUnspecified(List<int> o) =>
      (o[0] == 169 && o[1] == 254) || o[0] == 0;

  static bool _isIpv4PrivateOrLoopback(List<int> o) =>
      o[0] == 127 ||
      o[0] == 10 ||
      (o[0] == 172 && o[1] >= 16 && o[1] <= 31) ||
      (o[0] == 192 && o[1] == 168) ||
      (o[0] == 100 && o[1] >= 64 && o[1] <= 127);

  static String _normalizeHost(String rawHost) {
    var normalized = rawHost.trim().toLowerCase();
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    while (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static bool _isBlockedMetadataOrLinkLocalHost(String rawHost) {
    final normalized = _normalizeHost(rawHost);

    if (normalized == 'metadata.google.internal' ||
        normalized == 'metadata.goog' ||
        normalized == 'metadata.azure.internal' ||
        normalized == 'metadata.aws.internal' ||
        normalized == 'instance-data' ||
        normalized.startsWith('metadata.')) {
      return true;
    }

    final ipv4 = _parseIpv4Octets(normalized);
    if (ipv4 != null) {
      return _isIpv4MetadataOrUnspecified(ipv4);
    }

    final ipv6 = _parseIpv6Bytes(normalized);
    if (ipv6 != null) {
      // Unspecified :: (0:0:0:0:0:0:0:0)
      if (ipv6.every((b) => b == 0)) return true;

      // Link-local fe80::/10 (fe80: .. febf:)
      if (ipv6[0] == 0xFE && (ipv6[1] & 0xC0) == 0x80) return true;

      // AWS IMDSv2 IPv6 endpoint fd00:ec2::254
      final isAwsImdsV6 =
          ipv6[0] == 0xFD &&
          ipv6[1] == 0x00 &&
          ipv6[2] == 0x0E &&
          ipv6[3] == 0xC2 &&
          ipv6.sublist(4, 14).every((b) => b == 0) &&
          ipv6[14] == 0x02 &&
          ipv6[15] == 0x54;
      if (isAwsImdsV6) return true;

      // IPv4-mapped IPv6 ::ffff:0:0/96 targeting metadata, link-local,
      // loopback, unspecified, or private IPv4 space.
      final isIpv4Mapped =
          ipv6.sublist(0, 10).every((b) => b == 0) &&
          ipv6[10] == 0xFF &&
          ipv6[11] == 0xFF;
      if (isIpv4Mapped) {
        final mapped = ipv6.sublist(12, 16);
        if (_isIpv4MetadataOrUnspecified(mapped) ||
            _isIpv4PrivateOrLoopback(mapped)) {
          return true;
        }
      }
    }

    return false;
  }

  static bool _isLoopbackOrPrivateHost(String host) {
    final normalized = _normalizeHost(host);
    if (normalized == 'localhost' ||
        normalized == '::1' ||
        normalized == 'host.docker.internal' ||
        normalized == 'ollama' ||
        normalized.endsWith('.local') ||
        normalized.endsWith('.internal') ||
        normalized.endsWith('.localhost')) {
      return true;
    }
    // Single-label Docker/Compose service names (e.g. `llm`, `vllm`, `lmstudio`),
    // matching backend AssistantService.IsLoopbackOrPrivateHost.
    if (!normalized.contains('.') &&
        !normalized.contains(':') &&
        RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(normalized)) {
      return true;
    }
    final ipv6 = _parseIpv6Bytes(normalized);
    if (ipv6 != null) {
      // Loopback ::1
      if (ipv6.sublist(0, 15).every((b) => b == 0) && ipv6[15] == 1) {
        return true;
      }
      // Unique local fc00::/7
      if ((ipv6[0] & 0xFE) == 0xFC) return true;
      return false;
    }
    final ipv4 = _parseIpv4Octets(normalized);
    if (ipv4 == null) return false;
    return _isIpv4PrivateOrLoopback(ipv4);
  }

  /// Fetches the catalog of free/local/BYOK AI provider presets from the server
  /// (`GET /api/v1/assistant/presets`).
  Future<List<AiProviderPreset>> fetchAiProviderPresets() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/assistant/presets',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar os provedores de IA.',
    );
    final map = _decodeJsonMap(response.body);
    final items = (map['items'] as List<dynamic>?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(aiProviderPresetFromJson)
        .toList(growable: false);
  }

  /// Fetches the active AI provider configuration from the server
  /// (`GET /api/v1/assistant/provider`).
  Future<AiProviderConfig> fetchAiProviderConfig() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/assistant/provider',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar a configuração de IA.',
    );
    return aiProviderConfigFromApiJson(_decodeJsonMap(response.body));
  }

  /// Saves AI provider configuration on the self-hosted server
  /// (`PUT /api/v1/assistant/provider`).
  Future<AiProviderConfig> updateAiProviderConfig(
    AiProviderConfig config, {
    String? apiKey,
    bool clearApiKey = false,
    bool? privacyConsentAccepted,
  }) async {
    final supportsEndpoint = config.provider.supportsCustomEndpoint;
    final trimmedBaseUrl = supportsEndpoint ? config.endpointUrl.trim() : '';
    if (trimmedBaseUrl.isNotEmpty) {
      validateAiProviderBaseUrl(
        provider: config.provider,
        rawUrl: trimmedBaseUrl,
      );
    }
    final trimmedApiKey = apiKey?.trim() ?? '';
    final effectiveConsent =
        privacyConsentAccepted ??
        (config.privacyConsentAccepted ? true : null);
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/assistant/provider',
      body: {
        'provider': config.provider.apiValue,
        'model': config.provider == AiProviderKind.none
            ? ''
            : config.model.trim(),
        if (trimmedBaseUrl.isNotEmpty) 'baseUrl': trimmedBaseUrl,
        if (trimmedApiKey.isNotEmpty) 'apiKey': trimmedApiKey,
        if (clearApiKey) 'clearApiKey': true,
        'privacyConsentAccepted': ?effectiveConsent,
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível salvar a configuração do provedor de IA.',
    );
    if (response.body.trim().isEmpty) {
      return config;
    }
    final map = _decodeJsonMap(response.body);
    return aiProviderConfigFromApiJson(map, fallback: config);
  }

  /// Confirms or rejects a low-confidence Paçoca categorization suggestion on
  /// the server (`POST /api/v1/assistant/suggestions/{id}/decide`).
  Future<void> decideAssistantSuggestion({
    required String suggestionId,
    required bool confirm,
  }) async {
    final encodedId = _encodePathSegment(suggestionId);
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/assistant/suggestions/$encodedId/decide',
      body: {'action': confirm ? 'confirm' : 'reject'},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível registrar sua decisão na sugestão.',
    );
  }

  // ---- ORD-0005 / Waves 1–3 REST v1 Contracts (planning-cards-pacoca-v1) ----

  /// Fetches 6–12 month credit card bill & installment projections
  /// (`GET /api/v1/cards/projection`).
  Future<CardProjectionReport> fetchCardProjection({
    int months = 6,
    DateTime? month,
    String? accountId,
  }) async {
    final clamped = months.clamp(1, 12);
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/cards/projection',
      queryParameters: {
        'months': clamped.toString(),
        if (month != null)
          'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
        if (accountId != null && accountId.trim().isNotEmpty)
          'accountId': accountId.trim(),
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível carregar a projeção de faturas e parcelas.',
    );
    return CardProjectionReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Lists linked internal transfer pairs and +/-3d pairing candidates
  /// (`GET /api/v1/transfers`).
  Future<InternalTransfersOverview> fetchInternalTransfers({
    DateTime? from,
    DateTime? to,
  }) async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/transfers',
      queryParameters: {
        if (from != null) 'from': from.toIso8601String().substring(0, 10),
        if (to != null) 'to': to.toIso8601String().substring(0, 10),
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível carregar as transferências entre contas próprias.',
    );
    return InternalTransfersOverview.fromJson(_decodeJsonMap(response.body));
  }

  /// Runs automatic internal transfer pairing on the server
  /// (`POST /api/v1/transfers/detect`).
  Future<Map<String, dynamic>> detectInternalTransfers() async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transfers/detect',
      body: const <String, dynamic>{},
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível detectar transferências internas no servidor.',
    );
    return _decodeJsonMap(response.body);
  }

  /// Explicitly links two opposite-sign transactions as an internal transfer
  /// (`POST /api/v1/transfers/link`).
  Future<LinkedTransferPair> linkInternalTransfer({
    required String outflowTransactionId,
    required String inflowTransactionId,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transfers/link',
      body: {
        'outflowTransactionId': outflowTransactionId.trim(),
        'inflowTransactionId': inflowTransactionId.trim(),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível vincular a transferência entre contas.',
    );
    return LinkedTransferPair.fromJson(_decodeJsonMap(response.body));
  }

  /// Unlinks an internal transfer pair (`DELETE /api/v1/transfers/links/{id}`).
  Future<void> unlinkInternalTransfer(String linkId) async {
    final encoded = _encodePathSegment(linkId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/transfers/links/$encoded',
    );
    if (response.statusCode == 204 || response.statusCode == 200) return;
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível desvincular a transferência interna.',
    );
  }

  /// Marks or unmarks a single transaction leg as `own_transfer`
  /// (`POST /api/v1/transfers/mark-own`).
  Future<void> markOwnTransfer({
    required String transactionId,
    required bool isOwnTransfer,
    String? reason,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/transfers/mark-own',
      body: {
        'transactionId': transactionId.trim(),
        'isOwnTransfer': isOwnTransfer,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    if (response.statusCode == 204 || response.statusCode == 200) return;
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível atualizar a marcação de transferência própria.',
    );
  }

  /// Fetches the evolved Subscriptions Radar with silent price increases and
  /// due calendar (`GET /api/v1/planning/subscriptions`).
  Future<SubscriptionsRadarReport> fetchSubscriptionsRadar({
    DateTime? month,
  }) async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/planning/subscriptions',
      queryParameters: {
        if (month != null)
          'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar o radar de assinaturas.',
    );
    return SubscriptionsRadarReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Persists a user preference (`confirmed`, `ignored`, `canceled`) for a
  /// recurring merchant (`PUT /api/v1/planning/subscriptions/preferences`).
  Future<void> updateSubscriptionPreference(SubscriptionPreference pref) async {
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/planning/subscriptions/preferences',
      body: pref.toJson(),
    );
    if (response.statusCode == 204 || response.statusCode == 200) return;
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível salvar sua preferência para esta assinatura.',
    );
  }

  /// Fetches the Guided Emergency Reserve (`GET /api/v1/planning/emergency-reserve`).
  Future<EmergencyReserveReport> fetchEmergencyReserve() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/planning/emergency-reserve',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar a reserva de emergência.',
    );
    return EmergencyReserveReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Saves Guided Emergency Reserve settings (`3/6/12` months, savings toggle,
  /// linked goal) (`PUT /api/v1/planning/emergency-reserve`).
  Future<EmergencyReserveReport> updateEmergencyReserve({
    required int targetMonths,
    String? goalId,
    bool createGoalIfMissing = false,
    required bool includeSavingsAccounts,
    int? monthlyContributionCents,
  }) async {
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/planning/emergency-reserve',
      body: {
        'targetMonths': targetMonths,
        if (goalId != null && goalId.trim().isNotEmpty) 'goalId': goalId.trim(),
        'createGoalIfMissing': createGoalIfMissing,
        'includeSavingsAccounts': includeSavingsAccounts,
        'monthlyContributionCents': ?monthlyContributionCents,
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível atualizar a configuração da reserva de emergência.',
    );
    return EmergencyReserveReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Fetches the deterministic Paçoca Monthly Closing ("Resumo da Toca")
  /// (`GET /api/v1/assistant/monthly-closing`).
  Future<MonthlyClosingReport> fetchMonthlyClosing({DateTime? month}) async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/assistant/monthly-closing',
      queryParameters: {
        if (month != null)
          'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
      },
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível carregar o fechamento mensal comentado.',
    );
    return MonthlyClosingReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Runs the deterministic "Cabe no bolso?" purchase simulator on the server
  /// (`POST /api/v1/assistant/simulate-purchase`).
  Future<PurchaseSimulationReport> simulatePurchase({
    required String description,
    required int totalAmountCents,
    required int installments,
    String? firstChargeMonth,
    SpendingCategory? category,
    Essentiality? essentiality,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/assistant/simulate-purchase',
      body: {
        'description': description.trim(),
        'totalAmountCents': totalAmountCents,
        'installments': installments.clamp(1, 48),
        if (firstChargeMonth != null && firstChargeMonth.trim().isNotEmpty)
          'firstChargeMonth': firstChargeMonth.trim(),
        if (category != null) 'category': category.name,
        if (essentiality != null) 'essentiality': essentiality.name,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível simular esta compra no servidor.',
    );
    return PurchaseSimulationReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Fetches all credit card bills (open and closed) for a card account
  /// (`GET /api/v1/cards/{accountId}/bills`).
  Future<CardBillsListResponse> fetchCardBills(String accountId) async {
    final encodedAccountId = _encodePathSegment(accountId);
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/cards/$encodedAccountId/bills',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar as faturas deste cartão.',
    );
    return CardBillsListResponse.fromJson(_decodeJsonMap(response.body));
  }

  /// Fetches the full detail and purchases of a single credit card bill
  /// (`GET /api/v1/cards/bills/{billId}`).
  Future<CardBillDetailResponse> fetchCardBillDetail(String billId) async {
    final encodedBillId = _encodePathSegment(billId);
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/cards/bills/$encodedBillId',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar os detalhes desta fatura.',
    );
    return CardBillDetailResponse.fromJson(_decodeJsonMap(response.body));
  }

  /// Lists household tags with transaction counts (`GET /api/v1/tags`).
  Future<List<TagItemDto>> fetchTags() async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/tags',
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar as tags no servidor.',
    );
    final map = _decodeJsonMap(response.body);
    final rawItems = (map['items'] as List<dynamic>?) ?? const [];
    return rawItems
        .whereType<Map<String, dynamic>>()
        .map(TagItemDto.fromJson)
        .toList(growable: false);
  }

  /// Creates a household tag (`POST /api/v1/tags`).
  Future<TagItemDto> createTag({
    required String name,
    String? color,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/tags',
      body: {
        'name': name.trim(),
        if (color != null && color.trim().isNotEmpty)
          'color': color.trim().toUpperCase(),
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível criar a tag no servidor.',
    );
    return TagItemDto.fromJson(_decodeJsonMap(response.body));
  }

  /// Deletes a household tag (`DELETE /api/v1/tags/{id}`).
  Future<void> deleteTag(String tagId) async {
    final encodedTagId = _encodePathSegment(tagId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/tags/$encodedTagId',
    );
    if (response.statusCode == 204 || response.statusCode == 200) {
      return;
    }
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível excluir a tag no servidor.',
    );
  }

  /// Lists rule suggestions derived from `>= 2` repeated manual corrections
  /// (`GET /api/v1/rules/suggestions`).
  Future<List<RuleSuggestionItem>> fetchRuleSuggestions({
    int minOccurrences = 2,
  }) async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/rules/suggestions',
      queryParameters: {'minOccurrences': minOccurrences.toString()},
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível carregar as sugestões de regras automáticas.',
    );
    final map = _decodeJsonMap(response.body);
    final items = (map['items'] as List<dynamic>?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(RuleSuggestionItem.fromJson)
        .toList(growable: false);
  }

  /// Applies a repeated-correction rule suggestion in 1 tap
  /// (`POST /api/v1/rules/suggestions/apply`).
  Future<UserRule> applyRuleSuggestion({
    String? matchCnpj,
    String? merchantNormalized,
    SpendingCategory? category,
    Essentiality? essentiality,
    String? brand,
    String? name,
    int priority = 100,
  }) async {
    final response = await _sendAuthorized(
      method: 'POST',
      path: '/api/v1/rules/suggestions/apply',
      body: {
        if (matchCnpj != null && matchCnpj.trim().isNotEmpty)
          'matchCnpj': matchCnpj.trim(),
        if (merchantNormalized != null && merchantNormalized.trim().isNotEmpty)
          'merchantNormalized': merchantNormalized.trim(),
        if (category != null) 'category': category.name,
        if (essentiality != null) 'essentiality': essentiality.name,
        if (brand != null && brand.trim().isNotEmpty) 'brand': brand.trim(),
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        'priority': priority,
      },
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível criar a regra automática no servidor.',
    );
    final map = _decodeJsonMap(response.body);
    final ruleMap = map['rule'] is Map<String, dynamic>
        ? map['rule'] as Map<String, dynamic>
        : map;
    return userRuleFromJson(ruleMap);
  }

  /// Fetches the annual IRPF dossier (`GET /api/v1/irpf/dossier`).
  Future<IrpfDossierReport> fetchIrpfDossier({int? year}) async {
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/irpf/dossier',
      queryParameters: {if (year != null) 'year': year.toString()},
    );
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível carregar o dossiê anual de IRPF.',
    );
    return IrpfDossierReport.fromJson(_decodeJsonMap(response.body));
  }

  /// Upserts a manual IRPF deduction mark on a transaction
  /// (`PUT /api/v1/irpf/deductions/{transactionId}`).
  Future<void> upsertIrpfDeduction({
    required String transactionId,
    required bool isDeductible,
    required String deductionCategory,
    String beneficiaryKind = 'titular',
    bool hasReceipt = false,
    String? notes,
  }) async {
    final encoded = _encodePathSegment(transactionId);
    final response = await _sendAuthorized(
      method: 'PUT',
      path: '/api/v1/irpf/deductions/$encoded',
      body: {
        'isDeductible': isDeductible,
        'deductionCategory': deductionCategory,
        'beneficiaryKind': beneficiaryKind,
        'hasReceipt': hasReceipt,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
    if (response.statusCode == 204 || response.statusCode == 200) return;
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível salvar a marcação de dedução para o IRPF.',
    );
  }

  /// Removes a manual IRPF deduction override (`DELETE /api/v1/irpf/deductions/{transactionId}`).
  Future<void> deleteIrpfDeduction(String transactionId) async {
    final encoded = _encodePathSegment(transactionId);
    final response = await _sendAuthorized(
      method: 'DELETE',
      path: '/api/v1/irpf/deductions/$encoded',
    );
    if (response.statusCode == 204 || response.statusCode == 200) return;
    _throwIfError(
      response,
      defaultMessage: 'Não foi possível remover a marcação manual do IRPF.',
    );
  }

  /// Downloads the annual IRPF dossier in `json`, `csv`, or `html` format
  /// (`GET /api/v1/export/irpf.{json|csv|html}`).
  Future<String> exportIrpfDossier({
    required String format,
    int? year,
  }) async {
    final normalized = switch (format.trim().toLowerCase()) {
      'csv' => 'csv',
      'html' => 'html',
      _ => 'json',
    };
    final response = await _sendAuthorized(
      method: 'GET',
      path: '/api/v1/export/irpf.$normalized',
      queryParameters: {if (year != null) 'year': year.toString()},
    );
    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível exportar o dossiê IRPF em ${normalized.toUpperCase()}.',
    );
    return response.body;
  }

  /// Converts a server `POST /api/v1/receipts/nfce/parse` payload into a typed
  /// [ReceiptParseResult] preserving `state`, `issuerCnpj`, `qrPortalHost`, and
  /// proportional `suggestedCategorySplits`.
  static ReceiptParseResult parseServerNfceResponse(
    Map<String, dynamic> json, {
    String sourceType = 'nfce_xml',
  }) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    final items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(
          (i) => ReceiptItem(
            description: (i['description'] ?? 'Item').toString(),
            amountCents:
                ((i['totalCents'] ?? i['amountCents']) as num?)?.toInt() ?? 0,
            quantity: (i['quantity'] as num?)?.toDouble() ?? 1.0,
            suggestedCategory: parseSpendingCategory(
              (i['suggestedCategory'] ?? i['category']) as String?,
            ),
            suggestedEssentiality: parseEssentiality(
              (i['suggestedEssentiality'] ?? i['essentiality']) as String?,
            ),
          ),
        )
        .toList(growable: false);

    final rawSplits =
        (json['suggestedCategorySplits'] as List<dynamic>?) ?? const [];
    final splits = <SuggestedCategorySplit>[];
    for (final s in rawSplits.whereType<Map<String, dynamic>>()) {
      final cat =
          parseSpendingCategory(s['category'] as String?) ??
          SpendingCategory.shopping;
      final ess =
          parseEssentiality(s['essentiality'] as String?) ??
          Essentiality.important;
      final cents = (s['totalCents'] as num?)?.toInt() ?? 0;
      if (cents <= 0) continue;
      splits.add(
        SuggestedCategorySplit(
          category: cat,
          essentiality: ess,
          totalCents: cents,
          itemCount: (s['itemCount'] as num?)?.toInt() ?? 1,
        ),
      );
    }

    final totalCents = (json['totalCents'] as num?)?.toInt() ?? 0;
    final rawDate = (json['issuedOn'] ?? json['issuedAt'])?.toString();
    final issuedAt = rawDate == null ? null : DateTime.tryParse(rawDate);

    return ReceiptParseResult(
      sourceType: sourceType,
      issuerName: (json['issuerName'] ?? 'Estabelecimento (NFC-e)').toString(),
      totalCents: totalCents,
      items: List.unmodifiable(items),
      accessKey: json['accessKey'] as String?,
      issuedAt: issuedAt,
      state: json['state'] as String?,
      issuerCnpj: json['issuerCnpj'] as String?,
      qrPortalHost: json['qrPortalHost'] as String?,
      notice: json['notice'] as String?,
      suggestedCategorySplits: splits.isNotEmpty
          ? List.unmodifiable(splits)
          : buildProportionalNfceCategorySplits(items, totalCents),
    );
  }

  Future<HttpTransportResponse> _sendAuthorized({
    required String method,
    required String path,
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
  }) async {
    final current = _tokens;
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
      body: body,
      bearerToken: current.accessToken,
    );
    if (firstResponse.statusCode != 401) {
      return firstResponse;
    }

    // If another concurrent 401 request already rotated the tokens while this
    // request was in flight, retry with the newly rotated access token instead
    // of replaying the stale refresh token.
    final latest = _tokens;
    if (latest != null &&
        latest.accessToken.isNotEmpty &&
        latest.accessToken != current.accessToken) {
      return _sendRaw(
        method: method,
        uri: uri,
        body: body,
        bearerToken: latest.accessToken,
      );
    }

    if (current.refreshToken.isEmpty) {
      setTokens(null);
      throw const ApiException(
        code: 'session_expired',
        message: 'Sua sessão expirou. Entre novamente para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }

    // Automatic single refresh & retry on 401 (ADR-019).
    final refreshed = await refresh(current.refreshToken);
    return _sendRaw(
      method: method,
      uri: uri,
      body: body,
      bearerToken: refreshed.accessToken,
    );
  }

  Future<HttpTransportResponse> _sendRaw({
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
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
    bool fullResyncRequired = false;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        // Supports both RFC 9457 ProblemDetails ({title, detail, type, code,
        // fullResyncRequired}) and legacy {error, message} payloads.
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
        } else if (serverCode is String && serverCode.contains(' ')) {
          message = serverCode;
        }

        if (decoded['fullResyncRequired'] == true) {
          fullResyncRequired = true;
        }
      }
    } catch (_) {
      // Keep human-friendly default message if response is not JSON.
    }

    throw ApiException(
      code: code,
      message: message,
      statusCode: response.statusCode,
      isUnauthorized: response.statusCode == 401,
      fullResyncRequired: fullResyncRequired,
    );
  }

  Map<String, dynamic> _decodeJsonMap(
    String body, {
    String fallbackMessage = 'O servidor enviou uma resposta inesperada.',
  }) {
    final decoded = _decodeJsonDynamic(body, fallbackMessage: fallbackMessage);
    if (decoded is Map<String, dynamic>) return decoded;
    throw ApiException(code: 'invalid_json', message: fallbackMessage);
  }

  dynamic _decodeJsonDynamic(
    String body, {
    String fallbackMessage = 'O servidor enviou uma resposta inesperada.',
  }) {
    if (body.trim().isEmpty) {
      return const <String, dynamic>{};
    }
    try {
      return jsonDecode(body);
    } catch (_) {
      throw ApiException(code: 'invalid_json', message: fallbackMessage);
    }
  }
}

DateTime _parseApiDateOrFallback(Object? raw, DateTime fallback) {
  if (raw is String && raw.trim().isNotEmpty) {
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed != null) {
      return DateTime(parsed.year, parsed.month, parsed.day);
    }
  }
  return fallback;
}

/// Summary of a credit card bill returned by `GET /api/v1/cards/{accountId}/bills`.
class CardBillSummaryDto {
  const CardBillSummaryDto({
    required this.id,
    required this.periodMonth,
    required this.closingOn,
    required this.dueOn,
    required this.totalCents,
    required this.isOpen,
  });

  final String id;
  final DateTime periodMonth;
  final DateTime closingOn;
  final DateTime dueOn;
  final int totalCents;
  final bool isOpen;

  factory CardBillSummaryDto.fromJson(Map<String, dynamic> json) {
    final fallback = DateTime(2026, 1, 1);
    final period = _parseApiDateOrFallback(json['periodMonth'], fallback);
    final closing = _parseApiDateOrFallback(json['closingOn'], period);
    final due = _parseApiDateOrFallback(json['dueOn'], closing);
    return CardBillSummaryDto(
      id: (json['id'] ?? '').toString(),
      periodMonth: period,
      closingOn: closing,
      dueOn: due,
      totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
      isOpen: (json['isOpen'] as bool?) ?? false,
    );
  }

  CardBill toCardBill(String accountId) => CardBill(
    accountId: accountId,
    year: periodMonth.year,
    month: periodMonth.month,
    closingDate: closingOn,
    dueDate: dueOn,
    totalCents: totalCents,
    isOpen: isOpen,
    purchases: const [],
  );
}

/// Response from `GET /api/v1/cards/{accountId}/bills`.
class CardBillsListResponse {
  const CardBillsListResponse({
    required this.accountId,
    required this.accountName,
    this.lastFourDigits,
    required this.institutionName,
    required this.items,
  });

  final String accountId;
  final String accountName;
  final String? lastFourDigits;
  final String institutionName;
  final List<CardBillSummaryDto> items;

  factory CardBillsListResponse.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return CardBillsListResponse(
      accountId: (json['accountId'] ?? '').toString(),
      accountName: (json['accountName'] as String?) ?? 'Cartão de crédito',
      lastFourDigits: json['lastFourDigits'] as String?,
      institutionName: (json['institutionName'] as String?) ?? '',
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(CardBillSummaryDto.fromJson)
          .toList(growable: false),
    );
  }
}

/// Purchase line item returned inside `GET /api/v1/cards/bills/{billId}`.
class CardBillPurchaseDto {
  const CardBillPurchaseDto({
    required this.id,
    required this.occurredOn,
    this.purchaseOn,
    required this.description,
    required this.originalDescription,
    required this.amountCents,
    required this.kind,
    this.category,
    this.essentiality,
    this.brand,
    this.installmentNumber,
    this.installmentTotal,
    required this.status,
    required this.hasManualAdjustments,
  });

  final String id;
  final DateTime occurredOn;
  final DateTime? purchaseOn;
  final String description;
  final String originalDescription;
  final int amountCents;
  final TxKind kind;
  final SpendingCategory? category;
  final Essentiality? essentiality;
  final String? brand;
  final int? installmentNumber;
  final int? installmentTotal;
  final String status;
  final bool hasManualAdjustments;

  factory CardBillPurchaseDto.fromJson(Map<String, dynamic> json) {
    final occurred = _parseApiDateOrFallback(
      json['occurredOn'],
      DateTime(2026, 1, 1),
    );
    final purchaseRaw = json['purchaseOn'];
    final purchase = purchaseRaw is String && purchaseRaw.trim().isNotEmpty
        ? DateTime.tryParse(purchaseRaw.trim())
        : null;
    final desc = (json['description'] as String?) ?? 'Compra no cartão';
    return CardBillPurchaseDto(
      id: (json['id'] ?? '').toString(),
      occurredOn: occurred,
      purchaseOn: purchase == null
          ? null
          : DateTime(purchase.year, purchase.month, purchase.day),
      description: desc,
      originalDescription: (json['originalDescription'] as String?) ?? desc,
      amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
      kind: parseTxKind((json['kind'] as String?) ?? 'expense'),
      category: parseSpendingCategory(json['category'] as String?),
      essentiality: parseEssentiality(json['essentiality'] as String?),
      brand: json['brand'] as String?,
      installmentNumber: (json['installmentNumber'] as num?)?.toInt(),
      installmentTotal: (json['installmentTotal'] as num?)?.toInt(),
      status: (json['status'] as String?) ?? 'posted',
      hasManualAdjustments: (json['hasManualAdjustments'] as bool?) ?? false,
    );
  }
}

/// Response from `GET /api/v1/cards/bills/{billId}`.
class CardBillDetailResponse {
  const CardBillDetailResponse({
    required this.id,
    required this.accountId,
    required this.accountName,
    this.lastFourDigits,
    required this.institutionName,
    required this.periodMonth,
    required this.closingOn,
    required this.dueOn,
    required this.totalCents,
    required this.isOpen,
    required this.purchases,
  });

  final String id;
  final String accountId;
  final String accountName;
  final String? lastFourDigits;
  final String institutionName;
  final DateTime periodMonth;
  final DateTime closingOn;
  final DateTime dueOn;
  final int totalCents;
  final bool isOpen;
  final List<CardBillPurchaseDto> purchases;

  factory CardBillDetailResponse.fromJson(Map<String, dynamic> json) {
    final fallback = DateTime(2026, 1, 1);
    final period = _parseApiDateOrFallback(json['periodMonth'], fallback);
    final closing = _parseApiDateOrFallback(json['closingOn'], period);
    final due = _parseApiDateOrFallback(json['dueOn'], closing);
    final rawPurchases = (json['purchases'] as List<dynamic>?) ?? const [];
    return CardBillDetailResponse(
      id: (json['id'] ?? '').toString(),
      accountId: (json['accountId'] ?? '').toString(),
      accountName: (json['accountName'] as String?) ?? 'Cartão de crédito',
      lastFourDigits: json['lastFourDigits'] as String?,
      institutionName: (json['institutionName'] as String?) ?? '',
      periodMonth: period,
      closingOn: closing,
      dueOn: due,
      totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
      isOpen: (json['isOpen'] as bool?) ?? false,
      purchases: rawPurchases
          .whereType<Map<String, dynamic>>()
          .map(CardBillPurchaseDto.fromJson)
          .toList(growable: false),
    );
  }
}

/// Tag record returned by `GET /api/v1/tags` and `POST /api/v1/tags`.
class TagItemDto {
  const TagItemDto({
    required this.id,
    required this.name,
    required this.color,
    required this.transactionCount,
    this.createdAt,
  });

  final String id;
  final String name;
  final String color;
  final int transactionCount;
  final DateTime? createdAt;

  static final RegExp _hexColorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');

  static String normalizeColor(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (_hexColorPattern.hasMatch(trimmed)) {
      return trimmed.toUpperCase();
    }
    return '#A0521A';
  }

  factory TagItemDto.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['createdAt'];
    return TagItemDto(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] as String?)?.trim() ?? '',
      color: normalizeColor(json['color'] as String?),
      transactionCount: (json['transactionCount'] as num?)?.toInt() ?? 0,
      createdAt: createdRaw is String ? DateTime.tryParse(createdRaw) : null,
    );
  }
}

/// Rule template returned by `/api/v1/profiles/catalog` and `/profiles/preview`.
class ProfileRuleTemplateDto {
  const ProfileRuleTemplateDto({
    required this.templateId,
    required this.sourceType,
    required this.sourceId,
    required this.name,
    required this.explanation,
    required this.matchPattern,
    this.category,
    this.essentiality,
    this.brand,
    required this.priority,
  });

  final String templateId;
  final String sourceType;
  final String sourceId;
  final String name;
  final String explanation;
  final String matchPattern;
  final SpendingCategory? category;
  final Essentiality? essentiality;
  final String? brand;
  final int priority;

  factory ProfileRuleTemplateDto.fromJson(Map<String, dynamic> json) =>
      ProfileRuleTemplateDto(
        templateId: (json['templateId'] ?? '').toString(),
        sourceType: (json['sourceType'] as String?) ?? '',
        sourceId: (json['sourceId'] as String?) ?? '',
        name: (json['name'] as String?) ?? 'Regra de perfil',
        explanation: (json['explanation'] as String?) ?? '',
        matchPattern: (json['matchPattern'] as String?) ?? '',
        category: parseSpendingCategory(json['category'] as String?),
        essentiality: parseEssentiality(json['essentiality'] as String?),
        brand: json['brand'] as String?,
        priority: (json['priority'] as num?)?.toInt() ?? 200,
      );
}

/// Single profile entry returned inside `GET /api/v1/profiles/catalog`.
class ProfileCatalogEntryDto {
  const ProfileCatalogEntryDto({
    required this.id,
    required this.kind,
    required this.label,
    required this.description,
    required this.rules,
  });

  final String id;
  final String kind;
  final String label;
  final String description;
  final List<ProfileRuleTemplateDto> rules;

  factory ProfileCatalogEntryDto.fromJson(Map<String, dynamic> json) {
    final rawRules = (json['rules'] as List<dynamic>?) ?? const [];
    return ProfileCatalogEntryDto(
      id: (json['id'] ?? '').toString(),
      kind: (json['kind'] as String?) ?? '',
      label: (json['label'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      rules: rawRules
          .whereType<Map<String, dynamic>>()
          .map(ProfileRuleTemplateDto.fromJson)
          .toList(growable: false),
    );
  }
}

/// Current household profile selection returned by `GET /api/v1/profiles/catalog`.
class ProfileSelectionDto {
  const ProfileSelectionDto({
    this.occupations = const [],
    this.homeTraits = const [],
    this.transportModes = const [],
  });

  final List<String> occupations;
  final List<String> homeTraits;
  final List<String> transportModes;

  factory ProfileSelectionDto.fromJson(Map<String, dynamic> json) {
    List<String> readList(String key) =>
        ((json[key] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList(growable: false);
    return ProfileSelectionDto(
      occupations: readList('occupations'),
      homeTraits: readList('homeTraits'),
      transportModes: readList('transportModes'),
    );
  }
}

/// Response from `GET /api/v1/profiles/catalog`.
class ProfileCatalogResponse {
  const ProfileCatalogResponse({
    required this.occupations,
    required this.homeTraits,
    required this.transportModes,
    required this.currentSelection,
  });

  final List<ProfileCatalogEntryDto> occupations;
  final List<ProfileCatalogEntryDto> homeTraits;
  final List<ProfileCatalogEntryDto> transportModes;
  final ProfileSelectionDto currentSelection;

  factory ProfileCatalogResponse.fromJson(Map<String, dynamic> json) {
    List<ProfileCatalogEntryDto> readEntries(String key) =>
        ((json[key] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProfileCatalogEntryDto.fromJson)
            .toList(growable: false);
    return ProfileCatalogResponse(
      occupations: readEntries('occupations'),
      homeTraits: readEntries('homeTraits'),
      transportModes: readEntries('transportModes'),
      currentSelection: ProfileSelectionDto.fromJson(
        (json['currentSelection'] as Map<String, dynamic>?) ?? const {},
      ),
    );
  }
}
