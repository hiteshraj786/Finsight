import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'splitwise_contracts.dart';

/// Detailed view of a single Splitwise group (`GD-1..5`).
class SplitwiseGroupDetailScreen extends StatefulWidget {
  final String groupId;
  final SplitwiseRepository? repository;
  final SplitwiseDedupRepository? dedupRepository;
  final Clock clock;
  final ValueChanged<String>? onSettleMember;

  const SplitwiseGroupDetailScreen({
    super.key,
    required this.groupId,
    this.repository,
    this.dedupRepository,
    this.clock = DateTime.now,
    this.onSettleMember,
  });

  @override
  State<SplitwiseGroupDetailScreen> createState() =>
      _SplitwiseGroupDetailScreenState();
}

class _SplitwiseGroupDetailScreenState
    extends State<SplitwiseGroupDetailScreen> {
  late final SplitwiseRepository _repository;
  late final RelativeDateFormatter _dateFormatter;

  bool _isLoading = true;
  String? _errorMessage;
  SplitwiseGroupDetail? _detail;
  SplitwiseGroupFilter _filter = SplitwiseGroupFilter.all;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.splitwise;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _repository.loadGroupDetail(widget.groupId);
      if (!mounted) return;
      setState(() {
        _detail = result;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _editDueDate(SplitwiseGroupDetail detail) async {
    final now = widget.clock().toLocal();
    final first = DateTime(now.year, now.month, now.day);
    final initial = detail.dueDate != null && !detail.dueDate!.isBefore(first)
        ? detail.dueDate!
        : first.add(const Duration(days: 5));

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: first.add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      try {
        await _repository.updateGroupDueDate(widget.groupId, picked);
        await _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openFilterSheet() async {
    final p3 = context.p3;
    final picked = await showModalBottomSheet<SplitwiseGroupFilter>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.all(p3.pagePadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Filter group expenses'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Phase3RadioRow<SplitwiseGroupFilter>(
                value: SplitwiseGroupFilter.all,
                groupValue: _filter,
                onChanged: (v) => Navigator.of(sheetCtx).pop(v),
                title: Phase3Strings.t('All expenses'),
              ),
              const SizedBox(height: 8),
              Phase3RadioRow<SplitwiseGroupFilter>(
                value: SplitwiseGroupFilter.matchedOnly,
                groupValue: _filter,
                onChanged: (v) => Navigator.of(sheetCtx).pop(v),
                title: Phase3Strings.t('Matched with bank SMS'),
              ),
              const SizedBox(height: 8),
              Phase3RadioRow<SplitwiseGroupFilter>(
                value: SplitwiseGroupFilter.needsReview,
                groupValue: _filter,
                onChanged: (v) => Navigator.of(sheetCtx).pop(v),
                title: Phase3Strings.needsReview,
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _filter = picked);
    }
  }

  void _openMemberSettlement(String memberId) {
    if (widget.onSettleMember != null) {
      widget.onSettleMember!(memberId);
      return;
    }
    Navigator.of(context).pushNamed(
      '/phase3/splitwise/settle',
      arguments: memberId,
    );
  }

  /// GD-5: Never claims 1 UPI transaction can pay multiple people at once.
  Future<void> _onSettlePressed(SplitwiseGroupDetail detail) async {
    final payables = detail.payablesToMembers;
    if (payables.isEmpty) return;
    if (payables.length == 1) {
      _openMemberSettlement(payables.first.memberId);
      return;
    }

    final p3 = context.p3;
    final chosenMemberId = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.all(p3.pagePadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Settle per person via UPI'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                Phase3Strings.t(
                  'UPI pays one recipient per transfer. Choose who to pay first:',
                ),
                style: TextStyle(color: p3.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              for (final member in payables) ...<Widget>[
                SettingRow(
                  leadingIcon: Icons.person_outline_rounded,
                  leadingTone: Phase3SemanticTone.negative,
                  title: member.memberName,
                  subtitle: member.upiId ?? Phase3Strings.t('Add UPI ID next'),
                  trailingText: MoneyFormatter.format(member.amountYouOwePaise),
                  onTap: () => Navigator.of(sheetCtx).pop(member.memberId),
                ),
                const Divider(height: 1),
              ],
            ],
          ),
        ),
      ),
    );
    if (chosenMemberId != null && mounted) {
      _openMemberSettlement(chosenMemberId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final detail = _detail;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(
        title: detail?.group.name ?? Phase3Strings.t('Group Details'),
        // GD-1: clear tooltipped Filter button
        trailingAction: IconButton(
          tooltip: Phase3Strings.t('Filter expenses'),
          constraints: BoxConstraints.tightFor(
            width: p3.minTouchTarget,
            height: p3.minTouchTarget,
          ),
          onPressed: _openFilterSheet,
          icon: Icon(
            _filter == SplitwiseGroupFilter.all
                ? Icons.filter_list_rounded
                : Icons.filter_list_alt,
          ),
        ),
      ),
      offlineBanner: detail != null && detail.sync.isOffline
          ? const Phase3OfflineBanner()
          : null,
      body: _buildBody(p3, detail),
      stickyBar: detail == null ? null : _buildStickyBar(p3, detail),
    );
  }

  Widget _buildStickyBar(
    Phase3ThemeExtension p3,
    SplitwiseGroupDetail detail,
  ) {
    final payables = detail.payablesToMembers;
    if (payables.isEmpty) {
      return FilledButton.icon(
        onPressed: null,
        icon: const Icon(Icons.check_circle_outline_rounded),
        label: Text(Phase3Strings.t('All settled in this group')),
        style: FilledButton.styleFrom(
          minimumSize: Size.fromHeight(p3.minTouchTarget),
        ),
      );
    }
    final label = payables.length == 1
        ? '${Phase3Strings.settleUp} ${MoneyFormatter.format(payables.first.amountYouOwePaise)} (${payables.first.memberName})'
        : '${Phase3Strings.settleUp} · ${Phase3Strings.t('Select member')}';
    return FilledButton.icon(
      onPressed: () => _onSettlePressed(detail),
      icon: const Icon(Icons.payments_outlined),
      label: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
      style: FilledButton.styleFrom(
        minimumSize: Size.fromHeight(p3.minTouchTarget),
      ),
    );
  }

  Widget _buildBody(
    Phase3ThemeExtension p3,
    SplitwiseGroupDetail? detail,
  ) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || detail == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _load,
      );
    }

    final netPaise = detail.group.netBalancePaise;
    final monthHeader = _dateFormatter.formatMonthYear(widget.clock());
    final visibleExpenses = detail.expenses.where((e) {
      return switch (_filter) {
        SplitwiseGroupFilter.all => true,
        SplitwiseGroupFilter.matchedOnly =>
          e.matchBadge == MatchBadgeType.autoMatched ||
              e.matchBadge == MatchBadgeType.manuallyLinked,
        SplitwiseGroupFilter.needsReview =>
          e.matchBadge == MatchBadgeType.needsReview,
      };
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                netPaise < 0
                    ? Phase3Strings.splitwiseDuesYouOwe
                    : Phase3Strings.t('Group net balance'),
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                netPaise < 0
                    ? MoneyFormatter.format(netPaise)
                    : MoneyFormatter.format(netPaise, showPlus: netPaise > 0),
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // GD-2: explicit >=48dp Edit due date trigger
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  Phase3ActionChipButton(
                    onHero: true,
                    icon: Icons.edit_calendar_outlined,
                    label: detail.dueDate != null
                        ? '${Phase3Strings.t('Due')}: ${_dateFormatter.formatAbsolute(detail.dueDate!)} · ${Phase3Strings.t('Edit')}'
                        : Phase3Strings.t('Set due date'),
                    onPressed: () => _editDueDate(detail),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        // GD-3: unified "Breakdown" label + dynamic month/year header
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '${Phase3Strings.breakdown} · $monthHeader',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${visibleExpenses.length} ${visibleExpenses.length == 1 ? 'item' : 'items'}',
              style: TextStyle(
                color: p3.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (visibleExpenses.isEmpty)
          Phase3EmptyState(
            icon: Icons.receipt_long_outlined,
            title: Phase3Strings.t('No expenses match this filter'),
            message: Phase3Strings.t(
              'Try clearing the filter or syncing new group expenses.',
            ),
            actionLabel: _filter != SplitwiseGroupFilter.all
                ? Phase3Strings.t('Show all')
                : null,
            onAction: _filter != SplitwiseGroupFilter.all
                ? () => setState(() => _filter = SplitwiseGroupFilter.all)
                : null,
          )
        else
          for (var i = 0; i < visibleExpenses.length; i++) ...<Widget>[
            _buildExpenseCard(p3, visibleExpenses[i]),
            if (i < visibleExpenses.length - 1) const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildExpenseCard(
    Phase3ThemeExtension p3,
    SplitwiseGroupExpense expense,
  ) {
    final badge = expense.matchBadge;
    return Phase3SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      expense.title,
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${Phase3Strings.t('Paid by')} ${expense.paidByName} · ${MoneyFormatter.format(expense.totalPaise)}',
                      style: TextStyle(
                        color: p3.textSecondary,
                        fontSize: 12.5,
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
                    MoneyFormatter.format(expense.yourSharePaise),
                    style: MoneyFormatter.tabular(
                      TextStyle(
                        color: p3.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              Phase3StatusChip(
                label: _dateFormatter.formatAbsolute(expense.occurredAt),
                icon: Icons.calendar_today_outlined,
                tone: Phase3SemanticTone.neutral,
              ),
              // GD-4: non-AI link icon (no sparkle)
              if (badge != null)
                Phase3StatusChip(
                  label: switch (badge) {
                    MatchBadgeType.autoMatched => Phase3Strings.autoMatched,
                    MatchBadgeType.needsReview => Phase3Strings.needsReview,
                    MatchBadgeType.manuallyLinked =>
                      Phase3Strings.manuallyLinked,
                  },
                  icon: badge == MatchBadgeType.needsReview
                      ? Icons.warning_amber_rounded
                      : Icons.link_rounded,
                  tone: badge == MatchBadgeType.needsReview
                      ? Phase3SemanticTone.caution
                      : Phase3SemanticTone.positive,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
