import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/theme/app_theme.dart';
import 'core/constants/app_routes.dart';
import 'core/services/auth_service.dart';
import 'core/services/finance_data_service.dart';
import 'core/services/local_data_wiper.dart';
import 'core/services/pin_service.dart';
import 'core/services/profile_service.dart';
import 'core/services/currency_service.dart';
import 'core/services/language_service.dart';
import 'core/widgets/auth_guard.dart';
import 'features/splash/splash_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/auth/screens/sign_up_screen.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/verification_screen.dart';
import 'features/auth/screens/sign_up_success_screen.dart';
import 'features/auth/screens/forgot_password_screen.dart';
import 'features/auth/screens/email_sent_screen.dart';
import 'features/auth/screens/reset_password_screen.dart';
import 'features/auth/screens/enter_pin_screen.dart';
import 'features/setup/screens/setup_account_screen.dart';
import 'features/setup/screens/setup_pin_screen.dart';
import 'features/setup/screens/add_account_screen.dart';
import 'features/profile/profile_screens.dart';
import 'features/shell/main_shell.dart';
import 'features/insights/data/insight_notification_service.dart';
import 'features/insights/data/insight_background_jobs.dart';
import 'features/insights/presentation/screens/category_analytics_screen.dart';
import 'features/insights/presentation/screens/budgets_screen.dart';
import 'features/insights/presentation/screens/budget_form_screen.dart';
import 'features/insights/presentation/screens/recurring_payments_screen.dart';
import 'features/insights/presentation/screens/unusual_transactions_screen.dart';
import 'features/insights/presentation/screens/top_merchants_screen.dart';
import 'features/insights/presentation/screens/savings_goals_screen.dart';
import 'features/insights/presentation/screens/cashflow_screen.dart';
import 'features/insights/presentation/screens/transaction_search_screen.dart';
import 'features/insights/presentation/screens/alerts_screen.dart';
import 'features/overlay/payment_overlay.dart';
import 'features/overlay/payment_popup_settings_screen.dart';
import 'features/categories/manage_categories_screen.dart';
import 'features/phase3/affordability/affordability_check_screen.dart';
import 'features/phase3/backup/backup_restore_screen.dart';
import 'features/phase3/core/phase3_deep_links.dart';
import 'features/phase3/forecast/add_scheduled_outflow_screen.dart';
import 'features/phase3/forecast/forecast_contracts.dart';
import 'features/phase3/forecast/upcoming_forecast_screen.dart';
import 'features/phase3/splitwise/connect_splitwise_screen.dart';
import 'features/phase3/splitwise/settle_up_balance_screen.dart';
import 'features/phase3/splitwise/split_sms_expense_screen.dart';
import 'features/phase3/splitwise/splitwise_contracts.dart';
import 'features/phase3/splitwise/splitwise_group_detail_screen.dart';
import 'features/phase3/splitwise/splitwise_hub_screen.dart';
import 'features/phase3/splitwise/splitwise_settings_screen.dart';
import 'features/phase3/wishlist/add_wishlist_item_screen.dart';
import 'features/phase3/wishlist/wishlist_screen.dart';
import 'features/phase3/affordability/affordability_contracts.dart';
import 'features/sms/data/database.dart';
import 'features/sms/data/transaction_repository.dart';
import 'features/sms/models/parsed_transaction.dart';
import 'features/sms/services/payment_notification_parser.dart';
import 'features/sms/services/payment_notification_service.dart';
import 'features/sms/services/payment_popup.dart';
import 'services/categories/category_registry.dart';

@pragma('vm:entry-point')
Future<void> overlayMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppTheme.loadSaved();
  runApp(const PaymentOverlayApp());
}

@pragma('vm:entry-point')
Future<void> onBackgroundPaymentNotification() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  const bgChannel = MethodChannel('com.finsight.finsight/payment_notifications_bg');
  final db = AppDatabase();
  final repository = TransactionRepository(db: db);
  const parser = PaymentNotificationParser();

  ParsedTransaction? latestTx;
  DateTime? latestTime;

  Future<void> drainOnce() async {
    final events = await PaymentNotificationService.drainPending();
    for (final event in events) {
      final outcome = parser.parseWithReason(event);
      final parsed = outcome.transaction;
      if (parsed == null) {
        await PaymentNotificationService.recordParseOutcome(
          'skipped:${outcome.reason}',
        );
        continue;
      }
      final key = TransactionRepository.computeDedupeKey(parsed);
      final res = await repository.insertNewFromScan([parsed]);
      if (res.inserted > 0) {
        await PaymentNotificationService.recordParseOutcome(outcome.reason);
        final stored = await repository.findByDedupeKey(key);
        if (stored?.id != null) {
          latestTx = stored;
          latestTime = event.timestamp;
        }
      } else {
        await PaymentNotificationService.recordParseOutcome('duplicate');
      }
    }
  }

  bgChannel.setMethodCallHandler((call) async {
    if (call.method == 'drainNow') {
      await drainOnce();
    }
    return null;
  });

  try {
    await drainOnce();
    if (latestTx?.id != null && latestTime != null) {
      await PaymentPopup.waitUntilDue(latestTime!);
      await drainOnce();
      if (latestTx?.id != null) {
        await PaymentPopup.show(
          latestTx!.id!,
          repository,
          transaction: latestTx,
        );
      }
    }
  } catch (error) {
    debugPrint('Background notification processing failed (${error.runtimeType})');
  } finally {
    await db.close();
    try {
      await bgChannel.invokeMethod<void>('finished');
    } catch (_) {}
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AuthService.initialize();
  await CurrencyService.initialize();
  await LanguageService.initialize();
  await AppTheme.loadSaved();
  await CategoryRegistry.instance.load();
  await InsightNotificationService.initialize();
  // WorkManager registration does not prompt for notifications. It simply gives
  // Android a best-effort, offline task to run when the OS permits it.
  await InsightBackgroundJobs.initializeAndSchedule();
  runApp(const FinSightApp());
}

class FinSightApp extends StatefulWidget {
  const FinSightApp({super.key});

  static Route<dynamic> generateRoute(RouteSettings settings) {
    final deepLink = Phase3DeepLinks.parse(settings.name);
    final routeName = deepLink?.routeName ?? settings.name;
    final routeArgs = settings.arguments ?? deepLink?.arguments;

    switch (routeName) {
      case AppRoutes.splash:
        return MaterialPageRoute(
          builder: (_) => const SplashScreen(),
        );
      case AppRoutes.onboarding:
        return MaterialPageRoute(
          builder: (_) => const OnboardingScreen(),
        );
      case AppRoutes.signUp:
        return MaterialPageRoute(
          builder: (_) => const SignUpScreen(),
        );
      case AppRoutes.login:
        return MaterialPageRoute(builder: (_) => const LoginScreen());
      case AppRoutes.verification:
        final email = settings.arguments is String
            ? settings.arguments as String
            : null;
        return MaterialPageRoute(
          builder: (_) => VerificationScreen(email: email),
        );
      case AppRoutes.signUpSuccess:
        return MaterialPageRoute(
          builder: (_) => const SignUpSuccessScreen(),
        );
      case AppRoutes.forgotPassword:
        return MaterialPageRoute(
          builder: (_) => const ForgotPasswordScreen(),
        );
      case AppRoutes.emailSent:
        final email = settings.arguments is String
            ? settings.arguments as String
            : null;
        return MaterialPageRoute(
          builder: (_) => EmailSentScreen(email: email),
        );
      case AppRoutes.resetPassword:
        return MaterialPageRoute(
          builder: (_) => const ResetPasswordScreen(),
        );
      case AppRoutes.setupAccount:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(
            requireUnlock: false,
            child: SetupAccountScreen(),
          ),
        );
      case AppRoutes.setupPin:
        final isChangingPin = settings.arguments == true;
        return MaterialPageRoute(
          builder: (_) => AuthGuard(
            requireUnlock: isChangingPin,
            child: SetupPinScreen(isChangingPin: isChangingPin),
          ),
        );
      case AppRoutes.unlockPin:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(
            requireUnlock: false,
            child: EnterPinScreen(),
          ),
        );
      case AppRoutes.addAccount:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(
            requireUnlock: false,
            child: AddAccountScreen(),
          ),
        );
      case AppRoutes.home:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: MainShellScreen()),
        );
      case AppRoutes.activity:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: MainShellScreen(initialTab: 1)),
        );
      case AppRoutes.budget:
      case AppRoutes.insightsBudgets:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: BudgetsScreen()),
        );
      case AppRoutes.insightsBudgetForm:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: BudgetFormScreen()),
        );
      case AppRoutes.insightsCategory:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: CategoryAnalyticsScreen()),
        );
      case AppRoutes.insightsRecurring:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: RecurringPaymentsScreen()),
        );
      case AppRoutes.insightsUnusual:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: UnusualTransactionsScreen()),
        );
      case AppRoutes.insightsMerchants:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: TopMerchantsScreen()),
        );
      case AppRoutes.insightsGoals:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: SavingsGoalsScreen()),
        );
      case AppRoutes.insightsCashflow:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: CashflowScreen()),
        );
      case AppRoutes.insightsSearch:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: TransactionSearchScreen()),
        );
      case AppRoutes.alerts:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: AlertsScreen()),
        );
      case AppRoutes.insights:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: MainShellScreen(initialTab: 2)),
        );
      case AppRoutes.profile:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: MainShellScreen(initialTab: 3)),
        );
      case AppRoutes.accounts:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: AccountsScreen()),
        );
      case AppRoutes.accountEditor:
        final account = settings.arguments is FinanceAccount
            ? settings.arguments as FinanceAccount
            : null;
        return MaterialPageRoute(
          builder: (_) =>
              AuthGuard(child: AccountEditorScreen(account: account)),
        );
      case AppRoutes.accountDetail:
        final accountId = settings.arguments is String
            ? (settings.arguments as String).trim()
            : '';
        if (accountId.isEmpty) {
          return MaterialPageRoute(
            builder: (_) => const AuthGuard(child: AccountsScreen()),
          );
        }
        return MaterialPageRoute(
          builder: (_) => AuthGuard(
            child: AccountDetailScreen(accountId: accountId),
          ),
        );
      case AppRoutes.settings:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: SettingsScreen()),
        );
      case AppRoutes.currency:
      case AppRoutes.language:
      case AppRoutes.theme:
      case AppRoutes.security:
        // A profile route may be restored by Android without its prior
        // route arguments. Start from safe defaults instead of crashing.
        final preferences = settings.arguments is ProfilePreferences
            ? settings.arguments as ProfilePreferences
            : const ProfilePreferences();
        final kind = switch (settings.name) {
          AppRoutes.currency => PreferenceKind.currency,
          AppRoutes.language => PreferenceKind.language,
          AppRoutes.theme => PreferenceKind.theme,
          _ => PreferenceKind.security,
        };
        return MaterialPageRoute(
          builder: (_) => AuthGuard(
            child: PreferencePickerScreen(
              kind: kind,
              preferences: preferences,
            ),
          ),
        );
      case AppRoutes.categories:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: ManageCategoriesScreen()),
        );
      case AppRoutes.paymentPopups:
        return MaterialPageRoute(
          builder: (_) =>
              const AuthGuard(child: PaymentPopupSettingsScreen()),
        );
      case AppRoutes.notifications:
        return MaterialPageRoute(
          builder: (_) => AuthGuard(
            child: NotificationSettingsScreen(
              preferences: settings.arguments is ProfilePreferences
                  ? settings.arguments as ProfilePreferences
                  : const ProfilePreferences(),
            ),
          ),
        );
      case AppRoutes.exportData:
      case AppRoutes.backupRestore:
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => const AuthGuard(child: BackupRestoreScreen()),
        );
      case AppRoutes.about:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: AboutScreen()),
        );
      case AppRoutes.help:
        return MaterialPageRoute(
          builder: (_) => const AuthGuard(child: HelpScreen()),
        );
      case AppRoutes.phase3Forecast:
        final initialOutflowId =
            routeArgs is String && routeArgs.isNotEmpty ? routeArgs : null;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: UpcomingForecastScreen(initialOutflowId: initialOutflowId),
          ),
        );
      case AppRoutes.phase3AddOutflow:
        final initialOutflow =
            routeArgs is ScheduledOutflow ? routeArgs : null;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: AddScheduledOutflowScreen(initialOutflow: initialOutflow),
          ),
        );
      case AppRoutes.phase3Affordability:
        final itemId =
            routeArgs is String && routeArgs.isNotEmpty ? routeArgs : null;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: AffordabilityCheckScreen(initialItemId: itemId),
          ),
        );
      case AppRoutes.phase3Wishlist:
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => const AuthGuard(child: WishlistScreen()),
        );
      case AppRoutes.phase3AddWishlist:
        final initialItem = routeArgs is WishlistItem ? routeArgs : null;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: AddWishlistItemScreen(initialItem: initialItem),
          ),
        );
      case AppRoutes.phase3Splitwise:
        final initialTab = routeArgs is int ? routeArgs : 0;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: SplitwiseHubScreen(initialTab: initialTab),
          ),
        );
      case AppRoutes.phase3SplitwiseConnect:
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => const AuthGuard(child: ConnectSplitwiseScreen()),
        );
      case AppRoutes.phase3SplitwiseSettings:
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => const AuthGuard(child: SplitwiseSettingsScreen()),
        );
      case AppRoutes.phase3SplitwiseGroup:
        final groupId = routeArgs is String && routeArgs.isNotEmpty
            ? routeArgs
            : 'default';
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: SplitwiseGroupDetailScreen(groupId: groupId),
          ),
        );
      case AppRoutes.phase3SplitSms:
        final draft = routeArgs is SplitSmsDraft ? routeArgs : null;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: SplitSmsExpenseScreen(initialDraft: draft),
          ),
        );
      case AppRoutes.phase3SettleUp:
        final counterpartyId =
            routeArgs is String && routeArgs.isNotEmpty ? routeArgs : null;
        return MaterialPageRoute(
          settings: RouteSettings(name: routeName, arguments: routeArgs),
          builder: (_) => AuthGuard(
            child: SettleUpBalanceScreen(counterpartyId: counterpartyId),
          ),
        );
      default:
        return MaterialPageRoute(
          builder: (_) => const SplashScreen(),
        );
    }
  }

  @override
  State<FinSightApp> createState() => _FinSightAppState();
}

class _FinSightAppState extends State<FinSightApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<AuthState>? _authSubscription;
  String? _routedSessionToken;

  @override
  void initState() {
    super.initState();
    InsightNotificationService.onNotificationTap = (route) async {
      if (!AuthService.isAuthenticated) return;
      if (!PinService.isUnlocked && await PinService.hasPin()) {
        _navigatorKey.currentState?.pushNamed(AppRoutes.unlockPin);
        return;
      }
      _navigatorKey.currentState?.pushNamed(route);
    };
    _authSubscription = AuthService.authStateChanges.listen(
      _onAuthStateChanged,
    );
  }

  Future<void> _onAuthStateChanged(AuthState state) async {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _onAuthStateChanged(state);
      });
      return;
    }
    if (state.event == AuthChangeEvent.passwordRecovery) {
      navigator.pushNamedAndRemoveUntil(AppRoutes.resetPassword, (_) => false);
      return;
    }
    if (state.event == AuthChangeEvent.signedOut) {
      _routedSessionToken = null;
      PinService.lockSession();
      return;
    }
    if (state.event == AuthChangeEvent.signedIn) {
      final token = state.session?.accessToken;
      if (token != null && token == _routedSessionToken) return;
      _routedSessionToken = token;
      FocusManager.instance.primaryFocus?.unfocus();
      await Future<void>.delayed(const Duration(milliseconds: 180));
      final uid = state.session?.user.id ?? AuthService.currentUser?.id;
      if (uid != null && uid.isNotEmpty) {
        await LocalDataWiper.wipeIfDifferentUser(uid);
      }
      final hasPin = await PinService.hasPin();
      String targetRoute;
      if (hasPin) {
        targetRoute = AppRoutes.unlockPin;
      } else {
        final accounts = await FinanceDataService.loadAccounts();
        targetRoute = accounts.isNotEmpty
            ? AppRoutes.setupPin
            : AppRoutes.setupAccount;
      }
      if (mounted) {
        navigator.pushNamedAndRemoveUntil(targetRoute, (_) => false);
      }
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LanguageService.selectedLanguage,
      builder: (context, _, child) => ValueListenableBuilder<String>(
        valueListenable: CurrencyService.selected,
        builder: (context, _, child2) => ValueListenableBuilder<ThemeMode>(
          valueListenable: AppTheme.themeMode,
          builder: (context, themeMode, _) => MaterialApp(
            title: 'FinSight',
            navigatorKey: _navigatorKey,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeMode,
            initialRoute: AppRoutes.splash,
            onGenerateRoute: FinSightApp.generateRoute,
          ),
        ),
      ),
    );
  }
}
