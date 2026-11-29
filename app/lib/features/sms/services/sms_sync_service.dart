import 'dart:async';
import 'dart:math' as math;

import 'package:another_telephony/telephony.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/transaction_repository.dart';
import '../models/parsed_transaction.dart';
import '../models/raw_sms_message.dart';
import '../presentation/controllers/popup_queue_controller.dart';
import 'background_sms_handler.dart';
import 'incoming_sms_importer.dart';
import 'payment_popup.dart';
import 'sms_pipeline.dart';
import 'sms_reader.dart';

class FullImportResult {
  final ScanResult scan;
  final ScanInsertResult insert;
  const FullImportResult(this.scan, this.insert);
}

class SmsSyncService with WidgetsBindingObserver {
  SmsSyncService._();
  static final instance = SmsSyncService._();

  static const _maxCatchUpPopups = 3;
  static const _paymentMethodBackfillKey = 'paymentMethodBackfillV1';
  final repository = TransactionRepository();
  final reader = const SmsReader();
  final popups = PopupQueueController();
  Future<void> _queue = Future<void>.value();
  int _attachedShells = 0;
  bool _listening = false;

  Future<void> attach() async {
    _attachedShells++;
    if (_attachedShells == 1) WidgetsBinding.instance.addObserver(this);
    await refresh();
  }

  void detach() {
    if (_attachedShells == 0) return;
    _attachedShells--;
    if (_attachedShells == 0) {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  Future<void> refresh() async {
    await _ensureListening();
    await syncNewMessages();
    await _backfillPaymentMethodsOnce();
  }

  Future<void> _backfillPaymentMethodsOnce() {
    return _serialized(() async {
      if (!await _hasPermission) return;
      if (await repository.getAppState(_paymentMethodBackfillKey) != null) {
        return;
      }
      final messages = await reader.fetchInboxMessages();
      final scan = await compute(_processInBackground, messages);
      final updated = await repository.fillMissingPaymentMethods(
        scan.transactions,
      );
      await repository.setAppState(_paymentMethodBackfillKey, '$updated');
    });
  }

  bool get _started => _attachedShells > 0;

  Future<bool> get _hasPermission async {
    try {
      return await Permission.sms.isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<void> ensureListening() => _ensureListening();

  Future<void> _ensureListening() async {
    if (_listening || !await _hasPermission) return;
    try {
      Telephony.instance.listenIncomingSms(
        onNewMessage: _onIncomingSms,
        onBackgroundMessage: onBackgroundSms,
      );
      _listening = true;
    } catch (error) {
      debugPrint('Could not listen for incoming SMS (${error.runtimeType})');
    }
  }

  void _onIncomingSms(SmsMessage message) {
    if (!_started) return;
    debugPrint('FinSight received live SMS');
    unawaited(_handleLiveSms(SmsReader.fromTelephony(message)));
  }

  Future<void> _handleLiveSms(RawSmsMessage raw) async {
    ParsedTransaction? stored;
    await _serialized(() async {
      stored = await IncomingSmsImporter(repository).import(raw);
      await _advanceLastChecked([raw]);
    });
    final tx = stored;
    if (tx?.id == null) {
      debugPrint('Live SMS was not recognized as a completed transaction');
      return;
    }
    await PaymentPopup.waitUntilDue(raw.date);
    final isForeground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    debugPrint(
      'Live payment ${tx!.id} ready after ${PaymentPopup.delay.inSeconds}s; '
      'foreground=$isForeground',
    );
    if (isForeground) {
      popups.enqueue(tx);
    } else {
      await PaymentPopup.show(tx.id!, repository, transaction: tx);
    }
  }

  Future<void> syncNewMessages() => _serialized(() async {
        if (!_started || !await _hasPermission) return;
        final since = await repository.getLastCheckedSmsTimestamp();
        final messages = await reader.fetchInboxMessages(sinceMillis: since);
        if (messages.isEmpty) return;
        final scan = await compute(_processInBackground, messages);
        final toInsert = <ParsedTransaction>[];
        final keysToLookup = <String>[];
        for (final tx in scan.transactions) {
          final key = TransactionRepository.computeDedupeKey(tx);
          if (await repository.findByDedupeKey(key) != null) continue;
          toInsert.add(tx);
          keysToLookup.add(key);
        }
        final newlyInserted = <ParsedTransaction>[];
        if (toInsert.isNotEmpty) {
          await repository.insertNewFromScan(toInsert);
          for (final key in keysToLookup) {
            final stored = await repository.findByDedupeKey(key);
            if (stored != null) newlyInserted.add(stored);
          }
        }
        await _advanceLastChecked(messages);
        final cutoff = DateTime.now().subtract(const Duration(hours: 24));
        final recentNew = newlyInserted
            .where((tx) => tx.date.isAfter(cutoff))
            .toList();
        if (since != null && recentNew.length <= _maxCatchUpPopups) {
          for (final tx in recentNew) {
            popups.enqueue(tx);
          }
        }
      });

  Future<FullImportResult> importFullInbox() {
    final completer = Completer<FullImportResult>();
    unawaited(_serialized(() async {
      try {
        final messages = await reader.fetchInboxMessages();
        await _ensureListening();
        final scan = await compute(_processInBackground, messages);
        final existingKeys = <String>{};
        for (final tx in scan.transactions) {
          final key = TransactionRepository.computeDedupeKey(tx);
          if (await repository.findByDedupeKey(key) != null) {
            existingKeys.add(key);
          }
        }
        final insert = await repository.insertNewFromScan(scan.transactions);
        await _advanceLastChecked(messages);
        final cutoff = DateTime.now().subtract(const Duration(hours: 24));
        final recentCandidates = scan.transactions
            .where((tx) => tx.date.isAfter(cutoff))
            .toList();
        if (recentCandidates.length <= _maxCatchUpPopups) {
          for (final tx in recentCandidates) {
            final key = TransactionRepository.computeDedupeKey(tx);
            if (existingKeys.contains(key)) continue;
            final stored = await repository.findByDedupeKey(key);
            if (stored != null) popups.enqueue(stored);
          }
        }
        completer.complete(FullImportResult(scan, insert));
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    }));
    return completer.future;
  }

  Future<void> _advanceLastChecked(List<RawSmsMessage> messages) async {
    if (messages.isEmpty) return;
    final newest = messages
        .map((message) => message.date.millisecondsSinceEpoch)
        .reduce(math.max);
    final previous = await repository.getLastCheckedSmsTimestamp() ?? 0;
    if (newest > previous) {
      await repository.setLastCheckedSmsTimestamp(newest);
    }
  }

  Future<void> _serialized(Future<void> Function() task) {
    final next = _queue.then((_) => task()).catchError((error) {
      debugPrint('SMS sync failed (${error.runtimeType})');
    });
    _queue = next;
    return next;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _started) {
      repository.notifyExternalChanges();
      unawaited(refresh());
    }
  }
}

ScanResult _processInBackground(List<RawSmsMessage> messages) =>
    SmsPipeline().processMessages(messages);
