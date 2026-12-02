import 'package:drift/drift.dart';

import '../../../core/services/finance_data_service.dart';
import '../../sms/data/database.dart';
import '../../sms/models/transaction_status.dart';
import '../../sms/models/transaction_type.dart';
import '../affordability/affordability_contracts.dart';
import '../core/phase3_formatters.dart';
import '../forecast/forecast_contracts.dart';
import 'essential_spend.dart';

/// App-state keys persisted in Drift's `app_states` table for Phase 3.
abstract final class Phase3AppStateKeys {
  static const String manualBalanceOverridePaise =
      'p3_manual_balance_override_paise';
  static const String savingsReservePaise = 'p3_savings_reserve_paise';
  static const String splitwiseConnected = 'p3_splitwise_connected';
  static const String splitwiseProfileName = 'p3_splitwise_profile_name';
  static const String splitwiseProfileEmail = 'p3_splitwise_profile_email';
  static const String splitwiseSettingsJson = 'p3_splitwise_settings_json';
  static const String splitwiseLastSyncedAt = 'p3_splitwise_last_synced_at';
  static const String backupLastAt = 'p3_backup_last_at';
  static const String backupLastSizeBytes = 'p3_backup_last_size_bytes';
}

/// Typed read/write helper backed by Drift's `app_states` table.
class Phase3AppStateStore {
  final AppDatabase _db;
  final Clock _clock;

  const Phase3AppStateStore(this._db, {Clock clock = DateTime.now})
    : _clock = clock;

  Future<String?> getString(String key) async {
    final rows = await _db
        .customSelect(
          'SELECT value FROM app_states WHERE key = ? LIMIT 1',
          variables: <Variable>[Variable.withString(key)],
        )
        .get();
    if (rows.isEmpty) return null;
    return rows.first.data['value'] as String?;
  }

  Future<void> setString(String key, String value) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db.customStatement(
      '''INSERT INTO app_states (key, value, updated_at)
         VALUES (?, ?, ?)
         ON CONFLICT(key) DO UPDATE SET
           value = excluded.value,
           updated_at = excluded.updated_at''',
      <Object?>[key, value, nowMs],
    );
  }

  Future<int?> getInt(String key) async {
    final raw = await getString(key);
    if (raw == null) return null;
    return int.tryParse(raw.trim());
  }

  Future<void> setInt(String key, int value) =>
      setString(key, value.toString());

  Future<void> remove(String key) async {
    await _db.customStatement(
      'DELETE FROM app_states WHERE key = ?',
      <Object?>[key],
    );
  }
}

/// Unified financial state shared across Forecast, Affordability, Wishlist,
/// and Settlement screens so Safe Headroom matches to the single paise.
class Phase3CashflowSnapshot {
  final int detectedBalancePaise;
  final int? manualBalanceOverridePaise;
  final int savingsReservePaise;
  final int upcomingBillsPaise;
  final int splitwiseDuesPaise;
  final int upcomingTotalPaise;
  final int safeHeadroomPaise;
  final DateTime balanceAsOf;
  final DateTime? predictedSalaryDate;
  final bool splitwiseConnected;
  final List<ScheduledOutflow> outflows;
  final List<AffordabilityBreakdownItem> billsBreakdown;
  final List<AffordabilityBreakdownItem> splitwiseBreakdown;

  /// Average monthly spending in essential categories (food, groceries,
  /// travel, bills), set aside for the next 30 days like Splitwise dues.
  final EssentialSpendEstimate essentialSpend;

  const Phase3CashflowSnapshot({
    required this.detectedBalancePaise,
    required this.manualBalanceOverridePaise,
    required this.savingsReservePaise,
    required this.upcomingBillsPaise,
    required this.splitwiseDuesPaise,
    required this.upcomingTotalPaise,
    required this.safeHeadroomPaise,
    required this.balanceAsOf,
    required this.predictedSalaryDate,
    required this.splitwiseConnected,
    required this.outflows,
    required this.billsBreakdown,
    required this.splitwiseBreakdown,
    this.essentialSpend = EssentialSpendEstimate.empty,
  });

  int get essentialSpendPaise => essentialSpend.forDays(30);

  int get effectiveBalancePaise =>
      manualBalanceOverridePaise ?? detectedBalancePaise;
}

/// Authoritative Phase 3 cashflow & headroom calculator backed by real Drift tables.
class Phase3CashflowCalculator {
  final AppDatabase db;
  final Future<List<FinanceAccount>> Function() accountsLoader;
  final Clock clock;

  const Phase3CashflowCalculator({
    required this.db,
    Future<List<FinanceAccount>> Function()? accountsLoader,
    this.clock = DateTime.now,
  }) : accountsLoader = accountsLoader ?? _defaultAccountsLoader;

  static Future<List<FinanceAccount>> _defaultAccountsLoader() async {
    final cached = await FinanceDataService.getCachedAccounts();
    if (cached.isNotEmpty) return cached;
    return FinanceDataService.loadAccounts();
  }

  Future<Phase3CashflowSnapshot> compute() async {
    final now = clock().toLocal();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final windowEnd = startOfToday.add(const Duration(days: 30));
    final stateStore = Phase3AppStateStore(db, clock: clock);

    // 1. Account balances
    var accounts = const <FinanceAccount>[];
    try {
      accounts = await accountsLoader();
    } catch (_) {
      accounts = const <FinanceAccount>[];
    }
    final depositAccounts = accounts.where((a) => a.isDepositAccount).toList();
    final detectedBalancePaise = depositAccounts.fold<int>(
      0,
      (sum, acc) => sum + ((acc.latestBalance ?? 0.0) * 100).round(),
    );
    DateTime balanceAsOf = now;
    var hasAccountTimestamp = false;
    for (final acc in depositAccounts) {
      final updated = acc.balanceUpdatedAt?.toLocal();
      if (updated != null &&
          (!hasAccountTimestamp || updated.isAfter(balanceAsOf))) {
        balanceAsOf = updated;
        hasAccountTimestamp = true;
      }
    }

    final manualOverride =
        await stateStore.getInt(Phase3AppStateKeys.manualBalanceOverridePaise);
    final savingsReserve =
        (await stateStore.getInt(Phase3AppStateKeys.savingsReservePaise) ?? 0)
            .clamp(0, 1000000000000);
    final splitwiseConnected =
        (await stateStore.getString(Phase3AppStateKeys.splitwiseConnected)) ==
            'true';

    // 2. Confirmed transactions for auto-matching and salary estimation
    final confirmedDebits = await _loadConfirmedTransactions(isDebit: true);
    await _autoMatchScheduledOutflows(confirmedDebits, now);

    // 3. Scheduled outflows from Drift
    final manualOutflows = await _loadManualOutflows(startOfToday);

    // 4. Phase 2 recurring patterns (skip duplicates already covered manually)
    final recurringOutflows =
        await _loadNonDuplicateRecurringOutflows(manualOutflows, startOfToday);

    // 5. Splitwise dues (groups + ungrouped friend debts)
    final splitwiseResult = await _loadSplitwiseDues(startOfToday);

    // Combine all outflows cleanly
    final allOutflows = <ScheduledOutflow>[
      ...manualOutflows,
      ...recurringOutflows,
      ...splitwiseResult.outflows,
    ]..sort((a, b) {
      int rank(OutflowStatus s) => switch (s) {
        OutflowStatus.overdue => 0,
        OutflowStatus.scheduled => 1,
        OutflowStatus.skipped => 2,
        OutflowStatus.paid => 3,
      };
      final r = rank(a.status).compareTo(rank(b.status));
      if (r != 0) return r;
      return a.dueDate.compareTo(b.dueDate);
    });

    // 6. Bills & EMIs due within upcoming 30 days (including overdue)
    final billsBreakdown = <AffordabilityBreakdownItem>[];
    var upcomingBillsPaise = 0;
    for (final outflow in [...manualOutflows, ...recurringOutflows]) {
      final isActive = outflow.status == OutflowStatus.scheduled ||
          outflow.status == OutflowStatus.overdue;
      if (!isActive) continue;
      final dueDay = DateTime(
        outflow.dueDate.year,
        outflow.dueDate.month,
        outflow.dueDate.day,
      );
      if (dueDay.isAfter(windowEnd)) continue;
      upcomingBillsPaise += outflow.amountPaise;
      billsBreakdown.add(
        AffordabilityBreakdownItem(
          id: outflow.id,
          title: outflow.title,
          amountPaise: outflow.amountPaise,
          dueDate: outflow.dueDate,
          isBlocking: true,
        ),
      );
    }

    // 6b. Everyday essential spending expected over the same 30 days.
    final essentialSpend = await EssentialSpendCalculator(
      db: db,
      clock: clock,
    ).compute();

    final effectiveBalance = manualOverride ?? detectedBalancePaise;
    final splitwiseDues = splitwiseResult.totalDuesPaise;
    final upcomingTotal = upcomingBillsPaise + splitwiseDues;
    final safeHeadroom =
        effectiveBalance -
        upcomingBillsPaise -
        splitwiseDues -
        essentialSpend.forDays(30) -
        savingsReserve;

    // 7. Next expected salary/income date (>= ₹10,000 credit)
    final salaryDate = await _estimateNextSalaryDate(now);

    return Phase3CashflowSnapshot(
      detectedBalancePaise: detectedBalancePaise,
      manualBalanceOverridePaise: manualOverride,
      savingsReservePaise: savingsReserve,
      upcomingBillsPaise: upcomingBillsPaise,
      splitwiseDuesPaise: splitwiseDues,
      upcomingTotalPaise: upcomingTotal,
      safeHeadroomPaise: safeHeadroom,
      balanceAsOf: balanceAsOf,
      predictedSalaryDate: salaryDate,
      splitwiseConnected: splitwiseConnected,
      outflows: allOutflows,
      billsBreakdown: billsBreakdown,
      splitwiseBreakdown: splitwiseResult.breakdown,
      essentialSpend: essentialSpend,
    );
  }

  Future<List<Transaction>> _loadConfirmedTransactions({
    required bool isDebit,
  }) async {
    final targetType =
        isDebit ? TransactionType.debit.name : TransactionType.credit.name;
    final query = db.select(db.transactions)
      ..where(
        (t) =>
            t.status.equals(TransactionStatus.confirmed.name) &
            t.type.equals(targetType),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    return query.get();
  }

  Future<void> _autoMatchScheduledOutflows(
    List<Transaction> confirmedDebits,
    DateTime now,
  ) async {
    if (confirmedDebits.isEmpty) return;
    final rows = await db
        .customSelect(
          "SELECT id, title, amount_paise, due_date FROM scheduled_outflows WHERE status = 'scheduled' AND auto_match_sms = 1",
        )
        .get();
    if (rows.isEmpty) return;

    final nowMs = now.toUtc().millisecondsSinceEpoch;
    for (final row in rows) {
      final id = row.read<String>('id');
      final title = normalizeMatchText(row.read<String>('title'));
      final amountPaise = row.read<int>('amount_paise');
      final dueDate = DateTime.fromMillisecondsSinceEpoch(
        row.read<int>('due_date'),
        isUtc: true,
      ).toLocal();
      if (title.isEmpty || amountPaise <= 0) continue;

      final matched = confirmedDebits.any((tx) {
        final txLocal = tx.date.toLocal();
        final dayDiff =
            (DateTime(txLocal.year, txLocal.month, txLocal.day)
                    .difference(DateTime(dueDate.year, dueDate.month, dueDate.day))
                    .inDays)
                .abs();
        if (dayDiff > 3) return false;
        final amountDelta = (tx.amountPaise - amountPaise).abs();
        if (amountDelta > (amountPaise * 0.05).round() + 100) return false;
        final partyNorm = normalizeMatchText(
          tx.normalizedParty.isEmpty ? tx.party : tx.normalizedParty,
        );
        return partyNorm.isNotEmpty &&
            (partyNorm.contains(title) || title.contains(partyNorm));
      });

      if (matched) {
        await db.customStatement(
          "UPDATE scheduled_outflows SET status = 'paid', updated_at = ? WHERE id = ?",
          <Object?>[nowMs, id],
        );
      }
    }
  }

  Future<List<ScheduledOutflow>> _loadManualOutflows(
    DateTime startOfToday,
  ) async {
    final rows = await db
        .customSelect('SELECT * FROM scheduled_outflows ORDER BY due_date ASC')
        .get();
    return rows.map((row) {
      final due = _readDate(row.data['due_date']);
      final storedStatus = _enumOrDefault(
        OutflowStatus.values,
        row.read<String>('status'),
        OutflowStatus.scheduled,
      );
      final dueDay = DateTime(due.year, due.month, due.day);
      final effectiveStatus = storedStatus == OutflowStatus.scheduled &&
              dueDay.isBefore(startOfToday)
          ? OutflowStatus.overdue
          : storedStatus;
      return ScheduledOutflow(
        id: row.read<String>('id'),
        title: row.read<String>('title'),
        category: row.read<String>('category'),
        amountPaise: row.read<int>('amount_paise'),
        dueDate: due,
        billingDay: row.read<int>('billing_day'),
        frequency: _enumOrDefault(
          OutflowFrequency.values,
          row.read<String>('frequency'),
          OutflowFrequency.monthly,
        ),
        paymentMode: _enumOrDefault(
          OutflowPaymentMode.values,
          row.read<String>('payment_mode'),
          OutflowPaymentMode.autoDebit,
        ),
        status: effectiveStatus,
        reminderEnabled: _readBool(row.data['reminder_enabled'], true),
        reminderDaysBefore: row.read<int>('reminder_days_before'),
        autoMatchSms: _readBool(row.data['auto_match_sms'], false),
        isSplitwiseOrigin: _readBool(row.data['is_splitwise_origin'], false),
        notes: row.data['notes'] as String?,
      );
    }).toList();
  }

  Future<List<ScheduledOutflow>> _loadNonDuplicateRecurringOutflows(
    List<ScheduledOutflow> manualOutflows,
    DateTime startOfToday,
  ) async {
    final rows = await db
        .customSelect(
          "SELECT * FROM recurring_patterns WHERE status != 'ignored'",
        )
        .get();
    final horizonEnd = startOfToday.add(const Duration(days: 30));
    final earliestCutoff = startOfToday.subtract(const Duration(days: 7));
    final result = <ScheduledOutflow>[];

    for (final row in rows) {
      final id = row.read<int>('id');
      final merchant = row.read<String>('merchant').trim();
      final amountPaise = row.read<int>('amount');
      final intervalDays = row.read<int>('interval_days');
      final nextDue = _readDate(row.data['next_expected_date']);
      if (merchant.isEmpty || amountPaise <= 0) continue;

      final nextDueDay = DateTime(nextDue.year, nextDue.month, nextDue.day);
      if (nextDueDay.isAfter(horizonEnd) ||
          nextDueDay.isBefore(earliestCutoff)) {
        continue;
      }

      final normMerchant = normalizeMatchText(merchant);
      final hasManual = manualOutflows.any((m) {
        final normTitle = normalizeMatchText(m.title);
        final closeAmt =
            (m.amountPaise - amountPaise).abs() <= (amountPaise * 0.05).round();
        return closeAmt &&
            (normTitle.contains(normMerchant) ||
                normMerchant.contains(normTitle));
      });
      if (hasManual) continue;

      final frequency = intervalDays <= 10
          ? OutflowFrequency.weekly
          : intervalDays <= 45
              ? OutflowFrequency.monthly
              : intervalDays <= 120
                  ? OutflowFrequency.quarterly
                  : OutflowFrequency.yearly;

      result.add(
        ScheduledOutflow(
          id: 'rec_$id',
          title: merchant,
          category: 'Recurring',
          amountPaise: amountPaise,
          dueDate: nextDue,
          billingDay: nextDue.day.clamp(1, 28),
          frequency: frequency,
          paymentMode: OutflowPaymentMode.autoDebit,
          status: nextDueDay.isBefore(startOfToday)
              ? OutflowStatus.overdue
              : OutflowStatus.scheduled,
          reminderEnabled: true,
          reminderDaysBefore: 2,
          autoMatchSms: true,
        ),
      );
    }
    return result;
  }

  Future<
      ({
        int totalDuesPaise,
        List<ScheduledOutflow> outflows,
        List<AffordabilityBreakdownItem> breakdown,
      })> _loadSplitwiseDues(DateTime startOfToday) async {
    final groupRows = await db
        .customSelect('SELECT * FROM splitwise_groups')
        .get();
    final friendRows = await db
        .customSelect('SELECT * FROM splitwise_friends')
        .get();

    final groupsById = <String, String>{};
    final groupDueById = <String, DateTime?>{};
    for (final g in groupRows) {
      final gid = g.read<String>('id');
      groupsById[gid] = g.read<String>('name');
      final rawDue = g.data['next_due_date'];
      groupDueById[gid] = rawDue == null ? null : _readDate(rawDue);
    }

    final owedByGroup = <String, int>{};
    final ungroupedDues = <({String id, String name, int owedPaise})>[];
    var totalDuesPaise = 0;

    for (final f in friendRows) {
      final fid = f.read<String>('id');
      final fname = f.read<String>('name');
      final groupId = f.data['group_id'] as String?;
      final net = f.read<int>('net_balance_paise');
      if (net >= 0) continue;
      final owed = -net;
      totalDuesPaise += owed;
      if (groupId != null && groupsById.containsKey(groupId)) {
        owedByGroup[groupId] = (owedByGroup[groupId] ?? 0) + owed;
      } else {
        ungroupedDues.add((id: fid, name: fname, owedPaise: owed));
      }
    }

    final outflows = <ScheduledOutflow>[];
    final breakdown = <AffordabilityBreakdownItem>[];
    final fallbackDue = startOfToday.add(const Duration(days: 5));

    for (final entry in owedByGroup.entries) {
      final name = groupsById[entry.key] ?? 'Splitwise group';
      final due = groupDueById[entry.key] ?? fallbackDue;
      final dueDay = DateTime(due.year, due.month, due.day);
      final title = '$name · Splitwise';
      outflows.add(
        ScheduledOutflow(
          id: 'sw_group_${entry.key}',
          title: title,
          category: 'Shared Bills',
          amountPaise: entry.value,
          dueDate: due,
          billingDay: due.day.clamp(1, 28),
          frequency: OutflowFrequency.monthly,
          paymentMode: OutflowPaymentMode.splitwise,
          status: dueDay.isBefore(startOfToday)
              ? OutflowStatus.overdue
              : OutflowStatus.scheduled,
          reminderEnabled: true,
          reminderDaysBefore: 2,
          isSplitwiseOrigin: true,
        ),
      );
      breakdown.add(
        AffordabilityBreakdownItem(
          id: 'sw_group_${entry.key}',
          title: name,
          amountPaise: entry.value,
          dueDate: due,
          isBlocking: true,
        ),
      );
    }

    for (final item in ungroupedDues) {
      final title = '${item.name} · Splitwise';
      outflows.add(
        ScheduledOutflow(
          id: 'sw_friend_${item.id}',
          title: title,
          category: 'Shared Bills',
          amountPaise: item.owedPaise,
          dueDate: fallbackDue,
          billingDay: fallbackDue.day.clamp(1, 28),
          frequency: OutflowFrequency.monthly,
          paymentMode: OutflowPaymentMode.splitwise,
          status: OutflowStatus.scheduled,
          reminderEnabled: true,
          reminderDaysBefore: 2,
          isSplitwiseOrigin: true,
        ),
      );
      breakdown.add(
        AffordabilityBreakdownItem(
          id: 'sw_friend_${item.id}',
          title: item.name,
          amountPaise: item.owedPaise,
          dueDate: fallbackDue,
          isBlocking: true,
        ),
      );
    }

    return (
      totalDuesPaise: totalDuesPaise,
      outflows: outflows,
      breakdown: breakdown,
    );
  }

  Future<DateTime?> _estimateNextSalaryDate(DateTime now) async {
    final credits = await _loadConfirmedTransactions(isDebit: false);
    final salaryLike = credits.where((c) => c.amountPaise >= 1000000).toList();
    if (salaryLike.isEmpty) return null;
    final latest = salaryLike.first.date.toLocal();
    final safeDay = latest.day.clamp(1, 28);
    var nextDate = DateTime(now.year, now.month, safeDay);
    final today = DateTime(now.year, now.month, now.day);
    if (!nextDate.isAfter(today)) {
      nextDate = DateTime(now.year, now.month + 1, safeDay);
    }
    return nextDate;
  }

  static String normalizeMatchText(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static DateTime readDate(Object? val) => _readDate(val);

  static DateTime _readDate(Object? val) {
    if (val is int) {
      if (val < 10000000000) {
        return DateTime.fromMillisecondsSinceEpoch(
          val * 1000,
          isUtc: true,
        ).toLocal();
      }
      return DateTime.fromMillisecondsSinceEpoch(val, isUtc: true).toLocal();
    }
    if (val is String) {
      return DateTime.tryParse(val)?.toLocal() ?? DateTime.now();
    }
    if (val is DateTime) return val.toLocal();
    return DateTime.now();
  }

  static bool _readBool(Object? val, bool fallback) {
    if (val is bool) return val;
    if (val is int) return val != 0;
    return fallback;
  }

  static T _enumOrDefault<T extends Enum>(
    List<T> values,
    String raw,
    T fallback,
  ) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}
