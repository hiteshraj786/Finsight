import 'package:flutter/foundation.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../insights/data/insight_notification_service.dart';
import '../../insights/domain/currency_formatter.dart';
import '../data/transaction_repository.dart';
import '../models/parsed_transaction.dart';
import '../models/transaction_type.dart';
import 'payment_notification_service.dart';

class PaymentPopup {
  PaymentPopup._();

  static const delay = Duration(seconds: 5);
  static const pendingTransactionKey = 'overlayTransactionId';
  static const previewValue = 'preview';
  static const heightDp = 296;
  static const _enabledKey = 'payment_popup_enabled';
  static const _promptShownKey = 'payment_popup_prompt_shown';

  static Future<bool> hasPermission() async {
    try {
      return await FlutterOverlayWindow.isPermissionGranted();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermission() async {
    try {
      return await FlutterOverlayWindow.requestPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? true;
  }

  static Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
  }

  static Future<bool> takePromptTurn() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_promptShownKey) ?? false) return false;
    await prefs.setBool(_promptShownKey, true);
    return true;
  }

  static Future<void> waitUntilDue(DateTime receivedAt) async {
    var wait = receivedAt.add(delay).difference(DateTime.now());
    if (wait > delay) wait = delay;
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  static Future<void> show(
    int transactionId,
    TransactionRepository repository, {
    ParsedTransaction? transaction,
  }) async {
    await repository.setAppState(pendingTransactionKey, '$transactionId');
    final enabled = await isEnabled();
    if (!enabled) {
      debugPrint('Payment popup skipped: disabled in settings');
      return;
    }
    final permission = await hasPermission();
    if (!permission) {
      debugPrint(
        'Payment popup skipped: Android display-over-other-apps permission '
        'has not been granted',
      );
      await _postFallbackAlert(transactionId, repository, transaction);
      return;
    }

    await _launchAndReload(
      reloadPayload: transactionId,
      fallbackId: transactionId,
      repository: repository,
      transaction: transaction,
      allowFallbackNotification: true,
    );
  }

  static Future<void> showPreview(TransactionRepository repository) async {
    await repository.setAppState(pendingTransactionKey, previewValue);
    if (!await isEnabled()) return;
    if (!await hasPermission()) return;
    await _launchAndReload(
      reloadPayload: previewValue,
      fallbackId: 0,
      repository: repository,
      allowFallbackNotification: false,
    );
  }

  static Future<void> _launchAndReload({
    required Object reloadPayload,
    required int fallbackId,
    required TransactionRepository repository,
    ParsedTransaction? transaction,
    required bool allowFallbackNotification,
  }) async {
    final nativeResult = await PaymentNotificationService.showNativeOverlay(
      heightDp: heightDp,
      title: 'FinSight',
      content: 'New transaction detected',
      reloadPayload: reloadPayload,
    );

    if (nativeResult != null) {
      if (nativeResult['shown'] == true) {
        final active = await _waitUntilOverlayActive();
        if (active) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          final notified = await PaymentNotificationService.notifyOverlayReload(
            reloadPayload,
          );
          if (!notified) {
            try {
              await FlutterOverlayWindow.shareData({'reload': reloadPayload});
            } catch (_) {}
          }
          return;
        }
        debugPrint('Payment popup skipped: overlay service did not activate');
      } else {
        debugPrint(
          'Native overlay launch declined (${nativeResult['error']})',
        );
      }
      if (allowFallbackNotification) {
        await _postFallbackAlert(fallbackId, repository, transaction);
      }
      return;
    }

    // Native MethodChannel unavailable (for instance in another_telephony's
    // background SMS isolate). Attempt plugin launch + local alert fallback.
    try {
      if (!await FlutterOverlayWindow.isActive()) {
        await FlutterOverlayWindow.showOverlay(
          height: heightDp * 3,
          width: WindowSize.matchParent,
          alignment: OverlayAlignment.topCenter,
          flag: OverlayFlag.defaultFlag,
          enableDrag: false,
          overlayTitle: 'FinSight',
          overlayContent: 'New transaction detected',
        );
      }
      for (var attempt = 0; attempt < 30; attempt++) {
        if (await FlutterOverlayWindow.isActive()) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (await FlutterOverlayWindow.isActive()) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await FlutterOverlayWindow.shareData({'reload': reloadPayload});
        return;
      }
    } catch (error) {
      debugPrint('Plugin overlay fallback failed (${error.runtimeType})');
    }

    if (allowFallbackNotification) {
      await _postFallbackAlert(fallbackId, repository, transaction);
    }
  }

  static Future<bool> _waitUntilOverlayActive() async {
    for (var attempt = 0; attempt < 30; attempt++) {
      if (await PaymentNotificationService.isNativeOverlayActive()) {
        return true;
      }
      try {
        if (await FlutterOverlayWindow.isActive()) return true;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return false;
  }

  static Future<void> _postFallbackAlert(
    int transactionId,
    TransactionRepository repository,
    ParsedTransaction? cached,
  ) async {
    try {
      final tx = cached ?? await repository.findById(transactionId);
      if (tx == null) return;
      final amount = CurrencyFormatter.formatPaise(tx.amountPaise);
      final verb = tx.type == TransactionType.credit ? 'received' : 'paid';
      final title = '${tx.party} · $amount $verb';
      const body = 'Tap to review & categorize in FinSight';

      final sentNative = await PaymentNotificationService.showFallbackNotification(
        id: transactionId,
        title: title,
        body: body,
      );
      if (!sentNative) {
        await InsightNotificationService.initialize();
        await InsightNotificationService.showPaymentAlert(
          id: 10000 + (transactionId.abs() % 90000),
          title: title,
          body: body,
        );
      }
    } catch (error) {
      debugPrint('Fallback payment notification failed (${error.runtimeType})');
    }
  }
}
