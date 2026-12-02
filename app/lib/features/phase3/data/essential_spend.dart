import 'package:drift/drift.dart';

import '../../sms/data/database.dart';

/// Everyday spending the user will almost certainly keep doing (food, travel,
/// groceries, bills). Its monthly average is set aside in the cash flow
/// forecast and in "Can I afford this?", the same way Splitwise dues are, so
/// the answer does not assume the money for next month's groceries is free.
class EssentialSpendEstimate {
  /// Categories counted as essential, in the user's chosen order.
  final List<String> categories;

  /// Average monthly spend per category, in paise.
  final Map<String, int> monthlyByCategory;

  /// How many complete months the average is based on. 0 means there is less
  /// than a month of history, so the current month was scaled to 30 days.
  final int monthsSampled;

  const EssentialSpendEstimate({
    required this.categories,
    required this.monthlyByCategory,
    required this.monthsSampled,
  });

  static const empty = EssentialSpendEstimate(
    categories: [],
    monthlyByCategory: {},
    monthsSampled: 0,
  );

  int get monthlyTotalPaise =>
      monthlyByCategory.values.fold(0, (sum, value) => sum + value);

  /// Expected essential spending over [days] days.
  int forDays(int days) => (monthlyTotalPaise * days / 30).round();
}

/// Reads and saves which categories count as essential.
class EssentialCategories {
  EssentialCategories._();

  static const stateKey = 'p3_essential_categories';
  static const defaults = ['Food', 'Grocery', 'Travel', 'Bills'];

  static Future<List<String>> load(AppDatabase db) async {
    final rows = await db
        .customSelect(
          'SELECT value FROM app_states WHERE key = ? LIMIT 1',
          variables: [Variable.withString(stateKey)],
        )
        .get();
    final raw = rows.isEmpty ? null : rows.first.data['value'] as String?;
    if (raw == null) return defaults;
    return raw
        .split(',')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
  }

  static Future<void> save(AppDatabase db, List<String> categories) async {
    final value = categories
        .map((c) => c.replaceAll(',', ' ').trim())
        .where((c) => c.isNotEmpty)
        .join(',');
    await db.customStatement(
      '''INSERT INTO app_states (key, value, updated_at) VALUES (?, ?, ?)
         ON CONFLICT(key) DO UPDATE SET
           value = excluded.value, updated_at = excluded.updated_at''',
      [stateKey, value, DateTime.now().toUtc().millisecondsSinceEpoch],
    );
  }
}

class EssentialSpendCalculator {
  final AppDatabase db;
  final DateTime Function() clock;

  /// Up to this many complete months are averaged.
  static const maxMonths = 3;

  const EssentialSpendCalculator({required this.db, this.clock = DateTime.now});

  Future<EssentialSpendEstimate> compute() async {
    final categories = await EssentialCategories.load(db);
    if (categories.isEmpty) return EssentialSpendEstimate.empty;
    final wanted = {for (final c in categories) c.toLowerCase(): c};

    final now = clock().toLocal();
    final monthStart = DateTime(now.year, now.month);
    final rows = await db
        .customSelect(
          '''SELECT party, normalized_party, category, amount_paise, date
             FROM transactions
             WHERE status = 'confirmed' AND type = 'debit' AND date >= ?''',
          variables: [
            Variable.withDateTime(
              DateTime(now.year, now.month - maxMonths).toUtc(),
            ),
          ],
        )
        .get();
    final firstRows = await db
        .customSelect(
          "SELECT MIN(date) AS first FROM transactions WHERE type = 'debit'",
        )
        .get();
    final firstRaw = firstRows.first.data['first'];
    final first = firstRaw is int ? _readDate(firstRaw) : null;

    // Payments already in the forecast as bills or subscriptions are left
    // out, so they are not subtracted twice.
    final scheduled = await _scheduledNames();

    // Only complete months are averaged, starting from the first month that
    // has transactions in full.
    var sampleStart = DateTime(now.year, now.month - maxMonths);
    if (first != null) {
      final firstFullMonth = first.day == 1
          ? DateTime(first.year, first.month)
          : DateTime(first.year, first.month + 1);
      if (firstFullMonth.isAfter(sampleStart)) sampleStart = firstFullMonth;
    }
    var months =
        (monthStart.year - sampleStart.year) * 12 +
        monthStart.month -
        sampleStart.month;
    final scaleToMonth = months <= 0;
    final from = scaleToMonth ? monthStart : sampleStart;
    final to = scaleToMonth ? now : monthStart;

    final totals = <String, int>{};
    for (final row in rows) {
      final category =
          wanted[(row.data['category'] as String? ?? '').trim().toLowerCase()];
      if (category == null) continue;
      final date = _readDate(row.data['date']);
      if (date.isBefore(from) || !date.isBefore(to)) continue;
      final party = _norm(
        (row.data['normalized_party'] as String?)?.isNotEmpty == true
            ? row.data['normalized_party'] as String
            : row.data['party'] as String? ?? '',
      );
      if (party.isNotEmpty &&
          scheduled.any((s) => party.contains(s) || s.contains(party))) {
        continue;
      }
      totals[category] =
          (totals[category] ?? 0) + (row.data['amount_paise'] as int);
    }

    final monthly = <String, int>{};
    for (final category in categories) {
      final total = totals[category] ?? 0;
      if (scaleToMonth) {
        monthly[category] = (total * 30 / now.day.clamp(1, 31)).round();
      } else {
        monthly[category] = (total / months).round();
      }
    }
    if (scaleToMonth) months = 0;
    return EssentialSpendEstimate(
      categories: categories,
      monthlyByCategory: monthly,
      monthsSampled: months,
    );
  }

  Future<List<String>> _scheduledNames() async {
    final names = <String>[];
    final recurring = await db
        .customSelect(
          "SELECT merchant FROM recurring_patterns WHERE status != 'ignored'",
        )
        .get();
    names.addAll(
      recurring.map((r) => _norm(r.data['merchant'] as String? ?? '')),
    );
    final outflows = await db
        .customSelect('SELECT title FROM scheduled_outflows')
        .get();
    names.addAll(outflows.map((r) => _norm(r.data['title'] as String? ?? '')));
    return names.where((n) => n.length >= 3).toList();
  }

  static String _norm(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static DateTime _readDate(Object? value) {
    if (value is int) {
      // Drift stores DateTime as seconds since the epoch by default.
      return value < 10000000000
          ? DateTime.fromMillisecondsSinceEpoch(
              value * 1000,
              isUtc: true,
            ).toLocal()
          : DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
    }
    if (value is DateTime) return value.toLocal();
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
}
