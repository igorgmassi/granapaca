import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../storage/pure_crypto.dart';
import 'model.dart';
import 'planning_queries.dart' show maxSafeCents;
import 'queries.dart';
import 'taxonomy.dart';

const String sharedParticipantAId = 'person-a';
const String sharedParticipantBId = 'person-b';

enum SharedSplitMode {
  fiftyFifty('50% / 50%'),
  incomeProportional('Proporcional à renda');

  const SharedSplitMode(this.label);

  final String label;

  static SharedSplitMode parse(String? raw) {
    for (final mode in SharedSplitMode.values) {
      if (mode.name == raw) return mode;
    }
    return SharedSplitMode.fiftyFifty;
  }
}

class SharedParticipant {
  const SharedParticipant({
    required this.id,
    required this.displayName,
    this.monthlyIncomeCents = 0,
  });

  final String id;
  final String displayName;
  final int monthlyIncomeCents;

  SharedParticipant copyWith({
    String? displayName,
    int? monthlyIncomeCents,
  }) => SharedParticipant(
    id: id,
    displayName: displayName ?? this.displayName,
    monthlyIncomeCents: monthlyIncomeCents ?? this.monthlyIncomeCents,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'displayName': displayName,
    'monthlyIncomeCents': monthlyIncomeCents,
  };

  factory SharedParticipant.fromJsonStrict(
    Map<String, dynamic> json, {
    required String expectedId,
    required String defaultName,
  }) {
    final rawName = (json['displayName'] as String?)?.trim() ?? '';
    final rawIncome = json['monthlyIncomeCents'];
    if (rawIncome != null && rawIncome is! int) {
      throw const FormatException(
        'Renda mensal inválida na configuração de despesas compartilhadas.',
      );
    }
    final income = (rawIncome as int?) ?? 0;
    if (income < 0 || income > maxSafeCents) {
      throw const FormatException(
        'Renda mensal fora do limite seguro em centavos.',
      );
    }
    return SharedParticipant(
      id: expectedId,
      displayName: rawName.isEmpty ? defaultName : rawName,
      monthlyIncomeCents: income,
    );
  }
}

/// Generates an RFC 9562 UUIDv7 identifier ordering shared items chronologically
/// without a central server (ADR-017, ADR-032).
String generateSharedUuidV7({
  DateTime? nowUtc,
  Uint8List? random10Bytes,
}) {
  final epochMs = (nowUtc ?? DateTime.now().toUtc()).millisecondsSinceEpoch;
  final rand = random10Bytes ?? PureCrypto.randomBytes(10);
  if (rand.length < 10) {
    throw ArgumentError.value(
      rand.length,
      'random10Bytes',
      'UUIDv7 requires at least 10 random bytes.',
    );
  }

  final bytes = Uint8List(16);
  final hi16 = (epochMs ~/ 4294967296) & 0xFFFF;
  final lo32 = epochMs & 0xFFFFFFFF;
  bytes[0] = (hi16 >>> 8) & 0xFF;
  bytes[1] = hi16 & 0xFF;
  bytes[2] = (lo32 >>> 24) & 0xFF;
  bytes[3] = (lo32 >>> 16) & 0xFF;
  bytes[4] = (lo32 >>> 8) & 0xFF;
  bytes[5] = lo32 & 0xFF;

  bytes[6] = 0x70 | (rand[0] & 0x0F);
  bytes[7] = rand[1];
  bytes[8] = 0x80 | (rand[2] & 0x3F);
  for (var i = 0; i < 7; i++) {
    bytes[9 + i] = rand[3 + i];
  }

  final hex = PureCrypto.toHex(bytes);
  return '${hex.substring(0, 8)}-'
      '${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-'
      '${hex.substring(20, 32)}';
}

/// Computes a deterministic deduplication key over calendar date, exact cents,
/// payer ID, normalized merchant description, and optional occurrence index.
String computeSharedEntryDedupKey({
  required DateTime date,
  required int amountCents,
  required String payerId,
  required String description,
  int occurrenceIndex = 0,
}) {
  final dayKey =
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  final normalizedMerchant = merchantKeyFor(description);
  final raw =
      '$dayKey|${amountCents.abs()}|${payerId.trim()}|'
      '$normalizedMerchant|$occurrenceIndex';
  final digest = PureCrypto.sha256(Uint8List.fromList(utf8.encode(raw)));
  return 'sdedup:${PureCrypto.toHex(digest).substring(0, 24)}';
}

/// Splits [amountCents] into exact integer cents `({int shareACents, int shareBCents})`
/// using [BigInt] for proportional arithmetic so 53-bit Web integers never
/// overflow and `shareACents + shareBCents == amountCents` always holds
/// (ADR-013, ADR-032).
({int shareACents, int shareBCents}) computeExactSharedSplit({
  required int amountCents,
  required SharedSplitMode mode,
  int incomeACents = 0,
  int incomeBCents = 0,
  String payerId = sharedParticipantAId,
}) {
  if (amountCents <= 0 || amountCents > maxSafeCents) {
    throw ArgumentError.value(
      amountCents,
      'amountCents',
      'Shared expense amount must be between 1 and $maxSafeCents cents.',
    );
  }

  final safeIncomeA = math.max(0, incomeACents);
  final safeIncomeB = math.max(0, incomeBCents);
  final useFiftyFifty =
      mode == SharedSplitMode.fiftyFifty || (safeIncomeA + safeIncomeB) <= 0;

  if (useFiftyFifty) {
    final half = amountCents ~/ 2;
    final remainder = amountCents - (half * 2);
    if (remainder == 0) {
      return (shareACents: half, shareBCents: half);
    }
    if (payerId == sharedParticipantBId) {
      return (shareACents: half, shareBCents: half + 1);
    }
    return (shareACents: half + 1, shareBCents: half);
  }

  final bigAmount = BigInt.from(amountCents);
  final bigIncomeA = BigInt.from(safeIncomeA);
  final bigIncomeB = BigInt.from(safeIncomeB);
  final bigTotalIncome = bigIncomeA + bigIncomeB;

  final floorA = ((bigAmount * bigIncomeA) ~/ bigTotalIncome).toInt();
  final remA = (bigAmount * bigIncomeA) % bigTotalIncome;
  final floorB = ((bigAmount * bigIncomeB) ~/ bigTotalIncome).toInt();
  final remB = (bigAmount * bigIncomeB) % bigTotalIncome;
  final residual = amountCents - (floorA + floorB);

  if (residual == 0) {
    return (shareACents: floorA, shareBCents: floorB);
  }

  final bool allocateResidualToB;
  final cmpRem = remA.compareTo(remB);
  if (cmpRem > 0) {
    allocateResidualToB = false;
  } else if (cmpRem < 0) {
    allocateResidualToB = true;
  } else if (safeIncomeA != safeIncomeB) {
    allocateResidualToB = safeIncomeB > safeIncomeA;
  } else {
    allocateResidualToB = payerId == sharedParticipantBId;
  }

  final shareA = allocateResidualToB ? floorA : floorA + residual;
  final shareB = allocateResidualToB ? floorB + residual : floorB;
  assert(shareA + shareB == amountCents);
  return (shareACents: shareA, shareBCents: shareB);
}

class SharedExpenseEntry {
  const SharedExpenseEntry({
    required this.entryUuid,
    required this.dedupKey,
    required this.date,
    required this.description,
    required this.amountCents,
    required this.payerId,
    required this.shareACents,
    required this.shareBCents,
    required this.updatedAtUtc,
    this.category,
    this.linkedTransactionId,
    this.splitModeUsed = SharedSplitMode.fiftyFifty,
    this.isDeleted = false,
  });

  final String entryUuid;
  final String dedupKey;
  final DateTime date;
  final String description;
  final int amountCents;
  final String payerId;
  final int shareACents;
  final int shareBCents;
  final DateTime updatedAtUtc;
  final SpendingCategory? category;
  final int? linkedTransactionId;
  final SharedSplitMode splitModeUsed;
  final bool isDeleted;

  SharedExpenseEntry copyWith({
    DateTime? updatedAtUtc,
    bool? isDeleted,
    int? shareACents,
    int? shareBCents,
    SharedSplitMode? splitModeUsed,
  }) => SharedExpenseEntry(
    entryUuid: entryUuid,
    dedupKey: dedupKey,
    date: date,
    description: description,
    amountCents: amountCents,
    payerId: payerId,
    shareACents: shareACents ?? this.shareACents,
    shareBCents: shareBCents ?? this.shareBCents,
    updatedAtUtc: (updatedAtUtc ?? this.updatedAtUtc).toUtc(),
    category: category,
    linkedTransactionId: linkedTransactionId,
    splitModeUsed: splitModeUsed ?? this.splitModeUsed,
    isDeleted: isDeleted ?? this.isDeleted,
  );

  Map<String, dynamic> toJson() => {
    'entryUuid': entryUuid,
    'dedupKey': dedupKey,
    'date': DateTime(date.year, date.month, date.day).toIso8601String(),
    'description': description,
    'amountCents': amountCents,
    'payerId': payerId,
    'shareACents': shareACents,
    'shareBCents': shareBCents,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    if (category != null) 'category': category!.name,
    if (linkedTransactionId != null) 'linkedTransactionId': linkedTransactionId,
    'splitModeUsed': splitModeUsed.name,
    'isDeleted': isDeleted,
  };

  factory SharedExpenseEntry.fromJsonStrict(Map<String, dynamic> json) {
    final uuid = (json['entryUuid'] as String?)?.trim() ?? '';
    final description = (json['description'] as String?)?.trim() ?? '';
    final rawDate = (json['date'] as String?) ?? '';
    final parsedDate = DateTime.tryParse(rawDate);
    final rawUpdated = (json['updatedAtUtc'] as String?) ?? '';
    final parsedUpdated = DateTime.tryParse(rawUpdated)?.toUtc();
    final payerId = (json['payerId'] as String?)?.trim() ?? '';
    final rawAmount = json['amountCents'];
    final rawShareA = json['shareACents'];
    final rawShareB = json['shareBCents'];

    if (uuid.isEmpty ||
        description.isEmpty ||
        parsedDate == null ||
        parsedUpdated == null ||
        (payerId != sharedParticipantAId && payerId != sharedParticipantBId) ||
        rawAmount is! int ||
        rawShareA is! int ||
        rawShareB is! int) {
      throw const FormatException(
        'Lançamento de despesa compartilhada com campos inválidos.',
      );
    }
    if (rawAmount <= 0 ||
        rawAmount > maxSafeCents ||
        rawShareA < 0 ||
        rawShareB < 0 ||
        rawShareA + rawShareB != rawAmount) {
      throw const FormatException(
        'Soma das partes da despesa compartilhada não fecha o valor exato em centavos.',
      );
    }

    SpendingCategory? category;
    final rawCat = json['category'] as String?;
    if (rawCat != null && rawCat.isNotEmpty) {
      for (final c in SpendingCategory.values) {
        if (c.name == rawCat) {
          category = c;
          break;
        }
      }
    }

    final normalizedDay = DateTime(
      parsedDate.year,
      parsedDate.month,
      parsedDate.day,
    );
    final rawDedup = (json['dedupKey'] as String?)?.trim();
    final dedupKey = (rawDedup != null && rawDedup.isNotEmpty)
        ? rawDedup
        : computeSharedEntryDedupKey(
            date: normalizedDay,
            amountCents: rawAmount,
            payerId: payerId,
            description: description,
          );

    return SharedExpenseEntry(
      entryUuid: uuid,
      dedupKey: dedupKey,
      date: normalizedDay,
      description: description,
      amountCents: rawAmount,
      payerId: payerId,
      shareACents: rawShareA,
      shareBCents: rawShareB,
      updatedAtUtc: parsedUpdated,
      category: category,
      linkedTransactionId: (json['linkedTransactionId'] as num?)?.toInt(),
      splitModeUsed: SharedSplitMode.parse(json['splitModeUsed'] as String?),
      isDeleted: (json['isDeleted'] as bool?) ?? false,
    );
  }
}

/// Settlement transfer between household participants. Classified explicitly as
/// [TxKind.ownTransfer] (`countsAsSpending == false`) so monthly reimbursements
/// never inflate category spending totals (ADR-014, ADR-032).
class SharedSettlementRecord {
  const SharedSettlementRecord({
    required this.settlementUuid,
    required this.monthKey,
    required this.date,
    required this.fromParticipantId,
    required this.toParticipantId,
    required this.amountCents,
    required this.updatedAtUtc,
    this.note = 'Acerto mensal',
  });

  final String settlementUuid;
  final String monthKey;
  final DateTime date;
  final String fromParticipantId;
  final String toParticipantId;
  final int amountCents;
  final DateTime updatedAtUtc;
  final String note;

  TxKind get movementKind => TxKind.ownTransfer;

  bool get countsAsSpending => false;

  Transaction toTransferTransaction({
    required int id,
    required String accountId,
  }) => Transaction(
    id: id,
    accountId: accountId,
    date: DateTime(date.year, date.month, date.day),
    description: note.trim().isEmpty ? 'Acerto mensal compartilhado' : note,
    amountCents: -amountCents.abs(),
    kind: TxKind.ownTransfer,
    paymentMethod: PaymentMethod.pix,
    tags: const ['acerto-compartilhado'],
  );

  Map<String, dynamic> toJson() => {
    'settlementUuid': settlementUuid,
    'monthKey': monthKey,
    'date': DateTime(date.year, date.month, date.day).toIso8601String(),
    'fromParticipantId': fromParticipantId,
    'toParticipantId': toParticipantId,
    'amountCents': amountCents,
    'updatedAtUtc': updatedAtUtc.toUtc().toIso8601String(),
    'note': note,
  };

  factory SharedSettlementRecord.fromJsonStrict(Map<String, dynamic> json) {
    final uuid = (json['settlementUuid'] as String?)?.trim() ?? '';
    final monthKey = (json['monthKey'] as String?)?.trim() ?? '';
    final parsedDate = DateTime.tryParse((json['date'] as String?) ?? '');
    final parsedUpdated = DateTime.tryParse(
      (json['updatedAtUtc'] as String?) ?? '',
    )?.toUtc();
    final fromId = (json['fromParticipantId'] as String?)?.trim() ?? '';
    final toId = (json['toParticipantId'] as String?)?.trim() ?? '';
    final rawAmount = json['amountCents'];

    final validFrom =
        fromId == sharedParticipantAId || fromId == sharedParticipantBId;
    final validTo =
        toId == sharedParticipantAId || toId == sharedParticipantBId;
    if (uuid.isEmpty ||
        !RegExp(r'^\d{4}-\d{2}$').hasMatch(monthKey) ||
        parsedDate == null ||
        parsedUpdated == null ||
        !validFrom ||
        !validTo ||
        fromId == toId ||
        rawAmount is! int ||
        rawAmount <= 0 ||
        rawAmount > maxSafeCents) {
      throw const FormatException(
        'Registro de acerto mensal compartilhado inválido.',
      );
    }

    return SharedSettlementRecord(
      settlementUuid: uuid,
      monthKey: monthKey,
      date: DateTime(parsedDate.year, parsedDate.month, parsedDate.day),
      fromParticipantId: fromId,
      toParticipantId: toId,
      amountCents: rawAmount,
      updatedAtUtc: parsedUpdated,
      note: (json['note'] as String?)?.trim() ?? 'Acerto mensal',
    );
  }
}

class SharedMonthlySettlementSummary {
  const SharedMonthlySettlementSummary({
    required this.month,
    required this.monthKey,
    required this.entryCount,
    required this.totalSharedCents,
    required this.paidByACents,
    required this.paidByBCents,
    required this.fairShareACents,
    required this.fairShareBCents,
    required this.settledAToBCents,
    required this.settledBToACents,
    required this.netBalanceACents,
  });

  final DateTime month;
  final String monthKey;
  final int entryCount;
  final int totalSharedCents;
  final int paidByACents;
  final int paidByBCents;
  final int fairShareACents;
  final int fairShareBCents;
  final int settledAToBCents;
  final int settledBToACents;

  /// Positive means B owes A `netBalanceACents`; negative means A owes B
  /// `netBalanceACents.abs()`; zero means settled.
  final int netBalanceACents;

  int get totalSettledCents => settledAToBCents + settledBToACents;

  int get remainingDueCents => netBalanceACents.abs();

  bool get isSettled => netBalanceACents == 0;

  String? get debtorId => netBalanceACents > 0
      ? sharedParticipantBId
      : (netBalanceACents < 0 ? sharedParticipantAId : null);

  String? get creditorId => netBalanceACents > 0
      ? sharedParticipantAId
      : (netBalanceACents < 0 ? sharedParticipantBId : null);
}

class SharedDeltaMergeResult {
  const SharedDeltaMergeResult({
    required this.addedEntries,
    required this.updatedEntries,
    required this.skippedDuplicateEntries,
    required this.addedSettlements,
    required this.skippedDuplicateSettlements,
  });

  final int addedEntries;
  final int updatedEntries;
  final int skippedDuplicateEntries;
  final int addedSettlements;
  final int skippedDuplicateSettlements;

  int get totalApplied => addedEntries + updatedEntries + addedSettlements;
}

class SharedExpensesState {
  const SharedExpensesState({
    this.enabled = false,
    this.splitMode = SharedSplitMode.fiftyFifty,
    this.participantA = const SharedParticipant(
      id: sharedParticipantAId,
      displayName: 'Pessoa A',
      monthlyIncomeCents: 600000,
    ),
    this.participantB = const SharedParticipant(
      id: sharedParticipantBId,
      displayName: 'Pessoa B',
      monthlyIncomeCents: 400000,
    ),
    this.entries = const [],
    this.settlements = const [],
  });

  final bool enabled;
  final SharedSplitMode splitMode;
  final SharedParticipant participantA;
  final SharedParticipant participantB;
  final List<SharedExpenseEntry> entries;
  final List<SharedSettlementRecord> settlements;

  static String formatMonthKey(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-'
      '${month.month.toString().padLeft(2, '0')}';

  String nameFor(String participantId) =>
      participantId == sharedParticipantBId
      ? participantB.displayName
      : participantA.displayName;

  List<SharedExpenseEntry> activeEntriesForMonth(DateTime month) {
    final (from, to) = monthRange(month);
    final filtered = entries
        .where(
          (e) => !e.isDeleted && !e.date.isBefore(from) && e.date.isBefore(to),
        )
        .toList()
      ..sort(
        (a, b) => b.date != a.date
            ? b.date.compareTo(a.date)
            : b.entryUuid.compareTo(a.entryUuid),
      );
    return List.unmodifiable(filtered);
  }

  List<SharedSettlementRecord> settlementsForMonth(DateTime month) {
    final mk = formatMonthKey(month);
    final filtered = settlements.where((s) => s.monthKey == mk).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return List.unmodifiable(filtered);
  }

  SharedMonthlySettlementSummary computeMonthlySummary(DateTime month) {
    final normalizedMonth = DateTime(month.year, month.month);
    final mk = formatMonthKey(normalizedMonth);
    final monthEntries = activeEntriesForMonth(normalizedMonth);
    final monthSettlements = settlementsForMonth(normalizedMonth);

    var totalShared = 0;
    var paidA = 0;
    var paidB = 0;
    var fairA = 0;
    var fairB = 0;

    for (final entry in monthEntries) {
      totalShared += entry.amountCents;
      if (entry.payerId == sharedParticipantBId) {
        paidB += entry.amountCents;
      } else {
        paidA += entry.amountCents;
      }
      fairA += entry.shareACents;
      fairB += entry.shareBCents;
    }

    var settledAToB = 0;
    var settledBToA = 0;
    for (final s in monthSettlements) {
      if (s.fromParticipantId == sharedParticipantAId &&
          s.toParticipantId == sharedParticipantBId) {
        settledAToB += s.amountCents;
      } else if (s.fromParticipantId == sharedParticipantBId &&
          s.toParticipantId == sharedParticipantAId) {
        settledBToA += s.amountCents;
      }
    }

    final grossBalanceA = paidA - fairA;
    final netBalanceA = grossBalanceA - settledBToA + settledAToB;

    return SharedMonthlySettlementSummary(
      month: normalizedMonth,
      monthKey: mk,
      entryCount: monthEntries.length,
      totalSharedCents: totalShared,
      paidByACents: paidA,
      paidByBCents: paidB,
      fairShareACents: fairA,
      fairShareBCents: fairB,
      settledAToBCents: settledAToB,
      settledBToACents: settledBToA,
      netBalanceACents: netBalanceA,
    );
  }

  SharedExpensesState copyWith({
    bool? enabled,
    SharedSplitMode? splitMode,
    SharedParticipant? participantA,
    SharedParticipant? participantB,
    List<SharedExpenseEntry>? entries,
    List<SharedSettlementRecord>? settlements,
  }) => SharedExpensesState(
    enabled: enabled ?? this.enabled,
    splitMode: splitMode ?? this.splitMode,
    participantA: participantA ?? this.participantA,
    participantB: participantB ?? this.participantB,
    entries: entries == null ? this.entries : List.unmodifiable(entries),
    settlements: settlements == null
        ? this.settlements
        : List.unmodifiable(settlements),
  );

  /// Recomputes shares on active entries when household split mode or incomes
  /// are updated, preserving exact-cent totals on every entry.
  SharedExpensesState recalculateActiveEntryShares({DateTime? nowUtc}) {
    final ts = (nowUtc ?? DateTime.now()).toUtc();
    final updated = <SharedExpenseEntry>[];
    for (final entry in entries) {
      if (entry.isDeleted) {
        updated.add(entry);
        continue;
      }
      final split = computeExactSharedSplit(
        amountCents: entry.amountCents,
        mode: splitMode,
        incomeACents: participantA.monthlyIncomeCents,
        incomeBCents: participantB.monthlyIncomeCents,
        payerId: entry.payerId,
      );
      if (split.shareACents == entry.shareACents &&
          split.shareBCents == entry.shareBCents &&
          entry.splitModeUsed == splitMode) {
        updated.add(entry);
      } else {
        updated.add(
          entry.copyWith(
            shareACents: split.shareACents,
            shareBCents: split.shareBCents,
            splitModeUsed: splitMode,
            updatedAtUtc: ts,
          ),
        );
      }
    }
    return copyWith(entries: updated);
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'enabled': enabled,
    'splitMode': splitMode.name,
    'participantA': participantA.toJson(),
    'participantB': participantB.toJson(),
    'entries': [for (final e in entries) e.toJson()],
    'settlements': [for (final s in settlements) s.toJson()],
  };

  factory SharedExpensesState.fromJsonStrict(Map<String, dynamic> json) {
    final rawVersion = json['version'];
    if (rawVersion != null && rawVersion != 1) {
      throw const FormatException(
        'Versão de despesas compartilhadas não suportada.',
      );
    }
    final rawEnabled = json['enabled'];
    if (rawEnabled != null && rawEnabled is! bool) {
      throw const FormatException(
        'Campo "enabled" inválido em despesas compartilhadas.',
      );
    }
    final rawA = json['participantA'];
    final rawB = json['participantB'];
    if ((rawA != null && rawA is! Map<String, dynamic>) ||
        (rawB != null && rawB is! Map<String, dynamic>)) {
      throw const FormatException(
        'Participantes inválidos em despesas compartilhadas.',
      );
    }
    final rawEntries = json['entries'];
    final rawSettlements = json['settlements'];
    if ((rawEntries != null && rawEntries is! List) ||
        (rawSettlements != null && rawSettlements is! List)) {
      throw const FormatException(
        'Lista de lançamentos compartilhados inválida.',
      );
    }

    final parsedEntries = <SharedExpenseEntry>[];
    for (final item in (rawEntries as List<dynamic>? ?? const [])) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException(
          'Item inválido em lançamentos compartilhados.',
        );
      }
      parsedEntries.add(SharedExpenseEntry.fromJsonStrict(item));
    }

    final parsedSettlements = <SharedSettlementRecord>[];
    for (final item in (rawSettlements as List<dynamic>? ?? const [])) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Item inválido em acertos mensais.');
      }
      parsedSettlements.add(SharedSettlementRecord.fromJsonStrict(item));
    }

    return SharedExpensesState(
      enabled: (rawEnabled as bool?) ?? false,
      splitMode: SharedSplitMode.parse(json['splitMode'] as String?),
      participantA: rawA is Map<String, dynamic>
          ? SharedParticipant.fromJsonStrict(
              rawA,
              expectedId: sharedParticipantAId,
              defaultName: 'Pessoa A',
            )
          : const SharedParticipant(
              id: sharedParticipantAId,
              displayName: 'Pessoa A',
              monthlyIncomeCents: 600000,
            ),
      participantB: rawB is Map<String, dynamic>
          ? SharedParticipant.fromJsonStrict(
              rawB,
              expectedId: sharedParticipantBId,
              defaultName: 'Pessoa B',
            )
          : const SharedParticipant(
              id: sharedParticipantBId,
              displayName: 'Pessoa B',
              monthlyIncomeCents: 400000,
            ),
      entries: List.unmodifiable(parsedEntries),
      settlements: List.unmodifiable(parsedSettlements),
    );
  }

  Map<String, dynamic> buildDeltaPayload({
    DateTime? month,
    DateTime? exportedAtUtc,
  }) {
    final List<SharedExpenseEntry> deltaEntries;
    final List<SharedSettlementRecord> deltaSettlements;
    if (month == null) {
      deltaEntries = entries;
      deltaSettlements = settlements;
    } else {
      final (from, to) = monthRange(month);
      final mk = formatMonthKey(month);
      deltaEntries = entries
          .where((e) => !e.date.isBefore(from) && e.date.isBefore(to))
          .toList(growable: false);
      deltaSettlements = settlements
          .where((s) => s.monthKey == mk)
          .toList(growable: false);
    }

    return {
      'app': 'GranaPaCa',
      'deltaVersion': 1,
      'exportedAtUtc': (exportedAtUtc ?? DateTime.now())
          .toUtc()
          .toIso8601String(),
      'splitMode': splitMode.name,
      'participantA': participantA.toJson(),
      'participantB': participantB.toJson(),
      'entries': [for (final e in deltaEntries) e.toJson()],
      'settlements': [for (final s in deltaSettlements) s.toJson()],
    };
  }

  /// Idempotently merges an authenticated delta payload by `entryUuid` +
  /// deterministic `dedupKey` + `updatedAtUtc` timestamp (ADR-032).
  (SharedExpensesState, SharedDeltaMergeResult) mergeDeltaPayload(
    Map<String, dynamic> deltaPayload,
  ) {
    if (deltaPayload['app'] != 'GranaPaCa' ||
        (deltaPayload['deltaVersion'] as num?)?.toInt() != 1) {
      throw const FormatException(
        'Pacote delta de despesas compartilhadas incompatível.',
      );
    }
    final rawEntries = deltaPayload['entries'];
    final rawSettlements = deltaPayload['settlements'];
    if (rawEntries is! List ||
        (rawSettlements != null && rawSettlements is! List)) {
      throw const FormatException(
        'Estrutura de itens inválida no pacote delta compartilhado.',
      );
    }

    final incomingEntries = <SharedExpenseEntry>[
      for (final item in rawEntries)
        if (item is Map<String, dynamic>)
          SharedExpenseEntry.fromJsonStrict(item)
        else
          throw const FormatException(
            'Lançamento malformado no pacote delta compartilhado.',
          ),
    ];
    final incomingSettlements = <SharedSettlementRecord>[
      for (final item in (rawSettlements ?? const <dynamic>[]))
        if (item is Map<String, dynamic>)
          SharedSettlementRecord.fromJsonStrict(item)
        else
          throw const FormatException(
            'Acerto mensal malformado no pacote delta compartilhado.',
          ),
    ];

    final byUuid = <String, SharedExpenseEntry>{
      for (final existing in entries) existing.entryUuid: existing,
    };
    final activeByDedupKey = <String, SharedExpenseEntry>{
      for (final existing in entries)
        if (!existing.isDeleted) existing.dedupKey: existing,
    };

    var addedEntries = 0;
    var updatedEntries = 0;
    var skippedEntries = 0;

    for (final incoming in incomingEntries) {
      final existingByUuid = byUuid[incoming.entryUuid];
      if (existingByUuid != null) {
        if (incoming.updatedAtUtc.isAfter(existingByUuid.updatedAtUtc)) {
          byUuid[incoming.entryUuid] = incoming;
          if (incoming.isDeleted) {
            activeByDedupKey.remove(incoming.dedupKey);
          } else {
            activeByDedupKey[incoming.dedupKey] = incoming;
          }
          updatedEntries++;
        } else {
          skippedEntries++;
        }
        continue;
      }

      final existingByDedup = activeByDedupKey[incoming.dedupKey];
      if (existingByDedup != null && !incoming.isDeleted) {
        skippedEntries++;
        continue;
      }

      byUuid[incoming.entryUuid] = incoming;
      if (!incoming.isDeleted) {
        activeByDedupKey[incoming.dedupKey] = incoming;
      }
      addedEntries++;
    }

    final settlementsByUuid = <String, SharedSettlementRecord>{
      for (final s in settlements) s.settlementUuid: s,
    };
    var addedSettlements = 0;
    var skippedSettlements = 0;

    for (final incoming in incomingSettlements) {
      final existing = settlementsByUuid[incoming.settlementUuid];
      if (existing != null) {
        if (incoming.updatedAtUtc.isAfter(existing.updatedAtUtc)) {
          settlementsByUuid[incoming.settlementUuid] = incoming;
          addedSettlements++;
        } else {
          skippedSettlements++;
        }
      } else {
        settlementsByUuid[incoming.settlementUuid] = incoming;
        addedSettlements++;
      }
    }

    final nextState = copyWith(
      enabled: true,
      entries: byUuid.values.toList(growable: false),
      settlements: settlementsByUuid.values.toList(growable: false),
    );
    return (
      nextState,
      SharedDeltaMergeResult(
        addedEntries: addedEntries,
        updatedEntries: updatedEntries,
        skippedDuplicateEntries: skippedEntries,
        addedSettlements: addedSettlements,
        skippedDuplicateSettlements: skippedSettlements,
      ),
    );
  }
}
