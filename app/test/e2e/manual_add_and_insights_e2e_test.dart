import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/presentation/screens/budget_form_screen.dart';
import 'package:finsight/features/insights/presentation/screens/savings_goals_screen.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/presentation/screens/manual_add_sheet.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository txRepo;
  late DriftInsightsRepository insightsRepo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    txRepo = TransactionRepository(db: db);
    insightsRepo = DriftInsightsRepository(database: db, accountsLoader: () async => []);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('ManualAddSheet validates amount and saves confirmed user transaction', (tester) async {
    var savedCalled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManualAddSheet(
            repository: txRepo,
            onSaved: () => savedCalled = true,
          ),
        ),
      ),
    );

    // Invalid empty/zero submission rejected
    await tester.ensureVisible(find.text('Save Transaction'));
    await tester.tap(find.text('Save Transaction'));
    await tester.pump();
    expect(find.text('Please enter a valid amount'), findsOneWidget);
    expect(savedCalled, isFalse);

    // Valid transaction saved
    await tester.enterText(find.byType(TextField).at(0), '450.50');
    await tester.enterText(find.byType(TextField).at(1), 'Blue Tokai');
    await tester.ensureVisible(find.text('Save Transaction'));
    await tester.tap(find.text('Save Transaction'));
    await tester.pumpAndSettle();

    expect(savedCalled, isTrue);
    final rows = await txRepo.getAll();
    expect(rows, hasLength(1));
    expect(rows.single.amountPaise, 45050);
    expect(rows.single.party, 'Blue Tokai');
    expect(rows.single.status, TransactionStatus.confirmed);
    expect(rows.single.categorySource, 'user');
  });

  testWidgets('BudgetFormScreen validates zero limit and persists valid budget', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BudgetFormScreen(repository: insightsRepo),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Clear amount -> invalid
    await tester.enterText(find.byType(TextField).first, '0');
    await tester.ensureVisible(find.text('Save budget'));
    await tester.tap(find.text('Save budget'));
    await tester.pump();
    expect(await insightsRepo.getBudgets(), isEmpty);
    // Allow validation SnackBar to dismiss before tapping Save budget again.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Set 5000 and save
    await tester.enterText(find.byType(TextField).first, '5000');
    await tester.ensureVisible(find.text('Save budget'));
    await tester.tap(find.text('Save budget'));
    await tester.pumpAndSettle();

    final budgets = await insightsRepo.getBudgets();
    expect(budgets, hasLength(1));
    expect(budgets.single.limitAmountPaise, 500000);
  });

  testWidgets('SavingsGoalsScreen rejects negative saved amounts and adds valid goal', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: SavingsGoalsScreen(repository: insightsRepo)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'Emergency');
    await tester.enterText(find.byType(TextField).at(1), '10000');
    await tester.enterText(find.byType(TextField).at(2), '-500');
    await tester.tap(find.text('Save goal'));
    await tester.pump();
    expect(await insightsRepo.getSavingsGoals(), isEmpty);

    await tester.enterText(find.byType(TextField).at(2), '2000');
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();

    final goals = await insightsRepo.getSavingsGoals();
    expect(goals, hasLength(1));
    expect(goals.single.name, 'Emergency');
    expect(goals.single.savedAmountPaise, 200000);
  });
}
