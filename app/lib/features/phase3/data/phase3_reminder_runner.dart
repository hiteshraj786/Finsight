import 'dart:async';

import '../../../core/services/finance_data_service.dart';
import '../../insights/data/insight_notification_service.dart';
import '../../sms/data/database.dart';
import '../core/phase3_formatters.dart';
import '../forecast/forecast_contracts.dart';
import 'drift_affordability_repository.dart';
import 'drift_splitwise_repository.dart';
import 'phase3_cashflow_engine.dart';

typedef Phase3NotifyCallback = Future<void> Function({
  required int id,
  required String title,
  required String body,
  required String route,
});

/// Evaluates upcoming outflows, wishlist readiness, and Splitwise settle-up
/// reminders and dispatches deep-linked local notifications.
class Phase3ReminderRunner {
  final AppDatabase db;
  final Future<List<FinanceAccount>> Function()? accountsLoader;
  final Clock clock;
  final Phase3NotifyCallback notify;

  Phase3ReminderRunner({
    AppDatabase? database,
    this.accountsLoader,
    this.clock = DateTime.now,
    Phase3NotifyCallback? notify,
  }) : db = database ?? AppDatabase.instance,
       notify = notify ?? InsightNotificationService.show;

  Future<int> runReminders() async {
    final now = clock().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final cashflow = await Phase3CashflowCalculator(
      db: db,
      accountsLoader: accountsLoader,
      clock: clock,
    ).compute();

    var sent = 0;

    // 1. Scheduled outflow reminders
    for (final outflow in cashflow.outflows) {
      if (outflow.isSplitwiseOrigin) continue;
      if (outflow.status != OutflowStatus.scheduled &&
          outflow.status != OutflowStatus.overdue) {
        continue;
      }
      if (!outflow.reminderEnabled) continue;

      final dueDay = DateTime(
        outflow.dueDate.year,
        outflow.dueDate.month,
        outflow.dueDate.day,
      );
      final daysUntilDue = dueDay.difference(today).inDays;
      if (daysUntilDue <= outflow.reminderDaysBefore) {
        final label = daysUntilDue < 0
            ? '${-daysUntilDue}d overdue'
            : daysUntilDue == 0
                ? 'due today'
                : 'due in ${daysUntilDue}d';
        await notify(
          id: 810000 + outflow.id.hashCode.abs() % 80000,
          title: 'Upcoming outflow reminder',
          body:
              '${outflow.title} (${MoneyFormatter.format(outflow.amountPaise)}) is $label.',
          route: 'outflow_due:${outflow.id}',
        );
        sent++;
      }
    }

    // 2. Wishlist affordability alerts
    final wishlistSnap = await DriftWishlistRepository(
      database: db,
      accountsLoader: accountsLoader,
      clock: clock,
    ).loadSnapshot();
    for (final item in wishlistSnap.items) {
      if (item.isPurchased || !item.alertWhenAffordable) continue;
      if (wishlistSnap.safeHeadroomPaise >= item.pricePaise &&
          item.pricePaise > 0) {
        await notify(
          id: 820000 + item.id.hashCode.abs() % 80000,
          title: 'Wishlist item ready to buy',
          body:
              '${item.title} (${MoneyFormatter.format(item.pricePaise)}) fits inside your Safe headroom.',
          route: 'wishlist_ready:${item.id}',
        );
        sent++;
      }
    }

    // 3. Splitwise settle-up reminders
    final splitRepo = DriftSplitwiseRepository(database: db, clock: clock);
    final settings = await splitRepo.loadSettings();
    if (settings.settleUpRemindersEnabled) {
      final hub = await splitRepo.loadHub();
      if (settings.remindWhenIOwe) {
        for (final friend in hub.friends) {
          if (friend.netBalancePaise >= 0) continue;
          await notify(
            id: 830000 + friend.id.hashCode.abs() % 40000,
            title: 'Splitwise settle-up reminder',
            body:
                'You owe ${friend.name} ${MoneyFormatter.format(-friend.netBalancePaise)}. Tap to settle via UPI.',
            route: 'splitwise_settle:${friend.id}',
          );
          sent++;
        }
      }
      for (final group in hub.groups) {
        if (group.netBalancePaise >= 0 || group.nextDueDate == null) continue;
        final dueDay = DateTime(
          group.nextDueDate!.year,
          group.nextDueDate!.month,
          group.nextDueDate!.day,
        );
        final diff = dueDay.difference(today).inDays;
        if (diff <= settings.reminderLeadDays && settings.remindWhenIOwe) {
          final friendInGroup = hub.friends
              .where((f) => f.netBalancePaise < 0)
              .firstOrNull;
          final targetId = friendInGroup?.id ?? '';
          await notify(
            id: 840000 + group.id.hashCode.abs() % 40000,
            title: 'Group due soon: ${group.name}',
            body:
                '${MoneyFormatter.format(-group.netBalancePaise)} pending in ${group.name}.',
            route: 'splitwise_settle:$targetId',
          );
          sent++;
        }
      }
    }

    return sent;
  }
}
