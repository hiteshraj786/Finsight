import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/services/language_service.dart';
import '../../../phase3/data/phase3_repository_provider.dart';
import '../../../phase3/forecast/forecast_contracts.dart';
import '../../data/insights_repository.dart';
import '../../data/insights_repository_provider.dart';
import '../../domain/currency_formatter.dart';
import '../../domain/smart_alerts.dart';
import '../../domain/upcoming_payments.dart';
import 'budget_form_screen.dart';
import 'subscriptions_bills_screen.dart';
import 'transaction_search_screen.dart';

/// Loads everything the smart alerts feed is built from.
Future<List<SmartAlert>> loadSmartAlerts({
  required InsightsRepository repository,
  ForecastRepository? forecastRepository,
  String period = 'month',
  DateTime? date,
}) async {
  final (budgets, spends, recurring, unusual) = await (
    repository.getBudgetEvaluations(),
    repository.getCategorySpend(period: period, date: date),
    repository.getRecurring(),
    repository.getUnusual(),
  ).wait;
  List<ScheduledOutflow> outflows = const [];
  try {
    final forecast = forecastRepository ?? Phase3RepositoryProvider.forecast;
    outflows = (await forecast.loadSnapshot()).outflows;
  } catch (_) {}
  final now = DateTime.now();
  return SmartAlertBuilder.build(
    budgets: budgets,
    categorySpend: spends,
    upcoming: UpcomingPayments.build(
      recurring: recurring,
      outflows: outflows,
      today: now,
    ),
    unusual: unusual,
    today: now,
    periodLabel: period,
  );
}

/// Runs an alert's action. Returns true when data may have changed.
Future<bool> openSmartAlert(
  BuildContext context,
  SmartAlert alert, {
  InsightsRepository? repository,
}) async {
  final repo = repository ?? InsightsRepositoryProvider.current;
  switch (alert.kind) {
    case SmartAlertKind.budgetOver:
    case SmartAlertKind.budgetNear:
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => BudgetFormScreen(budget: alert.budget),
        ),
      );
      return saved == true;
    case SmartAlertKind.spendingUp:
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              TransactionSearchScreen(initialCategory: alert.category),
        ),
      );
      return false;
    case SmartAlertKind.dueSoon:
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SubscriptionsBillsScreen()),
      );
      return true;
    case SmartAlertKind.unusual:
      final flag = alert.unusual!;
      final choice = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  flag.reason,
                  style: GoogleFonts.inter(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    ?flag.merchant,
                    if (flag.amountPaise != null)
                      CurrencyFormatter.formatPaise(flag.amountPaise!),
                    if (flag.occurredAt != null)
                      DateFormat('d MMM, h:mm a').format(flag.occurredAt!),
                  ].join(' · '),
                ),
                if (flag.usualDescription != null) ...[
                  const SizedBox(height: 4),
                  Text(flag.usualDescription!),
                ],
                const SizedBox(height: 12),
                if (flag.merchant != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text('${'See payments to'.tr()} ${flag.merchant}'),
                    onTap: () => Navigator.pop(context, 'view'),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.check_rounded),
                  title: Text('It was me, dismiss'.tr()),
                  onTap: () => Navigator.pop(context, 'dismiss'),
                ),
              ],
            ),
          ),
        ),
      );
      if (!context.mounted) return false;
      if (choice == 'view') {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                TransactionSearchScreen(initialMerchant: flag.merchant),
          ),
        );
        return false;
      }
      if (choice == 'dismiss' && flag.id != null) {
        await repo.dismissUnusual(flag.id!);
        return true;
      }
      return false;
  }
}

({IconData icon, Color color}) smartAlertStyle(SmartAlertKind kind) =>
    switch (kind) {
      SmartAlertKind.budgetOver => (
        icon: Icons.trending_up_rounded,
        color: const Color(0xFFFD3C4A),
      ),
      SmartAlertKind.unusual => (
        icon: Icons.gpp_maybe_outlined,
        color: const Color(0xFFFD3C4A),
      ),
      SmartAlertKind.budgetNear => (
        icon: Icons.warning_amber_rounded,
        color: const Color(0xFFFCAC12),
      ),
      SmartAlertKind.dueSoon => (
        icon: Icons.event_repeat_rounded,
        color: const Color(0xFF7F3DFF),
      ),
      SmartAlertKind.spendingUp => (
        icon: Icons.insights_rounded,
        color: const Color(0xFF007AFF),
      ),
    };

/// One alert, sized for the horizontal feed on the Insights tab or for the
/// full list.
class SmartAlertCard extends StatelessWidget {
  final SmartAlert alert;
  final VoidCallback onTap;
  final double? width;

  const SmartAlertCard({
    super.key,
    required this.alert,
    required this.onTap,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = smartAlertStyle(alert.kind);
    return SizedBox(
      width: width,
      child: Material(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: style.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(style.icon, color: style.color, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        alert.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          height: 1.3,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (alert.detail != null && alert.detail!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          alert.detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        '${alert.actionLabel.tr()} →',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Every smart alert: budgets, unusual payments, bills due and spending
/// changes in one feed.
class SmartAlertsScreen extends StatefulWidget {
  final InsightsRepository? repository;
  final ForecastRepository? forecastRepository;
  const SmartAlertsScreen({
    super.key,
    this.repository,
    this.forecastRepository,
  });

  @override
  State<SmartAlertsScreen> createState() => _SmartAlertsScreenState();
}

class _SmartAlertsScreenState extends State<SmartAlertsScreen> {
  late final InsightsRepository _repo =
      widget.repository ?? InsightsRepositoryProvider.current;
  List<SmartAlert>? _alerts;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final alerts = await loadSmartAlerts(
      repository: _repo,
      forecastRepository: widget.forecastRepository,
    );
    if (mounted) setState(() => _alerts = alerts);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final alerts = _alerts;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Smart alerts'.tr(),
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      body: alerts == null
          ? Center(child: CircularProgressIndicator(color: scheme.primary))
          : RefreshIndicator(
              onRefresh: _load,
              child: alerts.isEmpty
                  ? ListView(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                size: 48,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'All clear. Nothing needs your attention.'.tr(),
                                textAlign: TextAlign.center,
                                style: GoogleFonts.inter(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: alerts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) => SmartAlertCard(
                        alert: alerts[i],
                        onTap: () async {
                          final changed = await openSmartAlert(
                            context,
                            alerts[i],
                            repository: _repo,
                          );
                          if (changed) await _load();
                        },
                      ),
                    ),
            ),
    );
  }
}
