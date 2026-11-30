import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/drift_splitwise_repository.dart';
import '../data/phase3_repository_provider.dart';
import 'connect_splitwise_screen.dart';
import 'splitwise_contracts.dart';
import 'splitwise_group_detail_screen.dart';
import 'splitwise_settings_screen.dart';

/// Main Splitwise hub with Groups, Friends, and Matched tabs (`SG-1..5`, `SF-1..4`, `SX-1..4`).
class SplitwiseHubScreen extends StatefulWidget {
  final SplitwiseRepository? repository;
  final SplitwiseDedupRepository? dedupRepository;
  final SplitwiseAuthController? authController;
  final Clock clock;
  final int initialTab;
  final ValueChanged<String?>? onOpenSettleUp;

  const SplitwiseHubScreen({
    super.key,
    this.repository,
    this.dedupRepository,
    this.authController,
    this.clock = DateTime.now,
    this.initialTab = 0,
    this.onOpenSettleUp,
  });

  @override
  State<SplitwiseHubScreen> createState() => _SplitwiseHubScreenState();
}

class _SplitwiseHubScreenState extends State<SplitwiseHubScreen>
    with SingleTickerProviderStateMixin {
  late final SplitwiseRepository _repository;
  late final SplitwiseDedupRepository _dedupRepository;
  late final RelativeDateFormatter _dateFormatter;
  late final TabController _tabController;

  bool _isLoading = true;
  bool _isSyncing = false;
  String? _errorMessage;
  SplitwiseHubSnapshot? _snapshot;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.splitwise;
    _dedupRepository =
        widget.dedupRepository ?? Phase3RepositoryProvider.splitwiseDedup;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    unawaited(_loadHub());
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadHub() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final hub = await _repository.loadHub();
      if (!mounted) return;
      setState(() {
        _snapshot = hub;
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

  Future<void> _syncNow() async {
    if (_isSyncing) return;
    setState(() => _isSyncing = true);
    try {
      await _repository.syncNow();
      await _loadHub();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _openConnect() async {
    final connected = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ConnectSplitwiseScreen(
          controller:
              widget.authController ?? Phase3RepositoryProvider.splitwiseAuth,
        ),
      ),
    );
    if (connected == true && mounted) {
      await _loadHub();
    }
  }

  Future<void> _openCreateGroupSheet() async {
    final repo = _repository;
    if (repo is! SplitwiseLocalManagement) return;
    final mgmt = repo as SplitwiseLocalManagement;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CreateGroupSheet(mgmt: mgmt),
    );
    if (created == true && mounted) {
      await _loadHub();
    }
  }

  Future<void> _openAddFriendSheet() async {
    final repo = _repository;
    if (repo is! SplitwiseLocalManagement) return;
    final mgmt = repo as SplitwiseLocalManagement;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddFriendSheet(mgmt: mgmt),
    );
    if (created == true && mounted) {
      await _loadHub();
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SplitwiseSettingsScreen(
          repository: _repository,
          clock: widget.clock,
        ),
      ),
    );
    if (mounted) {
      await _loadHub();
    }
  }

  Future<void> _openGroupDetail(String groupId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SplitwiseGroupDetailScreen(
          groupId: groupId,
          repository: _repository,
          dedupRepository: _dedupRepository,
          clock: widget.clock,
          onSettleMember: (memberId) => _triggerSettleUp(memberId),
        ),
      ),
    );
    if (mounted) {
      await _loadHub();
    }
  }

  void _triggerSettleUp(String? counterpartyId) {
    if (widget.onOpenSettleUp != null) {
      widget.onOpenSettleUp!(counterpartyId);
      return;
    }
    Navigator.of(
      context,
    ).pushNamed('/phase3/splitwise/settle', arguments: counterpartyId);
  }

  Future<void> _sendNudge(SplitwiseFriendBalance friend) async {
    try {
      await _repository.sendNudge(friend.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${Phase3Strings.t('Reminder sent to')} ${friend.name}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _confirmMatch(SplitwiseMatchedRecord record) async {
    try {
      await _dedupRepository.confirmMatch(record.id);
      await _loadHub();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _unlinkMatch(SplitwiseMatchedRecord record) async {
    try {
      await _dedupRepository.unlinkMatch(record.id);
      await _loadHub();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Manual SMS <-> Splitwise link picker sheet (`SX-3`).
  Future<void> _openManualLinkPicker(
    SplitwiseHubSnapshot snapshot, {
    SplitwiseMatchedRecord? preselectedRecord,
  }) async {
    final p3 = context.p3;
    String? selectedRecordId =
        preselectedRecord?.id ??
        (snapshot.matchedRecords.isNotEmpty
            ? snapshot.matchedRecords.first.id
            : null);
    String? selectedSmsId = snapshot.unlinkedSmsCandidates.isNotEmpty
        ? snapshot.unlinkedSmsCandidates.first.smsId
        : null;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                p3.pagePadding,
                20,
                p3.pagePadding,
                24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      Phase3Strings.t('Link Bank SMS to Splitwise'),
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      Phase3Strings.t(
                        'Select a Splitwise item and its matching debit SMS so your expense total is not counted twice.',
                      ),
                      style: TextStyle(color: p3.textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    if (snapshot.matchedRecords.isNotEmpty &&
                        preselectedRecord == null) ...<Widget>[
                      Text(
                        Phase3Strings.t('Splitwise expense'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final r in snapshot.matchedRecords) ...<Widget>[
                        Phase3RadioRow<String>(
                          value: r.id,
                          groupValue: selectedRecordId,
                          onChanged: (v) =>
                              setSheetState(() => selectedRecordId = v),
                          title: r.title,
                          trailingText: MoneyFormatter.countedShare(
                            r.countedSharePaise,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                    const SizedBox(height: 8),
                    Text(
                      Phase3Strings.t('Bank SMS candidates'),
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (snapshot.unlinkedSmsCandidates.isEmpty)
                      Phase3EmptyState(
                        icon: Icons.sms_failed_outlined,
                        title: Phase3Strings.t('No unlinked bank SMS found'),
                        message: Phase3Strings.t(
                          'All recent debit alerts are already matched or below threshold.',
                        ),
                      )
                    else ...<Widget>[
                      for (final sms
                          in snapshot.unlinkedSmsCandidates) ...<Widget>[
                        Phase3RadioRow<String>(
                          value: sms.smsId,
                          groupValue: selectedSmsId,
                          onChanged: (v) =>
                              setSheetState(() => selectedSmsId = v),
                          title: sms.merchant,
                          subtitle: _dateFormatter.formatAbsolute(
                            sms.occurredAt,
                            includeYear: true,
                          ),
                          trailingText: MoneyFormatter.format(-sms.amountPaise),
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed:
                            (selectedRecordId != null && selectedSmsId != null)
                            ? () => Navigator.of(sheetCtx).pop(true)
                            : null,
                        style: FilledButton.styleFrom(
                          minimumSize: Size.fromHeight(p3.minTouchTarget),
                        ),
                        child: Text(Phase3Strings.t('Confirm Manual Link')),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (confirmed == true &&
        selectedRecordId != null &&
        selectedSmsId != null &&
        mounted) {
      try {
        await _dedupRepository.linkSmsToExpense(
          recordId: selectedRecordId!,
          smsId: selectedSmsId!,
        );
        await _loadHub();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final snapshot = _snapshot;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(
        title: Phase3Strings.t('Splitwise'),
        trailingAction: IconButton(
          tooltip: Phase3Strings.t('Splitwise Settings'),
          constraints: BoxConstraints.tightFor(
            width: p3.minTouchTarget,
            height: p3.minTouchTarget,
          ),
          onPressed: _openSettings,
          icon: const Icon(Icons.settings_outlined),
        ),
      ),
      offlineBanner: snapshot != null && snapshot.sync.isOffline
          ? const Phase3OfflineBanner()
          : null,
      body: _buildBody(context, p3, snapshot),
      stickyBar: _buildStickyBar(p3, snapshot),
    );
  }

  Widget? _buildStickyBar(
    Phase3ThemeExtension p3,
    SplitwiseHubSnapshot? snapshot,
  ) {
    if (snapshot == null) return null;
    if (!snapshot.profile.isConnected) {
      return FilledButton.icon(
        onPressed: _openConnect,
        icon: const Icon(Icons.link_rounded),
        label: Text(
          Phase3Strings.t('Connect Splitwise'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
        style: FilledButton.styleFrom(
          minimumSize: Size.fromHeight(p3.minTouchTarget),
        ),
      );
    }

    switch (_tabController.index) {
      case 0:
        return FilledButton.icon(
          onPressed: _isSyncing ? null : _syncNow,
          icon: const Icon(Icons.sync_rounded),
          label: Text(
            _isSyncing
                ? Phase3Strings.t('Syncing...')
                : Phase3Strings.t('Sync Splitwise Now'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          style: FilledButton.styleFrom(
            minimumSize: Size.fromHeight(p3.minTouchTarget),
          ),
        );
      case 1:
        // SF-3: payment icon (not +) and disabled when nothing is owed
        final owedFriends = snapshot.friends
            .where((f) => f.netBalancePaise < 0)
            .toList();
        return FilledButton.icon(
          onPressed: owedFriends.isEmpty
              ? null
              : () => _triggerSettleUp(owedFriends.first.id),
          icon: const Icon(Icons.payments_outlined),
          label: Text(
            Phase3Strings.settleUp,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          style: FilledButton.styleFrom(
            minimumSize: Size.fromHeight(p3.minTouchTarget),
          ),
        );
      case 2:
        return FilledButton.icon(
          onPressed: () => _openManualLinkPicker(snapshot),
          icon: const Icon(Icons.add_link_rounded),
          label: Text(
            Phase3Strings.t('Link Bank SMS Manually'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          style: FilledButton.styleFrom(
            minimumSize: Size.fromHeight(p3.minTouchTarget),
          ),
        );
      default:
        return null;
    }
  }

  Widget _buildBody(
    BuildContext context,
    Phase3ThemeExtension p3,
    SplitwiseHubSnapshot? snapshot,
  ) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || snapshot == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _loadHub,
      );
    }

    if (!snapshot.profile.isConnected) {
      return Phase3EmptyState(
        icon: Icons.group_add_outlined,
        title: Phase3Strings.t('Splitwise is not connected'),
        message: Phase3Strings.t(
          'Connect your Splitwise account to track group dues, avoid double-counting, and settle via UPI.',
        ),
        actionLabel: Phase3Strings.t('Connect Splitwise'),
        onAction: _openConnect,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TabBar(
          controller: _tabController,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          tabs: <Tab>[
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${Phase3Strings.t('Groups')} (${snapshot.groups.length})',
                  maxLines: 1,
                ),
              ),
            ),
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${Phase3Strings.t('Friends')} (${snapshot.friends.length})',
                  maxLines: 1,
                ),
              ),
            ),
            // SG-3 / GB-8: "Matched" instead of "Dedup"
            Tab(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${Phase3Strings.matchedTab} (${snapshot.matchedRecords.length})',
                  maxLines: 1,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: p3.sectionGap),
        if (snapshot.sync.errorMessage != null) ...<Widget>[
          Phase3ErrorState(
            title: Phase3Strings.t('Splitwise sync error'),
            message: snapshot.sync.errorMessage,
            onRetry: _syncNow,
          ),
          SizedBox(height: p3.sectionGap),
        ],
        switch (_tabController.index) {
          0 => _buildGroupsTab(p3, snapshot),
          1 => _buildFriendsTab(p3, snapshot),
          _ => _buildMatchedTab(p3, snapshot),
        },
      ],
    );
  }

  Widget _buildGroupsTab(
    Phase3ThemeExtension p3,
    SplitwiseHubSnapshot snapshot,
  ) {
    final netLabel = snapshot.netBalancePaise >= 0
        ? MoneyFormatter.format(snapshot.netBalancePaise, showPlus: true)
        : MoneyFormatter.format(snapshot.netBalancePaise);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // SG-1: Full wrapping copy, zero clipping ("double-counted avoided")
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                Phase3Strings.t('Overall Splitwise balance'),
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                netLabel,
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Phase3StatusChip(
                onHero: true,
                icon: Icons.layers_clear_outlined,
                label:
                    '${MoneyFormatter.format(snapshot.doubleCountedAvoidedPaise)} ${Phase3Strings.t('double-counting avoided')}',
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        if (_repository is SplitwiseLocalManagement) ...<Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: Phase3ActionChipButton(
              label: Phase3Strings.t('New group'),
              icon: Icons.group_add_outlined,
              onPressed: _openCreateGroupSheet,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (snapshot.groups.isEmpty)
          Phase3EmptyState(
            icon: Icons.groups_outlined,
            title: Phase3Strings.t('No active groups'),
            message: Phase3Strings.t(
              'Shared Splitwise groups will appear here after syncing.',
            ),
            actionLabel: _repository is SplitwiseLocalManagement
                ? Phase3Strings.t('Create Group')
                : null,
            onAction: _repository is SplitwiseLocalManagement
                ? _openCreateGroupSheet
                : null,
          )
        else
          for (var i = 0; i < snapshot.groups.length; i++) ...<Widget>[
            _buildGroupCard(p3, snapshot.groups[i]),
            if (i < snapshot.groups.length - 1) const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildGroupCard(Phase3ThemeExtension p3, SplitwiseGroup group) {
    final owes = group.netBalancePaise < 0;
    final settled = group.netBalancePaise == 0;
    final dueSub = group.nextDueDate != null
        ? '${group.memberCount} members · ${_dateFormatter.formatDue(group.nextDueDate!)}'
        : '${group.memberCount} members';

    return Phase3SurfaceCard(
      padding: const EdgeInsets.all(6),
      child: SettingRow(
        leadingIcon: Icons.groups_outlined,
        leadingTone: owes
            ? Phase3SemanticTone.negative
            : settled
            ? Phase3SemanticTone.neutral
            : Phase3SemanticTone.positive,
        title: group.name,
        subtitle: dueSub,
        trailingText: settled
            ? Phase3Strings.t('Settled')
            : owes
            ? MoneyFormatter.format(group.netBalancePaise)
            : MoneyFormatter.format(group.netBalancePaise, showPlus: true),
        onTap: () => _openGroupDetail(group.id),
      ),
    );
  }

  Widget _buildFriendsTab(
    Phase3ThemeExtension p3,
    SplitwiseHubSnapshot snapshot,
  ) {
    final oweYou = snapshot.friends
        .where((f) => f.netBalancePaise > 0)
        .toList();
    final youOwe = snapshot.friends
        .where((f) => f.netBalancePaise < 0)
        .toList();
    final owedTotal = oweYou.fold<int>(0, (s, f) => s + f.netBalancePaise);
    final oweTotal = youOwe.fold<int>(0, (s, f) => s + (-f.netBalancePaise));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // SF-1: count derived strictly from friends owing you (> 0)
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${oweYou.length} ${oweYou.length == 1 ? Phase3Strings.t('friend owes you') : Phase3Strings.t('friends owe you')}',
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                MoneyFormatter.format(owedTotal, showPlus: owedTotal > 0),
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Phase3StatusChip(
                onHero: true,
                icon: Icons.payments_outlined,
                label:
                    '${Phase3Strings.t('You owe')}: ${MoneyFormatter.format(oweTotal)}',
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        if (_repository is SplitwiseLocalManagement) ...<Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: Phase3ActionChipButton(
              label: Phase3Strings.t('Add friend'),
              icon: Icons.person_add_outlined,
              onPressed: _openAddFriendSheet,
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (snapshot.friends.isEmpty)
          Phase3EmptyState(
            icon: Icons.person_outline_rounded,
            title: Phase3Strings.t('No friend balances'),
            message: Phase3Strings.t(
              'Individual balances with Splitwise friends appear here.',
            ),
            actionLabel: _repository is SplitwiseLocalManagement
                ? Phase3Strings.t('Add Friend')
                : null,
            onAction: _repository is SplitwiseLocalManagement
                ? _openAddFriendSheet
                : null,
          )
        else
          for (var i = 0; i < snapshot.friends.length; i++) ...<Widget>[
            _buildFriendCard(p3, snapshot.friends[i]),
            if (i < snapshot.friends.length - 1) const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildFriendCard(
    Phase3ThemeExtension p3,
    SplitwiseFriendBalance friend,
  ) {
    final youOwe = friend.netBalancePaise < 0;
    final owedToYou = friend.netBalancePaise > 0;
    final tone = youOwe
        ? Phase3SemanticTone.negative
        : owedToYou
        ? Phase3SemanticTone.positive
        : Phase3SemanticTone.neutral;

    return Phase3SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                radius: 20,
                backgroundColor: p3.neutralBg,
                child: Text(
                  friend.name.isEmpty
                      ? '?'
                      : friend.name.trim()[0].toUpperCase(),
                  style: TextStyle(
                    color: p3.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // SF-2: neutral counterparty name & subtitle; status badge carries semantic tone
                    Text(
                      friend.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (friend.subtitle.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        friend.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p3.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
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
                    youOwe
                        ? MoneyFormatter.format(friend.netBalancePaise)
                        : MoneyFormatter.format(
                            friend.netBalancePaise,
                            showPlus: owedToYou,
                          ),
                    style: MoneyFormatter.tabular(
                      TextStyle(
                        color: p3.toneForeground(tone),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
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
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Phase3StatusChip(
                label: youOwe
                    ? Phase3Strings.t('You owe')
                    : owedToYou
                    ? Phase3Strings.t('Owes you')
                    : Phase3Strings.t('Settled'),
                icon: youOwe
                    ? Icons.arrow_upward_rounded
                    : owedToYou
                    ? Icons.arrow_downward_rounded
                    : Icons.check_rounded,
                tone: tone,
              ),
              // SF-4: >=48x48dp action buttons instead of tiny inline links
              if (owedToYou && friend.canNudge)
                Phase3ActionChipButton(
                  label: Phase3Strings.t('Send nudge'),
                  icon: Icons.notifications_none_rounded,
                  onPressed: () => _sendNudge(friend),
                ),
              if (youOwe)
                Phase3ActionChipButton(
                  label: Phase3Strings.settleUp,
                  icon: Icons.payments_outlined,
                  tone: Phase3SemanticTone.negative,
                  onPressed: () => _triggerSettleUp(friend.id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMatchedTab(
    Phase3ThemeExtension p3,
    SplitwiseHubSnapshot snapshot,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (snapshot.matchedRecords.isEmpty)
          Phase3EmptyState(
            icon: Icons.link_rounded,
            title: Phase3Strings.t('No matched transactions yet'),
            message: Phase3Strings.t(
              'Matched bank SMS debits and Splitwise splits will appear here.',
            ),
          )
        else
          for (var i = 0; i < snapshot.matchedRecords.length; i++) ...<Widget>[
            _buildMatchedCard(p3, snapshot, snapshot.matchedRecords[i]),
            if (i < snapshot.matchedRecords.length - 1)
              const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildMatchedCard(
    Phase3ThemeExtension p3,
    SplitwiseHubSnapshot snapshot,
    SplitwiseMatchedRecord record,
  ) {
    final (badgeLabel, badgeIcon, badgeTone) = switch (record.badgeType) {
      MatchBadgeType.autoMatched => (
        Phase3Strings.autoMatched,
        Icons.check_circle_outline_rounded,
        Phase3SemanticTone.positive,
      ),
      MatchBadgeType.needsReview => (
        Phase3Strings.needsReview,
        Icons.warning_amber_rounded,
        Phase3SemanticTone.caution,
      ),
      MatchBadgeType.manuallyLinked => (
        Phase3Strings.manuallyLinked,
        Icons.link_rounded,
        Phase3SemanticTone.brand,
      ),
    };

    return Phase3SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      record.title,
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
                      '${record.smsSummary} · ${_dateFormatter.formatAbsolute(record.occurredAt)}',
                      style: TextStyle(color: p3.textSecondary, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // SX-2 / GB-9: "Counted: ₹600" instead of "-₹600"
              Flexible(
                flex: 2,
                child: Text(
                  MoneyFormatter.countedShare(record.countedSharePaise),
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: MoneyFormatter.tabular(
                    TextStyle(
                      color: p3.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${Phase3Strings.t('Bank SMS debit')}: ${MoneyFormatter.format(record.smsTotalPaise)}',
            style: MoneyFormatter.tabular(
              TextStyle(color: p3.textSecondary, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Phase3StatusChip(
                label: badgeLabel,
                icon: badgeIcon,
                tone: badgeTone,
              ),
              if (record.badgeType == MatchBadgeType.needsReview)
                Phase3ActionChipButton(
                  label: Phase3Strings.t('Confirm match'),
                  icon: Icons.check_rounded,
                  tone: Phase3SemanticTone.positive,
                  onPressed: () => _confirmMatch(record),
                ),
              if (snapshot.unlinkedSmsCandidates.isNotEmpty)
                Phase3ActionChipButton(
                  label: Phase3Strings.t('Link SMS'),
                  icon: Icons.add_link_rounded,
                  onPressed: () => _openManualLinkPicker(
                    snapshot,
                    preselectedRecord: record,
                  ),
                ),
              if (record.linkedSmsId != null)
                Phase3ActionChipButton(
                  label: Phase3Strings.t('Unlink'),
                  icon: Icons.link_off_rounded,
                  tone: Phase3SemanticTone.neutral,
                  onPressed: () => _unlinkMatch(record),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CreateGroupSheet extends StatefulWidget {
  final SplitwiseLocalManagement mgmt;

  const _CreateGroupSheet({required this.mgmt});

  @override
  State<_CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends State<_CreateGroupSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _membersCtrl;
  String? _err;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _membersCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _membersCtrl.dispose();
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
                Phase3Strings.t('Create Splitwise Group'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Group name'),
                  hintText: Phase3Strings.t('e.g. Flat 402, Goa Trip'),
                  errorText: _err,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _membersCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Member names (comma separated)'),
                  hintText: Phase3Strings.t('e.g. Rahul, Aman'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving
                    ? null
                    : () async {
                        final cleanName = _nameCtrl.text.trim();
                        if (cleanName.isEmpty) {
                          setState(() => _err = Phase3Strings.t('Enter a group name'));
                          return;
                        }
                        setState(() => _saving = true);
                        final members = _membersCtrl.text
                            .split(',')
                            .map((s) => s.trim())
                            .where((s) => s.isNotEmpty)
                            .map((s) => (name: s, upiId: null))
                            .toList();
                        await widget.mgmt.createGroup(
                          name: cleanName,
                          members: members,
                        );
                        if (!mounted) return;
                        FocusScope.of(this.context).unfocus();
                        Navigator.of(this.context).pop(true);
                      },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Create Group')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddFriendSheet extends StatefulWidget {
  final SplitwiseLocalManagement mgmt;

  const _AddFriendSheet({required this.mgmt});

  @override
  State<_AddFriendSheet> createState() => _AddFriendSheetState();
}

class _AddFriendSheetState extends State<_AddFriendSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _upiCtrl;
  String? _err;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _upiCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _upiCtrl.dispose();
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
                Phase3Strings.t('Add Splitwise Friend'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Friend name'),
                  errorText: _err,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _upiCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('UPI ID (optional)'),
                  hintText: 'name@bank',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving
                    ? null
                    : () async {
                        final cleanName = _nameCtrl.text.trim();
                        if (cleanName.isEmpty) {
                          setState(() => _err = Phase3Strings.t('Enter a friend name'));
                          return;
                        }
                        setState(() => _saving = true);
                        await widget.mgmt.addFriend(
                          name: cleanName,
                          upiId: _upiCtrl.text.trim().isEmpty
                              ? null
                              : _upiCtrl.text.trim(),
                        );
                        if (!mounted) return;
                        FocusScope.of(this.context).unfocus();
                        Navigator.of(this.context).pop(true);
                      },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Add Friend')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
