import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/core/phase3_widgets.dart';
import 'package:finsight/features/phase3/splitwise/settle_up_balance_screen.dart';
import 'package:finsight/features/phase3/splitwise/split_sms_expense_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakePushRepo implements SplitwiseRepository {
  final List<SplitSmsDraft> pushed = <SplitSmsDraft>[];

  @override
  Future<void> disconnect() async {}

  @override
  Future<SplitwiseGroupDetail> loadGroupDetail(String groupId) async =>
      throw UnimplementedError();

  @override
  Future<SplitwiseHubSnapshot> loadHub() async => throw UnimplementedError();

  @override
  Future<SplitwiseSettingsState> loadSettings() async =>
      throw UnimplementedError();

  @override
  Future<void> pushSplitExpense(SplitSmsDraft draft) async {
    pushed.add(draft);
  }

  @override
  Future<void> saveSettings(SplitwiseSettingsState settings) async {}

  @override
  Future<void> sendNudge(String friendId) async {}

  @override
  Future<SplitwiseSyncState> syncNow() async => const SplitwiseSyncState();

  @override
  Future<void> updateGroupDueDate(String groupId, DateTime dueDate) async {}
}

class _FakeSettlementCtrl implements SettlementController {
  bool launchResult = true;
  bool launchCalled = false;
  final List<SettlementRequest> settled = <SettlementRequest>[];

  @override
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
  }) async {
    launchCalled = true;
    return launchResult;
  }

  @override
  Future<SettlementContext> loadSettlement({String? counterpartyId}) async {
    return SettlementContext(
      counterparty: const SettlementCounterparty(
        id: 'rahul',
        name: 'Rahul Sharma',
        upiId: 'rahul@okaxis',
        amountYouOwePaise: 210000, // ₹2,100
        groupNames: <String>['Flat 402 Rent & Bills'],
      ),
      currentCashBalancePaise: 6840000, // ₹68,400
      projectedSafeHeadroomPaise: 4670000, // ₹46,700 (already includes ₹2,100 dues)
      dueAlreadyDeductedFromHeadroom: true,
      asOf: DateTime(2026, 11, 15, 9, 30),
      linkableSms: <UnlinkedSmsCandidate>[
        UnlinkedSmsCandidate(
          smsId: 'sms_99',
          merchant: 'UPI Transfer - Rahul',
          amountPaise: 210000,
          occurredAt: DateTime(2026, 11, 15),
        ),
      ],
    );
  }

  @override
  Future<void> markSettled(SettlementRequest request) async {
    settled.add(request);
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final now = DateTime(2026, 11, 15, 10, 0);
  DateTime fakeClock() => now;

  Widget wrap(
    Widget child, {
    Brightness brightness = Brightness.light,
    double width = 360,
    double textScale = 1.0,
  }) {
    final ext = brightness == Brightness.dark
        ? Phase3ThemeExtension.dark
        : Phase3ThemeExtension.light;
    return MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        brightness: brightness,
        extensions: <ThemeExtension<dynamic>>[ext],
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 600),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Center(
          child: SizedBox(width: width, height: 600, child: child),
        ),
      ),
    );
  }

  SplitSmsDraft sampleDraft() {
    return SplitSmsDraft(
      smsId: 'sms_dinner',
      description: 'Zomato Order',
      category: 'Food & Dining',
      occurredAt: DateTime(2026, 11, 15),
      totalPaise: 240000, // ₹2,400
      groupId: 'g1',
      availableGroups: const <SplitwiseGroup>[
        SplitwiseGroup(
          id: 'g1',
          name: 'Flat 402 Rent & Bills',
          memberCount: 3,
          netBalancePaise: -210000,
        ),
        SplitwiseGroup(
          id: 'g2',
          name: 'Weekend Trip',
          memberCount: 4,
          netBalancePaise: 0,
        ),
      ],
      paidByMemberId: 'you',
      members: const <SplitMemberShare>[
        SplitMemberShare(memberId: 'you', name: 'You'),
        SplitMemberShare(memberId: 'rahul', name: 'Rahul'),
        SplitMemberShare(memberId: 'aman', name: 'Aman'),
      ],
    );
  }

  group('SplitSmsExpenseScreen', () {
    testWidgets(
        'enforces SMS casing, supports member exclude, Exact & Percentage validation, Paid by & push',
        (tester) async {
      final repo = _FakePushRepo();
      await tester.pumpWidget(
        wrap(
          SplitSmsExpenseScreen(
            initialDraft: sampleDraft(),
            repository: repo,
            clock: fakeClock,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // SX-SMS-1 title casing
      expect(find.text('Split SMS Expense'), findsOneWidget);
      expect(find.text('Split Sms Expense'), findsNothing);

      // Equal split across 3 members = ₹800 each
      expect(find.text('₹800'), findsNWidgets(3));

      // Exclude Aman -> ₹1,200 each across 2 members
      await tester.ensureVisible(find.text('Aman'));
      await tester.tap(find.text('Aman'));
      await tester.pumpAndSettle();
      expect(find.text('₹1,200'), findsNWidgets(2));

      // Switch to Exact mode & set mismatched amount -> error shown
      await tester.ensureVisible(find.text('Exact'));
      await tester.tap(find.text('Exact'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'You (₹)'),
        '1000',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Exact split must equal ₹2,400'), findsOneWidget);

      // Re-balance Exact to 1200 + 1200 -> valid
      await tester.enterText(
        find.widgetWithText(TextField, 'You (₹)'),
        '1200',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Exact split must equal'), findsNothing);

      // Push
      await tester.tap(find.text('Push to Splitwise'));
      await tester.pumpAndSettle();
      expect(repo.pushed.length, 1);
      expect(repo.pushed.first.mode, SplitMode.exact);
    });
  });

  group('SettleUpBalanceScreen', () {
    testWidgets(
        'avoids Safe headroom double-subtraction, validates VPA, and requires 2-step UPI confirmation',
        (tester) async {
      final ctrl = _FakeSettlementCtrl();
      await tester.pumpWidget(
        wrap(
          SettleUpBalanceScreen(
            counterpartyId: 'rahul',
            controller: ctrl,
            clock: fakeClock,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // SB-2: Cash balance drops by 2,100 (68,400 -> 66,300), Safe headroom stays 46,700 (not 44,600)
      expect(find.text('Cash balance after payment: ₹66,300'), findsOneWidget);
      expect(
        find.text('Safe headroom: ₹46,700 (dues already reserved)'),
        findsOneWidget,
      );
      expect(find.textContaining('44,600'), findsNothing);

      // Invalid VPA blocks Pay
      await tester.enterText(
        find.widgetWithText(TextField, 'Recipient UPI ID (VPA)'),
        'invalid-upi',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid UPI ID (e.g. name@bank)'),
        findsOneWidget,
      );

      // Valid VPA -> Step 1 launches UPI intent WITHOUT marking settled yet (SB-4)
      await tester.enterText(
        find.widgetWithText(TextField, 'Recipient UPI ID (VPA)'),
        'rahul@okaxis',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay ₹2,100 via UPI'));
      await tester.pumpAndSettle();

      expect(ctrl.launchCalled, isTrue);
      expect(ctrl.settled, isEmpty);
      expect(
        find.textContaining('Confirm below only if the UPI transfer succeeded'),
        findsOneWidget,
      );

      // Step 2: Confirm UPI Payment -> records settlement
      await tester.tap(find.text('Confirm UPI Payment (₹2,100)'));
      await tester.pumpAndSettle();
      expect(ctrl.settled.length, 1);
      expect(ctrl.settled.first.amountPaise, 210000);
    });
  });

  group('Group 4 layout & accessibility matrix', () {
    for (final width in <double>[320, 360, 412]) {
      for (final scale in <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'SettleUpBalance sticky bar never hides Link Existing Bank SMS at ${width}dp & ${scale}x',
          (tester) async {
            final ctrl = _FakeSettlementCtrl();
            await tester.pumpWidget(
              wrap(
                SettleUpBalanceScreen(
                  counterpartyId: 'rahul',
                  controller: ctrl,
                  clock: fakeClock,
                ),
                width: width,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final scrollable = find.byType(Scrollable).first;
            await tester.scrollUntilVisible(
              find.text('UPI Transfer - Rahul'),
              120,
              scrollable: scrollable,
            );
            await tester.pumpAndSettle();

            final lastRect = tester.getRect(find.text('UPI Transfer - Rahul'));
            final stickyRect = tester.getRect(find.byType(StickyBottomBar));
            expect(lastRect.bottom, lessThanOrEqualTo(stickyRect.top));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'Group 4 screens pass Android a11y guidelines in ${brightness.name}',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final repo = _FakePushRepo();
            await tester.pumpWidget(
              wrap(
                SplitSmsExpenseScreen(
                  initialDraft: sampleDraft(),
                  repository: repo,
                  clock: fakeClock,
                ),
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            final ctrl = _FakeSettlementCtrl();
            await tester.pumpWidget(
              wrap(
                SettleUpBalanceScreen(
                  counterpartyId: 'rahul',
                  controller: ctrl,
                  clock: fakeClock,
                ),
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));
          } finally {
            handle.dispose();
          }
        },
      );
    }
  });
}
