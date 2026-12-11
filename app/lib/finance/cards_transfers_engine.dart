import 'dart:math' as math;

import '../demo/demo_data.dart';
import 'model.dart';
import 'planning_queries.dart';
import 'queries.dart';

/// Per-card cycle summary and best-purchase-day insight (`GET /api/v1/cards/projection`).
class ProjectedCardSummary {
  const ProjectedCardSummary({
    required this.accountId,
    required this.accountName,
    required this.institutionName,
    this.lastFourDigits,
    required this.openBillCents,
    required this.currentBalanceCents,
    required this.closingDay,
    required this.dueDay,
    required this.bestPurchaseDay,
    required this.nextClosingOn,
    required this.nextDueOn,
    required this.daysUntilNextClosing,
    required this.isBestPurchaseWindow,
    required this.purchaseWindowAdvice,
  });

  final String accountId;
  final String accountName;
  final String institutionName;
  final String? lastFourDigits;
  final int openBillCents;
  final int currentBalanceCents;
  final int closingDay;
  final int dueDay;
  final int bestPurchaseDay;
  final String nextClosingOn;
  final String nextDueOn;
  final int daysUntilNextClosing;
  final bool isBestPurchaseWindow;
  final String purchaseWindowAdvice;

  factory ProjectedCardSummary.fromJson(Map<String, dynamic> json) =>
      ProjectedCardSummary(
        accountId: (json['accountId'] ?? '').toString(),
        accountName: (json['accountName'] as String?) ?? 'Cartão',
        institutionName: (json['institutionName'] as String?) ?? 'Banco',
        lastFourDigits: json['lastFourDigits'] as String?,
        openBillCents: (json['openBillCents'] as num?)?.toInt() ?? 0,
        currentBalanceCents:
            (json['currentBalanceCents'] as num?)?.toInt() ?? 0,
        closingDay: (json['closingDay'] as num?)?.toInt() ?? 28,
        dueDay: (json['dueDay'] as num?)?.toInt() ?? 10,
        bestPurchaseDay: (json['bestPurchaseDay'] as num?)?.toInt() ?? 29,
        nextClosingOn: (json['nextClosingOn'] as String?) ?? '',
        nextDueOn: (json['nextDueOn'] as String?) ?? '',
        daysUntilNextClosing:
            (json['daysUntilNextClosing'] as num?)?.toInt() ?? 0,
        isBestPurchaseWindow: (json['isBestPurchaseWindow'] as bool?) ?? false,
        purchaseWindowAdvice: (json['purchaseWindowAdvice'] as String?) ?? '',
      );
}

/// Deduplicated active installment purchase plan on a credit card.
class ActiveInstallmentPlan {
  const ActiveInstallmentPlan({
    required this.accountId,
    required this.accountName,
    required this.institutionName,
    required this.description,
    required this.merchantNormalized,
    required this.purchaseOn,
    required this.installmentAmountCents,
    required this.currentInstallment,
    required this.installmentTotal,
    required this.remainingInstallments,
    required this.remainingTotalCents,
    required this.nextInstallmentMonth,
    required this.lastInstallmentMonth,
  });

  final String accountId;
  final String accountName;
  final String institutionName;
  final String description;
  final String merchantNormalized;
  final String purchaseOn;
  final int installmentAmountCents;
  final int currentInstallment;
  final int installmentTotal;
  final int remainingInstallments;
  final int remainingTotalCents;
  final String nextInstallmentMonth;
  final String lastInstallmentMonth;

  factory ActiveInstallmentPlan.fromJson(Map<String, dynamic> json) =>
      ActiveInstallmentPlan(
        accountId: (json['accountId'] ?? '').toString(),
        accountName: (json['accountName'] as String?) ?? 'Cartão',
        institutionName: (json['institutionName'] as String?) ?? 'Banco',
        description: (json['description'] as String?) ?? '',
        merchantNormalized: (json['merchantNormalized'] as String?) ?? '',
        purchaseOn: (json['purchaseOn'] as String?) ?? '',
        installmentAmountCents:
            (json['installmentAmountCents'] as num?)?.toInt() ?? 0,
        currentInstallment: (json['currentInstallment'] as num?)?.toInt() ?? 1,
        installmentTotal: (json['installmentTotal'] as num?)?.toInt() ?? 1,
        remainingInstallments:
            (json['remainingInstallments'] as num?)?.toInt() ?? 0,
        remainingTotalCents:
            (json['remainingTotalCents'] as num?)?.toInt() ?? 0,
        nextInstallmentMonth: (json['nextInstallmentMonth'] as String?) ?? '',
        lastInstallmentMonth: (json['lastInstallmentMonth'] as String?) ?? '',
      );
}

/// One projected month in the 6–12 month credit-card timeline.
class CardTimelineMonth {
  const CardTimelineMonth({
    required this.month,
    required this.recordedBillCents,
    required this.futureInstallmentsCents,
    required this.projectedTotalCents,
    required this.estimatedIncomeCents,
    required this.incomeCommitmentPercent,
    required this.commitmentStatus,
  });

  /// `"YYYY-MM"`.
  final String month;
  final int recordedBillCents;
  final int futureInstallmentsCents;
  final int projectedTotalCents;
  final int estimatedIncomeCents;
  final double incomeCommitmentPercent;

  /// `'healthy'` (`<= 30%`), `'attention'` (`<= 50%`), `'high'` (`> 50%`), or `'unknown'`.
  final String commitmentStatus;

  String get statusLabel => switch (commitmentStatus) {
    'healthy' => 'Saudável (≤ 30%)',
    'attention' => 'Atenção (30–50%)',
    'high' => 'Alto (> 50%)',
    _ => 'Sem renda base',
  };

  factory CardTimelineMonth.fromJson(Map<String, dynamic> json) =>
      CardTimelineMonth(
        month: (json['month'] as String?) ?? '',
        recordedBillCents: (json['recordedBillCents'] as num?)?.toInt() ?? 0,
        futureInstallmentsCents:
            (json['futureInstallmentsCents'] as num?)?.toInt() ?? 0,
        projectedTotalCents:
            (json['projectedTotalCents'] as num?)?.toInt() ?? 0,
        estimatedIncomeCents:
            (json['estimatedIncomeCents'] as num?)?.toInt() ?? 0,
        incomeCommitmentPercent:
            (json['incomeCommitmentPercent'] as num?)?.toDouble() ?? 0.0,
        commitmentStatus: (json['commitmentStatus'] as String?) ?? 'unknown',
      );
}

/// Reconciled bill entry avoiding double-counting of `card_payment` (ADR-014).
class ReconciledBillItem {
  const ReconciledBillItem({
    required this.billId,
    required this.accountId,
    required this.accountName,
    required this.periodMonth,
    required this.dueOn,
    required this.totalCents,
    required this.paidCents,
    required this.remainingCents,
    required this.isOpen,
    required this.status,
  });

  final String billId;
  final String accountId;
  final String accountName;
  final String periodMonth;
  final String dueOn;
  final int totalCents;
  final int paidCents;
  final int remainingCents;
  final bool isOpen;
  final String status;

  factory ReconciledBillItem.fromJson(Map<String, dynamic> json) =>
      ReconciledBillItem(
        billId: (json['billId'] ?? '').toString(),
        accountId: (json['accountId'] ?? '').toString(),
        accountName: (json['accountName'] as String?) ?? 'Cartão',
        periodMonth: (json['periodMonth'] as String?) ?? '',
        dueOn: (json['dueOn'] as String?) ?? '',
        totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
        paidCents: (json['paidCents'] as num?)?.toInt() ?? 0,
        remainingCents: (json['remainingCents'] as num?)?.toInt() ?? 0,
        isOpen: (json['isOpen'] as bool?) ?? false,
        status: (json['status'] as String?) ?? 'open',
      );
}

class CardBillReconciliation {
  const CardBillReconciliation({
    required this.excludedCardPaymentsCents,
    required this.pairedPaymentsCount,
    required this.unpairedBankPaymentsCount,
    required this.bills,
  });

  final int excludedCardPaymentsCents;
  final int pairedPaymentsCount;
  final int unpairedBankPaymentsCount;
  final List<ReconciledBillItem> bills;

  factory CardBillReconciliation.fromJson(Map<String, dynamic> json) =>
      CardBillReconciliation(
        excludedCardPaymentsCents:
            (json['excludedCardPaymentsCents'] as num?)?.toInt() ?? 0,
        pairedPaymentsCount:
            (json['pairedPaymentsCount'] as num?)?.toInt() ?? 0,
        unpairedBankPaymentsCount:
            (json['unpairedBankPaymentsCount'] as num?)?.toInt() ?? 0,
        bills: ((json['bills'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ReconciledBillItem.fromJson)
            .toList(growable: false),
      );
}

/// Complete credit-card projection report (`CardProjectionResponse`).
class CardProjectionReport {
  const CardProjectionReport({
    required this.baseMonth,
    required this.monthsProjected,
    required this.estimatedMonthlyIncomeCents,
    required this.cards,
    required this.activeInstallments,
    required this.timeline,
    required this.reconciliation,
  });

  final String baseMonth;
  final int monthsProjected;
  final int estimatedMonthlyIncomeCents;
  final List<ProjectedCardSummary> cards;
  final List<ActiveInstallmentPlan> activeInstallments;
  final List<CardTimelineMonth> timeline;
  final CardBillReconciliation reconciliation;

  int get totalRemainingInstallmentsCents => activeInstallments.fold(
    0,
    (sum, item) => sum + item.remainingTotalCents,
  );

  factory CardProjectionReport.fromJson(Map<String, dynamic> json) =>
      CardProjectionReport(
        baseMonth: (json['baseMonth'] as String?) ?? '',
        monthsProjected: (json['monthsProjected'] as num?)?.toInt() ?? 6,
        estimatedMonthlyIncomeCents:
            (json['estimatedMonthlyIncomeCents'] as num?)?.toInt() ?? 0,
        cards: ((json['cards'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ProjectedCardSummary.fromJson)
            .toList(growable: false),
        activeInstallments:
            ((json['activeInstallments'] as List<dynamic>?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(ActiveInstallmentPlan.fromJson)
                .toList(growable: false),
        timeline: ((json['timeline'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CardTimelineMonth.fromJson)
            .toList(growable: false),
        reconciliation: CardBillReconciliation.fromJson(
          (json['reconciliation'] as Map<String, dynamic>?) ?? const {},
        ),
      );
}

/// Summary of one leg in a transfer pair or candidate (`GET /api/v1/transfers`).
class TransferLegSummary {
  const TransferLegSummary({
    required this.transactionId,
    required this.accountId,
    required this.accountName,
    required this.institutionName,
    required this.occurredOn,
    required this.description,
    required this.amountCents,
  });

  final String transactionId;
  final String accountId;
  final String accountName;
  final String institutionName;
  final String occurredOn;
  final String description;
  final int amountCents;

  factory TransferLegSummary.fromJson(Map<String, dynamic> json) =>
      TransferLegSummary(
        transactionId: (json['transactionId'] ?? '').toString(),
        accountId: (json['accountId'] ?? '').toString(),
        accountName: (json['accountName'] as String?) ?? 'Conta',
        institutionName: (json['institutionName'] as String?) ?? 'Banco',
        occurredOn: (json['occurredOn'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
      );
}

/// Active paired transfer between two distinct own accounts.
class LinkedTransferPair {
  const LinkedTransferPair({
    required this.linkId,
    required this.linkedAt,
    required this.amountCents,
    required this.outflow,
    required this.inflow,
  });

  final String linkId;
  final String linkedAt;
  final int amountCents;
  final TransferLegSummary outflow;
  final TransferLegSummary inflow;

  factory LinkedTransferPair.fromJson(Map<String, dynamic> json) =>
      LinkedTransferPair(
        linkId: (json['linkId'] ?? '').toString(),
        linkedAt: (json['linkedAt'] as String?) ?? '',
        amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
        outflow: TransferLegSummary.fromJson(
          (json['outflow'] as Map<String, dynamic>?) ?? const {},
        ),
        inflow: TransferLegSummary.fromJson(
          (json['inflow'] as Map<String, dynamic>?) ?? const {},
        ),
      );
}

/// Suggested candidate for internal transfer linking (`±3` days, opposite signs).
class TransferCandidatePair {
  const TransferCandidatePair({
    required this.candidateKey,
    required this.amountCents,
    required this.daysApart,
    required this.outflow,
    this.inflow,
    required this.reason,
  });

  final String candidateKey;
  final int amountCents;
  final int daysApart;
  final TransferLegSummary outflow;
  final TransferLegSummary? inflow;
  final String reason;

  bool get isPair => inflow != null;

  factory TransferCandidatePair.fromJson(Map<String, dynamic> json) {
    final rawOut = json['outflow'] as Map<String, dynamic>?;
    final rawIn = json['inflow'] as Map<String, dynamic>?;
    final single = json['transaction'] as Map<String, dynamic>?;
    final outflow = rawOut != null
        ? TransferLegSummary.fromJson(rawOut)
        : (single != null
              ? TransferLegSummary.fromJson(single)
              : const TransferLegSummary(
                  transactionId: '',
                  accountId: '',
                  accountName: '',
                  institutionName: '',
                  occurredOn: '',
                  description: '',
                  amountCents: 0,
                ));
    final inflow = rawIn != null ? TransferLegSummary.fromJson(rawIn) : null;
    return TransferCandidatePair(
      candidateKey:
          (json['candidateKey'] as String?) ??
          '${outflow.transactionId}:${inflow?.transactionId ?? 'single'}',
      amountCents:
          (json['amountCents'] as num?)?.toInt() ?? outflow.amountCents.abs(),
      daysApart: (json['daysApart'] as num?)?.toInt() ?? 0,
      outflow: outflow,
      inflow: inflow,
      reason:
          (json['reason'] as String?) ??
          'Mesmo valor em contas distintas em até 3 dias.',
    );
  }
}

/// Overview of neutralized own-account transfers (`InternalTransfersOverviewResponse`).
class InternalTransfersOverview {
  const InternalTransfersOverview({
    required this.linkedCount,
    required this.markedSingleCount,
    required this.candidatesCount,
    required this.neutralizedOutflowCents,
    required this.neutralizedInflowCents,
    required this.linkedPairs,
    required this.candidates,
  });

  final int linkedCount;
  final int markedSingleCount;
  final int candidatesCount;
  final int neutralizedOutflowCents;
  final int neutralizedInflowCents;
  final List<LinkedTransferPair> linkedPairs;
  final List<TransferCandidatePair> candidates;

  factory InternalTransfersOverview.fromJson(Map<String, dynamic> json) =>
      InternalTransfersOverview(
        linkedCount: (json['linkedCount'] as num?)?.toInt() ?? 0,
        markedSingleCount: (json['markedSingleCount'] as num?)?.toInt() ?? 0,
        candidatesCount: (json['candidatesCount'] as num?)?.toInt() ?? 0,
        neutralizedOutflowCents:
            (json['neutralizedOutflowCents'] as num?)?.toInt() ?? 0,
        neutralizedInflowCents:
            (json['neutralizedInflowCents'] as num?)?.toInt() ?? 0,
        linkedPairs: ((json['linkedPairs'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(LinkedTransferPair.fromJson)
            .toList(growable: false),
        candidates: ((json['candidates'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(TransferCandidatePair.fromJson)
            .toList(growable: false),
      );
}

/// Catalog entry for the 9 major Brazilian bank CSV/OFX import presets.
class BrBankPreset {
  const BrBankPreset({
    required this.bankCode,
    required this.shortLabel,
    required this.institutionName,
    required this.colorValue,
    required this.numericCodes,
    required this.aliases,
    required this.supportedFormatsLabel,
    required this.sampleCsv,
    this.defaultAccountKind = AccountKind.checking,
  });

  final String bankCode;
  final String shortLabel;
  final String institutionName;
  final int colorValue;
  final List<String> numericCodes;
  final List<String> aliases;
  final String supportedFormatsLabel;
  final String sampleCsv;
  final AccountKind defaultAccountKind;
}

const List<BrBankPreset> brBankPresets = [
  BrBankPreset(
    bankCode: '0260',
    shortLabel: 'Nubank',
    institutionName: 'Nubank',
    colorValue: 0xFF820AD1,
    numericCodes: ['0260', '260'],
    aliases: ['nubank', 'nu pagamentos', 'nu financeira', 'nu bank'],
    supportedFormatsLabel: 'CSV (Conta / Fatura) e OFX',
    sampleCsv:
        'Data,Valor,Identificador,Descrição\n'
        '15/03/2026,-48.90,nu-001,Compra no débito - Mercado Central\n'
        '18/03/2026,350.00,nu-002,Transferência recebida pelo Pix - Freela',
  ),
  BrBankPreset(
    bankCode: '341',
    shortLabel: 'Itaú',
    institutionName: 'Itaú',
    colorValue: 0xFFEC7000,
    numericCodes: ['341', '0341'],
    aliases: ['itau', 'itau unibanco', 'banco itau', 'itaucard'],
    supportedFormatsLabel: 'CSV (;) e OFX',
    sampleCsv:
        'Data;Lançamento;Ag. Origem;Valor (R\$)\n'
        '14/03/2026;RSHOP PADARIA CENTRAL;0001;-26,40\n'
        '20/03/2026;SISPAG SALARIO;0001;4.800,00',
  ),
  BrBankPreset(
    bankCode: '077',
    shortLabel: 'Inter',
    institutionName: 'Banco Inter',
    colorValue: 0xFFFF7A00,
    numericCodes: ['077', '0077', '77'],
    aliases: ['banco inter', 'inter s a', 'inter sa', 'intermedium', 'inter'],
    supportedFormatsLabel: 'CSV (com cabeçalho) e OFX',
    sampleCsv:
        'Extrato Conta Corrente;Banco Inter\n'
        'Conta;1234567-8\n'
        'Data Lançamento;Histórico;Descrição;Valor;Saldo\n'
        '16/03/2026;Compra no débito;Farmácia Vida;-64,20;1.240,80',
  ),
  BrBankPreset(
    bankCode: '237',
    shortLabel: 'Bradesco',
    institutionName: 'Bradesco',
    colorValue: 0xFFCC092F,
    numericCodes: ['237', '0237'],
    aliases: ['bradesco', 'banco bradesco', 'bradescard'],
    supportedFormatsLabel: 'CSV (Crédito/Débito) e OFX',
    sampleCsv:
        'Data;Histórico;Docto.;Crédito (R\$);Débito (R\$)\n'
        '12/03/2026;Conta de Energia;1042;;158,00\n'
        '22/03/2026;Pix Recebido;1099;420,00;',
  ),
  BrBankPreset(
    bankCode: '001',
    shortLabel: 'BB',
    institutionName: 'Banco do Brasil',
    colorValue: 0xFF0038A8,
    numericCodes: ['001', '0001', '1'],
    aliases: ['banco do brasil', 'bco do brasil', 'bb s a', 'bb sa'],
    supportedFormatsLabel: 'CSV (Tipo E/S) e OFX',
    sampleCsv:
        'Data;Dependência Origem;Histórico;Valor;Tipo Lançamento\n'
        '11/03/2026;1234;Compra com Cartão - Posto;190,00;Saída\n'
        '25/03/2026;1234;Pix Recebido Projeto;950,00;Entrada',
  ),
  BrBankPreset(
    bankCode: '033',
    shortLabel: 'Santander',
    institutionName: 'Santander',
    colorValue: 0xFFEC0000,
    numericCodes: ['033', '0033', '33'],
    aliases: ['santander', 'banco santander', 'santander brasil'],
    supportedFormatsLabel: 'CSV (;) e OFX',
    sampleCsv:
        'Data;Histórico;Valor\n'
        '13/03/2026;COMPRA CARTAO SUPERMERCADO;-312,45\n'
        '19/03/2026;PIX RECEBIDO REEMBOLSO;120,00',
  ),
  BrBankPreset(
    bankCode: '336',
    shortLabel: 'C6 Bank',
    institutionName: 'C6 Bank',
    colorValue: 0xFF242428,
    numericCodes: ['336', '0336'],
    aliases: ['c6 bank', 'banco c6', 'c6 s a', 'c6 sa', 'c6bank'],
    supportedFormatsLabel: 'CSV (Conta / Cartão) e OFX',
    sampleCsv:
        'Data Lançamento;Data Contábil;Título;Descrição;Entrada(R\$);Saída(R\$)\n'
        '17/03/2026;17/03/2026;Pix;Internet Fibra;;119,90\n'
        '21/03/2026;21/03/2026;Transferência;Reembolso;85,00;',
  ),
  BrBankPreset(
    bankCode: '348',
    shortLabel: 'XP',
    institutionName: 'XP',
    colorValue: 0xFF1C1C1E,
    numericCodes: ['348', '0348', '102', '0102'],
    aliases: ['banco xp', 'xp investimentos', 'xp cctvm', 'cartao xp', 'xp'],
    supportedFormatsLabel: 'CSV (Fatura / Conta) e OFX',
    sampleCsv:
        'Data;Estabelecimento;Portador;Valor;Parcela\n'
        '10/03/2026;Livraria Central;TITULAR;R\$ 74,80;-\n'
        '15/03/2026;Restaurante Serra;TITULAR;R\$ 89,50;-',
    defaultAccountKind: AccountKind.creditCard,
  ),
  BrBankPreset(
    bankCode: '208',
    shortLabel: 'BTG',
    institutionName: 'BTG Pactual',
    colorValue: 0xFF001E62,
    numericCodes: ['208', '0208'],
    aliases: ['btg pactual', 'banco btg', 'btg'],
    supportedFormatsLabel: 'CSV (Data e hora) e OFX',
    sampleCsv:
        'Data e hora;Transação;Descrição;Valor\n'
        '18/03/2026 14:22;Compra no débito;Padaria Bairro;-23,50\n'
        '24/03/2026 09:10;Pix recebido;Consultoria;650,00',
  ),
];

BrBankPreset? findBrBankPresetByCode(String? rawCode) {
  if (rawCode == null || rawCode.trim().isEmpty) return null;
  final digits = rawCode.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  final trimmed = digits.replaceFirst(RegExp(r'^0+'), '');
  if (trimmed.isEmpty) return null;
  for (final preset in brBankPresets) {
    for (final code in preset.numericCodes) {
      final codeTrimmed = code.replaceFirst(RegExp(r'^0+'), '');
      if (code == digits || codeTrimmed == trimmed) {
        return preset;
      }
    }
  }
  return null;
}

BrBankPreset? findBrBankPresetByText(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final norm = merchantKeyFor(text);
  if (norm.isEmpty) return null;
  for (final preset in brBankPresets) {
    for (final alias in preset.aliases) {
      if (RegExp('(?:^|\\s)${RegExp.escape(alias)}(?:\\s|\$)').hasMatch(norm)) {
        return preset;
      }
    }
  }
  return null;
}

String _formatYearMonth(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

String _formatIsoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _clampedDate(int year, int month, int desiredDay) {
  final targetMonth = DateTime(year, month, 1);
  final maxDay = DateTime(targetMonth.year, targetMonth.month + 1, 0).day;
  return DateTime(
    targetMonth.year,
    targetMonth.month,
    desiredDay.clamp(1, maxDay),
  );
}

int _monthIndex(int year, int month) => year * 12 + (month - 1);

DateTime _monthFromIndex(int idx) => DateTime(idx ~/ 12, (idx % 12) + 1, 1);

/// Deterministic offline credit-card bill & installment projection engine
/// aligned 1:1 with `GET /api/v1/cards/projection`.
CardProjectionReport projectCreditCards({
  required Dataset dataset,
  required List<EffectiveTransaction> effectiveTransactions,
  List<CardBill> syncedCardBills = const [],
  DateTime? baseMonth,
  int months = 6,
  String? accountId,
}) {
  final clampedMonths = months.clamp(1, 12);
  final today = dataset.today;
  final startMonth = DateTime(
    baseMonth?.year ?? today.year,
    baseMonth?.month ?? today.month,
    1,
  );
  final startIdx = _monthIndex(startMonth.year, startMonth.month);

  final plainTxs = [for (final t in effectiveTransactions) t.toTransaction()];
  final effectiveData = Dataset(
    banks: dataset.banks,
    accounts: dataset.accounts,
    transactions: plainTxs,
    today: today,
  );

  // Estimate monthly income from up to 3 recent months ending at startMonth
  var incomeSum = 0;
  var incomeMonths = 0;
  for (var offset = 0; offset < 3; offset++) {
    final m = DateTime(startMonth.year, startMonth.month - offset, 1);
    final (from, to) = monthRange(m);
    var mIncome = 0;
    for (final tx in plainTxs) {
      if (!tx.date.isBefore(from) && tx.date.isBefore(to) && isIncome(tx)) {
        mIncome += tx.amountCents;
      }
    }
    if (mIncome > 0) {
      incomeSum += mIncome;
      incomeMonths += 1;
    }
  }
  final estimatedIncomeCents = incomeMonths > 0
      ? (incomeSum ~/ incomeMonths)
      : 0;

  final cardAccounts = effectiveData.accounts
      .where(
        (a) =>
            a.kind == AccountKind.creditCard &&
            (accountId == null || a.id == accountId),
      )
      .toList(growable: false);

  final billsByCard = <String, List<CardBill>>{
    for (final card in cardAccounts)
      card.id: cardBills(
        effectiveData,
        card.id,
        syncedCardBills: syncedCardBills,
      ),
  };

  final projectedCards = <ProjectedCardSummary>[];
  for (final card in cardAccounts) {
    final bank = effectiveData.bank(card.bankId);
    final closingDay = (card.closingDay ?? 28).clamp(1, 31);
    final dueDay = (card.dueDay ?? 10).clamp(1, 31);
    final bills = billsByCard[card.id] ?? const [];
    final openBillCents = bills
        .where((b) => b.isOpen)
        .fold(0, (acc, b) => acc + b.totalCents);
    final currentBalance = accountBalanceCents(effectiveData, card);

    final thisMonthClosing = _clampedDate(today.year, today.month, closingDay);
    final lastClosing = today.isAfter(thisMonthClosing)
        ? thisMonthClosing
        : _clampedDate(today.year, today.month - 1, closingDay);
    final nextClosing = !today.isBefore(thisMonthClosing)
        ? (today.isAtSameMomentAs(thisMonthClosing)
              ? thisMonthClosing
              : _clampedDate(today.year, today.month + 1, closingDay))
        : thisMonthClosing;
    final nextDue = dueDay > closingDay
        ? _clampedDate(nextClosing.year, nextClosing.month, dueDay)
        : _clampedDate(nextClosing.year, nextClosing.month + 1, dueDay);

    final daysInClosingMonth = DateTime(
      nextClosing.year,
      nextClosing.month + 1,
      0,
    ).day;
    final bestPurchaseDay = closingDay >= daysInClosingMonth
        ? 1
        : closingDay + 1;
    final daysUntilClosing = math.max(0, nextClosing.difference(today).inDays);
    final daysSinceLastClosing = today.difference(lastClosing).inDays;
    final isBestWindow = daysSinceLastClosing > 0 && daysSinceLastClosing <= 5;

    final advice = isBestWindow
        ? 'Janela ótima aberta! A fatura fechou há poucos dias (melhor dia: $bestPurchaseDay) — compras agora ganham prazo máximo.'
        : 'Melhor dia de compra: dia $bestPurchaseDay (logo após o fechamento no dia $closingDay), ganhando máximo prazo até o vencimento.';

    projectedCards.add(
      ProjectedCardSummary(
        accountId: card.id,
        accountName: card.name,
        institutionName: bank.name,
        lastFourDigits: card.lastFourDigits,
        openBillCents: openBillCents,
        currentBalanceCents: currentBalance,
        closingDay: closingDay,
        dueDay: dueDay,
        bestPurchaseDay: bestPurchaseDay,
        nextClosingOn: _formatIsoDate(nextClosing),
        nextDueOn: _formatIsoDate(nextDue),
        daysUntilNextClosing: daysUntilClosing,
        isBestPurchaseWindow: isBestWindow,
        purchaseWindowAdvice: advice,
      ),
    );
  }

  // Deduplicate active installment plans (tolerating ±2 cents residual rounding)
  final cardIdSet = {for (final c in cardAccounts) c.id};
  final dedupPlans =
      <
        ({
          String accountId,
          String merchantNorm,
          String description,
          int anchorMonthIdx,
          int purchaseDay,
          int installmentTotal,
          int latestInstallmentNumber,
          int latestAmountCents,
          int latestMonthIdx,
        })
      >[];

  for (final tx in plainTxs) {
    if (!cardIdSet.contains(tx.accountId)) continue;
    if (tx.kind != TxKind.expense) continue;
    final inst = tx.installment;
    final total = tx.installmentCount;
    if (inst == null || total == null || total < 2 || inst < 1 || inst > total) {
      continue;
    }
    final amt = tx.amountCents.abs();
    if (amt <= 0) continue;

    final txMonthIdx = _monthIndex(tx.date.year, tx.date.month);
    final anchorIdx = txMonthIdx - (inst - 1);
    final merchantNorm = merchantKeyFor(tx.description);

    var matchedIdx = -1;
    for (var i = 0; i < dedupPlans.length; i++) {
      final p = dedupPlans[i];
      if (p.accountId == tx.accountId &&
          p.merchantNorm == merchantNorm &&
          p.installmentTotal == total &&
          p.anchorMonthIdx == anchorIdx &&
          (p.latestAmountCents - amt).abs() <= 2) {
        matchedIdx = i;
        break;
      }
    }

    if (matchedIdx == -1) {
      dedupPlans.add((
        accountId: tx.accountId,
        merchantNorm: merchantNorm,
        description: tx.description,
        anchorMonthIdx: anchorIdx,
        purchaseDay: tx.date.day,
        installmentTotal: total,
        latestInstallmentNumber: inst,
        latestAmountCents: amt,
        latestMonthIdx: txMonthIdx,
      ));
    } else {
      final existing = dedupPlans[matchedIdx];
      if (txMonthIdx >= existing.latestMonthIdx) {
        dedupPlans[matchedIdx] = (
          accountId: existing.accountId,
          merchantNorm: existing.merchantNorm,
          description: tx.description,
          anchorMonthIdx: existing.anchorMonthIdx,
          purchaseDay: existing.purchaseDay,
          installmentTotal: existing.installmentTotal,
          latestInstallmentNumber: inst,
          latestAmountCents: amt,
          latestMonthIdx: txMonthIdx,
        );
      }
    }
  }

  // Recorded bill cents per (cardId, monthIdx)
  final recordedByCardMonth = <(String, int), int>{};
  for (final card in cardAccounts) {
    for (final bill in billsByCard[card.id] ?? const <CardBill>[]) {
      final mIdx = _monthIndex(bill.year, bill.month);
      if (bill.totalCents > 0) {
        recordedByCardMonth[(card.id, mIdx)] = bill.totalCents;
      }
    }
  }

  final activePlans = <ActiveInstallmentPlan>[];
  for (final p in dedupPlans) {
    final lastMonthIdx = p.anchorMonthIdx + p.installmentTotal - 1;
    if (lastMonthIdx < startIdx) continue;

    // Count remaining future installments in months without a recorded bill
    var remainingCount = 0;
    int? firstUnrecordedIdx;
    for (var mIdx = startIdx; mIdx <= lastMonthIdx; mIdx++) {
      final hasRecordedBill = (recordedByCardMonth[(p.accountId, mIdx)] ?? 0) > 0;
      if (!hasRecordedBill) {
        remainingCount += 1;
        firstUnrecordedIdx ??= mIdx;
      }
    }
    if (remainingCount <= 0) continue;

    final card = effectiveData.account(p.accountId);
    final bank = effectiveData.bank(card.bankId);
    final anchorMonth = _monthFromIndex(p.anchorMonthIdx);
    final purchaseDate = _clampedDate(
      anchorMonth.year,
      anchorMonth.month,
      p.purchaseDay,
    );
    final currentInst = (startIdx - p.anchorMonthIdx + 1).clamp(
      0,
      p.installmentTotal,
    );
    final nextMonth = _monthFromIndex(firstUnrecordedIdx ?? startIdx);
    final lastMonth = _monthFromIndex(lastMonthIdx);

    activePlans.add(
      ActiveInstallmentPlan(
        accountId: card.id,
        accountName: card.name,
        institutionName: bank.name,
        description: p.description,
        merchantNormalized: p.merchantNorm,
        purchaseOn: _formatIsoDate(purchaseDate),
        installmentAmountCents: p.latestAmountCents,
        currentInstallment: currentInst,
        installmentTotal: p.installmentTotal,
        remainingInstallments: remainingCount,
        remainingTotalCents: remainingCount * p.latestAmountCents,
        nextInstallmentMonth: _formatYearMonth(nextMonth),
        lastInstallmentMonth: _formatYearMonth(lastMonth),
      ),
    );
  }

  activePlans.sort(
    (a, b) => b.remainingTotalCents.compareTo(a.remainingTotalCents),
  );

  // Build 6..12 month timeline without double-counting installments inside recorded bills
  final timeline = <CardTimelineMonth>[];
  for (var offset = 0; offset < clampedMonths; offset++) {
    final mIdx = startIdx + offset;
    final monthDate = _monthFromIndex(mIdx);
    var recordedCents = 0;
    var futureCents = 0;

    for (final card in cardAccounts) {
      final cardRecorded = recordedByCardMonth[(card.id, mIdx)] ?? 0;
      if (cardRecorded > 0) {
        recordedCents += cardRecorded;
      } else {
        for (final p in dedupPlans) {
          if (p.accountId != card.id) continue;
          final lastIdx = p.anchorMonthIdx + p.installmentTotal - 1;
          if (mIdx >= p.anchorMonthIdx && mIdx <= lastIdx) {
            futureCents += p.latestAmountCents;
          }
        }
      }
    }

    final projectedTotal = recordedCents + futureCents;
    final double pct;
    final String status;
    if (estimatedIncomeCents <= 0) {
      pct = 0.0;
      status = 'unknown';
    } else {
      final basisPoints =
          ((projectedTotal * 10000) + (estimatedIncomeCents ~/ 2)) ~/
          estimatedIncomeCents;
      pct = basisPoints / 100.0;
      if (projectedTotal * 100 <= estimatedIncomeCents * 30) {
        status = 'healthy';
      } else if (projectedTotal * 100 <= estimatedIncomeCents * 50) {
        status = 'attention';
      } else {
        status = 'high';
      }
    }

    timeline.add(
      CardTimelineMonth(
        month: _formatYearMonth(monthDate),
        recordedBillCents: recordedCents,
        futureInstallmentsCents: futureCents,
        projectedTotalCents: projectedTotal,
        estimatedIncomeCents: estimatedIncomeCents,
        incomeCommitmentPercent: pct,
        commitmentStatus: status,
      ),
    );
  }

  // Reconcile billPayment transactions (excluded from spending per ADR-014)
  final bankBillOutflows = <Transaction>[];
  final cardBillInflows = <Transaction>[];
  for (final tx in plainTxs) {
    if (tx.kind != TxKind.billPayment) continue;
    final acct = effectiveData.account(tx.accountId);
    if (acct.kind == AccountKind.creditCard && tx.amountCents > 0) {
      if (accountId == null || acct.id == accountId) {
        cardBillInflows.add(tx);
      }
    } else if (acct.kind != AccountKind.creditCard && tx.amountCents < 0) {
      bankBillOutflows.add(tx);
    }
  }

  final matchedInflowIds = <int>{};
  var pairedCount = 0;
  var unpairedBankCount = 0;
  var excludedCents = 0;

  for (final out in bankBillOutflows) {
    final targetAmt = out.amountCents.abs();
    Transaction? match;
    for (final inf in cardBillInflows) {
      if (matchedInflowIds.contains(inf.id)) continue;
      if (inf.amountCents == targetAmt &&
          (inf.date.difference(out.date).inDays).abs() <= 5) {
        match = inf;
        break;
      }
    }
    if (match != null) {
      matchedInflowIds.add(match.id);
      pairedCount += 1;
      excludedCents += targetAmt;
    } else if (accountId == null) {
      unpairedBankCount += 1;
      excludedCents += targetAmt;
    }
  }

  final reconciledBills = <ReconciledBillItem>[];
  for (final card in cardAccounts) {
    for (final b in (billsByCard[card.id] ?? const <CardBill>[]).take(4)) {
      final paidCents = b.isOpen ? 0 : b.totalCents;
      final remaining = math.max(0, b.totalCents - paidCents);
      reconciledBills.add(
        ReconciledBillItem(
          billId: 'bill-${card.id}-${b.year}-${b.month}',
          accountId: card.id,
          accountName: card.name,
          periodMonth: _formatIsoDate(DateTime(b.year, b.month, 1)),
          dueOn: _formatIsoDate(b.dueDate),
          totalCents: b.totalCents,
          paidCents: paidCents,
          remainingCents: remaining,
          isOpen: b.isOpen,
          status: b.isOpen ? 'open' : 'paid',
        ),
      );
    }
  }

  return CardProjectionReport(
    baseMonth: _formatYearMonth(startMonth),
    monthsProjected: clampedMonths,
    estimatedMonthlyIncomeCents: estimatedIncomeCents,
    cards: List.unmodifiable(projectedCards),
    activeInstallments: List.unmodifiable(activePlans),
    timeline: List.unmodifiable(timeline),
    reconciliation: CardBillReconciliation(
      excludedCardPaymentsCents: excludedCents,
      pairedPaymentsCount: pairedCount,
      unpairedBankPaymentsCount: unpairedBankCount,
      bills: List.unmodifiable(reconciledBills),
    ),
  );
}

/// Deterministic offline internal-transfer pair & candidate detector aligned
/// with `GET /api/v1/transfers`.
InternalTransfersOverview analyzeInternalTransfers({
  required Dataset dataset,
  required List<EffectiveTransaction> effectiveTransactions,
  Map<String, (int, int)> manualTransferLinks = const {},
  Set<String> dismissedTransferKeys = const {},
  DateTime? from,
  DateTime? to,
}) {
  final byId = <int, EffectiveTransaction>{
    for (final tx in effectiveTransactions) tx.id: tx,
  };

  bool inRange(DateTime d) {
    if (from != null && d.isBefore(from)) return false;
    if (to != null && !d.isBefore(to)) return false;
    return true;
  }

  TransferLegSummary buildLeg(EffectiveTransaction tx) {
    final acct = dataset.account(tx.accountId);
    final bank = dataset.bank(acct.bankId);
    return TransferLegSummary(
      transactionId: '${tx.id}',
      accountId: acct.id,
      accountName: acct.name,
      institutionName: bank.name,
      occurredOn: _formatIsoDate(tx.date),
      description: tx.description,
      amountCents: tx.amountCents,
    );
  }

  final pairedTxIds = <int>{};
  final linkedPairs = <LinkedTransferPair>[];

  // 1. Explicit manual links first
  for (final entry in manualTransferLinks.entries) {
    final (outId, inId) = entry.value;
    final outTx = byId[outId];
    final inTx = byId[inId];
    if (outTx == null || inTx == null) continue;
    if (!inRange(outTx.date) && !inRange(inTx.date)) continue;
    pairedTxIds
      ..add(outId)
      ..add(inId);
    linkedPairs.add(
      LinkedTransferPair(
        linkId: entry.key,
        linkedAt: _formatIsoDate(outTx.date),
        amountCents: outTx.amountCents.abs(),
        outflow: buildLeg(outTx),
        inflow: buildLeg(inTx),
      ),
    );
  }

  // 2. Auto-pair ownTransfer movements across distinct accounts within ±3 days
  final ownOutflows = effectiveTransactions
      .where(
        (t) =>
            t.kind == TxKind.ownTransfer &&
            t.amountCents < 0 &&
            !pairedTxIds.contains(t.id) &&
            inRange(t.date),
      )
      .toList(growable: false);
  final ownInflows = effectiveTransactions
      .where(
        (t) =>
            t.kind == TxKind.ownTransfer &&
            t.amountCents > 0 &&
            !pairedTxIds.contains(t.id),
      )
      .toList(growable: false);

  for (final outTx in ownOutflows) {
    final keyCheckPrefix = '${outTx.id}:';
    EffectiveTransaction? bestIn;
    var bestDays = 999;
    for (final inTx in ownInflows) {
      if (pairedTxIds.contains(inTx.id)) continue;
      if (inTx.accountId == outTx.accountId) continue;
      if (inTx.amountCents != -outTx.amountCents) continue;
      if (dismissedTransferKeys.contains('$keyCheckPrefix${inTx.id}')) continue;
      final days = (inTx.date.difference(outTx.date).inDays).abs();
      if (days <= 3 && days < bestDays) {
        bestDays = days;
        bestIn = inTx;
      }
    }
    if (bestIn != null) {
      pairedTxIds
        ..add(outTx.id)
        ..add(bestIn.id);
      linkedPairs.add(
        LinkedTransferPair(
          linkId: 'auto-${outTx.id}-${bestIn.id}',
          linkedAt: _formatIsoDate(outTx.date),
          amountCents: outTx.amountCents.abs(),
          outflow: buildLeg(outTx),
          inflow: buildLeg(bestIn),
        ),
      );
    }
  }

  // Count single own_transfer items and neutralized totals
  var markedSingleCount = 0;
  var neutralizedOutCents = 0;
  var neutralizedInCents = 0;
  for (final tx in effectiveTransactions) {
    if (tx.kind != TxKind.ownTransfer || !inRange(tx.date)) continue;
    if (!pairedTxIds.contains(tx.id)) {
      markedSingleCount += 1;
    }
    if (tx.amountCents < 0) {
      neutralizedOutCents += tx.amountCents.abs();
    } else if (tx.amountCents > 0) {
      neutralizedInCents += tx.amountCents;
    }
  }

  // 3. Candidate pairs (non-credit-card accounts, opposite signs, ±3 days, not yet both ownTransfer)
  final candidates = <TransferCandidatePair>[];
  final candidateUsedIds = <int>{...pairedTxIds};
  final potentialOutflows = effectiveTransactions
      .where((t) {
        if (candidateUsedIds.contains(t.id) || !inRange(t.date)) return false;
        if (t.amountCents >= 0 || t.kind == TxKind.billPayment) return false;
        final acct = dataset.account(t.accountId);
        return acct.kind != AccountKind.creditCard;
      })
      .toList(growable: false);

  final potentialInflows = effectiveTransactions
      .where((t) {
        if (candidateUsedIds.contains(t.id)) return false;
        if (t.amountCents <= 0 || t.kind == TxKind.billPayment) return false;
        final acct = dataset.account(t.accountId);
        return acct.kind != AccountKind.creditCard;
      })
      .toList(growable: false);

  for (final outTx in potentialOutflows) {
    EffectiveTransaction? bestIn;
    var bestDays = 999;
    for (final inTx in potentialInflows) {
      if (candidateUsedIds.contains(inTx.id)) continue;
      if (inTx.accountId == outTx.accountId) continue;
      if (inTx.amountCents != -outTx.amountCents) continue;
      if (outTx.kind == TxKind.ownTransfer && inTx.kind == TxKind.ownTransfer) {
        continue;
      }
      final candKey = '${outTx.id}:${inTx.id}';
      if (dismissedTransferKeys.contains(candKey)) continue;
      final days = (inTx.date.difference(outTx.date).inDays).abs();
      if (days <= 3 && days < bestDays) {
        bestDays = days;
        bestIn = inTx;
      }
    }
    if (bestIn != null) {
      candidateUsedIds
        ..add(outTx.id)
        ..add(bestIn.id);
      candidates.add(
        TransferCandidatePair(
          candidateKey: '${outTx.id}:${bestIn.id}',
          amountCents: outTx.amountCents.abs(),
          daysApart: bestDays,
          outflow: buildLeg(outTx),
          inflow: buildLeg(bestIn),
          reason: bestDays == 0
              ? 'Mesmo valor (${formatBrl(outTx.amountCents.abs())}) no mesmo dia entre contas próprias.'
              : 'Mesmo valor (${formatBrl(outTx.amountCents.abs())}) com $bestDays dia(s) de diferença entre contas próprias.',
        ),
      );
    } else {
      final normDesc = normalizeText(outTx.description);
      final looksSelfTransfer =
          outTx.kind != TxKind.ownTransfer &&
          (normDesc.contains('mesma titularidade') ||
              normDesc.contains('conta propria') ||
              normDesc.contains('entre contas'));
      final singleKey = '${outTx.id}:single';
      if (looksSelfTransfer && !dismissedTransferKeys.contains(singleKey)) {
        candidates.add(
          TransferCandidatePair(
            candidateKey: singleKey,
            amountCents: outTx.amountCents.abs(),
            daysApart: 0,
            outflow: buildLeg(outTx),
            reason:
                'Indício textual de transferência para conta própria externa.',
          ),
        );
      }
    }
  }

  return InternalTransfersOverview(
    linkedCount: linkedPairs.length,
    markedSingleCount: markedSingleCount,
    candidatesCount: candidates.length,
    neutralizedOutflowCents: neutralizedOutCents,
    neutralizedInflowCents: neutralizedInCents,
    linkedPairs: List.unmodifiable(linkedPairs),
    candidates: List.unmodifiable(candidates),
  );
}

const Set<String> _primaryDateHeaders = {
  'data',
  'date',
  'data lancamento',
  'data do lancamento',
  'data transacao',
  'data da transacao',
  'data movimento',
  'data operacao',
  'data compra',
  'data da compra',
  'data de compra',
  'data e hora',
  'data hora',
  'dt',
  'dt lancamento',
  'occurred on',
};

const Set<String> _secondaryDateHeaders = {
  'data contabil',
  'data do balancete',
  'data balancete',
};

const Set<String> _descriptionHeaders = {
  'descricao',
  'description',
  'historico',
  'lancamento',
  'estabelecimento',
  'titulo',
  'title',
  'memo',
  'detalhes',
  'nome',
  'discriminacao',
  'transacao',
};

const Set<String> _amountHeaders = {
  'valor',
  'amount',
  'valor r',
  'valor em r',
  'valor brl',
  'valor em brl',
  'valor em reais',
  'quantia',
  'montante',
  'valor total',
};

const Set<String> _creditHeaders = {
  'credito',
  'credito r',
  'entrada',
  'entrada r',
  'valor credito',
};

const Set<String> _debitHeaders = {
  'debito',
  'debito r',
  'saida',
  'saida r',
  'valor debito',
};

const Set<String> _typeHeaders = {
  'tipo',
  'tipo lancamento',
  'tipo de lancamento',
  'natureza',
  'd c',
  'dc',
};

const Set<String> _externalIdHeaders = {
  'id',
  'identificador',
  'fitid',
  'codigo',
  'codigo transacao',
  'external id',
};

const Set<String> _summaryRowLabels = {
  'saldo anterior',
  'saldo do dia',
  'saldo final',
  'saldo atual',
  'saldo disponivel',
  'saldo bloqueado',
  'saldo em conta',
  's a l d o',
  'total geral',
  'total de lancamentos',
  'total da fatura',
  'total fatura',
};

String _normHeader(String raw) => normalizeText(raw)
    .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

DateTime? _parseBrStatementDate(String raw) {
  final cleaned = raw.replaceAll('"', '').trim();
  if (cleaned.isEmpty) return null;
  final datePart = cleaned.split(RegExp(r'[\sT]+')).first;

  final brSlash = RegExp(r'^(\d{1,2})[\/\-](\d{1,2})[\/\-](\d{4})$')
      .firstMatch(datePart);
  if (brSlash != null) {
    final d = int.parse(brSlash.group(1)!);
    final m = int.parse(brSlash.group(2)!);
    final y = int.parse(brSlash.group(3)!);
    final dt = DateTime(y, m, d);
    return (dt.year == y && dt.month == m && dt.day == d) ? dt : null;
  }

  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(datePart);
  if (iso != null) {
    final y = int.parse(iso.group(1)!);
    final m = int.parse(iso.group(2)!);
    final d = int.parse(iso.group(3)!);
    final dt = DateTime(y, m, d);
    return (dt.year == y && dt.month == m && dt.day == d) ? dt : null;
  }
  return null;
}

List<String> _splitDelimitedRow(String line, String sep) {
  final out = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        buf.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch == sep && !inQuotes) {
      out.add(buf.toString().trim());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  out.add(buf.toString().trim());
  return out;
}

/// Parses Brazilian bank CSV (all 9 presets: `;`/`,`, institutional preamble,
/// single Valor or separate Crédito/Débito columns, D/C type column, and
/// credit-card bill positive-amount sign normalization) and OFX statements.
({
  List<Transaction> transactions,
  BrBankPreset? detectedPreset,
  AccountKind? detectedAccountKind,
})
parseBrBankStatement(
  String raw, {
  required String accountId,
  AccountKind? targetAccountKind,
  int startingId = 200000,
}) {
  final cleaned = raw.replaceFirst('\uFEFF', '').trim();
  if (cleaned.isEmpty) {
    return (
      transactions: const [],
      detectedPreset: null,
      detectedAccountKind: null,
    );
  }

  if (looksLikeOfx(cleaned)) {
    final bankIdMatch = RegExp(
      r'<BANKID>([^\r\n<]+)',
      caseSensitive: false,
    ).firstMatch(cleaned);
    final orgMatch = RegExp(
      r'<ORG>([^\r\n<]+)',
      caseSensitive: false,
    ).firstMatch(cleaned);
    final preset =
        findBrBankPresetByCode(bankIdMatch?.group(1)) ??
        findBrBankPresetByText(orgMatch?.group(1));
    final isCard = RegExp(
      r'<(?:CREDITCARDMSGSRSV1|CCSTMTTRNRS|CCSTMTRS|CCACCTFROM)>',
      caseSensitive: false,
    ).hasMatch(cleaned);
    final txs = parseStatementImport(
      cleaned,
      accountId: accountId,
      startingId: startingId,
    );
    return (
      transactions: txs,
      detectedPreset: preset,
      detectedAccountKind: isCard
          ? AccountKind.creditCard
          : AccountKind.checking,
    );
  }

  final lines = cleaned
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList(growable: false);
  if (lines.isEmpty) {
    return (
      transactions: const [],
      detectedPreset: null,
      detectedAccountKind: null,
    );
  }

  var semiCount = 0;
  var commaCount = 0;
  for (final l in lines.take(10)) {
    semiCount += ';'.allMatches(l).length;
    commaCount += ','.allMatches(l).length;
  }
  final candidates = semiCount >= commaCount ? [';', ','] : [',', ';'];

  String? chosenSep;
  var headerIdx = -1;
  var dateCol = -1;
  var descCol = -1;
  var secDescCol = -1;
  var amtCol = -1;
  var creditCol = -1;
  var debitCol = -1;
  var typeCol = -1;
  var idCol = -1;
  var headerSet = <String>{};

  for (final sep in candidates) {
    final scanLimit = math.min(lines.length, 30);
    for (var r = 0; r < scanLimit; r++) {
      final cols = _splitDelimitedRow(lines[r], sep);
      if (cols.length < 3) continue;
      var dCol = -1;
      var fbDateCol = -1;
      var dsCol = -1;
      var ds2Col = -1;
      var aCol = -1;
      var cCol = -1;
      var dbCol = -1;
      var tCol = -1;
      var eCol = -1;
      final norms = <String>{};

      for (var c = 0; c < cols.length; c++) {
        final nh = _normHeader(cols[c]);
        norms.add(nh);
        if (dCol < 0 && _primaryDateHeaders.contains(nh)) {
          dCol = c;
        } else if (fbDateCol < 0 && _secondaryDateHeaders.contains(nh)) {
          fbDateCol = c;
        } else if (_descriptionHeaders.contains(nh)) {
          if (dsCol < 0) {
            dsCol = c;
          } else if (ds2Col < 0) {
            ds2Col = c;
          }
        } else if (aCol < 0 && _amountHeaders.contains(nh)) {
          aCol = c;
        } else if (cCol < 0 && _creditHeaders.contains(nh)) {
          cCol = c;
        } else if (dbCol < 0 && _debitHeaders.contains(nh)) {
          dbCol = c;
        } else if (tCol < 0 && _typeHeaders.contains(nh)) {
          tCol = c;
        } else if (eCol < 0 && _externalIdHeaders.contains(nh)) {
          eCol = c;
        }
      }

      final resolvedDate = dCol >= 0 ? dCol : fbDateCol;
      final hasAmt = aCol >= 0 || (cCol >= 0 && dbCol >= 0);
      if (resolvedDate >= 0 && dsCol >= 0 && hasAmt) {
        chosenSep = sep;
        headerIdx = r;
        dateCol = resolvedDate;
        descCol = dsCol;
        secDescCol = ds2Col;
        amtCol = aCol;
        creditCol = cCol;
        debitCol = dbCol;
        typeCol = tCol;
        idCol = eCol;
        headerSet = norms;
        break;
      }
    }
    if (chosenSep != null) break;
  }

  // Fallback for headerless 3-column CSV (data,descricao,valor)
  if (chosenSep == null) {
    final txs = parseStatementImport(
      cleaned,
      accountId: accountId,
      startingId: startingId,
    );
    return (
      transactions: txs,
      detectedPreset: null,
      detectedAccountKind: targetAccountKind,
    );
  }

  BrBankPreset? detectedPreset;
  AccountKind? detectedKind;
  for (var r = 0; r < headerIdx; r++) {
    detectedPreset ??= findBrBankPresetByText(lines[r]);
    final nl = _normHeader(lines[r]);
    if (detectedKind == null) {
      if (nl.contains('fatura') || nl.contains('cartao')) {
        detectedKind = AccountKind.creditCard;
      } else if (nl.contains('poupanca')) {
        detectedKind = AccountKind.savings;
      } else if (nl.contains('conta corrente')) {
        detectedKind = AccountKind.checking;
      }
    }
  }

  var isCardBillPreset = false;
  if (headerSet.contains('date') &&
      headerSet.contains('title') &&
      headerSet.contains('amount')) {
    detectedPreset ??= findBrBankPresetByCode('0260');
    detectedKind ??= AccountKind.creditCard;
    isCardBillPreset = true;
  } else if (headerSet.contains('identificador') &&
      headerSet.contains('descricao')) {
    detectedPreset ??= findBrBankPresetByCode('0260');
    detectedKind ??= AccountKind.checking;
  } else if (headerSet.contains('data de compra') &&
      (headerSet.contains('nome no cartao') ||
          headerSet.contains('final do cartao'))) {
    detectedPreset ??= findBrBankPresetByCode('336');
    detectedKind ??= AccountKind.creditCard;
    isCardBillPreset = true;
  } else if (headerSet.contains('data contabil') &&
      headerSet.contains('titulo')) {
    detectedPreset ??= findBrBankPresetByCode('336');
    detectedKind ??= AccountKind.checking;
  } else if (headerSet.contains('estabelecimento') &&
      headerSet.contains('portador') &&
      headerSet.contains('parcela')) {
    detectedPreset ??= findBrBankPresetByCode('348');
    detectedKind ??= AccountKind.creditCard;
    isCardBillPreset = true;
  } else if (headerSet.contains('data e hora') &&
      headerSet.contains('transacao')) {
    detectedPreset ??= findBrBankPresetByCode('208');
    detectedKind ??= AccountKind.checking;
  } else if (headerSet.contains('historico') &&
      headerSet.contains('descricao') &&
      headerSet.contains('saldo')) {
    detectedPreset ??= findBrBankPresetByCode('077');
    detectedKind ??= AccountKind.checking;
  } else if (headerSet.contains('tipo lancamento')) {
    detectedPreset ??= findBrBankPresetByCode('001');
    detectedKind ??= AccountKind.checking;
  } else if (creditCol >= 0 && debitCol >= 0) {
    detectedPreset ??= findBrBankPresetByCode('237');
    detectedKind ??= AccountKind.checking;
  } else if (headerSet.contains('ag origem')) {
    detectedPreset ??= findBrBankPresetByCode('341');
    detectedKind ??= AccountKind.checking;
  }

  final rawEntries =
      <({DateTime date, String description, int cents, String? fitId})>[];

  for (var r = headerIdx + 1; r < lines.length; r++) {
    final cols = _splitDelimitedRow(lines[r], chosenSep);
    final rawDate = dateCol < cols.length ? cols[dateCol] : '';
    final pDesc = descCol < cols.length ? cols[descCol] : '';
    final sDesc = (secDescCol >= 0 && secDescCol < cols.length)
        ? cols[secDescCol]
        : '';
    final combinedDesc = (pDesc.isNotEmpty && sDesc.isNotEmpty)
        ? (sDesc.toLowerCase().contains(pDesc.toLowerCase())
              ? sDesc
              : (pDesc.toLowerCase().contains(sDesc.toLowerCase())
                    ? pDesc
                    : '$pDesc - $sDesc'))
        : (pDesc.isNotEmpty ? pDesc : sDesc);

    final normDesc = _normHeader(combinedDesc);
    if (_summaryRowLabels.contains(normDesc)) continue;
    final parsedDate = _parseBrStatementDate(rawDate);
    if (parsedDate == null || combinedDesc.isEmpty) continue;

    int? cents;
    if (amtCol >= 0 && amtCol < cols.length) {
      cents = parseBrlToCents(cols[amtCol]);
      if (cents != null && typeCol >= 0 && typeCol < cols.length) {
        final tNorm = _normHeader(cols[typeCol]);
        if (const {
          'd',
          'debito',
          'saida',
          's',
          'compra',
          'pagamento',
        }.contains(tNorm)) {
          cents = -cents.abs();
        } else if (const {'c', 'credito', 'entrada', 'e'}.contains(tNorm)) {
          cents = cents.abs();
        }
      }
    } else if (creditCol >= 0 && debitCol >= 0) {
      final rawCred = creditCol < cols.length ? cols[creditCol] : '';
      final rawDeb = debitCol < cols.length ? cols[debitCol] : '';
      final credCents = (rawCred.isEmpty || rawCred == '-')
          ? null
          : parseBrlToCents(rawCred);
      final debCents = (rawDeb.isEmpty || rawDeb == '-')
          ? null
          : parseBrlToCents(rawDeb);
      if (credCents != null && credCents != 0) {
        cents = credCents.abs();
      } else if (debCents != null && debCents != 0) {
        cents = -debCents.abs();
      }
    }

    if (cents == null || cents == 0) continue;
    final rawFitId = (idCol >= 0 && idCol < cols.length && cols[idCol].isNotEmpty)
        ? cols[idCol]
        : null;
    rawEntries.add((
      date: parsedDate,
      description: combinedDesc,
      cents: cents,
      fitId: rawFitId,
    ));
  }

  final effectiveKind = targetAccountKind ?? detectedKind;
  if ((isCardBillPreset || effectiveKind == AccountKind.creditCard) &&
      rawEntries.isNotEmpty) {
    var posCount = 0;
    var negCount = 0;
    for (final e in rawEntries) {
      final nd = _normHeader(e.description);
      if (nd.contains('pagamento') || nd.contains('estorno')) continue;
      if (e.cents > 0) posCount++;
      if (e.cents < 0) negCount++;
    }
    if (posCount > negCount) {
      for (var i = 0; i < rawEntries.length; i++) {
        final cur = rawEntries[i];
        rawEntries[i] = (
          date: cur.date,
          description: cur.description,
          cents: -cur.cents,
          fitId: cur.fitId,
        );
      }
    }
  }

  var nextId = startingId;
  final out = <Transaction>[];
  for (final e in rawEntries) {
    final nd = _normHeader(e.description);
    final isBillPay =
        nd.contains('pagamento de fatura') ||
        nd.contains('pagamento da fatura') ||
        (effectiveKind == AccountKind.creditCard &&
            e.cents > 0 &&
            nd.contains('pagamento recebido'));
    final kind = isBillPay
        ? TxKind.billPayment
        : (e.cents < 0 ? TxKind.expense : TxKind.income);

    out.add(
      Transaction(
        id: nextId++,
        accountId: accountId,
        date: e.date,
        description: e.description,
        amountCents: e.cents,
        kind: kind,
        paymentMethod: effectiveKind == AccountKind.creditCard
            ? PaymentMethod.credit
            : PaymentMethod.other,
        externalFitId: e.fitId,
      ),
    );
  }

  return (
    transactions: List.unmodifiable(out),
    detectedPreset: detectedPreset,
    detectedAccountKind: detectedKind,
  );
}
