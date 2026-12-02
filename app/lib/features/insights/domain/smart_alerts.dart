import 'currency_formatter.dart';
import 'models.dart';
import 'upcoming_payments.dart';

enum SmartAlertKind { budgetOver, unusual, budgetNear, dueSoon, spendingUp }

/// One message in the smart alerts feed, built from live data each time the
/// Insights tab loads (nothing hard-coded).
class SmartAlert {
  final SmartAlertKind kind;
  final String title;
  final String? detail;
  final String actionLabel;

  /// The category for budget and spending alerts.
  final String? category;
  final Budget? budget;
  final UnusualFlag? unusual;

  const SmartAlert({
    required this.kind,
    required this.title,
    required this.actionLabel,
    this.detail,
    this.category,
    this.budget,
    this.unusual,
  });
}

class SmartAlertBuilder {
  SmartAlertBuilder._();

  /// Spending rises smaller than this are not worth an alert.
  static const minRisePercent = 15;
  static const minRisePaise = 50000; // ₹500

  static List<SmartAlert> build({
    required Iterable<BudgetEvaluation> budgets,
    required Iterable<CategorySpend> categorySpend,
    required Iterable<UpcomingPayment> upcoming,
    required Iterable<UnusualFlag> unusual,
    required DateTime today,
    String periodLabel = 'month',
  }) {
    final alerts = <SmartAlert>[];

    for (final b in budgets) {
      final category = b.budget.categoryId;
      final limit = b.budget.limitAmountPaise;
      if (b.status == BudgetStatus.over) {
        alerts.add(
          SmartAlert(
            kind: SmartAlertKind.budgetOver,
            title:
                '$category is ${CurrencyFormatter.formatPaise(b.actualPaise - limit)} over budget',
            detail:
                '${CurrencyFormatter.formatPaise(b.actualPaise)} spent of ${CurrencyFormatter.formatPaise(limit)}',
            actionLabel: 'Adjust budget',
            category: category,
            budget: b.budget,
          ),
        );
      } else if (b.status == BudgetStatus.nearLimit && limit > 0) {
        final percent = (b.actualPaise * 100 / limit).round();
        alerts.add(
          SmartAlert(
            kind: SmartAlertKind.budgetNear,
            title: '$category has used $percent% of its budget',
            detail:
                'Safe to spend ${CurrencyFormatter.formatPaise(b.safeDailySpendPaise)}/day for the rest of the month',
            actionLabel: 'Adjust budget',
            category: category,
            budget: b.budget,
          ),
        );
      }
    }

    for (final flag in unusual) {
      if (flag.status != UnusualStatus.open) continue;
      final amount = flag.amountPaise == null
          ? null
          : CurrencyFormatter.formatPaise(flag.amountPaise!);
      alerts.add(
        SmartAlert(
          kind: SmartAlertKind.unusual,
          title: flag.reason,
          detail: [?flag.merchant, ?amount].join(' · '),
          actionLabel: 'Review',
          unusual: flag,
        ),
      );
    }

    final start = DateTime(today.year, today.month, today.day);
    final weekEnd = start.add(const Duration(days: 7));
    final due = [
      for (final p in upcoming)
        if (p.overdue || !p.nextDue.isAfter(weekEnd)) p,
    ];
    if (due.isNotEmpty) {
      final total = due.fold<int>(0, (s, p) => s + p.amountPaise);
      alerts.add(
        SmartAlert(
          kind: SmartAlertKind.dueSoon,
          title: due.length == 1
              ? '${due.first.title} is due ${_when(due.first, start)}'
              : '${due.length} payments due in the next 7 days',
          detail: '${CurrencyFormatter.formatPaise(total)} in total',
          actionLabel: 'View bills',
        ),
      );
    }

    final rises = <(CategorySpend, int)>[];
    for (final spend in categorySpend) {
      final previous = spend.previousAmountPaise ?? 0;
      if (spend.category.toLowerCase() == 'uncategorized' || previous <= 0) {
        continue;
      }
      final rise = spend.amountPaise - previous;
      final percent = (rise * 100 / previous).round();
      if (percent >= minRisePercent && rise >= minRisePaise) {
        rises.add((spend, percent));
      }
    }
    rises.sort(
      (a, b) => (b.$1.amountPaise - (b.$1.previousAmountPaise ?? 0)).compareTo(
        a.$1.amountPaise - (a.$1.previousAmountPaise ?? 0),
      ),
    );
    for (final (spend, percent) in rises.take(3)) {
      alerts.add(
        SmartAlert(
          kind: SmartAlertKind.spendingUp,
          title:
              'You spent $percent% more on ${spend.category} than last $periodLabel',
          detail:
              '${CurrencyFormatter.formatPaise(spend.amountPaise)} vs ${CurrencyFormatter.formatPaise(spend.previousAmountPaise!)}',
          actionLabel: 'View transactions',
          category: spend.category,
        ),
      );
    }

    // Most urgent first; the enum is declared in that order.
    alerts.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    return alerts;
  }

  static String _when(UpcomingPayment p, DateTime start) {
    if (p.overdue) return 'overdue';
    final days = DateTime(
      p.nextDue.year,
      p.nextDue.month,
      p.nextDue.day,
    ).difference(start).inDays;
    if (days == 0) return 'today';
    if (days == 1) return 'tomorrow';
    return 'in $days days';
  }
}
