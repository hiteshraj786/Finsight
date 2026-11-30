import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'splitwise_contracts.dart';

/// Splitwise account, sync, threshold, and settle-up reminder settings (`SS-1..6`).
class SplitwiseSettingsScreen extends StatefulWidget {
  final SplitwiseRepository? repository;
  final Clock clock;

  const SplitwiseSettingsScreen({
    super.key,
    this.repository,
    this.clock = DateTime.now,
  });

  @override
  State<SplitwiseSettingsScreen> createState() =>
      _SplitwiseSettingsScreenState();
}

class _SplitwiseSettingsScreenState extends State<SplitwiseSettingsScreen> {
  late final SplitwiseRepository _repository;
  late final RelativeDateFormatter _dateFormatter;

  bool _isLoading = true;
  bool _isSyncing = false;
  String? _errorMessage;
  SplitwiseSettingsState? _settings;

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
      final loaded = await _repository.loadSettings();
      if (!mounted) return;
      setState(() {
        _settings = loaded;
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
    if (_isSyncing || _settings == null) return;
    setState(() => _isSyncing = true);
    try {
      final syncState = await _repository.syncNow();
      if (!mounted) return;
      setState(() {
        _settings = _settings!.copyWith(sync: syncState);
        _isSyncing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _settings = _settings!.copyWith(
          sync: _settings!.sync.copyWith(errorMessage: e.toString()),
        );
        _isSyncing = false;
      });
    }
  }

  Future<void> _saveUpdate(SplitwiseSettingsState updated) async {
    final prev = _settings;
    setState(() => _settings = updated);
    try {
      await _repository.saveSettings(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() => _settings = prev);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _editThreshold(SplitwiseSettingsState current) async {
    final updatedPaise = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditThresholdSheet(
        initialText: '${current.promptSmsThresholdPaise ~/ 100}',
      ),
    );
    if (updatedPaise != null && mounted) {
      await _saveUpdate(
        current.copyWith(promptSmsThresholdPaise: updatedPaise),
      );
    }
  }

  Future<void> _confirmDisconnect() async {
    final p3 = context.p3;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(Phase3Strings.t('Disconnect Splitwise?')),
        content: Text(
          Phase3Strings.t(
            'Synced history stays locally on device, but two-way sync and settle-up reminders will stop.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            style: TextButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
            ),
            child: Text(Phase3Strings.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: FilledButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
              backgroundColor: p3.negativeFg,
              foregroundColor: Colors.white,
            ),
            child: Text(Phase3Strings.t('Disconnect')),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      try {
        await _repository.disconnect();
        if (!mounted) return;
        Navigator.of(context).pop(true);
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
    final settings = _settings;

    return StickyBottomScaffold(
      // SS-1: accurate Splitwise Settings title
      appBar: Phase3AppBar(title: Phase3Strings.t('Splitwise Settings')),
      offlineBanner: settings != null && settings.sync.isOffline
          ? const Phase3OfflineBanner()
          : null,
      body: _buildBody(p3, settings),
      stickyBar: settings == null || !settings.profile.isConnected
          ? null
          : OutlinedButton.icon(
              onPressed: _confirmDisconnect,
              icon: Icon(Icons.link_off_rounded, color: p3.negativeFg),
              label: Text(
                Phase3Strings.t('Disconnect Splitwise Account'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p3.negativeFg),
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: Size.fromHeight(p3.minTouchTarget),
                side: BorderSide(
                  color: p3.toneBorder(Phase3SemanticTone.negative),
                ),
              ),
            ),
    );
  }

  Widget _buildBody(Phase3ThemeExtension p3, SplitwiseSettingsState? settings) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || settings == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _load,
      );
    }

    final syncText = _isSyncing
        ? Phase3Strings.t('Syncing Splitwise...')
        : settings.sync.lastSyncedAt != null
        ? '${Phase3Strings.t('Last synced')}: ${_dateFormatter.formatRelativeDay(settings.sync.lastSyncedAt!)}'
        : Phase3Strings.t('Not synced yet');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // SS-2: Data-driven identity + >=48dp Sync now action
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                settings.profile.displayName,
                style: TextStyle(
                  color: p3.heroPrimaryText,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (settings.profile.email.isNotEmpty) ...<Widget>[
                const SizedBox(height: 4),
                Text(
                  settings.profile.email,
                  style: TextStyle(color: p3.heroSecondaryText, fontSize: 13.5),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Phase3StatusChip(
                    onHero: true,
                    icon: _isSyncing ? Icons.sync : Icons.schedule_rounded,
                    label: syncText,
                  ),
                  Phase3ActionChipButton(
                    onHero: true,
                    icon: Icons.sync_rounded,
                    label: Phase3Strings.t('Sync now'),
                    onPressed: _isSyncing ? null : _syncNow,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (settings.sync.errorMessage != null) ...<Widget>[
          SizedBox(height: p3.sectionGap),
          Phase3ErrorState(
            title: Phase3Strings.t('Sync error'),
            message: settings.sync.errorMessage,
            onRetry: _syncNow,
          ),
        ],
        SizedBox(height: p3.sectionGap),
        Phase3SurfaceCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SwitchListTile(
                value: settings.autoSyncEnabled,
                onChanged: (v) =>
                    _saveUpdate(settings.copyWith(autoSyncEnabled: v)),
                title: Text(
                  Phase3Strings.t('Two-way Splitwise sync'),
                  style: TextStyle(
                    color: p3.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  Phase3Strings.t(
                    'Pull updated balances and allow pushing split bank SMS transactions.',
                  ),
                  style: TextStyle(color: p3.textSecondary, fontSize: 13),
                ),
              ),
              const Divider(height: 1),
              // SS-5: plain language without technical jargon
              SwitchListTile(
                value: settings.preventDoubleCounting,
                onChanged: (v) =>
                    _saveUpdate(settings.copyWith(preventDoubleCounting: v)),
                title: Text(
                  Phase3Strings.t('Prevent duplicate counting'),
                  style: TextStyle(
                    color: p3.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  Phase3Strings.t(
                    'Match Splitwise charges against your bank SMS debits so only your share counts.',
                  ),
                  style: TextStyle(color: p3.textSecondary, fontSize: 13),
                ),
              ),
              const Divider(height: 1),
              // SS-3: configurable SMS split prompt threshold
              SettingRow(
                leadingIcon: Icons.sms_outlined,
                title: Phase3Strings.t('Prompt to split SMS above'),
                subtitle: Phase3Strings.t(
                  'Offer one-tap Splitwise push for debit alerts above this amount.',
                ),
                trailingText: MoneyFormatter.format(
                  settings.promptSmsThresholdPaise,
                ),
                onTap: () => _editThreshold(settings),
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        // SS-4: Docx-mandated Settle-up Reminders & Lead Time
        Phase3SurfaceCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SwitchListTile(
                value: settings.settleUpRemindersEnabled,
                onChanged: (v) =>
                    _saveUpdate(settings.copyWith(settleUpRemindersEnabled: v)),
                title: Text(
                  Phase3Strings.t('Settle-up reminders'),
                  style: TextStyle(
                    color: p3.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  Phase3Strings.t(
                    'Remind before group due dates and when balances need settling.',
                  ),
                  style: TextStyle(color: p3.textSecondary, fontSize: 13),
                ),
              ),
              if (settings.settleUpRemindersEnabled) ...<Widget>[
                const Divider(height: 1),
                SwitchListTile(
                  value: settings.remindWhenIOwe,
                  onChanged: (v) =>
                      _saveUpdate(settings.copyWith(remindWhenIOwe: v)),
                  title: Text(Phase3Strings.t('Notify when you owe')),
                ),
                SwitchListTile(
                  value: settings.remindWhenOwed,
                  onChanged: (v) =>
                      _saveUpdate(settings.copyWith(remindWhenOwed: v)),
                  title: Text(Phase3Strings.t('Notify when friends owe you')),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        Phase3Strings.t('Reminder lead time'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          for (final days in const <int>[1, 2, 3, 7])
                            ChoiceChip(
                              label: Text(
                                '$days ${days == 1 ? 'day before' : 'days before'}',
                              ),
                              selected: settings.reminderLeadDays == days,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              onSelected: (_) => _saveUpdate(
                                settings.copyWith(reminderLeadDays: days),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _EditThresholdSheet extends StatefulWidget {
  final String initialText;

  const _EditThresholdSheet({required this.initialText});

  @override
  State<_EditThresholdSheet> createState() => _EditThresholdSheetState();
}

class _EditThresholdSheetState extends State<_EditThresholdSheet> {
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
                Phase3Strings.t('SMS split prompt threshold'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Minimum debit amount (₹)'),
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final rupees = int.tryParse(_ctrl.text.trim()) ?? 0;
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop(rupees * 100);
                },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Save Threshold')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
