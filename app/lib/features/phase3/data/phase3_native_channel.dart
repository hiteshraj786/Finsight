import 'package:flutter/services.dart';

/// Platform bridge for Phase 3 Android capabilities (UPI intent, FLAG_SECURE, SAF picker).
abstract class Phase3NativeBridge {
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
    String? note,
  });

  Future<void> setSecureScreen(bool enabled);

  Future<String?> pickBackupFile();
}

/// Default method-channel implementation with safe headless fallbacks.
class MethodChannelPhase3NativeBridge implements Phase3NativeBridge {
  static const MethodChannel _channel =
      MethodChannel('com.finsight.finsight/phase3_native');

  static Phase3NativeBridge instance = const MethodChannelPhase3NativeBridge();

  const MethodChannelPhase3NativeBridge();

  @override
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
    String? note,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'launchUpiIntent',
        <String, dynamic>{
          'upiId': upiId.trim(),
          'amountPaise': amountPaise,
          'payeeName': payeeName.trim(),
          'note': ?note,
        },
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> setSecureScreen(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>(
        'setSecureScreen',
        <String, dynamic>{'enabled': enabled},
      );
    } on MissingPluginException {
      // Safe no-op in widget tests or non-Android runtimes.
    } on PlatformException {
      // Ignore transient window state errors.
    }
  }

  @override
  Future<String?> pickBackupFile() async {
    try {
      return await _channel.invokeMethod<String>('pickBackupFile');
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Unable to open backup file.');
    }
  }
}
