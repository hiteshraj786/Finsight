import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/insights/domain/smart_alerts.dart';
import 'package:finsight/features/insights/domain/upcoming_payments.dart';
import 'package:finsight/features/phase3/data/balance_projection.dart';
import 'package:finsight/features/phase3/data/essential_spend.dart';
import 'package:finsight/features/phase3/data/phase3_cashflow_engine.dart';
import 'package:finsight/features/phase3/forecast/forecast_contracts.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final today = DateTime(2026, 12, 2, 10);

  Future<void> spend(
    AppDatabase db,
    String party,
    String category,
    int rupees,
    DateTime date, {
    String status = 'confirmed',
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          amountPaise: rupees * 100,
          type: 'debit',
          party: party,
          category: category,
          date: date.toUtc(),
          status: status,
          senderId: 'AD-HDFCBK',
          dedupeKey: '$party-$date-$rupees',
          createdAt: date.toUtc(),
        ),
      );

  group('Essential spending', () {
    test(
      'averages the last 3 complete months of the chosen categories',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        // History starts in August, so Sep, Oct and Nov are complete.
        await spend(db, 'Old', 'Food', 99999, DateTime(2026, 8, 15));
        for (final month in [9, 10, 11]) {
          await spend(db, 'Swiggy', 'Food', 3000, DateTime(2026, month, 5));
          await spend(db, 'Uber', 'Travel', 1500, DateTime(2026, month, 9));
          await spend(db, 'Amazon', 'Shopping', 9000, DateTime(2026, month, 9));
        }
        // This month is not complete, so it is not counted.
        await spend(db, 'Swiggy', 'Food', 50000, DateTime(2026, 12, 1));

        final estimate = await EssentialSpendCalculator(
          db: db,
          clock: () => today,
        ).compute();
        expect(estimate.monthsSampled, 3);
        expect(estimate.monthlyByCategory['Food'], 300000);
        expect(estimate.monthlyByCategory['Travel'], 150000);
        expect(estimate.monthlyByCategory.containsKey('Shopping'), isFalse);
        expect(estimate.monthlyTotalPaise, 450000);
      },
    );

    test(
      'leaves out bills that are already counted as subscriptions',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await spend(db, 'Start', 'Bills', 1, DateTime(2026, 9, 1));
        for (final month in [9, 10, 11]) {
          await spend(db, 'Airtel', 'Bills', 599, DateTime(2026, month, 3));
          await spend(db, 'Bescom', 'Bills', 1200, DateTime(2026, month, 12));
        }
        await DriftInsightsRepository(database: db).saveDetectedPatterns([
          RecurringPattern(
            merchant: 'Airtel',
            amountPaise: 59900,
            intervalDays: 30,
            nextExpectedDate: DateTime(2026, 12, 3),
            status: RecurringStatus.confirmed,
            lastSeenAt: DateTime(2026, 11, 3),
            confidence: 1,
          ),
        ]);

        final estimate = await EssentialSpendCalculator(
          db: db,
          clock: () => today,
        ).compute();
        // Bescom only (the 1-rupee start row is in September too).
        expect(estimate.monthlyByCategory['Bills'], ((120000 * 3) + 100) ~/ 3);
      },
    );

    test(
      'scales the current month when there is no complete month yet',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await spend(db, 'Swiggy', 'Food', 200, DateTime(2026, 12, 1, 9));
        await spend(db, 'Swiggy', 'Food', 200, DateTime(2026, 12, 2, 9));
        final estimate = await EssentialSpendCalculator(
          db: db,
          clock: () => today,
        ).compute();
        expect(estimate.monthsSampled, 0);
        // ₹400 in 2 days -> ₹6,000 a month.
        expect(estimate.monthlyByCategory['Food'], 600000);
      },
    );

    test('the chosen categories are saved', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      expect(await EssentialCategories.load(db), EssentialCategories.defaults);
      await EssentialCategories.save(db, ['Food', 'Rent & Housing']);
      expect(await EssentialCategories.load(db), ['Food', 'Rent & Housing']);
    });

    test('safe headroom subtracts essentials like Splitwise dues', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await spend(db, 'Start', 'Shopping', 1, DateTime(2026, 9, 1));
      for (final month in [9, 10, 11]) {
        await spend(db, 'Zepto', 'Grocery', 4000, DateTime(2026, month, 7));
      }
      await Phase3AppStateStore(db).setInt(
        Phase3AppStateKeys.manualBalanceOverridePaise,
        2000000, // ₹20,000
      );
      final snapshot = await Phase3CashflowCalculator(
        db: db,
        accountsLoader: () async => const [],
        clock: () => today,
      ).compute();
      expect(snapshot.essentialSpendPaise, 400000);
      expect(snapshot.safeHeadroomPaise, 2000000 - 400000);
    });
  });

  group('Balance projection', () {
    ScheduledOutflow bill(String title, int rupees, DateTime due) =>
        ScheduledOutflow(
          id: title,
          title: title,
          category: 'Bills',
          amountPaise: rupees * 100,
          dueDate: due,
          billingDay: due.day,
          frequency: OutflowFrequency.monthly,
          paymentMode: OutflowPaymentMode.autoDebit,
        );

    test('spreads essentials over the days and takes bills on their date', () {
      final p = BalanceProjection.project(
        today: today,
        startBalancePaise: 1000000, // ₹10,000
        outflows: [bill('Rent', 3000, DateTime(2026, 12, 12))],
        essentialMonthlyPaise: 300000, // ₹3,000 a month = ₹100 a day
      );
      expect(p.points, hasLength(31));
      expect(p.points.first.balancePaise, 1000000);
      expect(p.points[9].balancePaise, 1000000 - 90000);
      expect(p.points[10].balancePaise, 1000000 - 100000 - 300000);
      expect(p.end.balancePaise, 1000000 - 300000 - 300000);
      expect(p.lowest.day, DateTime(2027, 1, 1));
    });

    test('verdicts: yes, tight below the reserve, no when negative', () {
      final p = BalanceProjection.project(
        today: today,
        startBalancePaise: 1000000,
        outflows: [bill('Rent', 3000, DateTime(2026, 12, 18))],
        essentialMonthlyPaise: 300000,
      );
      final yes = AffordAnswer.of(p.withPurchase(100000), 0);
      expect(yes.verdict, AffordVerdict.yes);
      expect(yes.lowest.balancePaise, 1000000 - 600000 - 100000);

      expect(
        AffordAnswer.of(p.withPurchase(100000), 500000).verdict,
        AffordVerdict.tight,
      );

      final no = AffordAnswer.of(p.withPurchase(800000), 0);
      expect(no.verdict, AffordVerdict.no);
      // ₹2,000 left after buying; ₹100/day runs out on day 20, but rent on
      // day 16 (18 Dec) makes it negative first.
      expect(no.negativeOn, DateTime(2026, 12, 18));
    });

    test('overdue bills count today', () {
      final p = BalanceProjection.project(
        today: today,
        startBalancePaise: 100000,
        outflows: [bill('Late', 500, DateTime(2026, 11, 20))],
        essentialMonthlyPaise: 0,
      );
      expect(p.points.first.balancePaise, 50000);
    });
  });

  group('Subscriptions & bills list', () {
    RecurringPattern sub(
      String name,
      int rupees,
      DateTime next, {
      RecurringStatus status = RecurringStatus.detected,
    }) => RecurringPattern(
      id: name.hashCode,
      merchant: name,
      amountPaise: rupees * 100,
      intervalDays: 30,
      nextExpectedDate: next,
      status: status,
      lastSeenAt: next.subtract(const Duration(days: 30)),
      confidence: 0.9,
    );

    test('merges, rolls stale dates forward, drops duplicates and ignored', () {
      final payments = UpcomingPayments.build(
        recurring: [
          sub('Netflix', 649, DateTime(2026, 10, 20)), // stale date
          sub('Spotify', 119, DateTime(2026, 12, 5)),
          sub(
            'Gym',
            1500,
            DateTime(2026, 12, 6),
            status: RecurringStatus.ignored,
          ),
          sub('Rent', 15000, DateTime(2026, 12, 1)), // also added by hand
        ],
        outflows: [
          ScheduledOutflow(
            id: 'manual1',
            title: 'Rent',
            category: 'Rent',
            amountPaise: 1500000,
            dueDate: DateTime(2026, 12, 10),
            billingDay: 10,
            frequency: OutflowFrequency.monthly,
            paymentMode: OutflowPaymentMode.manualUpi,
          ),
          ScheduledOutflow(
            id: 'sw_group_1',
            title: 'Trip · Splitwise',
            category: 'Shared Bills',
            amountPaise: 90000,
            dueDate: DateTime(2026, 12, 4),
            billingDay: 4,
            frequency: OutflowFrequency.monthly,
            paymentMode: OutflowPaymentMode.splitwise,
            isSplitwiseOrigin: true,
          ),
        ],
        today: today,
      );
      expect(payments.map((p) => p.title), ['Spotify', 'Rent', 'Netflix']);
      expect(payments.last.nextDue, DateTime(2026, 12, 19));
      expect(payments[1].source, PaymentSource.manual);
      expect(UpcomingPayments.monthlyTotal(payments), 64900 + 11900 + 1500000);
    });
  });

  group('Smart alerts', () {
    Budget budget(String category, int rupees) => Budget(
      categoryId: category,
      limitAmountPaise: rupees * 100,
      period: BudgetPeriod.monthly,
      createdAt: today,
    );

    test('only real problems, most urgent first', () {
      final alerts = SmartAlertBuilder.build(
        budgets: [
          BudgetEvaluation(
            budget: budget('Shopping', 5000),
            actualPaise: 620000,
            status: BudgetStatus.over,
            safeDailySpendPaise: 0,
          ),
          BudgetEvaluation(
            budget: budget('Food', 8000),
            actualPaise: 300000,
            status: BudgetStatus.onTrack,
            safeDailySpendPaise: 17000,
          ),
        ],
        categorySpend: const [
          CategorySpend(
            category: 'Food',
            amountPaise: 300000,
            transactionCount: 10,
            sharePercentage: 50,
            previousAmountPaise: 200000,
            percentageChange: 50,
          ),
          CategorySpend(
            category: 'Uncategorized',
            amountPaise: 900000,
            transactionCount: 40,
            sharePercentage: 50,
            previousAmountPaise: 100000,
            percentageChange: 800,
          ),
        ],
        upcoming: [
          UpcomingPayment(
            title: 'Netflix',
            amountPaise: 64900,
            nextDue: DateTime(2026, 12, 3),
            intervalDays: 30,
            source: PaymentSource.confirmed,
          ),
        ],
        unusual: [
          UnusualFlag(
            id: 7,
            txnId: 1,
            reason: 'More than 3x your usual Swiggy payment',
            createdAt: today,
            merchant: 'Swiggy',
            amountPaise: 185400,
          ),
        ],
        today: today,
      );
      expect(alerts.map((a) => a.kind), [
        SmartAlertKind.budgetOver,
        SmartAlertKind.unusual,
        SmartAlertKind.dueSoon,
        SmartAlertKind.spendingUp,
      ]);
      expect(alerts[0].title, contains('Shopping is ₹1,200 over budget'));
      expect(alerts[2].title, 'Netflix is due tomorrow');
      expect(alerts[3].title, 'You spent 50% more on Food than last month');
      // Uncategorized never gets a spending alert, and Food's on-track
      // budget gets no budget alert.
      expect(alerts.where((a) => a.category == 'Uncategorized'), isEmpty);
    });
  });
}
