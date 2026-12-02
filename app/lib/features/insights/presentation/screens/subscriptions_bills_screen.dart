import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/services/language_service.dart';
import '../../../phase3/data/phase3_repository_provider.dart';
import '../../../phase3/forecast/forecast_contracts.dart';
import '../../data/insights_repository.dart';
import '../../data/insights_repository_provider.dart';
import '../../domain/currency_formatter.dart';
import '../../domain/upcoming_payments.dart';
import '../widgets/merchant_avatar.dart';

/// Detected subscriptions and the bills the user added, in one list sorted by
/// the next due date, with what they cost per month in total.
class SubscriptionsBillsScreen extends StatefulWidget {
  final InsightsRepository? repository;
  final ForecastRepository? forecastRepository;

  const SubscriptionsBillsScreen({
    super.key,
    this.repository,
    this.forecastRepository,
  });

  @override
  State<SubscriptionsBillsScreen> createState() =>
      _SubscriptionsBillsScreenState();
}

class _SubscriptionsBillsScreenState extends State<SubscriptionsBillsScreen> {
  late final InsightsRepository _repo =
      widget.repository ?? InsightsRepositoryProvider.current;
  late final ForecastRepository _forecast =
      widget.forecastRepository ?? Phase3RepositoryProvider.forecast;

  bool _loading = true;
  List<UpcomingPayment> _payments = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final recurring = await _repo.getRecurring();
    List<ScheduledOutflow> outflows = const [];
    try {
      outflows = (await _forecast.loadSnapshot()).outflows;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _payments = UpcomingPayments.build(
        recurring: recurring,
        outflows: outflows,
        today: DateTime.now(),
      );
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    final weekEnd = start.add(const Duration(days: 7));
    final overdue = _payments.where((p) => p.overdue).toList();
    final soon = _payments
        .where((p) => !p.overdue && !p.nextDue.isAfter(weekEnd))
        .toList();
    final later = _payments
        .where((p) => !p.overdue && p.nextDue.isAfter(weekEnd))
        .toList();
    final subscriptions = _payments.where((p) => p.pattern != null);
    final bills = _payments.where((p) => p.outflow != null);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Subscriptions & bills'.tr(),
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.pushNamed(context, AppRoutes.phase3AddOutflow);
          await _load();
        },
        icon: const Icon(Icons.add_rounded),
        label: Text('Add bill'.tr()),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: scheme.primary))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  _totalCard(
                    context,
                    UpcomingPayments.monthlyTotal(_payments),
                    subscriptions.length,
                    bills.length,
                  ),
                  if (_payments.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'No subscriptions found yet. They appear after the same payment repeats, or tap Add bill to add rent, EMIs or fees yourself.'
                            .tr(),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (overdue.isNotEmpty) ...[
                    _heading(context, 'Overdue'.tr(), overdue),
                    for (final p in overdue) _row(context, p),
                  ],
                  if (soon.isNotEmpty) ...[
                    _heading(context, 'Due in 7 days'.tr(), soon),
                    for (final p in soon) _row(context, p),
                  ],
                  if (later.isNotEmpty) ...[
                    _heading(context, 'Later'.tr(), later),
                    for (final p in later) _row(context, p),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _totalCard(
    BuildContext context,
    int monthly,
    int subscriptionCount,
    int billCount,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${CurrencyFormatter.formatPaise(monthly)}/${'month'.tr()}',
            style: GoogleFonts.inter(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: scheme.onPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${'in subscriptions & bills'.tr()} · $subscriptionCount ${'subscriptions'.tr()}, $billCount ${'bills'.tr()}',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: scheme.onPrimary.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(
    BuildContext context,
    String text,
    List<UpcomingPayment> items,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final total = items.fold<int>(0, (s, p) => s + p.amountPaise);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
          Text(
            CurrencyFormatter.formatPaise(total),
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, UpcomingPayment p) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final days = DateTime(
      p.nextDue.year,
      p.nextDue.month,
      p.nextDue.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
    final when = p.overdue
        ? '${-days} ${'days overdue'.tr()}'
        : days == 0
        ? 'Today'.tr()
        : days == 1
        ? 'Tomorrow'.tr()
        : DateFormat('d MMM').format(p.nextDue);
    final sourceLabel = switch (p.source) {
      PaymentSource.manual => 'Added by you'.tr(),
      PaymentSource.confirmed => 'Subscription'.tr(),
      PaymentSource.detected => 'Detected'.tr(),
    };
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: ListTile(
        onTap: () => _actions(p),
        leading: MerchantAvatar(name: p.title),
        title: Text(
          p.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${p.frequencyLabel.tr()} · $sourceLabel',
          style: GoogleFonts.inter(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              CurrencyFormatter.formatPaise(p.amountPaise),
              style: GoogleFonts.inter(fontWeight: FontWeight.w700),
            ),
            Text(
              when,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: p.overdue
                    ? const Color(0xFFFD3C4A)
                    : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _actions(UpcomingPayment p) async {
    final options = <(String, IconData, String)>[
      if (p.source == PaymentSource.detected)
        (
          'confirm',
          Icons.check_circle_outline_rounded,
          'Yes, this is a subscription',
        ),
      if (p.pattern != null)
        ('ignore', Icons.block_rounded, 'Not a subscription'),
      if (p.outflow != null) ...[
        ('paid', Icons.task_alt_rounded, 'Mark as paid'),
        ('skip', Icons.skip_next_rounded, 'Skip this time'),
        ('edit', Icons.edit_outlined, 'Edit'),
        ('delete', Icons.delete_outline_rounded, 'Delete'),
      ],
    ];
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '${p.title} · ${CurrencyFormatter.formatPaise(p.amountPaise)}',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final (id, icon, label) in options)
              ListTile(
                leading: Icon(icon),
                title: Text(label.tr()),
                onTap: () => Navigator.pop(context, id),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    final patternId = p.pattern?.id;
    final outflow = p.outflow;
    switch (action) {
      case 'confirm' when patternId != null:
        await _repo.confirmRecurring(patternId);
      case 'ignore' when patternId != null:
        await _repo.ignoreRecurring(patternId);
      case 'paid' when outflow != null:
        await _forecast.markPaid(outflow.id);
      case 'skip' when outflow != null:
        await _forecast.skipCycle(outflow.id);
      case 'edit' when outflow != null:
        await Navigator.pushNamed(
          context,
          AppRoutes.phase3AddOutflow,
          arguments: outflow,
        );
      case 'delete' when outflow != null:
        await _forecast.deleteOutflow(outflow.id);
    }
    await _load();
  }
}
