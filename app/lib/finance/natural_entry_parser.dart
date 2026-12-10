import 'model.dart';
import 'planning_queries.dart';
import 'queries.dart';
import 'taxonomy.dart';

/// Deterministic offline interpretation of a short pt-BR quick-entry phrase
/// (zero network, zero external AI, exact integer cent precision).
class NaturalEntryParseResult {
  const NaturalEntryParseResult({
    required this.rawPhrase,
    required this.amountCents,
    required this.kind,
    required this.merchant,
    required this.description,
    this.paymentMethod,
    this.installmentCount,
    this.category,
    this.essentiality,
    this.tags = const [],
  });

  final String rawPhrase;
  final int? amountCents;
  final TxKind kind;
  final String merchant;
  final String description;
  final PaymentMethod? paymentMethod;
  final int? installmentCount;
  final SpendingCategory? category;
  final Essentiality? essentiality;
  final List<String> tags;

  bool get hasAmount => amountCents != null && amountCents! > 0;
  bool get hasDescription => description.trim().isNotEmpty;
  bool get isComplete => hasAmount && hasDescription;
}

/// Habitual 1-tap quick-entry suggestion derived from recent user transactions.
class RecentEntrySuggestion {
  const RecentEntrySuggestion({
    required this.description,
    required this.lastAmountCents,
    required this.kind,
    required this.accountId,
    required this.paymentMethod,
    this.category,
    this.essentiality,
    this.tags = const [],
  });

  final String description;
  final int lastAmountCents;
  final TxKind kind;
  final String accountId;
  final PaymentMethod paymentMethod;
  final SpendingCategory? category;
  final Essentiality? essentiality;
  final List<String> tags;
}

const Set<String> _lowercaseTitleConnectors = {
  'a',
  'as',
  'com',
  'da',
  'das',
  'de',
  'do',
  'dos',
  'e',
  'em',
  'na',
  'nas',
  'no',
  'nos',
  'o',
  'os',
  'para',
  'pela',
  'pelo',
  'por',
  'pra',
  'pro',
};

const Set<String> _trailingPrepositions = {
  'a',
  'com',
  'de',
  'em',
  'na',
  'no',
  'pela',
  'pelo',
  'por',
  'via',
};

const Set<String> _leadingActionVerbs = {
  'comprei',
  'gastei',
  'lancei',
  'paguei',
  'recebi',
};

const Set<String> _incomeKeywords = {
  'aportes',
  'bolsa',
  'bonus',
  'cache',
  'comissao',
  'dividendo',
  'dividendos',
  'entrada',
  'freela',
  'freelance',
  'honorario',
  'honorarios',
  'provento',
  'proventos',
  'recebi',
  'recebido',
  'recebimento',
  'reembolso',
  'renda',
  'rendimento',
  'salario',
  'venda',
};

const List<(List<String>, SpendingCategory, Essentiality)>
_keywordClassificationRules = [
  // Housing
  (
    [
      'aluguel',
      'condominio',
      'iptu',
      'conta de luz',
      'energia',
      'eletricidade',
      'agua',
      'saneamento',
      'gas',
      'encanador',
      'eletricista',
      'manutencao',
      'limpeza',
      'detergente',
      'sabao',
    ],
    SpendingCategory.housing,
    Essentiality.essential,
  ),
  (
    ['reforma', 'ferragem', 'marcenaria'],
    SpendingCategory.housing,
    Essentiality.important,
  ),
  (
    ['decoracao', 'moveis', 'cortina', 'tapete'],
    SpendingCategory.housing,
    Essentiality.flexible,
  ),
  // Food — essential groceries & bakery
  (
    [
      'supermercado',
      'mercado',
      'atacadao',
      'atacado',
      'hortifruti',
      'feira',
      'sacolao',
      'acougue',
      'mercearia',
      'padaria',
      'panificadora',
      'quitanda',
    ],
    SpendingCategory.food,
    Essentiality.essential,
  ),
  // Food — work/everyday meals
  (
    ['almoco', 'marmita', 'refeicao', 'cantina', 'self service'],
    SpendingCategory.food,
    Essentiality.important,
  ),
  // Food — dining out & treats
  (
    [
      'restaurante',
      'ifood',
      'delivery',
      'lanche',
      'lanchonete',
      'cafe',
      'cafeteria',
      'pizza',
      'pizzaria',
      'hamburguer',
      'burger',
      'jantar',
      'bar',
      'cerveja',
      'sorvete',
      'acai',
      'doce',
      'confeitaria',
      'sushi',
      'pastel',
      'churrasco',
    ],
    SpendingCategory.food,
    Essentiality.flexible,
  ),
  // Transport
  (
    ['onibus', 'metro', 'trem', 'bilhete', 'passagem', 'pedagio'],
    SpendingCategory.transport,
    Essentiality.essential,
  ),
  (
    [
      'uber',
      '99',
      'taxi',
      'corrida',
      'posto',
      'gasolina',
      'etanol',
      'combustivel',
      'diesel',
      'estacionamento',
      'oficina',
      'mecanico',
      'pneu',
      'ipva',
      'seguro auto',
    ],
    SpendingCategory.transport,
    Essentiality.important,
  ),
  // Health
  (
    [
      'farmacia',
      'drogaria',
      'remedio',
      'medicamento',
      'consulta',
      'medico',
      'dentista',
      'exame',
      'laboratorio',
      'hospital',
      'clinica',
      'plano de saude',
      'terapia',
      'psicologo',
      'otica',
    ],
    SpendingCategory.health,
    Essentiality.essential,
  ),
  (
    ['academia', 'pilates', 'crossfit', 'natacao', 'suplemento'],
    SpendingCategory.health,
    Essentiality.important,
  ),
  // Education
  (
    [
      'escola',
      'faculdade',
      'universidade',
      'creche',
      'matricula',
      'material escolar',
      'mensalidade escolar',
    ],
    SpendingCategory.education,
    Essentiality.essential,
  ),
  (
    ['curso', 'aula', 'livraria', 'livro', 'apostila', 'idioma', 'ingles'],
    SpendingCategory.education,
    Essentiality.important,
  ),
  // Subscriptions & services
  (
    [
      'internet',
      'fibra',
      'celular',
      'telefone',
      'vivo',
      'claro',
      'tim',
      'correios',
      'cartorio',
      'contador',
    ],
    SpendingCategory.services,
    Essentiality.essential,
  ),
  (
    [
      'nuvem',
      'cloud',
      'hospedagem',
      'dominio',
      'software',
      'salao',
      'barbearia',
      'corte',
      'lavanderia',
      'costura',
    ],
    SpendingCategory.services,
    Essentiality.important,
  ),
  (
    [
      'streaming',
      'netflix',
      'spotify',
      'prime',
      'disney',
      'youtube',
      'assinatura',
      'clube',
      'cine+',
    ],
    SpendingCategory.services,
    Essentiality.flexible,
  ),
  // Leisure
  (
    [
      'cinema',
      'ingresso',
      'show',
      'teatro',
      'viagem',
      'hotel',
      'pousada',
      'passeio',
      'jogo',
      'game',
      'steam',
      'festa',
      'parque',
      'praia',
    ],
    SpendingCategory.leisure,
    Essentiality.flexible,
  ),
  // Shopping
  (
    ['racao', 'pet', 'petshop', 'veterinario'],
    SpendingCategory.shopping,
    Essentiality.important,
  ),
  (
    [
      'roupa',
      'calcado',
      'tenis',
      'sapato',
      'loja',
      'shopping',
      'presente',
      'eletronico',
      'notebook',
      'fone',
      'cabo',
      'amazon',
      'mercado livre',
      'shopee',
      'magalu',
      'bazar',
    ],
    SpendingCategory.shopping,
    Essentiality.flexible,
  ),
];

/// Formats positive integer cents into a clean pt-BR input literal without
/// currency prefix (e.g. `4250` -> `"42,50"`, `120000` -> `"1.200,00"`).
String formatCentsForInput(int cents) {
  final abs = cents.abs();
  final reais = (abs ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => '.',
  );
  final centavos = (abs % 100).toString().padLeft(2, '0');
  return '$reais,$centavos';
}

/// Capitalizes a merchant or short title according to pt-BR conventions.
String capitalizeMerchantTitle(String raw) {
  final words = raw
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) return '';

  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final word = words[i];
    final lower = word.toLowerCase();
    final norm = normalizeText(lower);
    if (i > 0 && _lowercaseTitleConnectors.contains(norm)) {
      out.add(lower);
      continue;
    }
    if (norm == 'pix') {
      out.add('Pix');
      continue;
    }
    if (word.length <= 4 &&
        word == word.toUpperCase() &&
        RegExp(r'[A-Z]').hasMatch(word)) {
      out.add(word);
      continue;
    }
    out.add('${lower[0].toUpperCase()}${lower.substring(1)}');
  }
  return out.join(' ');
}

/// Suggests a compatible account for [method] in [AppMode.localDevice].
String? suggestAccountForPaymentMethod(
  List<Account> accounts,
  PaymentMethod method, {
  String? currentAccountId,
}) {
  if (accounts.isEmpty) return null;

  bool matchesTargetKind(AccountKind kind) {
    switch (method) {
      case PaymentMethod.credit:
        return kind == AccountKind.creditCard;
      case PaymentMethod.cash:
        return kind == AccountKind.cash;
      case PaymentMethod.pix:
      case PaymentMethod.debit:
      case PaymentMethod.boleto:
      case PaymentMethod.transfer:
      case PaymentMethod.other:
        return kind == AccountKind.checking;
    }
  }

  if (currentAccountId != null) {
    final current = accounts
        .where((a) => a.id == currentAccountId)
        .firstOrNull;
    if (current != null && matchesTargetKind(current.kind)) {
      return current.id;
    }
  }

  final exact = accounts.where((a) => matchesTargetKind(a.kind)).firstOrNull;
  if (exact != null) return exact.id;

  if (method != PaymentMethod.credit && method != PaymentMethod.cash) {
    final savings = accounts
        .where((a) => a.kind == AccountKind.savings)
        .firstOrNull;
    if (savings != null) return savings.id;
  }

  if (currentAccountId != null &&
      accounts.any((a) => a.id == currentAccountId)) {
    return currentAccountId;
  }
  return accounts.first.id;
}

/// Builds up to [maxSuggestions] distinct 1-tap recent entry suggestions from
/// [dataset.transactions], enriched with effective adjustments/rules when
/// available.
List<RecentEntrySuggestion> buildRecentEntrySuggestions(
  Dataset dataset, {
  Iterable<EffectiveTransaction> effectiveTransactions = const [],
  bool includeIncome = false,
  int maxSuggestions = 5,
}) {
  if (dataset.transactions.isEmpty || maxSuggestions <= 0) return const [];

  final effectiveById = <int, EffectiveTransaction>{
    for (final tx in effectiveTransactions) tx.id: tx,
  };
  final accountsById = <String, Account>{
    for (final acct in dataset.accounts) acct.id: acct,
  };

  final sortedOriginals = List<Transaction>.from(dataset.transactions)
    ..sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });

  final seenMerchants = <String>{};
  final suggestions = <RecentEntrySuggestion>[];

  for (final rawTx in sortedOriginals) {
    final eff = effectiveById[rawTx.id];
    final kind = eff?.kind ?? rawTx.kind;
    final allowed =
        kind == TxKind.expense || (includeIncome && kind == TxKind.income);
    if (!allowed) continue;

    final description = (eff?.description ?? rawTx.description).trim();
    if (description.isEmpty) continue;
    final amountCents = rawTx.amountCents.abs();
    if (amountCents <= 0) continue;

    final merchantKey = merchantKeyFor(description);
    if (merchantKey.isEmpty || !seenMerchants.add(merchantKey)) continue;

    final acct = accountsById[rawTx.accountId];
    final pm = eff?.paymentMethod ?? inferPaymentMethod(rawTx, acct);
    var cat = eff?.category ?? rawTx.category;
    var ess = eff?.essentiality ?? rawTx.essentiality;

    if (kind == TxKind.expense && (cat == null || ess == null)) {
      final (inferredCat, inferredEss) = inferExpenseClassification(description);
      cat ??= inferredCat;
      ess ??= inferredEss;
    }

    suggestions.add(
      RecentEntrySuggestion(
        description: description,
        lastAmountCents: amountCents,
        kind: kind,
        accountId: rawTx.accountId,
        paymentMethod: pm,
        category: kind == TxKind.expense ? cat : null,
        essentiality: kind == TxKind.expense ? ess : null,
        tags: eff?.tags ?? rawTx.tags,
      ),
    );
    if (suggestions.length >= maxSuggestions) break;
  }

  return List.unmodifiable(suggestions);
}

/// Infers deterministic `(SpendingCategory, Essentiality)` for an expense
/// [merchantOrPhrase], checking user/profile rules first, then recent
/// categorized transactions, and finally the offline pt-BR keyword dictionary.
(SpendingCategory, Essentiality) inferExpenseClassification(
  String merchantOrPhrase, {
  Iterable<UserRule> rules = const [],
  Iterable<Transaction> recentTransactions = const [],
}) {
  final merchantKey = merchantKeyFor(merchantOrPhrase);
  SpendingCategory? category;
  Essentiality? essentiality;

  if (merchantKey.isNotEmpty) {
    final activeRules = rules.where((r) => r.isActive).toList(growable: false);
    for (final layer in [RuleLayer.user, RuleLayer.profile, RuleLayer.system]) {
      final layerRules = activeRules
          .where((r) => r.layer == layer)
          .toList(growable: false);
      for (var i = layerRules.length - 1; i >= 0; i--) {
        final r = layerRules[i];
        final ruleKey = merchantKeyFor(r.merchantKey);
        if (ruleKey.isEmpty) continue;
        final matches =
            merchantKey.contains(ruleKey) ||
            (merchantKey.length >= 4 && ruleKey.contains(merchantKey));
        if (matches) {
          category ??= r.category;
          essentiality ??= r.essentiality;
          if (category != null && essentiality != null) {
            return (category, essentiality);
          }
        }
      }
    }

    final historyList = recentTransactions.toList(growable: false);
    Transaction? bestMatch;
    for (var i = historyList.length - 1; i >= 0; i--) {
      final tx = historyList[i];
      if (tx.kind != TxKind.expense) continue;
      if (tx.category == null && tx.essentiality == null) continue;
      final txKey = merchantKeyFor(tx.description);
      if (txKey.isEmpty) continue;
      if (txKey == merchantKey) {
        bestMatch = tx;
        break;
      }
      if (bestMatch == null &&
          (txKey.contains(merchantKey) && merchantKey.length >= 4 ||
              merchantKey.contains(txKey) && txKey.length >= 4)) {
        bestMatch = tx;
      }
    }
    if (bestMatch != null) {
      category ??= bestMatch.category;
      essentiality ??= bestMatch.essentiality;
      if (category != null && essentiality != null) {
        return (category, essentiality);
      }
    }
  }

  for (final (keywords, ruleCategory, ruleEssentiality)
      in _keywordClassificationRules) {
    for (final kw in keywords) {
      final pattern = kw.contains('+')
          ? RegExp.escape(kw)
          : '\\b${RegExp.escape(kw)}\\b';
      if (RegExp(pattern).hasMatch(merchantKey)) {
        return (category ?? ruleCategory, essentiality ?? ruleEssentiality);
      }
    }
  }

  return (
    category ?? SpendingCategory.other,
    essentiality ?? Essentiality.flexible,
  );
}

/// Parses a short offline natural phrase in pt-BR such as:
/// - `"42,50 mercado débito"`
/// - `"38 uber crédito 2x"`
/// - `"1200 aluguel pix"`
/// - `"150 freela +"`
NaturalEntryParseResult parseNaturalEntryPhrase(
  String raw, {
  Iterable<UserRule> rules = const [],
  Iterable<Transaction> recentTransactions = const [],
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return const NaturalEntryParseResult(
      rawPhrase: '',
      amountCents: null,
      kind: TxKind.expense,
      merchant: '',
      description: '',
    );
  }

  var working = trimmed;
  final extractedTags = <String>[];

  // 1. Extract inline hashtags (e.g. "#feira")
  final hashtagPattern = RegExp(r'(?:^|\s)#([A-Za-zÀ-ÿ0-9_-]+)');
  for (final m in hashtagPattern.allMatches(working)) {
    final tag = m.group(1)?.trim();
    if (tag != null && tag.isNotEmpty) {
      extractedTags.add(tag);
    }
  }
  working = working.replaceAll(hashtagPattern, ' ').trim();

  // 2. Extract installment indicator such as "2x", "10x", "em 3x"
  int? installmentCount;
  final installmentPattern = RegExp(
    r'(?:\b(?:em|de)\s+)?\b([1-9]\d?)\s*[xX]\b',
  );
  final instMatch = installmentPattern.firstMatch(working);
  if (instMatch != null) {
    final parsedInst = int.tryParse(instMatch.group(1)!);
    if (parsedInst != null && parsedInst >= 1 && parsedInst <= 99) {
      installmentCount = parsedInst;
      if (parsedInst >= 2) {
        extractedTags.add('${parsedInst}x');
      }
      working = working.replaceRange(instMatch.start, instMatch.end, ' ');
    }
  }

  // 3. Detect standalone trailing/leading "+" or "-" sign tokens
  var explicitIncome = false;
  var explicitExpense = false;
  final standalonePlus = RegExp(r'(?:^|\s)\+(?=\s|$)');
  if (standalonePlus.hasMatch(working)) {
    explicitIncome = true;
    working = working.replaceAll(standalonePlus, ' ');
  }
  final standaloneMinus = RegExp(r'(?:^|\s)[\-−](?=\s|$)');
  if (standaloneMinus.hasMatch(working)) {
    explicitExpense = true;
    working = working.replaceAll(standaloneMinus, ' ');
  }

  // 4. Extract monetary amount token with exact integer cent precision.
  // Prefer tokens with explicit R$ or decimal separator so merchant numbers
  // like "99" in "24,90 99 pix" are never mistaken for the amount.
  final amountPattern = RegExp(
    r'(?<![\d.,])([+\-−]\s*)?(?:[Rr]\$\s*)?([+\-−]\s*)?'
    r'(\d{1,3}(?:\.\d{3})+,\d{1,2}|\d+,\d{1,2}|\d{1,3}(?:\.\d{3})+|\d+\.\d{1,2}|\d+)'
    r'(?![\w,])',
  );
  final amountMatches = amountPattern.allMatches(working).toList();
  RegExpMatch? chosenAmountMatch;
  int? parsedAmountCents;

  bool isRichCurrencyMatch(RegExpMatch m) {
    final full = m.group(0) ?? '';
    return full.contains(',') ||
        full.contains('.') ||
        full.toLowerCase().contains('r\$');
  }

  final orderedCandidates = [
    ...amountMatches.where(isRichCurrencyMatch),
    ...amountMatches.where((m) => !isRichCurrencyMatch(m)),
  ];

  for (final candidate in orderedCandidates) {
    final fullToken = candidate.group(0) ?? '';
    final numericLiteral = candidate.group(3) ?? '';
    final cents = parseBrlToCents(numericLiteral);
    if (cents != null && cents.abs() > 0) {
      chosenAmountMatch = candidate;
      parsedAmountCents = cents.abs();
      if (fullToken.contains('+')) explicitIncome = true;
      if (fullToken.contains('-') || fullToken.contains('−')) {
        explicitExpense = true;
      }
      break;
    }
  }

  if (chosenAmountMatch != null) {
    working = working.replaceRange(
      chosenAmountMatch.start,
      chosenAmountMatch.end,
      ' ',
    );
  }
  // Strip any orphan "R$" left behind
  working = working.replaceAll(RegExp(r'\b[Rr]\$\s*'), ' ');

  // 5. Extract payment method phrase/word (longest multi-word phrases first)
  PaymentMethod? paymentMethod;
  const paymentPatterns = <(String, PaymentMethod)>[
    (r'cartao\s+de\s+credito', PaymentMethod.credit),
    (r'cartao\s+credito', PaymentMethod.credit),
    (r'cartao\s+de\s+debito', PaymentMethod.debit),
    (r'cartao\s+debito', PaymentMethod.debit),
    (r'em\s+especie', PaymentMethod.cash),
    (r'especie', PaymentMethod.cash),
    (r'dinheiro', PaymentMethod.cash),
    (r'pix', PaymentMethod.pix),
    (r'debito', PaymentMethod.debit),
    (r'credito', PaymentMethod.credit),
    (r'boleto', PaymentMethod.boleto),
    (r'transferencia', PaymentMethod.transfer),
    (r'cartao', PaymentMethod.credit),
  ];

  final tokens = working
      .trim()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  final normTokens = [for (final t in tokens) normalizeText(t)];

  for (final (pattern, method) in paymentPatterns) {
    final parts = pattern.split(r'\s+');
    var matchStart = -1;
    for (var i = 0; i <= normTokens.length - parts.length; i++) {
      var allEqual = true;
      for (var j = 0; j < parts.length; j++) {
        final cleanedTok = normTokens[i + j].replaceAll(
          RegExp(r'^[^a-z0-9]+|[^a-z0-9]+$'),
          '',
        );
        if (cleanedTok != parts[j]) {
          allEqual = false;
          break;
        }
      }
      if (allEqual) {
        matchStart = i;
        break;
      }
    }
    if (matchStart != -1) {
      paymentMethod = method;
      var removeStart = matchStart;
      var removeCount = parts.length;
      if (removeStart > 0 &&
          _trailingPrepositions.contains(
            normTokens[removeStart - 1].replaceAll(
              RegExp(r'[^a-z0-9]'),
              '',
            ),
          )) {
        removeStart -= 1;
        removeCount += 1;
      }
      tokens.removeRange(removeStart, removeStart + removeCount);
      normTokens.removeRange(removeStart, removeStart + removeCount);
      break;
    }
  }

  if (paymentMethod == null &&
      installmentCount != null &&
      installmentCount >= 2) {
    paymentMethod = PaymentMethod.credit;
  }

  // 6. Clean leading action verb ("gastei", "paguei", "recebi") & dangling prepositions
  var hasIncomeWord = false;
  for (final nt in normTokens) {
    final clean = nt.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (_incomeKeywords.contains(clean)) {
      hasIncomeWord = true;
      break;
    }
  }

  if (tokens.length > 1) {
    final firstNorm = normTokens.first.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (_leadingActionVerbs.contains(firstNorm)) {
      tokens.removeAt(0);
      normTokens.removeAt(0);
    }
  }
  while (tokens.length > 1 &&
      _trailingPrepositions.contains(
        normTokens.first.replaceAll(RegExp(r'[^a-z0-9]'), ''),
      )) {
    tokens.removeAt(0);
    normTokens.removeAt(0);
  }
  while (tokens.length > 1 &&
      _trailingPrepositions.contains(
        normTokens.last.replaceAll(RegExp(r'[^a-z0-9]'), ''),
      )) {
    tokens.removeLast();
    normTokens.removeLast();
  }

  final cleanedMerchantRaw = tokens
      .join(' ')
      .replaceAll(RegExp(r'^[,;:\-–—·]+\s*|\s*[,;:\-–—·]+$'), '')
      .trim();

  final kind = explicitExpense
      ? TxKind.expense
      : ((explicitIncome || hasIncomeWord) ? TxKind.income : TxKind.expense);

  final merchant = capitalizeMerchantTitle(cleanedMerchantRaw);
  final description = (installmentCount != null && installmentCount >= 2)
      ? (merchant.isEmpty ? '${installmentCount}x' : '$merchant ${installmentCount}x')
      : merchant;

  SpendingCategory? category;
  Essentiality? essentiality;
  if (kind == TxKind.expense) {
    final targetText = merchant.isNotEmpty ? merchant : trimmed;
    final (inferredCat, inferredEss) = inferExpenseClassification(
      targetText,
      rules: rules,
      recentTransactions: recentTransactions,
    );
    category = inferredCat;
    essentiality = inferredEss;
  }

  final uniqueTags = decodeTags(encodeTags(extractedTags));

  return NaturalEntryParseResult(
    rawPhrase: trimmed,
    amountCents: parsedAmountCents,
    kind: kind,
    merchant: merchant,
    description: description,
    paymentMethod: paymentMethod,
    installmentCount: installmentCount,
    category: category,
    essentiality: essentiality,
    tags: uniqueTags,
  );
}
