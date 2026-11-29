import 'dart:async';

import 'package:finsight/features/phase3/core/phase3_formatters.dart';
import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/core/phase3_widgets.dart';
import 'package:finsight/features/phase3/forecast/add_scheduled_outflow_screen.dart';
import 'package:finsight/features/phase3/forecast/forecast_contracts.dart';
import 'package:finsight/features/phase3/forecast/upcoming_forecast_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeForecastRepository implements ForecastRepository {
  ForecastSnapshot snapshot;
  bool shouldThrowOnLoad = false;
  final List<ScheduledOutflow> savedOutflows = <ScheduledOutflow>[];
  final List<String> paidIds = <String>[];
  final List<String> skippedIds = <String>[];
  final List<String> deletedIds = <String>[];
  Completer<ForecastSnapshot>? pendingLoad;

  _FakeForecastRepository(this.snapshot);

  @override
  Future<ForecastSnapshot> loadSnapshot() async {
    if (pendingLoad != null) {
      return pendingLoad!.future;
    }
    if (shouldThrowOnLoad) {
      throw StateError('Network timeout');
    }
    return snapshot;
  }

  @override
  Future<void> saveOutflow(ScheduledOutflow outflow) async {
    savedOutflows.add(outflow);
    final list = List<ScheduledOutflow>.from(snapshot.outflows);
    final idx = list.indexWhere((o) => o.id == outflow.id);
    if (idx >= 0) {
      list[idx] = outflow;
    } else {
      list.add(outflow);
    }
    snapshot = ForecastSnapshot(
      currentBalancePaise: snapshot.currentBalancePaise,
      safeHeadroomPaise: snapshot.safeHeadroomPaise,
      upcomingTotalPaise: list.fold<int>(0, (sum, o) => sum + o.amountPaise),
      asOf: snapshot.asOf,
      syncLabel: snapshot.syncLabel,
      isOffline: snapshot.isOffline,
      isStale: snapshot.isStale,
      outflows: list,
    );
  }

  @override
  Future<void> markPaid(String id) async {
    paidIds.add(id);
    snapshot = ForecastSnapshot(
      currentBalancePaise: snapshot.currentBalancePaise,
      safeHeadroomPaise: snapshot.safeHeadroomPaise,
      upcomingTotalPaise: snapshot.upcomingTotalPaise,
      asOf: snapshot.asOf,
      syncLabel: snapshot.syncLabel,
      outflows: snapshot.outflows
          .map(
            (o) => o.id == id ? o.copyWith(status: OutflowStatus.paid) : o,
          )
          .toList(),
    );
  }

  @override
  Future<void> skipCycle(String id) async {
    skippedIds.add(id);
    snapshot = ForecastSnapshot(
      currentBalancePaise: snapshot.currentBalancePaise,
      safeHeadroomPaise: snapshot.safeHeadroomPaise,
      upcomingTotalPaise: snapshot.upcomingTotalPaise,
      asOf: snapshot.asOf,
      syncLabel: snapshot.syncLabel,
      outflows: snapshot.outflows
          .map(
            (o) => o.id == id ? o.copyWith(status: OutflowStatus.skipped) : o,
          )
          .toList(),
    );
  }

  @override
  Future<void> deleteOutflow(String id) async {
    deletedIds.add(id);
    snapshot = ForecastSnapshot(
      currentBalancePaise: snapshot.currentBalancePaise,
      safeHeadroomPaise: snapshot.safeHeadroomPaise,
      upcomingTotalPaise: snapshot.upcomingTotalPaise,
      asOf: snapshot.asOf,
      syncLabel: snapshot.syncLabel,
      outflows: snapshot.outflows.where((o) => o.id != id).toList(),
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final now = DateTime(2026, 11, 15, 10, 0);
  DateTime fakeClock() => now;

  ForecastSnapshot buildSampleSnapshot({
    bool offline = false,
    bool stale = false,
    bool empty = false,
  }) {
    final outflows = empty
        ? const <ScheduledOutflow>[]
        : <ScheduledOutflow>[
            ScheduledOutflow(
              id: 'o1',
              title: 'Apartment Rent',
              category: 'Housing',
              amountPaise: 1400000,
              dueDate: DateTime(2026, 11, 20),
              billingDay: 20,
              frequency: OutflowFrequency.monthly,
              paymentMode: OutflowPaymentMode.autoDebit,
            ),
            ScheduledOutflow(
              id: 'o2',
              title: 'Flat Splitwise Dues',
              category: 'Shared Bills',
              amountPaise: 210000,
              dueDate: DateTime(2026, 11, 18),
              billingDay: 18,
              frequency: OutflowFrequency.monthly,
              paymentMode: OutflowPaymentMode.splitwise,
              isSplitwiseOrigin: true,
            ),
            ScheduledOutflow(
              id: 'o3',
              title: 'Broadband Overdue',
              category: 'Utilities',
              amountPaise: 64900,
              dueDate: DateTime(2026, 11, 12),
              billingDay: 12,
              frequency: OutflowFrequency.monthly,
              paymentMode: OutflowPaymentMode.manualUpi,
              status: OutflowStatus.overdue,
            ),
          ];

    return ForecastSnapshot(
      currentBalancePaise: 5200000,
      safeHeadroomPaise: 2450000,
      upcomingTotalPaise: 1674900,
      asOf: DateTime(2026, 11, 15, 9, 30),
      syncLabel: 'Local schedule · Synced 5m ago',
      isOffline: offline,
      isStale: stale,
      outflows: outflows,
    );
  }

  Widget wrapScreen(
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
        child: SizedBox(width: width, height: 600, child: child),
      ),
    );
  }

  group('UpcomingForecastScreen', () {
    testWidgets('shows loading skeleton while loading and recovers after error',
        (tester) async {
      final repo = _FakeForecastRepository(buildSampleSnapshot());
      repo.pendingLoad = Completer<ForecastSnapshot>();

      await tester.pumpWidget(
        wrapScreen(
          UpcomingForecastScreen(repository: repo, clock: fakeClock),
        ),
      );
      await tester.pump();
      expect(find.byType(Phase3LoadingSkeleton), findsOneWidget);

      repo.pendingLoad!.completeError(StateError('Failed fetch'));
      await tester.pumpAndSettle();
      expect(find.byType(Phase3ErrorState), findsOneWidget);

      repo.pendingLoad = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Apartment Rent'), findsOneWidget);
    });

    testWidgets(
        'renders offline/stale banners, numeric safe headroom chip, neutral Splitwise styling, and empty state',
        (tester) async {
      final repo = _FakeForecastRepository(
        buildSampleSnapshot(offline: true, stale: true),
      );

      await tester.pumpWidget(
        wrapScreen(
          UpcomingForecastScreen(repository: repo, clock: fakeClock),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Safe headroom: ₹24,500'), findsOneWidget);
      expect(find.text('Local schedule · Synced 5m ago'), findsOneWidget);
      expect(find.byType(Phase3OfflineBanner), findsOneWidget);
      expect(find.byType(Phase3StaleBanner), findsOneWidget);

      // UF-1: regular bill and Splitwise bill use identical neutral textPrimary color
      final rentText = tester.widget<Text>(
        find.text('${MoneyFormatter.minusSign}₹14,000'),
      );
      final splitwiseText = tester.widget<Text>(
        find.text('${MoneyFormatter.minusSign}₹2,100'),
      );
      final overdueText = tester.widget<Text>(
        find.text('${MoneyFormatter.minusSign}₹649'),
      );
      expect(splitwiseText.style?.color, equals(rentText.style?.color));
      expect(overdueText.style?.color, isNot(equals(rentText.style?.color)));

      // Empty state check
      repo.snapshot = buildSampleSnapshot(empty: true);
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('No scheduled outflows yet'), findsOneWidget);
    });

    testWidgets(
        'opens outflow detail sheet via tap and supports mark paid, skip, delete & deep-link',
        (tester) async {
      final repo = _FakeForecastRepository(buildSampleSnapshot());

      await tester.pumpWidget(
        wrapScreen(
          UpcomingForecastScreen(
            repository: repo,
            clock: fakeClock,
            initialOutflowId: 'o1',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Deep link auto-opened sheet for o1
      expect(find.text('Mark paid'), findsOneWidget);
      expect(find.text('Skip this cycle'), findsOneWidget);
      expect(find.text('In 5 days, 20 November 2026'), findsOneWidget);

      await tester.tap(find.text('Mark paid'));
      await tester.pumpAndSettle();
      expect(repo.paidIds, <String>['o1']);

      // Tap o2 row to skip cycle
      await tester.tap(find.text('Flat Splitwise Dues'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip this cycle'));
      await tester.pumpAndSettle();
      expect(repo.skippedIds, <String>['o2']);

      // Delete o3 with confirmation dialog
      await tester.ensureVisible(find.text('Broadband Overdue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Broadband Overdue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete scheduled outflow?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(repo.deletedIds, <String>['o3']);
    });
  });

  group('AddScheduledOutflowScreen', () {
    testWidgets(
        'updates live hero preview, separates billing controls and toggles, validates, saves & prompts on dirty back',
        (tester) async {
      final repo = _FakeForecastRepository(buildSampleSnapshot());

      await tester.pumpWidget(
        wrapScreen(
          AddScheduledOutflowScreen(repository: repo, clock: fakeClock),
        ),
      );
      await tester.pumpAndSettle();

      // AO-1 / AO-6: No avatar in AppBar, no Cancel and return link
      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.textContaining('Cancel and return'), findsNothing);
      expect(find.textContaining('prior to the'), findsNothing);

      // Submit empty -> validation message
      await tester.tap(find.text('Save Scheduled Outflow'));
      await tester.pumpAndSettle();
      expect(find.text('Enter an outflow name'), findsOneWidget);

      // Enter values -> live preview updates
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Outflow name'),
        'Health Insurance',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount (₹)'),
        '3200',
      );
      await tester.pumpAndSettle();

      expect(find.text('₹3,200 / mo'), findsOneWidget);
      expect(find.text('Due reminder'), findsOneWidget);
      expect(find.text('Auto-match bank SMS'), findsOneWidget);

      // Independent toggle check
      await tester.ensureVisible(find.text('Auto-match bank SMS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto-match bank SMS'));
      await tester.pumpAndSettle();

      // Test back confirmation when dirty
      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      // Switch frequency & save
      await tester.ensureVisible(find.text('Quarterly'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quarterly'));
      await tester.pumpAndSettle();
      expect(find.text('₹3,200 / qtr'), findsOneWidget);

      await tester.tap(find.text('Save Scheduled Outflow'));
      await tester.pumpAndSettle();
      expect(repo.savedOutflows.length, 1);
      expect(repo.savedOutflows.first.title, 'Health Insurance');
      expect(repo.savedOutflows.first.amountPaise, 320000);
      expect(repo.savedOutflows.first.frequency, OutflowFrequency.quarterly);
      expect(repo.savedOutflows.first.autoMatchSms, isFalse);
      expect(repo.savedOutflows.first.reminderEnabled, isTrue);
    });
  });

  group('Group 1 layout & accessibility matrix', () {
    for (final width in <double>[320, 360, 412]) {
      for (final scale in <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'UpcomingForecast sticky bar never overlaps last item at ${width}dp & ${scale}x',
          (tester) async {
            final repo = _FakeForecastRepository(buildSampleSnapshot());
            await tester.pumpWidget(
              wrapScreen(
                UpcomingForecastScreen(repository: repo, clock: fakeClock),
                width: width,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final scrollable = find.byType(Scrollable).first;
            await tester.scrollUntilVisible(
              find.text('Broadband Overdue'),
              120,
              scrollable: scrollable,
            );
            await tester.pumpAndSettle();

            final lastRect = tester.getRect(find.text('Broadband Overdue'));
            final stickyRect = tester.getRect(find.byType(StickyBottomBar));
            expect(lastRect.bottom, lessThanOrEqualTo(stickyRect.top));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'Forecast & AddOutflow pass Android tap target, label, and contrast in ${brightness.name}',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final repo = _FakeForecastRepository(buildSampleSnapshot());
            await tester.pumpWidget(
              wrapScreen(
                UpcomingForecastScreen(repository: repo, clock: fakeClock),
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();

            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            await tester.pumpWidget(
              wrapScreen(
                AddScheduledOutflowScreen(repository: repo, clock: fakeClock),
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
