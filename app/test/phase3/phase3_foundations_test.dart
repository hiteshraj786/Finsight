import 'dart:async';

import 'package:finsight/core/theme/app_theme.dart';
import 'package:finsight/features/phase3/core/phase3_formatters.dart';
import 'package:finsight/features/phase3/core/phase3_strings.dart';
import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/core/phase3_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('MoneyFormatter', () {
    test('formats zero, whole rupees, and fractional paise cleanly', () {
      expect(MoneyFormatter.format(0), '₹0');
      expect(MoneyFormatter.format(12000000), '₹1,20,000');
      expect(MoneyFormatter.format(120050), '₹1,200.50');
      expect(MoneyFormatter.format(5), '₹0.05');
    });

    test('uses true Unicode minus U+2212 and optional + sign', () {
      final neg = MoneyFormatter.format(-210000);
      expect(neg, '\u2212₹2,100');
      expect(neg.startsWith('-'), isFalse);

      expect(MoneyFormatter.format(165000, showPlus: true), '+₹1,650');
      expect(MoneyFormatter.format(0, showPlus: true), '₹0');
    });

    test('handles large Indian grouped amounts and 12-digit paise safely', () {
      expect(MoneyFormatter.format(99999999900), '₹99,99,99,999');
      expect(MoneyFormatter.format(123456789012), '₹1,23,45,67,890.12');
    });

    test('formats counted shares without negative sign confusion', () {
      expect(MoneyFormatter.countedShare(60000), 'Counted: ₹600');
      expect(MoneyFormatter.countedShare(-60000), 'Counted: ₹600');
    });

    test('applies tabular figures font feature', () {
      final styled = MoneyFormatter.tabular(const TextStyle(fontSize: 16));
      expect(
        styled.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });
  });

  group('RelativeDateFormatter', () {
    test('derives due and past labels from injected clock calendar day', () {
      final formatter = RelativeDateFormatter(
        clock: () => DateTime(2026, 11, 15, 23, 55),
      );

      expect(formatter.formatDue(DateTime(2026, 11, 15, 0, 5)), 'Due today');
      expect(
        formatter.formatDue(DateTime(2026, 11, 16, 0, 1)),
        'Due tomorrow',
      );
      expect(formatter.formatDue(DateTime(2026, 11, 20)), 'In 5 days');
      expect(formatter.formatDue(DateTime(2026, 11, 12)), '3 days overdue');

      expect(formatter.formatRelativeDay(DateTime(2026, 11, 15)), 'Today');
      expect(formatter.formatRelativeDay(DateTime(2026, 11, 14)), 'Yesterday');
      expect(formatter.formatAbsolute(DateTime(2026, 11, 20)), '20 Nov');
      expect(
        formatter.formatAbsolute(DateTime(2026, 11, 20), includeYear: true),
        '20 Nov 2026',
      );
      expect(
        formatter.formatDueSemantics(DateTime(2026, 11, 20)),
        'In 5 days, 20 November 2026',
      );
      expect(formatter.formatMonthYear(DateTime(2026, 11, 1)), 'Nov 2026');
    });
  });

  group('Phase3ThemeExtension registration', () {
    test('registers light and dark extensions on AppTheme', () async {
      late ThemeData light;
      late ThemeData dark;
      await runZonedGuarded(
        () async {
          light = AppTheme.lightTheme;
          dark = AppTheme.darkTheme;
          await Future<void>.delayed(Duration.zero);
        },
        (error, stackTrace) {
          // AppTheme invokes GoogleFonts.inter*() which fires unawaited font
          // asset lookups absent in headless unit tests.
          if (!error.toString().contains('allowRuntimeFetching is false')) {
            Error.throwWithStackTrace(error, stackTrace);
          }
        },
      );
      expect(
        light.extension<Phase3ThemeExtension>(),
        same(Phase3ThemeExtension.light),
      );
      expect(
        dark.extension<Phase3ThemeExtension>(),
        same(Phase3ThemeExtension.dark),
      );
    });
  });

  group('Phase 3 shared widgets, layout, and accessibility', () {
    Widget buildTestHarness({
      required Widget child,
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
            size: Size(width, 640),
            textScaler: TextScaler.linear(textScale),
          ),
          child: SizedBox(width: width, height: 640, child: child),
        ),
      );
    }

    for (final width in <double>[320, 360, 412]) {
      for (final scale in <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'StickyBottomScaffold never covers last item at ${width}dp & ${scale}x scale',
          (tester) async {
            final lastItemKey = GlobalKey();
            final stickyBarKey = GlobalKey();
            final scrollController = ScrollController();
            addTearDown(scrollController.dispose);

            await tester.pumpWidget(
              buildTestHarness(
                width: width,
                textScale: scale,
                child: StickyBottomScaffold(
                  scrollController: scrollController,
                  appBar: const Phase3AppBar(
                    title: 'Upcoming Forecast',
                    trailingAction: IconButton(
                      onPressed: _noop,
                      tooltip: 'Settings',
                      icon: Icon(Icons.settings_outlined),
                    ),
                  ),
                  offlineBanner: const Phase3OfflineBanner(),
                  staleBanner: Phase3StaleBanner(
                    asOfLabel: 'Today, 09:00',
                    onRefresh: _noop,
                  ),
                  body: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Phase3HeroCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              Phase3Strings.safeHeadroom,
                              style: const TextStyle(
                                color: Color(0xEBFFFFFF),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              MoneyFormatter.format(4670000),
                              style: MoneyFormatter.tabular(
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            const LabeledProgressBar(
                              progress: 0.65,
                              leftLabel: 'Funded towards target',
                              rightLabel: '65%',
                              onHero: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      for (var i = 0; i < 6; i++) ...<Widget>[
                        Phase3SurfaceCard(
                          child: SettingRow(
                            title: 'Outflow item $i — Electricity & Fibre',
                            subtitle: 'In 4 days · Auto-matched',
                            trailingText: MoneyFormatter.format(-240000),
                            leadingIcon: Icons.receipt_long_rounded,
                            onTap: _noop,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Container(
                        key: lastItemKey,
                        child: Phase3SurfaceCard(
                          child: SettingRow(
                            title: 'Final Scheduled Item',
                            subtitle: 'Must stay visible above sticky bar',
                            trailingText: MoneyFormatter.format(-150000),
                            onTap: _noop,
                          ),
                        ),
                      ),
                    ],
                  ),
                  stickyBar: FilledButton(
                    key: stickyBarKey,
                    onPressed: _noop,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('Add Scheduled Outflow'),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            scrollController.jumpTo(scrollController.position.maxScrollExtent);
            await tester.pumpAndSettle();

            final lastRect = tester.getRect(find.byKey(lastItemKey));
            final stickyRect = tester.getRect(find.byKey(stickyBarKey));
            expect(lastRect.bottom, lessThanOrEqualTo(stickyRect.top));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('long copy with emoji and Devanagari wraps without overflow',
        (tester) async {
      await tester.pumpWidget(
        buildTestHarness(
          width: 320,
          textScale: 2.0,
          child: StickyBottomScaffold(
            appBar: const Phase3AppBar(
              title:
                  'Very Long AppBar Title किराया और बिजली बिल 🏠💡 For Narrow Screens',
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    Phase3StatusChip(
                      label: 'Auto-matched with SMS alert',
                      icon: Icons.check_circle_outline_rounded,
                      tone: Phase3SemanticTone.positive,
                    ),
                    Phase3ActionChipButton(
                      label: 'Confirm match for ₹2,400',
                      icon: Icons.link_rounded,
                      onPressed: _noop,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SettingRow(
                  title:
                      'Extremely Long Merchant Name फ्लैट 402 किराया और इंटरनेट बिल 🧾🔥 With Extra Copy',
                  subtitle:
                      'Updated 2 days ago · Auto-matched against HDFC SMS debit',
                  trailingText: MoneyFormatter.format(-1245050),
                  leadingIcon: Icons.home_outlined,
                  overflowItems: const <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(value: 'edit', child: Text('Edit')),
                  ],
                  onOverflowSelected: (_) {},
                  onTap: _noop,
                ),
                const SizedBox(height: 12),
                Phase3RadioRow<String>(
                  value: 'rahul',
                  groupValue: 'rahul',
                  onChanged: (_) {},
                  title: 'Rahul Sharma — फ्लैट 402 किराया 💸',
                  subtitle: 'Full balance selected for UPI settlement',
                  trailingText: MoneyFormatter.format(150000),
                ),
                const SizedBox(height: 12),
                const Phase3EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'No upcoming bills found',
                  message: 'Add recurring bills or sync Splitwise dues.',
                  actionLabel: 'Add Scheduled Outflow',
                  onAction: _noop,
                ),
                const SizedBox(height: 12),
                const Phase3ErrorState(onRetry: _noop),
                const SizedBox(height: 12),
                const Phase3LoadingSkeleton(cardCount: 2),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'passes Android tap target, labeled target, and text contrast guidelines in ${brightness.name}',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            await tester.pumpWidget(
              buildTestHarness(
                brightness: brightness,
                child: StickyBottomScaffold(
                  appBar: const Phase3AppBar(
                    title: 'Affordability Check',
                    trailingAction: IconButton(
                      onPressed: _noop,
                      tooltip: 'More options',
                      icon: Icon(Icons.tune_rounded),
                    ),
                  ),
                  body: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Phase3HeroCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Phase3StatusChip(
                              label: 'YES - SAFE',
                              icon: Icons.check_circle_rounded,
                              onHero: true,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              MoneyFormatter.format(2850000),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Left after purchase including savings reserve',
                              style: TextStyle(
                                color: Color(0xEBFFFFFF),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          Phase3StatusChip(
                            label: 'Safe headroom',
                            icon: Icons.verified_outlined,
                            tone: Phase3SemanticTone.positive,
                          ),
                          Phase3StatusChip(
                            label: 'Needs review',
                            icon: Icons.warning_amber_rounded,
                            tone: Phase3SemanticTone.caution,
                          ),
                          Phase3StatusChip(
                            label: 'Overdue bill',
                            icon: Icons.error_outline_rounded,
                            tone: Phase3SemanticTone.negative,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Phase3ActionChipButton(
                        label: 'Change item',
                        icon: Icons.swap_horiz_rounded,
                        onPressed: _noop,
                      ),
                      const SizedBox(height: 12),
                      Phase3RadioRow<int>(
                        value: 1,
                        groupValue: 1,
                        onChanged: (_) {},
                        title: 'Full amount via UPI',
                        trailingText: MoneyFormatter.format(150000),
                      ),
                    ],
                  ),
                  stickyBar: FilledButton(
                    onPressed: _noop,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('Save to Wishlist'),
                  ),
                ),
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

void _noop() {}
