import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:finsight/core/services/auth_service.dart';
import 'package:finsight/core/services/local_data_wiper.dart';
import 'package:finsight/core/services/profile_service.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/insights/presentation/screens/insights_home_screen.dart';
import 'package:finsight/features/overlay/payment_overlay.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/payment_method.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/presentation/widgets/transaction_card.dart';
import 'package:finsight/features/sms/services/sms_filter.dart';
import 'package:finsight/features/sms/services/sms_parser.dart';

void main() {
  group('Bug 1: AuthService safe error mapping', () {
    test('maps cooldown, SMTP, and invalid email clearly without leaking internals', () {
      expect(
        AuthService.sanitizeAuthErrorForTest(
          'For security purposes, you can only request this after 45 seconds.',
        ),
        contains('Too many requests'),
      );
      expect(
        AuthService.sanitizeAuthErrorForTest(
          'Error sending confirmation email via smtp.example.com',
        ),
        contains('Could not send verification email right now'),
      );
      expect(
        AuthService.sanitizeAuthErrorForTest(
          'Unable to validate email address: invalid format',
        ),
        contains('valid email address'),
      );
      // Security invariants remain intact:
      expect(
        AuthService.sanitizeAuthErrorForTest('User already registered'),
        'We could not complete that request. Please try again.',
      );
      expect(
        AuthService.sanitizeAuthErrorForTest('JWT expired SQLSTATE 42P01'),
        'We could not complete that request. Please try again.',
      );
    });
  });

  group('Bug 2: Cross-user vs same-user local data retention', () {
    late AppDatabase db;
    late TransactionRepository txRepo;
    late DriftInsightsRepository insightsRepo;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      txRepo = TransactionRepository(db: db);
      insightsRepo = DriftInsightsRepository(database: db);
      SharedPreferences.setMockInitialValues({
        'finsight_finance_accounts_user-a': '[{"id":"acc1","provider_name":"HDFC"}]',
      });
    });

    tearDown(() async {
      await db.close();
    });

    test('preserves local data when the same user logs back in and wipes on different user', () async {
      await txRepo.insertNewFromScan([
        ParsedTransaction(
          amountPaise: 50000,
          type: TransactionType.debit,
          party: 'Swiggy',
          category: 'Food',
          date: DateTime.now().toUtc(),
          status: TransactionStatus.confirmed,
        ),
      ]);
      await insightsRepo.saveBudget(
        Budget(
          categoryId: 'Food',
          limitAmountPaise: 100000,
          period: BudgetPeriod.monthly,
          createdAt: DateTime.now().toUtc(),
        ),
      );

      // Simulate user-a logging out normally and logging back in as user-a
      await LocalDataWiper.recordOwner('user-a');
      final wipedSame = await LocalDataWiper.wipeIfDifferentUser(
        'user-a',
        database: db,
        wipeSecureKey: false,
      );
      expect(wipedSame, isFalse);
      expect(await txRepo.getAll(), hasLength(1));
      expect(await insightsRepo.getBudgets(), hasLength(1));
      final prefsSame = await SharedPreferences.getInstance();
      expect(
        prefsSame.getString('finsight_finance_accounts_user-a'),
        isNotNull,
      );

      // Now simulate user-b logging in -> must wipe user-a's data!
      final wipedDiff = await LocalDataWiper.wipeIfDifferentUser(
        'user-b',
        database: db,
        wipeSecureKey: false,
      );
      expect(wipedDiff, isTrue);
      expect(await txRepo.getAll(), isEmpty);
      expect(await insightsRepo.getBudgets(), isEmpty);
      final prefsDiff = await SharedPreferences.getInstance();
      expect(prefsDiff.getString('finsight_finance_accounts_user-a'), isNull);
    });

    test('ProfileService.loadLocalTransactions supports includePending flag', () async {
      final now = DateTime.now().toUtc();
      await txRepo.insertNewFromScan([
        ParsedTransaction(
          amountPaise: 12000,
          type: TransactionType.debit,
          party: 'ConfirmedShop',
          category: 'Shopping',
          date: now,
          status: TransactionStatus.confirmed,
        ),
        ParsedTransaction(
          amountPaise: 25000,
          type: TransactionType.debit,
          party: 'PendingShop',
          category: 'Food',
          date: now.subtract(const Duration(minutes: 5)),
          status: TransactionStatus.pending,
        ),
        ParsedTransaction(
          amountPaise: 9000,
          type: TransactionType.debit,
          party: 'IgnoredShop',
          category: 'Food',
          date: now.subtract(const Duration(minutes: 10)),
          status: TransactionStatus.ignored,
        ),
      ]);

      final confirmedOnly = await ProfileService.loadLocalTransactions(
        now.subtract(const Duration(days: 7)),
        database: db,
      );
      expect(confirmedOnly, hasLength(1));
      expect(confirmedOnly.single['merchant'], 'ConfirmedShop');

      final withPending = await ProfileService.loadLocalTransactions(
        now.subtract(const Duration(days: 7)),
        database: db,
        includePending: true,
      );
      expect(withPending, hasLength(2));
      expect(
        withPending.map((e) => e['merchant']).toSet(),
        {'ConfirmedShop', 'PendingShop'},
      );
    });
  });

  group('Bug 3: User-categorized TransactionCard display', () {
    testWidgets('shows user-assigned category immediately instead of Uncategorized', (
      tester,
    ) async {
      final tx = ParsedTransaction(
        id: 7,
        amountPaise: 45000,
        type: TransactionType.debit,
        party: 'Local Cafe',
        category: 'Food',
        categorySource: 'user',
        accountLast4: '1234',
        date: DateTime(2026, 11, 29, 14, 0),
        status: TransactionStatus.confirmed,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TransactionCard(transaction: tx),
          ),
        ),
      );

      expect(find.textContaining('Food ·'), findsOneWidget);
      expect(find.textContaining('Uncategorized'), findsNothing);
    });
  });

  group('Bug 4: PaymentOverlay compact viewport & SMS parsing', () {
    testWidgets('PaymentOverlay renders in 360x296 box at 1.3x font scale without overflow', (
      tester,
    ) async {
      final tx = ParsedTransaction(
        id: 42,
        amountPaise: 25000,
        type: TransactionType.debit,
        party: 'Zomato Order Payment Long Merchant Name',
        category: 'Food',
        accountLast4: '1234',
        paymentMethod: PaymentMethod.upi,
        date: DateTime(2026, 11, 29, 14, 15),
        status: TransactionStatus.pending,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(1.3),
              padding: EdgeInsets.only(top: 32),
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 360,
                  height: 296,
                  child: PaymentOverlay(initialTransaction: tx),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Confirm'), findsOneWidget);
      expect(find.text('Ignore'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });

    test('SmsFilter and SmsParser accept bank SMS and parse amount & merchant', () {
      const filter = SmsFilter();
      const parser = SmsParser();
      const body =
          'Rs. 250.00 debited from A/c XX1234 to Zomato on 29-11-26. UPI Ref 612345678901.';
      final res = filter.evaluate(body, sender: 'VK-HDFCBK');
      expect(res.isAccepted, isTrue);

      final tx = parser.parse(
        RawSmsMessage(
          sender: 'VK-HDFCBK',
          body: body,
          date: DateTime(2026, 11, 29, 14, 0),
        ),
        matchedPhrase: res.matchedPhrase,
        isLowConfidence: res.isLowConfidence,
      );
      expect(tx, isNotNull);
      expect(tx!.amountPaise, 25000);
      expect(tx.party, 'Zomato');
      expect(tx.accountLast4, '1234');
      expect(tx.reference, '612345678901');
    });

    testWidgets('PaymentOverlay renders ₹1.00 GPay credit preview without overflow', (
      tester,
    ) async {
      final tx = ParsedTransaction(
        id: -1,
        amountPaise: 100,
        type: TransactionType.credit,
        party: 'Saurabh Kumar',
        category: 'Uncategorized',
        paymentMethod: PaymentMethod.upi,
        date: DateTime(2026, 11, 29, 16, 13),
        status: TransactionStatus.pending,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.25)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 360,
                  height: 296,
                  child: PaymentOverlay(
                    initialTransaction: tx,
                    isPreview: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Saurabh Kumar · received'), findsOneWidget);
      expect(find.textContaining('Preview'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);
    });
  });

  group('Bug 5: InsightsHomeScreen silent refresh without blinking', () {
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('does not flash CircularProgressIndicator when new transactions arrive', (
      tester,
    ) async {
      final insightsRepo = DriftInsightsRepository(
        database: db,
        accountsLoader: () async => [],
      );
      final txRepo = TransactionRepository(db: db);

      await txRepo.getAll();
      await tester.pumpWidget(
        MaterialApp(
          home: InsightsHomeScreen(
            insightsRepository: insightsRepo,
            transactionRepository: txRepo,
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Total spent'), findsOneWidget);

      await txRepo.insertNewFromScan([
        ParsedTransaction(
          amountPaise: 100,
          type: TransactionType.debit,
          party: 'Saurabh Kumar',
          category: 'Uncategorized',
          paymentMethod: PaymentMethod.upi,
          date: DateTime.now().toUtc(),
          status: TransactionStatus.confirmed,
          sender: 'NOTIF:Google Pay',
        ),
      ]);

      // Pump across the 300ms debounce and silent reload in 50ms steps.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
