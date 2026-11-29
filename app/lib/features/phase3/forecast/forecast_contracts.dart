/// Recurrence cadence for a scheduled outflow.
enum OutflowFrequency { weekly, monthly, quarterly, yearly }

/// Payment channel used for a scheduled outflow.
enum OutflowPaymentMode { autoDebit, manualUpi, card, splitwise }

/// Lifecycle state of an upcoming outflow instance.
enum OutflowStatus { scheduled, paid, skipped, overdue }

/// Immutable scheduled outflow model backed by integer [amountPaise].
class ScheduledOutflow {
  final String id;
  final String title;
  final String category;
  final int amountPaise;
  final DateTime dueDate;
  final int billingDay;
  final OutflowFrequency frequency;
  final OutflowPaymentMode paymentMode;
  final OutflowStatus status;
  final bool reminderEnabled;
  final int reminderDaysBefore;
  final bool autoMatchSms;
  final bool isSplitwiseOrigin;
  final String? notes;

  const ScheduledOutflow({
    required this.id,
    required this.title,
    required this.category,
    required this.amountPaise,
    required this.dueDate,
    required this.billingDay,
    required this.frequency,
    required this.paymentMode,
    this.status = OutflowStatus.scheduled,
    this.reminderEnabled = true,
    this.reminderDaysBefore = 2,
    this.autoMatchSms = false,
    this.isSplitwiseOrigin = false,
    this.notes,
  });

  ScheduledOutflow copyWith({
    String? id,
    String? title,
    String? category,
    int? amountPaise,
    DateTime? dueDate,
    int? billingDay,
    OutflowFrequency? frequency,
    OutflowPaymentMode? paymentMode,
    OutflowStatus? status,
    bool? reminderEnabled,
    int? reminderDaysBefore,
    bool? autoMatchSms,
    bool? isSplitwiseOrigin,
    String? notes,
  }) {
    return ScheduledOutflow(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      amountPaise: amountPaise ?? this.amountPaise,
      dueDate: dueDate ?? this.dueDate,
      billingDay: billingDay ?? this.billingDay,
      frequency: frequency ?? this.frequency,
      paymentMode: paymentMode ?? this.paymentMode,
      status: status ?? this.status,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      reminderDaysBefore: reminderDaysBefore ?? this.reminderDaysBefore,
      autoMatchSms: autoMatchSms ?? this.autoMatchSms,
      isSplitwiseOrigin: isSplitwiseOrigin ?? this.isSplitwiseOrigin,
      notes: notes ?? this.notes,
    );
  }
}

/// Aggregated cashflow forecast snapshot for the upcoming window.
class ForecastSnapshot {
  final int currentBalancePaise;
  final int safeHeadroomPaise;
  final int upcomingTotalPaise;
  final DateTime asOf;
  final String syncLabel;
  final bool isOffline;
  final bool isStale;
  final List<ScheduledOutflow> outflows;

  const ForecastSnapshot({
    required this.currentBalancePaise,
    required this.safeHeadroomPaise,
    required this.upcomingTotalPaise,
    required this.asOf,
    required this.syncLabel,
    this.isOffline = false,
    this.isStale = false,
    this.outflows = const <ScheduledOutflow>[],
  });
}

/// Repository contract for loading and mutating scheduled outflows (`BLOCKED-P3-5`).
abstract class ForecastRepository {
  Future<ForecastSnapshot> loadSnapshot();
  Future<void> saveOutflow(ScheduledOutflow outflow);
  Future<void> markPaid(String id);
  Future<void> skipCycle(String id);
  Future<void> deleteOutflow(String id);
}

/// Production fallback repository returning an empty, non-mock snapshot until
/// the scheduled outflow engine (`BLOCKED-P3-5`) is implemented.
class DefaultForecastRepository implements ForecastRepository {
  @override
  Future<ForecastSnapshot> loadSnapshot() async {
    return ForecastSnapshot(
      currentBalancePaise: 0,
      safeHeadroomPaise: 0,
      upcomingTotalPaise: 0,
      asOf: DateTime.now(),
      syncLabel: 'Local schedule only',
      outflows: const <ScheduledOutflow>[],
    );
  }

  @override
  Future<void> saveOutflow(ScheduledOutflow outflow) async {
    throw UnsupportedError('Scheduled outflow persistence is not configured yet.');
  }

  @override
  Future<void> markPaid(String id) async {
    throw UnsupportedError('Outflow status updates are not configured yet.');
  }

  @override
  Future<void> skipCycle(String id) async {
    throw UnsupportedError('Outflow cycle skip is not configured yet.');
  }

  @override
  Future<void> deleteOutflow(String id) async {
    throw UnsupportedError('Outflow deletion is not configured yet.');
  }
}
