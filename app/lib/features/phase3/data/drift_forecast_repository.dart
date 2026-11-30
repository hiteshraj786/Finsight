import 'package:drift/drift.dart';

import '../../../core/services/finance_data_service.dart';
import '../../sms/data/database.dart';
import '../core/phase3_formatters.dart';
import '../forecast/forecast_contracts.dart';
import 'phase3_cashflow_engine.dart';

/// SQLite-backed implementation of [ForecastRepository] synced with real
/// accounts, Phase 2 recurring patterns, confirmed SMS debits, and Splitwise dues.
class DriftForecastRepository implements ForecastRepository {
  final AppDatabase _db;
  final Phase3CashflowCalculator _calculator;
  final Clock _clock;

  DriftForecastRepository({
    AppDatabase? database,
    Future<List<FinanceAccount>> Function()? accountsLoader,
    Clock clock = DateTime.now,
  }) : _db = database ?? AppDatabase.instance,
       _clock = clock,
       _calculator = Phase3CashflowCalculator(
         db: database ?? AppDatabase.instance,
         accountsLoader: accountsLoader,
         clock: clock,
       );

  @override
  Future<ForecastSnapshot> loadSnapshot() async {
    final cashflow = await _calculator.compute();
    final now = _clock().toLocal();
    final isStale = now.difference(cashflow.balanceAsOf).inHours >= 24;
    final syncLabel = cashflow.splitwiseConnected
        ? 'Synced with accounts & Splitwise'
        : 'Synced with local accounts';

    return ForecastSnapshot(
      currentBalancePaise: cashflow.effectiveBalancePaise,
      safeHeadroomPaise: cashflow.safeHeadroomPaise,
      upcomingTotalPaise: cashflow.upcomingTotalPaise,
      asOf: cashflow.balanceAsOf,
      syncLabel: syncLabel,
      isStale: isStale,
      outflows: cashflow.outflows,
    );
  }

  @override
  Future<void> saveOutflow(ScheduledOutflow outflow) async {
    final title = outflow.title.trim();
    if (title.isEmpty || title.length > 120) {
      throw ArgumentError.value(
        outflow.title,
        'title',
        'Outflow name must be 1 to 120 characters.',
      );
    }
    if (outflow.amountPaise <= 0 || outflow.amountPaise > 100000000000) {
      throw ArgumentError.value(
        outflow.amountPaise,
        'amountPaise',
        'Amount must be positive.',
      );
    }
    if (outflow.billingDay < 1 || outflow.billingDay > 31) {
      throw ArgumentError.value(
        outflow.billingDay,
        'billingDay',
        'Billing day must be between 1 and 31.',
      );
    }

    final cleanCategory = outflow.category.trim().isEmpty
        ? 'Bills & Utilities'
        : outflow.category.trim();
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final dueMs = outflow.dueDate.toUtc().millisecondsSinceEpoch;
    final cleanId = outflow.id.trim().isEmpty
        ? 'outflow_$nowMs'
        : outflow.id.trim();

    await _db.customStatement(
      '''INSERT INTO scheduled_outflows (
           id, title, category, amount_paise, due_date, billing_day,
           frequency, payment_mode, status, reminder_enabled,
           reminder_days_before, auto_match_sms, is_splitwise_origin,
           notes, created_at, updated_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(id) DO UPDATE SET
           title = excluded.title,
           category = excluded.category,
           amount_paise = excluded.amount_paise,
           due_date = excluded.due_date,
           billing_day = excluded.billing_day,
           frequency = excluded.frequency,
           payment_mode = excluded.payment_mode,
           status = excluded.status,
           reminder_enabled = excluded.reminder_enabled,
           reminder_days_before = excluded.reminder_days_before,
           auto_match_sms = excluded.auto_match_sms,
           is_splitwise_origin = excluded.is_splitwise_origin,
           notes = excluded.notes,
           updated_at = excluded.updated_at''',
      <Object?>[
        cleanId,
        title,
        cleanCategory,
        outflow.amountPaise,
        dueMs,
        outflow.billingDay,
        outflow.frequency.name,
        outflow.paymentMode.name,
        outflow.status.name,
        outflow.reminderEnabled ? 1 : 0,
        outflow.reminderDaysBefore.clamp(0, 30),
        outflow.autoMatchSms ? 1 : 0,
        outflow.isSplitwiseOrigin ? 1 : 0,
        outflow.notes,
        nowMs,
        nowMs,
      ],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> markPaid(String id) async {
    if (id.startsWith('sw_group_') || id.startsWith('sw_friend_')) {
      throw StateError(
        'Use Splitwise Settle Up to mark shared group dues as paid.',
      );
    }
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    if (id.startsWith('rec_')) {
      final recId = int.tryParse(id.substring('rec_'.length));
      if (recId == null) return;
      await _advanceRecurringCycle(recId, nowMs);
      FinanceDataService.changes.value++;
      return;
    }

    await _db.customStatement(
      "UPDATE scheduled_outflows SET status = 'paid', updated_at = ? WHERE id = ?",
      <Object?>[nowMs, id],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> skipCycle(String id) async {
    if (id.startsWith('sw_group_') || id.startsWith('sw_friend_')) {
      throw StateError('Splitwise dues cannot be skipped from Forecast.');
    }
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    if (id.startsWith('rec_')) {
      final recId = int.tryParse(id.substring('rec_'.length));
      if (recId == null) return;
      await _advanceRecurringCycle(recId, nowMs);
      FinanceDataService.changes.value++;
      return;
    }

    final rows = await _db
        .customSelect(
          'SELECT frequency, due_date, billing_day FROM scheduled_outflows WHERE id = ? LIMIT 1',
          variables: <Variable>[Variable.withString(id)],
        )
        .get();
    if (rows.isEmpty) return;

    await _db.customStatement(
      "UPDATE scheduled_outflows SET status = 'skipped', updated_at = ? WHERE id = ?",
      <Object?>[nowMs, id],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> deleteOutflow(String id) async {
    if (id.startsWith('sw_group_') || id.startsWith('sw_friend_')) {
      throw StateError(
        'Settle or manage shared dues inside the Splitwise hub.',
      );
    }
    if (id.startsWith('rec_')) {
      final recId = int.tryParse(id.substring('rec_'.length));
      if (recId == null) return;
      await _db.customStatement(
        "UPDATE recurring_patterns SET status = 'ignored' WHERE id = ?",
        <Object?>[recId],
      );
      FinanceDataService.changes.value++;
      return;
    }

    await _db.customStatement(
      'DELETE FROM scheduled_outflows WHERE id = ?',
      <Object?>[id],
    );
    FinanceDataService.changes.value++;
  }

  Future<void> _advanceRecurringCycle(int recId, int nowMs) async {
    final rows = await _db
        .customSelect(
          'SELECT interval_days, next_expected_date FROM recurring_patterns WHERE id = ? LIMIT 1',
          variables: <Variable>[Variable.withInt(recId)],
        )
        .get();
    if (rows.isEmpty) return;
    final intervalDays = rows.first.read<int>('interval_days').clamp(1, 366);
    final rawDue = rows.first.data['next_expected_date'];
    final currentDue = Phase3CashflowCalculator.readDate(rawDue);
    final nextDue = currentDue.add(Duration(days: intervalDays));
    await _db.customStatement(
      'UPDATE recurring_patterns SET next_expected_date = ?, last_seen_at = ? WHERE id = ?',
      <Object?>[nextDue.toUtc().millisecondsSinceEpoch, nowMs, recId],
    );
  }
}
