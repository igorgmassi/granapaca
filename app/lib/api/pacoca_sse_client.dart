import 'dart:async';
import 'dart:convert';

import '../finance/model.dart';
import 'api_models.dart';
import 'granapaca_api_client.dart';
import 'http_transport.dart';

enum PacocaSseEventKind { meta, token, done }

enum PacocaSseFallbackReason {
  none,
  httpError,
  invalidContentType,
  emptyStream,
  streamError,
  unsupportedTransport,
}

class _PacocaSseRefreshFailedException implements Exception {
  const _PacocaSseRefreshFailedException(this.cause);

  final ApiException cause;
}

class PacocaSseRequestCancelledException implements Exception {
  const PacocaSseRequestCancelledException();

  @override
  String toString() => 'PacocaSseRequestCancelledException';
}

class PacocaSseCancelToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _isCancelled;

  void onCancel(void Function() listener) {
    if (_isCancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

class PacocaSseChunkStream {
  const PacocaSseChunkStream({
    required this.statusCode,
    required this.headers,
    required this.byteStream,
  });

  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> byteStream;
}

typedef PacocaSseStreamSender = Future<PacocaSseChunkStream> Function(
  HttpTransportRequest request,
  PacocaSseCancelToken cancelToken,
);

class PacocaSseEvent {
  const PacocaSseEvent({
    required this.kind,
    this.delta,
    this.messageId,
    this.periodUsed,
    this.providerUsed,
    this.pseudonymized,
    this.citedFigures = const [],
    this.content,
    this.createdAt,
  });

  final PacocaSseEventKind kind;
  final String? delta;
  final String? messageId;
  final String? periodUsed;
  final String? providerUsed;
  final bool? pseudonymized;
  final List<String> citedFigures;
  final String? content;
  final DateTime? createdAt;

  AssistantMessage toAssistantMessage({
    required String fallbackId,
    required String accumulatedContent,
    String? fallbackPeriodLabel,
    List<String> fallbackCitedFigures = const [],
  }) {
    final resolvedText = (content != null && content!.isNotEmpty)
        ? content!
        : accumulatedContent;
    final resolvedFigures = citedFigures.isNotEmpty
        ? citedFigures
        : fallbackCitedFigures;
    return AssistantMessage(
      id: (messageId != null && messageId!.trim().isNotEmpty)
          ? messageId!.trim()
          : fallbackId,
      isUser: false,
      text: resolvedText,
      timestamp: createdAt ?? DateTime.now(),
      periodLabel: periodUsed ?? fallbackPeriodLabel,
      citedFigures: List.unmodifiable(resolvedFigures),
    );
  }
}

class PacocaSseStreamUpdate {
  const PacocaSseStreamUpdate({
    required this.isStreaming,
    required this.accumulatedText,
    this.isFallback = false,
    this.fallbackReason = PacocaSseFallbackReason.none,
    this.periodLabel,
    this.citedFigures = const [],
    this.providerUsed,
    this.pseudonymized,
    this.finalMessage,
  });

  final bool isStreaming;
  final bool isFallback;
  final PacocaSseFallbackReason fallbackReason;
  final String accumulatedText;
  final String? periodLabel;
  final List<String> citedFigures;
  final String? providerUsed;
  final bool? pseudonymized;
  final AssistantMessage? finalMessage;
}

class GenerateSuggestionsResult {
  const GenerateSuggestionsResult({
    required this.generatedCount,
    required this.pendingCount,
    required this.items,
  });

  final int generatedCount;
  final int pendingCount;
  final List<AssistantSuggestion> items;

  factory GenerateSuggestionsResult.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    final items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(assistantSuggestionFromApiJson)
        .toList(growable: false);
    final pendingCount = (json['pendingCount'] as num?)?.toInt() ?? items.length;
    final generatedCount = (json['generatedCount'] as num?)?.toInt() ?? 0;
    return GenerateSuggestionsResult(
      generatedCount: generatedCount < 0 ? 0 : generatedCount,
      pendingCount: pendingCount < 0 ? 0 : pendingCount,
      items: List.unmodifiable(items),
    );
  }
}

class PacocaSseClient {
  PacocaSseClient({
    required this.apiClient,
    HttpTransport? transport,
    this._streamSender,
    this.streamTimeout = const Duration(seconds: 30),
  }) : _transport = transport ?? createDefaultHttpTransport();

  final GranaPaCaApiClient apiClient;
  final HttpTransport _transport;
  final PacocaSseStreamSender? _streamSender;
  final Duration streamTimeout;

  static int _fallbackSeq = 1;

  Stream<PacocaSseStreamUpdate> streamAssistantChat({
    required String question,
    required DateTime month,
    PacocaSseCancelToken? cancelToken,
  }) async* {
    final token = cancelToken ?? PacocaSseCancelToken();
    final trimmedQuestion = question.trim();
    final monthParam =
        '${month.year}-${month.month.toString().padLeft(2, '0')}';

    if (token.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }

    final uri = _buildUri('/api/v1/assistant/chat/stream');
    final requestBody = jsonEncode({
      'message': trimmedQuestion,
      'month': monthParam,
    });

    PacocaSseChunkStream? streamResponse;
    PacocaSseFallbackReason fallbackReason = PacocaSseFallbackReason.none;

    try {
      streamResponse = await _openAuthorizedSseStream(
        uri: uri,
        body: requestBody,
        cancelToken: token,
      );
    } on PacocaSseRequestCancelledException {
      rethrow;
    } on _PacocaSseRefreshFailedException catch (error) {
      throw error.cause;
    } on ApiException catch (error) {
      if (error.isUnauthorized || error.statusCode == 400) {
        rethrow;
      }
      fallbackReason = error.code == 'web_demo_only'
          ? PacocaSseFallbackReason.unsupportedTransport
          : PacocaSseFallbackReason.httpError;
    } on UnsupportedError {
      fallbackReason = PacocaSseFallbackReason.unsupportedTransport;
    } on HttpTransportException catch (error) {
      fallbackReason = error.kind == HttpTransportErrorKind.unsupportedWeb
          ? PacocaSseFallbackReason.unsupportedTransport
          : PacocaSseFallbackReason.streamError;
    }

    if (token.isCancelled) {
      if (streamResponse != null) {
        await _drainQuietly(streamResponse.byteStream);
      }
      throw const PacocaSseRequestCancelledException();
    }

    if (streamResponse != null) {
      if (streamResponse.statusCode == 401) {
        throw const ApiException(
          code: 'session_expired',
          message: 'Sua sessão expirou. Entre novamente para continuar.',
          statusCode: 401,
          isUnauthorized: true,
        );
      }

      if (streamResponse.statusCode == 400) {
        final errorBody = await _readStreamAsUtf8(
          streamResponse.byteStream,
          token,
        ).timeout(streamTimeout);
        _throwIfError(
          HttpTransportResponse(
            statusCode: streamResponse.statusCode,
            headers: streamResponse.headers,
            body: errorBody,
          ),
          defaultMessage: 'Não foi possível enviar sua pergunta agora.',
        );
      }

      if (streamResponse.statusCode < 200 || streamResponse.statusCode >= 300) {
        await _drainQuietly(streamResponse.byteStream);
        fallbackReason = PacocaSseFallbackReason.httpError;
      } else if (!_isEventStreamContentType(streamResponse.headers)) {
        await _drainQuietly(streamResponse.byteStream);
        fallbackReason = PacocaSseFallbackReason.invalidContentType;
      } else {
        final buffer = StringBuffer();
        String? messageId;
        String? periodLabel;
        String? providerUsed;
        bool? pseudonymized;
        List<String> citedFigures = const [];
        var receivedAnyToken = false;
        var streamFailed = false;

        try {
          await for (final event in parseSseByteStream(
            streamResponse.byteStream,
            cancelToken: token,
          ).timeout(streamTimeout)) {
            if (token.isCancelled) {
              throw const PacocaSseRequestCancelledException();
            }

            switch (event.kind) {
              case PacocaSseEventKind.meta:
                messageId = event.messageId ?? messageId;
                periodLabel = event.periodUsed ?? periodLabel;
                providerUsed = event.providerUsed ?? providerUsed;
                pseudonymized = event.pseudonymized ?? pseudonymized;
                if (event.citedFigures.isNotEmpty) {
                  citedFigures = event.citedFigures;
                }
                yield PacocaSseStreamUpdate(
                  isStreaming: true,
                  accumulatedText: buffer.toString(),
                  periodLabel: periodLabel,
                  citedFigures: citedFigures,
                  providerUsed: providerUsed,
                  pseudonymized: pseudonymized,
                );
              case PacocaSseEventKind.token:
                final delta = event.delta ?? '';
                if (delta.isNotEmpty) {
                  receivedAnyToken = true;
                  buffer.write(delta);
                  yield PacocaSseStreamUpdate(
                    isStreaming: true,
                    accumulatedText: buffer.toString(),
                    periodLabel: periodLabel,
                    citedFigures: citedFigures,
                    providerUsed: providerUsed,
                    pseudonymized: pseudonymized,
                  );
                }
              case PacocaSseEventKind.done:
                messageId = event.messageId ?? messageId;
                periodLabel = event.periodUsed ?? periodLabel;
                providerUsed = event.providerUsed ?? providerUsed;
                pseudonymized = event.pseudonymized ?? pseudonymized;
                if (event.citedFigures.isNotEmpty) {
                  citedFigures = event.citedFigures;
                }
                final finalMessage = event.toAssistantMessage(
                  fallbackId: messageId ?? 'pacoca-sse-${_fallbackSeq++}',
                  accumulatedContent: buffer.toString(),
                  fallbackPeriodLabel: periodLabel,
                  fallbackCitedFigures: citedFigures,
                );
                yield PacocaSseStreamUpdate(
                  isStreaming: false,
                  accumulatedText: finalMessage.text,
                  periodLabel: finalMessage.periodLabel,
                  citedFigures: finalMessage.citedFigures,
                  providerUsed: providerUsed,
                  pseudonymized: pseudonymized,
                  finalMessage: finalMessage,
                );
                return;
            }
          }
        } on PacocaSseRequestCancelledException {
          rethrow;
        } on Object {
          streamFailed = true;
          fallbackReason = PacocaSseFallbackReason.streamError;
        }

        if (token.isCancelled) {
          throw const PacocaSseRequestCancelledException();
        }

        if (!streamFailed) {
          fallbackReason = receivedAnyToken
              ? PacocaSseFallbackReason.streamError
              : PacocaSseFallbackReason.emptyStream;
        }
      }
    }

    if (token.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }

    final fallbackMessage = await apiClient.askAssistant(
      question: trimmedQuestion,
      month: month,
    );

    if (token.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }

    yield PacocaSseStreamUpdate(
      isStreaming: false,
      isFallback: true,
      fallbackReason: fallbackReason == PacocaSseFallbackReason.none
          ? PacocaSseFallbackReason.streamError
          : fallbackReason,
      accumulatedText: fallbackMessage.text,
      periodLabel: fallbackMessage.periodLabel,
      citedFigures: fallbackMessage.citedFigures,
      finalMessage: fallbackMessage,
    );
  }

  Future<GenerateSuggestionsResult> generateSuggestions({
    PacocaSseCancelToken? cancelToken,
  }) async {
    final token = cancelToken ?? PacocaSseCancelToken();
    if (token.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }

    final uri = _buildUri('/api/v1/assistant/suggestions/generate');
    final response = await _sendAuthorizedJson(
      method: 'POST',
      uri: uri,
      body: '{}',
      cancelToken: token,
    );

    if (token.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }

    _throwIfError(
      response,
      defaultMessage:
          'Não foi possível recalcular as sugestões da Paçoca agora.',
    );

    if (response.body.trim().isEmpty) {
      return const GenerateSuggestionsResult(
        generatedCount: 0,
        pendingCount: 0,
        items: [],
      );
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return GenerateSuggestionsResult.fromJson(decoded);
      }
    } on FormatException {
      throw const ApiException(
        code: 'invalid_json',
        message: 'O servidor enviou uma resposta inesperada para as sugestões.',
      );
    }

    throw const ApiException(
      code: 'invalid_json',
      message: 'O servidor enviou uma resposta inesperada para as sugestões.',
    );
  }

  static Stream<PacocaSseEvent> parseSseByteStream(
    Stream<List<int>> byteStream, {
    PacocaSseCancelToken? cancelToken,
  }) async* {
    String? currentEvent;
    final dataLines = <String>[];
    var pendingCarriageReturn = false;
    final lineBuffer = StringBuffer();

    PacocaSseEvent? flushFrame() {
      if (dataLines.isEmpty) {
        currentEvent = null;
        return null;
      }
      final eventName = (currentEvent ?? 'message').trim().toLowerCase();
      final payload = dataLines.join('\n');
      currentEvent = null;
      dataLines.clear();
      return _decodeSseFrame(eventName, payload);
    }

    PacocaSseEvent? processLine(String line) {
      if (line.isEmpty) {
        return flushFrame();
      }
      if (line.startsWith(':')) {
        return null;
      }
      final colonIdx = line.indexOf(':');
      final field = colonIdx == -1 ? line : line.substring(0, colonIdx);
      var value = colonIdx == -1 ? '' : line.substring(colonIdx + 1);
      if (value.startsWith(' ')) {
        value = value.substring(1);
      }
      switch (field) {
        case 'event':
          currentEvent = value;
        case 'data':
          dataLines.add(value);
      }
      return null;
    }

    if (cancelToken?.isCancelled ?? false) {
      throw const PacocaSseRequestCancelledException();
    }

    final controller = StreamController<PacocaSseEvent>();
    StreamSubscription<String>? subscription;

    void cancelSubscription() {
      unawaited(subscription?.cancel());
      if (!controller.isClosed) {
        controller.addError(const PacocaSseRequestCancelledException());
        unawaited(controller.close());
      }
    }

    cancelToken?.onCancel(cancelSubscription);

    subscription = utf8.decoder
        .bind(byteStream)
        .listen(
          (textChunk) {
            if (cancelToken?.isCancelled ?? false) {
              cancelSubscription();
              return;
            }
            for (var i = 0; i < textChunk.length; i++) {
              final unit = textChunk.codeUnitAt(i);
              if (pendingCarriageReturn) {
                pendingCarriageReturn = false;
                if (unit == 0x0A) {
                  continue;
                }
              }
              if (unit == 0x0D || unit == 0x0A) {
                if (unit == 0x0D) {
                  pendingCarriageReturn = true;
                }
                final line = lineBuffer.toString();
                lineBuffer.clear();
                try {
                  final parsed = processLine(line);
                  if (parsed != null && !controller.isClosed) {
                    controller.add(parsed);
                  }
                } on FormatException catch (error, stackTrace) {
                  if (!controller.isClosed) {
                    controller.addError(error, stackTrace);
                    unawaited(subscription?.cancel());
                    unawaited(controller.close());
                  }
                  return;
                }
              } else {
                lineBuffer.writeCharCode(unit);
              }
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!controller.isClosed) {
              controller.addError(error, stackTrace);
              unawaited(controller.close());
            }
          },
          onDone: () {
            if (cancelToken?.isCancelled ?? false) {
              if (!controller.isClosed) {
                controller.addError(const PacocaSseRequestCancelledException());
                unawaited(controller.close());
              }
              return;
            }
            try {
              if (lineBuffer.isNotEmpty) {
                final trailingLine = lineBuffer.toString();
                lineBuffer.clear();
                final fromLine = processLine(trailingLine);
                if (fromLine != null && !controller.isClosed) {
                  controller.add(fromLine);
                }
              }
              final trailingFrame = flushFrame();
              if (trailingFrame != null && !controller.isClosed) {
                controller.add(trailingFrame);
              }
            } on FormatException catch (error, stackTrace) {
              if (!controller.isClosed) {
                controller.addError(error, stackTrace);
              }
            } finally {
              if (!controller.isClosed) {
                unawaited(controller.close());
              }
            }
          },
          cancelOnError: true,
        );

    try {
      yield* controller.stream;
    } finally {
      cancelToken?.removeListener(cancelSubscription);
      await subscription.cancel();
      if (!controller.isClosed) {
        await controller.close();
      }
    }
  }

  static PacocaSseEvent? _decodeSseFrame(String eventName, String payload) {
    if (eventName != 'meta' && eventName != 'token' && eventName != 'done') {
      return null;
    }
    final decoded = jsonDecode(payload);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('SSE payload must be a JSON object.');
    }
    switch (eventName) {
      case 'meta':
        return PacocaSseEvent(
          kind: PacocaSseEventKind.meta,
          messageId: decoded['messageId']?.toString(),
          periodUsed: decoded['periodUsed']?.toString(),
          providerUsed: decoded['providerUsed']?.toString(),
          pseudonymized: decoded['pseudonymized'] as bool?,
          citedFigures: _extractCitedFigures(decoded['numbersCited']),
        );
      case 'token':
        return PacocaSseEvent(
          kind: PacocaSseEventKind.token,
          delta: (decoded['delta'] as String?) ?? '',
        );
      case 'done':
        return PacocaSseEvent(
          kind: PacocaSseEventKind.done,
          messageId: decoded['messageId']?.toString(),
          periodUsed: decoded['periodUsed']?.toString(),
          providerUsed: decoded['providerUsed']?.toString(),
          pseudonymized: decoded['pseudonymized'] as bool?,
          citedFigures: _extractCitedFigures(decoded['numbersCited']),
          content: decoded['content'] as String?,
          createdAt: DateTime.tryParse(
            (decoded['createdAt'] as String?) ?? '',
          ),
        );
      default:
        return null;
    }
  }

  static List<String> _extractCitedFigures(dynamic rawCited) {
    if (rawCited is! List<dynamic>) return const [];
    final result = <String>[];
    for (final entry in rawCited) {
      if (entry is Map<String, dynamic>) {
        final label = (entry['label'] as String?)?.trim() ?? '';
        final formatted = (entry['formatted'] as String?)?.trim() ?? '';
        if (label.isNotEmpty && formatted.isNotEmpty) {
          result.add('$label: $formatted');
        } else if (formatted.isNotEmpty) {
          result.add(formatted);
        } else if (label.isNotEmpty) {
          result.add(label);
        }
      } else {
        final text = entry.toString().trim();
        if (text.isNotEmpty) result.add(text);
      }
    }
    return List.unmodifiable(result);
  }

  Future<PacocaSseChunkStream> _openAuthorizedSseStream({
    required Uri uri,
    required String body,
    required PacocaSseCancelToken cancelToken,
  }) async {
    final current = _requireTokens();
    final first = await _openSseStream(
      uri: uri,
      body: body,
      bearerToken: current.accessToken,
      cancelToken: cancelToken,
    );
    if (cancelToken.isCancelled) {
      await _drainQuietly(first.byteStream);
      throw const PacocaSseRequestCancelledException();
    }
    if (first.statusCode != 401) {
      return first;
    }

    await _drainQuietly(first.byteStream);
    final String refreshedAccessToken;
    try {
      refreshedAccessToken = await _resolveRefreshedAccessToken(
        current,
        cancelToken,
      );
    } on PacocaSseRequestCancelledException {
      rethrow;
    } on ApiException catch (error) {
      throw _PacocaSseRefreshFailedException(error);
    }
    final retried = await _openSseStream(
      uri: uri,
      body: body,
      bearerToken: refreshedAccessToken,
      cancelToken: cancelToken,
    );
    if (cancelToken.isCancelled) {
      await _drainQuietly(retried.byteStream);
      throw const PacocaSseRequestCancelledException();
    }
    return retried;
  }

  Future<PacocaSseChunkStream> _openSseStream({
    required Uri uri,
    required String body,
    required String bearerToken,
    required PacocaSseCancelToken cancelToken,
  }) async {
    final request = HttpTransportRequest(
      method: 'POST',
      uri: uri,
      headers: {
        'Accept': 'text/event-stream',
        'Cache-Control': 'no-cache',
        'Content-Type': 'application/json; charset=utf-8',
        'Authorization': 'Bearer $bearerToken',
      },
      body: body,
      timeout: streamTimeout,
    );

    final sender = _streamSender;
    if (sender != null) {
      return sender(request, cancelToken);
    }

    final response = await _sendRawTransport(request);
    final bytes = utf8.encode(response.body);
    return PacocaSseChunkStream(
      statusCode: response.statusCode,
      headers: response.headers,
      byteStream: Stream<List<int>>.value(bytes),
    );
  }

  Future<HttpTransportResponse> _sendAuthorizedJson({
    required String method,
    required Uri uri,
    required String body,
    required PacocaSseCancelToken cancelToken,
  }) async {
    final current = _requireTokens();
    final first = await _sendRawTransport(
      HttpTransportRequest(
        method: method,
        uri: uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json; charset=utf-8',
          'Authorization': 'Bearer ${current.accessToken}',
        },
        body: body,
        timeout: streamTimeout,
      ),
    );
    if (cancelToken.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }
    if (first.statusCode != 401) {
      return first;
    }

    final refreshedAccessToken = await _resolveRefreshedAccessToken(
      current,
      cancelToken,
    );
    return _sendRawTransport(
      HttpTransportRequest(
        method: method,
        uri: uri,
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json; charset=utf-8',
          'Authorization': 'Bearer $refreshedAccessToken',
        },
        body: body,
        timeout: streamTimeout,
      ),
    );
  }

  AuthTokens _requireTokens() {
    final current = apiClient.tokens;
    if (current == null || current.accessToken.isEmpty) {
      throw const ApiException(
        code: 'unauthenticated',
        message: 'Entre na sua instância para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }
    return current;
  }

  Future<String> _resolveRefreshedAccessToken(
    AuthTokens previous,
    PacocaSseCancelToken cancelToken,
  ) async {
    final latest = apiClient.tokens;
    if (latest != null &&
        latest.accessToken.isNotEmpty &&
        latest.accessToken != previous.accessToken) {
      return latest.accessToken;
    }
    if (previous.refreshToken.isEmpty) {
      apiClient.setTokens(null);
      throw const ApiException(
        code: 'session_expired',
        message: 'Sua sessão expirou. Entre novamente para continuar.',
        statusCode: 401,
        isUnauthorized: true,
      );
    }
    final refreshed = await apiClient.refresh(previous.refreshToken);
    if (cancelToken.isCancelled) {
      throw const PacocaSseRequestCancelledException();
    }
    return refreshed.accessToken;
  }

  Future<HttpTransportResponse> _sendRawTransport(
    HttpTransportRequest request,
  ) async {
    try {
      return await _transport.send(request);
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

  Uri _buildUri(String path) {
    final base = apiClient.baseUrl;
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
    return Uri.parse('$origin$cleanBasePath$cleanSegment');
  }

  static bool _isEventStreamContentType(Map<String, String> headers) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'content-type') {
        return entry.value.toLowerCase().contains('text/event-stream');
      }
    }
    return false;
  }

  static Future<String> _readStreamAsUtf8(
    Stream<List<int>> byteStream,
    PacocaSseCancelToken cancelToken,
  ) async {
    final buffer = StringBuffer();
    await for (final chunk in utf8.decoder.bind(byteStream)) {
      if (cancelToken.isCancelled) {
        throw const PacocaSseRequestCancelledException();
      }
      buffer.write(chunk);
    }
    return buffer.toString();
  }

  static Future<void> _drainQuietly(Stream<List<int>> byteStream) async {
    try {
      await byteStream.drain<void>();
    } on Object {
      return;
    }
  }

  static void _throwIfError(
    HttpTransportResponse response, {
    required String defaultMessage,
  }) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;

    var code = 'http_${response.statusCode}';
    var message = defaultMessage;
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
        } else if (serverCode is String && serverCode.contains(' ')) {
          message = serverCode;
        }
      }
    } on FormatException {
      message = defaultMessage;
    }

    throw ApiException(
      code: code,
      message: message,
      statusCode: response.statusCode,
      isUnauthorized: response.statusCode == 401,
    );
  }
}
