import 'package:flutter/material.dart';

import '../constants/app_routes.dart';
import '../services/auth_service.dart';
import '../services/pin_service.dart';

/// Prevents authenticated application surfaces from being opened through a
/// direct named route without BOTH a verified Supabase session and an unlocked
/// session PIN (when a PIN is configured).
class AuthGuard extends StatefulWidget {
  final Widget child;
  final bool requireUnlock;

  const AuthGuard({super.key, required this.child, this.requireUnlock = true});

  @override
  State<AuthGuard> createState() => _AuthGuardState();
}

class _AuthGuardState extends State<AuthGuard> {
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _verifyAccess();
    });
  }

  Future<void> _verifyAccess() async {
    if (!mounted) return;
    if (!AuthService.isAuthenticated) {
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.onboarding, (_) => false);
      return;
    }
    if (widget.requireUnlock &&
        !PinService.isUnlocked &&
        await PinService.hasPin(failClosed: true)) {
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.unlockPin, (_) => false);
      return;
    }
    if (mounted) {
      setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return widget.child;
  }
}
