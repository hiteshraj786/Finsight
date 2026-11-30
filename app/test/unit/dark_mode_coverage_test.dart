import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:finsight/core/theme/app_theme.dart';
import 'package:finsight/features/auth/screens/email_sent_screen.dart';
import 'package:finsight/features/auth/screens/forgot_password_screen.dart';
import 'package:finsight/features/auth/screens/login_screen.dart';
import 'package:finsight/features/auth/screens/reset_password_screen.dart';
import 'package:finsight/features/auth/screens/sign_up_screen.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/data/insights_repository_provider.dart';
import 'package:finsight/features/insights/presentation/screens/alerts_screen.dart';
import 'package:finsight/features/insights/presentation/screens/budget_form_screen.dart';
import 'package:finsight/features/insights/presentation/screens/budgets_screen.dart';
import 'package:finsight/features/insights/presentation/screens/cashflow_screen.dart';
import 'package:finsight/features/insights/presentation/screens/category_analytics_screen.dart';
import 'package:finsight/features/insights/presentation/screens/insights_home_screen.dart';
import 'package:finsight/features/insights/presentation/screens/recurring_payments_screen.dart';
import 'package:finsight/features/insights/presentation/screens/savings_goals_screen.dart';
import 'package:finsight/features/insights/presentation/screens/top_merchants_screen.dart';
import 'package:finsight/features/insights/presentation/screens/transaction_search_screen.dart';
import 'package:finsight/features/insights/presentation/screens/unusual_transactions_screen.dart';
import 'package:finsight/features/onboarding/onboarding_screen.dart';
import 'package:finsight/features/overlay/payment_popup_settings_screen.dart';
import 'package:finsight/features/profile/profile_screens.dart';
import 'package:finsight/features/setup/screens/add_account_screen.dart';
import 'package:finsight/features/setup/screens/setup_account_screen.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/presentation/controllers/popup_queue_controller.dart';
import 'package:finsight/features/sms/presentation/screens/import_complete_screen.dart';
import 'package:finsight/features/sms/presentation/screens/import_scanning_screen.dart';
import 'package:finsight/features/sms/presentation/screens/review_list_screen.dart';
import 'package:finsight/features/sms/presentation/screens/sms_access_off_screen.dart';
import 'package:finsight/features/sms/presentation/screens/sms_permission_screen.dart';
import 'package:finsight/features/sms/presentation/screens/transactions_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _darkHost(Widget child) => MaterialApp(
  theme: AppTheme.lightTheme,
  darkTheme: AppTheme.darkTheme,
  themeMode: ThemeMode.dark,
  home: child,
);

void _expectDarkScaffolds(WidgetTester tester, String name) {
  final scaffolds = tester.widgetList<Scaffold>(find.byType(Scaffold)).toList();
  expect(scaffolds, isNotEmpty, reason: '$name should render a Scaffold');
  final scaffold = scaffolds.last;
  final context = tester.element(find.byWidget(scaffold));
  final effectiveBg =
      scaffold.backgroundColor ?? Theme.of(context).scaffoldBackgroundColor;
  expect(
    effectiveBg.computeLuminance(),
    lessThan(0.15),
    reason: '$name Scaffold background ($effectiveBg) must be dark in dark mode',
  );
  expect(
    tester.takeException(),
    isNull,
    reason: '$name threw an exception under Dark Mode',
  );
}

void main() {
  late AppDatabase db;
  late TransactionRepository txRepo;
  late DriftInsightsRepository insightsRepo;

  setUpAll(() {
    drift.driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    db = AppDatabase(NativeDatabase.memory());
    txRepo = TransactionRepository(db: db);
    insightsRepo = DriftInsightsRepository(
      database: db,
      accountsLoader: () async => [],
    );
    InsightsRepositoryProvider.current = insightsRepo;
  });

  tearDown(() async {
    await db.close();
  });

  group('Dark mode theme tokens & switching', () {
    testWidgets(
      'AppTheme.darkTheme defines true dark surfaces & themeMode switches',
      (tester) async {
        expect(AppTheme.darkTheme.brightness, Brightness.dark);
        expect(
          AppTheme.darkTheme.scaffoldBackgroundColor.computeLuminance(),
          lessThan(0.05),
        );
        expect(
          AppTheme.darkTheme.colorScheme.surface.computeLuminance(),
          lessThan(0.08),
        );

        AppTheme.setPreference('dark');
        expect(AppTheme.themeMode.value, ThemeMode.dark);
        AppTheme.setPreference('light');
        expect(AppTheme.themeMode.value, ThemeMode.light);
        AppTheme.setPreference('system');
        expect(AppTheme.themeMode.value, ThemeMode.system);
        await tester.pumpWidget(_darkHost(const Scaffold()));
        expect(tester.takeException(), isNull);
      },
    );

    test('ThemeData.lerp interpolates Light <-> Dark themes cleanly without inherit mismatch', () {
      for (final t in <double>[0.0, 0.25, 0.5, 0.75, 1.0]) {
        final forward = ThemeData.lerp(AppTheme.lightTheme, AppTheme.darkTheme, t);
        final backward = ThemeData.lerp(AppTheme.darkTheme, AppTheme.lightTheme, t);
        expect(forward.colorScheme.brightness, isNotNull);
        expect(backward.colorScheme.brightness, isNotNull);
      }
    });

    testWidgets(
      'live Light <-> Dark animated theme transition on InsightsHomeScreen (More button) throws zero exceptions',
      (tester) async {
        AppTheme.themeMode.value = ThemeMode.dark;
        addTearDown(() => AppTheme.themeMode.value = ThemeMode.light);

        await tester.pumpWidget(
          ValueListenableBuilder<ThemeMode>(
            valueListenable: AppTheme.themeMode,
            builder: (context, mode, _) => MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: mode,
              home: InsightsHomeScreen(
                insightsRepository: insightsRepo,
                transactionRepository: txRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Toggle dark -> light mid-animation frames (catches TextStyle.lerp + Ink GlobalKey crash)
        AppTheme.themeMode.value = ThemeMode.light;
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Expand "More" & toggle light -> dark mid-animation frames
        await tester.ensureVisible(find.text('More'));
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();

        AppTheme.themeMode.value = ThemeMode.dark;
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(Duration.zero);
      },
    );
  });

  group('Cross-app Dark Mode rendering', () {
    testWidgets('Auth, Onboarding, Setup & Overlay screens render dark', (
      tester,
    ) async {
      final cases = <(String, Widget)>[
        ('OnboardingScreen', const OnboardingScreen()),
        ('LoginScreen', const LoginScreen()),
        ('SignUpScreen', const SignUpScreen()),
        ('ForgotPasswordScreen', const ForgotPasswordScreen()),
        ('ResetPasswordScreen', const ResetPasswordScreen()),
        ('EmailSentScreen', const EmailSentScreen(email: 'user@example.com')),
        ('SetupAccountScreen', const SetupAccountScreen()),
        ('PaymentPopupSettingsScreen', const PaymentPopupSettingsScreen()),
      ];

      for (final (name, widget) in cases) {
        await tester.pumpWidget(_darkHost(widget));
        await tester.pump(const Duration(milliseconds: 250));
        _expectDarkScaffolds(tester, name);
      }

      // AddAccountScreen uses purple brand header with a dark sheet body.
      await tester.pumpWidget(_darkHost(const AddAccountScreen()));
      await tester.pump(const Duration(milliseconds: 250));
      final containerFinder = find.descendant(
        of: find.byType(AddAccountScreen),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).borderRadius != null &&
              (w.decoration as BoxDecoration).color != null,
        ),
      );
      expect(containerFinder, findsAtLeastNWidgets(1));
      final bottomPanel = tester.widgetList<Container>(containerFinder).first;
      final bottomColor = (bottomPanel.decoration! as BoxDecoration).color!;
      expect(bottomColor.computeLuminance(), lessThan(0.15));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets('Profile & Help screens render dark', (tester) async {
      final cases = <(String, Widget)>[
        ('AboutScreen', const AboutScreen()),
        ('HelpScreen', const HelpScreen()),
        ('ExportDataScreen', const ExportDataScreen()),
        ('ExportCompleteScreen', const ExportCompleteScreen()),
      ];

      for (final (name, widget) in cases) {
        await tester.pumpWidget(_darkHost(widget));
        await tester.pump(const Duration(milliseconds: 250));
        _expectDarkScaffolds(tester, name);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets('SMS & Activity screens render dark', (tester) async {
      final popup = PopupQueueController();
      addTearDown(popup.dispose);

      final cases = <(String, Widget)>[
        (
          'SmsPermissionScreen',
          SmsPermissionScreen(onAllowSms: () {}, onAddManually: () {}),
        ),
        (
          'SmsAccessOffScreen',
          SmsAccessOffScreen(onAddManually: () {}, onRetryPermission: () {}),
        ),
        (
          'ImportScanningScreen',
          const ImportScanningScreen(checked: 10, found: 3, skipped: 7),
        ),
        (
          'ImportCompleteScreen',
          ImportCompleteScreen(
            totalFound: 5,
            newCount: 3,
            alreadySavedCount: 2,
            lowConfidenceCount: 0,
            onReview: () {},
            onLater: () {},
          ),
        ),
        (
          'ReviewListScreen',
          ReviewListScreen(
            repository: txRepo,
            popupController: popup,
            onScanAgain: () {},
            onAddManual: () {},
            onShowPopup: () {},
            onOpenUnreadable: () {},
          ),
        ),
        (
          'TransactionsScreen',
          TransactionsScreen(repository: txRepo, onAddManual: () {}),
        ),
      ];

      for (final (name, widget) in cases) {
        await tester.pumpWidget(_darkHost(widget));
        await tester.pump(const Duration(milliseconds: 350));
        _expectDarkScaffolds(tester, name);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });

    testWidgets('Phase 2 Insights screens render dark', (tester) async {
      final cases = <(String, Widget)>[
        (
          'InsightsHomeScreen',
          InsightsHomeScreen(
            insightsRepository: insightsRepo,
            transactionRepository: txRepo,
          ),
        ),
        ('BudgetsScreen', const BudgetsScreen()),
        ('BudgetFormScreen', const BudgetFormScreen()),
        ('CashflowScreen', const CashflowScreen()),
        ('AlertsScreen', const AlertsScreen()),
        ('SavingsGoalsScreen', SavingsGoalsScreen(repository: insightsRepo)),
        ('RecurringPaymentsScreen', const RecurringPaymentsScreen()),
        ('TopMerchantsScreen', const TopMerchantsScreen()),
        ('UnusualTransactionsScreen', const UnusualTransactionsScreen()),
        ('CategoryAnalyticsScreen', const CategoryAnalyticsScreen()),
        ('TransactionSearchScreen', const TransactionSearchScreen()),
      ];

      for (final (name, widget) in cases) {
        await tester.pumpWidget(_darkHost(widget));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 350));
        _expectDarkScaffolds(tester, name);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    });
  });
}
