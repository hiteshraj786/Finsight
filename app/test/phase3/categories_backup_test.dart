import 'package:finsight/data/models/category_definition.dart';
import 'package:finsight/features/categories/manage_categories_screen.dart';
import 'package:finsight/features/phase3/backup/backup_restore_contracts.dart';
import 'package:finsight/features/phase3/backup/backup_restore_screen.dart';
import 'package:finsight/features/phase3/core/phase3_strings.dart';
import 'package:finsight/features/phase3/core/phase3_theme.dart';
import 'package:finsight/features/phase3/core/phase3_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeCategoryDelegate extends ChangeNotifier
    implements CategoryManageDelegate {
  List<CategoryDefinition> _items;
  final List<(String, String)> merges = <(String, String)>[];
  final List<String> deletedNames = <String>[];
  final List<String> addedNames = <String>[];

  _FakeCategoryDelegate(this._items);

  @override
  Listenable get listenable => this;

  @override
  List<CategoryDefinition> get all => List<CategoryDefinition>.unmodifiable(_items);

  @override
  Future<void> add({
    required String name,
    required String iconKey,
    required String keywords,
  }) async {
    addedNames.add(name.trim());
    _items = <CategoryDefinition>[
      ..._items,
      CategoryDefinition(
        id: _items.length + 10,
        name: name.trim(),
        iconKey: iconKey,
        keywords: CategoryDefinition.parseKeywords(keywords),
      ),
    ];
    notifyListeners();
  }

  @override
  Future<void> delete(CategoryDefinition existing) async {
    deletedNames.add(existing.name);
    _items = _items.where((c) => c.name != existing.name).toList();
    notifyListeners();
  }

  @override
  Future<void> mergeCategories(
    CategoryDefinition source,
    CategoryDefinition target,
  ) async {
    merges.add((source.name, target.name));
    final mergedKw = <String>{...target.keywords, ...source.keywords}.toList();
    _items = _items
        .where((c) => c.name != source.name)
        .map(
          (c) => c.name == target.name
              ? CategoryDefinition(
                  id: c.id,
                  name: c.name,
                  iconKey: c.iconKey,
                  keywords: mergedKw,
                  isCustom: c.isCustom,
                )
              : c,
        )
        .toList();
    notifyListeners();
  }

  @override
  Future<int> restoreBuiltIns() async => 0;

  @override
  Future<void> update(
    CategoryDefinition existing, {
    required String name,
    required String iconKey,
    required String keywords,
  }) async {
    _items = _items
        .map(
          (c) => c.name == existing.name
              ? CategoryDefinition(
                  id: c.id,
                  name: name.trim(),
                  iconKey: iconKey,
                  keywords: CategoryDefinition.parseKeywords(keywords),
                  isCustom: c.isCustom,
                )
              : c,
        )
        .toList();
    notifyListeners();
  }
}

class _FakeBackupController implements BackupRestoreController {
  BackupMetadataSnapshot snapshot;
  bool csvExported = false;
  String? lastExportPassphrase;
  (String, RestoreMode)? lastRestore;

  _FakeBackupController(this.snapshot);

  @override
  Future<String> exportCsvStatement() async {
    csvExported = true;
    return 'Exported CSV cleanly';
  }

  @override
  Future<BackupMetadataSnapshot> exportEncryptedBackup({
    required String passphrase,
  }) async {
    lastExportPassphrase = passphrase;
    snapshot = BackupMetadataSnapshot(
      lastBackupAt: DateTime(2026, 11, 15, 10, 0),
      lastBackupSizeBytes: 2516582,
      transactionCount: snapshot.transactionCount,
      categoryCount: snapshot.categoryCount,
      ruleCount: snapshot.ruleCount,
      statusMessage: 'Encrypted backup saved',
    );
    return snapshot;
  }

  @override
  Future<BackupMetadataSnapshot> loadMetadata() async => snapshot;

  @override
  Future<BackupMetadataSnapshot> restoreFromBackup({
    required String passphrase,
    required RestoreMode mode,
  }) async {
    lastRestore = (passphrase, mode);
    snapshot = BackupMetadataSnapshot(
      lastBackupAt: snapshot.lastBackupAt,
      lastBackupSizeBytes: snapshot.lastBackupSizeBytes,
      transactionCount: snapshot.transactionCount,
      categoryCount: snapshot.categoryCount,
      ruleCount: snapshot.ruleCount,
      statusMessage: 'Restore (${mode.name}) complete',
    );
    return snapshot;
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

  List<CategoryDefinition> sampleCategories() => const <CategoryDefinition>[
        CategoryDefinition(
          id: 1,
          name: 'Food & Dining',
          iconKey: 'restaurant',
          keywords: <String>['swiggy', 'zomato'],
          isCustom: true,
        ),
        CategoryDefinition(
          id: 2,
          name: 'Cafe Snacks',
          iconKey: 'shopping_bag',
          keywords: <String>['starbucks'],
          isCustom: true,
        ),
        CategoryDefinition(
          id: 3,
          name: 'Uncategorized',
          iconKey: 'help',
          keywords: <String>[],
          isCustom: false,
        ),
      ];

  group('ManageCategoriesScreen', () {
    testWidgets(
        'renders computed metrics, All/Custom/Default tabs, color picker, merge & archive overflow actions',
        (tester) async {
      final delegate = _FakeCategoryDelegate(sampleCategories());
      await tester.pumpWidget(
        wrap(ManageCategoriesScreen(delegate: delegate)),
      );
      await tester.pumpAndSettle();

      expect(find.text('3 Active Categories'), findsOneWidget);
      expect(
        find.text('3 merchant keyword rules across 2 custom categories'),
        findsOneWidget,
      );
      expect(find.text('98%'), findsNothing);

      // Tabs: Custom shows 2 custom categories, hides Uncategorized
      await tester.tap(find.text('Custom (2)'));
      await tester.pumpAndSettle();
      expect(find.text('Uncategorized'), findsNothing);

      await tester.tap(find.text('All (3)'));
      await tester.pumpAndSettle();
      expect(find.text('Uncategorized'), findsOneWidget);

      // Overflow Menu -> Merge Cafe Snacks into Food & Dining
      final overflowButtons = find.byTooltip(Phase3Strings.moreActionsTooltip);
      // index 0 = Food & Dining, index 1 = Cafe Snacks
      await tester.ensureVisible(overflowButtons.at(1));
      await tester.tap(overflowButtons.at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Merge into...'));
      await tester.pumpAndSettle();
      expect(find.text('Merge "Cafe Snacks" into'), findsOneWidget);
      await tester.tap(find.text('Confirm Merge into Food & Dining'));
      await tester.pumpAndSettle();
      expect(delegate.merges, <(String, String)>[
        ('Cafe Snacks', 'Food & Dining'),
      ]);

      // Overflow Menu -> Archive Food & Dining
      await tester.tap(overflowButtons.at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Archive "Food & Dining"?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
      await tester.pumpAndSettle();
      expect(delegate.deletedNames, <String>['Food & Dining']);

      // Open New Category sheet & pick accent color + save
      await tester.tap(find.text('New Category'));
      await tester.pumpAndSettle();
      expect(find.text('Accent color'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Emerald color'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Subscriptions',
      );
      await tester.ensureVisible(find.text('Create category'));
      await tester.tap(find.text('Create category'));
      await tester.pumpAndSettle();
      expect(delegate.addedNames, <String>['Subscriptions']);
    });
  });

  group('BackupRestoreScreen', () {
    testWidgets(
        'excludes PDF cleanly, exports CSV, checks passphrase strength & supports merge/replace restore',
        (tester) async {
      final ctrl = _FakeBackupController(
        BackupMetadataSnapshot(
          lastBackupAt: DateTime(2026, 11, 14, 18, 0),
          lastBackupSizeBytes: 2516582, // ~2.4 MB
          transactionCount: 142,
          categoryCount: 12,
        ),
      );
      await tester.pumpWidget(
        wrap(BackupRestoreScreen(controller: ctrl, clock: fakeClock)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('PDF'), findsNothing);
      expect(find.text('2.4 MB'), findsOneWidget);
      expect(find.text('142 transactions · 12 categories'), findsOneWidget);
      expect(
        find.textContaining('Splitwise OAuth tokens are never stored'),
        findsOneWidget,
      );
      expect(
        find.textContaining('FLAG_SECURE'),
        findsOneWidget,
      );

      // Export CSV
      await tester.tap(find.text('Export CSV Statement'));
      await tester.pumpAndSettle();
      expect(ctrl.csvExported, isTrue);

      // Export Encrypted Backup with strong passphrase
      await tester.tap(find.text('Export Encrypted Backup'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Passphrase (min 8 chars)'),
        'MySecure#Pass2026',
      );
      await tester.pumpAndSettle();
      expect(find.text('STRONG'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Confirm passphrase'),
        'MySecure#Pass2026',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Encrypt & Export Backup'));
      await tester.tap(find.text('Encrypt & Export Backup'));
      await tester.pumpAndSettle();
      expect(ctrl.lastExportPassphrase, 'MySecure#Pass2026');

      // Restore flow with Replace mode
      await tester.ensureVisible(find.text('Restore from Backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore from Backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Replace existing local data'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Backup passphrase'),
        'MySecure#Pass2026',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      expect(ctrl.lastRestore, ('MySecure#Pass2026', RestoreMode.replace));
    });
  });

  group('Group 5 layout & accessibility matrix', () {
    for (final width in <double>[320, 360, 412]) {
      for (final scale in <double>[1.0, 1.3, 2.0]) {
        testWidgets(
          'BackupRestore sticky bar never obscures notices at ${width}dp & ${scale}x',
          (tester) async {
            final ctrl = _FakeBackupController(
              const BackupMetadataSnapshot(
                transactionCount: 10,
                categoryCount: 4,
              ),
            );
            await tester.pumpWidget(
              wrap(
                BackupRestoreScreen(controller: ctrl, clock: fakeClock),
                width: width,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();

            final scrollable = find.byType(Scrollable).first;
            final scrollableState = tester.state<ScrollableState>(scrollable);
            scrollableState.position.jumpTo(
              scrollableState.position.maxScrollExtent,
            );
            await tester.pumpAndSettle();

            final lastRect = tester.getRect(
              find.textContaining('Splitwise OAuth tokens'),
            );
            final stickyRect = tester.getRect(find.byType(StickyBottomBar));
            expect(lastRect.bottom, lessThanOrEqualTo(stickyRect.top));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
      testWidgets(
        'ManageCategories & BackupRestore pass Android a11y guidelines in ${brightness.name}',
        (tester) async {
          final handle = tester.ensureSemantics();
          try {
            final delegate = _FakeCategoryDelegate(sampleCategories());
            await tester.pumpWidget(
              wrap(
                ManageCategoriesScreen(delegate: delegate),
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
            await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            final ctrl = _FakeBackupController(
              BackupMetadataSnapshot(
                lastBackupAt: DateTime(2026, 11, 14),
                lastBackupSizeBytes: 102400,
                transactionCount: 50,
                categoryCount: 8,
              ),
            );
            await tester.pumpWidget(
              wrap(
                BackupRestoreScreen(controller: ctrl, clock: fakeClock),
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
