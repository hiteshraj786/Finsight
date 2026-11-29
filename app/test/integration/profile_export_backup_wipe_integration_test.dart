import 'package:drift/native.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finsight/core/services/local_backup_service.dart';
import 'package:finsight/core/services/local_data_wiper.dart';
import 'package:finsight/core/services/pin_service.dart';
import 'package:finsight/core/services/profile_service.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('ProfileService.loadLocalTransactions returns confirmed rows and neutralizes CSV formulas', () async {
    final txRepo = TransactionRepository(db: db);
    final now = DateTime.now().toUtc();
    await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 25000,
        type: TransactionType.debit,
        party: '=CMD|calc',
        category: 'Food',
        date: now.subtract(const Duration(days: 2)),
        status: TransactionStatus.confirmed,
        categorySource: 'user',
      ),
      ParsedTransaction(
        amountPaise: 10000,
        type: TransactionType.debit,
        party: 'PendingShop',
        category: 'Food',
        date: now.subtract(const Duration(days: 1)),
        status: TransactionStatus.pending,
      ),
    ]);

    final exportedRows = await ProfileService.loadLocalTransactions(
      now.subtract(const Duration(days: 30)),
      database: db,
    );
    expect(exportedRows, hasLength(1));
    expect(exportedRows.single['merchant'], '=CMD|calc');
    expect(exportedRows.single['occurred_at'], isA<String>());

    final csv = ProfileService.encodeExport(
      ExportScope.transactions,
      ExportFormat.csv,
      const [],
      exportedRows,
    );
    expect(csv, contains("\"'=CMD|calc\""));
  });

  test('LocalBackupService captures all 9 tables and LocalDataWiper wipes user data cleanly', () async {
    SharedPreferences.setMockInitialValues({
      'finsight_finance_accounts_u1': '[]',
      'finsight_profile_preferences_u1': '{}',
      'finsight_profile_display_name_u1': 'Test User',
    });
    final txRepo = TransactionRepository(db: db);
    final insightsRepo = DriftInsightsRepository(database: db);
    final now = DateTime.now().toUtc();

    await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 10000,
        type: TransactionType.debit,
        party: 'Zomato',
        category: 'Food',
        date: now,
        status: TransactionStatus.confirmed,
      ),
    ]);
    await insightsRepo.saveBudget(
      Budget(
        categoryId: 'Food',
        limitAmountPaise: 50000,
        period: BudgetPeriod.monthly,
        createdAt: now,
      ),
    );
    await insightsRepo.saveSavingsGoal(
      SavingsGoal(
        name: 'Trip',
        targetAmountPaise: 100000,
        savedAmountPaise: 10000,
        targetDate: now.add(const Duration(days: 60)),
        createdAt: now,
      ),
    );

    final payload = await LocalBackupService.buildBackupPayload(db);
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(tables.keys, containsAll([
      'transactions',
      'merchant_rules',
      'app_states',
      'custom_categories',
      'budgets',
      'recurring_patterns',
      'savings_goals',
      'insights',
      'unusual_flags',
    ]));
    expect((tables['transactions'] as List), hasLength(1));
    expect((tables['budgets'] as List), hasLength(1));
    expect((tables['savings_goals'] as List), hasLength(1));

    // Encrypt + decrypt check
    final key = encrypt.Key.fromSecureRandom(32).base64;
    final encrypted = LocalBackupService.encryptPayload(payload, key);
    final decrypted = LocalBackupService.decryptPayload(encrypted, key);
    expect((decrypted['tables'] as Map)['budgets'], hasLength(1));

    // Now wipe everything
    PinService.markUnlocked();
    await LocalDataWiper.wipeAll(database: db, wipeSecureKey: false);

    expect(PinService.isUnlocked, isFalse);
    expect(await txRepo.getAll(), isEmpty);
    expect(await insightsRepo.getBudgets(), isEmpty);
    expect(await insightsRepo.getSavingsGoals(), isEmpty);
    // Built-in categories should be re-seeded after wipe
    expect((await db.select(db.customCategories).get()), isNotEmpty);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('finsight_finance_accounts_u1'), isNull);
    expect(prefs.getString('finsight_profile_preferences_u1'), isNull);
    expect(prefs.getString('finsight_profile_display_name_u1'), isNull);
  });
}
