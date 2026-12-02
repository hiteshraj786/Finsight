import '../forecast/forecast_contracts.dart';

class BalancePoint {
  final DateTime day;
  final int balancePaise;
  const BalancePoint(this.day, this.balancePaise);
}

/// Day-by-day balance for the coming weeks: today's balance, minus the
/// average essential spending spread evenly over each day, minus each bill,
/// subscription and Splitwise due on its due date.
class BalanceProjection {
  final List<BalancePoint> points;
  final int extraSpendPaise;

  const BalanceProjection._(this.points, this.extraSpendPaise);

  BalancePoint get lowest =>
      points.reduce((a, b) => b.balancePaise < a.balancePaise ? b : a);

  BalancePoint get end => points.last;

  /// The first day the balance drops below zero, if it does.
  DateTime? get firstNegativeDay {
    for (final point in points) {
      if (point.balancePaise < 0) return point.day;
    }
    return null;
  }

  static BalanceProjection project({
    required DateTime today,
    required int startBalancePaise,
    required Iterable<ScheduledOutflow> outflows,
    required int essentialMonthlyPaise,
    int extraSpendPaise = 0,
    int days = 30,
  }) {
    final start = DateTime(today.year, today.month, today.day);
    final dueByDay = <int, int>{};
    for (final outflow in outflows) {
      if (outflow.status != OutflowStatus.scheduled &&
          outflow.status != OutflowStatus.overdue) {
        continue;
      }
      final due = DateTime(
        outflow.dueDate.year,
        outflow.dueDate.month,
        outflow.dueDate.day,
      );
      // Overdue payments still have to be made, so they count today.
      final offset = due.isBefore(start) ? 0 : _daysBetween(start, due);
      if (offset > days) continue;
      dueByDay[offset] = (dueByDay[offset] ?? 0) + outflow.amountPaise;
    }

    final points = <BalancePoint>[];
    for (var offset = 0; offset <= days; offset++) {
      // Essential spending so far, rounded so the 30-day total is exact.
      final essentialSoFar = (essentialMonthlyPaise * offset / 30).round();
      var duesSoFar = 0;
      dueByDay.forEach((day, amount) {
        if (day <= offset) duesSoFar += amount;
      });
      points.add(
        BalancePoint(
          _addDays(start, offset),
          startBalancePaise - extraSpendPaise - essentialSoFar - duesSoFar,
        ),
      );
    }
    return BalanceProjection._(points, extraSpendPaise);
  }

  /// Same forecast after spending [amountPaise] today.
  BalanceProjection withPurchase(int amountPaise) => BalanceProjection._([
    for (final p in points) BalancePoint(p.day, p.balancePaise - amountPaise),
  ], extraSpendPaise + amountPaise);

  // Calendar days, so a daylight-saving change never shifts a due date.
  static int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  static DateTime _addDays(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);
}

enum AffordVerdict { yes, tight, no }

class AffordAnswer {
  final AffordVerdict verdict;
  final BalancePoint lowest;
  final DateTime? negativeOn;

  const AffordAnswer(this.verdict, this.lowest, this.negativeOn);

  /// [projection] must already include the purchase. Dipping below
  /// [reservePaise] (the savings the user wants to keep) makes it tight.
  factory AffordAnswer.of(BalanceProjection projection, int reservePaise) {
    final negative = projection.firstNegativeDay;
    final lowest = projection.lowest;
    if (negative != null) {
      return AffordAnswer(AffordVerdict.no, lowest, negative);
    }
    if (reservePaise > 0 && lowest.balancePaise < reservePaise) {
      return AffordAnswer(AffordVerdict.tight, lowest, null);
    }
    return AffordAnswer(AffordVerdict.yes, lowest, null);
  }
}
