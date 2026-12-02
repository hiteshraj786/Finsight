import '../../phase3/forecast/forecast_contracts.dart';
import 'models.dart';

enum PaymentSource { detected, confirmed, manual }

/// A subscription found in the user's transactions or a bill they added,
/// shown together in one list.
class UpcomingPayment {
  final String title;
  final int amountPaise;
  final DateTime nextDue;
  final int intervalDays;
  final PaymentSource source;
  final bool overdue;
  final RecurringPattern? pattern;
  final ScheduledOutflow? outflow;

  const UpcomingPayment({
    required this.title,
    required this.amountPaise,
    required this.nextDue,
    required this.intervalDays,
    required this.source,
    this.overdue = false,
    this.pattern,
    this.outflow,
  });

  /// What this costs per month on average.
  int get monthlyPaise => intervalDays <= 0
      ? amountPaise
      : (amountPaise * 30 / intervalDays).round();

  String get frequencyLabel {
    if (intervalDays <= 8) return 'Weekly';
    if (intervalDays <= 45) return 'Monthly';
    if (intervalDays <= 120) return 'Quarterly';
    return 'Yearly';
  }
}

class UpcomingPayments {
  UpcomingPayments._();

  static int intervalOf(OutflowFrequency frequency) => switch (frequency) {
    OutflowFrequency.weekly => 7,
    OutflowFrequency.monthly => 30,
    OutflowFrequency.quarterly => 91,
    OutflowFrequency.yearly => 365,
  };

  /// Combines detected subscriptions with bills the user added, soonest
  /// first. Ignored subscriptions, paid or skipped bills, Splitwise dues and
  /// subscriptions already added by hand as a bill are left out.
  static List<UpcomingPayment> build({
    required Iterable<RecurringPattern> recurring,
    required Iterable<ScheduledOutflow> outflows,
    required DateTime today,
  }) {
    final start = DateTime(today.year, today.month, today.day);
    final manual = [
      for (final o in outflows)
        if (!o.id.startsWith('rec_') &&
            !o.id.startsWith('sw_') &&
            !o.isSplitwiseOrigin &&
            (o.status == OutflowStatus.scheduled ||
                o.status == OutflowStatus.overdue))
          o,
    ];

    final result = <UpcomingPayment>[
      for (final o in manual)
        UpcomingPayment(
          title: o.title,
          amountPaise: o.amountPaise,
          nextDue: o.dueDate,
          intervalDays: intervalOf(o.frequency),
          source: PaymentSource.manual,
          overdue: _day(o.dueDate).isBefore(start),
          outflow: o,
        ),
    ];

    for (final p in recurring) {
      if (p.status == RecurringStatus.ignored || p.amountPaise <= 0) continue;
      final name = _norm(p.merchant);
      final coveredByBill = manual.any((o) {
        final title = _norm(o.title);
        final closeAmount =
            (o.amountPaise - p.amountPaise).abs() <=
            (p.amountPaise * 0.05).round();
        return closeAmount &&
            name.isNotEmpty &&
            (title.contains(name) || name.contains(title));
      });
      if (coveredByBill) continue;

      // A detected subscription's last expected date may have passed while
      // the app was closed; move it to the next one.
      final interval = p.intervalDays <= 0 ? 30 : p.intervalDays;
      var next = _day(p.nextExpectedDate);
      for (var i = 0; next.isBefore(start) && i < 400; i++) {
        next = DateTime(next.year, next.month, next.day + interval);
      }
      result.add(
        UpcomingPayment(
          title: p.merchant,
          amountPaise: p.amountPaise,
          nextDue: next,
          intervalDays: interval,
          source: p.status == RecurringStatus.confirmed
              ? PaymentSource.confirmed
              : PaymentSource.detected,
          pattern: p,
        ),
      );
    }

    result.sort((a, b) => a.nextDue.compareTo(b.nextDue));
    return result;
  }

  static int monthlyTotal(Iterable<UpcomingPayment> payments) =>
      payments.fold(0, (sum, p) => sum + p.monthlyPaise);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _norm(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
}
