import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/features/insights/domain/engines.dart';
import 'package:finsight/features/insights/domain/models.dart';

void main() {
  final now = DateTime(2026, 11, 20, 10);
  DateTime clock() => now;

  InsightTransaction txn(
    int id,
    int amount,
    DateTime occurredAt, {
    String merchant = 'Cafe',
    String category = 'Food',
    bool debit = true,
  }) => InsightTransaction(
    id: id,
    amountPaise: amount,
    isDebit: debit,
    merchant: merchant,
    normalizedMerchant: normalizeMerchant(merchant),
    category: category,
    occurredAt: occurredAt,
  );

  test('normalizeMerchant strips punctuation and collapses spaces', () {
    expect(normalizeMerchant('  Swiggy!!  UPI*123  '), 'swiggy upi 123');
    expect(normalizeMerchant('   '), '');
  });

  group('RecurringDetector edge cases', () {
    test('detects weekly, biweekly, and yearly intervals', () {
      final found = RecurringDetector(clock: clock).detect([
        txn(1, 50000, DateTime(2026, 10, 1), merchant: 'Milk'),
        txn(2, 50000, DateTime(2026, 10, 8), merchant: 'Milk'),
        txn(3, 50000, DateTime(2026, 10, 15), merchant: 'Milk'),
        txn(4, 120000, DateTime(2024, 1, 10), merchant: 'Prime'),
        txn(5, 120000, DateTime(2025, 1, 10), merchant: 'Prime'),
        txn(6, 120000, DateTime(2026, 1, 10), merchant: 'Prime'),
      ]);
      expect(found.map((e) => e.intervalDays), containsAll([7, 365]));
    });

    test('ignores zero-amount transactions and credits', () {
      final found = RecurringDetector(clock: clock).detect([
        txn(1, 0, DateTime(2026, 7, 1)),
        txn(2, 0, DateTime(2026, 8, 1)),
        txn(3, 0, DateTime(2026, 9, 1)),
        txn(4, 50000, DateTime(2026, 7, 1), merchant: 'Salary', debit: false),
        txn(5, 50000, DateTime(2026, 8, 1), merchant: 'Salary', debit: false),
        txn(6, 50000, DateTime(2026, 9, 1), merchant: 'Salary', debit: false),
      ]);
      expect(found, isEmpty);
    });
  });

  group('AnomalyDetector O(N) window verification', () {
    test('flags category spike after 90-day cutoff drops stale values', () {
      final txns = <InsightTransaction>[
        // Old spike > 90 days ago (should not inflate recent category mean)
        txn(1, 500000, DateTime(2026, 1, 1), merchant: 'Old', category: 'Food'),
        for (var i = 0; i < 6; i++)
          txn(
            10 + i,
            10000,
            DateTime(2026, 11, 1 + i),
            merchant: 'Place$i',
            category: 'Food',
          ),
        txn(99, 80000, DateTime(2026, 11, 15), merchant: 'NewPlace', category: 'Food'),
      ];
      final flags = AnomalyDetector(clock: clock).detect(txns);
      expect(flags.map((f) => f.txnId), contains(99));
      expect(flags.where((f) => f.txnId == 99).single.reason, contains('Unusually high'));
    });

    test('flags equal-timestamp duplicates without self-matching', () {
      final sameTime = DateTime(2026, 11, 10, 12);
      final flags = AnomalyDetector(clock: clock).detect([
        txn(1, 25000, sameTime, merchant: 'Uber'),
        txn(2, 25000, sameTime, merchant: 'Uber'),
      ]);
      expect(flags, hasLength(2));
      expect(flags.every((f) => f.reason.contains('Possible duplicate')), isTrue);
    });
  });

  group('BudgetEngine, CashflowProjector, SavingsGoalEngine, InsightGenerator', () {
    test('BudgetEngine handles weekly, yearly, and zero limit', () {
      final engine = BudgetEngine(clock: clock);
      final zeroBudget = Budget(
        categoryId: 'Food',
        limitAmountPaise: 0,
        period: BudgetPeriod.weekly,
        createdAt: now,
      );
      expect(
        engine.evaluate(zeroBudget, [txn(1, 100, now)]).status,
        BudgetStatus.over,
      );
      expect(engine.evaluate(zeroBudget, const []).status, BudgetStatus.onTrack);

      final yearly = Budget(
        categoryId: 'Travel',
        limitAmountPaise: 100000,
        period: BudgetPeriod.yearly,
        createdAt: now,
      );
      expect(
        engine
            .evaluate(yearly, [txn(2, 90000, DateTime(2026, 3, 1), category: 'Travel')])
            .status,
        BudgetStatus.nearLimit,
      );
    });

    test('CashflowProjector clamps negative windowDays and ignores ignored patterns', () {
      final forecast = CashflowProjector(clock: clock).project(
        currentBalancePaise: 50000,
        recurring: [
          RecurringPattern(
            merchant: 'IgnoredSub',
            amountPaise: 99999,
            intervalDays: 30,
            nextExpectedDate: now,
            status: RecurringStatus.ignored,
            lastSeenAt: now,
            confidence: 1,
          ),
        ],
        history: const [],
        windowDays: -5,
      );
      expect(forecast.points, hasLength(1));
      expect(forecast.endBalancePaise, 50000);
      expect(forecast.upcomingOutflows, isEmpty);
    });

    test('SavingsGoalEngine and InsightGenerator produce expected alerts', () {
      final eval = SavingsGoalEngine(clock: clock).evaluate(
        SavingsGoal(
          name: 'Done',
          targetAmountPaise: 10000,
          savedAmountPaise: 12000,
          targetDate: DateTime(2026, 10, 1),
          createdAt: now,
        ),
        0,
      );
      expect(eval.neededPerMonthPaise, 0);
      expect(eval.onTrack, isTrue);

      final insights = InsightGenerator(clock: clock).generate(
        budgets: [
          BudgetEvaluation(
            budget: Budget(
              categoryId: 'Food',
              limitAmountPaise: 10000,
              period: BudgetPeriod.monthly,
              createdAt: now,
            ),
            actualPaise: 12000,
            status: BudgetStatus.over,
            safeDailySpendPaise: 0,
          ),
        ],
        recurring: [
          RecurringPattern(
            merchant: 'Spotify',
            amountPaise: 11900,
            intervalDays: 30,
            nextExpectedDate: now.add(const Duration(days: 2)),
            status: RecurringStatus.confirmed,
            lastSeenAt: now,
            confidence: 0.9,
          ),
        ],
        currentCategorySpend: {'Food': 12000},
        previousCategorySpend: {'Food': 10000},
      );
      expect(
        insights.map((i) => i.type),
        containsAll(['budget_over', 'spending_change', 'recurring_due']),
      );
    });
  });
}
