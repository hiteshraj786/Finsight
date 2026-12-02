import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/payment_method.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/services/account_scope.dart';
import 'package:finsight/features/sms/services/sms_parser.dart';
import 'package:flutter_test/flutter_test.dart';

// Layouts copied from real HDFC Bank SMS, with made-up numbers.
const _upiToHandle =
    'Sent Rs.80.00\nFrom HDFC Bank A/C *1111\nTo 9000000001@ptyes\n'
    'On 29/11/26\nRef 600000000001\nNot You?\n'
    'Call 18002586161/SMS BLOCK UPI to 7308080808';
const _upiToName =
    'Sent Rs.170.00\nFrom HDFC Bank A/C *1111\nTo Dohful Mall Of India\n'
    'On 29/11/26\nRef 600000000002\nNot You?\n'
    'Call 18002586161/SMS BLOCK UPI to 7308080808';
const _cardAtGateway =
    'Spent Rs.1854 From HDFC Bank Card x2222 At RAZ*SWIGGY On '
    '2026-11-29:15:48:08 Bal Rs.10714.88 Not You? Call 18002586161/SMS '
    'BLOCK DC  2222 to 7308080808';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  const parser = SmsParser();
  ParsedTransaction parse(String body) => parser.parse(
    RawSmsMessage(
      sender: 'AD-HDFCBK-S',
      body: body,
      date: DateTime(2026, 11, 29),
    ),
  )!;

  test('reads the receiver from multi-line HDFC UPI SMS', () {
    final handle = parse(_upiToHandle);
    expect(handle.party, isNot('Unknown'));
    expect(handle.party.toLowerCase(), '9000000001@ptyes');
    expect(handle.accountLast4, '1111');

    expect(parse(_upiToName).party, 'Dohful Mall Of India');
  });

  test('reads card payments made through a payment gateway', () {
    final card = parse(_cardAtGateway);
    expect(card.party, 'Swiggy');
    expect(card.category, 'Food');
    expect(card.paymentMethod, PaymentMethod.card);
    // The card number is not an added account, but card SMS are kept.
    expect(AccountScope.allows(card, {'1111'}), isTrue);
  });

  test('re-importing fills in receivers stored as Unknown', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TransactionRepository(db: db);
    final tx = parse(_upiToName);
    final old = ParsedTransaction(
      amountPaise: tx.amountPaise,
      type: TransactionType.debit,
      party: 'Unknown',
      category: 'Uncategorized',
      reference: tx.reference,
      accountLast4: tx.accountLast4,
      date: tx.date,
      sender: tx.sender,
    );
    await repo.insertNewFromScan([old]);

    final result = await repo.insertNewFromScan([tx]);
    expect(result.inserted, 0);
    final rows = await repo.getAll();
    expect(rows.single.party, 'Dohful Mall Of India');
  });

  test('never saves a category rule for the receiver Unknown', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TransactionRepository(db: db);
    await repo.saveMerchantRule('Unknown', 'Food', applyToPast: true);
    expect(await db.select(db.merchantRules).get(), isEmpty);
  });

  test('card payments are kept when removing other accounts', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TransactionRepository(db: db);
    await repo.insertNewFromScan([parse(_cardAtGateway)]);
    expect(await repo.deleteOutsideAccounts({'1111'}), 0);
    expect(await repo.getAll(), hasLength(1));
  });
}
