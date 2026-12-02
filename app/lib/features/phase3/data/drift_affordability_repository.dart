import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../../core/services/finance_data_service.dart';
import '../../insights/data/insight_notification_service.dart';
import '../../sms/data/database.dart';
import '../affordability/affordability_contracts.dart';
import '../core/phase3_formatters.dart';
import 'phase3_cashflow_engine.dart';

/// SQLite-backed implementation of [AffordabilityRepository] using the unified
/// [Phase3CashflowCalculator] and persisted reserve / balance overrides.
class DriftAffordabilityRepository implements AffordabilityRepository {
  final AppDatabase _db;
  final Phase3CashflowCalculator _calculator;
  final Phase3AppStateStore _stateStore;

  DriftAffordabilityRepository({
    AppDatabase? database,
    Future<List<FinanceAccount>> Function()? accountsLoader,
    Clock clock = DateTime.now,
  }) : _db = database ?? AppDatabase.instance,
       _calculator = Phase3CashflowCalculator(
         db: database ?? AppDatabase.instance,
         accountsLoader: accountsLoader,
         clock: clock,
       ),
       _stateStore = Phase3AppStateStore(
         database ?? AppDatabase.instance,
         clock: clock,
       );

  @override
  Future<AffordabilityAssessment> evaluate({
    String? itemId,
    String? itemTitle,
    int? itemPricePaise,
  }) async {
    final cashflow = await _calculator.compute();

    String? resolvedItemId = itemId;
    String? resolvedTitle = itemTitle?.trim();
    int? resolvedPrice = itemPricePaise;
    DateTime? targetDate;

    // Resolve from wishlist if itemId given or if no explicit candidate selected.
    if (resolvedItemId != null && resolvedItemId.isNotEmpty) {
      final rows = await _db
          .customSelect(
            'SELECT * FROM wishlist_items WHERE id = ? LIMIT 1',
            variables: <Variable>[Variable.withString(resolvedItemId)],
          )
          .get();
      if (rows.isNotEmpty) {
        final r = rows.first;
        resolvedTitle =
            resolvedTitle != null && resolvedTitle.isNotEmpty
                ? resolvedTitle
                : r.read<String>('title');
        resolvedPrice ??= r.read<int>('price_paise');
        targetDate = _readDate(r.data['target_date']);
      }
    } else if ((resolvedTitle == null || resolvedTitle.isEmpty) &&
        resolvedPrice == null) {
      final rows = await _db
          .customSelect(
            '''SELECT * FROM wishlist_items
               WHERE is_purchased = 0
               ORDER BY CASE priority
                 WHEN 'high' THEN 0
                 WHEN 'medium' THEN 1
                 ELSE 2
               END, target_date ASC LIMIT 1''',
          )
          .get();
      if (rows.isNotEmpty) {
        final r = rows.first;
        resolvedItemId = r.read<String>('id');
        resolvedTitle = r.read<String>('title');
        resolvedPrice = r.read<int>('price_paise');
        targetDate = _readDate(r.data['target_date']);
      }
    }

    final price = (resolvedPrice ?? 0).clamp(0, 100000000000);
    final title =
        (resolvedTitle == null || resolvedTitle.isEmpty)
            ? 'Select an item to evaluate'
            : resolvedTitle;

    final leftAfter = cashflow.safeHeadroomPaise - price;
    final cashAfterBillsWithoutReserve =
        cashflow.effectiveBalancePaise -
        cashflow.upcomingBillsPaise -
        cashflow.splitwiseDuesPaise -
        cashflow.essentialSpendPaise -
        price;

    final minComfortBuffer = math.max(
      200000, // ₹2,000
      (cashflow.effectiveBalancePaise * 0.10).round(),
    );

    late final AffordabilityVerdict verdict;
    late final String reasoning;
    final blockers = <AffordabilityBreakdownItem>[];

    if (cashflow.effectiveBalancePaise <= 0 && price > 0) {
      verdict = AffordabilityVerdict.blocked;
      reasoning =
          'Add an account balance or tap Available cash balance above to set a manual override.';
      blockers.addAll(cashflow.billsBreakdown);
      blockers.addAll(cashflow.splitwiseBreakdown);
    } else if (price == 0) {
      verdict =
          cashflow.safeHeadroomPaise >= 0
              ? AffordabilityVerdict.safe
              : AffordabilityVerdict.blocked;
      reasoning =
          cashflow.safeHeadroomPaise >= 0
              ? 'Safe headroom is ready. Tap Change item above to evaluate any planned purchase.'
              : 'Upcoming bills and Splitwise dues exceed your current balance.';
      if (verdict == AffordabilityVerdict.blocked) {
        blockers.addAll(cashflow.billsBreakdown);
        blockers.addAll(cashflow.splitwiseBreakdown);
      }
    } else if (leftAfter >= 0) {
      if (leftAfter >= minComfortBuffer) {
        verdict = AffordabilityVerdict.safe;
        reasoning =
            'Comfortable buffer remains after covering upcoming bills, Splitwise dues, everyday essentials, and savings reserve.';
      } else {
        verdict = AffordabilityVerdict.caution;
        reasoning =
            'Affordable after bills & reserve, though it leaves a tight cushion for unexpected expenses.';
      }
    } else if (cashAfterBillsWithoutReserve >= 0) {
      verdict = AffordabilityVerdict.caution;
      reasoning =
          'Covers upcoming bills & dues only by dipping into your protected savings reserve.';
    } else {
      verdict = AffordabilityVerdict.blocked;
      reasoning =
          'Insufficient balance after reserving upcoming bills, Splitwise dues, everyday essentials, and savings reserve.';
      blockers.addAll(cashflow.billsBreakdown);
      blockers.addAll(cashflow.splitwiseBreakdown);
    }

    final emiMonthly =
        (verdict != AffordabilityVerdict.safe && price >= 300000)
            ? (price / 6).round()
            : null;

    return AffordabilityAssessment(
      itemId: resolvedItemId,
      itemTitle: title,
      itemPricePaise: price,
      includeTaxNote: true,
      currentBalancePaise: cashflow.detectedBalancePaise,
      balanceAsOf: cashflow.balanceAsOf,
      manualBalanceOverridePaise: cashflow.manualBalanceOverridePaise,
      savingsReservePaise: cashflow.savingsReservePaise,
      upcomingBillsPaise: cashflow.upcomingBillsPaise,
      splitwiseDuesPaise: cashflow.splitwiseDuesPaise,
      essentialSpendPaise: cashflow.essentialSpendPaise,
      essentialBreakdown: [
        for (final entry in cashflow.essentialSpend.monthlyByCategory.entries)
          if (entry.value > 0)
            AffordabilityBreakdownItem(
              id: 'essential_${entry.key}',
              title: '${entry.key} (monthly average)',
              amountPaise: entry.value,
              isBlocking: false,
            ),
      ],
      leftAfterPurchasePaise: leftAfter,
      verdict: verdict,
      reasoning: reasoning,
      billsBreakdown: cashflow.billsBreakdown,
      splitwiseBreakdown: cashflow.splitwiseBreakdown,
      blockingObligations: blockers,
      targetAlertDate: targetDate ?? cashflow.predictedSalaryDate,
      emiMonthlyPaise: emiMonthly,
      salaryDate: cashflow.predictedSalaryDate,
    );
  }

  @override
  Future<void> updateSavingsReserve(int savingsReservePaise) async {
    if (savingsReservePaise < 0 || savingsReservePaise > 1000000000000) {
      throw ArgumentError.value(
        savingsReservePaise,
        'savingsReservePaise',
        'Savings reserve must be non-negative.',
      );
    }
    await _stateStore.setInt(
      Phase3AppStateKeys.savingsReservePaise,
      savingsReservePaise,
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> setManualBalanceOverride(int? overrideBalancePaise) async {
    if (overrideBalancePaise == null) {
      await _stateStore.remove(Phase3AppStateKeys.manualBalanceOverridePaise);
    } else {
      if (overrideBalancePaise < 0 || overrideBalancePaise > 1000000000000) {
        throw ArgumentError.value(
          overrideBalancePaise,
          'overrideBalancePaise',
          'Balance override must be non-negative.',
        );
      }
      await _stateStore.setInt(
        Phase3AppStateKeys.manualBalanceOverridePaise,
        overrideBalancePaise,
      );
    }
    FinanceDataService.changes.value++;
  }

  static DateTime _readDate(Object? val) {
    if (val is int) {
      return DateTime.fromMillisecondsSinceEpoch(val, isUtc: true).toLocal();
    }
    if (val is String) {
      return DateTime.tryParse(val)?.toLocal() ?? DateTime.now();
    }
    if (val is DateTime) return val.toLocal();
    return DateTime.now();
  }
}

/// SQLite-backed implementation of [WishlistRepository] linked directly to
/// live Safe Headroom from [Phase3CashflowCalculator].
class DriftWishlistRepository implements WishlistRepository {
  final AppDatabase _db;
  final Phase3CashflowCalculator _calculator;
  final Clock _clock;

  DriftWishlistRepository({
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
  Future<WishlistSnapshot> loadSnapshot() async {
    final cashflow = await _calculator.compute();
    final rows = await _db
        .customSelect(
          '''SELECT * FROM wishlist_items
             ORDER BY is_purchased ASC,
               CASE priority WHEN 'high' THEN 0 WHEN 'medium' THEN 1 ELSE 2 END,
               target_date ASC''',
        )
        .get();

    final items = rows.map((row) {
      return WishlistItem(
        id: row.read<String>('id'),
        title: row.read<String>('title'),
        pricePaise: row.read<int>('price_paise'),
        priority: _priorityOrDefault(row.read<String>('priority')),
        targetDate: DriftAffordabilityRepository._readDate(
          row.data['target_date'],
        ),
        alertWhenAffordable: _readBool(row.data['alert_when_affordable'], true),
        isPurchased: _readBool(row.data['is_purchased'], false),
        notes: row.data['notes'] as String?,
      );
    }).toList();

    return WishlistSnapshot(
      safeHeadroomPaise: cashflow.safeHeadroomPaise,
      asOf: _clock().toLocal(),
      items: items,
    );
  }

  @override
  Future<void> saveItem(WishlistItem item) async {
    final title = item.title.trim();
    if (title.isEmpty || title.length > 120) {
      throw ArgumentError.value(
        item.title,
        'title',
        'Item name must be 1 to 120 characters.',
      );
    }
    if (item.pricePaise <= 0 || item.pricePaise > 100000000000) {
      throw ArgumentError.value(
        item.pricePaise,
        'pricePaise',
        'Price must exceed ₹0.',
      );
    }
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final cleanId =
        item.id.trim().isEmpty ? 'wish_$nowMs' : item.id.trim();

    await _db.customStatement(
      '''INSERT INTO wishlist_items (
           id, title, price_paise, priority, target_date,
           alert_when_affordable, is_purchased, notes, created_at, updated_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(id) DO UPDATE SET
           title = excluded.title,
           price_paise = excluded.price_paise,
           priority = excluded.priority,
           target_date = excluded.target_date,
           alert_when_affordable = excluded.alert_when_affordable,
           is_purchased = excluded.is_purchased,
           notes = excluded.notes,
           updated_at = excluded.updated_at''',
      <Object?>[
        cleanId,
        title,
        item.pricePaise,
        item.priority.name,
        item.targetDate.toUtc().millisecondsSinceEpoch,
        item.alertWhenAffordable ? 1 : 0,
        item.isPurchased ? 1 : 0,
        item.notes,
        nowMs,
        nowMs,
      ],
    );

    if (item.alertWhenAffordable && !item.isPurchased) {
      try {
        final cashflow = await _calculator.compute();
        if (cashflow.safeHeadroomPaise >= item.pricePaise) {
          await InsightNotificationService.show(
            id: 800000 + cleanId.hashCode.abs() % 90000,
            title: 'Wishlist item affordable',
            body:
                '$title (${MoneyFormatter.format(item.pricePaise)}) fits inside your Safe headroom.',
            route: 'wishlist_ready:$cleanId',
          );
        }
      } catch (_) {
        // Notification failure must never break local save.
      }
    }
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> markPurchased(String id) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db.customStatement(
      'UPDATE wishlist_items SET is_purchased = 1, updated_at = ? WHERE id = ?',
      <Object?>[nowMs, id],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> deleteItem(String id) async {
    await _db.customStatement(
      'DELETE FROM wishlist_items WHERE id = ?',
      <Object?>[id],
    );
    FinanceDataService.changes.value++;
  }

  static WishlistPriority _priorityOrDefault(String raw) {
    for (final p in WishlistPriority.values) {
      if (p.name == raw) return p;
    }
    return WishlistPriority.medium;
  }

  static bool _readBool(Object? val, bool fallback) {
    if (val is bool) return val;
    if (val is int) return val != 0;
    return fallback;
  }
}
