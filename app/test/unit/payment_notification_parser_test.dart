import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:finsight/features/overlay/payment_popup_settings_screen.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/payment_method.dart';
import 'package:finsight/features/sms/models/payment_notification_event.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/services/payment_notification_parser.dart';

void main() {
  const parser = PaymentNotificationParser();

  group('PaymentNotificationParser — UPI & bank notifications', () {
    test('parses Google Pay debit ("Paid ₹250 to Zomato")', () {
      final event = PaymentNotificationEvent(
        packageName: 'com.google.android.apps.nbu.paisa.user',
        appName: 'Google Pay',
        title: 'Google Pay',
        text: 'Paid ₹250.00 to Zomato',
        timestamp: DateTime(2026, 11, 29, 14, 30),
      );
      final tx = parser.parse(event);
      expect(tx, isNotNull);
      expect(tx!.amountPaise, 25000);
      expect(tx.type, TransactionType.debit);
      expect(tx.party, 'Zomato');
      expect(tx.category, 'Food');
      expect(tx.paymentMethod, PaymentMethod.upi);
      expect(tx.sender, 'NOTIF:Google Pay');
      expect(tx.lowConfidence, isFalse);
    });

    test('uses title as merchant fallback ("Swiggy" + "You paid ₹185.50")', () {
      final event = PaymentNotificationEvent(
        packageName: 'com.google.android.apps.nbu.paisa.user',
        appName: 'Google Pay',
        title: 'Swiggy',
        text: 'You paid ₹185.50',
        timestamp: DateTime(2026, 11, 29, 14, 31),
      );
      final tx = parser.parse(event);
      expect(tx, isNotNull);
      expect(tx!.amountPaise, 18550);
      expect(tx.type, TransactionType.debit);
      expect(tx.party, 'Swiggy');
      expect(tx.category, 'Food');
      expect(tx.paymentMethod, PaymentMethod.upi);
    });

    test('detects credit when person pays user ("Rahul Sharma paid you ₹500")', () {
      final event = PaymentNotificationEvent(
        packageName: 'com.google.android.apps.nbu.paisa.user',
        appName: 'Google Pay',
        title: 'Money Received',
        text: 'Rahul Sharma paid you ₹500',
        timestamp: DateTime(2026, 11, 29, 14, 32),
      );
      final tx = parser.parse(event);
      expect(tx, isNotNull);
      expect(tx!.amountPaise, 50000);
      expect(tx.type, TransactionType.credit);
      expect(tx.party, 'Rahul Sharma');
    });

    test('parses PhonePe debit and credit formats', () {
      final debit = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'Payment Successful',
          text: 'Paid ₹120 to Chai Point',
          timestamp: DateTime(2026, 11, 29, 14, 35),
        ),
      );
      expect(debit, isNotNull);
      expect(debit!.type, TransactionType.debit);
      expect(debit.amountPaise, 12000);
      expect(debit.party, 'Chai Point');

      final credit = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'Money Received',
          text: 'Amit Kumar has sent you ₹300',
          timestamp: DateTime(2026, 11, 29, 14, 36),
        ),
      );
      expect(credit, isNotNull);
      expect(credit!.type, TransactionType.credit);
      expect(credit.amountPaise, 30000);
      expect(credit.party, 'Amit Kumar');
    });

    test('parses exact GPay ₹1.00 notification ("Saurabh Kumar paid you ₹1.00" + "Tap to view.")', () {
      final event = PaymentNotificationEvent(
        packageName: 'com.google.android.apps.nbu.paisa.user',
        appName: 'Google Pay',
        title: 'Saurabh Kumar paid you ₹1.00',
        text: 'Tap to view.',
        timestamp: DateTime(2026, 11, 29, 16, 13),
      );
      final tx = parser.parse(event);
      expect(tx, isNotNull);
      expect(tx!.amountPaise, 100);
      expect(tx.type, TransactionType.credit);
      expect(tx.party, 'Saurabh Kumar');
      expect(tx.paymentMethod, PaymentMethod.upi);
      expect(tx.lowConfidence, isFalse);
    });

    test('parses debit without "to" ("You paid Saurabh Kumar ₹1.00")', () {
      final event = PaymentNotificationEvent(
        packageName: 'com.google.android.apps.nbu.paisa.user',
        appName: 'Google Pay',
        title: 'Payment complete',
        text: 'You paid Saurabh Kumar ₹1.00',
        timestamp: DateTime(2026, 11, 29, 16, 15),
      );
      final tx = parser.parse(event);
      expect(tx, isNotNull);
      expect(tx!.amountPaise, 100);
      expect(tx.type, TransactionType.debit);
      expect(tx.party, 'Saurabh Kumar');
      expect(tx.paymentMethod, PaymentMethod.upi);
    });

    test('parses Paytm and HDFC bank app notifications', () {
      final paytm = parser.parse(
        PaymentNotificationEvent(
          packageName: 'net.one97.paytm',
          appName: 'Paytm',
          title: 'Paytm',
          text: 'Received Rs. 1,250.00 from Priya',
          timestamp: DateTime(2026, 11, 29, 14, 40),
        ),
      );
      expect(paytm, isNotNull);
      expect(paytm!.type, TransactionType.credit);
      expect(paytm.amountPaise, 125000);
      expect(paytm.party, 'Priya');

      final hdfc = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.snapwork.hdfc',
          appName: 'HDFC Bank',
          title: 'HDFC Bank',
          text: 'INR 499 debited from A/c XX4321 to Netflix via Card',
          timestamp: DateTime(2026, 11, 29, 14, 41),
        ),
      );
      expect(hdfc, isNotNull);
      expect(hdfc!.type, TransactionType.debit);
      expect(hdfc.amountPaise, 49900);
      expect(hdfc.party, 'Netflix');
    });

    test('parses PhonePe, Paytm, BHIM SBI Pay debit & reward-footer formats', () {
      final phonePe = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'PhonePe',
          text: 'Payment of ₹1.00 to Saurabh Kumar successful. Tap to view details.',
          timestamp: DateTime(2026, 11, 29, 19, 30),
        ),
      );
      expect(phonePe, isNotNull);
      expect(phonePe!.type, TransactionType.debit);
      expect(phonePe.amountPaise, 100);
      expect(phonePe.party, 'Saurabh Kumar');
      expect(phonePe.paymentMethod, PaymentMethod.upi);

      final phonePeCompact = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'Payment Successful',
          text: '₹50.00 to Rahul Sharma',
          timestamp: DateTime(2026, 11, 29, 19, 31),
        ),
      );
      expect(phonePeCompact, isNotNull);
      expect(phonePeCompact!.type, TransactionType.debit);
      expect(phonePeCompact.amountPaise, 5000);
      expect(phonePeCompact.party, 'Rahul Sharma');
      expect(phonePeCompact.paymentMethod, PaymentMethod.upi);

      final paytm = parser.parse(
        PaymentNotificationEvent(
          packageName: 'net.one97.paytm',
          appName: 'Paytm',
          title: 'Paytm',
          text: 'Your payment of Rs. 25.00 to Tea Stall was successful. UPI Ref: 612345678901',
          timestamp: DateTime(2026, 11, 29, 19, 32),
        ),
      );
      expect(paytm, isNotNull);
      expect(paytm!.type, TransactionType.debit);
      expect(paytm.amountPaise, 2500);
      expect(paytm.party, 'Tea Stall');
      expect(paytm.reference, '612345678901');

      final bhimSbi = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.sbi.upi',
          appName: 'BHIM SBI Pay',
          title: 'BHIM SBI Pay',
          text: 'Transaction of Rs 1.00 to Saurabh Kumar is successful',
          timestamp: DateTime(2026, 11, 29, 19, 33),
        ),
      );
      expect(bhimSbi, isNotNull);
      expect(bhimSbi!.type, TransactionType.debit);
      expect(bhimSbi.amountPaise, 100);
      expect(bhimSbi.party, 'Saurabh Kumar');

      final debitWithRewardFooter = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'Payment Successful',
          text: 'Paid ₹120 to Chai Point. You won a scratch card!',
          timestamp: DateTime(2026, 11, 29, 19, 34),
        ),
      );
      expect(debitWithRewardFooter, isNotNull);
      expect(debitWithRewardFooter!.type, TransactionType.debit);
      expect(debitWithRewardFooter.amountPaise, 12000);
      expect(debitWithRewardFooter.party, 'Chai Point');
    });

    test('rejects collect requests, rewards/cashback, failed alerts, OTP, and handles 50KB quickly', () {
      final samples = [
        PaymentNotificationEvent(
          packageName: 'com.google.android.apps.nbu.paisa.user',
          appName: 'Google Pay',
          title: 'Rahul requested ₹500',
          text: 'Pay before tomorrow',
          timestamp: DateTime.now(),
        ),
        PaymentNotificationEvent(
          packageName: 'com.google.android.apps.nbu.paisa.user',
          appName: 'Google Pay',
          title: 'Scratch card unlocked!',
          text: 'Win up to ₹100 cashback on your next payment',
          timestamp: DateTime.now(),
        ),
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'Payment Failed',
          text: 'Your payment of ₹250 to Zomato failed',
          timestamp: DateTime.now(),
        ),
        PaymentNotificationEvent(
          packageName: 'com.snapwork.hdfc',
          appName: 'HDFC Bank',
          title: 'OTP Alert',
          text: 'Use 482910 OTP for ₹500 transaction. Do not share.',
          timestamp: DateTime.now(),
        ),
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: '',
          text: 'No amount info here',
          timestamp: DateTime.now(),
        ),
      ];
      for (final s in samples) {
        expect(parser.parse(s), isNull, reason: 'Should reject: ${s.combinedBody}');
      }

      final hugeText = 'Paid ₹250 to Zomato ${'x/y/z '.repeat(9000)}';
      final sw = Stopwatch()..start();
      parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.google.android.apps.nbu.paisa.user',
          appName: 'Google Pay',
          title: 'Google Pay',
          text: hugeText,
          timestamp: DateTime.now(),
        ),
      );
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(250));
    });
  });

  group('Cross-channel SMS <-> Notification deduplication', () {
    late AppDatabase db;
    late TransactionRepository repo;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = TransactionRepository(db: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('deduplicates GPay notification + bank SMS for same payment within 2 minutes', () async {
      final base = DateTime.utc(2026, 11, 29, 10, 0, 0);

      final notifTx = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.google.android.apps.nbu.paisa.user',
          appName: 'Google Pay',
          title: 'Google Pay',
          text: 'Paid ₹250 to Zomato',
          timestamp: base,
        ),
      )!;
      final res1 = await repo.insertNewFromScan([notifTx]);
      expect(res1.inserted, 1);

      final smsTx = ParsedTransaction(
        amountPaise: 25000,
        type: TransactionType.debit,
        party: 'Zomato Online',
        category: 'Food',
        accountLast4: '1234',
        reference: '612345678901',
        date: base.add(const Duration(seconds: 30)),
        sender: 'VK-HDFCBK',
        status: TransactionStatus.pending,
      );
      final res2 = await repo.insertNewFromScan([smsTx]);
      expect(res2.inserted, 0);
      expect(res2.alreadyExisting, 1);
      expect(await repo.getAll(), hasLength(1));
    });

    test('deduplicates when existing SMS has Unknown party and notification arrives within 2m', () async {
      final base = DateTime.utc(2026, 11, 29, 11, 0, 0);
      final smsTx = ParsedTransaction(
        amountPaise: 12000,
        type: TransactionType.debit,
        party: 'Unknown',
        category: 'Uncategorized',
        accountLast4: '4321',
        date: base,
        sender: 'AD-SBIINB',
      );
      await repo.insertNewFromScan([smsTx]);

      final notifTx = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.phonepe.app',
          appName: 'PhonePe',
          title: 'Payment Successful',
          text: 'Paid ₹120 to Chai Point',
          timestamp: base.add(const Duration(seconds: 40)),
        ),
      )!;
      final res2 = await repo.insertNewFromScan([notifTx]);
      expect(res2.inserted, 0);
      expect(await repo.getAll(), hasLength(1));
    });

    test('keeps two separate payments to different merchants with same amount', () async {
      final base = DateTime.utc(2026, 11, 29, 12, 0, 0);
      final gpayTx = parser.parse(
        PaymentNotificationEvent(
          packageName: 'com.google.android.apps.nbu.paisa.user',
          appName: 'Google Pay',
          title: 'Google Pay',
          text: 'Paid ₹250 to Swiggy',
          timestamp: base,
        ),
      )!;
      await repo.insertNewFromScan([gpayTx]);

      final smsTx = ParsedTransaction(
        amountPaise: 25000,
        type: TransactionType.debit,
        party: 'Uber',
        category: 'Travel',
        date: base.add(const Duration(seconds: 30)),
        sender: 'VK-HDFCBK',
      );
      final res2 = await repo.insertNewFromScan([smsTx]);
      expect(res2.inserted, 1);
      expect(await repo.getAll(), hasLength(2));
    });
  });

  group('PaymentPopupSettingsScreen UI', () {
    testWidgets('renders overlay and UPI notification cards cleanly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() async {
        await SharedPreferences.getInstance();
        await tester.pumpWidget(
          const MaterialApp(home: PaymentPopupSettingsScreen()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Show popup over other apps'), findsOneWidget);
      expect(find.text('Detect UPI & bank app notifications'), findsOneWidget);
      expect(find.text('Grant Notification Access'), findsOneWidget);
    });
  });
}

extension on String {
  String repeat(int times) => List.filled(times, this).join();
}
