import 'dart:convert';
import 'dart:math' as math;

import '../demo/demo_data.dart';
import 'model.dart';
import 'queries.dart';
import 'taxonomy.dart';

/// Official 9-UF SEFAZ portal catalogue aligned 1:1 with backend `NfceParser.cs`.
const List<String> supportedNfceUfs = [
  'ES',
  'SP',
  'RJ',
  'MG',
  'PR',
  'RS',
  'BA',
  'SC',
  'DF',
];

const Map<String, List<String>> sefazPortalsByUf = {
  'ES': ['app.sefaz.es.gov.br'],
  'SP': ['www.nfce.fazenda.sp.gov.br', 'nfce.fazenda.sp.gov.br'],
  'RJ': ['www4.fazenda.rj.gov.br', 'consultadfe.fazenda.rj.gov.br'],
  'MG': ['portalsped.fazenda.mg.gov.br', 'nfce.fazenda.mg.gov.br'],
  'PR': ['www.fazenda.pr.gov.br', 'sped.fazenda.pr.gov.br'],
  'RS': ['www.sefaz.rs.gov.br', 'dfe-portal.svrs.rs.gov.br'],
  'BA': ['nfe.sefaz.ba.gov.br', 'sefaz.ba.gov.br'],
  'SC': ['sat.sef.sc.gov.br', 'www.sef.sc.gov.br'],
  'DF': ['dec.fazenda.df.gov.br', 'www.fazenda.df.gov.br'],
};

const Map<String, String> ibgeUfCodeNames = {
  '11': 'RO',
  '12': 'AC',
  '13': 'AM',
  '14': 'RR',
  '15': 'PA',
  '16': 'AP',
  '17': 'TO',
  '21': 'MA',
  '22': 'PI',
  '23': 'CE',
  '24': 'RN',
  '25': 'PB',
  '26': 'PE',
  '27': 'AL',
  '28': 'SE',
  '29': 'BA',
  '31': 'MG',
  '32': 'ES',
  '33': 'RJ',
  '35': 'SP',
  '41': 'PR',
  '42': 'SC',
  '43': 'RS',
  '50': 'MS',
  '51': 'MT',
  '52': 'GO',
  '53': 'DF',
};

const Map<String, String> ibgeCodeByUf = {
  'RO': '11',
  'AC': '12',
  'AM': '13',
  'RR': '14',
  'PA': '15',
  'AP': '16',
  'TO': '17',
  'MA': '21',
  'PI': '22',
  'CE': '23',
  'RN': '24',
  'PB': '25',
  'PE': '26',
  'AL': '27',
  'SE': '28',
  'BA': '29',
  'MG': '31',
  'ES': '32',
  'RJ': '33',
  'SP': '35',
  'PR': '41',
  'SC': '42',
  'RS': '43',
  'MS': '50',
  'MT': '51',
  'GO': '52',
  'DF': '53',
};

/// Resolves the Brazilian UF abbreviation from a SEFAZ portal hostname.
String? resolveUfFromSefazHost(String? host) {
  if (host == null || host.trim().isEmpty) return null;
  final lower = host.trim().toLowerCase();
  for (final entry in sefazPortalsByUf.entries) {
    for (final portal in entry.value) {
      if (lower == portal || lower.endsWith('.$portal')) {
        return entry.key;
      }
    }
  }
  final govMatch = RegExp(r'\.([a-z]{2})\.gov\.br$').firstMatch(lower);
  if (govMatch != null) {
    final candidate = govMatch.group(1)!.toUpperCase();
    if (ibgeCodeByUf.containsKey(candidate)) return candidate;
  }
  return null;
}

/// Resolves the UF abbreviation from a 44-digit NFC-e access key.
String? resolveUfFromAccessKey(String? accessKey) {
  if (accessKey == null || accessKey.length < 2) return null;
  return ibgeUfCodeNames[accessKey.substring(0, 2)];
}

/// Extracts the 14-digit issuer CNPJ from a 44-digit NFC-e access key.
String? extractCnpjFromAccessKey(String? accessKey) {
  if (accessKey == null || !RegExp(r'^\d{44}$').hasMatch(accessKey)) {
    return null;
  }
  return accessKey.substring(6, 20);
}

/// Generates a synthetic NFC-e 4.00 XML sample for any of the 9 supported UFs
/// using synthetic dummy CNPJ `00000000000191` (zero PII).
String buildSampleNfceXmlForUf(String uf) {
  final normalizedUf = ibgeCodeByUf.containsKey(uf.toUpperCase())
      ? uf.toUpperCase()
      : 'ES';
  final cUf = ibgeCodeByUf[normalizedUf] ?? '32';
  final portal =
      (sefazPortalsByUf[normalizedUf] ?? const ['app.sefaz.es.gov.br']).first;
  // 44 digits: cUF(2) + AAMM(4) + CNPJ(14) + mod(2) + serie(3) + nNF(9) + tpEmis(1) + cNF(8) + cDV(1)
  final keyPrefix = '${cUf}26030000000000019165001000001234112345678';
  final dv = _computeMod11Verifier(keyPrefix);
  final accessKey = '$keyPrefix$dv';
  return '''
<nfeProc versao="4.00" xmlns="http://www.portalfiscal.inf.br/nfe">
  <NFe>
    <infNFe Id="NFe$accessKey" versao="4.00">
      <ide>
        <cUF>$cUf</cUF>
        <mod>65</mod>
        <dhEmi>2026-03-22T14:30:00-03:00</dhEmi>
      </ide>
      <emit>
        <CNPJ>00000000000191</CNPJ>
        <xNome>Mercado Exemplo $normalizedUf Ltda</xNome>
        <enderEmit><UF>$normalizedUf</UF></enderEmit>
      </emit>
      <det nItem="1">
        <prod>
          <xProd>Arroz Integral 5kg</xProd>
          <NCM>10063021</NCM>
          <qCom>1.0000</qCom>
          <vProd>32.90</vProd>
        </prod>
      </det>
      <det nItem="2">
        <prod>
          <xProd>Detergente Neutro</xProd>
          <NCM>34022000</NCM>
          <qCom>3.0000</qCom>
          <vProd>11.70</vProd>
        </prod>
      </det>
      <det nItem="3">
        <prod>
          <xProd>Dipirona 500mg Comprimido</xProd>
          <NCM>30049099</NCM>
          <qCom>1.0000</qCom>
          <vProd>15.40</vProd>
        </prod>
      </det>
      <total>
        <ICMSTot>
          <vProd>60.00</vProd>
          <vDesc>3.00</vDesc>
          <vNF>57.00</vNF>
        </ICMSTot>
      </total>
    </infNFe>
    <infNFeSupl>
      <qrCode>https://$portal/consulta?p=$accessKey|2|1|1|A1B2C3D4</qrCode>
    </infNFeSupl>
  </NFe>
</nfeProc>''';
}

int _computeMod11Verifier(String digits43) {
  var weight = 2;
  var sum = 0;
  for (var i = digits43.length - 1; i >= 0; i--) {
    sum += (digits43.codeUnitAt(i) - 0x30) * weight;
    weight = weight == 9 ? 2 : weight + 1;
  }
  final rem = sum % 11;
  return (rem == 0 || rem == 1) ? 0 : (11 - rem);
}

const List<(String, SpendingCategory)> _ncmPrefixRules = [
  ('271119', SpendingCategory.housing),
  ('271121', SpendingCategory.transport),
  ('340111', SpendingCategory.shopping),
  ('340119', SpendingCategory.housing),
  ('392321', SpendingCategory.housing),
  ('392329', SpendingCategory.housing),
  ('401692', SpendingCategory.education),
  ('2501', SpendingCategory.food),
  ('2710', SpendingCategory.transport),
  ('3003', SpendingCategory.health),
  ('3004', SpendingCategory.health),
  ('3303', SpendingCategory.shopping),
  ('3304', SpendingCategory.shopping),
  ('3305', SpendingCategory.shopping),
  ('3306', SpendingCategory.health),
  ('3307', SpendingCategory.shopping),
  ('3402', SpendingCategory.housing),
  ('3808', SpendingCategory.housing),
  ('4011', SpendingCategory.transport),
  ('4012', SpendingCategory.transport),
  ('4013', SpendingCategory.transport),
  ('4202', SpendingCategory.shopping),
  ('4802', SpendingCategory.education),
  ('4818', SpendingCategory.housing),
  ('4820', SpendingCategory.education),
  ('6302', SpendingCategory.housing),
  ('7323', SpendingCategory.housing),
  ('7615', SpendingCategory.housing),
  ('8471', SpendingCategory.shopping),
  ('8506', SpendingCategory.housing),
  ('8517', SpendingCategory.shopping),
  ('8518', SpendingCategory.shopping),
  ('8539', SpendingCategory.housing),
  ('8708', SpendingCategory.transport),
  ('8712', SpendingCategory.leisure),
  ('9004', SpendingCategory.shopping),
  ('9018', SpendingCategory.health),
  ('9021', SpendingCategory.health),
  ('9025', SpendingCategory.health),
  ('9101', SpendingCategory.shopping),
  ('9102', SpendingCategory.shopping),
  ('9603', SpendingCategory.housing),
  ('9608', SpendingCategory.education),
  ('9609', SpendingCategory.education),
];

/// Classifies an NFC-e item by product description and optional NCM code,
/// mirroring backend `NfceParser.cs`.
(SpendingCategory, Essentiality) classifyNfceReceiptItem(
  String productName, {
  String? ncm,
}) {
  final norm = normalizeText(productName);
  if (RegExp(
    r'dipirona|remedio|medicamento|paracetamol|ibuprofeno|farmacia|drogaria|vitamina|analgesico|comprimido|capsula|curativo|colirio|pomada|xarope|antibiotico|antialergico|creme dental|escova dental|fio dental|absorvente|fralda',
  ).hasMatch(norm)) {
    return (SpendingCategory.health, Essentiality.essential);
  }
  if (RegExp(
    r'gasolina|etanol|diesel|gnv|combustivel|oleo motor|pneu|estacionamento|pedagio|lavagem|lubrificante',
  ).hasMatch(norm)) {
    return (SpendingCategory.transport, Essentiality.important);
  }
  if (RegExp(
    r'detergente|sabao|amaciante|limpeza|papel higienico|papel toalha|desinfetante|agua sanitaria|esponja|vassoura|rodo|saco de lixo|lampada|pilha|alvejante|cloro|guardanapo|alcool 70',
  ).hasMatch(norm)) {
    return (SpendingCategory.housing, Essentiality.essential);
  }
  if (RegExp(
    r'livro|caderno|caneta|lapis|borracha|mochila|estojo|papel a4|sulfite|apostila|papelaria|escolar|dicionario',
  ).hasMatch(norm)) {
    return (SpendingCategory.education, Essentiality.important);
  }
  if (RegExp(
    r'ingresso|cinema|teatro|brinquedo|baralho|bicicleta|camping|pipoca|parque|show',
  ).hasMatch(norm)) {
    return (SpendingCategory.leisure, Essentiality.flexible);
  }
  if (RegExp(
    r'cerveja|vinho|refrigerante|chocolate|sorvete|doce|salgadinho|biscoito|bolacha|pizza|hamburguer',
  ).hasMatch(norm)) {
    return (SpendingCategory.food, Essentiality.flexible);
  }
  if (RegExp(
    r'arroz|feijao|leite|pao|cafe|acucar|fruta|verdura|legume|ovo|carne|frango|peixe|queijo|presunto|hortifruti|oleo|azeite|manteiga|iogurte|macarrao|farinha|aveia|salada|batata|tomate|banana|maca|laranja',
  ).hasMatch(norm)) {
    return (SpendingCategory.food, Essentiality.essential);
  }
  if (RegExp(
    r'frete|entrega|taxa|servico|instalacao|manutencao|conserto|lavanderia|recarga|impressao',
  ).hasMatch(norm)) {
    return (SpendingCategory.services, Essentiality.important);
  }

  final cleanedNcm = ncm?.replaceAll(RegExp(r'[^0-9]'), '') ?? '';
  if (cleanedNcm.length >= 4) {
    for (final (prefix, cat) in _ncmPrefixRules) {
      if (cleanedNcm.startsWith(prefix)) {
        final ess = switch (cat) {
          SpendingCategory.health ||
          SpendingCategory.housing ||
          SpendingCategory.food => Essentiality.essential,
          SpendingCategory.leisure => Essentiality.flexible,
          _ => Essentiality.important,
        };
        return (cat, ess);
      }
    }
  }

  return (SpendingCategory.shopping, Essentiality.important);
}

/// Builds proportional category splits from NFC-e [items] reconciled to exact
/// [totalCents] using `BigInt` floor division + remainder distribution so the
/// split sum ALWAYS matches [totalCents] (`ADR-013`, `RN-24`).
List<SuggestedCategorySplit> buildProportionalNfceCategorySplits(
  List<ReceiptItem> items,
  int totalCents,
) {
  final target = totalCents.abs();
  if (target <= 0 || items.isEmpty) return const [];

  final grouped = <SpendingCategory, ({int rawCents, int count, Essentiality ess})>{};
  var rawSum = 0;
  for (final item in items) {
    if (item.amountCents <= 0) continue;
    final cat = item.suggestedCategory ?? SpendingCategory.shopping;
    final ess = item.suggestedEssentiality ?? Essentiality.important;
    final prev = grouped[cat];
    grouped[cat] = (
      rawCents: (prev?.rawCents ?? 0) + item.amountCents,
      count: (prev?.count ?? 0) + 1,
      ess: prev?.ess ?? ess,
    );
    rawSum += item.amountCents;
  }

  if (grouped.isEmpty || rawSum <= 0) return const [];

  final entries = grouped.entries.toList()
    ..sort((a, b) => b.value.rawCents.compareTo(a.value.rawCents));

  if (entries.length > target) {
    return List.unmodifiable([
      for (var i = 0; i < target; i++)
        SuggestedCategorySplit(
          category: entries[i].key,
          essentiality: entries[i].value.ess,
          totalCents: 1,
          itemCount: entries[i].value.count,
        ),
    ]);
  }

  final bigTarget = BigInt.from(target);
  final bigRawSum = BigInt.from(rawSum);
  final mutable = <SuggestedCategorySplit>[];
  var allocated = 0;

  for (final entry in entries) {
    final exactFloor =
        ((BigInt.from(entry.value.rawCents) * bigTarget) ~/ bigRawSum).toInt();
    final cents = math.max(1, exactFloor);
    allocated += cents;
    mutable.add(
      SuggestedCategorySplit(
        category: entry.key,
        essentiality: entry.value.ess,
        totalCents: cents,
        itemCount: entry.value.count,
      ),
    );
  }

  final diff = target - allocated;
  if (diff > 0) {
    mutable[0] = SuggestedCategorySplit(
      category: mutable[0].category,
      essentiality: mutable[0].essentiality,
      totalCents: mutable[0].totalCents + diff,
      itemCount: mutable[0].itemCount,
    );
  } else if (diff < 0) {
    var excess = -diff;
    for (var i = 0; i < mutable.length && excess > 0; i++) {
      final available = mutable[i].totalCents - 1;
      if (available <= 0) continue;
      final take = math.min(available, excess);
      mutable[i] = SuggestedCategorySplit(
        category: mutable[i].category,
        essentiality: mutable[i].essentiality,
        totalCents: mutable[i].totalCents - take,
        itemCount: mutable[i].itemCount,
      );
      excess -= take;
    }
  }

  return List.unmodifiable(mutable);
}

/// Converts [SuggestedCategorySplit] items into transaction [TxSplit] records.
List<TxSplit> suggestedCategorySplitsToTxSplits(
  List<SuggestedCategorySplit> splits,
) {
  return List.unmodifiable([
    for (var i = 0; i < splits.length; i++)
      TxSplit(
        id: 'split-cat-${i + 1}-${splits[i].category.name}',
        description:
            '${splits[i].category.label} (${splits[i].itemCount} item(ns) NFC-e)',
        amountCents: splits[i].totalCents,
        category: splits[i].category,
        essentiality: splits[i].essentiality,
      ),
  ]);
}

// ============================================================================
// Block 6 — Annual IRPF Dossier (1:1 parity with BankingIrpfAndCorrectionsService.cs)
// ============================================================================

const String irpfEducationAnnualCapNote =
    'Atenção: despesas com instrução (educação) possuem limite legal anual de '
    'dedução por pessoa no IRPF (R\$ 3.561,50 por titular ou dependente; '
    'confira sempre a regra vigente da Receita Federal).';

class IrpfDeductionMark {
  const IrpfDeductionMark({
    required this.txId,
    required this.isDeductible,
    required this.deductionCategory,
    this.beneficiaryKind = 'titular',
    this.hasReceipt = false,
    this.notes,
  });

  final int txId;
  final bool isDeductible;
  /// `'health'` or `'education'`.
  final String deductionCategory;
  /// `'titular'` or `'dependent'`.
  final String beneficiaryKind;
  final bool hasReceipt;
  final String? notes;

  Map<String, dynamic> toApiBody() => {
    'isDeductible': isDeductible,
    'deductionCategory': deductionCategory,
    'beneficiaryKind': beneficiaryKind,
    'hasReceipt': hasReceipt,
    if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
  };
}

class IrpfDossierItem {
  const IrpfDossierItem({
    required this.transactionId,
    this.localTxId,
    required this.accountId,
    required this.accountName,
    required this.institutionName,
    required this.occurredOn,
    required this.description,
    required this.merchantNormalized,
    this.merchantCnpj,
    required this.amountCents,
    required this.deductionCategory,
    required this.deductionCategoryLabel,
    required this.beneficiaryKind,
    required this.eligibilityStatus,
    required this.hasReceipt,
    required this.isManualOverride,
    this.notes,
    required this.guidanceNote,
  });

  final String transactionId;
  final int? localTxId;
  final String accountId;
  final String accountName;
  final String institutionName;
  final DateTime occurredOn;
  final String description;
  final String merchantNormalized;
  final String? merchantCnpj;
  /// Positive deductible expense magnitude in cents.
  final int amountCents;
  /// `'health'` or `'education'`.
  final String deductionCategory;
  final String deductionCategoryLabel;
  /// `'titular'` or `'dependent'`.
  final String beneficiaryKind;
  /// `'confirmed'`, `'suggested_probable'`, `'suggested_review_needed'`, or `'excluded'`.
  final String eligibilityStatus;
  final bool hasReceipt;
  final bool isManualOverride;
  final String? notes;
  final String guidanceNote;

  String get beneficiaryLabel =>
      beneficiaryKind == 'dependent' ? 'Dependente' : 'Titular';

  String get statusLabel => switch (eligibilityStatus) {
    'confirmed' => 'Confirmado',
    'suggested_probable' => 'Provável dedutível',
    'suggested_review_needed' => 'Revisão fiscal',
    'excluded' => 'Descartado',
    _ => eligibilityStatus,
  };

  factory IrpfDossierItem.fromJson(Map<String, dynamic> json) {
    final rawTxId = (json['transactionId'] ?? '').toString();
    final rawDate = (json['occurredOn'] ?? '').toString();
    final parsedDate = DateTime.tryParse(rawDate) ?? DateTime(2026, 1, 1);
    final cat = (json['deductionCategory'] ?? 'health').toString();
    return IrpfDossierItem(
      transactionId: rawTxId,
      localTxId: int.tryParse(rawTxId),
      accountId: (json['accountId'] ?? '').toString(),
      accountName: (json['accountName'] ?? 'Conta').toString(),
      institutionName: (json['institutionName'] ?? 'Banco').toString(),
      occurredOn: DateTime(parsedDate.year, parsedDate.month, parsedDate.day),
      description: (json['description'] ?? '').toString(),
      merchantNormalized: (json['merchantNormalized'] ?? '').toString(),
      merchantCnpj: json['merchantCnpj'] as String?,
      amountCents: ((json['amountCents'] as num?)?.toInt() ?? 0).abs(),
      deductionCategory: cat,
      deductionCategoryLabel:
          (json['deductionCategoryLabel'] as String?) ??
          (cat == 'education' ? 'Educação (Instrução)' : 'Saúde'),
      beneficiaryKind: (json['beneficiaryKind'] ?? 'titular').toString(),
      eligibilityStatus:
          (json['eligibilityStatus'] ?? 'suggested_probable').toString(),
      hasReceipt: (json['hasReceipt'] as bool?) ?? false,
      isManualOverride: (json['isManualOverride'] as bool?) ?? false,
      notes: json['notes'] as String?,
      guidanceNote: (json['guidanceNote'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'transactionId': transactionId,
    'accountId': accountId,
    'accountName': accountName,
    'institutionName': institutionName,
    'occurredOn':
        '${occurredOn.year.toString().padLeft(4, '0')}-'
        '${occurredOn.month.toString().padLeft(2, '0')}-'
        '${occurredOn.day.toString().padLeft(2, '0')}',
    'description': description,
    'merchantNormalized': merchantNormalized,
    'merchantCnpj': merchantCnpj,
    'amountCents': amountCents,
    'deductionCategory': deductionCategory,
    'deductionCategoryLabel': deductionCategoryLabel,
    'beneficiaryKind': beneficiaryKind,
    'eligibilityStatus': eligibilityStatus,
    'hasReceipt': hasReceipt,
    'isManualOverride': isManualOverride,
    'notes': notes,
    'guidanceNote': guidanceNote,
  };
}

class IrpfProviderGroup {
  const IrpfProviderGroup({
    required this.deductionCategory,
    required this.deductionCategoryLabel,
    this.merchantCnpj,
    required this.merchantDisplayName,
    required this.merchantNormalized,
    required this.transactionsCount,
    required this.totalCents,
    required this.confirmedCents,
    required this.pendingReviewCents,
    required this.missingCnpj,
    required this.missingReceiptCount,
  });

  final String deductionCategory;
  final String deductionCategoryLabel;
  final String? merchantCnpj;
  final String merchantDisplayName;
  final String merchantNormalized;
  final int transactionsCount;
  final int totalCents;
  final int confirmedCents;
  final int pendingReviewCents;
  final bool missingCnpj;
  final int missingReceiptCount;

  factory IrpfProviderGroup.fromJson(Map<String, dynamic> json) {
    final cat = (json['deductionCategory'] ?? 'health').toString();
    return IrpfProviderGroup(
      deductionCategory: cat,
      deductionCategoryLabel:
          (json['deductionCategoryLabel'] as String?) ??
          (cat == 'education' ? 'Educação (Instrução)' : 'Saúde'),
      merchantCnpj: json['merchantCnpj'] as String?,
      merchantDisplayName: (json['merchantDisplayName'] ?? '').toString(),
      merchantNormalized: (json['merchantNormalized'] ?? '').toString(),
      transactionsCount: (json['transactionsCount'] as num?)?.toInt() ?? 0,
      totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
      confirmedCents: (json['confirmedCents'] as num?)?.toInt() ?? 0,
      pendingReviewCents: (json['pendingReviewCents'] as num?)?.toInt() ?? 0,
      missingCnpj: (json['missingCnpj'] as bool?) ?? true,
      missingReceiptCount: (json['missingReceiptCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'deductionCategory': deductionCategory,
    'deductionCategoryLabel': deductionCategoryLabel,
    'merchantCnpj': merchantCnpj,
    'merchantDisplayName': merchantDisplayName,
    'merchantNormalized': merchantNormalized,
    'transactionsCount': transactionsCount,
    'totalCents': totalCents,
    'confirmedCents': confirmedCents,
    'pendingReviewCents': pendingReviewCents,
    'missingCnpj': missingCnpj,
    'missingReceiptCount': missingReceiptCount,
  };
}

class IrpfDossierReport {
  const IrpfDossierReport({
    required this.year,
    required this.confirmedHealthCents,
    required this.confirmedEducationCents,
    required this.confirmedTotalCents,
    required this.suggestedProbableHealthCents,
    required this.suggestedProbableEducationCents,
    required this.suggestedProbableTotalCents,
    required this.suggestedReviewNeededCents,
    required this.excludedCents,
    required this.missingReceiptCount,
    required this.missingCnpjCount,
    required this.educationAnnualCapWarningNote,
    required this.confirmedItems,
    required this.suggestedProbableItems,
    required this.suggestedReviewNeededItems,
    required this.excludedItems,
    required this.providerGroups,
  });

  final int year;
  final int confirmedHealthCents;
  final int confirmedEducationCents;
  final int confirmedTotalCents;
  final int suggestedProbableHealthCents;
  final int suggestedProbableEducationCents;
  final int suggestedProbableTotalCents;
  final int suggestedReviewNeededCents;
  final int excludedCents;
  final int missingReceiptCount;
  final int missingCnpjCount;
  final String educationAnnualCapWarningNote;
  final List<IrpfDossierItem> confirmedItems;
  final List<IrpfDossierItem> suggestedProbableItems;
  final List<IrpfDossierItem> suggestedReviewNeededItems;
  final List<IrpfDossierItem> excludedItems;
  final List<IrpfProviderGroup> providerGroups;

  List<IrpfDossierItem> get allActiveItems => [
    ...confirmedItems,
    ...suggestedProbableItems,
    ...suggestedReviewNeededItems,
  ];

  List<IrpfDossierItem> get allItems => [
    ...confirmedItems,
    ...suggestedProbableItems,
    ...suggestedReviewNeededItems,
    ...excludedItems,
  ];

  factory IrpfDossierReport.fromJson(Map<String, dynamic> json) {
    List<IrpfDossierItem> parseItems(String key) =>
        ((json[key] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(IrpfDossierItem.fromJson)
            .toList(growable: false);

    return IrpfDossierReport(
      year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
      confirmedHealthCents:
          (json['confirmedHealthCents'] as num?)?.toInt() ?? 0,
      confirmedEducationCents:
          (json['confirmedEducationCents'] as num?)?.toInt() ?? 0,
      confirmedTotalCents: (json['confirmedTotalCents'] as num?)?.toInt() ?? 0,
      suggestedProbableHealthCents:
          (json['suggestedProbableHealthCents'] as num?)?.toInt() ?? 0,
      suggestedProbableEducationCents:
          (json['suggestedProbableEducationCents'] as num?)?.toInt() ?? 0,
      suggestedProbableTotalCents:
          (json['suggestedProbableTotalCents'] as num?)?.toInt() ?? 0,
      suggestedReviewNeededCents:
          (json['suggestedReviewNeededCents'] as num?)?.toInt() ?? 0,
      excludedCents: (json['excludedCents'] as num?)?.toInt() ?? 0,
      missingReceiptCount: (json['missingReceiptCount'] as num?)?.toInt() ?? 0,
      missingCnpjCount: (json['missingCnpjCount'] as num?)?.toInt() ?? 0,
      educationAnnualCapWarningNote:
          (json['educationAnnualCapWarningNote'] as String?) ??
          irpfEducationAnnualCapNote,
      confirmedItems: parseItems('confirmedItems'),
      suggestedProbableItems: parseItems('suggestedProbableItems'),
      suggestedReviewNeededItems: parseItems('suggestedReviewNeededItems'),
      excludedItems: parseItems('excludedItems'),
      providerGroups: ((json['providerGroups'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(IrpfProviderGroup.fromJson)
          .toList(growable: false),
    );
  }

  Map<String, dynamic> toJson() => {
    'year': year,
    'confirmedHealthCents': confirmedHealthCents,
    'confirmedEducationCents': confirmedEducationCents,
    'confirmedTotalCents': confirmedTotalCents,
    'suggestedProbableHealthCents': suggestedProbableHealthCents,
    'suggestedProbableEducationCents': suggestedProbableEducationCents,
    'suggestedProbableTotalCents': suggestedProbableTotalCents,
    'suggestedReviewNeededCents': suggestedReviewNeededCents,
    'excludedCents': excludedCents,
    'missingReceiptCount': missingReceiptCount,
    'missingCnpjCount': missingCnpjCount,
    'educationAnnualCapWarningNote': educationAnnualCapWarningNote,
    'confirmedItems': [for (final i in confirmedItems) i.toJson()],
    'suggestedProbableItems': [
      for (final i in suggestedProbableItems) i.toJson(),
    ],
    'suggestedReviewNeededItems': [
      for (final i in suggestedReviewNeededItems) i.toJson(),
    ],
    'excludedItems': [for (final i in excludedItems) i.toJson()],
    'providerGroups': [for (final g in providerGroups) g.toJson()],
  };
}

const List<String> _healthProbableKeywords = [
  'consulta',
  'clinica',
  'hospital',
  'laboratorio',
  'exame',
  'medico',
  'odonto',
  'dentista',
  'psicolog',
  'fisioterap',
  'fonoaudiolog',
  'terapia',
  'plano de saude',
  'unimed',
  'cirurgia',
  'pediatr',
];

const List<String> _healthReviewKeywords = [
  'farmacia',
  'drogaria',
  'droga',
  'otica',
  'academia',
  'suplemento',
  'estetica',
];

const List<String> _educationProbableKeywords = [
  'escola',
  'colegio',
  'faculdade',
  'universidade',
  'creche',
  'ensino',
  'pos graduacao',
  'mestrado',
  'doutorado',
  'mensalidade escolar',
  'educacao infantil',
];

const List<String> _educationReviewKeywords = [
  'livraria',
  'papelaria',
  'udemy',
  'alura',
  'coursera',
  'curso livre',
  'idioma',
  'ingles',
  'material escolar',
  'apostila',
];

String? _extractCnpjFromText(String text) {
  final formatted = RegExp(
    r'(\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2})',
  ).firstMatch(text);
  if (formatted != null) {
    return formatted.group(1)!.replaceAll(RegExp(r'[^0-9]'), '');
  }
  final plain = RegExp(r'(?<!\d)(\d{14})(?!\d)').firstMatch(text);
  return plain?.group(1);
}

({String deductionCategory, String status, String guidance})?
_classifyIrpfCandidate(EffectiveTransaction tx) {
  final norm = normalizeText(tx.description);
  final cat = tx.category;

  final isHealthProbable = _healthProbableKeywords.any(norm.contains);
  final isHealthReview = _healthReviewKeywords.any(norm.contains);
  final isEduProbable = _educationProbableKeywords.any(norm.contains);
  final isEduReview = _educationReviewKeywords.any(norm.contains);

  if (isHealthReview) {
    return (
      deductionCategory: 'health',
      status: 'suggested_review_needed',
      guidance:
          'Farmácias, óticas e itens avulsos em regra não são dedutíveis no '
          'IRPF, salvo se integrarem conta hospitalar com nota fiscal.',
    );
  }
  if (isHealthProbable) {
    return (
      deductionCategory: 'health',
      status: 'suggested_probable',
      guidance:
          'Despesa médica, odontológica, exames ou plano de saúde. Confirme o '
          'CNPJ/CPF do prestador e guarde o recibo ou informe anual.',
    );
  }
  if (isEduReview) {
    return (
      deductionCategory: 'education',
      status: 'suggested_review_needed',
      guidance:
          'Cursos livres, idiomas, livros e material escolar não entram como '
          'despesa de instrução dedutível no IRPF.',
    );
  }
  if (isEduProbable) {
    return (
      deductionCategory: 'education',
      status: 'suggested_probable',
      guidance:
          'Ensino regular (educação infantil, fundamental, médio, técnico ou '
          'superior/pós). Sujeito ao teto anual por pessoa.',
    );
  }

  if (cat == SpendingCategory.health) {
    return (
      deductionCategory: 'health',
      status: 'suggested_review_needed',
      guidance:
          'Gasto classificado em Saúde. Verifique se é consulta/exame/plano '
          '(dedutível) ou medicamento avulso de farmácia (não dedutível).',
    );
  }
  if (cat == SpendingCategory.education) {
    return (
      deductionCategory: 'education',
      status: 'suggested_review_needed',
      guidance:
          'Gasto classificado em Educação. Verifique se é ensino regular '
          '(dedutível até o limite legal) ou curso livre/material.',
    );
  }

  return null;
}

/// Deterministically builds the annual IRPF dossier for [year] in 100% integer
/// cents (`ADR-013`), matching backend `BankingIrpfAndCorrectionsService.cs`.
IrpfDossierReport buildIrpfDossier({
  required Dataset dataset,
  required Iterable<EffectiveTransaction> effectiveTransactions,
  required int year,
  Map<int, IrpfDeductionMark> manualMarksByTxId = const {},
  Map<int, String> cnpjByTxId = const {},
  Set<int> receiptTxIds = const {},
  Map<int, String> txUuidById = const {},
}) {
  final accountsById = {for (final a in dataset.accounts) a.id: a};
  final banksById = {for (final b in dataset.banks) b.id: b};

  final confirmed = <IrpfDossierItem>[];
  final probable = <IrpfDossierItem>[];
  final reviewNeeded = <IrpfDossierItem>[];
  final excluded = <IrpfDossierItem>[];

  var confirmedHealth = 0;
  var confirmedEdu = 0;
  var probableHealth = 0;
  var probableEdu = 0;
  var reviewCents = 0;
  var excludedCents = 0;
  var missingReceipts = 0;
  var missingCnpjs = 0;

  final yearTxs =
      effectiveTransactions
          .where(
            (tx) =>
                tx.date.year == year &&
                tx.kind == TxKind.expense &&
                tx.amountCents < 0,
          )
          .toList()
        ..sort((a, b) {
          final cmp = a.date.compareTo(b.date);
          return cmp != 0 ? cmp : a.id.compareTo(b.id);
        });

  for (final tx in yearTxs) {
    final mark = manualMarksByTxId[tx.id];
    final auto = _classifyIrpfCandidate(tx);
    if (mark == null && auto == null) continue;

    final acct = accountsById[tx.accountId];
    final bank = acct == null ? null : banksById[acct.bankId];
    final cnpj = cnpjByTxId[tx.id] ?? _extractCnpjFromText(tx.description);
    final hasReceipt =
        (mark?.hasReceipt ?? false) ||
        receiptTxIds.contains(tx.id) ||
        tx.tags.any((t) => normalizeText(t).contains('comprovante'));

    final deductionCat =
        mark?.deductionCategory ?? auto?.deductionCategory ?? 'health';
    final catLabel = deductionCat == 'education'
        ? 'Educação (Instrução)'
        : 'Saúde';
    final status = mark != null
        ? (mark.isDeductible ? 'confirmed' : 'excluded')
        : auto!.status;
    final guidance = mark != null
        ? (mark.isDeductible
              ? 'Marcado manualmente por você como despesa dedutível para o IRPF.'
              : 'Descartado manualmente do dossiê IRPF.')
        : auto!.guidance;
    final cents = tx.amountCents.abs();
    final merchantNorm = merchantKeyFor(tx.original.description);

    final item = IrpfDossierItem(
      transactionId: txUuidById[tx.id] ?? tx.id.toString(),
      localTxId: tx.id,
      accountId: tx.accountId,
      accountName: acct?.name ?? 'Conta',
      institutionName: bank?.name ?? 'Banco',
      occurredOn: tx.date,
      description: tx.description,
      merchantNormalized: merchantNorm.isEmpty
          ? normalizeText(tx.description)
          : merchantNorm,
      merchantCnpj: cnpj,
      amountCents: cents,
      deductionCategory: deductionCat,
      deductionCategoryLabel: catLabel,
      beneficiaryKind: mark?.beneficiaryKind ?? 'titular',
      eligibilityStatus: status,
      hasReceipt: hasReceipt,
      isManualOverride: mark != null,
      notes: mark?.notes,
      guidanceNote: guidance,
    );

    switch (status) {
      case 'confirmed':
        confirmed.add(item);
        if (deductionCat == 'education') {
          confirmedEdu += cents;
        } else {
          confirmedHealth += cents;
        }
        if (!hasReceipt) missingReceipts++;
        if (cnpj == null || cnpj.isEmpty) missingCnpjs++;
      case 'suggested_probable':
        probable.add(item);
        if (deductionCat == 'education') {
          probableEdu += cents;
        } else {
          probableHealth += cents;
        }
        if (!hasReceipt) missingReceipts++;
        if (cnpj == null || cnpj.isEmpty) missingCnpjs++;
      case 'suggested_review_needed':
        reviewNeeded.add(item);
        reviewCents += cents;
        if (!hasReceipt) missingReceipts++;
        if (cnpj == null || cnpj.isEmpty) missingCnpjs++;
      case 'excluded':
        excluded.add(item);
        excludedCents += cents;
    }
  }

  // Group non-excluded items by provider (CNPJ or normalized merchant + category).
  final activeItems = [...confirmed, ...probable, ...reviewNeeded];
  final byProvider = <String, List<IrpfDossierItem>>{};
  for (final item in activeItems) {
    final key = (item.merchantCnpj != null && item.merchantCnpj!.isNotEmpty)
        ? '${item.deductionCategory}|cnpj:${item.merchantCnpj}'
        : '${item.deductionCategory}|merchant:${item.merchantNormalized}';
    byProvider.putIfAbsent(key, () => []).add(item);
  }

  final groups = <IrpfProviderGroup>[];
  for (final list in byProvider.values) {
    final first = list.first;
    var total = 0;
    var conf = 0;
    var pending = 0;
    var noReceipt = 0;
    for (final i in list) {
      total += i.amountCents;
      if (i.eligibilityStatus == 'confirmed') {
        conf += i.amountCents;
      } else {
        pending += i.amountCents;
      }
      if (!i.hasReceipt) noReceipt++;
    }
    groups.add(
      IrpfProviderGroup(
        deductionCategory: first.deductionCategory,
        deductionCategoryLabel: first.deductionCategoryLabel,
        merchantCnpj: first.merchantCnpj,
        merchantDisplayName: first.description,
        merchantNormalized: first.merchantNormalized,
        transactionsCount: list.length,
        totalCents: total,
        confirmedCents: conf,
        pendingReviewCents: pending,
        missingCnpj: first.merchantCnpj == null || first.merchantCnpj!.isEmpty,
        missingReceiptCount: noReceipt,
      ),
    );
  }
  groups.sort((a, b) => b.totalCents.compareTo(a.totalCents));

  return IrpfDossierReport(
    year: year,
    confirmedHealthCents: confirmedHealth,
    confirmedEducationCents: confirmedEdu,
    confirmedTotalCents: confirmedHealth + confirmedEdu,
    suggestedProbableHealthCents: probableHealth,
    suggestedProbableEducationCents: probableEdu,
    suggestedProbableTotalCents: probableHealth + probableEdu,
    suggestedReviewNeededCents: reviewCents,
    excludedCents: excludedCents,
    missingReceiptCount: missingReceipts,
    missingCnpjCount: missingCnpjs,
    educationAnnualCapWarningNote: irpfEducationAnnualCapNote,
    confirmedItems: List.unmodifiable(confirmed),
    suggestedProbableItems: List.unmodifiable(probable),
    suggestedReviewNeededItems: List.unmodifiable(reviewNeeded),
    excludedItems: List.unmodifiable(excluded),
    providerGroups: List.unmodifiable(groups),
  );
}

const String irpfCsvHeader =
    'Data;Estabelecimento;CNPJ;Conta;Banco;Categoria IRPF;Beneficiário;Status;'
    'Possui Comprovante;Observações;Valor Dedutível (R\$)';

String _escapeSemicolonCsvCell(String value) {
  final trimmedLeft = value.trimLeft();
  final isFormula =
      value.startsWith('\t') ||
      value.startsWith('\r') ||
      (trimmedLeft.isNotEmpty &&
          const {'=', '+', '-', '@'}.contains(trimmedLeft[0]));
  final safe = isFormula ? "'$value" : value;
  final needsQuotes =
      safe.contains(';') ||
      safe.contains('"') ||
      safe.contains('\n') ||
      safe.contains('\r');
  if (!needsQuotes) return safe;
  return '"${safe.replaceAll('"', '""')}"';
}

String _formatPtBrDecimalCents(int cents) {
  final abs = cents.abs();
  return '${abs ~/ 100},${(abs % 100).toString().padLeft(2, '0')}';
}

/// Exports [report] as indented JSON matching `GET /api/v1/export/irpf.json`.
String exportIrpfDossierJson(IrpfDossierReport report) =>
    const JsonEncoder.withIndent('  ').convert(report.toJson());

/// Exports [report] as `;`-delimited UTF-8 CSV with formula-injection protection
/// matching `GET /api/v1/export/irpf.csv`.
String exportIrpfDossierCsv(IrpfDossierReport report) {
  final buffer = StringBuffer()..write('$irpfCsvHeader\r\n');
  for (final item in report.allItems) {
    final cells = [
      formatFullDate(item.occurredOn),
      item.description,
      item.merchantCnpj ?? '',
      item.accountName,
      item.institutionName,
      item.deductionCategoryLabel,
      item.beneficiaryLabel,
      item.statusLabel,
      item.hasReceipt ? 'Sim' : 'Não',
      item.notes ?? item.guidanceNote,
    ].map(_escapeSemicolonCsvCell);
    final amountCell = _formatPtBrDecimalCents(item.amountCents);
    buffer.write('${[...cells, amountCell].join(';')}\r\n');
  }
  return buffer.toString();
}

String _htmlEscape(String raw) =>
    const HtmlEscape(HtmlEscapeMode.element).convert(
      raw
          .replaceAll('&', '&amp;')
          .replaceAll('&amp;', '&'), // Let HtmlEscape encode all entities safely.
    );

String _htmlAttrAndTextEscape(String raw) =>
    const HtmlEscape().convert(raw);

/// Exports [report] as a self-contained printable HTML dossier with strict HTML
/// entity escaping matching `GET /api/v1/export/irpf.html`.
String exportIrpfDossierHtml(IrpfDossierReport report) {
  final rows = StringBuffer();
  for (final item in report.allActiveItems) {
    rows.writeln(
      '<tr>'
      '<td>${_htmlAttrAndTextEscape(formatFullDate(item.occurredOn))}</td>'
      '<td>${_htmlAttrAndTextEscape(item.description)}</td>'
      '<td>${_htmlAttrAndTextEscape(item.merchantCnpj ?? 'Pendente')}</td>'
      '<td>${_htmlAttrAndTextEscape(item.deductionCategoryLabel)}</td>'
      '<td>${_htmlAttrAndTextEscape(item.beneficiaryLabel)}</td>'
      '<td>${_htmlAttrAndTextEscape(item.statusLabel)}</td>'
      '<td>${item.hasReceipt ? 'Sim' : 'Pendente'}</td>'
      '<td style="text-align:right">${_htmlAttrAndTextEscape(formatBrl(item.amountCents))}</td>'
      '</tr>',
    );
  }

  // Keep unused helper referenced cleanly via strict HtmlEscape().
  final warningEscaped = _htmlEscape(report.educationAnnualCapWarningNote);

  return '''<!DOCTYPE html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <title>Dossiê Anual IRPF ${report.year} — GranaPaCá</title>
  <style>
    body { font-family: system-ui, sans-serif; color: #1A1412; margin: 24px; }
    h1 { font-size: 22px; margin-bottom: 4px; }
    .cards { display: flex; gap: 16px; flex-wrap: wrap; margin: 16px 0; }
    .card { border: 1px solid #D8CFC8; border-radius: 8px; padding: 12px 16px; min-width: 180px; }
    .note { background: #FFF8EB; border-left: 4px solid #C87B18; padding: 10px 14px; margin: 12px 0; }
    table { width: 100%; border-collapse: collapse; margin-top: 16px; font-size: 13px; }
    th, td { border-bottom: 1px solid #E5DDD6; padding: 8px; text-align: left; }
    th { background: #F6F1EC; }
  </style>
</head>
<body>
  <h1>Dossiê Anual para IRPF — Ano-calendário ${report.year}</h1>
  <p>Relatório auxiliar de organização pessoal gerado localmente pelo GranaPaCá.</p>
  <div class="cards">
    <div class="card"><strong>Saúde confirmada</strong><br>${_htmlAttrAndTextEscape(formatBrl(report.confirmedHealthCents))}</div>
    <div class="card"><strong>Educação confirmada</strong><br>${_htmlAttrAndTextEscape(formatBrl(report.confirmedEducationCents))}</div>
    <div class="card"><strong>Prováveis dedutíveis</strong><br>${_htmlAttrAndTextEscape(formatBrl(report.suggestedProbableTotalCents))}</div>
    <div class="card"><strong>Revisão fiscal</strong><br>${_htmlAttrAndTextEscape(formatBrl(report.suggestedReviewNeededCents))}</div>
  </div>
  <div class="note">$warningEscaped</div>
  <table>
    <thead>
      <tr>
        <th>Data</th>
        <th>Estabelecimento</th>
        <th>CNPJ</th>
        <th>Categoria IRPF</th>
        <th>Beneficiário</th>
        <th>Status</th>
        <th>Comprovante</th>
        <th style="text-align:right">Valor</th>
      </tr>
    </thead>
    <tbody>
$rows    </tbody>
  </table>
</body>
</html>''';
}
