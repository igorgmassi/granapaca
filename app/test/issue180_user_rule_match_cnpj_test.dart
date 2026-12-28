import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/planning_pacoca_engine.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';

class _FakeTransport extends HttpTransport {
  _FakeTransport(this._handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  _handler;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      _handler(request);
}

void main() {
  group('Issue #180 UserRule.matchCnpj support', () {
    test('userRuleFromJson and userRuleToJson normalize matchCnpj, keep legacy rules clean and support copyWith clear', () {
      final cnpjOnly = userRuleFromJson({
        'id': 'rule-cnpj-1',
        'matchCnpj': '00.000.000/0001-91',
        'matchMerchantNormalized': null,
        'name': 'Regra CNPJ Exemplo',
        'explanation': 'Criada por CNPJ',
        'category': 'health',
        'essentiality': 'essential',
        'isActive': true,
        'layer': 'user',
      });

      expect(cnpjOnly.merchantKey, '');
      expect(cnpjOnly.matchCnpj, '00000000000191');
      final encoded = userRuleToJson(cnpjOnly);
      expect(encoded['matchCnpj'], '00000000000191');
      expect(encoded['merchantKey'], '');

      const inMemoryFormatted = UserRule(
        id: 'rule-fmt',
        merchantKey: '',
        matchCnpj: '00.000.000/0001-91',
        name: 'Formatada',
        explanation: 'Teste',
      );
      expect(userRuleToJson(inMemoryFormatted)['matchCnpj'], '00000000000191');

      const inMemoryInvalid = UserRule(
        id: 'rule-bad',
        merchantKey: 'padaria',
        matchCnpj: '123',
        name: 'Inválida',
        explanation: 'Teste',
      );
      expect(userRuleToJson(inMemoryInvalid).containsKey('matchCnpj'), isFalse);

      final cleared = cnpjOnly.copyWith(clearMatchCnpj: true);
      expect(cleared.matchCnpj, isNull);

      final nonStringCnpj = userRuleFromJson({
        'id': 'rule-int',
        'merchantKey': 'cafe',
        'matchCnpj': 12345,
        'name': 'Cafe',
        'explanation': 'Legada',
      });
      expect(nonStringCnpj.matchCnpj, isNull);

      final legacy = userRuleFromJson({
        'id': 'rule-legacy-1',
        'merchantKey': 'padaria exemplo',
        'name': 'Padaria',
        'explanation': 'Legada',
        'category': 'food',
        'isActive': true,
        'layer': 'user',
      });
      expect(legacy.matchCnpj, isNull);
      expect(userRuleToJson(legacy).containsKey('matchCnpj'), isFalse);
    });

    test('resolveEffectiveTransactions matches formatted CNPJ rules offline and respects manual > user > profile precedence', () {
      const profileRule = UserRule(
        id: 'rule-profile',
        merchantKey: '',
        matchCnpj: '00.000.000/0001-91',
        name: 'Perfil CNPJ',
        explanation: 'Regra perfil',
        category: SpendingCategory.food,
        essentiality: Essentiality.flexible,
        layer: RuleLayer.profile,
      );
      const userRule = UserRule(
        id: 'rule-user',
        merchantKey: '',
        matchCnpj: '00.000.000/0001-91',
        name: 'Usuário CNPJ',
        explanation: 'Regra usuário',
        category: SpendingCategory.health,
        essentiality: Essentiality.essential,
      );
      final txs = [
        Transaction(
          id: 1,
          accountId: 'acc-1',
          date: DateTime(2026, 3, 18),
          description: 'LOJA FILIAL A 00.000.000/0001-91',
          amountCents: -4500,
          kind: TxKind.expense,
        ),
        Transaction(
          id: 2,
          accountId: 'acc-1',
          date: DateTime(2026, 3, 19),
          description: 'LOJA FILIAL B SEM CNPJ NA DESCRICAO',
          amountCents: -3000,
          kind: TxKind.expense,
        ),
        Transaction(
          id: 3,
          accountId: 'acc-1',
          date: DateTime(2026, 3, 20),
          description: 'OUTRA LOJA 11.111.111/0001-99',
          amountCents: -2000,
          kind: TxKind.expense,
        ),
      ];
      final manualAdj = TxAdjustment(
        id: 'adj-manual-1',
        txId: 1,
        field: AdjustmentField.category,
        oldValue: 'health',
        newValue: 'transport',
        reason: 'Manual override',
        timestamp: DateTime(2026, 3, 21),
      );

      final resolved = resolveEffectiveTransactions(
        originals: txs,
        rules: const [profileRule, userRule],
        adjustments: [manualAdj],
        cnpjByTxId: const {2: '00.000.000/0001-91'},
      );
      expect(resolved[0].category, SpendingCategory.transport);
      expect(resolved[0].categorySource, ClassificationSource.manual);
      expect(resolved[0].essentiality, Essentiality.essential);
      expect(resolved[0].essentialitySource, ClassificationSource.userRule);
      expect(resolved[1].category, SpendingCategory.health);
      expect(resolved[1].categorySource, ClassificationSource.userRule);
      expect(resolved[2].category, isNull);

      final profileOnly = resolveEffectiveTransactions(
        originals: txs,
        rules: [profileRule, userRule.copyWith(isActive: false)],
        adjustments: const [],
        cnpjByTxId: const {2: '00.000.000/0001-91'},
      );
      expect(profileOnly[0].category, SpendingCategory.food);
      expect(profileOnly[0].categorySource, ClassificationSource.profileRule);
      expect(profileOnly[1].category, SpendingCategory.food);
      expect(profileOnly[1].categorySource, ClassificationSource.profileRule);

      final invalidCnpjFallback = resolveEffectiveTransactions(
        originals: txs,
        rules: const [userRule],
        adjustments: const [],
        cnpjByTxId: const {1: '123'},
      );
      expect(invalidCnpjFallback[0].category, SpendingCategory.health);
    });

    test('applyRepeatedCorrectionRuleSuggestion works offline in localDevice mode and suppresses repeated suggestions via cnpjByTxId', () async {
      final state = AppState(
        dataset: Dataset(
          banks: const [Bank('b1', 'Banco Exemplo')],
          accounts: const [
            Account(
              id: 'acc-1',
              bankId: 'b1',
              name: 'Conta Principal',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 101,
              accountId: 'acc-1',
              date: DateTime(2026, 3, 18),
              description: 'ESTABELECIMENTO 00.000.000/0001-91',
              amountCents: -6000,
              kind: TxKind.expense,
            ),
            Transaction(
              id: 102,
              accountId: 'acc-1',
              date: DateTime(2026, 3, 19),
              description: 'OUTRO ESTABELECIMENTO',
              amountCents: -2500,
              kind: TxKind.expense,
            ),
          ],
          today: DateTime(2026, 3, 20),
        ),
        encryptedCache: EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        ),
        initialMode: AppMode.localDevice,
      );
      addTearDown(state.dispose);

      state.recordNfceMetadataForTransaction(102, issuerCnpj: '00.000.000/0001-91');
      state.recordNfceMetadataForTransaction(102, issuerCnpj: '123');
      state.recordNfceMetadataForTransaction(101, issuerCnpj: '123');

      const suggestion = RuleSuggestionItem(
        suggestionKey: 'cnpj:00000000000191',
        suggestedName: 'Regra para CNPJ 00000000000191',
        matchCnpj: '00.000.000/0001-91',
        merchantNormalized: null,
        category: SpendingCategory.health,
        essentiality: Essentiality.essential,
        manualCorrectionsCount: 2,
        matchingTransactionsCount: 2,
        sampleTransactionIds: ['101', '102'],
        explanation: 'Ajustado 2 vezes para o mesmo CNPJ.',
      );

      final created = state.applyRepeatedCorrectionRuleSuggestion(suggestion);
      expect(created, isNotNull);
      expect(created!.merchantKey, '');
      expect(created.matchCnpj, '00000000000191');
      expect(state.effectiveById(101).category, SpendingCategory.health);
      expect(state.effectiveById(102).category, SpendingCategory.health);
      expect(state.ruleMatchCount(created), 2);

      final adjustedTxs = resolveEffectiveTransactions(
        originals: [
          Transaction(
            id: 201,
            accountId: 'acc-1',
            date: DateTime(2026, 3, 18),
            description: 'CLINICA SEM CNPJ NA DESCRICAO',
            amountCents: -9000,
            kind: TxKind.expense,
          ),
          Transaction(
            id: 202,
            accountId: 'acc-1',
            date: DateTime(2026, 3, 19),
            description: 'CLINICA SEM CNPJ NA DESCRICAO',
            amountCents: -11000,
            kind: TxKind.expense,
          ),
        ],
        rules: const [],
        adjustments: [
          TxAdjustment(
            id: 'a1',
            txId: 201,
            field: AdjustmentField.category,
            oldValue: 'other',
            newValue: 'health',
            reason: 'Teste',
            timestamp: DateTime(2026, 3, 18),
          ),
          TxAdjustment(
            id: 'a2',
            txId: 202,
            field: AdjustmentField.category,
            oldValue: 'other',
            newValue: 'health',
            reason: 'Teste',
            timestamp: DateTime(2026, 3, 19),
          ),
        ],
      );
      expect(
        detectRepeatedCorrectionRuleSuggestions(
          effectiveTransactions: adjustedTxs,
          existingRules: state.rules,
        ),
        hasLength(1),
      );
      expect(
        detectRepeatedCorrectionRuleSuggestions(
          effectiveTransactions: adjustedTxs,
          existingRules: state.rules,
          cnpjByTxId: const {201: '00.000.000/0001-91', 202: '00000000000191'},
        ),
        isEmpty,
      );
    });

    test('applyRepeatedCorrectionRuleSuggestion sends normalized matchCnpj online and avoids malformed raw CNPJ', () async {
      const serverUrl = 'https://toca.local';
      final sentBodies = <Map<String, dynamic>>[];
      final twoRequestsDone = Completer<void>();

      final transport = _FakeTransport((req) async {
        if (req.uri.path == '/api/v1/rules/suggestions/apply' &&
            req.method == 'POST') {
          final body = jsonDecode(req.body!) as Map<String, dynamic>;
          sentBodies.add(body);
          if (sentBodies.length == 2 && !twoRequestsDone.isCompleted) {
            twoRequestsDone.complete();
          }
          return HttpTransportResponse(
            statusCode: 201,
            body: jsonEncode({
              'rule': {
                'id': 'srv-rule-cnpj-1',
                'matchCnpj': body['matchCnpj'],
                'matchMerchantNormalized': body['merchantNormalized'],
                'name': body['name'],
                'explanation': 'Criada por CNPJ',
                'category': 'health',
                'essentiality': 'essential',
                'isActive': true,
                'layer': 'user',
              },
            }),
          );
        }
        return const HttpTransportResponse(statusCode: 200, body: '{}');
      });

      final cache = EncryptedCacheStore(
        storage: InMemoryCacheStorage(),
        keyStorage: InMemoryCacheStorage(),
      );
      await cache.saveSnapshot(
        CachedSnapshot(
          serverUrl: serverUrl,
          lastSyncedAt: DateTime.utc(2026, 3, 20),
          banks: const [Bank('b1', 'Banco Exemplo')],
          accounts: const [
            Account(
              id: 'acc-1',
              bankId: 'b1',
              name: 'Conta Principal',
              kind: AccountKind.checking,
            ),
          ],
          transactions: [
            Transaction(
              id: 301,
              accountId: 'acc-1',
              date: DateTime(2026, 3, 18),
              description: 'DROGARIA 00.000.000/0001-91',
              amountCents: -5500,
              kind: TxKind.expense,
            ),
          ],
        ),
      );

      final client = GranaPaCaApiClient(
        transport: transport,
        baseUrl: Uri.parse(serverUrl),
        initialTokens: AuthTokens(
          accessToken: 'tok-cnpj',
          refreshToken: 'ref-cnpj',
          expiresAt: DateTime.now().add(const Duration(days: 7)),
          sessionId: 's-cnpj',
          owner: const OwnerSummary(
            id: 'o1',
            householdId: 'h1',
            email: 'bia@demo.local',
            displayName: 'Bia',
          ),
        ),
      );
      final state = AppState(
        apiClient: client,
        encryptedCache: cache,
        initialMode: AppMode.server,
        initialServerUrl: serverUrl,
        initialOffline: false,
      );
      addTearDown(state.dispose);

      expect(await state.restoreFromEncryptedCache(markOffline: false), isTrue);

      state.applyRepeatedCorrectionRuleSuggestion(
        const RuleSuggestionItem(
          suggestionKey: 'cnpj:00000000000191',
          suggestedName: 'Regra para CNPJ 00000000000191',
          matchCnpj: '00.000.000/0001-91',
          merchantNormalized: null,
          category: SpendingCategory.health,
          essentiality: Essentiality.essential,
          manualCorrectionsCount: 2,
          matchingTransactionsCount: 1,
          sampleTransactionIds: ['301'],
          explanation: 'Sugestão CNPJ-only.',
        ),
      );
      state.applyRepeatedCorrectionRuleSuggestion(
        const RuleSuggestionItem(
          suggestionKey: 'merchant:padaria',
          suggestedName: 'Padaria Bairro',
          matchCnpj: '123',
          merchantNormalized: 'padaria bairro',
          category: SpendingCategory.food,
          manualCorrectionsCount: 2,
          matchingTransactionsCount: 2,
          sampleTransactionIds: ['302'],
          explanation: 'CNPJ malformado ignorado.',
        ),
      );

      await twoRequestsDone.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(sentBodies, hasLength(2));
      expect(sentBodies[0]['matchCnpj'], '00000000000191');
      expect(sentBodies[0].containsKey('merchantNormalized'), isFalse);
      expect(sentBodies[1].containsKey('matchCnpj'), isFalse);
      expect(sentBodies[1]['merchantNormalized'], 'padaria bairro');

      final syncedRule = state.rules.firstWhere((r) => r.id == 'srv-rule-cnpj-1');
      expect(syncedRule.matchCnpj, '00000000000191');
      expect(syncedRule.merchantKey, '');
      expect(state.effectiveById(301).category, SpendingCategory.health);
    });
  });
}
