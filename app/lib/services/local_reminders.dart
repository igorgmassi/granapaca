import 'dart:math' as math;

import '../demo/demo_data.dart' show formatBrl;
import '../finance/model.dart';
import '../finance/planning_queries.dart';
import '../finance/queries.dart';
import '../finance/taxonomy.dart';
import '../state/app_state.dart' show AlertTarget, AppAlert;

enum LocalReminderKind {
  cardBillDueSoon,
  budgetThresholdReached,
  subscriptionRenewalSoon,
  gpacaBackupOverdue,
}

class LocalReminder {
  const LocalReminder({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.dateLabel,
    required this.target,
    this.targetBankId,
    this.isRead = false,
  });

  final String id;
  final LocalReminderKind kind;
  final String title;
  final String body;
  final String dateLabel;
  final AlertTarget target;
  final String? targetBankId;
  final bool isRead;

  LocalReminder copyWith({bool? isRead}) => LocalReminder(
    id: id,
    kind: kind,
    title: title,
    body: body,
    dateLabel: dateLabel,
    target: target,
    targetBankId: targetBankId,
    isRead: isRead ?? this.isRead,
  );

  AppAlert toAppAlert() => AppAlert(
    id: id,
    title: title,
    body: body,
    dateLabel: dateLabel,
    target: target,
    targetBankId: targetBankId,
    isRead: isRead,
  );
}

/// Pure, deterministic on-device reminder evaluator with zero push channels,
/// zero network calls, and calm judgment-free pt-BR phrasing.
List<LocalReminder> evaluateLocalReminders({
  required Dataset dataset,
  required DateTime referenceMonth,
  DateTime? todayOverride,
  List<CardBill> syncedCardBills = const [],
  List<Budget> budgets = const [],
  DateTime? lastGpacaBackupAtUtc,
  bool isLocalDeviceMode = false,
  bool sharedExpensesEnabled = false,
  Set<String> readReminderIds = const {},
  Set<String> dismissedReminderIds = const {},
  bool defaultRead = false,
  int cardDueSoonWindowDays = 5,
  int subscriptionWindowDays = 5,
  int backupOverdueDays = 14,
}) {
  final rawToday = todayOverride ?? dataset.today;
  final today = DateTime(rawToday.year, rawToday.month, rawToday.day);
  final todayLabel = formatFullDate(today);
  final month = DateTime(referenceMonth.year, referenceMonth.month);
  final reminders = <LocalReminder>[];

  // 1. Open credit card bills due within [0..cardDueSoonWindowDays] days.
  for (final account in dataset.accounts) {
    if (account.kind != AccountKind.creditCard) continue;
    final bills = cardBills(
      dataset,
      account.id,
      syncedCardBills: syncedCardBills,
    );
    for (final bill in bills) {
      if (!bill.isOpen || bill.totalCents <= 0) continue;
      final dueDay = DateTime(
        bill.dueDate.year,
        bill.dueDate.month,
        bill.dueDate.day,
      );
      final daysUntilDue = dueDay.difference(today).inDays;
      if (daysUntilDue < 0 || daysUntilDue > cardDueSoonWindowDays) continue;

      final id =
          'local-rem-bill-${account.id}-${bill.year}-'
          '${bill.month.toString().padLeft(2, '0')}';
      if (dismissedReminderIds.contains(id)) continue;

      final title = daysUntilDue == 0
          ? 'Fatura de ${account.name} vence hoje'
          : daysUntilDue == 1
          ? 'Fatura de ${account.name} vence amanhã'
          : 'Fatura de ${account.name} vence em $daysUntilDue dias';
      final body =
          'Vencimento em ${formatFullDate(dueDay)} com total aberto de '
          '${formatBrl(bill.totalCents)}.';

      reminders.add(
        LocalReminder(
          id: id,
          kind: LocalReminderKind.cardBillDueSoon,
          title: title,
          body: body,
          dateLabel: todayLabel,
          target: AlertTarget.bankAurora,
          targetBankId: account.bankId,
          isRead: readReminderIds.contains(id) || defaultRead,
        ),
      );
    }
  }

  // 2. Category budgets reaching or exceeding alertThreshold (default 80%).
  if (budgets.isNotEmpty) {
    final (from, to) = monthRange(month);
    final monthKey =
        '${month.year}-${month.month.toString().padLeft(2, '0')}';
    for (final budget in budgets) {
      if (budget.limitCents <= 0) continue;
      final spentCents = _categorySpentInRange(
        dataset.transactions,
        budget.category,
        from,
        to,
      );
      final thresholdCents = (budget.limitCents * budget.alertThreshold).ceil();
      if (spentCents < thresholdCents) continue;

      final id = 'local-rem-budget-${budget.id}-$monthKey';
      if (dismissedReminderIds.contains(id)) continue;

      final pct = ((spentCents / budget.limitCents) * 100).round();
      final title = spentCents > budget.limitCents
          ? 'Orçamento de ${budget.category.label} em $pct% do planejado'
          : 'Orçamento de ${budget.category.label} chegou a $pct%';
      final body =
          'Em ${formatMonthYear(month)}, os gastos somam '
          '${formatBrl(spentCents)} de ${formatBrl(budget.limitCents)} '
          'planejados para a categoria.';

      reminders.add(
        LocalReminder(
          id: id,
          kind: LocalReminderKind.budgetThresholdReached,
          title: title,
          body: body,
          dateLabel: todayLabel,
          target: AlertTarget.spending,
          isRead: readReminderIds.contains(id) || defaultRead,
        ),
      );
    }
  }

  // 3. Recurring subscriptions renewing within [0..subscriptionWindowDays].
  final subscriptions = detectSubscriptions(dataset.transactions);
  for (final sub in subscriptions) {
    final nextRenewal = _nextSubscriptionRenewalDate(sub, today);
    final daysUntil = nextRenewal.difference(today).inDays;
    if (daysUntil < 0 || daysUntil > subscriptionWindowDays) continue;

    final id =
        'local-rem-sub-${sub.merchantKey}-${nextRenewal.year}-'
        '${nextRenewal.month.toString().padLeft(2, '0')}';
    if (dismissedReminderIds.contains(id)) continue;

    final title = daysUntil == 0
        ? 'Renovação prevista para hoje: ${sub.displayName}'
        : daysUntil == 1
        ? 'Assinatura renova amanhã: ${sub.displayName}'
        : 'Assinatura próxima: ${sub.displayName} em $daysUntil dias';
    final body =
        'Recorrência estimada em ${formatFullDate(nextRenewal)} com média '
        'mensal de ${formatBrl(sub.averageCents)}.';

    reminders.add(
      LocalReminder(
        id: id,
        kind: LocalReminderKind.subscriptionRenewalSoon,
        title: title,
        body: body,
        dateLabel: todayLabel,
        target: AlertTarget.spending,
        isRead: readReminderIds.contains(id) || defaultRead,
      ),
    );
  }

  // 4. Encrypted .gpaca backup overdue (> backupOverdueDays or never exported).
  const backupId = 'local-rem-backup-gpaca';
  if (!dismissedReminderIds.contains(backupId)) {
    if (lastGpacaBackupAtUtc != null) {
      final lastLocal = lastGpacaBackupAtUtc.toLocal();
      final lastDay = DateTime(lastLocal.year, lastLocal.month, lastLocal.day);
      final daysSince = today.difference(lastDay).inDays;
      if (daysSince > backupOverdueDays) {
        reminders.add(
          LocalReminder(
            id: backupId,
            kind: LocalReminderKind.gpacaBackupOverdue,
            title: 'Cópia cifrada (.gpaca) feita há $daysSince dias',
            body:
                'Última exportação em ${formatFullDate(lastDay)}. Quando '
                'puder, gere um novo arquivo .gpaca em Ajustes.',
            dateLabel: todayLabel,
            target: AlertTarget.settings,
            isRead: readReminderIds.contains(backupId) || defaultRead,
          ),
        );
      }
    } else if ((isLocalDeviceMode || sharedExpensesEnabled) &&
        dataset.transactions.isNotEmpty) {
      reminders.add(
        LocalReminder(
          id: backupId,
          kind: LocalReminderKind.gpacaBackupOverdue,
          title: 'Guarde uma cópia cifrada (.gpaca) fora do aparelho',
          body:
              'Você já tem lançamentos locais salvos. Exporte um arquivo '
              '.gpaca com frase-senha em Ajustes para manter um backup externo.',
          dateLabel: todayLabel,
          target: AlertTarget.settings,
          isRead: readReminderIds.contains(backupId) || defaultRead,
        ),
      );
    }
  }

  return List.unmodifiable(reminders);
}

int _categorySpentInRange(
  Iterable<Transaction> transactions,
  SpendingCategory category,
  DateTime from,
  DateTime to,
) {
  var cents = 0;
  for (final t in transactions) {
    if (!isSpending(t)) continue;
    if (t.date.isBefore(from) || !t.date.isBefore(to)) continue;
    if (t.splits.isNotEmpty) {
      final sign = t.amountCents < 0 ? 1 : -1;
      for (final split in t.splits) {
        if ((split.category ?? t.category) == category) {
          cents += sign * split.amountCents.abs();
        }
      }
    } else if (t.category == category) {
      cents -= t.amountCents;
    }
  }
  return math.max(0, cents);
}

DateTime _nextSubscriptionRenewalDate(
  DetectedSubscription sub,
  DateTime today,
) {
  DateTime clampedDate(int year, int month, int desiredDay) {
    final maxDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, desiredDay.clamp(1, maxDay));
  }

  final currentMonthCandidate = clampedDate(
    today.year,
    today.month,
    sub.typicalDayOfMonth,
  );
  final alreadyChargedThisMonth =
      sub.lastDate.year == today.year && sub.lastDate.month == today.month;

  if (!alreadyChargedThisMonth && !currentMonthCandidate.isBefore(today)) {
    return currentMonthCandidate;
  }

  final nextMonth = DateTime(today.year, today.month + 1, 1);
  return clampedDate(nextMonth.year, nextMonth.month, sub.typicalDayOfMonth);
}
