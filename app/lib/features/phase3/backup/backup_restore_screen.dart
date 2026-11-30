import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_native_channel.dart';
import '../data/phase3_repository_provider.dart';
import 'backup_restore_contracts.dart';

/// Local encrypted backup, passphrase restore, and CSV export screen (`BR-1..5`).
///
/// NOTE: PDF export is intentionally omitted because it is not in
/// `finsight-design-doc.docx` or the codebase.
class BackupRestoreScreen extends StatefulWidget {
  final BackupRestoreController? controller;
  final Clock clock;

  const BackupRestoreScreen({
    super.key,
    this.controller,
    this.clock = DateTime.now,
  });

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  late final BackupRestoreController _controller;
  late final RelativeDateFormatter _dateFormatter;

  bool _isLoading = true;
  bool _isBusy = false;
  String? _errorMessage;
  String? _operationMessage;
  BackupMetadataSnapshot? _meta;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? Phase3RepositoryProvider.backupRestore;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    unawaited(MethodChannelPhase3NativeBridge.instance.setSecureScreen(true));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(MethodChannelPhase3NativeBridge.instance.setSecureScreen(false));
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final data = await _controller.loadMetadata();
      if (!mounted) return;
      setState(() {
        _meta = data;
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

  Future<void> _exportCsv() async {
    setState(() {
      _isBusy = true;
      _operationMessage = null;
    });
    try {
      final pathOrMsg = await _controller.exportCsvStatement();
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _operationMessage = pathOrMsg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _openCreateBackupSheet() async {
    final passphrase = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CreateBackupSheet(),
    );

    if (passphrase != null && mounted) {
      setState(() {
        _isBusy = true;
        _operationMessage = null;
      });
      try {
        final nextMeta = await _controller.exportEncryptedBackup(
          passphrase: passphrase,
        );
        if (!mounted) return;
        setState(() {
          _meta = nextMeta;
          _isBusy = false;
          _operationMessage = nextMeta.statusMessage ??
              Phase3Strings.t('Encrypted backup exported cleanly.');
        });
      } catch (e) {
        if (!mounted) return;
        setState(() => _isBusy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openRestoreSheet() async {
    final request = await showModalBottomSheet<({String pass, RestoreMode mode})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _RestoreBackupSheet(),
    );

    if (request != null && mounted) {
      setState(() {
        _isBusy = true;
        _operationMessage = null;
      });
      try {
        final nextMeta = await _controller.restoreFromBackup(
          passphrase: request.pass,
          mode: request.mode,
        );
        if (!mounted) return;
        setState(() {
          _meta = nextMeta;
          _isBusy = false;
          _operationMessage = nextMeta.statusMessage ??
              Phase3Strings.t('Backup restored cleanly.');
        });
      } catch (e) {
        if (!mounted) return;
        setState(() => _isBusy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final meta = _meta;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(title: Phase3Strings.t('Backup & Restore')),
      offlineBanner:
          meta != null && meta.isOffline ? const Phase3OfflineBanner() : null,
      body: _buildBody(p3, meta),
      stickyBar: FilledButton.icon(
        onPressed: _isBusy ? null : _openCreateBackupSheet,
        icon: const Icon(Icons.enhanced_encryption_outlined),
        label: Text(
          _isBusy
              ? Phase3Strings.t('Working...')
              : '${Phase3Strings.exportAction} ${Phase3Strings.t('Encrypted Backup')}',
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
    Phase3ThemeExtension p3,
    BackupMetadataSnapshot? meta,
  ) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || meta == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _load,
      );
    }

    final lastBackupLabel = meta.lastBackupAt != null
        ? '${_dateFormatter.formatRelativeDay(meta.lastBackupAt!)} · ${_dateFormatter.formatAbsolute(meta.lastBackupAt!, includeYear: true)}'
        : Phase3Strings.t('No backup created yet');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                Phase3Strings.t('Last backup'),
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                lastBackupLabel,
                style: TextStyle(
                  color: p3.heroPrimaryText,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  Phase3StatusChip(
                    onHero: true,
                    icon: Icons.inventory_2_outlined,
                    label:
                        '${meta.transactionCount} transactions · ${meta.categoryCount} categories',
                  ),
                  if (meta.lastBackupSizeBytes != null)
                    Phase3StatusChip(
                      onHero: true,
                      icon: Icons.sd_storage_outlined,
                      label: _formatByteSize(meta.lastBackupSizeBytes!),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (_operationMessage != null) ...<Widget>[
          SizedBox(height: p3.sectionGap),
          Phase3SurfaceCard(
            accentTone: Phase3SemanticTone.positive,
            child: Row(
              children: <Widget>[
                Icon(Icons.check_circle_outline_rounded, color: p3.positiveFg),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _operationMessage!,
                    style: TextStyle(
                      color: p3.positiveFg,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: p3.sectionGap),
        // BR-2 / BR-3: Restore & CSV Export only (no duplicate Encrypted Backup row; no PDF)
        Phase3SurfaceCard(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SettingRow(
                leadingIcon: Icons.restore_page_outlined,
                leadingTone: Phase3SemanticTone.brand,
                title: '${Phase3Strings.restoreAction} ${Phase3Strings.t('from Backup')}',
                subtitle: Phase3Strings.t(
                  'Merge or replace local transactions and categories using your backup passphrase.',
                ),
                trailingText: Phase3Strings.restoreAction,
                onTap: _isBusy ? null : _openRestoreSheet,
              ),
              const Divider(height: 1),
              SettingRow(
                leadingIcon: Icons.table_view_outlined,
                leadingTone: Phase3SemanticTone.positive,
                title: '${Phase3Strings.exportAction} ${Phase3Strings.t('CSV Statement')}',
                subtitle: Phase3Strings.t(
                  'Export readable transaction history as a CSV spreadsheet.',
                ),
                trailingText: Phase3Strings.exportAction,
                onTap: _isBusy ? null : _exportCsv,
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        // BR-1 / BR-5: Token exclusion notice + FLAG_SECURE notice
        Phase3SurfaceCard(
          accentTone: Phase3SemanticTone.neutral,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.security_rounded, size: 18, color: p3.brandFg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      Phase3Strings.t(
                        'Screen capture protection (FLAG_SECURE) protects passphrase and backup views on Android.',
                      ),
                      style: TextStyle(
                        color: p3.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.link_off_rounded, size: 18, color: p3.cautionFg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      Phase3Strings.t(
                        'Splitwise OAuth tokens are never stored in backup files. Reconnect Splitwise after restoring on a new phone.',
                      ),
                      style: TextStyle(
                        color: p3.textSecondary,
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _formatByteSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()} KB';
    }
    return '$bytes B';
  }
}

class _CreateBackupSheet extends StatefulWidget {
  const _CreateBackupSheet();

  @override
  State<_CreateBackupSheet> createState() => _CreateBackupSheetState();
}

class _CreateBackupSheetState extends State<_CreateBackupSheet> {
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final pass = _passCtrl.text;
    final strength = evaluatePassphraseStrength(pass);
    final strengthRatio = switch (strength) {
      BackupPassphraseStrength.weak => 0.33,
      BackupPassphraseStrength.fair => 0.66,
      BackupPassphraseStrength.strong => 1.0,
    };
    final strengthTone = switch (strength) {
      BackupPassphraseStrength.weak => Phase3SemanticTone.negative,
      BackupPassphraseStrength.fair => Phase3SemanticTone.caution,
      BackupPassphraseStrength.strong => Phase3SemanticTone.positive,
    };
    final matches = pass.isNotEmpty && pass == _confirmCtrl.text;
    final valid = pass.trim().length >= 8 && matches;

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
                Phase3Strings.t('Create backup passphrase'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                Phase3Strings.t(
                  'Your passphrase locks the AES-encrypted backup file. Store it safely — FinSight cannot recover a lost passphrase.',
                ),
                style: TextStyle(color: p3.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passCtrl,
                obscureText: _obscure,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Passphrase (min 8 chars)'),
                  suffixIcon: IconButton(
                    tooltip: Phase3Strings.t('Toggle visibility'),
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              LabeledProgressBar(
                progress: strengthRatio,
                tone: strengthTone,
                leftLabel: Phase3Strings.t('Passphrase strength'),
                rightLabel: strength.name.toUpperCase(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirmCtrl,
                obscureText: _obscure,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Confirm passphrase'),
                  errorText: _confirmCtrl.text.isEmpty || matches
                      ? null
                      : Phase3Strings.t('Passphrases do not match'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: valid ? () => Navigator.of(context).pop(pass) : null,
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Encrypt & Export Backup')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RestoreBackupSheet extends StatefulWidget {
  const _RestoreBackupSheet();

  @override
  State<_RestoreBackupSheet> createState() => _RestoreBackupSheetState();
}

class _RestoreBackupSheetState extends State<_RestoreBackupSheet> {
  final TextEditingController _passCtrl = TextEditingController();
  RestoreMode _selectedMode = RestoreMode.merge;

  @override
  void dispose() {
    _passCtrl.dispose();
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
                Phase3Strings.t('Restore from Encrypted Backup'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Phase3RadioRow<RestoreMode>(
                value: RestoreMode.merge,
                groupValue: _selectedMode,
                onChanged: (v) {
                  if (v != null) setState(() => _selectedMode = v);
                },
                title: Phase3Strings.t('Merge with existing data'),
                subtitle: Phase3Strings.t(
                  'Keep current local entries and import missing ones.',
                ),
              ),
              const SizedBox(height: 8),
              Phase3RadioRow<RestoreMode>(
                value: RestoreMode.replace,
                groupValue: _selectedMode,
                onChanged: (v) {
                  if (v != null) setState(() => _selectedMode = v);
                },
                title: Phase3Strings.t('Replace existing local data'),
                subtitle: Phase3Strings.t(
                  'Overwrites current transactions and categories from backup.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Backup passphrase'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _passCtrl.text.trim().length >= 8
                    ? () => Navigator.of(context).pop(
                          (pass: _passCtrl.text, mode: _selectedMode),
                        )
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.restoreAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
