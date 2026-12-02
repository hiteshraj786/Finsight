import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finsight/core/theme/app_theme.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/insights/presentation/screens/budgets_goals_screen.dart';
import 'package:finsight/features/insights/presentation/screens/cash_flow_screen.dart';
import 'package:finsight/features/insights/presentation/screens/insights_home_screen.dart';
import 'package:finsight/features/insights/presentation/screens/smart_alerts_screen.dart';
import 'package:finsight/features/insights/presentation/screens/subscriptions_bills_screen.dart';
import 'package:finsight/features/phase3/data/drift_affordability_repository.dart';
import 'package:finsight/features/phase3/data/drift_forecast_repository.dart';
import 'package:finsight/features/phase3/data/phase3_cashflow_engine.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders each reworked Insights screen with real (in-memory) data on a
/// small phone, in light and dark, and fails on any overflow or exception.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<AppDatabase> seeded() async {
    final db = AppDatabase(NativeDatabase.memory());
    final now = DateTime.now();
    var n = 0;
    Future<void> add(String party, String category, int rupees, DateTime d) =>
        db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                amountPaise: rupees * 100,
                type: 'debit',
                party: party,
                category: category,
                date: d.toUtc(),
                status: 'confirmed',
                senderId: 'AD-HDFCBK',
                dedupeKey: 'k${n++}',
                createdAt: d.toUtc(),
              ),
            );
    for (var m = 0; m < 4; m++) {
      final month = DateTime(now.year, now.month - m, 1);
      await add(
        'Swiggy',
        'Food',
        1800 + m * 300,
        month.add(const Duration(days: 0)),
      );
      await add('Uber', 'Travel', 900, month);
      await add('Zepto', 'Grocery', 1200, month);
      await add('Amazon', 'Shopping', 2500, month);
      await add('Netflix', 'Entertainment', 649, month);
      await add('Paytmqr2810', 'Uncategorized', 300, month);
      await add('Tiny Shop', 'Health', 20, month);
    }
    final repo = DriftInsightsRepository(
      database: db,
      accountsLoader: () async => [],
    );
    await repo.saveBudget(
      Budget(
        categoryId: 'Food',
        limitAmountPaise: 150000,
        period: BudgetPeriod.monthly,
        createdAt: now,
      ),
    );
    await Phase3AppStateStore(
      db,
    ).setInt(Phase3AppStateKeys.manualBalanceOverridePaise, 1500000);
    return db;
  }

  final screens = <String, Widget Function(AppDatabase)>{
    'Insights home': (db) => InsightsHomeScreen(
      insightsRepository: DriftInsightsRepository(
        database: db,
        accountsLoader: () async => [],
      ),
      transactionRepository: TransactionRepository(db: db),
      forecastRepository: DriftForecastRepository(
        database: db,
        accountsLoader: () async => [],
      ),
    ),
    'Budgets & goals': (db) => BudgetsGoalsScreen(
      repository: DriftInsightsRepository(
        database: db,
        accountsLoader: () async => [],
      ),
      wishlistRepository: DriftWishlistRepository(
        database: db,
        accountsLoader: () async => [],
      ),
    ),
    'Subscriptions & bills': (db) => SubscriptionsBillsScreen(
      repository: DriftInsightsRepository(
        database: db,
        accountsLoader: () async => [],
      ),
      forecastRepository: DriftForecastRepository(
        database: db,
        accountsLoader: () async => [],
      ),
    ),
    'Smart alerts': (db) => SmartAlertsScreen(
      repository: DriftInsightsRepository(
        database: db,
        accountsLoader: () async => [],
      ),
      forecastRepository: DriftForecastRepository(
        database: db,
        accountsLoader: () async => [],
      ),
    ),
    'Cash flow with a purchase': (db) => CashFlowScreen(
      database: db,
      initialPurchasePaise: 2000000,
      initialPurchaseTitle: 'Phone',
      loadSnapshot: () => Phase3CashflowCalculator(
        db: db,
        accountsLoader: () async => [],
      ).compute(),
    ),
  };

  for (final entry in screens.entries) {
    for (final dark in [false, true]) {
      testWidgets('${entry.key} renders cleanly (${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(360, 760) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        late AppDatabase db;
        await tester.runAsync(() async => db = await seeded());
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            home: entry.value(db),
          ),
        );
        // Fake time only: real time would let google_fonts try (and fail)
        // to download fonts, which the other Insights tests also avoid.
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
        await db.close();
      });
    }
  }
}
