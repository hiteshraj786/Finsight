import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'affordability_contracts.dart';

/// "Can I Afford This?" screen covering YES / CAUTION / NO states consistently (`CA-1..6`).
class AffordabilityCheckScreen extends StatefulWidget {
  final AffordabilityRepository? repository;
  final WishlistRepository? wishlistRepository;
  final String? initialItemId;
  final String? presetTitle;
  final int? presetPricePaise;
  final Clock clock;

  const AffordabilityCheckScreen({
    super.key,
    this.repository,
    this.wishlistRepository,
    this.initialItemId,
    this.presetTitle,
    this.presetPricePaise,
    this.clock = DateTime.now,
  });

  @override
  State<AffordabilityCheckScreen> createState() =>
      _AffordabilityCheckScreenState();
}

class _AffordabilityCheckScreenState extends State<AffordabilityCheckScreen> {
  late final AffordabilityRepository _repository;
  late final WishlistRepository _wishlistRepository;
  late final RelativeDateFormatter _dateFormatter;

  bool _isLoading = true;
  String? _errorMessage;
  AffordabilityAssessment? _assessment;

  String? _activeItemId;
  String? _activeTitle;
  int? _activePricePaise;

  bool _billsExpanded = false;
  bool _splitwiseExpanded = false;
  bool _essentialsExpanded = false;
  bool _isSavingWishlist = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.affordability;
    _wishlistRepository =
        widget.wishlistRepository ?? Phase3RepositoryProvider.wishlist;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    _activeItemId = widget.initialItemId;
    _activeTitle = widget.presetTitle;
    _activePricePaise = widget.presetPricePaise;
    unawaited(_evaluate());
  }

  Future<void> _evaluate() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _repository.evaluate(
        itemId: _activeItemId,
        itemTitle: _activeTitle,
        itemPricePaise: _activePricePaise,
      );
      if (!mounted) return;
      setState(() {
        _assessment = result;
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

  Future<void> _openChangeItemSheet() async {
    final current = _assessment;
    List<WishlistItem> wishlistChoices = const <WishlistItem>[];
    try {
      final snap = await _wishlistRepository.loadSnapshot();
      wishlistChoices = snap.items.where((i) => !i.isPurchased).toList();
    } catch (_) {
      wishlistChoices = const <WishlistItem>[];
    }
    if (!mounted) return;

    final hasRealItem = current != null &&
        current.itemPricePaise > 0 &&
        current.itemTitle.trim().isNotEmpty &&
        current.itemTitle.trim() != 'Select an item to evaluate';

    final selection =
        await showModalBottomSheet<({String? id, String title, int pricePaise})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ChangeItemSheet(
        initialTitle: hasRealItem ? current.itemTitle : '',
        initialPriceText:
            hasRealItem ? _rupeesText(current.itemPricePaise) : '',
        wishlistChoices: wishlistChoices,
      ),
    );

    if (selection != null && mounted) {
      _activeItemId = selection.id;
      _activeTitle = selection.title;
      _activePricePaise = selection.pricePaise;
      await _evaluate();
    }
  }

  Future<void> _openEditReserveSheet(AffordabilityAssessment data) async {
    final updated = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditReserveSheet(
        initialText: data.savingsReservePaise > 0
            ? _rupeesText(data.savingsReservePaise)
            : '',
      ),
    );
    if (updated != null && mounted) {
      try {
        await _repository.updateSavingsReserve(updated);
        await _evaluate();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openBalanceOverrideSheet(AffordabilityAssessment data) async {
    final result = await showModalBottomSheet<({bool apply, int? value})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BalanceOverrideSheet(
        initialOverrideActive: data.manualBalanceOverridePaise != null,
        initialBalanceText: _rupeesText(data.effectiveBalancePaise),
        detectedSubtitle:
            '${Phase3Strings.t('Detected')}: ${MoneyFormatter.format(data.currentBalancePaise)} (${_dateFormatter.formatRelativeDay(data.balanceAsOf)})',
      ),
    );

    if (result != null && result.apply && mounted) {
      try {
        await _repository.setManualBalanceOverride(result.value);
        await _evaluate();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _onStickyCta(AffordabilityAssessment data) async {
    setState(() => _isSavingWishlist = true);
    try {
      if (data.verdict == AffordabilityVerdict.safe) {
        if (data.itemId != null) {
          await _wishlistRepository.markPurchased(data.itemId!);
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Phase3Strings.t('Marked ready to buy cleanly within budget.'),
            ),
          ),
        );
      } else {
        await _wishlistRepository.saveItem(
          WishlistItem(
            id: data.itemId ?? 'wish_${widget.clock().millisecondsSinceEpoch}',
            title: data.itemTitle,
            pricePaise: data.itemPricePaise,
            priority: WishlistPriority.medium,
            targetDate: data.targetAlertDate ??
                widget.clock().add(const Duration(days: 14)),
            alertWhenAffordable: true,
          ),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(Phase3Strings.t('Saved to Wishlist'))),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() => _isSavingWishlist = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final data = _assessment;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(
        title: Phase3Strings.t('Can I Afford This?'),
        trailingAction: IconButton(
          tooltip: Phase3Strings.refresh,
          constraints: BoxConstraints.tightFor(
            width: p3.minTouchTarget,
            height: p3.minTouchTarget,
          ),
          onPressed: _isLoading ? null : _evaluate,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
      offlineBanner:
          data != null && data.isOffline ? const Phase3OfflineBanner() : null,
      body: _buildBody(context, p3, data),
      stickyBar: data == null
          ? null
          : _buildStickyCta(p3, data),
    );
  }

  Widget _buildStickyCta(Phase3ThemeExtension p3, AffordabilityAssessment data) {
    final String label = switch (data.verdict) {
      AffordabilityVerdict.safe => Phase3Strings.t('Proceed & Mark Purchased'),
      AffordabilityVerdict.caution => data.targetAlertDate != null
          ? '${Phase3Strings.t('Save to Wishlist')} · ${Phase3Strings.t('Alert')} ${_dateFormatter.formatAbsolute(data.targetAlertDate!)}'
          : Phase3Strings.t('Save to Wishlist & Set Alert'),
      AffordabilityVerdict.blocked =>
        Phase3Strings.t('Save to Wishlist & Notify Me'),
    };

    return FilledButton.icon(
      onPressed: _isSavingWishlist ? null : () => _onStickyCta(data),
      icon: Icon(
        data.verdict == AffordabilityVerdict.safe
            ? Icons.check_circle_outline_rounded
            : Icons.notifications_active_outlined,
      ),
      label: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      style: FilledButton.styleFrom(
        minimumSize: Size.fromHeight(p3.minTouchTarget),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    Phase3ThemeExtension p3,
    AffordabilityAssessment? data,
  ) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || data == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _evaluate,
      );
    }

    final (verdictLabel, verdictIcon, verdictTone) = switch (data.verdict) {
      AffordabilityVerdict.safe => (
          Phase3Strings.verdictSafe,
          Icons.check_circle_rounded,
          Phase3SemanticTone.positive,
        ),
      AffordabilityVerdict.caution => (
          Phase3Strings.verdictCaution,
          Icons.warning_amber_rounded,
          Phase3SemanticTone.caution,
        ),
      AffordabilityVerdict.blocked => (
          Phase3Strings.verdictBlocked,
          Icons.block_rounded,
          Phase3SemanticTone.negative,
        ),
    };

    final monthLabel = _dateFormatter.formatMonthYear(widget.clock());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Consistent item header across ALL 3 verdict states (CA-1)
        Phase3SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: p3.brandBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      color: p3.brandFg,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          data.itemTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p3.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          data.includeTaxNote
                              ? Phase3Strings.t('MRP incl. taxes')
                              : Phase3Strings.t('Estimated total price'),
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
                    constraints: const BoxConstraints(maxWidth: 116),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        MoneyFormatter.format(data.itemPricePaise),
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
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Phase3ActionChipButton(
                  label: Phase3Strings.t('Change item'),
                  icon: Icons.swap_horiz_rounded,
                  onPressed: _openChangeItemSheet,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        // Verdict hero card (CA-2, CA-6)
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Phase3StatusChip(
                onHero: true,
                icon: verdictIcon,
                label: verdictLabel,
              ),
              const SizedBox(height: 12),
              Text(
                Phase3Strings.leftAfterPurchase,
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                MoneyFormatter.format(data.leftAfterPurchasePaise),
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${data.reasoning} ($monthLabel)',
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        if (data.blockingObligations.isNotEmpty) ...<Widget>[
          SizedBox(height: p3.sectionGap),
          Phase3SurfaceCard(
            accentTone: verdictTone,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.report_problem_outlined,
                      size: 20,
                      color: p3.toneForeground(verdictTone),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        Phase3Strings.t('Blocking obligations'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final blocker in data.blockingObligations) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          blocker.dueDate != null
                              ? '${blocker.title} · ${_dateFormatter.formatDue(blocker.dueDate!)}'
                              : blocker.title,
                          style: TextStyle(
                            color: p3.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 116),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            MoneyFormatter.format(blocker.amountPaise),
                            style: MoneyFormatter.tabular(
                              TextStyle(
                                color: p3.toneForeground(verdictTone),
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ],
        SizedBox(height: p3.sectionGap),
        // Uniform neutral deduction rows + single verdict-colored result row (CA-2, CA-4, GB-7)
        Phase3SurfaceCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SettingRow(
                leadingIcon: Icons.account_balance_outlined,
                leadingTone: Phase3SemanticTone.neutral,
                title: Phase3Strings.t('Available cash balance'),
                subtitle: data.manualBalanceOverridePaise != null
                    ? Phase3Strings.t('Manual override active · Tap to adjust')
                    : '${Phase3Strings.t('As of')} ${_dateFormatter.formatRelativeDay(data.balanceAsOf)} (${_dateFormatter.formatAbsolute(data.balanceAsOf)})',
                trailingText: MoneyFormatter.format(data.effectiveBalancePaise),
                onTap: () => _openBalanceOverrideSheet(data),
              ),
              const Divider(height: 1),
              _buildExpandableDeductionRow(
                p3: p3,
                title: Phase3Strings.upcomingBillsAndEmis,
                amountPaise: data.upcomingBillsPaise,
                items: data.billsBreakdown,
                expanded: _billsExpanded,
                onToggle: () =>
                    setState(() => _billsExpanded = !_billsExpanded),
              ),
              const Divider(height: 1),
              _buildExpandableDeductionRow(
                p3: p3,
                title: Phase3Strings.splitwiseDuesYouOwe,
                amountPaise: data.splitwiseDuesPaise,
                items: data.splitwiseBreakdown,
                expanded: _splitwiseExpanded,
                onToggle: () =>
                    setState(() => _splitwiseExpanded = !_splitwiseExpanded),
              ),
              const Divider(height: 1),
              _buildExpandableDeductionRow(
                p3: p3,
                title: Phase3Strings.t('Everyday essentials (next 30 days)'),
                amountPaise: data.essentialSpendPaise,
                items: data.essentialBreakdown,
                expanded: _essentialsExpanded,
                onToggle: () =>
                    setState(() => _essentialsExpanded = !_essentialsExpanded),
              ),
              const Divider(height: 1),
              SettingRow(
                leadingIcon: Icons.shield_outlined,
                leadingTone: Phase3SemanticTone.neutral,
                title: Phase3Strings.savingsReserve,
                subtitle: Phase3Strings.t('Protected baseline · Tap to edit'),
                trailingText: MoneyFormatter.format(-data.savingsReservePaise),
                onTap: () => _openEditReserveSheet(data),
              ),
              const Divider(height: 1),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        Phase3Strings.t('This purchase'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 116),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          MoneyFormatter.format(-data.itemPricePaise),
                          style: MoneyFormatter.tabular(
                            TextStyle(
                              color: p3.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: p3.toneBackground(verdictTone),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      verdictIcon,
                      size: 20,
                      color: p3.toneForeground(verdictTone),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        Phase3Strings.leftAfterPurchase,
                        style: TextStyle(
                          color: p3.toneForeground(verdictTone),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          MoneyFormatter.format(data.leftAfterPurchasePaise),
                          style: MoneyFormatter.tabular(
                            TextStyle(
                              color: p3.toneForeground(verdictTone),
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (data.emiMonthlyPaise != null || data.salaryDate != null) ...<Widget>[
          SizedBox(height: p3.sectionGap),
          Phase3SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  Phase3Strings.t('Alternative options'),
                  style: TextStyle(
                    color: p3.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (data.emiMonthlyPaise != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(Icons.credit_score_outlined,
                          size: 18, color: p3.brandFg),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${Phase3Strings.t('If the seller offers no-cost EMI')}: ${MoneyFormatter.format(data.emiMonthlyPaise!)}/mo',
                          style: TextStyle(
                            color: p3.textSecondary,
                            fontSize: 13.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (data.salaryDate != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(Icons.calendar_month_outlined,
                          size: 18, color: p3.brandFg),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${Phase3Strings.t('Wait until next income')} (${_dateFormatter.formatAbsolute(data.salaryDate!, includeYear: true)} · ${_dateFormatter.formatDue(data.salaryDate!)})',
                          style: TextStyle(
                            color: p3.textSecondary,
                            fontSize: 13.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildExpandableDeductionRow({
    required Phase3ThemeExtension p3,
    required String title,
    required int amountPaise,
    required List<AffordabilityBreakdownItem> items,
    required bool expanded,
    required VoidCallback onToggle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: items.isEmpty ? null : onToggle,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: p3.minTouchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: TextStyle(
                            color: p3.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (items.isNotEmpty)
                          Text(
                            '${items.length} ${items.length == 1 ? 'item' : 'items'} · ${Phase3Strings.t(expanded ? 'Hide details' : 'View breakdown')}',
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
                        MoneyFormatter.format(-amountPaise),
                        style: MoneyFormatter.tabular(
                          TextStyle(
                            color: p3.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (items.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: p3.textSecondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (expanded && items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            item.title,
                            style: TextStyle(
                              color: p3.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 112),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              MoneyFormatter.format(-item.amountPaise),
                              style: MoneyFormatter.tabular(
                                TextStyle(
                                  color: p3.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static String _rupeesText(int paise) {
    final whole = paise ~/ 100;
    final rem = (paise % 100).abs();
    return rem == 0 ? '$whole' : '$whole.${rem.toString().padLeft(2, '0')}';
  }

  static int _parseRupeesToPaise(String input) {
    final clean = input.replaceAll(',', '').trim();
    if (clean.isEmpty) return 0;
    final parts = clean.split('.');
    final r = int.tryParse(parts.first) ?? 0;
    var p = 0;
    if (parts.length > 1) {
      p = int.tryParse(parts[1].padRight(2, '0').substring(0, 2)) ?? 0;
    }
    return (r * 100) + p;
  }
}

class _ChangeItemSheet extends StatefulWidget {
  final String initialTitle;
  final String initialPriceText;
  final List<WishlistItem> wishlistChoices;

  const _ChangeItemSheet({
    required this.initialTitle,
    required this.initialPriceText,
    required this.wishlistChoices,
  });

  @override
  State<_ChangeItemSheet> createState() => _ChangeItemSheetState();
}

class _ChangeItemSheetState extends State<_ChangeItemSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _priceCtrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _priceCtrl = TextEditingController(text: widget.initialPriceText);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          p3.pagePadding,
          20,
          p3.pagePadding,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Check another purchase'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              if (widget.wishlistChoices.isNotEmpty) ...<Widget>[
                Text(
                  Phase3Strings.t('From your wishlist'),
                  style: TextStyle(
                    color: p3.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in widget.wishlistChoices) ...<Widget>[
                  SettingRow(
                    leadingIcon: Icons.bookmark_border_rounded,
                    title: item.title,
                    trailingText: MoneyFormatter.format(item.pricePaise),
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      Navigator.of(context).pop(
                        (
                          id: item.id,
                          title: item.title,
                          pricePaise: item.pricePaise,
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1),
                ],
                const SizedBox(height: 14),
              ],
              TextField(
                controller: _titleCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Item name'),
                  hintText: Phase3Strings.t('e.g. Sony headphones, Laptop'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _priceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                ],
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Item price (₹)'),
                  prefixText: '₹ ',
                  errorText: _errorText,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final price =
                      _AffordabilityCheckScreenState._parseRupeesToPaise(
                    _priceCtrl.text,
                  );
                  final name = _titleCtrl.text.trim();
                  if (name.isEmpty || price <= 0) {
                    setState(() {
                      _errorText = Phase3Strings.t(
                        'Enter a valid item name and amount',
                      );
                    });
                    return;
                  }
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop(
                    (id: null, title: name, pricePaise: price),
                  );
                },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Evaluate Affordability')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditReserveSheet extends StatefulWidget {
  final String initialText;

  const _EditReserveSheet({required this.initialText});

  @override
  State<_EditReserveSheet> createState() => _EditReserveSheetState();
}

class _EditReserveSheetState extends State<_EditReserveSheet> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          p3.pagePadding,
          20,
          p3.pagePadding,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.savingsReserve,
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                Phase3Strings.t(
                  'Minimum balance kept untouched for emergencies.',
                ),
                style: TextStyle(color: p3.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: '${Phase3Strings.savingsReserve} (₹)',
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final val =
                      _AffordabilityCheckScreenState._parseRupeesToPaise(
                    _ctrl.text,
                  );
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop(val);
                },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Update Savings Reserve')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BalanceOverrideSheet extends StatefulWidget {
  final bool initialOverrideActive;
  final String initialBalanceText;
  final String detectedSubtitle;

  const _BalanceOverrideSheet({
    required this.initialOverrideActive,
    required this.initialBalanceText,
    required this.detectedSubtitle,
  });

  @override
  State<_BalanceOverrideSheet> createState() => _BalanceOverrideSheetState();
}

class _BalanceOverrideSheetState extends State<_BalanceOverrideSheet> {
  late final TextEditingController _ctrl;
  late bool _useOverride;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialBalanceText);
    _useOverride = widget.initialOverrideActive;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          p3.pagePadding,
          20,
          p3.pagePadding,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Available cash balance'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                value: _useOverride,
                onChanged: (v) => setState(() => _useOverride = v),
                contentPadding: EdgeInsets.zero,
                title: Text(Phase3Strings.t('Use manual balance override')),
                subtitle: Text(
                  widget.detectedSubtitle,
                  style: TextStyle(color: p3.textSecondary, fontSize: 12.5),
                ),
              ),
              if (_useOverride) ...<Widget>[
                const SizedBox(height: 8),
                TextField(
                  controller: _ctrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: Phase3Strings.t('Override balance (₹)'),
                    prefixText: '₹ ',
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final value = _useOverride
                      ? _AffordabilityCheckScreenState._parseRupeesToPaise(
                          _ctrl.text,
                        )
                      : null;
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop((apply: true, value: value));
                },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Apply Balance')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
