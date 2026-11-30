import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/presentation/widgets/import_period_sheet.dart';
import 'package:finsight/features/sms/services/account_scope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  ParsedTransaction tx(String? last4, String ref) => ParsedTransaction(
    amountPaise: 50000,
    type: TransactionType.debit,
    party: 'Shop $ref',
    category: 'Uncategorized',
    reference: ref,
    accountLast4: last4,
    date: DateTime(2026, 11, 20, 12),
    sender: 'AD-HDFCBK',
  );

  group('AccountScope', () {
    test('reads the last 4 digits of masked account numbers', () {
      expect(AccountScope.last4Of(['XXXX1234', '•• 5678', '12']), {
        '1234',
        '5678',
      });
    });

    test('keeps only added accounts, and SMS that name no account', () {
      const added = {'1234'};
      expect(AccountScope.allows(tx('1234', 'a'), added), isTrue);
      expect(AccountScope.allows(tx('9999', 'b'), added), isFalse);
      expect(AccountScope.allows(tx(null, 'c'), added), isTrue);
    });

    test('keeps everything before any account is added', () {
      expect(AccountScope.allows(tx('9999', 'd'), {}), isTrue);
    });

    test('deletes stored transactions from accounts that are not added',
        () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TransactionRepository(db: db);
      await repo.insertNewFromScan([
        tx('1234', '1'),
        tx('9999', '2'),
        tx(null, '3'),
      ]);

      expect(await repo.deleteOutsideAccounts({'1234'}), 1);
      final left = await repo.getAll();
      expect(left.map((t) => t.accountLast4), unorderedEquals(['1234', null]));
      expect(await repo.deleteOutsideAccounts({}), 0);
    });

    test('saved accounts round-trip through the database', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TransactionRepository(db: db);
      expect(await AccountScope.load(repo), isEmpty);
      await AccountScope.save(repo, {'5678', '1234'});
      expect(await AccountScope.load(repo), {'1234', '5678'});
    });
  });

  test('import periods start the right number of months back', () {
    final now = DateTime(2026, 11, 30);
    expect(ImportPeriod.oneMonth.since(now), DateTime(2026, 10, 30));
    expect(ImportPeriod.sixMonths.since(now), DateTime(2026, 5, 30));
    expect(ImportPeriod.oneYear.since(now), DateTime(2025, 11, 30));
    expect(ImportPeriod.allTime.since(now), isNull);
  });
}
