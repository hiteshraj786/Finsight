import 'dart:math' as math;

import 'currency_formatter.dart';
import 'models.dart';

typedef Clock = DateTime Function();

DateTime _day(DateTime value) => DateTime(value.year, value.month, value.day);

String normalizeMerchant(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

class RecurringDetector {
  const RecurringDetector({required this.clock});
  final Clock clock;

  List<RecurringPattern> detect(
    Iterable<InsightTransaction> transactions, {
    Iterable<RecurringPattern> existing = const [],
  }) {
    final protected = {
      for (final pattern in existing)
        if (pattern.status != RecurringStatus.detected)
          normalizeMerchant(pattern.merchant): pattern,
    };
    final groups = <String, List<InsightTransaction>>{};
    for (final transaction in transactions.where((t) => t.isDebit)) {
      final merchant = transaction.normalizedMerchant.isEmpty
          ? normalizeMerchant(transaction.merchant)
          : transaction.normalizedMerchant;
      if (merchant.isNotEmpty && !protected.containsKey(merchant)) {
        (groups[merchant] ??= []).add(transaction);
      }
    }

    final patterns = <RecurringPattern>[];
    for (final entry in groups.entries) {
      final values = entry.value
        ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
      if (values.length < 3) continue;
      final sortedAmounts = values.map((t) => t.amountPaise).toList()..sort();
      final median = sortedAmounts[sortedAmounts.length ~/ 2];
      if (median == 0 ||
          values.any((t) => (t.amountPaise - median).abs() / median > .05)) {
        continue;
      }
      final gaps = <int>[
        for (var i = 1; i < values.length; i++)
          _day(
            values[i].occurredAt,
          ).difference(_day(values[i - 1].occurredAt)).inDays,
      ];
      final interval = _bestInterval(gaps);
      if (interval == null) continue;
      final averageGap = gaps.reduce((a, b) => a + b) / gaps.length;
      final proximity =
          1 - ((averageGap - interval).abs() / interval).clamp(0, 1);
      final confidence =
          (.55 + math.min(.25, values.length * .05) + proximity * .2)
              .clamp(0.0, 1.0)
              .toDouble();
      final last = values.last;
      patterns.add(
        RecurringPattern(
          merchant: last.merchant,
          amountPaise: median,
          intervalDays: interval,
          nextExpectedDate: _day(last.occurredAt).add(Duration(days: interval)),
          status: RecurringStatus.detected,
          lastSeenAt: last.occurredAt,
          confidence: confidence,
        ),
      );
    }
    return patterns;
  }

  int? _bestInterval(List<int> gaps) {
    const candidates = [7, 14, 30, 365];
    int? winner;
    var best = -1;
    for (final candidate in candidates) {
      final matched = gaps
          .where(
            (gap) => switch (candidate) {
              7 => (gap - 7).abs() <= 2,
              14 => (gap - 14).abs() <= 3,
              30 => gap >= 28 && gap <= 31,
              _ => (gap - 365).abs() <= 14,
            },
          )
          .length;
      if (matched > best) {
        best = matched;
        winner = candidate;
      }
    }
    return best == gaps.length ? winner : null;
  }
}

class AnomalyDetector {
  const AnomalyDetector({required this.clock});
  final Clock clock;

  List<UnusualFlag> detect(Iterable<InsightTransaction> all) {
    final transactions = all.where((t) => t.isDebit).toList()
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    final flags = <UnusualFlag>[];
    final byCategory = <String, List<InsightTransaction>>{};
    final byMerchant = <String, List<InsightTransaction>>{};
    final catStart = <String, int>{};
    final merchStart = <String, int>{};
    const window = Duration(days: 90);

    for (var i = 0; i < transactions.length; i++) {
      final transaction = transactions[i];
      final cutoff = transaction.occurredAt.subtract(window);
      final merchKey = transaction.normalizedMerchant.isEmpty
          ? normalizeMerchant(transaction.merchant)
          : transaction.normalizedMerchant;

      final catList = byCategory.putIfAbsent(transaction.category, () => []);
      var cIdx = catStart[transaction.category] ?? 0;
      while (cIdx < catList.length && !catList[cIdx].occurredAt.isAfter(cutoff)) {
        cIdx++;
      }
      catStart[transaction.category] = cIdx;

      final merchList = byMerchant.putIfAbsent(merchKey, () => []);
      var mIdx = merchStart[merchKey] ?? 0;
      while (mIdx < merchList.length && !merchList[mIdx].occurredAt.isAfter(cutoff)) {
        mIdx++;
      }
      merchStart[merchKey] = mIdx;

      // Include equal-timestamp peers in same group while excluding self id.
      var j = i + 1;
      final sameTimeCats = <InsightTransaction>[];
      final sameTimeMerchs = <InsightTransaction>[];
      while (j < transactions.length &&
          transactions[j].occurredAt == transaction.occurredAt) {
        final peer = transactions[j];
        if (peer.id != transaction.id) {
          if (peer.category == transaction.category) sameTimeCats.add(peer);
          final peerMerch = peer.normalizedMerchant.isEmpty
              ? normalizeMerchant(peer.merchant)
              : peer.normalizedMerchant;
          if (peerMerch == merchKey) sameTimeMerchs.add(peer);
        }
        j++;
      }

      final categoryValues = <int>[
        for (var k = cIdx; k < catList.length; k++)
          if (catList[k].id != transaction.id) catList[k].amountPaise,
        for (final peer in sameTimeCats) peer.amountPaise,
      ];
      final merchantSlice = <InsightTransaction>[
        for (var k = mIdx; k < merchList.length; k++)
          if (merchList[k].id != transaction.id) merchList[k],
        ...sameTimeMerchs,
      ];

      final reasons = <String>[];
      if (categoryValues.length >= 5) {
        final mean = _mean(categoryValues);
        final deviation = _standardDeviation(categoryValues, mean);
        if (transaction.amountPaise > mean + 2 * deviation) {
          reasons.add('Unusually high for ${transaction.category}');
        }
      }
      if (merchantSlice.isNotEmpty) {
        final average = _mean(merchantSlice.map((t) => t.amountPaise));
        if (average > 0 && transaction.amountPaise > average * 3) {
          reasons.add(
            'More than 3x your usual ${transaction.merchant} payment',
          );
        }
      }
      final duplicate = merchantSlice.any(
        (t) =>
            t.amountPaise == transaction.amountPaise &&
            transaction.occurredAt.difference(t.occurredAt).inHours.abs() <= 48,
      );
      if (duplicate) reasons.add('Possible duplicate charge within 48 hours');
      if (reasons.isNotEmpty) {
        flags.add(
          UnusualFlag(
            txnId: transaction.id,
            reason: reasons.join(' · '),
            createdAt: clock(),
          ),
        );
      }
      catList.add(transaction);
      merchList.add(transaction);
    }
    return flags;
  }
}

class BudgetEngine {
  const BudgetEngine({required this.clock});
  final Clock clock;

  BudgetEvaluation evaluate(
    Budget budget,
    Iterable<InsightTransaction> transactions,
  ) {
    final now = clock();
    final range = _periodRange(now, budget.period);
    final actual = transactions
        .where(
          (t) =>
              t.isDebit &&
              t.category == budget.categoryId &&
              !t.occurredAt.isBefore(range.$1) &&
              t.occurredAt.isBefore(range.$2),
        )
        .fold(0, (sum, t) => sum + t.amountPaise);
    final status = budget.limitAmountPaise <= 0
        ? (actual > 0 ? BudgetStatus.over : BudgetStatus.onTrack)
        : (actual / budget.limitAmountPaise > 1
              ? BudgetStatus.over
              : actual / budget.limitAmountPaise >= budget.alertThreshold
              ? BudgetStatus.nearLimit
              : BudgetStatus.onTrack);
    final days = math.max(1, range.$2.difference(_day(now)).inDays);
    return BudgetEvaluation(
      budget: budget,
      actualPaise: actual,
      status: status,
      safeDailySpendPaise: math.max(
        0,
        ((budget.limitAmountPaise - actual) / days).floor(),
      ),
    );
  }

  (DateTime, DateTime) _periodRange(DateTime now, BudgetPeriod period) =>
      switch (period) {
        BudgetPeriod.weekly => (
          _day(now).subtract(Duration(days: now.weekday - 1)),
          _day(now)
              .subtract(Duration(days: now.weekday - 1))
              .add(const Duration(days: 7)),
        ),
        BudgetPeriod.monthly => (
          DateTime(now.year, now.month),
          DateTime(now.year, now.month + 1),
        ),
        BudgetPeriod.yearly => (DateTime(now.year), DateTime(now.year + 1)),
      };
}

class CashflowProjector {
  const CashflowProjector({required this.clock});
  final Clock clock;

  CashflowForecast project({
    required int currentBalancePaise,
    required Iterable<RecurringPattern> recurring,
    required Iterable<InsightTransaction> history,
    required int windowDays,
  }) {
    final safeWindowDays = math.max(0, windowDays);
    final now = _day(clock());
    final recurringMerchants = recurring
        .where((p) => p.status != RecurringStatus.ignored)
        .map((p) => normalizeMerchant(p.merchant))
        .toSet();
    final recent = history.where(
      (t) =>
          t.isDebit &&
          t.occurredAt.isAfter(now.subtract(const Duration(days: 60))) &&
          !recurringMerchants.contains(
            t.normalizedMerchant.isEmpty
                ? normalizeMerchant(t.merchant)
                : t.normalizedMerchant,
          ),
    );
    final sampleStart = now.subtract(const Duration(days: 60));
    final dailyDiscretionary =
        recent.fold(0, (sum, t) => sum + t.amountPaise) /
        math.max(1, now.difference(sampleStart).inDays);
    final points = <CashflowPoint>[];
    var balance = currentBalancePaise;
    for (var offset = 0; offset <= safeWindowDays; offset++) {
      final day = now.add(Duration(days: offset));
      if (offset > 0) {
        balance -= dailyDiscretionary.round();
        for (final item in recurring.where(
          (p) =>
              p.status != RecurringStatus.ignored &&
              _day(p.nextExpectedDate) == day,
        )) {
          balance -= item.amountPaise;
        }
      }
      points.add(CashflowPoint(day, balance));
    }
    final lowest = points.reduce(
      (a, b) => a.balancePaise <= b.balancePaise ? a : b,
    );
    final upcoming =
        recurring
            .where(
              (p) =>
                  p.status != RecurringStatus.ignored &&
                  !_day(p.nextExpectedDate).isBefore(now) &&
                  !_day(
                    p.nextExpectedDate,
                  ).isAfter(now.add(Duration(days: safeWindowDays))),
            )
            .toList()
          ..sort((a, b) => a.nextExpectedDate.compareTo(b.nextExpectedDate));
    return CashflowForecast(
      points: points,
      lowestPoint: lowest,
      endBalancePaise: points.last.balancePaise,
      todayBalancePaise: currentBalancePaise,
      upcomingOutflows: upcoming,
    );
  }
}

class SavingsGoalEngine {
  const SavingsGoalEngine({required this.clock});
  final Clock clock;

  SavingsGoalEvaluation evaluate(
    SavingsGoal goal,
    int recentMonthlyContributionPaise,
  ) {
    final now = _day(clock());
    final months = math.max(
      1,
      (goal.targetDate.year - now.year) * 12 +
          goal.targetDate.month -
          now.month,
    );
    final needed = math.max(
      0,
      ((goal.targetAmountPaise - goal.savedAmountPaise) / months).ceil(),
    );
    return SavingsGoalEvaluation(
      goal: goal,
      neededPerMonthPaise: needed,
      onTrack: recentMonthlyContributionPaise >= needed * .9,
    );
  }
}

class InsightGenerator {
  const InsightGenerator({required this.clock});
  final Clock clock;

  List<GeneratedInsight> generate({
    required Iterable<BudgetEvaluation> budgets,
    required Iterable<RecurringPattern> recurring,
    required Map<String, int> currentCategorySpend,
    required Map<String, int> previousCategorySpend,
  }) {
    final generated = <GeneratedInsight>[];
    for (final budget in budgets) {
      if (budget.status == BudgetStatus.over) {
        generated.add(
          GeneratedInsight(
            type: 'budget_over',
            message:
                '${budget.budget.categoryId} is ${CurrencyFormatter.formatPaise(budget.actualPaise - budget.budget.limitAmountPaise)} over budget',
            generatedAt: clock(),
          ),
        );
      } else if (budget.status == BudgetStatus.nearLimit) {
        generated.add(
          GeneratedInsight(
            type: 'budget_near',
            message:
                '${budget.budget.categoryId} reached its budget alert threshold',
            generatedAt: clock(),
          ),
        );
      }
    }
    currentCategorySpend.forEach((category, current) {
      final previous = previousCategorySpend[category] ?? 0;
      if (previous > 0 && current > previous) {
        final percent = ((current - previous) / previous * 100).round();
        if (percent >= 10) {
          generated.add(
            GeneratedInsight(
              type: 'spending_change',
              message: 'You spent $percent% more on $category this period',
              generatedAt: clock(),
            ),
          );
        }
      }
    });
    final due = recurring
        .where(
          (p) =>
              p.status != RecurringStatus.ignored &&
              _day(
                p.nextExpectedDate,
              ).difference(_day(clock())).inDays.between(0, 7),
        )
        .length;
    if (due > 0) {
      generated.add(
        GeneratedInsight(
          type: 'recurring_due',
          message: '$due subscriptions renew in the next 7 days',
          generatedAt: clock(),
        ),
      );
    }
    return generated;
  }
}

extension on int {
  bool between(int min, int max) => this >= min && this <= max;
}

double _mean(Iterable<int> values) {
  final list = values.toList();
  return list.isEmpty ? 0 : list.reduce((a, b) => a + b) / list.length;
}

double _standardDeviation(Iterable<int> values, double mean) {
  final list = values.toList();
  if (list.isEmpty) return 0;
  return math.sqrt(
    list.fold<double>(
          0,
          (sum, value) => sum + math.pow(value - mean, 2).toDouble(),
        ) /
        list.length,
  );
}
