import 'package:drift/native.dart';
import 'package:finsight/core/services/finance_data_service.dart';
import 'package:finsight/features/categories/manage_categories_screen.dart';
import 'package:finsight/features/phase3/affordability/affordability_check_screen.dart';
import 'package:finsight/features/phase3/affordability/affordability_contracts.dart';
import 'package:finsight/features/phase3/backup/backup_restore_screen.dart';
import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/data/drift_affordability_repository.dart';
import 'package:finsight/features/phase3/data/drift_backup_restore_controller.dart';
import 'package:finsight/features/phase3/data/drift_forecast_repository.dart';
import 'package:finsight/features/phase3/data/drift_splitwise_repository.dart';
import 'package:finsight/features/phase3/forecast/add_scheduled_outflow_screen.dart';
import 'package:finsight/features/phase3/forecast/forecast_contracts.dart';
import 'package:finsight/features/phase3/forecast/upcoming_forecast_screen.dart';
import 'package:finsight/features/phase3/splitwise/connect_splitwise_screen.dart';
import 'package:finsight/features/phase3/splitwise/settle_up_balance_screen.dart';
import 'package:finsight/features/phase3/splitwise/split_sms_expense_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_contracts.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_group_detail_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_hub_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_settings_screen.dart';
import 'package:finsight/features/phase3/wishlist/add_wishlist_item_screen.dart';
import 'package:finsight/features/phase3/wishlist/wishlist_screen.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/presentation/screens/transaction_detail_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemTokenStore implements SplitwiseTokenStore {
  @override
  Future<void> deleteToken() async {}
  @override
  Future<String?> readToken() async => null;
  @override
  Future<void> writeToken(String token) async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final now = DateTime(2026, 11, 15, 10, 0);
  DateTime fakeClock() => now;

  Future<List<FinanceAccount>> sampleAccounts() async => <FinanceAccount>[
        FinanceAccount(
          id: 'acc_1',
          providerName: 'HDFC Savings',
          maskedAccountNumber: '•••• 4021',
          accountType: 'savings',
          currency: 'INR',
          latestBalance: 12345678.0, // ₹1,23,45,678 stress test
          balanceUpdatedAt: now,
        ),
      ];

  Future<void> pumpViewport(
    WidgetTester tester,
    Widget screen, {
    required double width,
    required double scale,
    required Brightness brightness,
  }) async {
    final ext = brightness == Brightness.dark
        ? Phase3ThemeExtension.dark
        : Phase3ThemeExtension.light;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          brightness: brightness,
          extensions: <ThemeExtension<dynamic>>[ext],
        ),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 640),
            textScaler: TextScaler.linear(scale),
          ),
          child: Center(
            child: SizedBox(width: width, height: 640, child: screen),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('all 13 Phase 3 + Category + TransactionDetail screens render zero overflow across viewports & Light/Dark themes', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final db = AppDatabase(NativeDatabase.memory());
    final txRepo = TransactionRepository(db: db);
    await txRepo.insertNewFromScan([
      ParsedTransaction(
        amountPaise: 12345600,
        type: TransactionType.debit,
        party: 'Extremely Long Merchant Name Private Limited Bengaluru',
        category: 'Food & Dining',
        accountLast4: '4021',
        reference: 'REF1234567890123456',
        date: now,
        status: TransactionStatus.confirmed,
      ),
    ]);
    final allTx = await txRepo.getAll();

    final forecastRepo = DriftForecastRepository(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    await forecastRepo.saveOutflow(
      ScheduledOutflow(
        id: 'long_outflow',
        title: 'Extremely Long Apartment Society Maintenance & Rent',
        category: 'Housing & Utilities',
        amountPaise: 123456700,
        dueDate: now.add(const Duration(days: 3)),
        billingDay: 18,
        frequency: OutflowFrequency.monthly,
        paymentMode: OutflowPaymentMode.autoDebit,
      ),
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
    await wishRepo.saveItem(
      WishlistItem(
        id: 'wish_long',
        title: 'MacBook Pro 16-inch Workstation Bundle With AppleCare',
        pricePaise: 34990000,
        priority: WishlistPriority.high,
        targetDate: now.add(const Duration(days: 30)),
      ),
    );

    final splitRepo = DriftSplitwiseRepository(
      database: db,
      tokenStore: _MemTokenStore(),
      clock: fakeClock,
    );
    await splitRepo.connectLocalWorkspace(
      displayName: 'Hitesh Kumar Purohit',
      email: 'hitesh@example.com',
    );
    final grp = await splitRepo.createGroup(
      name: 'Flat 402 Extremely Long Shared Living Group',
      members: [
        (name: 'Rahul Sharma Super Long Name', upiId: 'rahul@okicici'),
        (name: 'Aman Verma', upiId: null),
      ],
      nextDueDate: now.add(const Duration(days: 2)),
    );
    final members = await splitRepo.loadGroupMembers(grp.id);
    await splitRepo.pushSplitExpense(
      SplitSmsDraft(
        smsId: allTx.first.id.toString(),
        description: 'Monthly Grocery & Utilities Mega Order',
        category: 'Food & Dining',
        occurredAt: now,
        totalPaise: 12345600,
        groupId: grp.id,
        availableGroups: [grp],
        paidByMemberId: members[1].memberId,
        mode: SplitMode.equal,
        members: members,
      ),
    );

    final settleCtrl = DriftSettlementController(
      database: db,
      accountsLoader: sampleAccounts,
      clock: fakeClock,
    );
    final backupCtrl = DriftBackupRestoreController(database: db, clock: fakeClock);
    final authCtrl = LiveSplitwiseAuthController(
      repository: splitRepo,
      tokenStore: _MemTokenStore(),
    );

    final screens = <(String name, Widget Function() builder)>[
      ('UpcomingForecast', () => UpcomingForecastScreen(repository: forecastRepo, clock: fakeClock)),
      ('AddScheduledOutflow', () => AddScheduledOutflowScreen(repository: forecastRepo, clock: fakeClock)),
      ('AffordabilityCheck', () => AffordabilityCheckScreen(repository: affordRepo, wishlistRepository: wishRepo, clock: fakeClock)),
      ('Wishlist', () => WishlistScreen(repository: wishRepo, affordabilityRepository: affordRepo, clock: fakeClock)),
      ('AddWishlistItem', () => AddWishlistItemScreen(repository: wishRepo, clock: fakeClock)),
      ('SplitwiseHub_Groups', () => SplitwiseHubScreen(repository: splitRepo, dedupRepository: splitRepo, authController: authCtrl, clock: fakeClock, initialTab: 0)),
      ('SplitwiseHub_Friends', () => SplitwiseHubScreen(repository: splitRepo, dedupRepository: splitRepo, authController: authCtrl, clock: fakeClock, initialTab: 1)),
      ('SplitwiseHub_Matched', () => SplitwiseHubScreen(repository: splitRepo, dedupRepository: splitRepo, authController: authCtrl, clock: fakeClock, initialTab: 2)),
      ('ConnectSplitwise', () => ConnectSplitwiseScreen(controller: authCtrl)),
      ('SplitwiseSettings', () => SplitwiseSettingsScreen(repository: splitRepo, clock: fakeClock)),
      ('SplitwiseGroupDetail', () => SplitwiseGroupDetailScreen(groupId: grp.id, repository: splitRepo, dedupRepository: splitRepo, clock: fakeClock)),
      ('SplitSmsExpense', () => SplitSmsExpenseScreen(repository: splitRepo, initialDraft: SplitSmsDraft(smsId: allTx.first.id.toString(), description: 'Long Expense Description', category: 'Food & Dining', occurredAt: now, totalPaise: 12345600, groupId: grp.id, availableGroups: [grp], paidByMemberId: 'you', members: members), clock: fakeClock)),
      ('SettleUpBalance', () => SettleUpBalanceScreen(counterpartyId: members[1].memberId, controller: settleCtrl, clock: fakeClock)),
      ('BackupRestore', () => BackupRestoreScreen(controller: backupCtrl, clock: fakeClock)),
      ('ManageCategories', () => const ManageCategoriesScreen()),
      ('TransactionDetailSheet', () => Scaffold(body: TransactionDetailSheet(transaction: allTx.first, repository: txRepo, onSaved: () {}))),
    ];

    const matrix = <(double width, double scale, Brightness brightness)>[
      (320.0, 1.3, Brightness.light),
      (360.0, 2.0, Brightness.dark),
      (412.0, 1.0, Brightness.dark),
    ];

    for (final viewport in matrix) {
      for (final entry in screens) {
        await pumpViewport(
          tester,
          entry.$2(),
          width: viewport.$1,
          scale: viewport.$2,
          brightness: viewport.$3,
        );
        expect(
          tester.takeException(),
          isNull,
          reason:
              '${entry.$1} failed at width=${viewport.$1}, scale=${viewport.$2}, ${viewport.$3}',
        );
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
    await db.close();
  });
}
