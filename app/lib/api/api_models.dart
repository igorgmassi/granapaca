import '../finance/finance_json.dart';
import '../finance/model.dart';
import '../finance/taxonomy.dart';

export '../finance/finance_json.dart';

/// User-facing API error with clear pt-BR message (never raw stack traces or
/// networking jargon).
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.isOffline = false,
    this.isUnauthorized = false,
    this.fullResyncRequired = false,
  });

  final String code;
  final String message;
  final int? statusCode;
  final bool isOffline;
  final bool isUnauthorized;
  final bool fullResyncRequired;

  @override
  String toString() => 'ApiException($code): $message';
}

/// Response from `GET /api/v1/server-info` (RF-01).
class ServerInfo {
  const ServerInfo({
    required this.app,
    required this.version,
    required this.apiVersion,
    required this.ownerConfigured,
    required this.providerMode,
  });

  final String app;
  final String version;
  final int apiVersion;
  final bool ownerConfigured;
  final String providerMode;

  factory ServerInfo.fromJson(Map<String, dynamic> json) => ServerInfo(
    app: (json['app'] as String?) ?? '',
    version: (json['version'] as String?) ?? '',
    apiVersion: (json['apiVersion'] as num?)?.toInt() ?? -1,
    ownerConfigured: (json['ownerConfigured'] as bool?) ?? false,
    providerMode: (json['providerMode'] as String?) ?? 'synthetic',
  );

  Map<String, dynamic> toJson() => {
    'app': app,
    'version': version,
    'apiVersion': apiVersion,
    'ownerConfigured': ownerConfigured,
    'providerMode': providerMode,
  };
}

/// Summary of the authenticated instance owner.
class OwnerSummary {
  const OwnerSummary({
    required this.id,
    required this.householdId,
    required this.email,
    required this.displayName,
  });

  final String id;
  final String householdId;
  final String email;
  final String displayName;

  factory OwnerSummary.fromJson(Map<String, dynamic> json) => OwnerSummary(
    id: (json['id'] ?? '').toString(),
    householdId: (json['householdId'] ?? '').toString(),
    email: (json['email'] as String?) ?? '',
    displayName: (json['displayName'] as String?) ?? '',
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'householdId': householdId,
    'email': email,
    'displayName': displayName,
  };
}

/// Result of `POST /api/v1/auth/setup` (RF-02).
class SetupOwnerResult {
  const SetupOwnerResult({
    required this.ownerId,
    required this.householdId,
    required this.email,
    required this.displayName,
  });

  final String ownerId;
  final String householdId;
  final String email;
  final String displayName;

  factory SetupOwnerResult.fromJson(Map<String, dynamic> json) =>
      SetupOwnerResult(
        ownerId: (json['ownerId'] ?? '').toString(),
        householdId: (json['householdId'] ?? '').toString(),
        email: (json['email'] as String?) ?? '',
        displayName: (json['displayName'] as String?) ?? '',
      );
}

/// Active bearer + rotating refresh token pair (ADR-019).
class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.sessionId,
    required this.owner,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String sessionId;
  final OwnerSummary owner;

  factory AuthTokens.fromJson(Map<String, dynamic> json) => AuthTokens(
    accessToken: (json['accessToken'] as String?) ?? '',
    refreshToken: (json['refreshToken'] as String?) ?? '',
    expiresAt:
        DateTime.tryParse((json['expiresAt'] as String?) ?? '') ??
        DateTime.now().add(const Duration(minutes: 15)),
    sessionId: (json['sessionId'] ?? '').toString(),
    owner: OwnerSummary.fromJson(
      (json['owner'] as Map<String, dynamic>?) ?? const {},
    ),
  );

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.toIso8601String(),
    'sessionId': sessionId,
    'owner': owner.toJson(),
  };
}

/// Outcome of `POST /api/v1/auth/login` (RF-03).
class LoginResult {
  const LoginResult._({
    required this.isTotpSetupRequired,
    this.pendingToken,
    this.tokens,
  });

  factory LoginResult.totpSetupRequired(String pendingToken) =>
      LoginResult._(isTotpSetupRequired: true, pendingToken: pendingToken);

  factory LoginResult.authenticated(AuthTokens tokens) =>
      LoginResult._(isTotpSetupRequired: false, tokens: tokens);

  final bool isTotpSetupRequired;
  final String? pendingToken;
  final AuthTokens? tokens;
}

/// Response from `POST /api/v1/auth/totp/setup` (RF-03).
class TotpSetupData {
  const TotpSetupData({required this.manualKey, required this.otpauthUri});

  final String manualKey;
  final String otpauthUri;

  factory TotpSetupData.fromJson(Map<String, dynamic> json) => TotpSetupData(
    manualKey: (json['manualKey'] as String?) ?? '',
    otpauthUri: (json['otpauthUri'] as String?) ?? '',
  );
}

/// Response from `POST /api/v1/auth/totp/confirm` (RF-03).
class TotpConfirmResult {
  const TotpConfirmResult({required this.tokens, required this.recoveryCodes});

  final AuthTokens tokens;
  final List<String> recoveryCodes;

  factory TotpConfirmResult.fromJson(Map<String, dynamic> json) =>
      TotpConfirmResult(
        tokens: AuthTokens.fromJson(json),
        recoveryCodes: ((json['recoveryCodes'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
      );
}

/// Active device session returned by `GET /api/v1/auth/sessions` (RF-03).
class ActiveSession {
  const ActiveSession({
    required this.id,
    required this.deviceName,
    required this.createdAt,
    required this.expiresAt,
    required this.isCurrent,
  });

  final String id;
  final String deviceName;
  final DateTime createdAt;
  final DateTime expiresAt;
  final bool isCurrent;

  factory ActiveSession.fromJson(Map<String, dynamic> json) => ActiveSession(
    id: (json['id'] ?? '').toString(),
    deviceName: (json['deviceName'] as String?) ?? 'Dispositivo',
    createdAt:
        DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
        DateTime.now(),
    expiresAt:
        DateTime.tryParse((json['expiresAt'] as String?) ?? '') ??
        DateTime.now(),
    isCurrent: (json['isCurrent'] as bool?) ?? false,
  );
}

/// Response from `POST /api/v1/connections/sync` (RF-12, RF-13).
class SyncConnectionsResult {
  const SyncConnectionsResult({
    required this.connectionsProcessed,
    required this.accountsSynced,
    required this.transactionsInserted,
    required this.transactionsVersioned,
    required this.transactionsRemoved,
    required this.transfersLinked,
    required this.failedConnections,
    required this.message,
  });

  final int connectionsProcessed;
  final int accountsSynced;
  final int transactionsInserted;
  final int transactionsVersioned;
  final int transactionsRemoved;
  final int transfersLinked;
  final int failedConnections;
  final String message;

  bool get foundNoConnections =>
      connectionsProcessed == 0 && failedConnections == 0;

  factory SyncConnectionsResult.fromJson(Map<String, dynamic> json) =>
      SyncConnectionsResult(
        connectionsProcessed:
            (json['connectionsProcessed'] as num?)?.toInt() ?? 0,
        accountsSynced: (json['accountsSynced'] as num?)?.toInt() ?? 0,
        transactionsInserted:
            (json['transactionsInserted'] as num?)?.toInt() ?? 0,
        transactionsVersioned:
            (json['transactionsVersioned'] as num?)?.toInt() ?? 0,
        transactionsRemoved:
            (json['transactionsRemoved'] as num?)?.toInt() ?? 0,
        transfersLinked: (json['transfersLinked'] as num?)?.toInt() ?? 0,
        failedConnections: (json['failedConnections'] as num?)?.toInt() ?? 0,
        message: (json['message'] as String?) ?? 'Sincronização concluída.',
      );
}

/// Synced credit card bill summary from `GET /api/v1/sync/changes`.
class SyncCardBillItem {
  const SyncCardBillItem({
    required this.id,
    required this.accountId,
    required this.year,
    required this.month,
    required this.closingDate,
    required this.dueDate,
    required this.totalCents,
    required this.isOpen,
  });

  final String id;
  final String accountId;
  final int year;
  final int month;
  final DateTime closingDate;
  final DateTime dueDate;
  final int totalCents;
  final bool isOpen;

  factory SyncCardBillItem.fromJson(Map<String, dynamic> json) {
    final period = DateTime.tryParse((json['periodMonth'] as String?) ?? '');
    final closing =
        DateTime.tryParse(
          (json['closingOn'] as String?) ??
              (json['closingDate'] as String?) ??
              '',
        ) ??
        DateTime(period?.year ?? 2026, period?.month ?? 1, 28);
    final due =
        DateTime.tryParse(
          (json['dueOn'] as String?) ?? (json['dueDate'] as String?) ?? '',
        ) ??
        DateTime(closing.year, closing.month + 1, 10);
    return SyncCardBillItem(
      id: (json['id'] ?? '').toString(),
      accountId: (json['accountId'] ?? '').toString(),
      year: (json['year'] as num?)?.toInt() ?? period?.year ?? closing.year,
      month: (json['month'] as num?)?.toInt() ?? period?.month ?? closing.month,
      closingDate: closing,
      dueDate: due,
      totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
      isOpen: (json['isOpen'] as bool?) ?? false,
    );
  }

  CardBill toCardBill({List<Transaction> purchases = const []}) => CardBill(
    accountId: accountId,
    year: year,
    month: month,
    closingDate: closingDate,
    dueDate: dueDate,
    totalCents: totalCents,
    isOpen: isOpen,
    purchases: purchases,
  );
}

/// Incremental delta payload from `GET /api/v1/sync/changes?cursor=...` (RF-21).
class SyncChangesResponse {
  const SyncChangesResponse({
    required this.nextCursor,
    required this.hasMore,
    required this.syncedAt,
    required this.banks,
    required this.accounts,
    required this.transactions,
    required this.removedTransactionIds,
    required this.connections,
    required this.rules,
    required this.alerts,
    this.isFullSync = false,
    this.fullResyncRequired = false,
    this.adjustments = const [],
    this.cardBills = const [],
    this.removedRuleIds = const [],
    this.transactionUuidById = const {},
  });

  final String? nextCursor;
  final bool hasMore;
  final DateTime syncedAt;
  final bool isFullSync;
  final bool fullResyncRequired;
  final List<Bank> banks;
  final List<Account> accounts;
  final List<Transaction> transactions;
  final List<int> removedTransactionIds;
  final List<BankConnectionInfo> connections;
  final List<UserRule> rules;
  final List<TxAdjustment> adjustments;
  final List<SyncCardBillItem> cardBills;
  final List<String> removedRuleIds;
  final List<SyncAlertItem> alerts;
  final Map<int, String> transactionUuidById;

  factory SyncChangesResponse.fromJson(Map<String, dynamic> json) {
    final syncedAt =
        DateTime.tryParse(
          (json['serverTime'] as String?) ??
              (json['syncedAt'] as String?) ??
              '',
        ) ??
        DateTime.now();

    final connections = ((json['connections'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BankConnectionInfo.fromJson)
        .toList(growable: false);

    final rawBanks = (json['banks'] as List<dynamic>?) ?? const [];
    final banks = rawBanks.isNotEmpty
        ? rawBanks
              .whereType<Map<String, dynamic>>()
              .map(bankFromJson)
              .toList(growable: false)
        : [
            for (final conn in connections) bankFromConnection(conn, syncedAt),
          ];

    final accounts = ((json['accounts'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(accountFromJson)
        .toList(growable: false);

    final rawTxs = ((json['transactions'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final txUuidMap = <int, String>{};
    final transactions = <Transaction>[];
    for (final raw in rawTxs) {
      final tx = transactionFromJson(raw);
      transactions.add(tx);
      final rawId = raw['id']?.toString();
      if (rawId != null && rawId.isNotEmpty) {
        txUuidMap[tx.id] = rawId;
      }
    }

    final removedIds =
        ((json['removedTransactionIds'] as List<dynamic>?) ?? const [])
            .where((e) => e != null && e.toString().trim().isNotEmpty)
            .map(stableTransactionId)
            .toList(growable: false);

    final rules = ((json['rules'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(userRuleFromJson)
        .toList(growable: false);

    final adjustments = ((json['adjustments'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(adjustmentFromJson)
        .toList(growable: false);

    final cardBills = ((json['cardBills'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SyncCardBillItem.fromJson)
        .toList(growable: false);

    final removedRuleIds =
        ((json['removedRuleIds'] as List<dynamic>?) ?? const [])
            .map((e) => e?.toString().trim() ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false);

    final alerts = ((json['alerts'] as List<dynamic>?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SyncAlertItem.fromJson)
        .toList(growable: false);

    return SyncChangesResponse(
      nextCursor:
          (json['nextCursor'] as String?) ?? (json['cursor'] as String?),
      hasMore: (json['hasMore'] as bool?) ?? false,
      isFullSync: (json['isFullSync'] as bool?) ?? false,
      fullResyncRequired: (json['fullResyncRequired'] as bool?) ?? false,
      syncedAt: syncedAt,
      banks: banks,
      accounts: accounts,
      transactions: List.unmodifiable(transactions),
      removedTransactionIds: removedIds,
      connections: connections,
      rules: rules,
      adjustments: adjustments,
      cardBills: cardBills,
      removedRuleIds: removedRuleIds,
      alerts: alerts,
      transactionUuidById: Map.unmodifiable(txUuidMap),
    );
  }
}

/// Server hydration payload from `GET /api/v1/planning/overview`.
class PlanningOverviewData {
  const PlanningOverviewData({
    required this.budgets,
    required this.goals,
    required this.alertRules,
    this.hasBudgets = true,
    this.hasGoals = true,
    this.hasAlertRules = true,
  });

  final List<Budget> budgets;
  final List<Goal> goals;
  final List<SpendingAlertRule> alertRules;
  final bool hasBudgets;
  final bool hasGoals;
  final bool hasAlertRules;

  factory PlanningOverviewData.fromJson(Map<String, dynamic> json) =>
      PlanningOverviewData(
        hasBudgets: json.containsKey('budgets'),
        hasGoals: json.containsKey('goals'),
        hasAlertRules: json.containsKey('alertRules'),
        budgets: ((json['budgets'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(budgetFromApiJson)
            .toList(growable: false),
        goals: ((json['goals'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(goalFromApiJson)
            .toList(growable: false),
        alertRules: ((json['alertRules'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(spendingAlertRuleFromApiJson)
            .toList(growable: false),
      );
}

/// Receipt analysis consent state returned by `GET /api/v1/receipts/consent`.
class ReceiptConsentData {
  const ReceiptConsentData({
    required this.hasDecided,
    required this.itemAnalysisAccepted,
    required this.dietaryNotesAccepted,
    this.decidedAt,
  });

  final bool hasDecided;
  final bool itemAnalysisAccepted;
  final bool dietaryNotesAccepted;
  final DateTime? decidedAt;

  factory ReceiptConsentData.fromJson(Map<String, dynamic> json) =>
      ReceiptConsentData(
        hasDecided: (json['hasDecided'] as bool?) ?? false,
        itemAnalysisAccepted: (json['itemAnalysisAccepted'] as bool?) ?? false,
        dietaryNotesAccepted: (json['dietaryNotesAccepted'] as bool?) ?? false,
        decidedAt: json['decidedAt'] is String
            ? DateTime.tryParse(json['decidedAt'] as String)
            : null,
      );
}

/// Parses a single Paçoca chat turn from `GET /api/v1/assistant/history` or
/// `POST /api/v1/assistant/chat`.
AssistantMessage assistantMessageFromApiJson(Map<String, dynamic> json) {
  final rawCited =
      (json['numbersCited'] as List<dynamic>?) ??
      (json['citedFigures'] as List<dynamic>?) ??
      const [];
  final citedFigures = <String>[];
  for (final entry in rawCited) {
    if (entry is Map<String, dynamic>) {
      final label = (entry['label'] as String?)?.trim() ?? '';
      final formatted = (entry['formatted'] as String?)?.trim() ?? '';
      if (label.isNotEmpty && formatted.isNotEmpty) {
        citedFigures.add('$label: $formatted');
      } else if (formatted.isNotEmpty) {
        citedFigures.add(formatted);
      } else if (label.isNotEmpty) {
        citedFigures.add(label);
      }
    } else {
      final text = entry.toString().trim();
      if (text.isNotEmpty) citedFigures.add(text);
    }
  }
  final role = (json['role'] as String?)?.toLowerCase().trim();
  final isUser =
      (json['isUser'] as bool?) ?? (role == 'user' || role == 'owner');
  return AssistantMessage(
    id: (json['messageId'] ??
            json['id'] ??
            'pacoca-${DateTime.now().microsecondsSinceEpoch}')
        .toString(),
    isUser: isUser,
    text: (json['content'] ?? json['answer'] ?? json['text'] ?? '').toString(),
    timestamp:
        DateTime.tryParse(
          (json['createdAt'] as String?) ??
              (json['timestamp'] as String?) ??
              '',
        ) ??
        DateTime.now(),
    periodLabel:
        (json['periodUsed'] as String?) ?? (json['periodLabel'] as String?),
    citedFigures: List.unmodifiable(citedFigures),
  );
}

/// Parses a low-confidence categorization suggestion from
/// `GET /api/v1/assistant/suggestions`.
AssistantSuggestion assistantSuggestionFromApiJson(Map<String, dynamic> json) {
  final status = (json['status'] as String?)?.toLowerCase().trim() ?? 'pending';
  final resolved =
      (json['resolved'] as bool?) ??
      (status == 'confirmed' || status == 'rejected');
  final accepted = (json['accepted'] as bool?) ?? (status == 'confirmed');
  final merchantKey =
      (json['merchantKey'] ??
              json['merchantNormalized'] ??
              json['merchant'] ??
              '')
          .toString();
  final merchantDisplay =
      (json['merchantDisplay'] ??
              json['merchantName'] ??
              json['sampleDescription'] ??
              merchantKey)
          .toString();
  return AssistantSuggestion(
    id: (json['id'] ?? '').toString(),
    merchantKey: merchantKey,
    merchantDisplay: merchantDisplay,
    suggestedCategory:
        parseSpendingCategory(json['suggestedCategory'] as String?) ??
        SpendingCategory.other,
    suggestedEssentiality:
        parseEssentiality(json['suggestedEssentiality'] as String?) ??
        Essentiality.important,
    confidence: ((json['confidence'] as num?)?.toDouble() ?? 0.65).clamp(
      0.0,
      1.0,
    ),
    explanation:
        (json['explanation'] as String?) ??
        (json['rationale'] as String?) ??
        'Sugestão de baixa confiança gerada pela Paçoca.',
    resolved: resolved,
    accepted: accepted,
  );
}
