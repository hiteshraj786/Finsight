import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../affordability/affordability_check_screen.dart';
import '../affordability/affordability_contracts.dart';
import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'add_wishlist_item_screen.dart';

enum _WishlistFilter { all, ready, notYet }

/// Wishlist overview linked directly to live Safe Headroom (`WL-1..5`).
class WishlistScreen extends StatefulWidget {
  final WishlistRepository? repository;
  final AffordabilityRepository? affordabilityRepository;
  final Clock clock;

  const WishlistScreen({
    super.key,
    this.repository,
    this.affordabilityRepository,
    this.clock = DateTime.now,
  });

  @override
  State<WishlistScreen> createState() => _WishlistScreenState();
}

class _WishlistScreenState extends State<WishlistScreen> {
  late final WishlistRepository _repository;
  late final RelativeDateFormatter _dateFormatter;

  bool _isLoading = true;
  String? _errorMessage;
  WishlistSnapshot? _snapshot;
  _WishlistFilter _filter = _WishlistFilter.all;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.wishlist;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    unawaited(_load());
  }

  Future<void> _load() async {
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  bool _isReady(WishlistItem item, int safeHeadroomPaise) {
    return !item.isPurchased &&
        safeHeadroomPaise >= item.pricePaise &&
        item.pricePaise > 0;
  }

  Future<void> _openAddEdit([WishlistItem? existing]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AddWishlistItemScreen(
          repository: _repository,
          initialItem: existing,
          clock: widget.clock,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _openAffordability(WishlistItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AffordabilityCheckScreen(
          repository: widget.affordabilityRepository ??
              Phase3RepositoryProvider.affordability,
          wishlistRepository: _repository,
          initialItemId: item.id,
          presetTitle: item.title,
          presetPricePaise: item.pricePaise,
          clock: widget.clock,
        ),
      ),
    );
    if (mounted) {
      await _load();
    }
  }

  Future<void> _confirmDelete(WishlistItem item) async {
    final p3 = context.p3;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(Phase3Strings.t('Remove wishlist item?')),
        content: Text('${item.title} (${MoneyFormatter.format(item.pricePaise)})'),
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
            child: Text(Phase3Strings.t('Remove')),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await _repository.deleteItem(item.id);
        await _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _markPurchased(WishlistItem item) async {
    try {
      await _repository.markPurchased(item.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final snapshot = _snapshot;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(
        title: Phase3Strings.t('Wishlist'),
        trailingAction: IconButton(
          tooltip: Phase3Strings.refresh,
          constraints: BoxConstraints.tightFor(
            width: p3.minTouchTarget,
            height: p3.minTouchTarget,
          ),
          onPressed: _isLoading ? null : _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ),
      offlineBanner:
          snapshot != null && snapshot.isOffline ? const Phase3OfflineBanner() : null,
      body: _buildBody(context, p3, snapshot),
      stickyBar: FilledButton.icon(
        onPressed: () => _openAddEdit(),
        icon: const Icon(Icons.add_rounded),
        label: Text(
          Phase3Strings.t('Add Wishlist Item'),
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
    WishlistSnapshot? snapshot,
  ) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || snapshot == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _load,
      );
    }

    final activeItems = snapshot.items.where((i) => !i.isPurchased).toList();
    final readyItems = activeItems
        .where((i) => _isReady(i, snapshot.safeHeadroomPaise))
        .toList();
    final notYetItems = activeItems
        .where((i) => !_isReady(i, snapshot.safeHeadroomPaise))
        .toList();

    final visibleItems = switch (_filter) {
      _WishlistFilter.all => activeItems,
      _WishlistFilter.ready => readyItems,
      _WishlistFilter.notYet => notYetItems,
    };

    // WL-1: totals strictly derived from live items
    final totalPaise = activeItems.fold<int>(0, (sum, i) => sum + i.pricePaise);
    final readyTotalPaise =
        readyItems.fold<int>(0, (sum, i) => sum + i.pricePaise);
    final overallRatio = totalPaise <= 0
        ? 0.0
        : (math.max(0, snapshot.safeHeadroomPaise) / totalPaise).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${Phase3Strings.t('Ready to buy')}: ${MoneyFormatter.format(readyTotalPaise)} ${Phase3Strings.t('of')} ${MoneyFormatter.format(totalPaise)}',
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Phase3StatusChip(
                onHero: true,
                icon: Icons.verified_user_outlined,
                label:
                    '${Phase3Strings.safeHeadroom}: ${MoneyFormatter.format(snapshot.safeHeadroomPaise)}',
              ),
              const SizedBox(height: 12),
              LabeledProgressBar(
                progress: overallRatio,
                onHero: true,
                leftLabel: Phase3Strings.t('Headroom coverage'),
                rightLabel: '${(overallRatio * 100).round()}%',
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            ChoiceChip(
              label: Text('${Phase3Strings.t('All')} (${activeItems.length})'),
              selected: _filter == _WishlistFilter.all,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) => setState(() => _filter = _WishlistFilter.all),
            ),
            ChoiceChip(
              label: Text('${Phase3Strings.t('Ready')} (${readyItems.length})'),
              selected: _filter == _WishlistFilter.ready,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) => setState(() => _filter = _WishlistFilter.ready),
            ),
            ChoiceChip(
              label:
                  Text('${Phase3Strings.notYetTab} (${notYetItems.length})'),
              selected: _filter == _WishlistFilter.notYet,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) =>
                  setState(() => _filter = _WishlistFilter.notYet),
            ),
          ],
        ),
        SizedBox(height: p3.sectionGap),
        if (visibleItems.isEmpty)
          Phase3EmptyState(
            icon: Icons.bookmark_border_rounded,
            title: Phase3Strings.t('No wishlist items in this view'),
            message: Phase3Strings.t(
              'Save planned purchases to track when your safe headroom can cover them.',
            ),
            actionLabel: Phase3Strings.t('Add Wishlist Item'),
            onAction: () => _openAddEdit(),
          )
        else
          for (var i = 0; i < visibleItems.length; i++) ...<Widget>[
            _buildWishlistCard(
              p3,
              visibleItems[i],
              snapshot.safeHeadroomPaise,
            ),
            if (i < visibleItems.length - 1) const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildWishlistCard(
    Phase3ThemeExtension p3,
    WishlistItem item,
    int safeHeadroomPaise,
  ) {
    final ready = _isReady(item, safeHeadroomPaise);
    final fundedRatio = item.pricePaise <= 0
        ? 0.0
        : (math.max(0, safeHeadroomPaise) / item.pricePaise).clamp(0.0, 1.0);
    final deficitPaise = math.max(0, item.pricePaise - safeHeadroomPaise);
    final priorityLabel = switch (item.priority) {
      WishlistPriority.high => Phase3Strings.t('High'),
      WishlistPriority.medium => Phase3Strings.t('Medium'),
      WishlistPriority.low => Phase3Strings.t('Low'),
    };
    final priorityTone = switch (item.priority) {
      WishlistPriority.high => Phase3SemanticTone.brand,
      WishlistPriority.medium => Phase3SemanticTone.neutral,
      WishlistPriority.low => Phase3SemanticTone.neutral,
    };

    return Phase3SurfaceCard(
      padding: const EdgeInsets.all(6),
      child: InkWell(
        onTap: () => _openAffordability(item),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(10),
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
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p3.textPrimary,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${Phase3Strings.t('Target')}: ${_dateFormatter.formatAbsolute(item.targetDate, includeYear: true)}',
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
                    constraints: const BoxConstraints(maxWidth: 108),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        MoneyFormatter.format(item.pricePaise),
                        style: MoneyFormatter.tabular(
                          TextStyle(
                            color: p3.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: Phase3Strings.moreActionsTooltip,
                    onSelected: (action) {
                      switch (action) {
                        case 'check':
                          unawaited(_openAffordability(item));
                        case 'edit':
                          unawaited(_openAddEdit(item));
                        case 'purchased':
                          unawaited(_markPurchased(item));
                        case 'remove':
                          unawaited(_confirmDelete(item));
                      }
                    },
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      PopupMenuItem<String>(
                        value: 'check',
                        child: Text(Phase3Strings.t('Check affordability')),
                      ),
                      PopupMenuItem<String>(
                        value: 'edit',
                        child: Text(Phase3Strings.t('Edit')),
                      ),
                      PopupMenuItem<String>(
                        value: 'purchased',
                        child: Text(Phase3Strings.t('Mark purchased')),
                      ),
                      PopupMenuItem<String>(
                        value: 'remove',
                        child: Text(Phase3Strings.t('Remove')),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  Phase3StatusChip(
                    label: ready
                        ? Phase3Strings.verdictSafe
                        : '${MoneyFormatter.format(deficitPaise)} ${Phase3Strings.t('short')}',
                    icon: ready
                        ? Icons.check_circle_outline_rounded
                        : Icons.hourglass_bottom_rounded,
                    tone: ready
                        ? Phase3SemanticTone.positive
                        : Phase3SemanticTone.caution,
                  ),
                  Phase3StatusChip(
                    label: '${Phase3Strings.t('Priority')}: $priorityLabel',
                    icon: Icons.flag_outlined,
                    tone: priorityTone,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LabeledProgressBar(
                progress: fundedRatio,
                tone: ready
                    ? Phase3SemanticTone.positive
                    : Phase3SemanticTone.brand,
                leftLabel: ready
                    ? Phase3Strings.t('Covered by safe headroom')
                    : Phase3Strings.t('Headroom progress'),
                rightLabel: '${(fundedRatio * 100).round()}%',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
