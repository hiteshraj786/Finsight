import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/rules/merchant_directory.dart';
import 'package:finsight/features/sms/services/sms_categorizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('MerchantDirectory', () {
    test('has at least 150 merchants, each with a unique name', () {
      expect(knownMerchants.length, greaterThanOrEqualTo(150));
      final names = knownMerchants.map((m) => m.name).toSet();
      expect(names.length, knownMerchants.length);
    });

    String? categoryOf(String party) =>
        MerchantDirectory.match(party)?.category;

    test('recognises brands, company names and UPI handles', () {
      expect(categoryOf('Swiggy'), 'Food');
      expect(categoryOf('Swiggystores'), 'Food'); // swiggystores@axb
      expect(categoryOf('Zomato-Order'), 'Food'); // zomato-order@ptybl
      expect(categoryOf("DOMINO'S PIZZA"), 'Food');
      expect(categoryOf('Bundl Technologies Pvt Ltd'), 'Food');
      expect(categoryOf('District'), 'Food');
      expect(categoryOf('AMAZON PAY INDIA'), 'Shopping');
      expect(categoryOf('Flipkart Internet Pvt Ltd'), 'Shopping');
      expect(categoryOf('Uber India Systems'), 'Travel');
      expect(categoryOf('OLA'), 'Travel');
      expect(categoryOf('Rapido'), 'Travel');
      expect(categoryOf('Make My Trip India'), 'Travel');
      expect(categoryOf('MakeMyTrip'), 'Travel');
    });

    test('the longest name wins', () {
      expect(categoryOf('Swiggy Instamart'), 'Grocery');
      expect(categoryOf('Amazon Fresh'), 'Grocery');
      expect(categoryOf('Air India Express')?.isNotEmpty, isTrue);
      expect(
        MerchantDirectory.match('Air India Express')?.name,
        'Air India Express',
      );
    });

    test('short names must be a whole word', () {
      expect(categoryOf('Motorola Service'), isNull); // not "ola"
      expect(categoryOf('Ramesh Kumar'), isNull);
      expect(categoryOf('Paytmqr281005050101'), isNull);
    });

    test('category keywords only match at the start of a word', () {
      expect(SmsCategorizer.keywordMatches('dola ram', 'ola'), isFalse);
      expect(SmsCategorizer.keywordMatches('gola fresh', 'ola'), isFalse);
      expect(SmsCategorizer.keywordMatches('vinod kumar', 'vi'), isFalse);
      expect(SmsCategorizer.keywordMatches('ola cabs', 'ola'), isTrue);
      expect(SmsCategorizer.keywordMatches('the royal cafe', 'cafe'), isTrue);
      expect(SmsCategorizer.keywordMatches('cafeteria', 'cafe'), isTrue);
      expect(const SmsCategorizer().categorize('Gola Fresh'), 'Uncategorized');
    });

    test('SmsCategorizer uses the directory', () {
      expect(const SmsCategorizer().categorize('Rapido Bike'), 'Travel');
    });
  });

  group('categories from the popup', () {
    ParsedTransaction tx(String party, String ref) => ParsedTransaction(
      amountPaise: 3000,
      type: TransactionType.debit,
      party: party,
      category: 'Uncategorized',
      reference: ref,
      date: DateTime(2026, 11, int.parse(ref), 12),
      sender: 'AD-HDFCBK',
    );

    test(
      'apply to past payments to the same receiver, and to new ones',
      () async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final repo = TransactionRepository(db: db);
        await repo.insertNewFromScan([
          tx('Paytmqr281005050101', '1'),
          tx('Paytmqr281005050101', '2'),
          tx('Ramesh Kumar', '3'),
        ]);
        final first = (await repo.getAll()).firstWhere(
          (t) => t.reference == '1',
        );

        // What the popup does when the user picks a category.
        await repo.updatePartyAndCategory(
          first.id!,
          category: 'Food',
          applyToPast: true,
        );

        final byRef = {for (final t in await repo.getAll()) t.reference: t};
        expect(byRef['1']!.category, 'Food');
        expect(byRef['2']!.category, 'Food');
        expect(byRef['3']!.category, 'Uncategorized');

        await repo.insertNewFromScan([tx('Paytmqr281005050101', '4')]);
        final later = (await repo.getAll()).firstWhere(
          (t) => t.reference == '4',
        );
        expect(later.category, 'Food');
      },
    );

    test('known merchants imported earlier are categorised', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TransactionRepository(db: db);
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              amountPaise: 25000,
              type: 'debit',
              party: 'Swiggystores',
              category: 'Uncategorized',
              date: DateTime.utc(2026, 11, 1),
              status: 'pending',
              senderId: 'AD-HDFCBK',
              dedupeKey: 'old-1',
              createdAt: DateTime.utc(2026, 11, 1),
            ),
          );

      expect(await repo.categorizeKnownMerchants(), 1);
      expect((await repo.getAll()).single.category, 'Food');
    });
  });
}
