import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/api/pacoca_sse_client.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/assistant_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/theme/grana_theme.dart';

bool _fontsLoadedForEvidence = false;

File? _findMaterialIconsFontFile() {
  final candidates = <Directory>[];
  final envRoot = Platform.environment['FLUTTER_ROOT']?.trim();
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(Directory(envRoot));
  }
  var cursor = File(Platform.resolvedExecutable).parent;
  for (var depth = 0; depth < 7; depth++) {
    candidates.add(cursor);
    final parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }

  for (final base in candidates) {
    for (final rel in const [
      'bin/cache/artifacts/material_fonts',
      'cache/artifacts/material_fonts',
    ]) {
      final dir = Directory('${base.path}${Platform.pathSeparator}$rel');
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync()) {
        if (entity is File &&
            entity.uri.pathSegments.last.toLowerCase() ==
                'materialicons-regular.otf') {
          return entity;
        }
      }
    }
  }
  return null;
}

Future<void> _ensureRealFontsLoadedForEvidence() async {
  if (_fontsLoadedForEvidence) return;
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> relativeAssets) async {
    final loader = FontLoader(family);
    var added = 0;
    for (final rel in relativeAssets) {
      final file = File(rel);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(bytes)),
        ),
      );
      added++;
    }
    if (added > 0) {
      await loader.load();
    }
  }

  await loadFamily('Outfit', const [
    'assets/fonts/Outfit-Medium.ttf',
    'assets/fonts/Outfit-SemiBold.ttf',
    'assets/fonts/Outfit-Bold.ttf',
    'assets/fonts/Outfit-ExtraBold.ttf',
  ]);
  await loadFamily('Nunito Sans', const [
    'assets/fonts/NunitoSans-Regular.ttf',
    'assets/fonts/NunitoSans-Medium.ttf',
    'assets/fonts/NunitoSans-SemiBold.ttf',
    'assets/fonts/NunitoSans-Bold.ttf',
  ]);

  final iconFont = _findMaterialIconsFontFile();
  if (iconFont != null && iconFont.existsSync()) {
    final iconBytes = iconFont.readAsBytesSync();
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconBytes)),
        ),
      );
    await iconLoader.load();
  }

  _fontsLoadedForEvidence = true;
}

Future<void> _captureEvidenceIfRequested(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pump();
  await tester.pump(const Duration(milliseconds: 220));
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final widget = element.widget as Image;
      await precacheImage(widget.image, element);
    }
  });
  await tester.pump(const Duration(milliseconds: 220));

  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    final outDir = Directory(evidenceDir);
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
  });
}

class _StubTransport extends HttpTransport {
  _StubTransport(this._handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  _handler;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      _handler(request);
}

AuthTokens _fakeTokens({
  String access = 'access-initial',
  String refresh = 'refresh-initial',
}) => AuthTokens(
  accessToken: access,
  refreshToken: refresh,
  expiresAt: DateTime(2026, 12, 31),
  sessionId: 'sess-1',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'demo@toca.local',
    displayName: 'Bia',
  ),
);

Widget _wrapAssistant({
  required AppState state,
  required PacocaSseClient sseClient,
  required GlobalKey boundaryKey,
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
}) => AppScope(
  state: state,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: granaLightTheme(),
    darkTheme: granaDarkTheme(),
    themeMode: themeMode,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        disableAnimations: true,
      ),
      child: child!,
    ),
    home: RepaintBoundary(
      key: boundaryKey,
      child: Scaffold(
        body: SafeArea(
          child: AssistantScreen(sseClient: sseClient),
        ),
      ),
    ),
  ),
);

String _sseDoneFrame({
  String id = 'msg-done-1',
  String content = 'Sobrou R\$ 1.250,00 em março de 2026.',
  String period = '2026-03',
}) =>
    'event: done\n'
    'data: ${jsonEncode({
      'messageId': id,
      'periodUsed': period,
      'providerUsed': 'none',
      'pseudonymized': false,
      'content': content,
      'numbersCited': [
        {'label': 'Saldo', 'amountCents': 125000, 'formatted': r'R$ 1.250,00'},
      ],
      'createdAt': '2026-03-28T12:00:00Z',
    })}\n\n';

void main() {
  group('PacocaSseClient unit tests', () {
    test(
      'parses incremental UTF-8 SSE frames with split multibyte bytes, CRLF, comments, and unknown events',
      () async {
        final rawSse =
            ': keepalive\r\n'
            'event: meta\r\n'
            'data: {"messageId":"m-1","periodUsed":"2026-03","providerUsed":"none","pseudonymized":false,"numbersCited":[{"label":"Saldo","formatted":"R\$ 900,00"}]}\r\n'
            '\r\n'
            'event: ping\r\n'
            'data: {"ignored":true}\r\n\r\n'
            'event: token\r\n'
            'data: {"delta":"Paçoca "}\r\n\r\n'
            'event: token\r\n'
            'data: {"delta":"revisou "}\r\n'
            '\r\n'
            'event: token\r\n'
            'data: {"delta":"março."}\r\n\r\n'
            '${_sseDoneFrame(id: 'm-1', content: 'Paçoca revisou março.')}';

        final bytes = utf8.encode(rawSse);
        final controller = StreamController<List<int>>();

        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: _StubTransport(
            (_) async => const HttpTransportResponse(statusCode: 500, body: ''),
          ),
        );

        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          streamSender: (req, _) async {
            expect(req.method, 'POST');
            expect(req.uri.path, '/api/v1/assistant/chat/stream');
            expect(req.headers['Accept'], 'text/event-stream');
            expect(req.headers['Authorization'], 'Bearer access-initial');
            return PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'text/event-stream; charset=utf-8'},
              byteStream: controller.stream,
            );
          },
        );

        final updatesFuture = sseClient
            .streamAssistantChat(
              question: 'Quanto sobrou?',
              month: DateTime(2026, 3),
            )
            .toList();

        // Emit tiny 3-byte chunks to split multibyte UTF-8 and CRLF pairs.
        for (var i = 0; i < bytes.length; i += 3) {
          final end = (i + 3 < bytes.length) ? i + 3 : bytes.length;
          controller.add(bytes.sublist(i, end));
        }
        await controller.close();

        final updates = await updatesFuture;
        expect(updates.length, 5);
        expect(updates.first.periodLabel, '2026-03');
        expect(updates.first.citedFigures, [r'Saldo: R$ 900,00']);
        expect(updates[1].accumulatedText, 'Paçoca ');
        expect(updates[2].accumulatedText, 'Paçoca revisou ');
        expect(updates[3].accumulatedText, 'Paçoca revisou março.');
        expect(updates.last.isStreaming, isFalse);
        expect(updates.last.isFallback, isFalse);
        expect(updates.last.finalMessage?.id, 'm-1');
        expect(updates.last.finalMessage?.text, 'Paçoca revisou março.');
        expect(updates.last.finalMessage?.citedFigures, [r'Saldo: R$ 1.250,00']);
      },
    );

    test(
      'falls back safely to synchronous /chat on HTTP 500, invalid content-type, empty stream, and mid-stream error',
      () async {
        final fallbackReasons = <PacocaSseFallbackReason>[];
        final cases = <({
          String label,
          Future<PacocaSseChunkStream> Function(
            HttpTransportRequest,
            PacocaSseCancelToken,
          )
          sender,
          PacocaSseFallbackReason expectedReason,
        })>[
          (
            label: 'http500',
            sender: (_, _) async => PacocaSseChunkStream(
              statusCode: 500,
              headers: const {'content-type': 'application/problem+json'},
              byteStream: Stream<List<int>>.value(utf8.encode('{}')),
            ),
            expectedReason: PacocaSseFallbackReason.httpError,
          ),
          (
            label: 'invalidContentType',
            sender: (_, _) async => PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'application/json'},
              byteStream: Stream<List<int>>.value(utf8.encode('{}')),
            ),
            expectedReason: PacocaSseFallbackReason.invalidContentType,
          ),
          (
            label: 'emptyStream',
            sender: (_, _) async => PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'text/event-stream'},
              byteStream: Stream<List<int>>.value(utf8.encode(': comment\n\n')),
            ),
            expectedReason: PacocaSseFallbackReason.emptyStream,
          ),
          (
            label: 'midStreamError',
            sender: (_, _) async {
              final ctrl = StreamController<List<int>>();
              ctrl.add(utf8.encode('event: token\ndata: {"delta":"Parcial"}\n\n'));
              ctrl.addError(const SocketException('dropped'));
              unawaited(ctrl.close());
              return PacocaSseChunkStream(
                statusCode: 200,
                headers: const {'content-type': 'text/event-stream'},
                byteStream: ctrl.stream,
              );
            },
            expectedReason: PacocaSseFallbackReason.streamError,
          ),
          (
            label: 'unsupportedWeb',
            sender: (_, _) => Future.error(UnsupportedError('web stub')),
            expectedReason: PacocaSseFallbackReason.unsupportedTransport,
          ),
        ];

        for (final testCase in cases) {
          var syncCalls = 0;
          final apiClient = GranaPaCaApiClient(
            baseUrl: Uri.parse('https://toca.local'),
            initialTokens: _fakeTokens(),
            transport: _StubTransport((req) async {
              expect(req.uri.path, '/api/v1/assistant/chat');
              syncCalls++;
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'messageId': 'fallback-${testCase.label}',
                  'content': 'Resposta síncrona para ${testCase.label}',
                  'periodUsed': '2026-03',
                  'numbersCited': const [],
                  'providerUsed': 'none',
                  'createdAt': '2026-03-28T12:00:00Z',
                }),
              );
            }),
          );

          final sseClient = PacocaSseClient(
            apiClient: apiClient,
            streamSender: testCase.sender,
          );

          final updates = await sseClient
              .streamAssistantChat(
                question: 'Teste fallback',
                month: DateTime(2026, 3),
              )
              .toList();

          expect(syncCalls, 1, reason: testCase.label);
          expect(updates.last.isFallback, isTrue, reason: testCase.label);
          expect(
            updates.last.fallbackReason,
            testCase.expectedReason,
            reason: testCase.label,
          );
          expect(
            updates.last.finalMessage?.id,
            'fallback-${testCase.label}',
            reason: testCase.label,
          );
          fallbackReasons.add(updates.last.fallbackReason);
        }

        expect(fallbackReasons.length, cases.length);
      },
    );

    test(
      'refreshes token once on 401 and does not fall back on 400 validation error',
      () async {
        var refreshCalls = 0;
        var streamCalls = 0;
        var syncChatCalls = 0;

        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(access: 'expired', refresh: 'r-1'),
          transport: _StubTransport((req) async {
            if (req.uri.path == '/api/v1/auth/refresh') {
              refreshCalls++;
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'accessToken': 'fresh-token',
                  'refreshToken': 'r-2',
                  'expiresAt': '2026-12-31T00:00:00Z',
                  'sessionId': 'sess-1',
                  'owner': {
                    'id': 'owner-1',
                    'householdId': 'hh-1',
                    'email': 'demo@toca.local',
                    'displayName': 'Bia',
                  },
                }),
              );
            }
            if (req.uri.path == '/api/v1/assistant/chat') {
              syncChatCalls++;
            }
            return const HttpTransportResponse(statusCode: 500, body: '{}');
          }),
        );

        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          streamSender: (req, _) async {
            streamCalls++;
            if (req.headers['Authorization'] == 'Bearer expired') {
              return PacocaSseChunkStream(
                statusCode: 401,
                headers: const {},
                byteStream: Stream<List<int>>.value(const []),
              );
            }
            return PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'text/event-stream'},
              byteStream: Stream<List<int>>.value(
                utf8.encode(_sseDoneFrame(id: 'refreshed-msg')),
              ),
            );
          },
        );

        final updates = await sseClient
            .streamAssistantChat(
              question: 'Oi',
              month: DateTime(2026, 3),
            )
            .toList();

        expect(refreshCalls, 1);
        expect(streamCalls, 2);
        expect(syncChatCalls, 0);
        expect(updates.last.finalMessage?.id, 'refreshed-msg');

        final validationClient = PacocaSseClient(
          apiClient: apiClient,
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 400,
            headers: const {'content-type': 'application/problem+json'},
            byteStream: Stream<List<int>>.value(
              utf8.encode(
                jsonEncode({
                  'title': 'Solicitação inválida',
                  'detail': 'Escreva uma pergunta sobre suas finanças.',
                }),
              ),
            ),
          ),
        );

        await expectLater(
          validationClient
              .streamAssistantChat(
                question: ' ',
                month: DateTime(2026, 3),
              )
              .toList(),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'statusCode', 400)
                .having(
                  (e) => e.message,
                  'message',
                  'Escreva uma pergunta sobre suas finanças.',
                ),
          ),
        );
        expect(syncChatCalls, 0);
      },
    );

    test(
      'cancels active stream without triggering synchronous /chat fallback',
      () async {
        var syncChatCalls = 0;
        var cancelHookCalled = false;
        final controller = StreamController<List<int>>();

        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: _StubTransport((req) async {
            syncChatCalls++;
            return const HttpTransportResponse(statusCode: 200, body: '{}');
          }),
        );

        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          streamSender: (_, token) async {
            token.onCancel(() {
              cancelHookCalled = true;
              unawaited(controller.close());
            });
            return PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'text/event-stream'},
              byteStream: controller.stream,
            );
          },
        );

        final cancelToken = PacocaSseCancelToken();
        final received = <PacocaSseStreamUpdate>[];
        Object? capturedError;

        final done = Completer<void>();
        sseClient
            .streamAssistantChat(
              question: 'Me fale sobre março',
              month: DateTime(2026, 3),
              cancelToken: cancelToken,
            )
            .listen(
              (update) {
                received.add(update);
                cancelToken.cancel();
              },
              onError: (Object err) {
                capturedError = err;
                if (!done.isCompleted) done.complete();
              },
              onDone: () {
                if (!done.isCompleted) done.complete();
              },
            );

        controller.add(utf8.encode('event: token\ndata: {"delta":"Olá "}\n\n'));
        await done.future;

        expect(received.length, 1);
        expect(cancelHookCalled, isTrue);
        expect(capturedError, isA<PacocaSseRequestCancelledException>());
        expect(syncChatCalls, 0);
      },
    );

    test(
      'generateSuggestions posts to /suggestions/generate and parses payload and ProblemDetails',
      () async {
        final okTransport = _StubTransport((req) async {
          expect(req.method, 'POST');
          expect(req.uri.path, '/api/v1/assistant/suggestions/generate');
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'generatedCount': 1,
              'pendingCount': 1,
              'items': [
                {
                  'id': 'sugg-99',
                  'merchantNormalized': 'padaria sol',
                  'suggestedCategory': 'food',
                  'suggestedEssentiality': 'important',
                  'confidence': 0.72,
                  'explanation': 'Parece alimentação.',
                  'status': 'pending',
                },
              ],
            }),
          );
        });

        final okClient = PacocaSseClient(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse('https://toca.local'),
            initialTokens: _fakeTokens(),
            transport: okTransport,
          ),
          transport: okTransport,
        );

        final result = await okClient.generateSuggestions();
        expect(result.generatedCount, 1);
        expect(result.pendingCount, 1);
        expect(result.items.single.id, 'sugg-99');
        expect(result.items.single.suggestedCategory, SpendingCategory.food);

        final errTransport = _StubTransport(
          (_) async => HttpTransportResponse(
            statusCode: 503,
            body: jsonEncode({
              'code': 'suggestions_unavailable',
              'detail': 'Serviço de sugestões indisponível no momento.',
            }),
          ),
        );
        final errClient = PacocaSseClient(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse('https://toca.local'),
            initialTokens: _fakeTokens(),
            transport: errTransport,
          ),
          transport: errTransport,
        );

        await expectLater(
          errClient.generateSuggestions(),
          throwsA(
            isA<ApiException>()
                .having((e) => e.code, 'code', 'suggestions_unavailable')
                .having((e) => e.statusCode, 'statusCode', 503),
          ),
        );
      },
    );

    test(
      'handles multiline data, non-empty stream without done, malformed JSON, timeout, and definitive 401 without fallback',
      () async {
        final multiLineEvents = await PacocaSseClient.parseSseByteStream(
          Stream<List<int>>.value(
            utf8.encode(
              'event: token\n'
              'data: {"delta":"Linha 1\\nLinha 2"}\n\n'
              'event: done\n'
              'data: {"messageId":"ml-1","periodUsed":"2026-03",\n'
              'data: "content":"Linha 1\\nLinha 2"}\n\n',
            ),
          ),
        ).toList();
        expect(multiLineEvents.length, 2);
        expect(multiLineEvents.first.delta, 'Linha 1\nLinha 2');
        expect(multiLineEvents.last.content, 'Linha 1\nLinha 2');

        var syncCalls = 0;
        final fallbackApi = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: _StubTransport((req) async {
            if (req.uri.path == '/api/v1/assistant/chat') {
              syncCalls++;
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'messageId': 'fb-$syncCalls',
                  'content': 'Fallback ok',
                  'periodUsed': '2026-03',
                  'numbersCited': const [],
                  'providerUsed': 'none',
                  'createdAt': '2026-03-28T12:00:00Z',
                }),
              );
            }
            return const HttpTransportResponse(statusCode: 401, body: '{}');
          }),
        );

        final truncatedClient = PacocaSseClient(
          apiClient: fallbackApi,
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 200,
            headers: const {'content-type': 'text/event-stream'},
            byteStream: Stream<List<int>>.value(
              utf8.encode('event: token\ndata: {"delta":"Cortado"}\n\n'),
            ),
          ),
        );
        final truncatedUpdates = await truncatedClient
            .streamAssistantChat(question: 'Q', month: DateTime(2026, 3))
            .toList();
        expect(truncatedUpdates.last.isFallback, isTrue);
        expect(
          truncatedUpdates.last.fallbackReason,
          PacocaSseFallbackReason.streamError,
        );

        final malformedClient = PacocaSseClient(
          apiClient: fallbackApi,
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 200,
            headers: const {'content-type': 'text/event-stream'},
            byteStream: Stream<List<int>>.value(
              utf8.encode('event: token\ndata: {invalid-json}\n\n'),
            ),
          ),
        );
        final malformedUpdates = await malformedClient
            .streamAssistantChat(question: 'Q', month: DateTime(2026, 3))
            .toList();
        expect(malformedUpdates.last.isFallback, isTrue);

        final stalledCtrl = StreamController<List<int>>();
        addTearDown(stalledCtrl.close);
        final timeoutClient = PacocaSseClient(
          apiClient: fallbackApi,
          streamTimeout: const Duration(milliseconds: 25),
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 200,
            headers: const {'content-type': 'text/event-stream'},
            byteStream: stalledCtrl.stream,
          ),
        );
        final timeoutUpdates = await timeoutClient
            .streamAssistantChat(question: 'Q', month: DateTime(2026, 3))
            .toList();
        expect(timeoutUpdates.last.isFallback, isTrue);
        expect(syncCalls, 3);

        var syncCallsOn401 = 0;
        final authFailApi = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(access: 'expired', refresh: 'bad-r'),
          transport: _StubTransport((req) async {
            if (req.uri.path == '/api/v1/auth/refresh') {
              return const HttpTransportResponse(statusCode: 401, body: '{}');
            }
            if (req.uri.path == '/api/v1/assistant/chat') {
              syncCallsOn401++;
            }
            return const HttpTransportResponse(statusCode: 500, body: '{}');
          }),
        );
        final authFailClient = PacocaSseClient(
          apiClient: authFailApi,
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 401,
            headers: const {},
            byteStream: Stream<List<int>>.value(const []),
          ),
        );
        await expectLater(
          authFailClient
              .streamAssistantChat(question: 'Q', month: DateTime(2026, 3))
              .toList(),
          throwsA(
            isA<ApiException>().having(
              (e) => e.isUnauthorized,
              'isUnauthorized',
              isTrue,
            ),
          ),
        );
        expect(syncCallsOn401, 0);

        var refreshFailSyncCalls = 0;
        final refreshServerErrApi = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(access: 'expired', refresh: 'r'),
          transport: _StubTransport((req) async {
            if (req.uri.path == '/api/v1/auth/refresh') {
              return const HttpTransportResponse(statusCode: 503, body: '{}');
            }
            if (req.uri.path == '/api/v1/assistant/chat') {
              refreshFailSyncCalls++;
            }
            return const HttpTransportResponse(statusCode: 500, body: '{}');
          }),
        );
        final refreshServerErrClient = PacocaSseClient(
          apiClient: refreshServerErrApi,
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 401,
            headers: const {},
            byteStream: Stream<List<int>>.value(const []),
          ),
        );
        await expectLater(
          refreshServerErrClient
              .streamAssistantChat(question: 'Q', month: DateTime(2026, 3))
              .toList(),
          throwsA(isA<ApiException>()),
        );
        expect(refreshFailSyncCalls, 0);
      },
    );

    test(
      'does not subscribe pre-cancelled stream and handles generateSuggestions empty, invalid JSON, and listener cleanup',
      () async {
        var subscribed = false;
        final coldStream = Stream<List<int>>.multi((ctrl) {
          subscribed = true;
          ctrl.close();
        });
        final preCancelled = PacocaSseCancelToken()..cancel();
        await expectLater(
          PacocaSseClient.parseSseByteStream(
            coldStream,
            cancelToken: preCancelled,
          ).toList(),
          throwsA(isA<PacocaSseRequestCancelledException>()),
        );
        expect(subscribed, isFalse);

        final reusableToken = PacocaSseCancelToken();
        final parsed = await PacocaSseClient.parseSseByteStream(
          Stream<List<int>>.value(
            utf8.encode('event: token\ndata: {"delta":"ok"}\n\n'),
          ),
          cancelToken: reusableToken,
        ).toList();
        expect(parsed.single.delta, 'ok');
        reusableToken.cancel();

        final emptyTransport = _StubTransport(
          (_) async => const HttpTransportResponse(statusCode: 200, body: '  '),
        );
        final emptyClient = PacocaSseClient(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse('https://toca.local'),
            initialTokens: _fakeTokens(),
            transport: emptyTransport,
          ),
          transport: emptyTransport,
        );
        final emptyResult = await emptyClient.generateSuggestions();
        expect(emptyResult.generatedCount, 0);
        expect(emptyResult.pendingCount, 0);
        expect(emptyResult.items, isEmpty);

        final badJsonTransport = _StubTransport(
          (_) async =>
              const HttpTransportResponse(statusCode: 200, body: '{bad'),
        );
        final badJsonClient = PacocaSseClient(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse('https://toca.local'),
            initialTokens: _fakeTokens(),
            transport: badJsonTransport,
          ),
          transport: badJsonTransport,
        );
        await expectLater(
          badJsonClient.generateSuggestions(),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'invalid_json'),
          ),
        );

        var refreshed = false;
        final refreshTransport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/auth/refresh') {
            refreshed = true;
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'accessToken': 'new-tok',
                'refreshToken': 'new-ref',
                'expiresAt': '2026-12-31T00:00:00Z',
                'sessionId': 'sess-1',
                'owner': {
                  'id': 'owner-1',
                  'householdId': 'hh-1',
                  'email': 'demo@toca.local',
                  'displayName': 'Bia',
                },
              }),
            );
          }
          if (req.headers['Authorization'] == 'Bearer old-tok') {
            return const HttpTransportResponse(statusCode: 401, body: '{}');
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'generatedCount': 0,
              'pendingCount': 0,
              'items': const [],
            }),
          );
        });
        final refreshClient = PacocaSseClient(
          apiClient: GranaPaCaApiClient(
            baseUrl: Uri.parse('https://toca.local'),
            initialTokens: _fakeTokens(access: 'old-tok'),
            transport: refreshTransport,
          ),
          transport: refreshTransport,
        );
        await refreshClient.generateSuggestions();
        expect(refreshed, isTrue);
      },
    );
  });

  group('AssistantScreen SSE and suggestions widget tests', () {
    setUpAll(() async {
      await _ensureRealFontsLoadedForEvidence();
    });

    testWidgets(
      'streams tokens live with cancel >= 48dp, supports masking, and completes cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final streamController = StreamController<List<int>>();
        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: _StubTransport(
            (_) async => const HttpTransportResponse(statusCode: 200, body: '{}'),
          ),
        );
        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          streamSender: (_, token) async {
            token.onCancel(() {
              if (!streamController.isClosed) {
                unawaited(streamController.close());
              }
            });
            return PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'text/event-stream'},
              byteStream: streamController.stream,
            );
          },
        );
        final state = AppState(
          apiClient: apiClient,
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.local',
        );
        final boundaryKey = GlobalKey();

        await tester.pumpWidget(
          _wrapAssistant(
            state: state,
            sseClient: sseClient,
            boundaryKey: boundaryKey,
          ),
        );
        await tester.pump();

        await tester.enterText(
          find.byKey(const Key('assistant_input_field')),
          'Quanto sobrou este mês?',
        );
        await tester.tap(find.byKey(const Key('assistant_send_button')));
        await tester.pump();

        streamController.add(
          utf8.encode(
            'event: meta\n'
            'data: {"messageId":"sse-live-1","periodUsed":"2026-03","numbersCited":[{"label":"Receitas","formatted":"R\$ 5.000,00"}]}\n\n'
            'event: token\n'
            'data: {"delta":"Em março, sobrou R\$ 1.250,00 "}\n\n',
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byKey(const Key('assistant_streaming_bubble')), findsOneWidget);
        expect(find.textContaining('Em março, sobrou R\$ 1.250,00'), findsOneWidget);
        expect(find.textContaining('Respondendo em tempo real...'), findsWidgets);

        state.toggleHideValues();
        await tester.pump();
        expect(find.textContaining(r'R$ •••'), findsWidgets);
        expect(
          find.bySemanticsLabel(RegExp('valor oculto')),
          findsWidgets,
        );
        state.toggleHideValues();
        await tester.pump();

        final cancelBtn = find.byKey(const Key('assistant_cancel_stream_button'));
        expect(cancelBtn, findsOneWidget);
        final cancelSize = tester.getSize(cancelBtn);
        expect(cancelSize.width, greaterThanOrEqualTo(48));
        expect(cancelSize.height, greaterThanOrEqualTo(48));
        final cancelSemantics = tester.getSemantics(
          find.bySemanticsLabel('Cancelar resposta da Paçoca'),
        );
        expect(
          cancelSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_pacoca_sse_streaming_light.png',
        );

        streamController.add(
          utf8.encode(
            'event: token\n'
            'data: {"delta":"já descontando despesas."}\n\n'
            '${_sseDoneFrame(id: 'sse-live-1', content: 'Em março, sobrou R\$ 1.250,00 já descontando despesas.')}',
          ),
        );
        await streamController.close();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('assistant_streaming_bubble')), findsNothing);
        expect(find.byKey(const Key('assistant_msg_sse-live-1')), findsOneWidget);
        expect(find.byKey(const Key('assistant_fallback_badge_sse-live-1')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shows fallback badge when /chat/stream fails and preserves cancel partial answer without /chat',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var syncChatCalls = 0;
        final transport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/assistant/chat') {
            syncChatCalls++;
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'messageId': 'fb-ui-1',
                'content': 'Resposta completa via /chat síncrono.',
                'periodUsed': '2026-03',
                'numbersCited': const [],
                'providerUsed': 'none',
                'createdAt': '2026-03-28T12:00:00Z',
              }),
            );
          }
          return const HttpTransportResponse(statusCode: 200, body: '{}');
        });
        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: transport,
        );
        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          streamSender: (_, _) async => PacocaSseChunkStream(
            statusCode: 502,
            headers: const {'content-type': 'text/plain'},
            byteStream: Stream<List<int>>.value(const []),
          ),
        );
        final state = AppState(
          apiClient: apiClient,
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.local',
        );
        final boundaryKey = GlobalKey();

        await tester.pumpWidget(
          _wrapAssistant(
            state: state,
            sseClient: sseClient,
            boundaryKey: boundaryKey,
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('assistant_quick_leftover')));
        await tester.pumpAndSettle();

        expect(syncChatCalls, 1);
        expect(find.byKey(const Key('assistant_fallback_badge_fb-ui-1')), findsOneWidget);
        expect(find.text('Modo padrão'), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '03_pacoca_sse_fallback_badge_light.png',
        );

        // Now test manual cancel with partial text on a new stream.
        final cancelController = StreamController<List<int>>();
        final cancelApiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: _StubTransport((req) async {
            syncChatCalls++;
            return const HttpTransportResponse(statusCode: 200, body: '{}');
          }),
        );
        final cancelSseClient = PacocaSseClient(
          apiClient: cancelApiClient,
          streamSender: (_, token) async {
            token.onCancel(() {
              if (!cancelController.isClosed) {
                unawaited(cancelController.close());
              }
            });
            return PacocaSseChunkStream(
              statusCode: 200,
              headers: const {'content-type': 'text/event-stream'},
              byteStream: cancelController.stream,
            );
          },
        );
        final cancelState = AppState(
          apiClient: cancelApiClient,
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.local',
        );
        await tester.pumpWidget(
          _wrapAssistant(
            state: cancelState,
            sseClient: cancelSseClient,
            boundaryKey: boundaryKey,
          ),
        );
        await tester.pump();

        await tester.enterText(
          find.byKey(const Key('assistant_input_field')),
          'Pergunta cancelada',
        );
        await tester.tap(find.byKey(const Key('assistant_send_button')));
        await tester.pump();
        cancelController.add(
          utf8.encode('event: token\ndata: {"delta":"Trecho inicial"}\n\n'),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byKey(const Key('assistant_cancel_stream_button')));
        await tester.pumpAndSettle();

        expect(syncChatCalls, 1);
        expect(find.textContaining('Trecho inicial'), findsOneWidget);
        expect(find.textContaining('(Resposta interrompida.)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'triggers /suggestions/generate, decides overlay suggestion, and handles error retry without overflow at 2.0x',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var shouldFailGenerate = false;
        var decideCalled = false;
        var createRuleCalled = false;

        final transport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/assistant/suggestions/generate') {
            if (shouldFailGenerate) {
              return HttpTransportResponse(
                statusCode: 500,
                body: jsonEncode({
                  'detail': 'Falha temporária ao recalcular sugestões.',
                }),
              );
            }
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'generatedCount': 1,
                'pendingCount': 1,
                'items': [
                  {
                    'id': 'gen-sugg-1',
                    'merchantNormalized': 'Mercado Aurora',
                    'suggestedCategory': 'food',
                    'suggestedEssentiality': 'important',
                    'confidence': 0.72,
                    'explanation': 'Possível compra recorrente de mercado.',
                    'status': 'pending',
                  },
                ],
              }),
            );
          }
          if (req.uri.path == '/api/v1/assistant/suggestions/gen-sugg-1/decide') {
            decideCalled = true;
            return const HttpTransportResponse(statusCode: 200, body: '{}');
          }
          if (req.uri.path == '/api/v1/rules') {
            createRuleCalled = true;
            return HttpTransportResponse(
              statusCode: 201,
              body: jsonEncode({
                'id': 'rule-1',
                'merchantKey': 'mercado aurora',
                'name': 'Mercado Aurora',
                'explanation': 'Regra confirmada.',
                'category': 'food',
                'essentiality': 'important',
                'isActive': true,
                'layer': 'user',
              }),
            );
          }
          return const HttpTransportResponse(statusCode: 200, body: '{}');
        });

        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: transport,
        );
        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          transport: transport,
        );
        final state = AppState(
          apiClient: apiClient,
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.local',
        );
        final boundaryKey = GlobalKey();

        await tester.pumpWidget(
          _wrapAssistant(
            state: state,
            sseClient: sseClient,
            boundaryKey: boundaryKey,
            themeMode: ThemeMode.dark,
          ),
        );
        await tester.pump();

        final generateBtn = find.byKey(
          const Key('assistant_generate_suggestions_button'),
        );
        expect(generateBtn, findsOneWidget);
        expect(tester.getSize(generateBtn).height, greaterThanOrEqualTo(48));
        final generateSemantics = tester.getSemantics(
          find.bySemanticsLabel('Recalcular sugestões de categoria'),
        );
        expect(
          generateSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );

        await tester.tap(generateBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('suggestion_card_gen-sugg-1')), findsOneWidget);
        expect(find.text('Mercado Aurora'), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_pacoca_sse_suggestions_dark.png',
        );

        await tester.ensureVisible(
          find.byKey(const Key('confirm_suggestion_gen-sugg-1')),
        );
        await tester.tap(find.byKey(const Key('confirm_suggestion_gen-sugg-1')));
        await tester.pumpAndSettle();

        expect(decideCalled, isTrue);
        expect(createRuleCalled, isTrue);
        expect(find.byKey(const Key('suggestion_card_gen-sugg-1')), findsNothing);

        // Trigger error state and verify zero overflow at 360x800 and 2.0x text scale.
        final scaffoldState = tester.state<ScaffoldMessengerState>(
          find.byType(ScaffoldMessenger),
        );
        scaffoldState.clearSnackBars();
        shouldFailGenerate = true;
        tester.view.physicalSize = const Size(360, 800);
        await tester.pumpWidget(
          _wrapAssistant(
            state: state,
            sseClient: sseClient,
            boundaryKey: boundaryKey,
            textScale: 2.0,
          ),
        );
        await tester.pump();

        await tester.ensureVisible(generateBtn);
        await tester.tap(generateBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('assistant_suggestions_error_banner')),
          findsOneWidget,
        );
        expect(
          tester
              .getSize(find.byKey(const Key('assistant_suggestions_retry_button')))
              .height,
          greaterThanOrEqualTo(48),
        );
        expect(tester.takeException(), isNull);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '04_pacoca_sse_a11y_2x_error.png',
        );

        // Retry succeeds via real button tap.
        shouldFailGenerate = false;
        await tester.tap(
          find.byKey(const Key('assistant_suggestions_retry_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('assistant_suggestions_error_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'keeps confirmed overlay suggestion resolved when createRule fails and supports dismiss rollback + context switch',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        var failDismissOnce = true;
        var decideConfirmCalls = 0;
        var generateCalls = 0;

        final transport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/assistant/suggestions/generate') {
            generateCalls++;
            if (generateCalls >= 2) {
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'generatedCount': 1,
                  'pendingCount': 1,
                  'items': [
                    {
                      'id': 'ov-3',
                      'merchantNormalized': 'Livraria Norte',
                      'suggestedCategory': 'education',
                      'suggestedEssentiality': 'important',
                      'confidence': 0.70,
                      'explanation': 'Possível educação.',
                      'status': 'pending',
                    },
                  ],
                }),
              );
            }
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'generatedCount': 2,
                'pendingCount': 2,
                'items': [
                  {
                    'id': 'ov-1',
                    'merchantNormalized': 'Padaria Sol',
                    'suggestedCategory': 'food',
                    'suggestedEssentiality': 'important',
                    'confidence': 0.71,
                    'explanation': 'Possível alimentação.',
                    'status': 'pending',
                  },
                  {
                    'id': 'ov-2',
                    'merchantNormalized': 'Bazar Lua',
                    'suggestedCategory': 'shopping',
                    'suggestedEssentiality': 'flexible',
                    'confidence': 0.65,
                    'explanation': 'Possível compras.',
                    'status': 'pending',
                  },
                ],
              }),
            );
          }
          if (req.uri.path == '/api/v1/assistant/suggestions/ov-1/decide') {
            decideConfirmCalls++;
            return const HttpTransportResponse(statusCode: 200, body: '{}');
          }
          if (req.uri.path == '/api/v1/rules') {
            return HttpTransportResponse(
              statusCode: 500,
              body: jsonEncode({'detail': 'Erro ao salvar regra.'}),
            );
          }
          if (req.uri.path == '/api/v1/assistant/suggestions/ov-2/decide') {
            if (failDismissOnce) {
              failDismissOnce = false;
              return HttpTransportResponse(
                statusCode: 500,
                body: jsonEncode({'detail': 'Falha ao descartar.'}),
              );
            }
            return const HttpTransportResponse(statusCode: 200, body: '{}');
          }
          return const HttpTransportResponse(statusCode: 200, body: '{}');
        });

        final apiClient = GranaPaCaApiClient(
          baseUrl: Uri.parse('https://toca.local'),
          initialTokens: _fakeTokens(),
          transport: transport,
        );
        final sseClient = PacocaSseClient(
          apiClient: apiClient,
          transport: transport,
        );
        final state = AppState(
          apiClient: apiClient,
          initialMode: AppMode.server,
          initialServerUrl: 'https://toca.local',
        );
        final boundaryKey = GlobalKey();

        await tester.pumpWidget(
          _wrapAssistant(
            state: state,
            sseClient: sseClient,
            boundaryKey: boundaryKey,
          ),
        );
        await tester.pump();

        await tester.tap(
          find.byKey(const Key('assistant_generate_suggestions_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('suggestion_card_ov-1')), findsOneWidget);
        expect(find.byKey(const Key('suggestion_card_ov-2')), findsOneWidget);

        // Confirm succeeds, createRule fails -> card stays resolved (no 409 risk).
        tester
            .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
            .clearSnackBars();
        await tester.ensureVisible(
          find.byKey(const Key('confirm_suggestion_ov-1')),
        );
        await tester.tap(find.byKey(const Key('confirm_suggestion_ov-1')));
        await tester.pumpAndSettle();
        expect(decideConfirmCalls, 1);
        expect(find.byKey(const Key('suggestion_card_ov-1')), findsNothing);
        expect(
          find.textContaining('não foi possível criar a regra agora'),
          findsOneWidget,
        );

        // Dismiss fails once -> card rolls back and remains visible.
        await tester.ensureVisible(
          find.byKey(const Key('dismiss_suggestion_ov-2')),
        );
        await tester.tap(find.byKey(const Key('dismiss_suggestion_ov-2')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggestion_card_ov-2')), findsOneWidget);

        // Retry dismiss succeeds -> card is removed.
        await tester.tap(find.byKey(const Key('dismiss_suggestion_ov-2')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggestion_card_ov-2')), findsNothing);

        // Switch owner on same server URL -> clears transient overlay suggestions.
        await tester.tap(
          find.byKey(const Key('assistant_generate_suggestions_button')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggestion_card_ov-3')), findsOneWidget);

        apiClient.setTokens(
          AuthTokens(
            accessToken: 'other-owner-token',
            refreshToken: 'other-refresh',
            expiresAt: DateTime(2026, 12, 31),
            sessionId: 'sess-2',
            owner: const OwnerSummary(
              id: 'owner-2',
              householdId: 'hh-2',
              email: 'other@toca.local',
              displayName: 'Caio',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('suggestion_card_ov-3')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
