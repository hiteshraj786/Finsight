import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The application's single boundary to Supabase Auth.
///
/// There is deliberately no local/demo login path here: a failed auth request
/// must never turn into a signed-in session in a finance application.
class AuthService {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: String.fromEnvironment('SUPABASE_ANON_KEY'),
  );
  static const String appRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'com.finsight.finsight://login-callback/',
  );

  static bool _isInitialized = false;
  static const _oauthPendingKey = 'auth_google_oauth_pending';
  static Completer<void>? _oauthCancellation;
  static bool? _testAuthenticated;

  /// Only active in debug/test assertions; stripped from release builds.
  @visibleForTesting
  static void setAuthenticatedForTest(bool? value) {
    assert(() {
      _testAuthenticated = value;
      return true;
    }());
  }

  static bool get isConfigured =>
      supabaseUrl.startsWith('https://') && supabasePublishableKey.isNotEmpty;
  static bool get isInitialized => _isInitialized;
  static SupabaseClient get _client => Supabase.instance.client;
  static Session? get currentSession =>
      _isInitialized ? _client.auth.currentSession : null;
  static User? get currentUser =>
      _isInitialized ? _client.auth.currentUser : null;
  static bool get isAuthenticated {
    bool? override;
    assert(() {
      override = _testAuthenticated;
      return true;
    }());
    if (override != null) return override!;
    return currentSession != null && currentUser != null;
  }

  static final RegExp emailRegex = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static bool isValidEmail(String email) =>
      emailRegex.hasMatch(email.trim()) && email.trim().length <= 254;

  static Future<void> initialize() async {
    if (!isConfigured) {
      debugPrint(
        'Supabase is not configured. Pass SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY.',
      );
      return;
    }

    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabasePublishableKey,
      );
      _isInitialized = true;
    } catch (error) {
      debugPrint('Supabase initialization failed (${error.runtimeType})');
    }
  }

  static Stream<AuthState> get authStateChanges {
    if (!_isInitialized) return const Stream<AuthState>.empty();
    return _client.auth.onAuthStateChange;
  }

  /// Waits for a pending Google callback to produce a session.
  ///
  /// This deliberately has no automatic timeout. A timeout lets the splash
  /// screen show the logged-out flow while Android is still delivering the
  /// OAuth deep link, which causes the brief sign-up/onboarding flash.
  /// The caller can explicitly cancel through [cancelPendingOAuthCallback].
  static Future<bool> waitForPendingOAuthCallback() async {
    if (!_isInitialized || !await _isOAuthPending()) return false;
    if (isAuthenticated) {
      await _setOAuthPending(false);
      return true;
    }

    final completer = Completer<bool>();
    late final StreamSubscription<AuthState> subscription;
    subscription = authStateChanges.listen((state) {
      if (state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.passwordRecovery ||
          state.session != null) {
        if (!completer.isCompleted) completer.complete(true);
      }
    });

    final didReceiveSession = await Future.any<bool>([
      completer.future,
      (_oauthCancellation ??= Completer<void>()).future.then((_) => false),
    ]);
    await subscription.cancel();
    if (didReceiveSession) {
      await _setOAuthPending(false);
    }
    return didReceiveSession;
  }

  static Future<bool> hasPendingOAuthCallback() async {
    return _isInitialized && await _isOAuthPending();
  }

  /// Ends a browser flow only after the user has explicitly chosen to leave
  /// it. This is intentionally separate from a time-based fallback.
  static Future<void> cancelPendingOAuthCallback() async {
    await _setOAuthPending(false);
    final cancellation = _oauthCancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
  }

  static Future<bool> _isOAuthPending() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_oauthPendingKey) ?? false;
  }

  static Future<void> _setOAuthPending(bool value) async {
    final preferences = await SharedPreferences.getInstance();
    if (value) {
      await preferences.setBool(_oauthPendingKey, true);
    } else {
      await preferences.remove(_oauthPendingKey);
    }
  }

  static Future<AuthResponseResult> signUpWithPassword({
    required String name,
    required String email,
    required String password,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 100) {
      return const AuthResponseResult(
        success: false,
        message: 'Enter a valid name (1 to 100 characters).',
      );
    }
    if (!isValidEmail(email)) {
      return const AuthResponseResult(
        success: false,
        message: 'Enter a valid email address.',
      );
    }
    if (password.length < 8 || password.length > 128) {
      return const AuthResponseResult(
        success: false,
        message: 'Password must be between 8 and 128 characters.',
      );
    }
    if (!_isInitialized) return _configurationError();
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: appRedirectUrl,
        data: {'full_name': cleanName},
      );
      if (response.user == null) {
        return const AuthResponseResult(
          success: false,
          message: 'We could not create your account. Please try again.',
        );
      }
      return const AuthResponseResult(
        success: true,
        message: 'We sent a verification code to your email address.',
      );
    } on AuthException catch (error) {
      debugPrint(
        'Auth signUp failed (status=${error.statusCode}, code=${error.code})',
      );
      return AuthResponseResult(
        success: false,
        message: _safeAuthMessage(error),
      );
    } catch (_) {
      return const AuthResponseResult(
        success: false,
        message:
            'Unable to create your account. Check your connection and try again.',
      );
    }
  }

  static Future<AuthResponseResult> signInWithPassword({
    required String email,
    required String password,
  }) async {
    if (!isValidEmail(email) || password.isEmpty || password.length > 128) {
      return const AuthResponseResult(
        success: false,
        message: 'Invalid email or password.',
      );
    }
    if (!_isInitialized) return _configurationError();
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (response.session == null || response.user == null) {
        return const AuthResponseResult(
          success: false,
          message: 'Invalid email or password.',
        );
      }
      if (response.user!.emailConfirmedAt == null) {
        await _client.auth.signOut();
        return const AuthResponseResult(
          success: false,
          message: 'Please verify your email before logging in.',
        );
      }
      return const AuthResponseResult(
        success: true,
        message: 'Signed in successfully.',
      );
    } on AuthException catch (_) {
      // Do not reveal whether an email address exists.
      return const AuthResponseResult(
        success: false,
        message: 'Invalid email or password.',
      );
    } catch (_) {
      return const AuthResponseResult(
        success: false,
        message: 'Unable to sign in. Check your connection and try again.',
      );
    }
  }

  static Future<AuthResponseResult> verifySignupOtp({
    required String email,
    required String token,
  }) async {
    final cleanEmail = email.trim();
    final cleanToken = token.trim();
    if (!isValidEmail(cleanEmail) || !RegExp(r'^\d{6}$').hasMatch(cleanToken)) {
      return const AuthResponseResult(
        success: false,
        message: 'Enter a valid 6-digit verification code.',
      );
    }
    if (!_isInitialized) return _configurationError();
    try {
      final response = await _client.auth.verifyOTP(
        email: cleanEmail,
        token: cleanToken,
        type: OtpType.signup,
      );
      if (response.session == null || response.user == null) {
        return const AuthResponseResult(
          success: false,
          message: 'That verification code is invalid or has expired.',
        );
      }
      return const AuthResponseResult(
        success: true,
        message: 'Email verified successfully.',
      );
    } on AuthException catch (e) {
      debugPrint(
        'Auth verifyOtp failed (status=${e.statusCode}, code=${e.code})',
      );
      return AuthResponseResult(success: false, message: _safeAuthMessage(e));
    } catch (_) {
      return const AuthResponseResult(
        success: false,
        message: 'Unable to verify the code. Please try again.',
      );
    }
  }

  static Future<AuthResponseResult> resendSignupOtp(String email) async {
    if (!_isInitialized) return _configurationError();
    try {
      await _client.auth.resend(type: OtpType.signup, email: email.trim());
      return const AuthResponseResult(
        success: true,
        message: 'A new verification code has been sent.',
      );
    } on AuthException catch (error) {
      debugPrint(
        'Auth resendOtp failed (status=${error.statusCode}, code=${error.code})',
      );
      return AuthResponseResult(
        success: false,
        message: _safeAuthMessage(error),
      );
    } catch (_) {
      return const AuthResponseResult(
        success: false,
        message: 'Unable to resend the code. Please try again shortly.',
      );
    }
  }

  static Future<AuthResponseResult> requestPasswordReset(String email) async {
    if (!isValidEmail(email)) {
      return const AuthResponseResult(
        success: false,
        message: 'Enter a valid email address.',
      );
    }
    if (!_isInitialized) return _configurationError();
    try {
      await _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: appRedirectUrl,
      );
      // This intentionally stays neutral to avoid account enumeration.
      return const AuthResponseResult(
        success: true,
        message: 'If that email has an account, a reset link has been sent.',
      );
    } on AuthException catch (error) {
      debugPrint(
        'Auth resetPassword failed (status=${error.statusCode}, code=${error.code})',
      );
      return AuthResponseResult(
        success: false,
        message: _safeAuthMessage(error),
      );
    } catch (_) {
      return const AuthResponseResult(
        success: false,
        message: 'Unable to request a password reset. Please try again.',
      );
    }
  }

  static Future<AuthResponseResult> updatePassword(String password) async {
    if (password.length < 8 || password.length > 128) {
      return const AuthResponseResult(
        success: false,
        message: 'Password must be between 8 and 128 characters.',
      );
    }
    if (!_isInitialized || !isAuthenticated) {
      return const AuthResponseResult(
        success: false,
        message: 'Your reset link has expired. Please request a new one.',
      );
    }
    try {
      await _client.auth.updateUser(UserAttributes(password: password));
      return const AuthResponseResult(
        success: true,
        message: 'Your password has been updated.',
      );
    } on AuthException catch (error) {
      debugPrint(
        'Auth signUp failed (status=${error.statusCode}, code=${error.code})',
      );
      return AuthResponseResult(
        success: false,
        message: _safeAuthMessage(error),
      );
    } catch (_) {
      return const AuthResponseResult(
        success: false,
        message: 'Unable to update your password. Please try again.',
      );
    }
  }

  static Future<AuthResponseResult> signInWithGoogle() async {
    if (!_isInitialized) return _configurationError();
    try {
      _oauthCancellation = Completer<void>();
      await _setOAuthPending(true);
      final launched = await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: appRedirectUrl,
      );
      if (!launched) await _setOAuthPending(false);
      return launched
          ? const AuthResponseResult(
              success: true,
              message: 'Continue with Google in your browser.',
            )
          : const AuthResponseResult(
              success: false,
              message: 'Could not start Google sign-in.',
            );
    } on AuthException catch (error) {
      await _setOAuthPending(false);
      return AuthResponseResult(
        success: false,
        message: _safeAuthMessage(error),
      );
    } catch (_) {
      await _setOAuthPending(false);
      return const AuthResponseResult(
        success: false,
        message: 'Unable to start Google sign-in. Please try again.',
      );
    }
  }

  static Future<void> signOut() async {
    if (_isInitialized) await _client.auth.signOut();
    await cancelPendingOAuthCallback();
  }

  static AuthResponseResult _configurationError() => const AuthResponseResult(
    success: false,
    message:
        'Authentication is not configured for this build. Please contact support.',
  );

  @visibleForTesting
  static String sanitizeAuthErrorForTest(String rawMessage) =>
      _safeAuthMessage(AuthException(rawMessage));

  static String _safeAuthMessage(AuthException error) {
    final message = error.message.toLowerCase();
    final code = (error.code ?? '').toLowerCase();
    if (error.statusCode == '429' ||
        code == 'over_email_send_rate_limit' ||
        code == 'over_request_rate_limit' ||
        message.contains('rate limit') ||
        message.contains('only request this after') ||
        message.contains('too many')) {
      return 'Too many requests. Please wait a few minutes and try again.';
    }
    if (code == 'email_provider_disabled' ||
        message.contains('sending confirmation') ||
        message.contains('sending recovery') ||
        message.contains('smtp')) {
      return 'Could not send verification email right now. Please try again later or sign in with Google.';
    }
    if (code == 'signup_disabled') {
      return 'Email sign-up is currently disabled. Please sign in with Google.';
    }
    if (code == 'email_address_invalid' ||
        (message.contains('email') && message.contains('invalid'))) {
      return 'Please enter a valid email address.';
    }
    if (code == 'otp_expired' ||
        (!message.contains('jwt') &&
            (message.contains('otp') || message.contains('expired')))) {
      return 'That verification code is invalid or has expired.';
    }
    if (message.contains('password')) {
      return 'Please use a stronger password and try again.';
    }
    return 'We could not complete that request. Please try again.';
  }
}

class AuthResponseResult {
  final bool success;
  final String message;

  const AuthResponseResult({required this.success, required this.message});
}
