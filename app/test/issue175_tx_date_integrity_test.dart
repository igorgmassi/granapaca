import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/api_models.dart';
import 'package:granapaca/api/granapaca_api_client.dart';
import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/planning_queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/drift_vault_driver_io.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/local_vault_store.dart';
import 'package:granapaca/storage/pure_crypto.dart';

class _RecordingHttpTransport extends HttpTransport {
  _RecordingHttpTransport(this._handler);

  final Future<HttpTransportResponse> Function(HttpTransportRequest request)
  _handler;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) =>
      _handler(request);
}

CachedSnapshot _snapshotWithTransactions(
  String namespace,
  List<Transaction> transactions,
) => CachedSnapshot(
  serverUrl: namespace,
  lastSyncedAt: DateTime.utc(2026, 3, 28, 12, 0),
  banks: const [Bank('bank-exemplo', 'Banco Exemplo')],
  accounts: const [
    Account(
      id: 'acc-main',
      bankId: 'bank-exemplo',
      name: 'Conta Principal',
      kind: AccountKind.checking,
    ),
  ],
  transactions: transactions,
);

void main() {
  group('Issue #175 Transaction.date canonicalization', () {
    test('transactionToJson emits YYYY-MM-DD for UTC and non-midnight dates', () {
      final utcTx = Transaction(
        id: 1,
        accountId: 'acc-main',
        date: DateTime.utc(2026, 3, 18, 22, 30),
        description: 'Padaria Exemplo',
        amountCents: -1500,
        kind: TxKind.expense,
      );
      final localTimeTx = Transaction(
        id: 2,
        accountId: 'acc-main',
        date: DateTime(2026, 3, 18, 15, 45),
        description: 'Mercado Exemplo',
        amountCents: -4200,
        kind: TxKind.expense,
      );

      expect(transactionToJson(utcTx)['date'], '2026-03-18');
      expect(transactionToJson(localTimeTx)['date'], '2026-03-18');
    });

    test(
      'transactionFromJson preserves civil date for UTC, non-midnight and negative offsets',
      () {
        final fromNegativeOffset = transactionFromJson({
          'id': '10',
          'accountId': 'acc-main',
          'date': '2026-03-18T23:30:00-03:00',
          'description': 'Restaurante Exemplo',
          'amountCents': -8900,
          'kind': 'expense',
        });
        expect(fromNegativeOffset.date, DateTime(2026, 3, 18));
        expect(fromNegativeOffset.date.isUtc, isFalse);

        final fromUtc = transactionFromJson({
          'id': '11',
          'accountId': 'acc-main',
          'date': '2026-03-18T23:45:00.000Z',
          'description': 'Farmácia Exemplo',
          'amountCents': -3200,
          'kind': 'expense',
        });
        expect(fromUtc.date, DateTime(2026, 3, 18));
        expect(fromUtc.date.isUtc, isFalse);

        final fromPositiveOffset = transactionFromJson({
          'id': '12',
          'accountId': 'acc-main',
          'date': '2026-03-18T01:15:00+05:30',
          'description': 'Café Exemplo',
          'amountCents': -1200,
          'kind': 'expense',
        });
        expect(fromPositiveOffset.date, DateTime(2026, 3, 18));
        expect(fromPositiveOffset.date.isUtc, isFalse);

        expect(tryParseTransactionDate('20260318T233000-03:00'), DateTime(2026, 3, 18));
        expect(tryParseTransactionDate('+2026-03-18T23:30:00-03:00'), DateTime(2026, 3, 18));
        expect(tryParseTransactionDate('2026-02-31'), isNull);
        expect(tryParseTransactionDate('2026-02-29'), isNull);
        expect(tryParseTransactionDate('2026-13-01'), isNull);
        expect(
          () => parseStrictTransactionDate('2026-02-31'),
          throwsFormatException,
        );
        expect(
          () => parseStrictTransactionDate('not-a-date'),
          throwsFormatException,
        );
      },
    );

    test(
      'VaultRecordBundle accepts legacy v1 ISO integrity digest and rejects tampered digest',
      () {
        const ns = LocalVaultStore.localDeviceNamespace;
        final tx = Transaction(
          id: 7,
          accountId: 'acc-main',
          date: DateTime(2026, 3, 18),
          description: 'Legado',
          amountCents: -5000,
          kind: TxKind.expense,
        );
        final bundle = VaultRecordBundle(
          snapshot: _snapshotWithTransactions(ns, [tx]),
          updatedAtUtc: DateTime.utc(2026, 3, 28, 12, 0),
        );
        final legacyCanonical =
            'v:1|ns:$ns|b:1|a:1|t:1|bi:0|r:0|adj:0|bu:0|g:0|ar:0|ob:0|sp:0|'
            '7:acc-main:${DateTime(2026, 3, 18).toIso8601String()}:-5000;';
        final legacyDigest = PureCrypto.toHex(
          PureCrypto.sha256(Uint8List.fromList(utf8.encode(legacyCanonical))),
        );
        final payload = bundle.toJson(
          pragmaPolicy: const SqlCipherPragmaPolicy(),
        );
        payload['integrityDigest'] = legacyDigest;

        final restoredLegacy = VaultRecordBundle.fromJson(payload);
        expect(restoredLegacy.snapshot.transactions.single.date, DateTime(2026, 3, 18));

        payload['integrityDigest'] = 'deadbeef';
        expect(
          () => VaultRecordBundle.fromJson(payload),
          throwsA(isA<CacheIntegrityException>()),
        );
      },
    );

    test(
      'parseBackupJson preserves civil date on server backup entries with negative offset',
      () {
        final rawBackup = jsonEncode({
          'schemaVersion': '1.0',
          'banks': const [],
          'accounts': const [
            {
              'id': 'acc-main',
              'bankId': 'bank-exemplo',
              'name': 'Conta Principal',
              'kind': 'checking',
            },
          ],
          'transactions': const [
            {
              'id': '99',
              'accountId': 'acc-main',
              'original': {
                'occurredOn': '2026-03-18T23:30:00-03:00',
                'description': 'Jantar Exemplo',
                'amountCents': -6400,
                'kind': 'expense',
              },
            },
          ],
        });
        final parsed = parseBackupJson(rawBackup);
        expect(parsed.transactions.single.date, DateTime(2026, 3, 18));
        expect(parsed.transactions.single.date.isUtc, isFalse);
      },
    );

    test(
      'VaultRecordBundle and all vault drivers round-trip UTC and timed dates without integrity error',
      () async {
        const ns = LocalVaultStore.localDeviceNamespace;
        final txs = [
          Transaction(
            id: 1,
            accountId: 'acc-main',
            date: DateTime.utc(2026, 3, 18, 22, 30),
            description: 'Compra UTC',
            amountCents: -2500,
            kind: TxKind.expense,
            category: SpendingCategory.food,
          ),
          Transaction(
            id: 2,
            accountId: 'acc-main',
            date: DateTime(2026, 3, 18, 15, 45),
            description: 'Compra Horário Local',
            amountCents: -3500,
            kind: TxKind.expense,
            category: SpendingCategory.food,
          ),
        ];
        final canonicalTxs = [
          Transaction(
            id: 1,
            accountId: 'acc-main',
            date: DateTime(2026, 3, 18),
            description: 'Compra UTC',
            amountCents: -2500,
            kind: TxKind.expense,
            category: SpendingCategory.food,
          ),
          Transaction(
            id: 2,
            accountId: 'acc-main',
            date: DateTime(2026, 3, 18),
            description: 'Compra Horário Local',
            amountCents: -3500,
            kind: TxKind.expense,
            category: SpendingCategory.food,
          ),
        ];

        final bundle = VaultRecordBundle(
          snapshot: _snapshotWithTransactions(ns, txs),
          updatedAtUtc: DateTime.utc(2026, 3, 28, 12, 0),
        );
        final canonicalBundle = VaultRecordBundle(
          snapshot: _snapshotWithTransactions(ns, canonicalTxs),
          updatedAtUtc: DateTime.utc(2026, 3, 28, 12, 0),
        );

        expect(
          bundle.computeIntegrityDigest(),
          canonicalBundle.computeIntegrityDigest(),
        );

        final serialized = bundle.toJson(
          pragmaPolicy: const SqlCipherPragmaPolicy(),
        );
        final restoredBundle = VaultRecordBundle.fromJson(serialized);
        expect(restoredBundle.snapshot.transactions[0].date, DateTime(2026, 3, 18));
        expect(restoredBundle.snapshot.transactions[1].date, DateTime(2026, 3, 18));

        final inMemoryVault = LocalVaultStore.inMemory();
        await inMemoryVault.saveSnapshot(bundle.snapshot);
        expect(
          (await inMemoryVault.findTransactionById(ns, 1))?.date,
          DateTime(2026, 3, 18),
        );
        expect(
          (await inMemoryVault.loadSnapshot(ns))?.transactions[0].date,
          DateTime(2026, 3, 18),
        );

        final indexedVault = LocalVaultStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        );
        await indexedVault.saveSnapshot(bundle.snapshot);
        expect(
          (await indexedVault.findTransactionById(ns, 1))?.date,
          DateTime(2026, 3, 18),
        );
        final fromIndexed = await indexedVault.loadBundle(
          ns,
          bypassMemoryCache: true,
        );
        expect(fromIndexed?.snapshot.transactions[0].date, DateTime(2026, 3, 18));
        expect(fromIndexed?.snapshot.transactions[1].date, DateTime(2026, 3, 18));

        final legacyCache = EncryptedCacheStore(
          storage: InMemoryCacheStorage(),
          keyStorage: InMemoryCacheStorage(),
        );
        final attachedVault = LocalVaultStore.attachedToEncryptedCache(legacyCache);
        await attachedVault.saveSnapshot(bundle.snapshot);
        expect(
          (await attachedVault.findTransactionById(ns, 1))?.date,
          DateTime(2026, 3, 18),
        );
        final fromAttached = await attachedVault.loadBundle(
          ns,
          bypassMemoryCache: true,
        );
        expect(fromAttached?.snapshot.transactions[0].date, DateTime(2026, 3, 18));
        expect(fromAttached?.snapshot.transactions[1].date, DateTime(2026, 3, 18));

        final tempDir = Directory.systemTemp.createTempSync('issue175_sqlcipher_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
        final sqlDriver = DriftSqlCipherVaultDriver(
          baseDirectory: tempDir,
          keyStorage: InMemoryCacheStorage(),
        );
        addTearDown(sqlDriver.close);
        final sqlVault = LocalVaultStore(driver: sqlDriver);
        await sqlVault.saveSnapshot(bundle.snapshot);
        final fromSql = await sqlVault.loadBundle(ns, bypassMemoryCache: true);
        expect(fromSql?.snapshot.transactions[0].date, DateTime(2026, 3, 18));
        expect(fromSql?.snapshot.transactions[1].date, DateTime(2026, 3, 18));
        expect(
          fromSql?.computeIntegrityDigest(),
          fromIndexed?.computeIntegrityDigest(),
        );
        expect(
          fromSql?.computeIntegrityDigest(),
          fromAttached?.computeIntegrityDigest(),
        );
      },
    );

    test(
      'flushPendingOutbox normalizes negative timezone ISO date without day shift',
      () async {
        const serverUrl = 'https://toca.local';
        String? sentOccurredOn;
        final transport = _RecordingHttpTransport((req) async {
          if (req.uri.path == '/api/v1/transactions/cash' &&
              req.method == 'POST') {
            final body = jsonDecode(req.body!) as Map<String, dynamic>;
            sentOccurredOn = body['occurredOn'] as String?;
            return HttpTransportResponse(
              statusCode: 201,
              body: jsonEncode({
                'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
                'accountId': AppState.cashAccountId,
                'occurredOn': sentOccurredOn,
                'description': 'Feira Noturna',
                'amountCents': -2000,
                'kind': 'expense',
                'paymentMethod': 'cash',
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
            lastSyncedAt: DateTime.utc(2026, 3, 18, 23, 30),
            banks: const [Bank(AppState.cashBankId, 'Carteira Física')],
            accounts: const [
              Account(
                id: AppState.cashAccountId,
                bankId: AppState.cashBankId,
                name: 'Carteira (Dinheiro)',
                kind: AccountKind.cash,
              ),
            ],
            transactions: [
              Transaction(
                id: -1,
                accountId: AppState.cashAccountId,
                date: DateTime(2026, 3, 18),
                description: 'Feira Noturna',
                amountCents: -2000,
                kind: TxKind.expense,
                paymentMethod: PaymentMethod.cash,
                isCashEntry: true,
                pendingSync: true,
              ),
            ],
            pendingOutbox: [
              PendingOutboxMutation(
                id: 'ob-neg-tz',
                type: OutboxMutationType.cashEntry,
                createdAt: DateTime.utc(2026, 3, 19, 2, 30),
                localTxId: -1,
                payload: const {
                  'clientMutationId': 'cash-neg-tz-1',
                  'date': '2026-03-18T23:30:00-03:00',
                  'description': 'Feira Noturna',
                  'amountCents': 2000,
                },
              ),
            ],
          ),
        );

        final client = GranaPaCaApiClient(
          transport: transport,
          baseUrl: Uri.parse(serverUrl),
          initialTokens: AuthTokens(
            accessToken: 'tok-outbox',
            refreshToken: 'ref-outbox',
            expiresAt: DateTime(2026, 3, 29),
            sessionId: 's-outbox',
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

        expect(await state.restoreFromEncryptedCache(), isTrue);
        expect(await state.flushPendingOutbox(), 1);
        expect(sentOccurredOn, '2026-03-18');
      },
    );
  });
}
