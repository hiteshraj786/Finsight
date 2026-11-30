import 'package:finsight/features/sms/presentation/filters/transaction_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 15);

  test('the default filter shows this month', () {
    expect(TransactionFilter.thisMonth.period, PeriodFilter.thisMonth);
    expect(TransactionFilter.thisMonth.shownMonth(now), DateTime(2026, 11));
  });

  test('forMonth switches to an earlier month and keeps other filters', () {
    const start = TransactionFilter(
      type: TypeFilter.expense,
      period: PeriodFilter.thisMonth,
      sort: SortOrder.highest,
    );
    final october = start.forMonth(DateTime(2026, 10), now);
    expect(october.period, PeriodFilter.specificMonth);
    expect(october.shownMonth(now), DateTime(2026, 10));
    expect(october.periodLabel, 'Oct 2026');
    expect(october.type, TypeFilter.expense);
    expect(october.sort, SortOrder.highest);
  });

  test('forMonth back to the current month means "this month" again', () {
    final back = TransactionFilter.thisMonth
        .forMonth(DateTime(2026, 9), now)
        .forMonth(DateTime(2026, 11), now);
    expect(back.period, PeriodFilter.thisMonth);
    expect(back.month, isNull);
  });
}
