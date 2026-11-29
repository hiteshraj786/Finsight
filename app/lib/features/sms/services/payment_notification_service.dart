import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/transaction_repository.dart';
import '../models/parsed_transaction.dart';
import '../models/payment_notification_event.dart';
import 'payment_notification_parser.dart';
import 'payment_popup.dart';
import 'sms_sync_service.dart';

class PaymentNotificationDiagnostics {
  final bool listenerConnected;
  final String? lastEventApp;
  final DateTime? lastEventTime;
  final String? lastParseStatus;
  final String? lastOverlayStatus;
  final DateTime? lastOverlayTime;

  const PaymentNotificationDiagnostics({
    this.listenerConnected = false,
    this.lastEventApp,
    this.lastEventTime,
    this.lastParseStatus,
    this.lastOverlayStatus,
    this.lastOverlayTime,
  });

  factory PaymentNotificationDiagnostics.fromMap(Map<dynamic, dynamic> map) {
    final eventMs = (map['lastEventTimeMs'] as num?)?.toInt();
    final overlayMs = (map['lastOverlayTimeMs'] as num?)?.toInt();
    return PaymentNotificationDiagnostics(
      listenerConnected: map['listenerConnected'] == true,
      lastEventApp: map['lastEventApp'] as String?,
      lastEventTime: eventMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(eventMs),
      lastParseStatus: map['lastParseStatus'] as String?,
      lastOverlayStatus: map['lastOverlayStatus'] as String?,
      lastOverlayTime: overlayMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(overlayMs),
    );
  }
}

class PaymentNotificationService with WidgetsBindingObserver {
  PaymentNotificationService._();
  static final instance = PaymentNotificationService._();

  static const MethodChannel _methodChannel = MethodChannel(
    'com.finsight.finsight/payment_notifications',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.finsight.finsight/payment_notifications_stream',
  );

  final PaymentNotificationParser _parser = const PaymentNotificationParser();
  TransactionRepository get _repository => SmsSyncService.instance.repository;

  int _attachedCount = 0;
  StreamSubscription<dynamic>? _eventSub;
  Future<void> _serial = Future<void>.value();

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> hasPermission() async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('isPermissionGranted') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isListenerConnected() async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('isListenerConnected') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestRebind() async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('requestRebind') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<PaymentNotificationDiagnostics> getDiagnostics() async {
    if (!isSupported) return const PaymentNotificationDiagnostics();
    try {
      final raw = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'getDiagnostics',
      );
      if (raw == null) return const PaymentNotificationDiagnostics();
      return PaymentNotificationDiagnostics.fromMap(raw);
    } catch (_) {
      return const PaymentNotificationDiagnostics();
    }
  }

  /// Launches the overlay through Android's `ContextCompat.startForegroundService`
  /// with exact pixel height. Returns `null` when the native channel is missing
  /// (e.g. inside `onBackgroundSms`'s isolated plugin engine).
  static Future<Map<String, dynamic>?> showNativeOverlay({
    required int heightDp,
    required String title,
    required String content,
    Object? reloadPayload,
  }) async {
    if (!isSupported) return null;
    try {
      final raw = await _methodChannel.invokeMethod<Map<dynamic, dynamic>>(
        'showOverlay',
        {
          'heightDp': heightDp,
          'title': title,
          'content': content,
          'reloadPayload': ?reloadPayload,
        },
      );
      if (raw == null) return null;
      return Map<String, dynamic>.from(raw);
    } on MissingPluginException {
      return null;
    } catch (error) {
      return {'shown': false, 'error': error.runtimeType.toString()};
    }
  }

  static Future<bool> notifyOverlayReload(Object payload) async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('notifyOverlayReload', {
            'payload': payload,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isNativeOverlayActive() async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('isOverlayActive') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> recordParseOutcome(String status) async {
    if (!isSupported || status.isEmpty) return;
    try {
      await _methodChannel.invokeMethod<void>('recordParseOutcome', status);
    } catch (_) {}
  }

  static Future<bool> showFallbackNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>(
            'showFallbackNotification',
            {'id': id, 'title': title, 'body': body},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSettings() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('openSettings');
    } catch (_) {}
  }

  static Future<void> openAppDetails() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('openAppDetails');
    } catch (_) {}
  }

  static Future<bool> isEnabled() async {
    if (!isSupported) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('isEnabled') ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('setEnabled', value);
    } catch (_) {}
  }

  static Future<List<PaymentNotificationEvent>> drainPending() async {
    if (!isSupported) return const [];
    try {
      final raw = await _methodChannel.invokeMethod<List<dynamic>>(
        'drainPending',
      );
      if (raw == null || raw.isEmpty) return const [];
      return [
        for (final item in raw)
          if (item is Map) PaymentNotificationEvent.fromMap(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> attach() async {
    _attachedCount++;
    if (_attachedCount == 1) {
      WidgetsBinding.instance.addObserver(this);
    }
    if (!isSupported) return;

    // Verify native channel + permission exist before subscribing to EventChannel
    // so headless test environments without platform handlers never throw.
    final granted = await hasPermission();
    final enabled = granted && await isEnabled();
    if (!granted || !enabled || _attachedCount == 0) return;

    _ensureListening();
    await drainAndImportPending();
  }

  void detach() {
    if (_attachedCount == 0) return;
    _attachedCount--;
    if (_attachedCount == 0) {
      WidgetsBinding.instance.removeObserver(this);
      unawaited(_eventSub?.cancel());
      _eventSub = null;
    }
  }

  void _ensureListening() {
    if (_eventSub != null || _attachedCount == 0) return;
    _eventSub = _eventChannel.receiveBroadcastStream().listen(
      (raw) {
        if (raw is! Map) return;
        final event = PaymentNotificationEvent.fromMap(raw);
        unawaited(
          _enqueueSerial(() => handleEvent(event, allowPopup: true)),
        );
      },
      onError: (_) {},
    );
  }

  Future<void> drainAndImportPending({bool showPopupForRecent = true}) {
    return _enqueueSerial(() async {
      final events = await drainPending();
      if (events.isEmpty) return;

      final newlyInserted = <ParsedTransaction>[];
      for (final event in events) {
        final stored = await _importEvent(event);
        if (stored != null) newlyInserted.add(stored);
      }

      if (!showPopupForRecent || newlyInserted.isEmpty) return;
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      final recent = newlyInserted
          .where((tx) => tx.date.isAfter(cutoff))
          .toList();
      if (recent.isNotEmpty && recent.length <= 3) {
        for (final tx in recent) {
          SmsSyncService.instance.popups.enqueue(tx);
        }
      }
    });
  }

  Future<void> handleEvent(
    PaymentNotificationEvent event, {
    required bool allowPopup,
  }) async {
    final stored = await _importEvent(event);
    if (!allowPopup || stored?.id == null) return;

    final isForeground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (isForeground) {
      SmsSyncService.instance.popups.enqueue(stored!);
    } else {
      await PaymentPopup.waitUntilDue(event.timestamp);
      await PaymentPopup.show(
        stored!.id!,
        _repository,
        transaction: stored,
      );
    }
  }

  Future<ParsedTransaction?> _importEvent(PaymentNotificationEvent event) async {
    final outcome = _parser.parseWithReason(event);
    final parsed = outcome.transaction;
    if (parsed == null) {
      unawaited(recordParseOutcome('skipped:${outcome.reason}'));
      return null;
    }
    final key = TransactionRepository.computeDedupeKey(parsed);
    final insert = await _repository.insertNewFromScan([parsed]);
    if (insert.inserted <= 0) {
      unawaited(recordParseOutcome('duplicate'));
      return null;
    }
    unawaited(recordParseOutcome(outcome.reason));
    return _repository.findByDedupeKey(key);
  }

  Future<void> _enqueueSerial(Future<void> Function() task) {
    final next = _serial.then((_) => task()).catchError((_) {});
    _serial = next;
    return next;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _attachedCount > 0) {
      unawaited(attachOnResume());
    }
  }

  Future<void> attachOnResume() async {
    if (!isSupported) return;
    final granted = await hasPermission();
    final enabled = granted && await isEnabled();
    if (!granted || !enabled || _attachedCount == 0) return;
    _ensureListening();
    await drainAndImportPending();
  }
}
