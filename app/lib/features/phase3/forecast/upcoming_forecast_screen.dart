import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'add_scheduled_outflow_screen.dart';
import 'forecast_contracts.dart';

/// Upcoming scheduled outflows and bills forecast (`UF-1..5`).
class UpcomingForecastScreen extends StatefulWidget {
  final ForecastRepository? repository;
  final Clock clock;
  final String? initialOutflowId;

  const UpcomingForecastScreen({
    super.key,
    this.repository,
    this.clock = DateTime.now,
    this.initialOutflowId,
  });

  @override
  State<UpcomingForecastScreen> createState() => _UpcomingForecastScreenState();
}

class _UpcomingForecastScreenState extends State<UpcomingForecastScreen> {
  late final ForecastRepository _repository;
  late final RelativeDateFormatter _dateFormatter;

  bool _isLoading = true;
  String? _errorMessage;
  ForecastSnapshot? _snapshot;
  bool _handledInitialDeepLink = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.forecast;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    unawaited(_loadSnapshot());
  }

  Future<void> _loadSnapshot() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final data = await _repository.loadSnapshot();
      if (!mounted) return;
      setState(() {
        _snapshot = data;
        _isLoading = false;
      });
      _maybeOpenInitialOutflow(data);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  void _maybeOpenInitialOutflow(ForecastSnapshot data) {
    if (_handledInitialDeepLink || widget.initialOutflowId == null) return;
    final match = data.outflows
        .where((o) => o.id == widget.initialOutflowId)
        .firstOrNull;
    if (match == null) return;
    _handledInitialDeepLink = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_showOutflowDetail(match));
      }
    });
  }

  Future<void> _openAddEditOutflow([ScheduledOutflow? existing]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AddScheduledOutflowScreen(
          repository: _repository,
          initialOutflow: existing,
          clock: widget.clock,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _loadSnapshot();
    }
  }

  Future<void> _performRowAction(Future<void> Function() action, String feedback) async {
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Phase3Strings.t(feedback))),
      );
      await _loadSnapshot();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _confirmDelete(ScheduledOutflow outflow) async {
    final p3 = context.p3;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(Phase3Strings.t('Delete scheduled outflow?')),
        content: Text(
          '${outflow.title} (${MoneyFormatter.format(outflow.amountPaise)})',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
            ),
            child: Text(Phase3Strings.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
              backgroundColor: p3.negativeFg,
              foregroundColor: Colors.white,
            ),
            child: Text(Phase3Strings.t('Delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _performRowAction(
        () => _repository.deleteOutflow(outflow.id),
        'Scheduled outflow removed',
      );
    }
  }

  Future<void> _showOutflowDetail(ScheduledOutflow outflow) async {
    final p3 = context.p3;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              p3.pagePadding,
              20,
              p3.pagePadding,
              24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: p3.neutralBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _iconForOutflow(outflow),
                        color: p3.neutralFg,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            outflow.title,
                            style: TextStyle(
                              color: p3.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            outflow.category,
                            style: TextStyle(
                              color: p3.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          MoneyFormatter.format(outflow.amountPaise),
                          style: MoneyFormatter.tabular(
                            TextStyle(
                              color: p3.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Phase3SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _detailLine(
                        p3,
                        Phase3Strings.t('Due date'),
                        _dateFormatter.formatDueSemantics(outflow.dueDate),
                      ),
                      const SizedBox(height: 8),
                      _detailLine(
                        p3,
                        Phase3Strings.t('Schedule'),
                        'Day ${outflow.billingDay} · ${_frequencyLabel(outflow.frequency)}',
                      ),
                      const SizedBox(height: 8),
                      _detailLine(
                        p3,
                        Phase3Strings.t('Payment mode'),
                        _paymentModeLabel(outflow.paymentMode),
                      ),
                      const SizedBox(height: 8),
                      _detailLine(
                        p3,
                        Phase3Strings.t('Reminders'),
                        outflow.reminderEnabled
                            ? '${outflow.reminderDaysBefore} ${outflow.reminderDaysBefore == 1 ? 'day' : 'days'} before due'
                            : Phase3Strings.t('Off'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_openAddEditOutflow(outflow));
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(Phase3Strings.t('Edit')),
                      style: OutlinedButton.styleFrom(
                        minimumSize: Size(100, p3.minTouchTarget),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: outflow.status == OutflowStatus.paid
                          ? null
                          : () {
                              Navigator.of(sheetContext).pop();
                              unawaited(
                                _performRowAction(
                                  () => _repository.markPaid(outflow.id),
                                  'Marked as paid',
                                ),
                              );
                            },
                      icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                      label: Text(Phase3Strings.t('Mark paid')),
                      style: FilledButton.styleFrom(
                        minimumSize: Size(120, p3.minTouchTarget),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(
                          _performRowAction(
                            () => _repository.skipCycle(outflow.id),
                            'Skipped this cycle',
                          ),
                        );
                      },
                      icon: const Icon(Icons.skip_next_rounded, size: 18),
                      label: Text(Phase3Strings.t('Skip this cycle')),
                      style: OutlinedButton.styleFrom(
                        minimumSize: Size(136, p3.minTouchTarget),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_confirmDelete(outflow));
                      },
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 18,
                        color: p3.negativeFg,
                      ),
                      label: Text(
                        Phase3Strings.t('Delete'),
                        style: TextStyle(color: p3.negativeFg),
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: Size(100, p3.minTouchTarget),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _detailLine(Phase3ThemeExtension p3, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(
              color: p3.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: p3.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final snapshot = _snapshot;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(
        title: Phase3Strings.t('Upcoming Forecast'),
        trailingAction: IconButton(
          tooltip: Phase3Strings.refresh,
          constraints: BoxConstraints.tightFor(
            width: p3.minTouchTarget,
            height: p3.minTouchTarget,
          ),
          onPressed: _isLoading ? null : _loadSnapshot,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
      offlineBanner:
          snapshot != null && snapshot.isOffline ? const Phase3OfflineBanner() : null,
      staleBanner: snapshot != null && snapshot.isStale
          ? Phase3StaleBanner(
              asOfLabel:
                  '${_dateFormatter.formatRelativeDay(snapshot.asOf)}, ${_dateFormatter.formatAbsolute(snapshot.asOf)}',
              onRefresh: _loadSnapshot,
            )
          : null,
      body: _buildBody(context, p3, snapshot),
      stickyBar: FilledButton.icon(
        onPressed: () => _openAddEditOutflow(),
        icon: const Icon(Icons.add_rounded),
        label: Text(
          Phase3Strings.t('Add Scheduled Outflow'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        style: FilledButton.styleFrom(
          minimumSize: Size.fromHeight(p3.minTouchTarget),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    Phase3ThemeExtension p3,
    ForecastSnapshot? snapshot,
  ) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || snapshot == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _loadSnapshot,
      );
    }

    final headroomPositive = snapshot.safeHeadroomPaise >= 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                Phase3Strings.upcomingBillsAndEmis,
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                MoneyFormatter.format(snapshot.upcomingTotalPaise),
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  Phase3StatusChip(
                    onHero: true,
                    icon: headroomPositive
                        ? Icons.verified_user_outlined
                        : Icons.warning_amber_rounded,
                    label:
                        '${Phase3Strings.safeHeadroom}: ${MoneyFormatter.format(snapshot.safeHeadroomPaise)}',
                  ),
                  Phase3StatusChip(
                    onHero: true,
                    icon: Icons.sync_rounded,
                    label: snapshot.syncLabel,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '${Phase3Strings.t('Current balance')}: ${MoneyFormatter.format(snapshot.currentBalancePaise)}',
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroSecondaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        if (snapshot.outflows.isEmpty)
          Phase3EmptyState(
            icon: Icons.event_note_outlined,
            title: Phase3Strings.t('No scheduled outflows yet'),
            message: Phase3Strings.t(
              'Add rent, EMIs, subscriptions, or Splitwise dues to project your safe headroom.',
            ),
            actionLabel: Phase3Strings.t('Add Scheduled Outflow'),
            onAction: () => _openAddEditOutflow(),
          )
        else ...<Widget>[
          Text(
            Phase3Strings.t('Scheduled commitments'),
            style: TextStyle(
              color: p3.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < snapshot.outflows.length; i++) ...<Widget>[
            _buildOutflowCard(p3, snapshot.outflows[i]),
            if (i < snapshot.outflows.length - 1) const SizedBox(height: 12),
          ],
        ],
      ],
    );
  }

  Widget _buildOutflowCard(
    Phase3ThemeExtension p3,
    ScheduledOutflow outflow,
  ) {
    final isOverdue = outflow.status == OutflowStatus.overdue;
    final dueText = _dateFormatter.formatDue(outflow.dueDate);
    final absDate = _dateFormatter.formatAbsolute(outflow.dueDate);

    final statusChip = switch (outflow.status) {
      OutflowStatus.overdue => Phase3StatusChip(
          label: dueText,
          icon: Icons.error_outline_rounded,
          tone: Phase3SemanticTone.negative,
        ),
      OutflowStatus.paid => Phase3StatusChip(
          label: Phase3Strings.t('Paid'),
          icon: Icons.check_circle_outline_rounded,
          tone: Phase3SemanticTone.positive,
        ),
      OutflowStatus.skipped => Phase3StatusChip(
          label: Phase3Strings.t('Skipped'),
          icon: Icons.skip_next_rounded,
          tone: Phase3SemanticTone.neutral,
        ),
      OutflowStatus.scheduled => Phase3StatusChip(
          label: '$dueText · $absDate',
          icon: Icons.schedule_rounded,
          tone: Phase3SemanticTone.neutral,
        ),
    };

    return Phase3SurfaceCard(
      padding: const EdgeInsets.all(6),
      accentTone: isOverdue ? Phase3SemanticTone.negative : null,
      child: InkWell(
        onTap: () => _showOutflowDetail(outflow),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: p3.neutralBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _iconForOutflow(outflow),
                  size: 22,
                  color: p3.neutralFg,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      outflow.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${outflow.category} · ${_paymentModeLabel(outflow.paymentMode)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p3.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    statusChip,
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        MoneyFormatter.format(-outflow.amountPaise),
                        style: MoneyFormatter.tabular(
                          TextStyle(
                            // UF-1: ordinary bills & Splitwise dues use neutral amount color;
                            // only overdue items use negative color.
                            color: isOverdue ? p3.negativeFg : p3.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: Phase3Strings.moreActionsTooltip,
                    onSelected: (action) {
                      switch (action) {
                        case 'edit':
                          unawaited(_openAddEditOutflow(outflow));
                        case 'paid':
                          unawaited(
                            _performRowAction(
                              () => _repository.markPaid(outflow.id),
                              'Marked as paid',
                            ),
                          );
                        case 'skip':
                          unawaited(
                            _performRowAction(
                              () => _repository.skipCycle(outflow.id),
                              'Skipped this cycle',
                            ),
                          );
                        case 'delete':
                          unawaited(_confirmDelete(outflow));
                      }
                    },
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        value: 'edit',
                        child: Text(Phase3Strings.t('Edit')),
                      ),
                      if (outflow.status != OutflowStatus.paid)
                        PopupMenuItem<String>(
                          value: 'paid',
                          child: Text(Phase3Strings.t('Mark paid')),
                        ),
                      PopupMenuItem<String>(
                        value: 'skip',
                        child: Text(Phase3Strings.t('Skip this cycle')),
                      ),
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Text(Phase3Strings.t('Delete')),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _iconForOutflow(ScheduledOutflow outflow) {
    if (outflow.isSplitwiseOrigin) {
      return Icons.group_outlined;
    }
    return switch (outflow.paymentMode) {
      OutflowPaymentMode.autoDebit => Icons.autorenew_rounded,
      OutflowPaymentMode.manualUpi => Icons.qr_code_2_rounded,
      OutflowPaymentMode.card => Icons.credit_card_outlined,
      OutflowPaymentMode.splitwise => Icons.group_outlined,
    };
  }

  static String _frequencyLabel(OutflowFrequency frequency) {
    return switch (frequency) {
      OutflowFrequency.weekly => Phase3Strings.t('Weekly'),
      OutflowFrequency.monthly => Phase3Strings.t('Monthly'),
      OutflowFrequency.quarterly => Phase3Strings.t('Quarterly'),
      OutflowFrequency.yearly => Phase3Strings.t('Yearly'),
    };
  }

  static String _paymentModeLabel(OutflowPaymentMode mode) {
    return switch (mode) {
      OutflowPaymentMode.autoDebit => Phase3Strings.t('Auto-debit'),
      OutflowPaymentMode.manualUpi => Phase3Strings.t('Manual UPI'),
      OutflowPaymentMode.card => Phase3Strings.t('Card'),
      OutflowPaymentMode.splitwise => Phase3Strings.t('Splitwise'),
    };
  }
}
