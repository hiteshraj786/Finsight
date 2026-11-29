import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/core/services/finance_data_service.dart';
import 'package:finsight/data/repositories/category_repository.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/services/sms_filter.dart';
import 'package:finsight/features/sms/services/sms_parser.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository txRepo;
  late DriftInsightsRepository insightsRepo;
  late CategoryRepository catRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    txRepo = TransactionRepository(db: db);
    insightsRepo = DriftInsightsRepository(database: db, accountsLoader: () async => []);
    catRepo = CategoryRepository(db: db);
  });

  tearDown(() async => db.close());

  test('empty and null-like inputs across SMS, categories, and search', () async {
    const filter = SmsFilter();
    const parser = SmsParser();
    expect(filter.evaluate('', sender: null).isAccepted, isFalse);
    expect(filter.evaluate('   \n\t  ', sender: '').isAccepted, isFalse);
    expect(
      parser.parse(RawSmsMessage(sender: null, body: '', date: DateTime.now())),
      isNull,
    );

    expect(await txRepo.suggestCategory(''), 'Uncategorized');
    expect(await txRepo.suggestCategory('   '), 'Uncategorized');
    await txRepo.saveMerchantRule('   ', 'Food');
    await expectLater(
      catRepo.add(name: '   ', iconKey: 'category'),
      throwsA(isA<CategoryException>()),
    );
    expect(
      await insightsRepo.searchTransactions(query: '   '),
      isEmpty,
    );
  });

  test('huge inputs (100KB SMS, long names/queries, extreme limits) stay bounded', () async {
    final hugeSms = 'INR 120.00 debited at Swiggy ${'padding_text ' * 8000}';
    final tx = const SmsParser().parse(
      RawSmsMessage(sender: 'HDFCBK', body: hugeSms, date: DateTime.now()),
    );
    expect(tx, isNotNull);
    expect(tx!.amountPaise, 12000);

    await expectLater(
      catRepo.add(name: 'A' * 30, iconKey: 'category'),
      throwsA(isA<CategoryException>()),
    );
    await expectLater(
      catRepo.add(name: 'Gym', iconKey: 'category', keywords: 'k,' * 300),
      throwsA(isA<CategoryException>()),
    );

    expect(
      await insightsRepo.topMerchants(
        DateTime(2020),
        DateTime(2030),
        limit: 999999,
      ),
      isEmpty,
    );
    expect(
      await insightsRepo.searchTransactions(query: 'x' * 5000),
      isEmpty,
    );
  });

  test('special characters, Hindi/Unicode, emoji, and RTL control chars work cleanly', () async {
    const unicodeMerchant = 'चाय ☕ Point — München #1 (50% Off) \u202E';
    final res = await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 7550,
        type: TransactionType.debit,
        party: unicodeMerchant,
        category: 'Food',
        date: DateTime.now(),
        status: TransactionStatus.confirmed,
      ),
    ]);
    expect(res.inserted, 1);

    final found = await insightsRepo.searchTransactions(query: 'चाय');
    expect(found, hasLength(1));
    expect(found.single.merchant, unicodeMerchant);
  });

  test('wrong JSON types in FinanceAccount / FinanceTransaction do not crash', () {
    final account = FinanceAccount.fromJson({
      'id': 999,
      'provider_name': ['bad_list'],
      'masked_account_number': 1234,
      'account_type': true,
      'currency': 42,
      'latest_balance': 'not_a_number',
      'balance_updated_at': 123456,
    });
    expect(account.id, '999');
    expect(account.providerName, 'Bank account');
    expect(account.latestBalance, 0.0);
    expect(account.balanceUpdatedAt, isNull);

    final tx = FinanceTransaction.fromJson({
      'id': null,
      'amount': double.infinity,
      'direction': 123,
      'merchant': '',
      'category': 99,
      'occurred_at': false,
    });
    expect(tx.amount, 0.0);
    expect(tx.merchant, 'Transaction');
    expect(tx.category, isNull);
  });

  test('negative, zero, NaN, and inverted date-range inputs are rejected or safely handled', () async {
    expect(
      await insightsRepo.searchTransactions(
        filter: TransactionFilter(
          dateRange: 'custom',
          customStart: DateTime(2026, 12, 1),
          customEnd: DateTime(2026, 11, 1),
        ),
      ),
      isEmpty,
    );
    await expectLater(
      insightsRepo.saveBudget(
        Budget(
          categoryId: 'Food',
          limitAmountPaise: 0,
          period: BudgetPeriod.monthly,
          createdAt: DateTime.now(),
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      insightsRepo.saveSavingsGoal(
        SavingsGoal(
          name: 'Bad',
          targetAmountPaise: 1000,
          savedAmountPaise: -1,
          targetDate: DateTime.now(),
          createdAt: DateTime.now(),
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      FinanceDataService.saveAccount(
        const AccountDraft(
          providerName: 'HDFC',
          accountType: 'savings',
          currency: 'INR',
          balance: double.infinity,
        ),
      ),
      throwsA(isA<FinanceDataException>()),
    );
  });
}
