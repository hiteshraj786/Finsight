import 'dart:async';

import 'package:finsight/features/phase3/core/phase3_strings.dart';
import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/core/phase3_widgets.dart';
import 'package:finsight/features/phase3/splitwise/connect_splitwise_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_contracts.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_group_detail_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_hub_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeAuthController implements SplitwiseAuthController {
  @override
  SplitwiseOAuthPhase get initialPhase => SplitwiseOAuthPhase.idle;
  final List<SplitwiseOAuthPhase> sequence;
  bool cancelled = false;

  _FakeAuthController({
    this.sequence = const <SplitwiseOAuthPhase>[
      SplitwiseOAuthPhase.openingBrowser,
      SplitwiseOAuthPhase.waitingForCallback,
      SplitwiseOAuthPhase.connected,
    ],
  });

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Stream<SplitwiseOAuthPhase> connect() async* {
    for (final p in sequence) {
      yield p;
    }
  }
}

class _FakeSplitwiseRepo implements SplitwiseRepository, SplitwiseDedupRepository {
  SplitwiseSettingsState settings;
  SplitwiseHubSnapshot hub;
  SplitwiseGroupDetail detail;
  bool disconnected = false;
  bool synced = false;
  final List<String> nudged = <String>[];
  final List<String> confirmedMatches = <String>[];
  final List<String> unlinkedMatches = <String>[];
  final List<(String, String)> manualLinks = <(String, String)>[];

  _FakeSplitwiseRepo({
    required this.settings,
    required this.hub,
    required this.detail,
  });

  @override
  Future<void> confirmMatch(String matchId) async {
    confirmedMatches.add(matchId);
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
  }

  @override
  Future<void> linkSmsToExpense({
    required String recordId,
    required String smsId,
  }) async {
    manualLinks.add((recordId, smsId));
  }

  @override
  Future<SplitwiseGroupDetail> loadGroupDetail(String groupId) async => detail;

  @override
  Future<SplitwiseHubSnapshot> loadHub() async => hub;

  @override
  Future<SplitwiseSettingsState> loadSettings() async => settings;

  @override
  Future<void> pushSplitExpense(SplitSmsDraft draft) async {}

  @override
  Future<void> saveSettings(SplitwiseSettingsState next) async {
    settings = next;
  }

  @override
  Future<void> sendNudge(String friendId) async {
    nudged.add(friendId);
  }

  @override
  Future<SplitwiseSyncState> syncNow() async {
    synced = true;
    return SplitwiseSyncState(lastSyncedAt: DateTime(2026, 11, 15, 10, 0));
  }

  @override
  Future<void> unlinkMatch(String matchId) async {
    unlinkedMatches.add(matchId);
  }

  @override
  Future<void> updateGroupDueDate(String groupId, DateTime dueDate) async {}
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final now = DateTime(2026, 11, 15, 10, 0);
  DateTime fakeClock() => now;

  _FakeSplitwiseRepo buildSampleRepo({bool zeroOwedFriends = false}) {
    const profile = SplitwiseProfile(
      displayName: 'Ananya Verma',
      email: 'ananya@example.com',
      isConnected: true,
    );
    final friends = <SplitwiseFriendBalance>[
      const SplitwiseFriendBalance(
        id: 'f1',
        name: 'Rohan Mehta',
        subtitle: 'Weekend Goa Trip',
        netBalancePaise: 320000,
      ),
      const SplitwiseFriendBalance(
        id: 'f2',
        name: 'Kavya Nair',
        subtitle: 'Office Lunch',
        netBalancePaise: 165000,
      ),
      if (!zeroOwedFriends)
        const SplitwiseFriendBalance(
          id: 'f3',
          name: 'Rahul Sharma',
          subtitle: 'Flat 402 Rent & Electricity',
          netBalancePaise: -210000,
          upiId: 'rahul@okaxis',
        ),
    ];

    final matched = <SplitwiseMatchedRecord>[
      SplitwiseMatchedRecord(
        id: 'm1',
        title: 'Zomato Dinner',
        smsSummary: 'HDFC SMS ₹2,400',
        smsTotalPaise: 240000,
        countedSharePaise: 60000,
        occurredAt: DateTime(2026, 11, 13),
        badgeType: MatchBadgeType.autoMatched,
        linkedSmsId: 'sms_1',
      ),
      SplitwiseMatchedRecord(
        id: 'm2',
        title: 'BookMyShow Tickets',
        smsSummary: 'ICICI SMS ₹1,200',
        smsTotalPaise: 120000,
        countedSharePaise: 40000,
        occurredAt: DateTime(2026, 11, 14),
        badgeType: MatchBadgeType.needsReview,
      ),
    ];

    final hub = SplitwiseHubSnapshot(
      profile: profile,
      sync: SplitwiseSyncState(lastSyncedAt: DateTime(2026, 11, 15, 9, 50)),
      netBalancePaise: zeroOwedFriends ? 485000 : 275000,
      doubleCountedAvoidedPaise: 180000,
      groups: <SplitwiseGroup>[
        SplitwiseGroup(
          id: 'g1',
          name: 'Flat 402 Rent & Bills',
          memberCount: 3,
          netBalancePaise: -210000,
          nextDueDate: DateTime(2026, 11, 17),
        ),
      ],
      friends: friends,
      matchedRecords: matched,
      unlinkedSmsCandidates: <UnlinkedSmsCandidate>[
        UnlinkedSmsCandidate(
          smsId: 'sms_bms',
          merchant: 'BookMyShow',
          amountPaise: 120000,
          occurredAt: DateTime(2026, 11, 14),
        ),
      ],
    );

    final detail = SplitwiseGroupDetail(
      group: hub.groups.first,
      dueDate: DateTime(2026, 11, 20),
      expenses: <SplitwiseGroupExpense>[
        SplitwiseGroupExpense(
          id: 'e1',
          title: 'Electricity Bill',
          paidByName: 'Rahul',
          totalPaise: 300000,
          yourSharePaise: 150000,
          occurredAt: DateTime(2026, 11, 12),
          matchBadge: MatchBadgeType.autoMatched,
        ),
        SplitwiseGroupExpense(
          id: 'e2',
          title: 'Fibre Wi-Fi',
          paidByName: 'Aman',
          totalPaise: 120000,
          yourSharePaise: 60000,
          occurredAt: DateTime(2026, 11, 14),
          matchBadge: MatchBadgeType.needsReview,
        ),
      ],
      payablesToMembers: const <SplitwiseGroupMemberDue>[
        SplitwiseGroupMemberDue(
          memberId: 'rahul',
          memberName: 'Rahul',
          amountYouOwePaise: 150000,
          upiId: 'rahul@okaxis',
        ),
        SplitwiseGroupMemberDue(
          memberId: 'aman',
          memberName: 'Aman',
          amountYouOwePaise: 60000,
          upiId: 'aman@okicici',
        ),
      ],
    );

    return _FakeSplitwiseRepo(
      settings: SplitwiseSettingsState(
        profile: profile,
        sync: SplitwiseSyncState(lastSyncedAt: DateTime(2026, 11, 15, 9, 50)),
      ),
      hub: hub,
      detail: detail,
    );
  }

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

  group('ConnectSplitwiseScreen & SplitwiseSettingsScreen', () {
    testWidgets('ConnectSplitwise covers OAuth states & accurate permissions copy',
        (tester) async {
      final controller = _FakeAuthController(
        sequence: const <SplitwiseOAuthPhase>[
          SplitwiseOAuthPhase.tokenExchangeFailed,
        ],
      );
      await tester.pumpWidget(wrap(ConnectSplitwiseScreen(controller: controller)));
      await tester.pumpAndSettle();

      expect(find.text('Connect Splitwise'), findsOneWidget);
      expect(find.text('Transaction Details'), findsNothing);
      expect(find.textContaining('100% On-Device Privacy'), findsNothing);
      expect(find.textContaining('write access if you push'), findsOneWidget);

      await tester.tap(find.text('Authorize with Splitwise'));
      await tester.pumpAndSettle();
      expect(find.text('Token exchange failed'), findsOneWidget);
      expect(find.text('Retry Connection'), findsOneWidget);
    });

    testWidgets('SplitwiseSettings includes settle-up reminders, threshold & disconnect confirmation',
        (tester) async {
      final repo = buildSampleRepo();
      await tester.pumpWidget(
        wrap(SplitwiseSettingsScreen(repository: repo, clock: fakeClock)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Splitwise Settings'), findsOneWidget);
      expect(find.text('Account Settings'), findsNothing);
      expect(find.text('Ananya Verma'), findsOneWidget);
      expect(find.text('ananya@example.com'), findsOneWidget);
      expect(find.text('Settle-up reminders'), findsOneWidget);
      expect(find.text('Prevent duplicate counting'), findsOneWidget);

      await tester.ensureVisible(find.text('3 days before'));
      await tester.tap(find.text('3 days before'));
      await tester.pumpAndSettle();
      expect(repo.settings.reminderLeadDays, 3);

      await tester.tap(find.text('Disconnect Splitwise Account'));
      await tester.pumpAndSettle();
      expect(find.text('Disconnect Splitwise?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
      await tester.pumpAndSettle();
      expect(repo.disconnected, isTrue);
    });
  });

  group('SplitwiseHubScreen & SplitwiseGroupDetailScreen', () {
    testWidgets(
        'Friends tab computes real owe-you counts, Matched tab uses Counted label & manual SMS link picker',
        (tester) async {
      final repo = buildSampleRepo();
      String? settleTarget;
      await tester.pumpWidget(
        wrap(
          SplitwiseHubScreen(
            repository: repo,
            dedupRepository: repo,
            clock: fakeClock,
            initialTab: 1,
            onOpenSettleUp: (id) => settleTarget = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // SF-1: 2 friends owe you (> 0)
      expect(find.text('2 friends owe you'), findsOneWidget);
      // Matched tab -> check label & Counted: ₹600
      expect(find.text('Matched (2)'), findsOneWidget);
      expect(find.text('Dedup (2)'), findsNothing);

      await tester.tap(find.text('Send nudge').first);
      await tester.pumpAndSettle();
      expect(repo.nudged, <String>['f1']);
      ScaffoldMessenger.of(tester.element(find.byType(SplitwiseHubScreen)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.tap(find.text(Phase3Strings.settleUp).last);
      await tester.pumpAndSettle();
      expect(settleTarget, 'f3');

      // Switch to Matched tab
      await tester.tap(find.text('Matched (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Counted: ₹600'), findsOneWidget);
      expect(find.text('-₹600'), findsNothing);

      await tester.ensureVisible(find.text('Confirm match'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm match'));
      await tester.pumpAndSettle();
      expect(repo.confirmedMatches, <String>['m2']);

      // Manual SMS Link Picker
      await tester.tap(find.text('Link Bank SMS Manually'));
      await tester.pumpAndSettle();
      expect(find.text('Link Bank SMS to Splitwise'), findsOneWidget);
      await tester.tap(find.text('Confirm Manual Link'));
      await tester.pumpAndSettle();
      expect(repo.manualLinks, <(String, String)>[('m1', 'sms_bms')]);
    });

    testWidgets(
        'SplitwiseGroupDetailScreen uses Breakdown label, filter sheet & per-person UPI settlement sheet',
        (tester) async {
      final repo = buildSampleRepo();
      String? chosenMember;
      await tester.pumpWidget(
        wrap(
          SplitwiseGroupDetailScreen(
            groupId: 'g1',
            repository: repo,
            clock: fakeClock,
            onSettleMember: (m) => chosenMember = m,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Breakdown · Nov 2026'), findsOneWidget);
      expect(find.textContaining('Breakup'), findsNothing);

      // Filter to Needs review
      await tester.tap(find.byTooltip('Filter expenses'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          Phase3RadioRow<SplitwiseGroupFilter>,
          Phase3Strings.needsReview,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fibre Wi-Fi'), findsOneWidget);
      expect(find.text('Electricity Bill'), findsNothing);

      // GD-5: Multi-person settlement chooser
      await tester.tap(find.textContaining('Select member'));
      await tester.pumpAndSettle();
      expect(find.text('Settle per person via UPI'), findsOneWidget);
      await tester.tap(find.text('Aman'));
      await tester.pumpAndSettle();
      expect(chosenMember, 'aman');
    });
  });

  group('Group 3 layout & accessibility matrix', () {
    for (final width in <double>[320, 360, 412]) {
      for (final scale in <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'Splitwise Matched tab sticky bar never hides last item at ${width}dp & ${scale}x',
          (tester) async {
            final repo = buildSampleRepo();
            await tester.pumpWidget(
              wrap(
                SplitwiseHubScreen(
                  repository: repo,
                  dedupRepository: repo,
                  clock: fakeClock,
                  initialTab: 2,
                ),
                width: width,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final scrollable = find.byType(Scrollable).first;
            await tester.scrollUntilVisible(
              find.text('BookMyShow Tickets'),
              120,
              scrollable: scrollable,
            );
            await tester.pumpAndSettle();

            final lastRect = tester.getRect(find.text('BookMyShow Tickets'));
            final stickyRect = tester.getRect(find.byType(StickyBottomBar));
            expect(lastRect.bottom, lessThanOrEqualTo(stickyRect.top));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'Group 3 Splitwise screens pass Android a11y guidelines in ${brightness.name}',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final repo = buildSampleRepo();
            await tester.pumpWidget(
              wrap(
                SplitwiseHubScreen(
                  repository: repo,
                  dedupRepository: repo,
                  clock: fakeClock,
                ),
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            await tester.pumpWidget(
              wrap(
                SplitwiseGroupDetailScreen(
                  groupId: 'g1',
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
          } finally {
            handle.dispose();
          }
        },
      );
    }
  });
}
