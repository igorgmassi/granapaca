import 'dart:math' as math;

import '../demo/demo_data.dart';
import 'cards_transfers_engine.dart';
import 'model.dart';
import 'planning_queries.dart';
import 'queries.dart';
import 'taxonomy.dart';

/// User preference for a detected recurring subscription
/// (`PUT /api/v1/planning/subscriptions/preferences`).
class SubscriptionPreference {
  const SubscriptionPreference({
    required this.merchantNormalized,
    required this.status,
    this.expectedDay,
    this.notes,
  });

  final String merchantNormalized;

  /// `'confirmed'`, `'ignored'`, or `'canceled'`.
  final String status;
  final int? expectedDay;
  final String? notes;

  bool get isIgnoredOrCanceled =>
      status == 'ignored' || status == 'canceled';

  factory SubscriptionPreference.fromJson(Map<String, dynamic> json) =>
      SubscriptionPreference(
        merchantNormalized: (json['merchantNormalized'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'confirmed',
        expectedDay: (json['expectedDay'] as num?)?.toInt(),
        notes: json['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
    'merchantNormalized': merchantNormalized,
    'status': status,
    if (expectedDay != null) 'expectedDay': expectedDay,
    if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
  };
}

class SubscriptionRadarItem {
  const SubscriptionRadarItem({
    required this.merchantNormalized,
    required this.displayName,
    this.category,
    required this.categoryLabel,
    required this.estimatedMonthlyCents,
    required this.estimatedAnnualCents,
    required this.occurrences,
    required this.monthsDetected,
    required this.lastChargedOn,
    required this.averageDayOfMonth,
    required this.possiblyUnused,
    this.unusedReason,
    this.previousAmountCents,
    required this.currentAmountCents,
    required this.priceChangeCents,
    required this.priceChangePercent,
    required this.hasPriceIncrease,
    required this.nextExpectedOn,
    required this.daysUntilNextCharge,
    this.cadence = 'monthly',
    this.preferenceStatus,
  });

  final String merchantNormalized;
  final String displayName;
  final SpendingCategory? category;
  final String categoryLabel;
  final int estimatedMonthlyCents;
  final int estimatedAnnualCents;
  final int occurrences;
  final int monthsDetected;
  final String lastChargedOn;
  final int averageDayOfMonth;
  final bool possiblyUnused;
  final String? unusedReason;
  final int? previousAmountCents;
  final int currentAmountCents;
  final int priceChangeCents;
  final double priceChangePercent;
  final bool hasPriceIncrease;
  final String nextExpectedOn;
  final int daysUntilNextCharge;
  final String cadence;
  final String? preferenceStatus;

  factory SubscriptionRadarItem.fromJson(Map<String, dynamic> json) {
    SpendingCategory? parsedCat;
    final rawCat = (json['category'] as String?)?.toLowerCase().trim();
    if (rawCat != null) {
      for (final c in SpendingCategory.values) {
        if (c.name.toLowerCase() == rawCat) {
          parsedCat = c;
          break;
        }
      }
    }
    return SubscriptionRadarItem(
      merchantNormalized: (json['merchantNormalized'] as String?) ?? '',
      displayName: (json['displayName'] as String?) ?? '',
      category: parsedCat,
      categoryLabel:
          (json['categoryLabel'] as String?) ??
          parsedCat?.label ??
          'Assinaturas e serviços',
      estimatedMonthlyCents:
          (json['estimatedMonthlyCents'] as num?)?.toInt() ?? 0,
      estimatedAnnualCents:
          (json['estimatedAnnualCents'] as num?)?.toInt() ?? 0,
      occurrences: (json['occurrences'] as num?)?.toInt() ?? 0,
      monthsDetected: (json['monthsDetected'] as num?)?.toInt() ?? 0,
      lastChargedOn: (json['lastChargedOn'] as String?) ?? '',
      averageDayOfMonth: (json['averageDayOfMonth'] as num?)?.toInt() ?? 1,
      possiblyUnused: (json['possiblyUnused'] as bool?) ?? false,
      unusedReason: json['unusedReason'] as String?,
      previousAmountCents: (json['previousAmountCents'] as num?)?.toInt(),
      currentAmountCents: (json['currentAmountCents'] as num?)?.toInt() ?? 0,
      priceChangeCents: (json['priceChangeCents'] as num?)?.toInt() ?? 0,
      priceChangePercent:
          (json['priceChangePercent'] as num?)?.toDouble() ?? 0.0,
      hasPriceIncrease: (json['hasPriceIncrease'] as bool?) ?? false,
      nextExpectedOn: (json['nextExpectedOn'] as String?) ?? '',
      daysUntilNextCharge: (json['daysUntilNextCharge'] as num?)?.toInt() ?? 0,
      cadence: (json['cadence'] as String?) ?? 'monthly',
      preferenceStatus: json['preferenceStatus'] as String?,
    );
  }
}

class SubscriptionPriceIncrease {
  const SubscriptionPriceIncrease({
    required this.merchantNormalized,
    required this.displayName,
    required this.previousAmountCents,
    required this.currentAmountCents,
    required this.increaseCents,
    required this.increasePercent,
    required this.annualImpactCents,
    required this.detectedOn,
  });

  final String merchantNormalized;
  final String displayName;
  final int previousAmountCents;
  final int currentAmountCents;
  final int increaseCents;
  final double increasePercent;
  final int annualImpactCents;
  final String detectedOn;

  factory SubscriptionPriceIncrease.fromJson(Map<String, dynamic> json) =>
      SubscriptionPriceIncrease(
        merchantNormalized: (json['merchantNormalized'] as String?) ?? '',
        displayName: (json['displayName'] as String?) ?? '',
        previousAmountCents:
            (json['previousAmountCents'] as num?)?.toInt() ?? 0,
        currentAmountCents: (json['currentAmountCents'] as num?)?.toInt() ?? 0,
        increaseCents: (json['increaseCents'] as num?)?.toInt() ?? 0,
        increasePercent: (json['increasePercent'] as num?)?.toDouble() ?? 0.0,
        annualImpactCents: (json['annualImpactCents'] as num?)?.toInt() ?? 0,
        detectedOn: (json['detectedOn'] as String?) ?? '',
      );
}

class SubscriptionDueCalendarItem {
  const SubscriptionDueCalendarItem({
    required this.merchantNormalized,
    required this.displayName,
    required this.expectedOn,
    required this.daysUntilDue,
    required this.expectedAmountCents,
    required this.status,
  });

  final String merchantNormalized;
  final String displayName;
  final String expectedOn;
  final int daysUntilDue;
  final int expectedAmountCents;
  final String status;

  factory SubscriptionDueCalendarItem.fromJson(Map<String, dynamic> json) =>
      SubscriptionDueCalendarItem(
        merchantNormalized: (json['merchantNormalized'] as String?) ?? '',
        displayName: (json['displayName'] as String?) ?? '',
        expectedOn: (json['expectedOn'] as String?) ?? '',
        daysUntilDue: (json['daysUntilDue'] as num?)?.toInt() ?? 0,
        expectedAmountCents:
            (json['expectedAmountCents'] as num?)?.toInt() ?? 0,
        status: (json['status'] as String?) ?? 'upcoming',
      );
}

class SubscriptionsRadarReport {
  const SubscriptionsRadarReport({
    required this.month,
    required this.monthlyTotalCents,
    required this.annualTotalCents,
    required this.activeCount,
    required this.priceIncreaseCount,
    required this.annualizedIncreaseImpactCents,
    required this.subscriptions,
    required this.priceIncreases,
    required this.dueCalendar,
    required this.ignoredMerchants,
  });

  final String month;
  final int monthlyTotalCents;
  final int annualTotalCents;
  final int activeCount;
  final int priceIncreaseCount;
  final int annualizedIncreaseImpactCents;
  final List<SubscriptionRadarItem> subscriptions;
  final List<SubscriptionPriceIncrease> priceIncreases;
  final List<SubscriptionDueCalendarItem> dueCalendar;
  final List<String> ignoredMerchants;

  factory SubscriptionsRadarReport.fromJson(Map<String, dynamic> json) =>
      SubscriptionsRadarReport(
        month: (json['month'] as String?) ?? '',
        monthlyTotalCents: (json['monthlyTotalCents'] as num?)?.toInt() ?? 0,
        annualTotalCents: (json['annualTotalCents'] as num?)?.toInt() ?? 0,
        activeCount: (json['activeCount'] as num?)?.toInt() ?? 0,
        priceIncreaseCount: (json['priceIncreaseCount'] as num?)?.toInt() ?? 0,
        annualizedIncreaseImpactCents:
            (json['annualizedIncreaseImpactCents'] as num?)?.toInt() ?? 0,
        subscriptions: ((json['subscriptions'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SubscriptionRadarItem.fromJson)
            .toList(growable: false),
        priceIncreases: ((json['priceIncreases'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SubscriptionPriceIncrease.fromJson)
            .toList(growable: false),
        dueCalendar: ((json['dueCalendar'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SubscriptionDueCalendarItem.fromJson)
            .toList(growable: false),
        ignoredMerchants:
            ((json['ignoredMerchants'] as List<dynamic>?) ?? const [])
                .map((e) => e.toString())
                .toList(growable: false),
      );
}

/// Guided Emergency Reserve tier (3, 6, or 12 months of essential expenses).
class EmergencyReserveTier {
  const EmergencyReserveTier({
    required this.months,
    required this.label,
    required this.recommendedProfile,
    required this.targetCents,
    required this.missingCents,
    required this.progressPercent,
    required this.isReached,
    required this.estimatedMonthsToReach,
  });

  final int months;
  final String label;
  final String recommendedProfile;
  final int targetCents;
  final int missingCents;
  final double progressPercent;
  final bool isReached;
  final int estimatedMonthsToReach;

  factory EmergencyReserveTier.fromJson(Map<String, dynamic> json) =>
      EmergencyReserveTier(
        months: (json['months'] as num?)?.toInt() ?? 6,
        label: (json['label'] as String?) ?? '',
        recommendedProfile: (json['recommendedProfile'] as String?) ?? '',
        targetCents: (json['targetCents'] as num?)?.toInt() ?? 0,
        missingCents: (json['missingCents'] as num?)?.toInt() ?? 0,
        progressPercent: (json['progressPercent'] as num?)?.toDouble() ?? 0.0,
        isReached: (json['isReached'] as bool?) ?? false,
        estimatedMonthsToReach:
            (json['estimatedMonthsToReach'] as num?)?.toInt() ?? 0,
      );
}

class EmergencyReserveReport {
  const EmergencyReserveReport({
    required this.monthlyEssentialBaselineCents,
    required this.monthsAnalyzed,
    required this.selectedTargetMonths,
    required this.targetCents,
    required this.currentReserveCents,
    required this.missingCents,
    required this.progressPercent,
    required this.coveredMonths,
    required this.savingsAccountsBalanceCents,
    this.linkedGoalId,
    this.linkedGoalName,
    required this.includeSavingsAccounts,
    this.monthlyContributionCents,
    required this.suggestedMonthlyCents,
    required this.estimatedMonthsToTarget,
    required this.tiers,
  });

  final int monthlyEssentialBaselineCents;
  final int monthsAnalyzed;
  final int selectedTargetMonths;
  final int targetCents;
  final int currentReserveCents;
  final int missingCents;
  final double progressPercent;
  final double coveredMonths;
  final int savingsAccountsBalanceCents;
  final String? linkedGoalId;
  final String? linkedGoalName;
  final bool includeSavingsAccounts;
  final int? monthlyContributionCents;
  final int suggestedMonthlyCents;
  final int estimatedMonthsToTarget;
  final List<EmergencyReserveTier> tiers;

  factory EmergencyReserveReport.fromJson(Map<String, dynamic> json) =>
      EmergencyReserveReport(
        monthlyEssentialBaselineCents:
            (json['monthlyEssentialBaselineCents'] as num?)?.toInt() ?? 0,
        monthsAnalyzed: (json['monthsAnalyzed'] as num?)?.toInt() ?? 0,
        selectedTargetMonths:
            (json['selectedTargetMonths'] as num?)?.toInt() ?? 6,
        targetCents: (json['targetCents'] as num?)?.toInt() ?? 0,
        currentReserveCents:
            (json['currentReserveCents'] as num?)?.toInt() ?? 0,
        missingCents: (json['missingCents'] as num?)?.toInt() ?? 0,
        progressPercent: (json['progressPercent'] as num?)?.toDouble() ?? 0.0,
        coveredMonths: (json['coveredMonths'] as num?)?.toDouble() ?? 0.0,
        savingsAccountsBalanceCents:
            (json['savingsAccountsBalanceCents'] as num?)?.toInt() ?? 0,
        linkedGoalId: json['linkedGoalId']?.toString(),
        linkedGoalName: json['linkedGoalName'] as String?,
        includeSavingsAccounts:
            (json['includeSavingsAccounts'] as bool?) ?? true,
        monthlyContributionCents:
            (json['monthlyContributionCents'] as num?)?.toInt(),
        suggestedMonthlyCents:
            (json['suggestedMonthlyCents'] as num?)?.toInt() ?? 0,
        estimatedMonthsToTarget:
            (json['estimatedMonthsToTarget'] as num?)?.toInt() ?? 0,
        tiers: ((json['tiers'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EmergencyReserveTier.fromJson)
            .toList(growable: false),
      );
}

/// Goal ("caixinha") horizon classification without judgment.
enum GoalHorizonKind {
  shortTerm('Curto prazo', 'Até 12 meses'),
  mediumTerm('Médio prazo', '1 a 3 anos'),
  longTerm('Longo prazo', 'Acima de 3 anos');

  const GoalHorizonKind(this.label, this.rangeLabel);

  final String label;
  final String rangeLabel;
}

class GoalHorizonPlan {
  const GoalHorizonPlan({
    required this.goal,
    required this.horizon,
    required this.monthsRemaining,
    required this.suggestedMonthlyCents,
  });

  final Goal goal;
  final GoalHorizonKind horizon;
  final int? monthsRemaining;
  final int suggestedMonthlyCents;
}

/// Cited monetary figure returned by deterministic Paçoca endpoints.
class CitedNumberItem {
  const CitedNumberItem({
    required this.label,
    required this.amountCents,
    required this.formatted,
  });

  final String label;
  final int amountCents;
  final String formatted;

  factory CitedNumberItem.fromJson(Map<String, dynamic> json) =>
      CitedNumberItem(
        label: (json['label'] as String?) ?? '',
        amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
        formatted: (json['formatted'] as String?) ?? '',
      );
}

class Rule503020Snapshot {
  const Rule503020Snapshot({
    required this.needsCents,
    required this.wantsCents,
    required this.savingsCents,
    required this.needsPercent,
    required this.wantsPercent,
    required this.savingsPercent,
    required this.needsDeviationPoints,
    required this.wantsDeviationPoints,
    required this.savingsDeviationPoints,
  });

  final int needsCents;
  final int wantsCents;
  final int savingsCents;
  final double needsPercent;
  final double wantsPercent;
  final double savingsPercent;
  final double needsDeviationPoints;
  final double wantsDeviationPoints;
  final double savingsDeviationPoints;

  factory Rule503020Snapshot.fromJson(Map<String, dynamic> json) =>
      Rule503020Snapshot(
        needsCents: (json['needsCents'] as num?)?.toInt() ?? 0,
        wantsCents: (json['wantsCents'] as num?)?.toInt() ?? 0,
        savingsCents: (json['savingsCents'] as num?)?.toInt() ?? 0,
        needsPercent: (json['needsPercent'] as num?)?.toDouble() ?? 0.0,
        wantsPercent: (json['wantsPercent'] as num?)?.toDouble() ?? 0.0,
        savingsPercent: (json['savingsPercent'] as num?)?.toDouble() ?? 0.0,
        needsDeviationPoints:
            (json['needsDeviationPoints'] as num?)?.toDouble() ?? 0.0,
        wantsDeviationPoints:
            (json['wantsDeviationPoints'] as num?)?.toDouble() ?? 0.0,
        savingsDeviationPoints:
            (json['savingsDeviationPoints'] as num?)?.toDouble() ?? 0.0,
      );
}

class CategoryVarianceItem {
  const CategoryVarianceItem({
    required this.categoryKey,
    required this.categoryLabel,
    required this.monthSpentCents,
    required this.threeMonthAverageCents,
    required this.deltaCents,
    required this.deltaPercent,
  });

  final String categoryKey;
  final String categoryLabel;
  final int monthSpentCents;
  final int threeMonthAverageCents;
  final int deltaCents;
  final double deltaPercent;

  factory CategoryVarianceItem.fromJson(Map<String, dynamic> json) =>
      CategoryVarianceItem(
        categoryKey: (json['category'] as String?) ?? 'other',
        categoryLabel: (json['categoryLabel'] as String?) ?? 'Outros',
        monthSpentCents: (json['monthSpentCents'] as num?)?.toInt() ?? 0,
        threeMonthAverageCents:
            (json['threeMonthAverageCents'] as num?)?.toInt() ?? 0,
        deltaCents: (json['deltaCents'] as num?)?.toInt() ?? 0,
        deltaPercent: (json['deltaPercent'] as num?)?.toDouble() ?? 0.0,
      );
}

/// Deterministic monthly closing ("Resumo da Toca" — `GET /api/v1/assistant/monthly-closing`).
class MonthlyClosingReport {
  const MonthlyClosingReport({
    required this.month,
    required this.spentCents,
    required this.receivedCents,
    required this.leftoverCents,
    required this.threeMonthAverageSpentCents,
    required this.threeMonthAverageReceivedCents,
    required this.threeMonthAverageLeftoverCents,
    required this.baselineMonthsCount,
    required this.spentVsAverageDeltaCents,
    required this.spentVsAverageDeltaPercent,
    required this.rule503020,
    required this.categoryVariances,
    required this.summaryText,
    required this.highlights,
    required this.numbersCited,
  });

  final String month;
  final int spentCents;
  final int receivedCents;
  final int leftoverCents;
  final int threeMonthAverageSpentCents;
  final int threeMonthAverageReceivedCents;
  final int threeMonthAverageLeftoverCents;
  final int baselineMonthsCount;
  final int spentVsAverageDeltaCents;
  final double spentVsAverageDeltaPercent;
  final Rule503020Snapshot rule503020;
  final List<CategoryVarianceItem> categoryVariances;
  final String summaryText;
  final List<String> highlights;
  final List<CitedNumberItem> numbersCited;

  factory MonthlyClosingReport.fromJson(Map<String, dynamic> json) =>
      MonthlyClosingReport(
        month: (json['month'] as String?) ?? '',
        spentCents: (json['spentCents'] as num?)?.toInt() ?? 0,
        receivedCents: (json['receivedCents'] as num?)?.toInt() ?? 0,
        leftoverCents: (json['leftoverCents'] as num?)?.toInt() ?? 0,
        threeMonthAverageSpentCents:
            (json['threeMonthAverageSpentCents'] as num?)?.toInt() ?? 0,
        threeMonthAverageReceivedCents:
            (json['threeMonthAverageReceivedCents'] as num?)?.toInt() ?? 0,
        threeMonthAverageLeftoverCents:
            (json['threeMonthAverageLeftoverCents'] as num?)?.toInt() ?? 0,
        baselineMonthsCount:
            (json['baselineMonthsCount'] as num?)?.toInt() ?? 0,
        spentVsAverageDeltaCents:
            (json['spentVsAverageDeltaCents'] as num?)?.toInt() ?? 0,
        spentVsAverageDeltaPercent:
            (json['spentVsAverageDeltaPercent'] as num?)?.toDouble() ?? 0.0,
        rule503020: Rule503020Snapshot.fromJson(
          (json['rule503020'] as Map<String, dynamic>?) ?? const {},
        ),
        categoryVariances:
            ((json['categoryVariances'] as List<dynamic>?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(CategoryVarianceItem.fromJson)
                .toList(growable: false),
        summaryText: (json['summaryText'] as String?) ?? '',
        highlights: ((json['highlights'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
        numbersCited: ((json['numbersCited'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CitedNumberItem.fromJson)
            .toList(growable: false),
      );
}

class PurchaseSimulationMonthItem {
  const PurchaseSimulationMonthItem({
    required this.month,
    required this.installmentNumber,
    required this.simulatedInstallmentCents,
    required this.existingCardCommitmentsCents,
    required this.projectedLeftoverBeforePurchaseCents,
    required this.projectedLeftoverAfterPurchaseCents,
    required this.projectedFreeAfterGoalsCents,
    required this.exceedsCategoryBudget,
  });

  final String month;
  final int installmentNumber;
  final int simulatedInstallmentCents;
  final int existingCardCommitmentsCents;
  final int projectedLeftoverBeforePurchaseCents;
  final int projectedLeftoverAfterPurchaseCents;
  final int projectedFreeAfterGoalsCents;
  final bool exceedsCategoryBudget;

  factory PurchaseSimulationMonthItem.fromJson(Map<String, dynamic> json) =>
      PurchaseSimulationMonthItem(
        month: (json['month'] as String?) ?? '',
        installmentNumber: (json['installmentNumber'] as num?)?.toInt() ?? 1,
        simulatedInstallmentCents:
            (json['simulatedInstallmentCents'] as num?)?.toInt() ?? 0,
        existingCardCommitmentsCents:
            (json['existingCardCommitmentsCents'] as num?)?.toInt() ?? 0,
        projectedLeftoverBeforePurchaseCents:
            (json['projectedLeftoverBeforePurchaseCents'] as num?)?.toInt() ??
            0,
        projectedLeftoverAfterPurchaseCents:
            (json['projectedLeftoverAfterPurchaseCents'] as num?)?.toInt() ?? 0,
        projectedFreeAfterGoalsCents:
            (json['projectedFreeAfterGoalsCents'] as num?)?.toInt() ?? 0,
        exceedsCategoryBudget:
            (json['exceedsCategoryBudget'] as bool?) ?? false,
      );
}

/// Deterministic "Cabe no bolso?" simulation (`POST /api/v1/assistant/simulate-purchase`).
class PurchaseSimulationReport {
  const PurchaseSimulationReport({
    required this.description,
    required this.totalAmountCents,
    required this.installments,
    required this.firstInstallmentCents,
    required this.standardInstallmentCents,
    required this.exactInstallmentsSumCents,
    required this.firstChargeMonth,
    required this.verdict,
    required this.verdictLabel,
    required this.summaryText,
    required this.estimatedMonthlyIncomeCents,
    required this.baselineMonthlyExpensesCents,
    required this.activeGoalsMonthlyCommitmentCents,
    this.categoryBudgetLimitCents,
    required this.exceedsCategoryBudget,
    this.recommendedInstallments,
    required this.monthsToSaveInCash,
    required this.monthlyTimeline,
    required this.numbersCited,
  });

  final String description;
  final int totalAmountCents;
  final int installments;
  final int firstInstallmentCents;
  final int standardInstallmentCents;
  final int exactInstallmentsSumCents;
  final String firstChargeMonth;

  /// `'fits'`, `'tight'`, or `'does_not_fit'`.
  final String verdict;
  final String verdictLabel;
  final String summaryText;
  final int estimatedMonthlyIncomeCents;
  final int baselineMonthlyExpensesCents;
  final int activeGoalsMonthlyCommitmentCents;
  final int? categoryBudgetLimitCents;
  final bool exceedsCategoryBudget;
  final int? recommendedInstallments;
  final int monthsToSaveInCash;
  final List<PurchaseSimulationMonthItem> monthlyTimeline;
  final List<CitedNumberItem> numbersCited;

  factory PurchaseSimulationReport.fromJson(Map<String, dynamic> json) =>
      PurchaseSimulationReport(
        description: (json['description'] as String?) ?? '',
        totalAmountCents: (json['totalAmountCents'] as num?)?.toInt() ?? 0,
        installments: (json['installments'] as num?)?.toInt() ?? 1,
        firstInstallmentCents:
            (json['firstInstallmentCents'] as num?)?.toInt() ?? 0,
        standardInstallmentCents:
            (json['standardInstallmentCents'] as num?)?.toInt() ?? 0,
        exactInstallmentsSumCents:
            (json['exactInstallmentsSumCents'] as num?)?.toInt() ?? 0,
        firstChargeMonth: (json['firstChargeMonth'] as String?) ?? '',
        verdict: (json['verdict'] as String?) ?? 'tight',
        verdictLabel: (json['verdictLabel'] as String?) ?? '',
        summaryText: (json['summaryText'] as String?) ?? '',
        estimatedMonthlyIncomeCents:
            (json['estimatedMonthlyIncomeCents'] as num?)?.toInt() ?? 0,
        baselineMonthlyExpensesCents:
            (json['baselineMonthlyExpensesCents'] as num?)?.toInt() ?? 0,
        activeGoalsMonthlyCommitmentCents:
            (json['activeGoalsMonthlyCommitmentCents'] as num?)?.toInt() ?? 0,
        categoryBudgetLimitCents:
            (json['categoryBudgetLimitCents'] as num?)?.toInt(),
        exceedsCategoryBudget:
            (json['exceedsCategoryBudget'] as bool?) ?? false,
        recommendedInstallments:
            (json['recommendedInstallments'] as num?)?.toInt(),
        monthsToSaveInCash: (json['monthsToSaveInCash'] as num?)?.toInt() ?? 0,
        monthlyTimeline:
            ((json['monthlyTimeline'] as List<dynamic>?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(PurchaseSimulationMonthItem.fromJson)
                .toList(growable: false),
        numbersCited: ((json['numbersCited'] as List<dynamic>?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CitedNumberItem.fromJson)
            .toList(growable: false),
      );
}

/// Repeated manual-correction permanent rule suggestion (`GET /api/v1/rules/suggestions`).
class RuleSuggestionItem {
  const RuleSuggestionItem({
    required this.suggestionKey,
    required this.suggestedName,
    this.matchCnpj,
    this.merchantNormalized,
    this.category,
    this.categoryLabel,
    this.essentiality,
    this.brand,
    required this.manualCorrectionsCount,
    required this.matchingTransactionsCount,
    required this.sampleTransactionIds,
    required this.explanation,
  });

  final String suggestionKey;
  final String suggestedName;
  final String? matchCnpj;
  final String? merchantNormalized;
  final SpendingCategory? category;
  final String? categoryLabel;
  final Essentiality? essentiality;
  final String? brand;
  final int manualCorrectionsCount;
  final int matchingTransactionsCount;
  final List<String> sampleTransactionIds;
  final String explanation;

  factory RuleSuggestionItem.fromJson(Map<String, dynamic> json) {
    SpendingCategory? parsedCat;
    final rawCat = (json['category'] as String?)?.toLowerCase().trim();
    if (rawCat != null) {
      for (final c in SpendingCategory.values) {
        if (c.name.toLowerCase() == rawCat) {
          parsedCat = c;
          break;
        }
      }
    }
    Essentiality? parsedEss;
    final rawEss = (json['essentiality'] as String?)?.toLowerCase().trim();
    if (rawEss != null) {
      for (final e in Essentiality.values) {
        if (e.name.toLowerCase() == rawEss) {
          parsedEss = e;
          break;
        }
      }
    }
    return RuleSuggestionItem(
      suggestionKey: (json['suggestionKey'] as String?) ?? '',
      suggestedName: (json['suggestedName'] as String?) ?? 'Regra sugerida',
      matchCnpj: json['matchCnpj'] as String?,
      merchantNormalized: json['merchantNormalized'] as String?,
      category: parsedCat,
      categoryLabel: (json['categoryLabel'] as String?) ?? parsedCat?.label,
      essentiality: parsedEss,
      brand: json['brand'] as String?,
      manualCorrectionsCount:
          (json['manualCorrectionsCount'] as num?)?.toInt() ?? 2,
      matchingTransactionsCount:
          (json['matchingTransactionsCount'] as num?)?.toInt() ?? 2,
      sampleTransactionIds:
          ((json['sampleTransactionIds'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .toList(growable: false),
      explanation: (json['explanation'] as String?) ?? '',
    );
  }
}

String _ym(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

String _isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _clampDay(int year, int month, int day) {
  final m = DateTime(year, month, 1);
  final maxD = DateTime(m.year, m.month + 1, 0).day;
  return DateTime(m.year, m.month, day.clamp(1, maxD));
}

/// Builds the full Subscriptions Radar with silent price-increase detection
/// (`>= 100` cents and `>= 3%`) and chronological due calendar.
SubscriptionsRadarReport buildSubscriptionsRadar({
  required Iterable<Transaction> transactions,
  required DateTime month,
  required DateTime today,
  Map<String, SubscriptionPreference> preferences = const {},
}) {
  final targetMonth = DateTime(month.year, month.month, 1);
  final windowStart = DateTime(targetMonth.year, targetMonth.month - 5, 1);
  final (_, windowEnd) = monthRange(targetMonth);

  final byMerchant = <String, List<Transaction>>{};
  for (final t in transactions) {
    if (t.kind != TxKind.expense || t.isAtypical || t.installment != null) {
      continue;
    }
    if (t.date.isBefore(windowStart) || !t.date.isBefore(windowEnd)) continue;
    final key = merchantKeyFor(t.description);
    if (key.isEmpty) continue;
    byMerchant.putIfAbsent(key, () => []).add(t);
  }

  final activeItems = <SubscriptionRadarItem>[];
  final increases = <SubscriptionPriceIncrease>[];
  final calendar = <SubscriptionDueCalendarItem>[];
  final ignoredMerchants = <String>[];

  for (final entry in byMerchant.entries) {
    final pref = preferences[entry.key];
    if (pref != null && pref.isIgnoredOrCanceled) {
      ignoredMerchants.add(entry.key);
      continue;
    }

    final txs = [...entry.value]..sort((a, b) => a.date.compareTo(b.date));
    final byMonth = <(int, int), List<Transaction>>{};
    for (final t in txs) {
      byMonth.putIfAbsent((t.date.year, t.date.month), () => []).add(t);
    }
    final isConfirmed = pref?.status == 'confirmed';
    if (byMonth.length < 2 && !isConfirmed) continue;

    final maxPerMonth = byMonth.values
        .map((list) => list.length)
        .reduce(math.max);
    if (maxPerMonth > 1 && !isConfirmed) continue;

    final amounts = [for (final t in txs) t.amountCents.abs()];
    final sumCents = amounts.fold(0, (a, b) => a + b);
    final avgCents = sumCents ~/ amounts.length;
    if (avgCents <= 0) continue;

    final days = [for (final t in txs) t.date.day]..sort();
    final daySpread = days.last - days.first;
    final maxDiffCents = amounts
        .map((a) => (a - avgCents).abs())
        .reduce(math.max);
    // Allow up to 60% variance so silent price hikes (e.g. +25%..+50%) are caught!
    if (!isConfirmed && (daySpread > 8 || maxDiffCents * 100 > avgCents * 60)) {
      continue;
    }

    final latest = txs.last;
    final currentCents = latest.amountCents.abs();
    final previousTx = txs.length >= 2 ? txs[txs.length - 2] : null;
    final prevCents = previousTx?.amountCents.abs();

    var changeCents = 0;
    var changePct = 0.0;
    var hasIncrease = false;
    if (prevCents != null && prevCents > 0) {
      changeCents = currentCents - prevCents;
      changePct = ((changeCents * 10000) ~/ prevCents) / 100.0;
      // Silent price increase rule: >= 100 cents AND >= 3%
      if (changeCents >= 100 && changeCents * 100 >= prevCents * 3) {
        hasIncrease = true;
      }
    }

    final typicalDay = pref?.expectedDay ?? days[days.length ~/ 2];
    var nextExpected = _clampDay(
      latest.date.year,
      latest.date.month + 1,
      typicalDay,
    );
    if (nextExpected.isBefore(today)) {
      final thisMonthCandidate = _clampDay(today.year, today.month, typicalDay);
      nextExpected = thisMonthCandidate.isBefore(today)
          ? _clampDay(today.year, today.month + 1, typicalDay)
          : thisMonthCandidate;
    }
    final daysUntil = math.max(0, nextExpected.difference(today).inDays);

    final isStreamingOrDigital =
        latest.category == SpendingCategory.services ||
        RegExp(
          r'streaming|cine|netflix|spotify|prime|disney|clube|assinatura|academia',
        ).hasMatch(entry.key);

    final item = SubscriptionRadarItem(
      merchantNormalized: entry.key,
      displayName: latest.description,
      category: latest.category,
      categoryLabel: spendingCategoryLabel(latest.category),
      estimatedMonthlyCents: currentCents,
      estimatedAnnualCents: currentCents * 12,
      occurrences: txs.length,
      monthsDetected: byMonth.length,
      lastChargedOn: _isoDay(latest.date),
      averageDayOfMonth: typicalDay,
      possiblyUnused: isStreamingOrDigital && pref?.status != 'confirmed',
      unusedReason: isStreamingOrDigital && pref?.status != 'confirmed'
          ? 'Cobrança recorrente automática; confirme se segue em uso na rotina.'
          : null,
      previousAmountCents: prevCents,
      currentAmountCents: currentCents,
      priceChangeCents: changeCents,
      priceChangePercent: changePct,
      hasPriceIncrease: hasIncrease,
      nextExpectedOn: _isoDay(nextExpected),
      daysUntilNextCharge: daysUntil,
      preferenceStatus: pref?.status,
    );
    activeItems.add(item);

    if (hasIncrease && prevCents != null) {
      increases.add(
        SubscriptionPriceIncrease(
          merchantNormalized: entry.key,
          displayName: latest.description,
          previousAmountCents: prevCents,
          currentAmountCents: currentCents,
          increaseCents: changeCents,
          increasePercent: changePct,
          annualImpactCents: changeCents * 12,
          detectedOn: _isoDay(latest.date),
        ),
      );
    }

    calendar.add(
      SubscriptionDueCalendarItem(
        merchantNormalized: entry.key,
        displayName: latest.description,
        expectedOn: _isoDay(nextExpected),
        daysUntilDue: daysUntil,
        expectedAmountCents: currentCents,
        status: daysUntil <= 5 ? 'due_soon' : 'upcoming',
      ),
    );
  }

  activeItems.sort((a, b) {
    if (a.hasPriceIncrease != b.hasPriceIncrease) {
      return a.hasPriceIncrease ? -1 : 1;
    }
    final aServ = a.category == SpendingCategory.services ? 0 : 1;
    final bServ = b.category == SpendingCategory.services ? 0 : 1;
    if (aServ != bServ) return aServ.compareTo(bServ);
    return b.estimatedMonthlyCents.compareTo(a.estimatedMonthlyCents);
  });

  increases.sort((a, b) => b.increaseCents.compareTo(a.increaseCents));
  calendar.sort((a, b) => a.daysUntilDue.compareTo(b.daysUntilDue));
  ignoredMerchants.sort();

  final monthlyTotal = activeItems.fold(
    0,
    (acc, s) => acc + s.estimatedMonthlyCents,
  );
  final annualIncreaseImpact = increases.fold(
    0,
    (acc, s) => acc + s.annualImpactCents,
  );

  return SubscriptionsRadarReport(
    month: _ym(targetMonth),
    monthlyTotalCents: monthlyTotal,
    annualTotalCents: monthlyTotal * 12,
    activeCount: activeItems.length,
    priceIncreaseCount: increases.length,
    annualizedIncreaseImpactCents: annualIncreaseImpact,
    subscriptions: List.unmodifiable(activeItems),
    priceIncreases: List.unmodifiable(increases),
    dueCalendar: List.unmodifiable(calendar),
    ignoredMerchants: List.unmodifiable(ignoredMerchants),
  );
}

/// Computes the Guided Emergency Reserve (3 / 6 / 12 months) strictly from
/// `Essentiality.essential` monthly expenses (`GET /api/v1/planning/emergency-reserve`).
EmergencyReserveReport buildEmergencyReserveReport({
  required Dataset dataset,
  required List<EffectiveTransaction> effectiveTransactions,
  required List<Goal> goals,
  int selectedTargetMonths = 6,
  String? linkedGoalId,
  bool? includeSavingsAccounts,
  int? monthlyContributionCents,
}) {
  final targetMonths = const {3, 6, 12}.contains(selectedTargetMonths)
      ? selectedTargetMonths
      : 6;
  final plainTxs = [for (final t in effectiveTransactions) t.toTransaction()];

  // Group strictly Essential spending across up to 6 recent months
  final essentialByMonth = <(int, int), int>{};
  final incomeByMonth = <(int, int), int>{};
  final spentByMonth = <(int, int), int>{};

  for (final t in plainTxs) {
    final mk = (t.date.year, t.date.month);
    if (isIncome(t)) {
      incomeByMonth[mk] = (incomeByMonth[mk] ?? 0) + t.amountCents;
      continue;
    }
    if (!isSpending(t)) continue;
    spentByMonth[mk] = (spentByMonth[mk] ?? 0) - t.amountCents;

    if (t.splits.isNotEmpty) {
      final sign = t.amountCents < 0 ? 1 : -1;
      for (final sp in t.splits) {
        final ess = sp.essentiality ?? t.essentiality;
        if (ess == Essentiality.essential) {
          essentialByMonth[mk] =
              (essentialByMonth[mk] ?? 0) + sign * sp.amountCents.abs();
        }
      }
    } else if (t.essentiality == Essentiality.essential) {
      essentialByMonth[mk] = (essentialByMonth[mk] ?? 0) - t.amountCents;
    }
  }

  final recentEssentialMonths =
      essentialByMonth.entries
          .where((e) => e.value > 0)
          .toList(growable: false)
        ..sort(
          (a, b) => a.key.$1 != b.key.$1
              ? b.key.$1.compareTo(a.key.$1)
              : b.key.$2.compareTo(a.key.$2),
        );
  final analyzedSlice = recentEssentialMonths.take(6).toList(growable: false);
  final monthsAnalyzed = analyzedSlice.length;
  final baselineEssentialCents = monthsAnalyzed > 0
      ? (analyzedSlice.fold(0, (acc, e) => acc + e.value) ~/ monthsAnalyzed)
      : 0;

  // Savings accounts positive balance
  var savingsBalanceCents = 0;
  for (final acct in dataset.accounts) {
    if (acct.kind == AccountKind.savings) {
      final bal = accountBalanceCents(dataset, acct);
      if (bal > 0) savingsBalanceCents += bal;
    }
  }

  Goal? linkedGoal;
  if (linkedGoalId != null && linkedGoalId.isNotEmpty) {
    linkedGoal = goals.where((g) => g.id == linkedGoalId).firstOrNull;
  } else {
    linkedGoal = goals.where((g) {
      final norm = normalizeText(g.name);
      return norm.contains('emergencia') || norm.contains('reserva');
    }).firstOrNull;
  }

  // Avoid double-counting when a linked goal already mirrors the savings reserve unless explicitly enabled
  final effectiveIncludeSavings =
      includeSavingsAccounts ?? (linkedGoal == null);
  final currentReserveCents =
      (linkedGoal?.currentCents ?? 0) +
      (effectiveIncludeSavings ? savingsBalanceCents : 0);

  final targetCents = baselineEssentialCents * targetMonths;
  final missingCents = math.max(0, targetCents - currentReserveCents);

  // Suggested monthly contribution from recent leftover (20% of positive leftover, min R$ 50)
  var avgLeftoverCents = 0;
  if (incomeByMonth.isNotEmpty) {
    final keys = incomeByMonth.keys.take(3).toList(growable: false);
    var leftoverSum = 0;
    for (final k in keys) {
      leftoverSum += (incomeByMonth[k] ?? 0) - (spentByMonth[k] ?? 0);
    }
    avgLeftoverCents = leftoverSum ~/ keys.length;
  }
  final defaultSuggested = missingCents <= 0
      ? 0
      : math.max(5000, avgLeftoverCents > 0 ? (avgLeftoverCents ~/ 5) : 20000);
  final paceCents = (monthlyContributionCents != null &&
          monthlyContributionCents > 0)
      ? monthlyContributionCents
      : defaultSuggested;

  int monthsToReach(int missing) {
    if (missing <= 0) return 0;
    if (paceCents <= 0) return 0;
    return (missing + paceCents - 1) ~/ paceCents;
  }

  double pctOf(int cur, int tgt) {
    if (tgt <= 0) return cur > 0 ? 100.0 : 0.0;
    return ((cur * 10000) ~/ tgt) / 100.0;
  }

  final coveredMonths = baselineEssentialCents > 0
      ? ((currentReserveCents * 100) ~/ baselineEssentialCents) / 100.0
      : 0.0;

  const tierSpecs = [
    (
      3,
      '3 meses (colchão inicial)',
      'Renda muito estável ou primeira etapa da reserva',
    ),
    (
      6,
      '6 meses (recomendado)',
      'CLT e famílias com custos fixos moderados',
    ),
    (
      12,
      '12 meses (proteção ampliada)',
      'Autônomos, PJ ou renda variável',
    ),
  ];

  final tiers = [
    for (final (m, label, profile) in tierSpecs)
      () {
        final tTarget = baselineEssentialCents * m;
        final tMissing = math.max(0, tTarget - currentReserveCents);
        return EmergencyReserveTier(
          months: m,
          label: label,
          recommendedProfile: profile,
          targetCents: tTarget,
          missingCents: tMissing,
          progressPercent: math.min(100.0, pctOf(currentReserveCents, tTarget)),
          isReached: tTarget > 0 && currentReserveCents >= tTarget,
          estimatedMonthsToReach: monthsToReach(tMissing),
        );
      }(),
  ];

  return EmergencyReserveReport(
    monthlyEssentialBaselineCents: baselineEssentialCents,
    monthsAnalyzed: monthsAnalyzed,
    selectedTargetMonths: targetMonths,
    targetCents: targetCents,
    currentReserveCents: currentReserveCents,
    missingCents: missingCents,
    progressPercent: pctOf(currentReserveCents, targetCents),
    coveredMonths: coveredMonths,
    savingsAccountsBalanceCents: savingsBalanceCents,
    linkedGoalId: linkedGoal?.id,
    linkedGoalName: linkedGoal?.name,
    includeSavingsAccounts: effectiveIncludeSavings,
    monthlyContributionCents: monthlyContributionCents,
    suggestedMonthlyCents: paceCents,
    estimatedMonthsToTarget: monthsToReach(missingCents),
    tiers: List.unmodifiable(tiers),
  );
}

/// Classifies savings goals ("caixinhas") by time horizon (`shortTerm` <= 12m,
/// `mediumTerm` 13..36m, `longTerm` > 36m or open-ended) with suggested monthly pace.
List<GoalHorizonPlan> classifyGoalsByHorizon(
  Iterable<Goal> goals,
  DateTime today,
) {
  final out = <GoalHorizonPlan>[];
  for (final g in goals) {
    int? monthsRem;
    GoalHorizonKind horizon;
    if (g.targetDate == null) {
      horizon = GoalHorizonKind.mediumTerm;
    } else {
      final rawMonths =
          (g.targetDate!.year - today.year) * 12 +
          (g.targetDate!.month - today.month);
      monthsRem = math.max(1, rawMonths);
      if (monthsRem <= 12) {
        horizon = GoalHorizonKind.shortTerm;
      } else if (monthsRem <= 36) {
        horizon = GoalHorizonKind.mediumTerm;
      } else {
        horizon = GoalHorizonKind.longTerm;
      }
    }
    final remCents = g.remainingCents;
    final divisor = monthsRem ?? 18;
    final suggestedMonthly = remCents <= 0
        ? 0
        : (remCents + divisor - 1) ~/ divisor;
    out.add(
      GoalHorizonPlan(
        goal: g,
        horizon: horizon,
        monthsRemaining: monthsRem,
        suggestedMonthlyCents: suggestedMonthly,
      ),
    );
  }
  out.sort((a, b) => a.horizon.index.compareTo(b.horizon.index));
  return List.unmodifiable(out);
}

/// Deterministic monthly closing ("Resumo da Toca") comparing [month] against
/// the 3 preceding months and the 50/30/20 rule (`GET /api/v1/assistant/monthly-closing`).
MonthlyClosingReport buildMonthlyClosingReport({
  required Dataset dataset,
  required List<EffectiveTransaction> effectiveTransactions,
  required DateTime month,
  List<CardBill> syncedCardBills = const [],
}) {
  final targetMonth = DateTime(month.year, month.month, 1);
  final plainTxs = [for (final t in effectiveTransactions) t.toTransaction()];
  final effData = Dataset(
    banks: dataset.banks,
    accounts: dataset.accounts,
    transactions: plainTxs,
    today: dataset.today,
  );

  final curSummary = summary(
    effData,
    targetMonth,
    syncedCardBills: syncedCardBills,
  );
  final (curFrom, curTo) = monthRange(targetMonth);
  final curMonthTxs = plainTxs
      .where((t) => !t.date.isBefore(curFrom) && t.date.isBefore(curTo))
      .toList(growable: false);
  final curRanking = categoryRanking(curMonthTxs);

  var prevSpentSum = 0;
  var prevRecSum = 0;
  var prevLeftSum = 0;
  var baselineCount = 0;
  final prevCatSums = <SpendingCategory?, int>{};

  for (var offset = 1; offset <= 3; offset++) {
    final pm = DateTime(targetMonth.year, targetMonth.month - offset, 1);
    final (pFrom, pTo) = monthRange(pm);
    final pmTxs = plainTxs
        .where((t) => !t.date.isBefore(pFrom) && t.date.isBefore(pTo))
        .toList(growable: false);
    if (pmTxs.isEmpty) continue;
    baselineCount += 1;
    final ps = summary(effData, pm, syncedCardBills: syncedCardBills);
    prevSpentSum += ps.spentCents;
    prevRecSum += ps.receivedCents;
    prevLeftSum += ps.leftoverCents;
    for (final c in categoryRanking(pmTxs)) {
      prevCatSums[c.category] = (prevCatSums[c.category] ?? 0) + c.cents;
    }
  }

  final avgSpent = baselineCount > 0
      ? (prevSpentSum ~/ baselineCount)
      : curSummary.spentCents;
  final avgRec = baselineCount > 0
      ? (prevRecSum ~/ baselineCount)
      : curSummary.receivedCents;
  final avgLeft = baselineCount > 0
      ? (prevLeftSum ~/ baselineCount)
      : curSummary.leftoverCents;

  final spentDelta = curSummary.spentCents - avgSpent;
  final spentDeltaPct = avgSpent > 0
      ? ((spentDelta * 10000) ~/ avgSpent) / 100.0
      : 0.0;

  final split503020 = fiftyThirtyTwenty(plainTxs, targetMonth);
  final needsPct = (split503020.needsShare * 10000).round() / 100.0;
  final wantsPct = (split503020.wantsShare * 10000).round() / 100.0;
  final savingsPct = (split503020.savingsShare * 10000).round() / 100.0;
  final ruleSnap = Rule503020Snapshot(
    needsCents: split503020.needsCents,
    wantsCents: split503020.wantsCents,
    savingsCents: split503020.savingsCents,
    needsPercent: needsPct,
    wantsPercent: wantsPct,
    savingsPercent: savingsPct,
    needsDeviationPoints: ((needsPct - 50.0) * 100).round() / 100.0,
    wantsDeviationPoints: ((wantsPct - 30.0) * 100).round() / 100.0,
    savingsDeviationPoints: ((savingsPct - 20.0) * 100).round() / 100.0,
  );

  final curByCat = {for (final c in curRanking) c.category: c.cents};
  final allCats = <SpendingCategory?>{...curByCat.keys, ...prevCatSums.keys};
  final variances = <CategoryVarianceItem>[];
  for (final cat in allCats) {
    final curVal = curByCat[cat] ?? 0;
    final avgVal = baselineCount > 0
        ? ((prevCatSums[cat] ?? 0) ~/ baselineCount)
        : curVal;
    final delta = curVal - avgVal;
    final dPct = avgVal > 0 ? ((delta * 10000) ~/ avgVal) / 100.0 : 0.0;
    variances.add(
      CategoryVarianceItem(
        categoryKey: cat?.name ?? 'uncategorized',
        categoryLabel: spendingCategoryLabel(cat),
        monthSpentCents: curVal,
        threeMonthAverageCents: avgVal,
        deltaCents: delta,
        deltaPercent: dPct,
      ),
    );
  }
  variances.sort((a, b) => b.deltaCents.abs().compareTo(a.deltaCents.abs()));

  final ymLabel = _ym(targetMonth);
  final monthHuman = formatMonthYear(targetMonth);
  final highlights = <String>[
    if (baselineCount > 0)
      spentDelta >= 0
          ? 'Gastos ficaram ${formatBrl(spentDelta)} (${spentDeltaPct.abs().toStringAsFixed(1).replaceAll('.', ',')}%) acima da média recente de ${formatBrl(avgSpent)}.'
          : 'Gastos ficaram ${formatBrl(spentDelta.abs())} (${spentDeltaPct.abs().toStringAsFixed(1).replaceAll('.', ',')}%) abaixo da média recente de ${formatBrl(avgSpent)}.',
    curSummary.leftoverCents >= 0
        ? 'Poupança/sobra atingiu ${savingsPct.toStringAsFixed(1).replaceAll('.', ',')}% da renda (${formatBrl(curSummary.leftoverCents)}).'
        : 'As saídas superaram as entradas em ${formatBrl(curSummary.leftoverCents.abs())} neste mês.',
    if (variances.isNotEmpty)
      'Maior variação: ${variances.first.categoryLabel} (${formatBrl(variances.first.monthSpentCents)} vs média ${formatBrl(variances.first.threeMonthAverageCents)}).',
  ];

  final summaryText =
      'Resumo da Toca ($monthHuman): você recebeu ${formatBrl(curSummary.receivedCents)} '
      'e gastou ${formatBrl(curSummary.spentCents)}, fechando com '
      '${curSummary.leftoverCents >= 0 ? 'sobra de ${formatBrl(curSummary.leftoverCents)}' : 'saldo negativo de ${formatBrl(curSummary.leftoverCents.abs())}'}. '
      'Na divisão 50/30/20: ${needsPct.toStringAsFixed(1).replaceAll('.', ',')}% Essenciais, '
      '${wantsPct.toStringAsFixed(1).replaceAll('.', ',')}% Desejos e '
      '${savingsPct.toStringAsFixed(1).replaceAll('.', ',')}% Poupança.';

  final cited = [
    CitedNumberItem(
      label: 'Receitas ($ymLabel)',
      amountCents: curSummary.receivedCents,
      formatted: formatBrl(curSummary.receivedCents),
    ),
    CitedNumberItem(
      label: 'Gastos ($ymLabel)',
      amountCents: curSummary.spentCents,
      formatted: formatBrl(curSummary.spentCents),
    ),
    CitedNumberItem(
      label: 'Sobra ($ymLabel)',
      amountCents: curSummary.leftoverCents,
      formatted: formatBrl(curSummary.leftoverCents),
    ),
    if (baselineCount > 0)
      CitedNumberItem(
        label: 'Média recente ($baselineCount meses)',
        amountCents: avgSpent,
        formatted: formatBrl(avgSpent),
      ),
  ];

  return MonthlyClosingReport(
    month: ymLabel,
    spentCents: curSummary.spentCents,
    receivedCents: curSummary.receivedCents,
    leftoverCents: curSummary.leftoverCents,
    threeMonthAverageSpentCents: avgSpent,
    threeMonthAverageReceivedCents: avgRec,
    threeMonthAverageLeftoverCents: avgLeft,
    baselineMonthsCount: baselineCount,
    spentVsAverageDeltaCents: spentDelta,
    spentVsAverageDeltaPercent: spentDeltaPct,
    rule503020: ruleSnap,
    categoryVariances: List.unmodifiable(variances),
    summaryText: summaryText,
    highlights: List.unmodifiable(highlights),
    numbersCited: List.unmodifiable(cited),
  );
}

/// Deterministic "Cabe no bolso?" purchase simulator (`1..48` installments,
/// exact cent sum, card timeline & active goal pace integration).
PurchaseSimulationReport simulateInstallmentPurchase({
  required String description,
  required int totalAmountCents,
  required int installments,
  required Dataset dataset,
  required List<EffectiveTransaction> effectiveTransactions,
  List<Goal> goals = const [],
  List<Budget> budgets = const [],
  List<CardBill> syncedCardBills = const [],
  DateTime? firstChargeMonth,
  SpendingCategory? category,
}) {
  final cleanDesc = description.trim().isEmpty
      ? 'Compra simulada'
      : description.trim();
  final total = math.max(1, totalAmountCents.abs());
  final count = installments.clamp(1, 48);
  final standardPart = total ~/ count;
  final remainder = total % count;
  final firstPart = standardPart + remainder;
  final exactSum = firstPart + standardPart * (count - 1);

  final startMonth = DateTime(
    firstChargeMonth?.year ?? dataset.today.year,
    firstChargeMonth?.month ?? (dataset.today.month + 1),
    1,
  );

  // Project cards up to min(12, count) months for existing card commitments
  final cardProj = projectCreditCards(
    dataset: dataset,
    effectiveTransactions: effectiveTransactions,
    syncedCardBills: syncedCardBills,
    baseMonth: startMonth,
    months: math.min(12, count),
  );
  final estimatedIncome = cardProj.estimatedMonthlyIncomeCents;

  // Baseline regular non-card expenses averaged across up to 3 recent months
  final plainTxs = [for (final t in effectiveTransactions) t.toTransaction()];
  final cardIds = {
    for (final a in dataset.accounts)
      if (a.kind == AccountKind.creditCard) a.id,
  };
  var nonCardSpentSum = 0;
  var catSpentSum = 0;
  var sampleMonths = 0;
  for (var off = 1; off <= 3; off++) {
    final m = DateTime(startMonth.year, startMonth.month - off, 1);
    final (from, to) = monthRange(m);
    final mTxs = plainTxs
        .where(
          (t) =>
              !t.date.isBefore(from) &&
              t.date.isBefore(to) &&
              isSpending(t) &&
              !t.isAtypical,
        )
        .toList(growable: false);
    if (mTxs.isEmpty) continue;
    sampleMonths += 1;
    for (final t in mTxs) {
      if (!cardIds.contains(t.accountId)) {
        nonCardSpentSum -= t.amountCents;
      }
      if (category != null && t.category == category) {
        catSpentSum -= t.amountCents;
      }
    }
  }
  final baselineNonCardExpenses = sampleMonths > 0
      ? (nonCardSpentSum ~/ sampleMonths)
      : 0;
  final avgCatSpent = sampleMonths > 0 ? (catSpentSum ~/ sampleMonths) : 0;

  // Monthly goal commitment across active uncompleted goals
  final goalPlans = classifyGoalsByHorizon(
    goals.where((g) => !g.isCompleted),
    dataset.today,
  );
  final goalsMonthlyCents = goalPlans.fold(
    0,
    (acc, p) => acc + p.suggestedMonthlyCents,
  );

  final matchedBudget = category == null
      ? null
      : budgets.where((b) => b.category == category).firstOrNull;

  final cardCommitByMonth = {
    for (final item in cardProj.timeline) item.month: item.projectedTotalCents,
  };

  List<PurchaseSimulationMonthItem> buildTimelineFor(int n) {
    final std = total ~/ n;
    final rem = total % n;
    final fst = std + rem;
    final items = <PurchaseSimulationMonthItem>[];
    for (var i = 0; i < n; i++) {
      final m = DateTime(startMonth.year, startMonth.month + i, 1);
      final ym = _ym(m);
      final part = i == 0 ? fst : std;
      final cardExisting = cardCommitByMonth[ym] ?? 0;
      final leftoverBefore =
          estimatedIncome - baselineNonCardExpenses - cardExisting;
      final leftoverAfter = leftoverBefore - part;
      final freeAfterGoals = leftoverAfter - goalsMonthlyCents;
      final exceedsCat =
          matchedBudget != null &&
          (avgCatSpent + part) > matchedBudget.limitCents;
      items.add(
        PurchaseSimulationMonthItem(
          month: ym,
          installmentNumber: i + 1,
          simulatedInstallmentCents: part,
          existingCardCommitmentsCents: cardExisting,
          projectedLeftoverBeforePurchaseCents: leftoverBefore,
          projectedLeftoverAfterPurchaseCents: leftoverAfter,
          projectedFreeAfterGoalsCents: freeAfterGoals,
          exceedsCategoryBudget: exceedsCat,
        ),
      );
    }
    return items;
  }

  String evaluateVerdict(List<PurchaseSimulationMonthItem> tl) {
    if (estimatedIncome <= 0) return 'tight';
    if (tl.any((m) => m.projectedLeftoverAfterPurchaseCents < 0)) {
      return 'does_not_fit';
    }
    if (tl.any(
      (m) => m.projectedFreeAfterGoalsCents < 0 || m.exceedsCategoryBudget,
    )) {
      return 'tight';
    }
    return 'fits';
  }

  final timeline = buildTimelineFor(count);
  final verdict = evaluateVerdict(timeline);
  final exceedsAnyCatBudget = timeline.any((m) => m.exceedsCategoryBudget);

  int? recommendedInstallments;
  if (verdict == 'fits') {
    recommendedInstallments = count;
  } else {
    for (var candidate = count + 1; candidate <= 24; candidate++) {
      final candVerdict = evaluateVerdict(buildTimelineFor(candidate));
      if (candVerdict == 'fits') {
        recommendedInstallments = candidate;
        break;
      }
      recommendedInstallments ??= candVerdict == 'tight' ? candidate : null;
    }
  }

  final firstBefore = timeline.isNotEmpty
      ? math.max(
          0,
          timeline.first.projectedLeftoverBeforePurchaseCents -
              goalsMonthlyCents,
        )
      : 0;
  final monthsToSave = firstBefore > 0
      ? ((total + firstBefore - 1) ~/ firstBefore)
      : 0;

  final verdictLabel = switch (verdict) {
    'fits' => 'Cabe no bolso com folga',
    'tight' => 'Cabe, mas aperta metas ou orçamento',
    _ => 'Não cabe no fluxo projetado',
  };

  final minAfter = timeline.isEmpty
      ? 0
      : timeline
            .map((m) => m.projectedLeftoverAfterPurchaseCents)
            .reduce(math.min);
  final summaryText =
      'Simulação "$cleanDesc" (${count}x de ${formatBrl(standardPart)}, '
      'total ${formatBrl(total)}): $verdictLabel. '
      'Menor sobra mensal projetada: ${formatBrl(minAfter)}'
      '${recommendedInstallments != null && recommendedInstallments != count ? ' · sugestão: ${recommendedInstallments}x.' : '.'}';

  return PurchaseSimulationReport(
    description: cleanDesc,
    totalAmountCents: total,
    installments: count,
    firstInstallmentCents: firstPart,
    standardInstallmentCents: standardPart,
    exactInstallmentsSumCents: exactSum,
    firstChargeMonth: _ym(startMonth),
    verdict: verdict,
    verdictLabel: verdictLabel,
    summaryText: summaryText,
    estimatedMonthlyIncomeCents: estimatedIncome,
    baselineMonthlyExpensesCents: baselineNonCardExpenses,
    activeGoalsMonthlyCommitmentCents: goalsMonthlyCents,
    categoryBudgetLimitCents: matchedBudget?.limitCents,
    exceedsCategoryBudget: exceedsAnyCatBudget,
    recommendedInstallments: recommendedInstallments,
    monthsToSaveInCash: monthsToSave,
    monthlyTimeline: List.unmodifiable(timeline),
    numbersCited: List.unmodifiable([
      CitedNumberItem(
        label: 'Valor total simulado',
        amountCents: total,
        formatted: formatBrl(total),
      ),
      CitedNumberItem(
        label: count == 1 ? 'À vista' : 'Parcela (${count}x)',
        amountCents: standardPart,
        formatted: formatBrl(standardPart),
      ),
      CitedNumberItem(
        label: 'Menor sobra projetada',
        amountCents: minAfter,
        formatted: formatBrl(minAfter),
      ),
    ]),
  );
}

/// Detects permanent user-rule suggestions whenever the user has manually
/// adjusted `>= minOccurrences` (default `2`) distinct transactions of the
/// same merchant to the same classification without an active user rule.
List<RuleSuggestionItem> detectRepeatedCorrectionRuleSuggestions({
  required List<EffectiveTransaction> effectiveTransactions,
  required List<UserRule> existingRules,
  Map<int, String>? cnpjByTxId,
  Set<String> dismissedSuggestionKeys = const {},
  int minOccurrences = 2,
}) {
  final effectiveMin = minOccurrences.clamp(2, 20);
  final activeUserRuleKeys = existingRules
      .where((r) => r.isActive && r.layer == RuleLayer.user)
      .map((r) => merchantKeyFor(r.merchantKey))
      .where((k) => k.isNotEmpty)
      .toList(growable: false);
  final activeUserRuleCnpjs = existingRules
      .where((r) => r.isActive && r.layer == RuleLayer.user)
      .map((r) => normalizeCnpj(r.matchCnpj))
      .whereType<String>()
      .toSet();

  bool isCoveredByUserRule(String merchantNorm, String? txCnpj) {
    if (txCnpj != null && activeUserRuleCnpjs.contains(txCnpj)) return true;
    for (final rk in activeUserRuleKeys) {
      if (rk == merchantNorm || merchantNorm.contains(rk)) return true;
    }
    return false;
  }

  final totalByMerchant = <String, int>{};
  for (final tx in effectiveTransactions) {
    final mk = merchantKeyFor(tx.original.description);
    if (mk.isNotEmpty) {
      totalByMerchant[mk] = (totalByMerchant[mk] ?? 0) + 1;
    }
  }

  final groups =
      <
        (String, SpendingCategory?, Essentiality?),
        List<EffectiveTransaction>
      >{};
  for (final tx in effectiveTransactions) {
    final hasClassAdjustment =
        tx.adjustedFields.contains(AdjustmentField.category) ||
        tx.adjustedFields.contains(AdjustmentField.essentiality);
    if (!hasClassAdjustment) continue;
    if (tx.category == null && tx.essentiality == null) continue;
    final mk = merchantKeyFor(tx.original.description);
    final txCnpj =
        normalizeCnpj(cnpjByTxId?[tx.id]) ??
        extractCnpjFromText(tx.original.description);
    if (mk.isEmpty || isCoveredByUserRule(mk, txCnpj)) continue;
    final gKey = (mk, tx.category, tx.essentiality);
    groups.putIfAbsent(gKey, () => []).add(tx);
  }

  final suggestions = <RuleSuggestionItem>[];
  final seenKeys = <String>{};

  for (final entry in groups.entries) {
    final distinctTxs = <int, EffectiveTransaction>{
      for (final tx in entry.value) tx.id: tx,
    }.values.toList(growable: false);
    if (distinctTxs.length < effectiveMin) continue;

    final (merchantNorm, cat, ess) = entry.key;
    final suggestionKey = 'merchant:$merchantNorm';
    if (dismissedSuggestionKeys.contains(suggestionKey)) continue;
    if (!seenKeys.add(suggestionKey)) continue;

    final sampleDisplay = distinctTxs.first.original.description.trim();
    final totalMatches = math.max(
      distinctTxs.length,
      totalByMerchant[merchantNorm] ?? distinctTxs.length,
    );
    final classLabel = cat != null && ess != null
        ? '${cat.label} · ${ess.label}'
        : (cat?.label ?? ess?.label ?? 'personalizada');

    suggestions.add(
      RuleSuggestionItem(
        suggestionKey: suggestionKey,
        suggestedName: 'Regra para $sampleDisplay',
        merchantNormalized: merchantNorm,
        category: cat,
        categoryLabel: cat?.label,
        essentiality: ess,
        manualCorrectionsCount: distinctTxs.length,
        matchingTransactionsCount: totalMatches,
        sampleTransactionIds: [
          for (final t in distinctTxs.take(5)) '${t.id}',
        ],
        explanation:
            'Você ajustou manualmente ${distinctTxs.length} transações de '
            '"$sampleDisplay" para $classLabel. Criar uma regra permanente '
            'automatiza os próximos lançamentos ($totalMatches no histórico).',
      ),
    );
  }

  suggestions.sort((a, b) {
    final byManual = b.manualCorrectionsCount.compareTo(
      a.manualCorrectionsCount,
    );
    if (byManual != 0) return byManual;
    return b.matchingTransactionsCount.compareTo(a.matchingTransactionsCount);
  });

  return List.unmodifiable(suggestions);
}
