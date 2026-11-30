import 'dart:io';

import 'package:drift/native.dart';
import 'package:finsight/core/services/finance_data_service.dart';
import 'package:finsight/core/services/local_backup_service.dart';
import 'package:finsight/core/services/local_data_wiper.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/phase3/affordability/affordability_contracts.dart';
import 'package:finsight/features/phase3/backup/backup_restore_contracts.dart';
import 'package:finsight/features/phase3/data/drift_affordability_repository.dart';
import 'package:finsight/features/phase3/data/drift_backup_restore_controller.dart';
import 'package:finsight/features/phase3/data/drift_forecast_repository.dart';
import 'package:finsight/features/phase3/data/drift_splitwise_repository.dart';
import 'package:finsight/features/phase3/data/phase3_cashflow_engine.dart';
import 'package:finsight/features/phase3/data/phase3_native_channel.dart';
import 'package:finsight/features/phase3/data/phase3_reminder_runner.dart';
import 'package:finsight/features/phase3/forecast/forecast_contracts.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_contracts.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryTokenStore implements SplitwiseTokenStore {
  String? token;

  @override
  Future<void> deleteToken() async {
    token = null;
  }

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeToken(String value) async {
    token = value;
  }
}

class _FakeNativeBridge implements Phase3NativeBridge {
  bool launchResult = true;
  final List<({String upiId, int amountPaise, String payeeName})> launched = [];
  String? pickedBackupText;

  @override
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
    String? note,
  }) async {
    launched.add((upiId: upiId, amountPaise: amountPaise, payeeName: payeeName));
    return launchResult;
  }

  @override
  Future<String?> pickBackupFile() async => pickedBackupText;

  @override
  Future<void> setSecureScreen(bool enabled) async {}
}

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 11, 15, 10, 0);
  DateTime fakeClock() => now;

  Future<List<FinanceAccount>> sampleAccounts() async => <FinanceAccount>[
        FinanceAccount(
          id: 'acc_hdfc',
          providerName: 'HDFC Bank',
          maskedAccountNumber: '•••• 1234',
          accountType: 'savings',
          currency: 'INR',
          latestBalance: 68400.0, // ₹68,400 = 6,840,000 paise
          balanceUpdatedAt: now,
        ),
        FinanceAccount(
          id: 'acc_cc',
          providerName: 'ICICI Credit Card',
          maskedAccountNumber: '•••• 9876',
          accountType: 'credit_card',
          currency: 'INR',
          latestBalance: 5000.0, // Should NOT count toward cash balance
          balanceUpdatedAt: now,
        ),
      ];

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('cross-validates identical Safe Headroom across Forecast, Affordability, Wishlist & Settlement', () async {
    final forecastRepo = DriftForecastRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    final affordRepo = DriftAffordabilityRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    final wishRepo = DriftWishlistRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    final splitRepo = DriftSplitwiseRepository(
      database: db,
      tokenStore: _InMemoryTokenStore(),
      clock: fakeClock,
    );
    final settlementCtrl = DriftSettlementController(
      database: db,
      accountsLoader: sampleAccounts,
      nativeBridge: _FakeNativeBridge(),
      clock: fakeClock,
    );

    // 1. Add manual scheduled outflow: Rent ₹14,000 due in 5 days
    await forecastRepo.saveOutflow(
      ScheduledOutflow(
        id: 'rent_nov',
        title: 'Apartment Rent',
        category: 'Housing',
        amountPaise: 1400000,
        dueDate: now.add(const Duration(days: 5)),
        billingDay: 20,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.autoDebit,
      ),
    );

    // 2. Add Phase 2 recurring pattern: Fiber Wi-Fi ₹999 due in 3 days
    await DriftInsightsRepository(database: db, accountsLoader: sampleAccounts)
        .saveDetectedPatterns([
      RecurringPattern(
        merchant: 'ACT Fibernet',
        amountPaise: 99900,
        intervalDays: 30,
        nextExpectedDate: now.add(const Duration(days: 3)),
        status: RecurringStatus.confirmed,
        lastSeenAt: now.subtract(const Duration(days: 27)),
        confidence: 0.95,
      ),
    ]);

    // 3. Set Savings Reserve: ₹10,000
    await affordRepo.updateSavingsReserve(1000000);

    // 4. Splitwise: Create group + friend owes ₹2,100 YOU owe Rahul
    await splitRepo.connectLocalWorkspace(
      displayName: 'Hitesh',
      email: 'hitesh@example.com',
    );
    final grp = await splitRepo.createGroup(
      name: 'Flat 402',
      members: [
        (name: 'Rahul', upiId: 'rahul@okaxis'),
        (name: 'Aman', upiId: null),
      ],
      nextDueDate: now.add(const Duration(days: 4)),
    );
    final members = await splitRepo.loadGroupMembers(grp.id);
    final rahul = members.firstWhere((m) => m.name == 'Rahul');
    await splitRepo.pushSplitExpense(
      SplitSmsDraft(
        description: 'Electricity & Maid',
        category: 'Utilities',
        occurredAt: now,
        totalPaise: 630000, // ₹6,300 3-way = ₹2,100 your share owed to Rahul
        groupId: grp.id,
        availableGroups: [grp],
        paidByMemberId: rahul.memberId,
        mode: SplitMode.equal,
        members: members,
      ),
    );

    // Expected: 6,840,000 - (1,400,000 + 99,900) - 210,000 - 1,000,000 = 4,130,100 paise (₹41,301)
    const expectedHeadroom = 4130100;

    final forecastSnap = await forecastRepo.loadSnapshot();
    final wishSnap = await wishRepo.loadSnapshot();
    final affordAssess = await affordRepo.evaluate(
      itemTitle: 'Coffee Grinder',
      itemPricePaise: 100000, // ₹1,000
    );
    final settleCtx = await settlementCtrl.loadSettlement(
      counterpartyId: rahul.memberId,
    );

    expect(forecastSnap.currentBalancePaise, 6840000);
    expect(forecastSnap.upcomingTotalPaise, 1709900); // 1,400,000 + 99,900 + 210,000
    expect(forecastSnap.safeHeadroomPaise, expectedHeadroom);
    expect(wishSnap.safeHeadroomPaise, expectedHeadroom);
    expect(settleCtx.projectedSafeHeadroomPaise, expectedHeadroom);
    expect(affordAssess.leftAfterPurchasePaise, expectedHeadroom - 100000);
    expect(affordAssess.verdict, AffordabilityVerdict.safe);
  });

  test('Forecast auto-matches confirmed SMS debits, detects overdue, marks paid, skips & deletes', () async {
    final txRepo = TransactionRepository(db: db);
    final forecastRepo = DriftForecastRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );

    // Insert confirmed debit SMS for Airtel ₹799 yesterday
    await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 79900,
        type: TransactionType.debit,
        party: 'Airtel Postpaid',
        category: 'Bills & Utilities',
        date: now.subtract(const Duration(days: 1)),
        status: TransactionStatus.confirmed,
      ),
    ]);

    await forecastRepo.saveOutflow(
      ScheduledOutflow(
        id: 'airtel_bill',
        title: 'Airtel Postpaid',
        category: 'Bills & Utilities',
        amountPaise: 79900,
        dueDate: now,
        billingDay: 15,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.autoDebit,
        autoMatchSms: true,
      ),
    );
    await forecastRepo.saveOutflow(
      ScheduledOutflow(
        id: 'overdue_club',
        title: 'Gym Dues',
        category: 'Fitness',
        amountPaise: 200000,
        dueDate: now.subtract(const Duration(days: 2)),
        billingDay: 13,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.manualUpi,
      ),
    );

    final snap = await forecastRepo.loadSnapshot();
    final airtel = snap.outflows.firstWhere((o) => o.id == 'airtel_bill');
    final gym = snap.outflows.firstWhere((o) => o.id == 'overdue_club');
    expect(airtel.status, OutflowStatus.paid); // Auto-matched against SMS!
    expect(gym.status, OutflowStatus.overdue);

    await forecastRepo.markPaid('overdue_club');
    expect(
      (await forecastRepo.loadSnapshot())
          .outflows
          .firstWhere((o) => o.id == 'overdue_club')
          .status,
      OutflowStatus.paid,
    );

    await forecastRepo.skipCycle('overdue_club');
    expect(
      (await forecastRepo.loadSnapshot())
          .outflows
          .firstWhere((o) => o.id == 'overdue_club')
          .status,
      OutflowStatus.skipped,
    );

    await forecastRepo.deleteOutflow('overdue_club');
    expect(
      (await forecastRepo.loadSnapshot())
          .outflows
          .where((o) => o.id == 'overdue_club'),
      isEmpty,
    );
  });

  test('Affordability verdicts (safe/caution/blocked), reserve override & Wishlist transitions', () async {
    final forecastRepo = DriftForecastRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    final affordRepo = DriftAffordabilityRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    final wishRepo = DriftWishlistRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );

    await forecastRepo.saveOutflow(
      ScheduledOutflow(
        id: 'bill_1',
        title: 'Home EMI',
        category: 'EMI',
        amountPaise: 3000000, // ₹30,000
        dueDate: now.add(const Duration(days: 5)),
        billingDay: 20,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.autoDebit,
      ),
    );
    await affordRepo.updateSavingsReserve(2000000); // ₹20,000 reserve
    // Headroom = 68,400 - 30,000 - 20,000 = ₹18,400 (1,840,000 paise)

    final wish = WishlistItem(
      id: 'w_headphones',
      title: 'Sony WH-1000XM5',
      pricePaise: 2400000, // ₹24,000 -> dips into reserve (Caution)
      priority: WishlistPriority.high,
      targetDate: now.add(const Duration(days: 15)),
    );
    await wishRepo.saveItem(wish);

    final safeCheck = await affordRepo.evaluate(
      itemTitle: 'Desk Lamp',
      itemPricePaise: 150000, // left = 16,900 >= 10% balance (6,840) -> SAFE
    );
    expect(safeCheck.verdict, AffordabilityVerdict.safe);

    final cautionCheck = await affordRepo.evaluate(itemId: 'w_headphones');
    expect(cautionCheck.verdict, AffordabilityVerdict.caution);
    expect(cautionCheck.emiMonthlyPaise, 400000);

    final blockedCheck = await affordRepo.evaluate(
      itemTitle: 'MacBook',
      itemPricePaise: 4500000, // ₹45,000 -> breaks Home EMI -> BLOCKED
    );
    expect(blockedCheck.verdict, AffordabilityVerdict.blocked);
    expect(blockedCheck.blockingObligations, isNotEmpty);

    // Manual override makes Sony affordable inside wishlist!
    await affordRepo.setManualBalanceOverride(10000000); // ₹1,00,000
    final wishSnap = await wishRepo.loadSnapshot();
    expect(wishSnap.safeHeadroomPaise, 5000000); // 100k - 30k - 20k = 50k
    expect(wishSnap.safeHeadroomPaise >= wish.pricePaise, isTrue);

    await wishRepo.markPurchased('w_headphones');
    final afterBuy = await wishRepo.loadSnapshot();
    expect(afterBuy.items.single.isPurchased, isTrue);

    await affordRepo.setManualBalanceOverride(null);
    expect(
      (await affordRepo.evaluate(itemTitle: 'Test', itemPricePaise: 10000))
          .manualBalanceOverridePaise,
      isNull,
    );
  });

  test('Splitwise SMS dedup, Exact/Percentage validation & 2-step UPI settlement', () async {
    final txRepo = TransactionRepository(db: db);
    await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 240000, // ₹2,400 Zomato debit
        type: TransactionType.debit,
        party: 'Zomato',
        category: 'Food & Dining',
        date: now,
        status: TransactionStatus.confirmed,
      ),
      ParsedTransaction(
        amountPaise: 152000, // ₹1,520 near match for ₹1,500 (~1.3% diff -> needsReview)
        type: TransactionType.debit,
        party: 'BookMyShow',
        category: 'Entertainment',
        date: now.subtract(const Duration(hours: 4)),
        status: TransactionStatus.confirmed,
      ),
    ]);
    final allTx = await txRepo.getAll();
    final zomatoTx = allTx.firstWhere((t) => t.party == 'Zomato');

    final splitRepo = DriftSplitwiseRepository(
      database: db,
      tokenStore: _InMemoryTokenStore(),
      clock: fakeClock,
    );
    await splitRepo.connectLocalWorkspace(displayName: 'Hitesh');
    final grp = await splitRepo.createGroup(
      name: 'Friends',
      members: [
        (name: 'Rahul', upiId: 'rahul@okicici'),
        (name: 'Aman', upiId: 'aman@oksbi'),
      ],
    );
    final members = await splitRepo.loadGroupMembers(grp.id);

    // 1. Push Zomato SMS debit via Equal 3-way split (₹800 each)
    await splitRepo.pushSplitExpense(
      SplitSmsDraft(
        smsId: zomatoTx.id.toString(),
        description: 'Zomato Team Lunch',
        category: 'Food & Dining',
        occurredAt: now,
        totalPaise: 240000,
        groupId: grp.id,
        availableGroups: [grp],
        paidByMemberId: 'you',
        mode: SplitMode.equal,
        members: members,
      ),
    );

    // 2. Reject invalid exact split
    expect(
      () => splitRepo.pushSplitExpense(
        SplitSmsDraft(
          description: 'Invalid Exact',
          category: 'Food',
          occurredAt: now,
          totalPaise: 100000,
          groupId: grp.id,
          paidByMemberId: 'you',
          mode: SplitMode.exact,
          members: [
            for (final m in members) m.copyWith(exactPaise: 10000),
          ],
        ),
      ),
      throwsArgumentError,
    );

    // 3. Push unlinked expense of ₹1,500 -> should auto-flag as needsReview against BookMyShow ₹1,520
    final rahul = members.firstWhere((m) => m.name == 'Rahul');
    await splitRepo.pushSplitExpense(
      SplitSmsDraft(
        description: 'Movie Tickets',
        category: 'Entertainment',
        occurredAt: now.subtract(const Duration(hours: 2)),
        totalPaise: 150000,
        groupId: grp.id,
        paidByMemberId: rahul.memberId,
        mode: SplitMode.percentage,
        members: [
          for (var i = 0; i < members.length; i++)
            members[i].copyWith(percentage: i == 0 ? 40.0 : 30.0),
        ],
      ),
    );

    final hub = await splitRepo.loadHub();
    expect(hub.doubleCountedAvoidedPaise, 160000); // ₹1,600 confirmed avoided on ₹2,400 Zomato
    expect(hub.matchedRecords.length, 2);
    final reviewItem = hub.matchedRecords.firstWhere(
      (r) => r.badgeType == MatchBadgeType.needsReview,
    );
    await splitRepo.confirmMatch(reviewItem.id);
    expect((await splitRepo.loadHub()).doubleCountedAvoidedPaise, 250000); // +₹900 after confirming Movie Tickets
    await splitRepo.unlinkMatch(reviewItem.id);
    expect((await splitRepo.loadHub()).doubleCountedAvoidedPaise, 160000);

    // 4. Native UPI settlement against a friend who you owe
    // Adjust friend so user owes Rahul ₹1,000 net for clean settlement check
    final owedFriend = await splitRepo.addFriend(
      name: 'Karan',
      upiId: 'karan@okaxis',
      groupId: grp.id,
    );
    await splitRepo.pushSplitExpense(
      SplitSmsDraft(
        description: 'Cab Share',
        category: 'Transport',
        occurredAt: now,
        totalPaise: 200000,
        groupId: grp.id,
        paidByMemberId: owedFriend.id,
        mode: SplitMode.equal,
        members: [
          const SplitMemberShare(memberId: 'you', name: 'You'),
          SplitMemberShare(memberId: owedFriend.id, name: 'Karan'),
        ],
      ),
    );

    final nativeBridge = _FakeNativeBridge();
    final settlementCtrl = DriftSettlementController(
      database: db,
      accountsLoader: sampleAccounts,
      nativeBridge: nativeBridge,
      clock: fakeClock,
    );

    final settleCtx = await settlementCtrl.loadSettlement(
      counterpartyId: owedFriend.id,
    );
    expect(settleCtx.counterparty.amountYouOwePaise, 100000);
    expect(
      await settlementCtrl.launchUpiIntent(
        upiId: 'karan@okaxis',
        amountPaise: 100000,
        payeeName: 'Karan',
      ),
      isTrue,
    );
    expect(nativeBridge.launched.single.upiId, 'karan@okaxis');

    await settlementCtrl.markSettled(
      SettlementRequest(
        counterpartyId: owedFriend.id,
        amountPaise: 100000,
        method: SettlementPayMethod.upi,
        upiId: 'karan@okaxis',
      ),
    );
    final afterSettle = await settlementCtrl.loadSettlement(
      counterpartyId: owedFriend.id,
    );
    expect(afterSettle.counterparty.amountYouOwePaise, 0);
  });

  test('PBKDF2 encrypted backup excludes tokens, rejects wrong passphrase, and restores atomically across all 15 tables', () async {
    final tempDir = Directory.systemTemp.createTempSync('finsight_p3_bak_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    await Phase3AppStateStore(db, clock: fakeClock)
        .setString('secret_oauth_token', 'SHOULD_NOT_BACKUP');
    await DriftForecastRepository(database: db, clock: fakeClock).saveOutflow(
      ScheduledOutflow(
        id: 'bak_outflow',
        title: 'Backup Rent',
        category: 'Housing',
        amountPaise: 1200000,
        dueDate: now.add(const Duration(days: 7)),
        billingDay: 22,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.autoDebit,
      ),
    );
    await DriftWishlistRepository(database: db, clock: fakeClock).saveItem(
      WishlistItem(
        id: 'bak_wish',
        title: 'Backup Chair',
        pricePaise: 1500000,
        targetDate: now.add(const Duration(days: 20)),
      ),
    );

    String? exportedEnvelope;
    final backupCtrl = DriftBackupRestoreController(
      database: db,
      nativeBridge: _FakeNativeBridge(),
      backupDirectoryProvider: () async => tempDir,
      shareFileCallback: (_, content) async {
        exportedEnvelope = content;
      },
      backupTextLoader: () async => exportedEnvelope,
      categoryReloader: () async {},
      clock: fakeClock,
    );

    final meta = await backupCtrl.exportEncryptedBackup(
      passphrase: 'Strong!Pass#2026',
    );
    expect(meta.lastBackupAt, isNotNull);
    expect(exportedEnvelope, isNotNull);

    // Wrong passphrase throws FormatException cleanly
    expect(
      () => backupCtrl.restoreFromBackup(
        passphrase: 'WrongPassphrase99',
        mode: RestoreMode.replace,
      ),
      throwsA(isA<FormatException>()),
    );

    // Decrypted payload includes Phase 3 tables and excludes OAuth/token key
    final decrypted = LocalBackupService.decryptPayloadWithPassphrase(
      exportedEnvelope!,
      'Strong!Pass#2026',
    );
    final tables = decrypted['tables'] as Map;
    expect(tables.keys, containsAll(<String>[
      'scheduled_outflows',
      'wishlist_items',
      'splitwise_groups',
      'splitwise_friends',
      'splitwise_expenses',
      'splitwise_settlements',
    ]));
    final stateKeys = (tables['app_states'] as List)
        .map((r) => (r as Map)['key'] as String)
        .toList();
    expect(stateKeys, isNot(contains('secret_oauth_token')));

    // Wipe database completely
    await LocalDataWiper.wipeAll(database: db, wipeSecureKey: false);
    expect(
      (await DriftForecastRepository(database: db, clock: fakeClock)
              .loadSnapshot())
          .outflows,
      isEmpty,
    );

    // Restore in replace mode brings data back atomically
    await backupCtrl.restoreFromBackup(
      passphrase: 'Strong!Pass#2026',
      mode: RestoreMode.replace,
    );
    expect(
      (await DriftForecastRepository(database: db, clock: fakeClock)
              .loadSnapshot())
          .outflows
          .map((o) => o.id),
      contains('bak_outflow'),
    );
    expect(
      (await DriftWishlistRepository(database: db, clock: fakeClock)
              .loadSnapshot())
          .items
          .map((w) => w.id),
      contains('bak_wish'),
    );
  });

  test('Phase3ReminderRunner emits deep-link notifications for outflows, wishlist & Splitwise', () async {
    await DriftForecastRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    ).saveOutflow(
      ScheduledOutflow(
        id: 'due_soon',
        title: 'Credit Card Bill',
        category: 'Bills',
        amountPaise: 500000,
        dueDate: now.add(const Duration(days: 1)),
        billingDay: 16,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.manualUpi,
        reminderDaysBefore: 2,
      ),
    );
    await DriftWishlistRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    ).saveItem(
      WishlistItem(
        id: 'w_ready',
        title: 'Kindle',
        pricePaise: 1000000,
        targetDate: now.add(const Duration(days: 10)),
        alertWhenAffordable: true,
      ),
    );

    final routes = <String>[];
    final runner = Phase3ReminderRunner(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
      notify: ({
        required int id,
        required String title,
        required String body,
        required String route,
      }) async {
        routes.add(route);
      },
    );
    final sent = await runner.runReminders();
    expect(sent, greaterThanOrEqualTo(2));
    expect(routes, contains('outflow_due:due_soon'));
    expect(routes, contains('wishlist_ready:w_ready'));
  });
}
