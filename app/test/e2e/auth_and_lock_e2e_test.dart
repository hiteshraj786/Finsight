import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finsight/core/constants/app_routes.dart';
import 'package:finsight/core/services/auth_service.dart';
import 'package:finsight/core/services/pin_service.dart';
import 'package:finsight/core/widgets/auth_guard.dart';
import 'package:finsight/features/auth/screens/enter_pin_screen.dart';
import 'package:finsight/features/auth/screens/login_screen.dart';
import 'package:finsight/features/auth/screens/reset_password_screen.dart';
import 'package:finsight/features/auth/screens/sign_up_screen.dart';
import 'package:finsight/features/onboarding/onboarding_screen.dart';

class _MemPinStore implements PinKeyValueStore {
  final Map<String, String> _map = {};
  @override
  Future<void> delete(String key) async => _map.remove(key);
  @override
  Future<String?> read(String key) async => _map[key];
  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

void main() {
  late _MemPinStore pinStore;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    pinStore = _MemPinStore();
    PinService.configureForTest(store: pinStore);
    AuthService.setAuthenticatedForTest(null);
  });

  tearDown(() async {
    await PinService.clearAll();
    PinService.configureForTest();
    AuthService.setAuthenticatedForTest(null);
  });

  testWidgets('AuthGuard blocks unauthenticated access and PIN-locked access', (tester) async {
    // 1. Unauthenticated -> redirected to OnboardingScreen
    AuthService.setAuthenticatedForTest(false);
    await tester.pumpWidget(
      MaterialApp(
        routes: {
          AppRoutes.onboarding: (_) => const OnboardingScreen(),
          AppRoutes.unlockPin: (_) => const EnterPinScreen(),
        },
        home: const AuthGuard(child: Scaffold(body: Text('SECRET_HOME'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('SECRET_HOME'), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);

    // 2. Authenticated + PIN set + NOT unlocked -> redirected to EnterPinScreen
    AuthService.setAuthenticatedForTest(true);
    await PinService.setPin('123456');
    PinService.lockSession();
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('locked_app'),
        routes: {
          AppRoutes.onboarding: (_) => const OnboardingScreen(),
          AppRoutes.unlockPin: (_) => const EnterPinScreen(),
          AppRoutes.home: (_) => const Scaffold(body: Text('SECRET_HOME')),
        },
        home: const AuthGuard(child: Scaffold(body: Text('SECRET_HOME'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('SECRET_HOME'), findsNothing);
    expect(find.byType(EnterPinScreen), findsOneWidget);

    // 3. Enter valid 6-digit PIN on keypad -> unlocks and navigates to SECRET_HOME
    for (final digit in ['1', '2', '3', '4', '5', '6']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(PinService.isUnlocked, isTrue);
    expect(find.text('SECRET_HOME'), findsOneWidget);
  });

  testWidgets('SignUp, Login, and ResetPassword forms enforce validation rules', (tester) async {
    // SignUp validation
    await tester.pumpWidget(const MaterialApp(home: SignUpScreen()));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Sign Up'));
    await tester.pump();
    expect(find.text('Please enter your name'), findsOneWidget);
    expect(find.text('Please enter your email'), findsOneWidget);
    expect(find.text('Please enter a password'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'Hitesh');
    await tester.enterText(find.byType(TextFormField).at(1), 'hitesh+app@finsight.finance');
    await tester.enterText(find.byType(TextFormField).at(2), 'short');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Sign Up'));
    await tester.pump();
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);
    expect(find.text('Please enter a valid email'), findsNothing);

    // ResetPassword enforces 8-character minimum
    await tester.pumpWidget(const MaterialApp(home: ResetPasswordScreen()));
    await tester.enterText(find.byType(TextFormField).at(0), '1234567');
    await tester.enterText(find.byType(TextFormField).at(1), '1234567');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Continue'));
    await tester.pump();
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);

    // Login screen loads cleanly
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pump();
    expect(find.text('Please enter your email'), findsOneWidget);
  });
}
