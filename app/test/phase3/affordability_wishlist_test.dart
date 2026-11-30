import 'package:finsight/features/phase3/affordability/affordability_check_screen.dart';
import 'package:finsight/features/phase3/affordability/affordability_contracts.dart';
import 'package:finsight/features/phase3/core/phase3_strings.dart';
import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/core/phase3_widgets.dart';
import 'package:finsight/features/phase3/wishlist/add_wishlist_item_screen.dart';
import 'package:finsight/features/phase3/wishlist/wishlist_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeAffordabilityRepo implements AffordabilityRepository {
  AffordabilityVerdict verdict;
  int reservePaise = 1000000;
  int? overrideBalancePaise;
  int lastPricePaise = 1299900;
  String lastTitle = 'Mechanical Keyboard';

  _FakeAffordabilityRepo({this.verdict = AffordabilityVerdict.safe});

  @override
  Future<AffordabilityAssessment> evaluate({
    String? itemId,
    String? itemTitle,
    int? itemPricePaise,
  }) async {
    if (itemTitle != null) lastTitle = itemTitle;
    if (itemPricePaise != null) lastPricePaise = itemPricePaise;
    final left = switch (verdict) {
      AffordabilityVerdict.safe => 2100100,
      AffordabilityVerdict.caution => 240000,
      AffordabilityVerdict.blocked => -650000,
    };
    return AffordabilityAssessment(
      itemId: itemId,
      itemTitle: lastTitle,
      itemPricePaise: lastPricePaise,
      currentBalancePaise: 5200000,
      balanceAsOf: DateTime(2026, 11, 15, 9, 0),
      manualBalanceOverridePaise: overrideBalancePaise,
      savingsReservePaise: reservePaise,
      upcomingBillsPaise: 1400000,
      splitwiseDuesPaise: 210000,
      leftAfterPurchasePaise: left,
      verdict: verdict,
      reasoning: switch (verdict) {
        AffordabilityVerdict.safe =>
          'Comfortably within headroom for upcoming commitments',
        AffordabilityVerdict.caution =>
          'Leaves thin headroom above your savings reserve',
        AffordabilityVerdict.blocked =>
          'Exceeds safe headroom due to upcoming obligations',
      },
      billsBreakdown: <AffordabilityBreakdownItem>[
        AffordabilityBreakdownItem(
          id: 'b1',
          title: 'Apartment Rent',
          amountPaise: 1400000,
          dueDate: DateTime(2026, 11, 20),
          isBlocking: verdict == AffordabilityVerdict.blocked,
        ),
      ],
      splitwiseBreakdown: const <AffordabilityBreakdownItem>[
        AffordabilityBreakdownItem(
          id: 's1',
          title: 'Flat 402 Shared Bills',
          amountPaise: 210000,
        ),
      ],
      blockingObligations: verdict == AffordabilityVerdict.blocked
          ? <AffordabilityBreakdownItem>[
              AffordabilityBreakdownItem(
                id: 'b1',
                title: 'Apartment Rent',
                amountPaise: 1400000,
                dueDate: DateTime(2026, 11, 20),
                isBlocking: true,
              ),
            ]
          : const <AffordabilityBreakdownItem>[],
      targetAlertDate: verdict == AffordabilityVerdict.caution
          ? DateTime(2026, 11, 25)
          : null,
      emiMonthlyPaise:
          verdict == AffordabilityVerdict.blocked ? 433300 : null,
      salaryDate: verdict == AffordabilityVerdict.blocked
          ? DateTime(2026, 12, 1)
          : null,
    );
  }

  @override
  Future<void> setManualBalanceOverride(int? overrideBalancePaise) async {
    this.overrideBalancePaise = overrideBalancePaise;
  }

  @override
  Future<void> updateSavingsReserve(int savingsReservePaise) async {
    reservePaise = savingsReservePaise;
  }
}

class _FakeWishlistRepo implements WishlistRepository {
  List<WishlistItem> items;
  int headroomPaise;
  final List<WishlistItem> saved = <WishlistItem>[];
  final List<String> purchasedIds = <String>[];
  final List<String> deletedIds = <String>[];

  _FakeWishlistRepo({
    required this.items,
    this.headroomPaise = 2000000,
  });

  @override
  Future<void> deleteItem(String id) async {
    deletedIds.add(id);
    items = items.where((i) => i.id != id).toList();
  }

  @override
  Future<WishlistSnapshot> loadSnapshot() async {
    return WishlistSnapshot(
      safeHeadroomPaise: headroomPaise,
      asOf: DateTime(2026, 11, 15, 9, 0),
      items: items,
    );
  }

  @override
  Future<void> markPurchased(String id) async {
    purchasedIds.add(id);
    items = items
        .map((i) => i.id == id ? i.copyWith(isPurchased: true) : i)
        .toList();
  }

  @override
  Future<void> saveItem(WishlistItem item) async {
    saved.add(item);
    final next = List<WishlistItem>.from(items);
    final idx = next.indexWhere((i) => i.id == item.id);
    if (idx >= 0) {
      next[idx] = item;
    } else {
      next.add(item);
    }
    items = next;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final clockNow = DateTime(2026, 11, 15, 10, 0);
  DateTime fakeClock() => clockNow;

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
          size: Size(width, 640),
          textScaler: TextScaler.linear(textScale),
        ),
        child: SizedBox(width: width, height: 640, child: child),
      ),
    );
  }

  group('AffordabilityCheckScreen', () {
    testWidgets(
        'keeps uniform layout across all 3 verdict states, supports expandable rows, reserve edit, balance override & change item',
        (tester) async {
      final repo = _FakeAffordabilityRepo(verdict: AffordabilityVerdict.safe);
      final wishRepo = _FakeWishlistRepo(
        items: <WishlistItem>[
          WishlistItem(
            id: 'w1',
            title: 'Sony Headphones',
            pricePaise: 2499000,
            priority: WishlistPriority.high,
            targetDate: DateTime(2026, 11, 25),
          ),
        ],
      );

      // SAFE
      await tester.pumpWidget(
        wrap(
          AffordabilityCheckScreen(
            repository: repo,
            wishlistRepository: wishRepo,
            clock: fakeClock,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(Phase3Strings.verdictSafe), findsOneWidget);
      expect(find.text('MRP incl. taxes'), findsOneWidget);
      expect(find.text('Nov 2026'), findsNothing); // should derive "(Nov 2026)" cleanly with reasoning
      expect(find.textContaining('Nov 2026'), findsOneWidget);

      // Expand bills breakdown
      await tester.ensureVisible(find.text(Phase3Strings.upcomingBillsAndEmis));
      await tester.tap(find.text(Phase3Strings.upcomingBillsAndEmis));
      await tester.pumpAndSettle();
      expect(find.text('Apartment Rent'), findsOneWidget);

      // Change item using wishlist preset
      await tester.ensureVisible(find.text('Change item'));
      await tester.tap(find.text('Change item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sony Headphones'));
      await tester.pumpAndSettle();
      expect(repo.lastTitle, 'Sony Headphones');

      // CAUTION
      repo.verdict = AffordabilityVerdict.caution;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text(Phase3Strings.verdictCaution), findsOneWidget);
      expect(find.text('Save to Wishlist · Alert 25 Nov'), findsOneWidget);

      // BLOCKED
      repo.verdict = AffordabilityVerdict.blocked;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text(Phase3Strings.verdictBlocked), findsOneWidget);
      expect(find.text('Blocking obligations'), findsOneWidget);
      expect(
        find.textContaining('If the seller offers no-cost EMI'),
        findsOneWidget,
      );
      expect(find.textContaining('Wait until next income'), findsOneWidget);
    });
  });

  group('WishlistScreen & AddWishlistItemScreen', () {
    testWidgets(
        'computes live ready/total math cleanly, uses Not yet tab, and supports add/edit + remove',
        (tester) async {
      final repo = _FakeWishlistRepo(
        headroomPaise: 1500000, // ₹15,000
        items: <WishlistItem>[
          WishlistItem(
            id: 'w1',
            title: 'Keychron K2 Pro',
            pricePaise: 1299900, // ready (₹12,999 <= ₹15,000)
            priority: WishlistPriority.high,
            targetDate: DateTime(2026, 11, 20),
          ),
          WishlistItem(
            id: 'w2',
            title: 'iPad Air',
            pricePaise: 4190000, // not yet
            priority: WishlistPriority.low,
            targetDate: DateTime(2026, 12, 10),
          ),
        ],
      );

      await tester.pumpWidget(
        wrap(WishlistScreen(repository: repo, clock: fakeClock)),
      );
      await tester.pumpAndSettle();

      // Total = 12,999 + 41,900 = 54,899; Ready = 12,999
      expect(find.text('Ready to buy: ₹12,999 of ₹54,899'), findsOneWidget);
      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('Ready (1)'), findsOneWidget);
      expect(find.text('Not yet (1)'), findsOneWidget);
      expect(find.text('Wait (1)'), findsNothing);

      await tester.tap(find.text('Not yet (1)'));
      await tester.pumpAndSettle();
      expect(find.text('iPad Air'), findsOneWidget);
      expect(find.text('Keychron K2 Pro'), findsNothing);

      // Remove iPad Air via overflow menu
      await tester.tap(find.byTooltip(Phase3Strings.moreActionsTooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Remove wishlist item?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(repo.deletedIds, <String>['w2']);
    });

    testWidgets(
        'AddWishlistItemScreen has correct title, Savings reserve copy, live price preview & dirty discard guard',
        (tester) async {
      final repo = _FakeWishlistRepo(items: const <WishlistItem>[]);

      await tester.pumpWidget(
        wrap(AddWishlistItemScreen(repository: repo, clock: fakeClock)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add Wishlist Item'), findsOneWidget);
      expect(find.text('Add Expense'), findsNothing);
      expect(find.textContaining('Emergency Buffer'), findsNothing);
      expect(find.textContaining('Savings reserve'), findsOneWidget);
      expect(find.textContaining('Cancel and return'), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item name'),
        'Running Shoes',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price (₹)'),
        '6500',
      );
      await tester.pumpAndSettle();
      expect(find.text('₹6,500'), findsOneWidget);

      await tester.tap(find.byTooltip('Go back'));
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add to Wishlist'));
      await tester.pumpAndSettle();
      expect(repo.saved.length, 1);
      expect(repo.saved.first.title, 'Running Shoes');
      expect(repo.saved.first.pricePaise, 650000);
    });
  });

  group('Group 2 layout & accessibility matrix', () {
    for (final width in <double>[320, 360, 412]) {
      for (final scale in <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'Wishlist sticky bar never overlaps last card at ${width}dp & ${scale}x',
          (tester) async {
            final repo = _FakeWishlistRepo(
              headroomPaise: 1000000,
              items: <WishlistItem>[
                WishlistItem(
                  id: 'w1',
                  title: 'Item Alpha',
                  pricePaise: 500000,
                  targetDate: DateTime(2026, 11, 20),
                ),
                WishlistItem(
                  id: 'w2',
                  title: 'Item Omega',
                  pricePaise: 2500000,
                  targetDate: DateTime(2026, 12, 10),
                ),
              ],
            );

            await tester.pumpWidget(
              wrap(
                WishlistScreen(repository: repo, clock: fakeClock),
                width: width,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final scrollable = find.byType(Scrollable).first;
            await tester.scrollUntilVisible(
              find.text('Item Omega'),
              120,
              scrollable: scrollable,
            );
            await tester.pumpAndSettle();

            final lastRect = tester.getRect(find.text('Item Omega'));
            final stickyRect = tester.getRect(find.byType(StickyBottomBar));
            expect(lastRect.bottom, lessThanOrEqualTo(stickyRect.top));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'Affordability, Wishlist & AddWishlist pass Android a11y guidelines in ${brightness.name}',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final repo =
                _FakeAffordabilityRepo(verdict: AffordabilityVerdict.blocked);
            final wishRepo = _FakeWishlistRepo(
              items: <WishlistItem>[
                WishlistItem(
                  id: 'w1',
                  title: 'Keychron K2 Pro',
                  pricePaise: 1299900,
                  targetDate: DateTime(2026, 11, 20),
                ),
              ],
            );

            await tester.pumpWidget(
              wrap(
                AffordabilityCheckScreen(
                  repository: repo,
                  wishlistRepository: wishRepo,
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
                WishlistScreen(repository: wishRepo, clock: fakeClock),
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            await tester.pumpWidget(
              wrap(
                AddWishlistItemScreen(repository: wishRepo, clock: fakeClock),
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

  group('Affordability bottom sheet dismiss animation & placeholder regression', () {
    testWidgets(
      'Change item starts empty for placeholder state and Change item / Reserve / Override sheets dismiss cleanly with zero _dependents.isEmpty errors while keyboard viewInsets animate',
      (tester) async {
        final repo = _FakeAffordabilityRepo()
          ..lastTitle = 'Select an item to evaluate'
          ..lastPricePaise = 0;
        final wishRepo = _FakeWishlistRepo(items: const <WishlistItem>[]);
        final insetsNotifier = ValueNotifier<EdgeInsets>(EdgeInsets.zero);
        addTearDown(insetsNotifier.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<EdgeInsets>(
            valueListenable: insetsNotifier,
            builder: (_, insets, child) => MediaQuery(
              data: MediaQueryData(
                size: const Size(360, 720),
                viewInsets: insets,
              ),
              child: child!,
            ),
            child: MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                extensions: const <ThemeExtension<dynamic>>[
                  Phase3ThemeExtension.light,
                ],
              ),
              home: AffordabilityCheckScreen(
                repository: repo,
                wishlistRepository: wishRepo,
                clock: fakeClock,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Change item: empty input (NOT pre-filled with 'Select an item to evaluate')
        await tester.tap(find.text('Change item'));
        await tester.pumpAndSettle();
        final itemNameField = tester.widget<TextField>(
          find.widgetWithText(TextField, 'Item name'),
        );
        expect(itemNameField.controller?.text, isEmpty);

        // Simulate open soft keyboard while editing and closing while dismissing sheet
        insetsNotifier.value = const EdgeInsets.only(bottom: 240);
        await tester.pump();
        await tester.enterText(
          find.widgetWithText(TextField, 'Item name'),
          'Monitor',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Item price (₹)'),
          '18000',
        );
        await tester.tap(find.text('Evaluate Affordability'));
        insetsNotifier.value = EdgeInsets.zero;
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(repo.lastTitle, 'Monitor');
        expect(repo.lastPricePaise, 1800000);

        // 2. Balance override sheet with keyboard viewInsets animating during dismiss
        await tester.tap(find.text('Available cash balance'));
        await tester.pumpAndSettle();
        insetsNotifier.value = const EdgeInsets.only(bottom: 240);
        await tester.pump();
        await tester.tap(find.text('Use manual balance override'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Override balance (₹)'),
          '75000',
        );
        await tester.tap(find.text('Apply Balance'));
        insetsNotifier.value = EdgeInsets.zero;
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(repo.overrideBalancePaise, 7500000);

        // 3. Edit savings reserve sheet with keyboard viewInsets animating during dismiss
        await tester.ensureVisible(find.text(Phase3Strings.savingsReserve));
        await tester.tap(find.text(Phase3Strings.savingsReserve));
        await tester.pumpAndSettle();
        insetsNotifier.value = const EdgeInsets.only(bottom: 240);
        await tester.pump();
        await tester.enterText(
          find.widgetWithText(TextField, '${Phase3Strings.savingsReserve} (₹)'),
          '15000',
        );
        await tester.tap(find.text('Update Savings Reserve'));
        insetsNotifier.value = EdgeInsets.zero;
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(repo.reservePaise, 1500000);
      },
    );
  });
}
