import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/finance/irpf_nfce_engine.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';

class _StubTransport implements HttpTransport {
  _StubTransport(this.handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest req)
  handler;

  @override
  bool get isSupported => true;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      handler(request);
}

class _FailingCacheStorage implements CacheStorage {
  _FailingCacheStorage({
    this.readError,
    this.writeError,
    InMemoryCacheStorage? delegate,
  }) : _delegate = delegate ?? InMemoryCacheStorage();

  final Object? readError;
  final Object? writeError;
  final InMemoryCacheStorage _delegate;

  @override
  Future<Uint8List?> readBytes(String key) async {
    if (readError != null) throw readError!;
    return _delegate.readBytes(key);
  }

  @override
  Future<void> writeBytes(String key, Uint8List data) async {
    if (writeError != null) throw writeError!;
    return _delegate.writeBytes(key, data);
  }

  @override
  Future<void> delete(String key) => _delegate.delete(key);

  @override
  Future<void> deleteAll() => _delegate.deleteAll();
}

AuthTokens _sampleTokens() => AuthTokens(
  accessToken: 'tok-hydrate',
  refreshToken: 'ref-hydrate',
  expiresAt: DateTime(2026, 6, 1),
  sessionId: 'sess-hydrate',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'owner@toca.local',
    displayName: 'Bia',
  ),
);

Map<String, dynamic> _baseSyncChangesPayload() => {
  'fullSync': true,
  'hasMore': false,
  'nextCursor': 'cur-hydrate-1',
  'syncedAt': '2026-03-15T12:00:00Z',
  'banks': [
    {
      'id': 'bank-aurora',
      'name': 'Banco Aurora',
      'colorValue': 0xFF6B4EFF,
      'lastSyncedLabel': 'Hoje',
    },
  ],
  'accounts': [
    {
      'id': 'acct-chk-1',
      'connectionId': 'bank-aurora',
      'name': 'Conta Aurora',
      'kind': 'checking',
      'balanceCents': 250000,
    },
  ],
  'transactions': [
    {
      'id': '00000000-0000-0000-0000-000000000101',
      'accountId': 'acct-chk-1',
      'description': 'Salário Sintético',
      'occurredOn': '2026-03-05',
      'amountCents': 500000,
      'kind': 'income',
      'category': 'salary',
      'essentiality': 'essential',
    },
    {
      'id': '00000000-0000-0000-0000-000000000102',
      'accountId': 'acct-chk-1',
      'description': 'Clínica Exemplo',
      'occurredOn': '2026-03-10',
      'amountCents': -35000,
      'kind': 'expense',
      'category': 'health',
      'essentiality': 'essential',
    },
  ],
  'rules': const [],
  'adjustments': const [],
  'alerts': const [],
  'bills': const [],
  'connections': const [],
};

AppState _serverState(HttpTransport transport) {
  final client = GranaPaCaApiClient(
    transport: transport,
    baseUrl: Uri.parse('https://toca.local'),
    initialTokens: _sampleTokens(),
  );
  return AppState(
    apiClient: client,
    preferencesStore: InMemoryPreferencesStore(),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
    initialMode: AppMode.server,
    initialServerUrl: 'https://toca.local',
  );
}

void main() {
  group('Server module hydration (#122)', () {
    test(
      'hydrates transfers, subscriptions radar, emergency reserve and IRPF dossier on syncFromServer',
      () async {
        final seenCalls = <String>[];
        final transport = _StubTransport((req) async {
          seenCalls.add('${req.method} ${req.uri.path}');
          switch (req.uri.path) {
            case '/api/v1/sync/changes':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode(_baseSyncChangesPayload()),
              );
            case '/api/v1/transfers/detect':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'newlyLinkedCount': 1,
                  'totalActiveLinks': 2,
                  'remainingCandidatesCount': 1,
                }),
              );
            case '/api/v1/transfers':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'linkedCount': 2,
                  'markedSingleCount': 1,
                  'candidatesCount': 1,
                  'neutralizedOutflowCents': 120000,
                  'neutralizedInflowCents': 120000,
                  'linkedPairs': const [],
                  'candidates': const [],
                }),
              );
            case '/api/v1/planning/subscriptions':
              expect(req.uri.queryParameters['month'], '2026-03');
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'month': '2026-03',
                  'monthlyTotalCents': 9980,
                  'annualTotalCents': 119760,
                  'activeCount': 2,
                  'priceIncreaseCount': 1,
                  'annualizedIncreaseImpactCents': 14400,
                  'subscriptions': const [],
                  'priceIncreases': const [],
                  'dueCalendar': const [],
                  'ignoredMerchants': const [],
                }),
              );
            case '/api/v1/planning/emergency-reserve':
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'monthlyEssentialBaselineCents': 300000,
                  'monthsAnalyzed': 3,
                  'selectedTargetMonths': 12,
                  'targetCents': 3600000,
                  'currentReserveCents': 1800000,
                  'missingCents': 1800000,
                  'progressPercent': 50.0,
                  'coveredMonths': 6.0,
                  'savingsAccountsBalanceCents': 1800000,
                  'linkedGoalId': 'goal-reserve-srv',
                  'linkedGoalName': 'Reserva Família',
                  'includeSavingsAccounts': false,
                  'monthlyContributionCents': 100000,
                  'suggestedMonthlyCents': 100000,
                  'estimatedMonthsToTarget': 18,
                  'tiers': const [
                    {
                      'months': 12,
                      'label': '12 meses',
                      'recommendedProfile': 'Autônomo',
                      'targetCents': 3600000,
                      'missingCents': 1800000,
                      'progressPercent': 50.0,
                      'isReached': false,
                      'estimatedMonthsToReach': 18,
                    },
                  ],
                }),
              );
            case '/api/v1/irpf/dossier':
              expect(req.uri.queryParameters['year'], '2026');
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode({
                  'year': 2026,
                  'confirmedHealthCents': 85000,
                  'confirmedEducationCents': 120000,
                  'confirmedTotalCents': 205000,
                  'suggestedProbableHealthCents': 0,
                  'suggestedProbableEducationCents': 0,
                  'suggestedProbableTotalCents': 0,
                  'suggestedReviewNeededCents': 0,
                  'excludedCents': 0,
                  'missingReceiptCount': 1,
                  'missingCnpjCount': 0,
                  'educationAnnualCapWarningNote': irpfEducationAnnualCapNote,
                  'confirmedItems': const [],
                  'suggestedProbableItems': const [],
                  'suggestedReviewNeededItems': const [],
                  'excludedItems': const [],
                  'providerGroups': const [],
                }),
              );
            default:
              return const HttpTransportResponse(statusCode: 204, body: '');
          }
        });

        final state = _serverState(transport);
        addTearDown(state.dispose);

        expect(await state.syncFromServer(), isTrue);
        expect(seenCalls, contains('POST /api/v1/transfers/detect'));
        expect(seenCalls, contains('GET /api/v1/transfers'));
        expect(seenCalls, contains('GET /api/v1/planning/subscriptions'));
        expect(seenCalls, contains('GET /api/v1/planning/emergency-reserve'));
        expect(seenCalls, contains('GET /api/v1/irpf/dossier'));

        expect(state.internalTransfersOverview.linkedCount, 2);
        expect(state.internalTransfersOverview.neutralizedOutflowCents, 120000);

        expect(state.subscriptionsRadar.month, '2026-03');
        expect(state.subscriptionsRadar.monthlyTotalCents, 9980);
        expect(state.subscriptionsRadar.activeCount, 2);

        expect(state.emergencyReserveReport.selectedTargetMonths, 12);
        expect(state.emergencyReserveReport.targetCents, 3600000);
        expect(state.emergencyReserveReport.linkedGoalId, 'goal-reserve-srv');
        expect(state.emergencyReserveReport.includeSavingsAccounts, isFalse);
        expect(state.emergencyReserveReport.monthlyContributionCents, 100000);

        expect(state.irpfDossierReport.year, 2026);
        expect(state.irpfDossierReport.confirmedTotalCents, 205000);
        expect(state.irpfDossierReport.confirmedHealthCents, 85000);

        state.setSpendingFilters(month: DateTime(2026, 2));
        expect(state.subscriptionsRadar.month, '2026-02');
        expect(state.subscriptionsRadar.monthlyTotalCents, 0);

        state.setIrpfYear(2025);
        expect(state.irpfDossierReport.year, 2025);
        expect(state.irpfDossierReport.confirmedTotalCents, 0);
      },
    );

    test(
      'keeps local deterministic fallback when module endpoints fail or return empty stubs',
      () async {
        final seenPaths = <String>[];
        final transport404 = _StubTransport((req) async {
          seenPaths.add('${req.method} ${req.uri.path}');
          if (req.uri.path == '/api/v1/sync/changes') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(_baseSyncChangesPayload()),
            );
          }
          if (req.uri.path == '/api/v1/planning/subscriptions' ||
              req.uri.path == '/api/v1/transfers/detect') {
            return const HttpTransportResponse(statusCode: 404, body: '{}');
          }
          if (req.uri.path == '/api/v1/planning/emergency-reserve') {
            return const HttpTransportResponse(statusCode: 500, body: '{}');
          }
          if (req.uri.path == '/api/v1/irpf/dossier') {
            return const HttpTransportResponse(statusCode: 200, body: '{}');
          }
          return const HttpTransportResponse(statusCode: 204, body: '');
        });

        final state = _serverState(transport404);
        addTearDown(state.dispose);

        expect(await state.syncFromServer(), isTrue);
        expect(seenPaths, contains('GET /api/v1/transfers'));
        expect(state.internalTransfersOverview.linkedCount, 0);
        expect(state.subscriptionsRadar.month, '2026-03');
        expect(state.emergencyReserveReport.selectedTargetMonths, 6);
        expect(state.emergencyReserveReport.tiers, hasLength(3));
        expect(state.irpfDossierReport.year, 2026);
        expect(state.irpfDossierReport.suggestedProbableHealthCents, 35000);
      },
    );

    test(
      'hydrates transfers overview even when detect endpoint is unavailable and ignores empty transfers stub',
      () async {
        final transport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/sync/changes') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(_baseSyncChangesPayload()),
            );
          }
          if (req.uri.path == '/api/v1/transfers/detect') {
            return const HttpTransportResponse(statusCode: 404, body: '{}');
          }
          if (req.uri.path == '/api/v1/transfers') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'linkedCount': 1,
                'markedSingleCount': 0,
                'candidatesCount': 0,
                'neutralizedOutflowCents': 50000,
                'neutralizedInflowCents': 50000,
                'linkedPairs': const [],
                'candidates': const [],
              }),
            );
          }
          return const HttpTransportResponse(statusCode: 204, body: '');
        });

        final state = _serverState(transport);
        addTearDown(state.dispose);

        expect(await state.syncFromServer(), isTrue);
        expect(state.internalTransfersOverview.linkedCount, 1);
        expect(state.internalTransfersOverview.neutralizedOutflowCents, 50000);
      },
    );

    test(
      'clears stale IRPF dossier when subsequent sync returns empty valid dossier',
      () async {
        var returnPopulatedDossier = true;
        final transport = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/sync/changes') {
            final payload = _baseSyncChangesPayload();
            payload['transactions'] = const [];
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(payload),
            );
          }
          if (req.uri.path == '/api/v1/irpf/dossier') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'year': 2026,
                'confirmedHealthCents': returnPopulatedDossier ? 85000 : 0,
                'confirmedEducationCents': 0,
                'confirmedTotalCents': returnPopulatedDossier ? 85000 : 0,
                'suggestedProbableHealthCents': 0,
                'suggestedProbableEducationCents': 0,
                'suggestedProbableTotalCents': 0,
                'suggestedReviewNeededCents': 0,
                'excludedCents': 0,
                'missingReceiptCount': 0,
                'missingCnpjCount': 0,
                'educationAnnualCapWarningNote': irpfEducationAnnualCapNote,
                'confirmedItems': const [],
                'suggestedProbableItems': const [],
                'suggestedReviewNeededItems': const [],
                'excludedItems': const [],
                'providerGroups': const [],
              }),
            );
          }
          return const HttpTransportResponse(statusCode: 204, body: '');
        });

        final state = _serverState(transport);
        addTearDown(state.dispose);

        expect(await state.syncFromServer(), isTrue);
        expect(state.irpfDossierReport.confirmedTotalCents, 85000);

        returnPopulatedDossier = false;
        expect(await state.syncFromServer(), isTrue);
        expect(state.irpfDossierReport.confirmedTotalCents, 0);
      },
    );

    test(
      'ignores empty 204/empty-object responses for subscriptions and emergency reserve',
      () async {
        final transportEmpty = _StubTransport((req) async {
          if (req.uri.path == '/api/v1/sync/changes') {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(_baseSyncChangesPayload()),
            );
          }
          return const HttpTransportResponse(statusCode: 204, body: '');
        });

        final state = _serverState(transportEmpty);
        addTearDown(state.dispose);

        expect(await state.syncFromServer(), isTrue);
        expect(state.subscriptionsRadar.month, '2026-03');
        expect(state.emergencyReserveReport.tiers, hasLength(3));
        expect(state.irpfDossierReport.suggestedProbableHealthCents, 35000);
      },
    );
  });

  group('Local vault resilience (#114 follow-up)', () {
    test(
      'initialize absorbs storage read errors in localDevice mode without false lockout',
      () async {
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: _FailingCacheStorage(
              readError: StateError('storage unavailable'),
            ),
            keyStorage: _FailingCacheStorage(
              readError: StateError('key storage unavailable'),
            ),
          ),
          initialMode: AppMode.localDevice,
        );
        addTearDown(state.dispose);

        await state.initialize();
        expect(state.appLock.isLocked, isFalse);
        expect(state.lastPersistenceError, isNotNull);
        expect(state.lastPersistenceError, contains('armazenamento local'));
      },
    );

    test(
      'preserves quota exceeded message on local persistence failure',
      () async {
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: _FailingCacheStorage(
              writeError: StateError('QuotaExceededError: storage quota full'),
            ),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.localDevice,
        );
        addTearDown(state.dispose);

        await state.addLocalBankAccount(
          bankName: 'Banco Aurora',
          accountName: 'Conta Teste',
          kind: AccountKind.checking,
        );
        await state.flushLocalPersistence();

        expect(state.lastPersistenceError, isNotNull);
        expect(state.lastPersistenceError!.toLowerCase(), contains('quota'));
        expect(state.lastMutationError, state.lastPersistenceError);
      },
    );

    test(
      'preserves CacheIntegrityException message verbatim on local persistence failure',
      () async {
        const expectedMsg = 'O cofre local está bloqueado.';
        final state = AppState(
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: _FailingCacheStorage(
              writeError: const CacheIntegrityException(expectedMsg),
            ),
            keyStorage: InMemoryCacheStorage(),
          ),
          initialMode: AppMode.localDevice,
        );
        addTearDown(state.dispose);

        await state.addLocalBankAccount(
          bankName: 'Banco Aurora',
          accountName: 'Conta Teste',
          kind: AccountKind.checking,
        );
        await state.flushLocalPersistence();

        expect(state.lastPersistenceError, expectedMsg);
      },
    );
  });
}
