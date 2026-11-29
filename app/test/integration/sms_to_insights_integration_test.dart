import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finsight/core/services/finance_data_service.dart';
import 'package:finsight/data/repositories/category_repository.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/data/insight_job_runner.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/services/incoming_sms_importer.dart';
import 'package:finsight/features/sms/services/sms_pipeline.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository txRepo;
  late CategoryRepository catRepo;
  late DriftInsightsRepository insightsRepo;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    txRepo = TransactionRepository(db: db);
    catRepo = CategoryRepository(db: db);
    insightsRepo = DriftInsightsRepository(
      database: db,
      accountsLoader: () async => [
        FinanceAccount(
          id: 'acc-1',
          providerName: 'HDFC',
          maskedAccountNumber: '•••• 1234',
          accountType: 'savings',
          currency: 'INR',
          latestBalance: 50000,
          balanceUpdatedAt: DateTime(2026, 11, 20),
        ),
      ],
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('end-to-end SMS import -> confirm -> rules -> categories -> insights job', () async {
    final baseDate = DateTime(2026, 11, 15, 12);
    final scan = SmsPipeline().processMessages([
      RawSmsMessage(
        sender: 'VM-HDFCBK',
        body: 'Rs.600.00 debited via UPI to Swiggy Ref No 900001',
        date: baseDate,
      ),
      RawSmsMessage(
        sender: 'VM-HDFCBK',
        body: 'Rs.199.00 debited via UPI to Spotify Ref No 900002',
        date: baseDate.subtract(const Duration(days: 60)),
      ),
      RawSmsMessage(
        sender: 'VM-HDFCBK',
        body: 'Rs.199.00 debited via UPI to Spotify Ref No 900003',
        date: baseDate.subtract(const Duration(days: 30)),
      ),
      RawSmsMessage(
        sender: 'VM-HDFCBK',
        body: 'Rs.199.00 debited via UPI to Spotify Ref No 900004',
        date: baseDate,
      ),
    ]);

    final insertRes = await txRepo.insertNewFromScan(scan.transactions);
    expect(insertRes.inserted, 4);

    // Live single SMS duplicate should be rejected; unique accepted.
    final importer = IncomingSmsImporter(txRepo);
    expect(
      await importer.import(
        RawSmsMessage(
          sender: 'VM-HDFCBK',
          body: 'Rs.600.00 debited via UPI to Swiggy Ref No 900001',
          date: baseDate,
        ),
      ),
      isNull,
    );

    // Manual transaction preserves categorySource = 'user'
    await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 50000,
        type: TransactionType.debit,
        party: 'Local Cafe',
        category: 'Food',
        date: baseDate,
        sender: 'manual',
        status: TransactionStatus.confirmed,
        categorySource: 'user',
      ),
    ]);

    final all = await txRepo.getAll();
    final manualRow = all.firstWhere((t) => t.party == 'Local Cafe');
    expect(manualRow.categorySource, 'user');

    // Confirm all pending SMS transactions
    await txRepo.confirmAllVisible(all.map((t) => t.id!).toList());

    // Create budget on 'Food' and verify category rename propagates to budgets too!
    await insightsRepo.saveBudget(
      Budget(
        categoryId: 'Food',
        limitAmountPaise: 100000,
        period: BudgetPeriod.monthly,
        createdAt: baseDate,
      ),
    );
    final foodDef = (await catRepo.getStored()).firstWhere((c) => c.name == 'Food');
    await catRepo.update(
      foodDef,
      name: 'Dining Out',
      iconKey: foodDef.iconKey,
      keywords: foodDef.keywords.join(','),
    );

    final budgetsAfterRename = await insightsRepo.getBudgets();
    expect(budgetsAfterRename.single.categoryId, 'Dining Out');

    // Run InsightJobRunner
    final runner = InsightJobRunner(
      repository: insightsRepo,
      clock: () => DateTime(2026, 11, 20),
    );
    await runner.runDaily();

    final recurring = await insightsRepo.getRecurringPatterns();
    expect(recurring.map((r) => r.merchant), contains('Spotify'));

    final evals = await insightsRepo.getBudgetEvaluations();
    expect(evals.single.actualPaise, 110000); // 60000 + 50000
    expect(evals.single.status, BudgetStatus.over);

    final cashflow = await insightsRepo.getCashflow();
    expect(cashflow.todayBalancePaise, 5000000);
    expect(cashflow.points, hasLength(31));

    final merchants = await insightsRepo.getTopMerchants();
    expect(merchants, isNotEmpty);

    final searched = await insightsRepo.searchTransactions(query: 'Swiggy');
    expect(searched, hasLength(1));

    final alerts = await insightsRepo.getAlerts();
    expect(alerts.any((a) => a.title.contains('Dining Out')), isTrue);
  });
}
