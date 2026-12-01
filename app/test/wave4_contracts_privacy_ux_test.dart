import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/planning_queries.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/alerts_screen.dart';
import 'package:granapaca/screens/app_shell.dart';
import 'package:granapaca/screens/cash_entry_sheet.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/screens/spending_planning_tab.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/demo_profiles.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';

class _MockTransport implements HttpTransport {
  _MockTransport(this.handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest req)
  handler;

  @override
  bool get isSupported => true;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      handler(request);
}

AuthTokens _sampleTokens() => AuthTokens(
  accessToken: 'tok-wave4',
  refreshToken: 'ref-wave4',
  expiresAt: DateTime(2026, 5, 1),
  sessionId: 'sess-wave4',
  owner: const OwnerSummary(
    id: 'owner-1',
    householdId: 'hh-1',
    email: 'owner@toca.local',
    displayName: 'Bia',
  ),
);

AppState _localState({Dataset? dataset}) => AppState(
  dataset: dataset,
  preferencesStore: InMemoryPreferencesStore(),
  encryptedCache: EncryptedCacheStore(
    storage: InMemoryCacheStorage(),
    keyStorage: InMemoryCacheStorage(),
  ),
  initialMode: AppMode.localDevice,
);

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
  group('CRIT-03: server balance snapshot, cash balance & synced card bills', () {
    test('accountFromJson stores balanceCents in currentBalanceCents without double-counting', () {
      final acct = accountFromJson(const {
        'id': 'acct-1',
        'connectionId': 'bank-1',
        'name': 'Conta Corrente',
        'kind': 'checking',
        'balanceCents': 250000,
      });
      expect(acct.openingBalanceCents, 0);
      expect(acct.currentBalanceCents, 250000);

      final data = Dataset(
        banks: const [Bank('bank-1', 'Banco Aurora')],
        accounts: [acct],
        transactions: [
          Transaction(
            id: 1,
            accountId: 'acct-1',
            date: DateTime(2026, 3, 10),
            description: 'Salário',
            amountCents: 100000,
            kind: TxKind.income,
          ),
        ],
        today: DateTime(2026, 3, 20),
      );
      // Authoritative snapshot (R$ 2.500,00) is NOT added again to +100000.
      expect(accountBalanceCents(data, acct), 250000);
    });

    test('summary includes AccountKind.cash and consumes syncedCardBills', () {
      final data = Dataset(
        banks: const [
          Bank('bank-1', 'Banco Aurora'),
          Bank('cash-wallet-bank', 'Carteira'),
        ],
        accounts: const [
          Account(
            id: 'acct-cc',
            bankId: 'bank-1',
            name: 'CC',
            kind: AccountKind.checking,
            currentBalanceCents: 100000,
          ),
          Account(
            id: 'acct-card',
            bankId: 'bank-1',
            name: 'Cartão',
            kind: AccountKind.creditCard,
            closingDay: 25,
            dueDay: 5,
          ),
          Account(
            id: 'cash-wallet',
            bankId: 'cash-wallet-bank',
            name: 'Carteira',
            kind: AccountKind.cash,
            openingBalanceCents: 20000,
          ),
        ],
        transactions: [
          Transaction(
            id: 1,
            accountId: 'cash-wallet',
            date: DateTime(2026, 3, 5),
            description: 'Feira',
            amountCents: -5000,
            kind: TxKind.expense,
          ),
          Transaction(
            id: 2,
            accountId: 'acct-card',
            date: DateTime(2026, 3, 8),
            description: 'Mercado',
            amountCents: -30000,
            kind: TxKind.expense,
          ),
        ],
        today: DateTime(2026, 3, 20),
      );

      final serverBills = [
        CardBill(
          accountId: 'acct-card',
          year: 2026,
          month: 3,
          closingDate: DateTime(2026, 3, 25),
          dueDate: DateTime(2026, 4, 5),
          totalCents: 45500,
          isOpen: true,
          purchases: const [],
        ),
      ];

      final s = summary(data, DateTime(2026, 3), syncedCardBills: serverBills);
      // 100000 (checking) + 15000 (cash: 20000 - 5000) = 115000
      expect(s.balanceCents, 115000);
      // Uses server open bill total (45500), not local sum (30000).
      expect(s.cardBillCents, 45500);

      final bills = cardBills(
        data,
        'acct-card',
        syncedCardBills: serverBills,
      );
      expect(bills, hasLength(1));
      expect(bills.single.totalCents, 45500);
      expect(bills.single.purchases, hasLength(1));
      expect(bills.single.purchases.single.description, 'Mercado');
    });
  });

  group('CRIT-04 & UX-M01: bulk adjustment UUID reconciliation, tag undo & clear fields', () {
    test('reconciles BulkAdjustmentsResponse UUIDs and undoes tags via PUT /tags', () async {
      const txUuid = '11111111-1111-4111-8111-111111111111';
      const bulkAdjUuid = '22222222-2222-4222-8222-222222222222';
      final calls = <String>[];
      List<dynamic>? lastPutTags;
      Map<String, dynamic>? lastClearBody;

      final transport = _MockTransport((req) async {
        calls.add('${req.method} ${req.uri.path}');
        if (req.method == 'GET' && req.uri.path == '/api/v1/sync/changes') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'nextCursor': 'cur-1',
              'serverTime': '2026-03-28T12:00:00Z',
              'isFullSync': true,
              'connections': [
                {
                  'id': 'conn-1',
                  'institutionName': 'Banco Aurora',
                  'brandColor': '#A84C19',
                  'status': 'up_to_date',
                },
              ],
              'accounts': [
                {
                  'id': 'acct-1',
                  'connectionId': 'conn-1',
                  'name': 'CC',
                  'kind': 'checking',
                  'balanceCents': 50000,
                },
              ],
              'transactions': [
                {
                  'id': txUuid,
                  'accountId': 'acct-1',
                  'occurredOn': '2026-03-20',
                  'originalDescription': 'PADARIA ORIGINAL',
                  'description': 'Padaria Editada',
                  'amountCents': -2500,
                  'kind': 'expense',
                  'classifiedCategory': 'food',
                  'category': 'food',
                  'tags': ['manha'],
                },
              ],
              'removedTransactionIds': const [],
              'adjustments': const [],
              'rules': const [],
              'alerts': const [],
            }),
          );
        }
        if (req.method == 'POST' &&
            req.uri.path == '/api/v1/transactions/bulk-adjustments') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'updatedCount': 1,
              'adjustmentsInserted': 1,
              'adjustments': [
                {
                  'id': bulkAdjUuid,
                  'transactionId': txUuid,
                  'fieldName': 'category',
                  'oldValue': 'food',
                  'newValue': 'leisure',
                  'reason': 'Correção em lote',
                  'createdAt': '2026-03-28T12:01:00Z',
                },
              ],
            }),
          );
        }
        if (req.method == 'POST' &&
            req.uri.path ==
                '/api/v1/transactions/$txUuid/adjustments/$bulkAdjUuid/undo') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'adjustment': {
                'id': '33333333-3333-4333-8333-333333333333',
                'transactionId': txUuid,
                'fieldName': 'category',
                'oldValue': 'leisure',
                'newValue': 'food',
                'undoesId': bulkAdjUuid,
                'createdAt': '2026-03-28T12:02:00Z',
              },
            }),
          );
        }
        if (req.method == 'PUT' &&
            req.uri.path == '/api/v1/transactions/$txUuid/tags') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          lastPutTags = body['tags'] as List<dynamic>;
          return const HttpTransportResponse(statusCode: 200, body: '{}');
        }
        if (req.method == 'POST' &&
            req.uri.path == '/api/v1/transactions/$txUuid/adjustments') {
          lastClearBody = jsonDecode(req.body!) as Map<String, dynamic>;
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({'appliedAdjustments': const []}),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final state = _serverState(transport);
      addTearDown(state.dispose);

      expect(await state.syncFromServer(), isTrue);
      final txId = stableTransactionId(txUuid);
      // Immutable originalDescription preserved from sync payload (UX-H02).
      expect(state.originalDataset.transactions.single.description, 'PADARIA ORIGINAL');

      // Bulk adjustment -> optimistic adj-1 replaced by bulkAdjUuid
      state.applyBulkAdjustments(
        txIds: {txId},
        category: SpendingCategory.leisure,
        changeCategory: true,
      );
      await state.flushPendingMutations();
      expect(state.adjustments.any((a) => a.id == bulkAdjUuid), isTrue);

      // Immediate undo uses canonical bulkAdjUuid
      state.undoAdjustment(bulkAdjUuid);
      await state.flushPendingMutations();
      expect(
        calls,
        contains(
          'POST /api/v1/transactions/$txUuid/adjustments/$bulkAdjUuid/undo',
        ),
      );

      // Tag change + tag undo calls PUT /tags with restored tags (never /undo)
      final tagAdjs = state.adjustTransaction(
        txId: txId,
        tags: const ['manha', 'cafe'],
        changeTags: true,
      );
      await state.flushPendingMutations();
      expect(lastPutTags, ['manha', 'cafe']);

      state.undoAdjustment(tagAdjs.single.id);
      await state.flushPendingMutations();
      expect(lastPutTags, ['manha']);
      expect(
        calls.where((c) => c.contains('/adjustments/${tagAdjs.single.id}/undo')),
        isEmpty,
      );

      // Clearing category & essentiality sends clearCategory/clearEssentiality
      state.adjustTransaction(
        txId: txId,
        category: null,
        changeCategory: true,
      );
      await state.flushPendingMutations();
      expect(lastClearBody?['clearCategory'], isTrue);
    });
  });

  group('UX-H01 & APP-L02: server backup schema parsing and strict validation', () {
    test('parseBackupJson parses server ExportBackupResponse schemaVersion 1.0', () {
      const txUuid = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      final serverBackup = jsonEncode({
        'schemaVersion': '1.0',
        'exportedAt': '2026-03-28T15:00:00Z',
        'householdId': 'hh-1',
        'connections': [
          {
            'id': 'conn-1',
            'institutionName': 'Banco Aurora',
            'brandColor': '#A84C19',
            'status': 'up_to_date',
          },
        ],
        'accounts': [
          {
            'id': 'acct-card',
            'connectionId': 'conn-1',
            'name': 'Cartão Aurora',
            'kind': 'credit_card',
            'openingBalanceCents': 0,
            'currentBalanceCents': -15000,
          },
        ],
        'transactions': [
          {
            'id': txUuid,
            'accountId': 'acct-card',
            'original': {
              'occurredOn': '2026-03-18',
              'description': 'SUPERMERCADO ORIGINAL',
              'amountCents': -10000,
              'paymentMethod': 'credit',
            },
            'effective': {
              'description': 'Mercado Semanal',
              'kind': 'expense',
              'category': 'food',
              'essentiality': 'essential',
              'paymentMethod': 'credit',
              'isAtypical': false,
            },
            'classification': {
              'category': 'food',
              'essentiality': 'essential',
            },
            'tags': ['feira'],
            'splits': [
              {
                'id': 'sp-1',
                'description': 'Alimentos',
                'amountCents': 7000,
                'category': 'food',
              },
              {
                'id': 'sp-2',
                'description': 'Limpeza',
                'amountCents': 3000,
                'category': 'housing',
              },
            ],
          },
        ],
        'adjustments': [
          {
            'id': 'adj-srv-1',
            'transactionId': txUuid,
            'fieldName': 'description',
            'oldValue': 'SUPERMERCADO ORIGINAL',
            'newValue': 'Mercado Semanal',
            'createdAt': '2026-03-19T10:00:00Z',
          },
        ],
        'budgets': [
          {
            'id': 'b-1',
            'category': 'food',
            'monthLimitCents': 120000,
            'alertThresholdPercent': 80,
          },
        ],
        'goals': [
          {
            'id': 'g-1',
            'name': 'Reserva',
            'targetCents': 500000,
            'currentCents': 150000,
          },
        ],
        'alertRules': [
          {
            'id': 'ar-1',
            'expression': 'delivery > R\$ 300',
            'merchantKeyword': 'delivery',
            'limitCents': 30000,
            'isActive': true,
          },
        ],
        'receiptsConsent': {
          'hasDecided': true,
          'itemAnalysisAccepted': true,
          'dietaryNotesAccepted': false,
        },
      });

      final parsed = parseBackupJson(serverBackup);
      expect(parsed.banks.single.name, 'Banco Aurora');
      expect(parsed.accounts.single.kind, AccountKind.creditCard);
      expect(parsed.accounts.single.currentBalanceCents, -15000);
      expect(parsed.transactions.single.description, 'SUPERMERCADO ORIGINAL');
      expect(parsed.transactions.single.tags, ['feira']);
      expect(parsed.transactions.single.splits, hasLength(2));
      expect(parsed.adjustments.single.newValue, 'Mercado Semanal');
      expect(parsed.budgets.single.limitCents, 120000);
      expect(parsed.budgets.single.alertThreshold, closeTo(0.8, 1e-6));
      expect(parsed.goals.single.name, 'Reserva');
      expect(parsed.alertRules.single.thresholdCents, 30000);
      expect(parsed.receiptConsentAccepted, isTrue);
    });

    test('parseBackupJson rejects duplicate IDs, overflow values, and invalid budgets/goals', () {
      expect(
        () => parseBackupJson(
          jsonEncode({
            'version': 1,
            'app': 'GranaPaCa',
            'transactions': [
              {
                'id': 1,
                'accountId': 'a1',
                'date': '2026-03-01',
                'description': 'A',
                'amountCents': -100,
                'kind': 'expense',
              },
              {
                'id': 1,
                'accountId': 'a1',
                'date': '2026-03-02',
                'description': 'B',
                'amountCents': -200,
                'kind': 'expense',
              },
            ],
          }),
        ),
        throwsFormatException,
      );

      expect(
        () => parseBackupJson(
          jsonEncode({
            'version': 1,
            'app': 'GranaPaCa',
            'transactions': const [],
            'budgets': [
              {
                'id': 'b1',
                'category': 'food',
                'limitCents': 0,
                'alertThreshold': 0.8,
              },
            ],
          }),
        ),
        throwsFormatException,
      );

      expect(
        () => parseBackupJson(
          jsonEncode({
            'version': 1,
            'app': 'GranaPaCa',
            'transactions': const [],
            'goals': [
              {
                'id': 'g1',
                'name': 'Bad',
                'targetCents': 10000,
                'currentCents': -50,
              },
            ],
          }),
        ),
        throwsFormatException,
      );
    });
  });

  group('UX-H02, UX-H03, UX-H04 & APP-M05: pagination, hydration, endpoints & orphans', () {
    test('paginates hasMore deltas, deletes removedRuleIds, hydrates modules, and handles orphans', () async {
      var syncPage = 0;
      final calls = <String>[];
      const goalUuid = '44444444-4444-4444-8444-444444444444';
      const alertRuleUuid = '55555555-5555-4555-8555-555555555555';
      const serverAlertUuid = '66666666-6666-4666-8666-666666666666';

      final transport = _MockTransport((req) async {
        calls.add('${req.method} ${req.uri.path}');
        if (req.method == 'GET' && req.uri.path == '/api/v1/sync/changes') {
          syncPage++;
          if (syncPage == 1) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'nextCursor': 'page-1',
                'hasMore': true,
                'serverTime': '2026-03-28T10:00:00Z',
                'isFullSync': true,
                'connections': const [],
                'accounts': const [],
                'transactions': [
                  {
                    'id': 'tx-orphan-1',
                    'accountId': 'missing-acct-id',
                    'occurredOn': '2026-03-10',
                    'originalDescription': 'Compra Orfa',
                    'amountCents': -4000,
                    'kind': 'expense',
                  },
                ],
                'rules': [
                  {
                    'id': 'rule-keep',
                    'merchantKey': 'cafe',
                    'name': 'Cafe',
                    'explanation': 'Manter',
                    'category': 'food',
                    'isActive': true,
                  },
                  {
                    'id': 'rule-drop',
                    'merchantKey': 'loja',
                    'name': 'Loja',
                    'explanation': 'Remover',
                    'category': 'shopping',
                    'isActive': true,
                  },
                ],
                'alerts': [
                  {
                    'id': serverAlertUuid,
                    'title': 'Fatura em breve',
                    'message': 'Sua fatura de R\$ 450,00 vence amanhã.',
                    'actionTarget': 'connections',
                    'isRead': false,
                  },
                ],
              }),
            );
          }
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'nextCursor': 'page-2',
              'hasMore': false,
              'serverTime': '2026-03-28T10:05:00Z',
              'isFullSync': false,
              'removedRuleIds': ['rule-drop'],
              'transactions': const [],
            }),
          );
        }
        if (req.method == 'GET' && req.uri.path == '/api/v1/planning/overview') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'budgets': [
                {
                  'id': 'b-hydrated',
                  'category': 'food',
                  'monthLimitCents': 90000,
                  'alertThresholdPercent': 75,
                },
              ],
              'goals': [
                {
                  'id': goalUuid,
                  'name': 'Viagem',
                  'targetCents': 300000,
                  'currentCents': 50000,
                },
              ],
              'alertRules': [
                {
                  'id': alertRuleUuid,
                  'expression': 'delivery > R\$ 250',
                  'merchantKeyword': 'delivery',
                  'limitCents': 25000,
                  'isActive': true,
                },
              ],
            }),
          );
        }
        if (req.method == 'GET' && req.uri.path == '/api/v1/receipts/consent') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'hasDecided': true,
              'itemAnalysisAccepted': true,
              'dietaryNotesAccepted': false,
            }),
          );
        }
        if (req.method == 'GET' && req.uri.path == '/api/v1/assistant/provider') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'provider': 'groq',
              'model': 'llama-3.3-70b-versatile',
              'baseUrl': 'https://api.groq.com/openai/v1/',
              'hasApiKey': true,
              'privacyConsentAccepted': true,
            }),
          );
        }
        if (req.method == 'GET' && req.uri.path == '/api/v1/assistant/presets') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'provider': 'groq',
                  'displayName': 'Groq',
                  'description': 'Rápido',
                  'costTier': 'free',
                  'costLabel': 'Grátis',
                  'recommendedModel': 'llama-3.3-70b-versatile',
                },
              ],
            }),
          );
        }
        if (req.method == 'GET' && req.uri.path == '/api/v1/assistant/history') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'items': [
                {
                  'id': 'msg-1',
                  'role': 'user',
                  'content': 'Quanto gastei?',
                  'createdAt': '2026-03-28T09:00:00Z',
                },
                {
                  'id': 'msg-2',
                  'role': 'assistant',
                  'content': 'Você gastou R\$ 40,00.',
                  'createdAt': '2026-03-28T09:00:05Z',
                },
              ],
            }),
          );
        }
        if (req.method == 'PATCH' &&
            req.uri.path == '/api/v1/planning/alert-rules/$alertRuleUuid') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': alertRuleUuid,
              'expression': 'delivery > R\$ 250',
              'merchantKeyword': 'delivery',
              'limitCents': 25000,
              'isActive': false,
            }),
          );
        }
        if (req.method == 'POST' &&
            req.uri.path == '/api/v1/alerts/$serverAlertUuid/read') {
          return const HttpTransportResponse(statusCode: 204, body: '');
        }
        if (req.method == 'PUT' && req.uri.path == '/api/v1/profiles') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          final accepted = (body['acceptedRuleIds'] as List<dynamic>? ?? const [])
              .cast<String>();
          if (accepted.isEmpty) {
            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode({
                'savedRules': const [],
                'savedRuleCount': 0,
                'reclassifiedCount': 0,
              }),
            );
          }
          expect(body['occupations'], contains('desenvolvedor'));
          expect(body['homeTraits'], contains('casa-familia'));
          expect(body['transportModes'], contains('transporte-carro-moto'));
          expect(
            accepted,
            containsAll([
              'dev-internet-estavel',
              'dev-ferramentas-nuvem',
              'dev-equipamento-escritorio',
              'dev-educacao-tecnica',
              'family-mercado-mensal',
              'family-moradia-compartilhada',
              'vehicle-combustivel',
              'vehicle-manutencao-seguro',
            ]),
          );
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'savedRules': [
                {
                  'id': '77777777-7777-4777-8777-777777777777',
                  'layer': 'profile',
                  'name': 'Internet de trabalho',
                  'explanation': 'Essencial',
                  'matchMerchantNormalized': 'internet fibra',
                  'essentiality': 'essential',
                  'isActive': true,
                },
              ],
              'savedRuleCount': 1,
              'reclassifiedCount': 0,
            }),
          );
        }
        if (req.method == 'POST' && req.uri.path == '/api/v1/account/purge') {
          return const HttpTransportResponse(statusCode: 204, body: '');
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final state = _serverState(transport);
      addTearDown(state.dispose);

      expect(await state.syncFromServer(), isTrue);
      expect(syncPage, 2);
      expect(state.syncCursor, 'page-2');
      // Orphaned account synthesized safely (APP-M05)
      expect(
        state.originalDataset.account('missing-acct-id').id,
        'missing-acct-id',
      );
      // removedRuleIds applied (UX-H02)
      expect(state.rules.map((r) => r.id), ['rule-keep']);
      // Hydrated modules (UX-H03)
      expect(state.budgets.single.id, 'b-hydrated');
      expect(state.goals.single.id, goalUuid);
      expect(state.spendingAlertRules.single.id, alertRuleUuid);
      expect(state.receiptConsentAccepted, isTrue);
      expect(state.aiProviderConfig.provider, AiProviderKind.groq);
      expect(state.aiProviderConfig.privacyConsentAccepted, isTrue);
      expect(state.aiProviderPresets, hasLength(1));
      expect(state.assistantMessages, hasLength(2));

      // Toggle spending alert rule persists via PATCH
      state.toggleSpendingAlertRule(alertRuleUuid, false);
      await state.flushPendingMutations();
      expect(state.spendingAlertRules.single.isActive, isFalse);
      expect(
        calls,
        contains('PATCH /api/v1/planning/alert-rules/$alertRuleUuid'),
      );

      // Mark alert read persists via POST /alerts/{id}/read
      state.markAlertRead(serverAlertUuid);
      await state.flushPendingMutations();
      expect(calls, contains('POST /api/v1/alerts/$serverAlertUuid/read'));

      // Profile rules persist via PUT /api/v1/profiles with backend slug & YAML template IDs
      const answers = ProfileAnswers(
        occupations: {ProfileOccupation.developer},
        homeTraits: {HomeTrait.withFamily},
        transportModes: {TransportMode.carOrMotorcycle},
      );
      state.applyProfileRules(answers, buildRulesFromProfile(answers));
      await state.flushPendingMutations();
      expect(calls, contains('PUT /api/v1/profiles'));
      expect(
        state.rules.any((r) => r.id == '77777777-7777-4777-8777-777777777777'),
        isTrue,
      );

      // Unchecking all profile rules reconciles empty savedRules cleanly
      state.applyProfileRules(answers, const []);
      await state.flushPendingMutations();
      expect(
        state.rules.where((r) => r.layer == RuleLayer.profile),
        isEmpty,
      );

      // Account purge wipes session & local data
      await state.purgeAccount(
        password: 'StrongPassword!123',
        totpCode: '123456',
        confirmationText: 'APAGAR TUDO',
      );
      expect(calls, contains('POST /api/v1/account/purge'));
      expect(state.isAuthenticated, isFalse);
      expect(state.originalDataset.transactions, isEmpty);
    });

    test('resolves optimistic local IDs to server UUIDs inside queued mutations (UX-H04)', () async {
      const createdGoalUuid = '88888888-8888-4888-8888-888888888888';
      final calls = <String>[];

      final transport = _MockTransport((req) async {
        calls.add('${req.method} ${req.uri.path}');
        if (req.method == 'POST' && req.uri.path == '/api/v1/planning/goals') {
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode({
              'id': createdGoalUuid,
              'name': 'Férias',
              'targetCents': 200000,
              'currentCents': 0,
            }),
          );
        }
        if (req.method == 'PATCH' &&
            req.uri.path == '/api/v1/planning/goals/$createdGoalUuid') {
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'id': createdGoalUuid,
              'name': 'Férias',
              'targetCents': 200000,
              'currentCents': 25000,
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final state = _serverState(transport);
      addTearDown(state.dispose);

      // User adds goal and IMMEDIATELY contributes using optimistic local ID
      // before POST /goals finishes.
      final optimistic = state.addGoal(name: 'Férias', targetCents: 200000)!;
      state.contributeToGoal(optimistic.id, 25000);
      await state.flushPendingMutations();

      expect(calls, [
        'POST /api/v1/planning/goals',
        'PATCH /api/v1/planning/goals/$createdGoalUuid',
      ]);
      expect(state.goals.single.currentCents, 25000);
    });

    test('maps HomeTrait.hasPets and TransportMode.bikeOrWalk + rideshare to real YAML template IDs', () async {
      List<String>? capturedAccepted;
      final transport = _MockTransport((req) async {
        if (req.method == 'PUT' && req.uri.path == '/api/v1/profiles') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          capturedAccepted =
              (body['acceptedRuleIds'] as List<dynamic>? ?? const [])
                  .cast<String>();
          return HttpTransportResponse(
            statusCode: 200,
            body: jsonEncode({
              'savedRules': const [],
              'savedRuleCount': 0,
              'reclassifiedCount': 0,
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 404, body: '{}');
      });

      final state = _serverState(transport);
      addTearDown(state.dispose);

      // Even when rideshare deduplicates profile-bike-rideshare by merchantKey,
      // profile-pets-care and profile-bike-gym still map every YAML template ID!
      const answers = ProfileAnswers(
        homeTraits: {HomeTrait.hasPets},
        transportModes: {TransportMode.bikeOrWalk, TransportMode.rideshare},
      );
      state.applyProfileRules(answers, buildRulesFromProfile(answers));
      await state.flushPendingMutations();

      expect(
        capturedAccepted,
        containsAll([
          'pets-racao-petshop',
          'pets-veterinario',
          'pets-banho-tosa',
          'active-manutencao-bike',
          'active-calcados-equipamentos',
          'active-transporte-alternativo',
          'ridehail-corridas-rotina',
          'ridehail-assinatura-desconto',
        ]),
      );
    });

    test('validateAiProviderBaseUrl allows Docker single-label service hostnames (UX-M01)', () {
      final uri = GranaPaCaApiClient.validateAiProviderBaseUrl(
        provider: AiProviderKind.ollama,
        rawUrl: 'http://llm:11434/v1',
      );
      expect(uri.host, 'llm');

      expect(
        () => GranaPaCaApiClient.validateAiProviderBaseUrl(
          provider: AiProviderKind.ollama,
          rawUrl: 'http://instance-data/latest/meta-data',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(
        () => GranaPaCaApiClient.validateAiProviderBaseUrl(
          provider: AiProviderKind.ollama,
          rawUrl: 'http://instance-data./latest/meta-data',
        ),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('APP-M04 & APP-M05: hardened OFX/CSV/NFC-e parsers, dedupe & cache orphans', () {
    test('OFX treats dot strictly as decimal (-1.500 -> -150 cents), skips missing DTPOSTED, and deduplicates FITID', () {
      const ofx = '''
OFXHEADER:100
<OFX>
<STMTTRN>
<DTPOSTED>20260315120000
<TRNAMT>-1.500
<FITID>FIT-001
<MEMO>Tarifa bancaria
</STMTTRN>
<STMTTRN>
<TRNAMT>-99.00
<FITID>FIT-NO-DATE
<MEMO>Sem data
</STMTTRN>
</OFX>
''';
      final parsed = parseStatementImport(ofx, accountId: 'cash-wallet');
      expect(parsed, hasLength(1));
      expect(parsed.single.amountCents, -150);
      expect(parsed.single.externalFitId, 'FIT-001');

      final state = _localState();
      addTearDown(state.dispose);
      expect(state.importStatementTransactions(parsed), 1);
      // Re-importing same FITID inserts 0 duplicates!
      expect(state.importStatementTransactions(parsed), 0);
    });

    test('CSV handles semicolons and <STMTTRN> inside double-quoted descriptions', () {
      const csv =
          'Data,Descricao,Valor\n'
          '2026-03-10,"Padaria; Centro <STMTTRN>",-18.50\n';
      expect(looksLikeOfx(csv), isFalse);
      expect(looksLikeOfx('<OFX><STMTTRN></STMTTRN></OFX>'), isTrue);
      final parsed = parseStatementImport(csv, accountId: 'acct-1');
      expect(parsed, hasLength(1));
      expect(parsed.single.description, 'Padaria; Centro <STMTTRN>');
      expect(parsed.single.amountCents, -1850);
    });

    test('parseNfceInput enforces max XML size and max <det> count', () {
      final huge = '<NFe>${'a' * (2 * 1024 * 1024 + 10)}</NFe>';
      expect(() => parseNfceInput(huge), throwsFormatException);

      final buf = StringBuffer('<NFe>');
      for (var i = 0; i < 1005; i++) {
        buf.write('<det nItem="$i"><prod><xProd>Item $i</xProd><vProd>1.00</vProd></prod></det>');
      }
      buf.write('</NFe>');
      expect(() => parseNfceInput(buf.toString()), throwsFormatException);
    });

    test('CachedSnapshot.toDataset synthesizes missing bank/account placeholders', () {
      final snap = CachedSnapshot(
        serverUrl: 'https://toca.local',
        lastSyncedAt: DateTime(2026, 3, 28),
        banks: const [],
        accounts: const [],
        transactions: [
          Transaction(
            id: 42,
            accountId: 'orphan-acct',
            date: DateTime(2026, 3, 20),
            description: 'Sem conta',
            amountCents: -1000,
            kind: TxKind.expense,
          ),
        ],
      );
      final ds = snap.toDataset();
      expect(ds.account('orphan-acct').id, 'orphan-acct');
      expect(ds.bank(ds.account('orphan-acct').bankId).id, isNotEmpty);
    });
  });

  group('UX-H05..H10, UX-M02..M04 & UX-L01: privacy masking, tokens & UI surfaces', () {
    test('taxonomy label, motion tokens, and maskCurrencyText match design system', () {
      expect(SpendingCategory.services.label, 'Assinaturas e serviços');
      expect(GranaMotion.standard, const Duration(milliseconds: 300));
      expect(
        GranaTokens.dark.uncategorizedColor,
        isNot(GranaTokens.light.uncategorizedColor),
      );

      expect(
        maskCurrencyText('Gastei R\$ 1.234,56 e R\$ 300 (72% do limite)', true),
        r'Gastei R$ ••• e R$ ••• (72% do limite)',
      );
      expect(
        maskCurrencyText('Transferência de 500 reais e R\$ -120,00', true),
        r'Transferência de R$ ••• e R$ •••',
      );
      expect(
        maskedSemanticsLabel('Alerta: R\$ 300', true),
        'Alerta: valor oculto',
      );
    });

    testWidgets('AlertsScreen hides currency when hideValues=true and renders empty state', (tester) async {
      final state = _localState();
      addTearDown(state.dispose);
      state.setHideValues(true);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const AlertsScreen(),
          ),
        ),
      );
      expect(find.text('Nenhum alerta por enquanto'), findsOneWidget);

      // Add a spending alert rule that triggers an alert containing R$ value
      await state.addCashTransaction(
        description: 'Delivery Burger',
        amountCents: 45000,
        date: DateTime(state.spendingMonth.year, state.spendingMonth.month, 10),
      );
      state.addSpendingAlertRuleFromText(
        'me avise quando delivery passar de R\$ 300',
      );
      await tester.pumpAndSettle();

      expect(state.alerts, hasLength(1));
      expect(find.textContaining(r'R$ •••'), findsWidgets);
      expect(find.textContaining('300'), findsNothing);
      expect(find.textContaining('450'), findsNothing);
    });

    testWidgets('SpendingPlanningTab hides R\$ and bare thresholds while keeping % visible and accessible', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final semanticsHandle = tester.ensureSemantics();
      try {
        final state = _localState();
        addTearDown(state.dispose);
        await state.addCashTransaction(
          description: 'Delivery Pizza',
          amountCents: 23750,
          date: DateTime(state.spendingMonth.year, state.spendingMonth.month, 10),
        );
        // Rule written WITHOUT "R$" or "reais" (and distinct from static hint "300")
        // must still be masked cleanly!
        state.addSpendingAlertRuleFromText(
          'me avise quando delivery passar de 475',
        );
        state.setHideValues(true);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              theme: granaLightTheme(),
              home: const Scaffold(body: SpendingPlanningTab()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final alertCard = find.byKey(const Key('planning_alert_rules_card'));
        await tester.ensureVisible(alertCard);
        await tester.pumpAndSettle();

        expect(find.textContaining('50% do limite'), findsOneWidget);
        expect(find.textContaining('475'), findsNothing);
        expect(
          maskAlertExpression('me avise quando delivery passar de 475', true),
          r'me avise quando delivery passar de R$ •••',
        );
        expect(
          maskedAlertSemanticsLabel(
            'me avise quando delivery passar de 475',
            true,
          ),
          'me avise quando delivery passar de valor oculto',
        );
        expect(
          find.bySemanticsLabel(RegExp(r'Ativar alerta .*valor oculto')),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(RegExp(r'\bnull\b')), findsNothing);
      } finally {
        semanticsHandle.dispose();
      }
    });

    testWidgets('ReceiptsExportScreen hides export preview when hideValues=true, resets reveal on CSV, and supports >20th target tx', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final txs = [
        for (var i = 1; i <= 25; i++)
          Transaction(
            id: i,
            accountId: 'a1',
            date: DateTime(2026, 3, (i % 28) + 1),
            description: 'Gasto $i',
            amountCents: -1000 * i,
            kind: TxKind.expense,
            category: SpendingCategory.food,
          ),
      ];
      final ds = Dataset(
        banks: const [Bank('b1', 'Banco Teste')],
        accounts: const [
          Account(
            id: 'a1',
            bankId: 'b1',
            name: 'CC',
            kind: AccountKind.checking,
          ),
        ],
        transactions: txs,
        today: DateTime(2026, 3, 28),
      );
      final state = _localState(dataset: ds);
      addTearDown(state.dispose);
      state.setHideValues(true);

      // Select oldest transaction (#25 in newest-first order, beyond take(20))
      final oldestId = state.effectiveTransactions.last.id;
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: ReceiptsExportScreen(targetTransactionId: oldestId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final jsonBtn = find.byKey(const Key('export_json_button'));
      await tester.ensureVisible(jsonBtn);
      await tester.pumpAndSettle();
      await tester.tap(jsonBtn);
      await tester.pumpAndSettle();

      // Export preview must NOT leak raw JSON when hideValues == true
      expect(find.byKey(const Key('export_preview_hidden_notice')), findsOneWidget);
      expect(find.byKey(const Key('export_preview_text')), findsNothing);

      // Reveal temporarily, then generate CSV -> reveal flag must reset to false!
      final revealBtn = find.byKey(const Key('export_preview_reveal_button'));
      await tester.ensureVisible(revealBtn);
      await tester.pumpAndSettle();
      await tester.tap(revealBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export_preview_text')), findsOneWidget);

      final csvBtn = find.byKey(const Key('export_csv_button'));
      await tester.ensureVisible(csvBtn);
      await tester.pumpAndSettle();
      await tester.tap(csvBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export_preview_hidden_notice')), findsOneWidget);
      expect(find.byKey(const Key('export_preview_text')), findsNothing);
    });

    testWidgets('CashEntrySheet surfaces ApiException error without crashing', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final transport = _MockTransport((req) async {
        return HttpTransportResponse(
          statusCode: 400,
          body: jsonEncode({'detail': 'Valor inválido informado.'}),
        );
      });
      final state = _serverState(transport);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const Scaffold(body: CashEntrySheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('cash_amount_field')), '25,00');
      await tester.enterText(
        find.byKey(const Key('cash_description_field')),
        'Café',
      );
      final saveBtn = find.byKey(const Key('cash_save_button'));
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Valor inválido informado.'), findsOneWidget);
    });

    testWidgets('AppShell surfaces and dismisses lastMutationError banner', (tester) async {
      final transport = _MockTransport((req) async {
        return HttpTransportResponse(
          statusCode: 500,
          body: jsonEncode({'detail': 'Erro ao salvar no servidor.'}),
        );
      });
      final state = _serverState(transport);
      addTearDown(state.dispose);

      await tester.pumpWidget(
        AppScope(
          state: state,
          child: MaterialApp(
            theme: granaLightTheme(),
            home: const AppShell(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      state.upsertBudget(category: SpendingCategory.food, limitCents: 50000);
      await state.flushPendingMutations();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shell_mutation_error_banner')), findsOneWidget);
      expect(find.text('Erro ao salvar no servidor.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('shell_mutation_error_dismiss')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shell_mutation_error_banner')), findsNothing);
    });
  });
}
