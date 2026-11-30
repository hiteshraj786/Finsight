import 'dart:async';

import 'package:flutter/material.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/drift_splitwise_repository.dart';
import '../data/phase3_repository_provider.dart';
import 'splitwise_contracts.dart';

/// Splitwise sign-in & permission consent screen (`CS-1..6`).
class ConnectSplitwiseScreen extends StatefulWidget {
  final SplitwiseAuthController? controller;
  final VoidCallback? onConnected;

  const ConnectSplitwiseScreen({super.key, this.controller, this.onConnected});

  @override
  State<ConnectSplitwiseScreen> createState() => _ConnectSplitwiseScreenState();
}

class _ConnectSplitwiseScreenState extends State<ConnectSplitwiseScreen> {
  late final SplitwiseAuthController _controller;
  late SplitwiseOAuthPhase _phase;
  StreamSubscription<SplitwiseOAuthPhase>? _sub;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? Phase3RepositoryProvider.splitwiseAuth;
    _phase = _controller.initialPhase;
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  void _startConnect() {
    unawaited(_sub?.cancel());
    _sub = _controller.connect().listen((phase) {
      if (!mounted) return;
      setState(() => _phase = phase);
    });
  }

  Future<void> _openApiKeySheet() async {
    final ctrl = _controller;
    if (ctrl is! LiveSplitwiseAuthController) return;
    final key = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _SplitwiseApiKeySheet(),
    );
    if (key != null && key.isNotEmpty && mounted) {
      setState(() => _phase = SplitwiseOAuthPhase.waitingForCallback);
      try {
        await ctrl.connectUsingApiKey(key);
        if (!mounted) return;
        setState(() => _phase = SplitwiseOAuthPhase.connected);
      } catch (e) {
        if (!mounted) return;
        setState(() => _phase = SplitwiseOAuthPhase.tokenExchangeFailed);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _cancelConnect() async {
    await _controller.cancel();
    await _sub?.cancel();
    if (!mounted) return;
    setState(() => _phase = SplitwiseOAuthPhase.cancelledOrDenied);
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final inProgress =
        _phase == SplitwiseOAuthPhase.openingBrowser ||
        _phase == SplitwiseOAuthPhase.waitingForCallback;

    return StickyBottomScaffold(
      // CS-1: accurate screen title (never "Transaction Details")
      appBar: Phase3AppBar(title: Phase3Strings.t('Connect Splitwise')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Phase3HeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // CS-2: plain-language privacy pill without technical jargon or overclaim
                Phase3StatusChip(
                  onHero: true,
                  icon: Icons.verified_user_outlined,
                  label: Phase3Strings.t('Encrypted local storage'),
                ),
                const SizedBox(height: 12),
                Text(
                  Phase3Strings.t(
                    'Keep shared bills and personal cashflow in sync',
                  ),
                  style: TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  Phase3Strings.t(
                    'Only your share counts towards budgets and forecasts. Optional 2-way sync pushes expenses you choose to split.',
                  ),
                  style: TextStyle(
                    color: p3.heroSecondaryText,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: p3.sectionGap),
          _buildPhaseStatusCard(p3),
          SizedBox(height: p3.sectionGap),
          // CS-3: unclipped multi-line benefit explanations without overclaim pills
          Phase3SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _benefitRow(
                  p3,
                  Icons.pie_chart_outline_rounded,
                  Phase3Strings.t('Only count your share'),
                  Phase3Strings.t(
                    'When you pay a group bill and add it to Splitwise, FinSight counts only your personal portion instead of the full charge.',
                  ),
                ),
                const Divider(height: 22),
                _benefitRow(
                  p3,
                  Icons.event_note_outlined,
                  Phase3Strings.t('Include group dues in forecasts'),
                  Phase3Strings.t(
                    'Pending balances you owe in groups feed into Upcoming Forecast and Safe headroom checks.',
                  ),
                ),
                const Divider(height: 22),
                _benefitRow(
                  p3,
                  Icons.call_split_rounded,
                  Phase3Strings.t('Push parsed SMS debits on demand'),
                  Phase3Strings.t(
                    'Review any eligible debit SMS and send a split directly to a Splitwise group when you choose.',
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: p3.sectionGap),
          // CS-4: clear 3-person split example math
          Phase3SurfaceCard(
            accentTone: Phase3SemanticTone.brand,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  Phase3Strings.t('Example: ₹2,400 dinner split 3 ways'),
                  style: TextStyle(
                    color: p3.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${Phase3Strings.t('Your share')}: ${MoneyFormatter.format(80000)} · ${Phase3Strings.t('Owed back by 2 friends')}: ${MoneyFormatter.format(160000, showPlus: true)}',
                  style: MoneyFormatter.tabular(
                    TextStyle(
                      color: p3.brandFg,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // CS-5: accurate permission disclosure covering read & optional push
          Text(
            Phase3Strings.t(
              'You will sign in with Splitwise to grant read access for groups and balances, plus write access if you push split expenses from FinSight.',
            ),
            style: TextStyle(
              color: p3.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          if (_controller is LiveSplitwiseAuthController &&
              _phase != SplitwiseOAuthPhase.connected) ...<Widget>[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: inProgress ? null : _openApiKeySheet,
                style: TextButton.styleFrom(
                  minimumSize: Size(88, p3.minTouchTarget),
                ),
                icon: const Icon(Icons.vpn_key_outlined, size: 18),
                label: Text(Phase3Strings.t('Use Splitwise API Key instead')),
              ),
            ),
          ],
        ],
      ),
      stickyBar: inProgress
          ? OutlinedButton(
              onPressed: _cancelConnect,
              style: OutlinedButton.styleFrom(
                minimumSize: Size.fromHeight(p3.minTouchTarget),
              ),
              child: Text(
                Phase3Strings.t('Cancel sign-in'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            )
          : FilledButton(
              onPressed: _phase == SplitwiseOAuthPhase.connected
                  ? (widget.onConnected ??
                        () => Navigator.of(context).pop(true))
                  : _startConnect,
              style: FilledButton.styleFrom(
                minimumSize: Size.fromHeight(p3.minTouchTarget),
              ),
              child: Text(
                switch (_phase) {
                  SplitwiseOAuthPhase.connected => Phase3Strings.t(
                    'Continue to Splitwise',
                  ),
                  SplitwiseOAuthPhase.cancelledOrDenied ||
                  SplitwiseOAuthPhase.networkError ||
                  SplitwiseOAuthPhase.tokenExchangeFailed => Phase3Strings.t(
                    'Retry Connection',
                  ),
                  _ => Phase3Strings.t('Authorize with Splitwise'),
                },
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
    );
  }

  Widget _buildPhaseStatusCard(Phase3ThemeExtension p3) {
    return switch (_phase) {
      SplitwiseOAuthPhase.idle => const SizedBox.shrink(),
      SplitwiseOAuthPhase.openingBrowser => Phase3SurfaceCard(
        accentTone: Phase3SemanticTone.brand,
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                Phase3Strings.t('Opening browser to authorize Splitwise...'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
      SplitwiseOAuthPhase.waitingForCallback => Phase3SurfaceCard(
        accentTone: Phase3SemanticTone.brand,
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                Phase3Strings.t(
                  'Waiting for Splitwise confirmation in your browser...',
                ),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
      SplitwiseOAuthPhase.cancelledOrDenied => Phase3SurfaceCard(
        accentTone: Phase3SemanticTone.caution,
        child: Row(
          children: <Widget>[
            Icon(Icons.info_outline_rounded, color: p3.cautionFg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                Phase3Strings.t(
                  'Splitwise authorization was cancelled or denied. You can try again whenever ready.',
                ),
                style: TextStyle(
                  color: p3.cautionFg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
      SplitwiseOAuthPhase.networkError => Phase3ErrorState(
        title: Phase3Strings.t('Network error'),
        message: Phase3Strings.t(
          'Could not reach Splitwise. Check your internet connection and retry.',
        ),
        onRetry: _startConnect,
      ),
      SplitwiseOAuthPhase.tokenExchangeFailed => Phase3ErrorState(
        title: Phase3Strings.t('Token exchange failed'),
        message: Phase3Strings.t(
          'Authorization returned, but secure sign-in completion failed. Please try again.',
        ),
        onRetry: _startConnect,
      ),
      SplitwiseOAuthPhase.connected => Phase3SurfaceCard(
        accentTone: Phase3SemanticTone.positive,
        child: Row(
          children: <Widget>[
            Icon(Icons.check_circle_rounded, color: p3.positiveFg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                Phase3Strings.t('Splitwise connected cleanly.'),
                style: TextStyle(
                  color: p3.positiveFg,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    };
  }

  Widget _benefitRow(
    Phase3ThemeExtension p3,
    IconData icon,
    String title,
    String body,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: p3.brandBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: p3.brandFg, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: TextStyle(
                  color: p3.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SplitwiseApiKeySheet extends StatefulWidget {
  const _SplitwiseApiKeySheet();

  @override
  State<_SplitwiseApiKeySheet> createState() => _SplitwiseApiKeySheetState();
}

class _SplitwiseApiKeySheetState extends State<_SplitwiseApiKeySheet> {
  late final TextEditingController _keyCtrl;

  @override
  void initState() {
    super.initState();
    _keyCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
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
                Phase3Strings.t('Connect with Splitwise API Key'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                Phase3Strings.t(
                  'Paste your personal Splitwise v3 API key to sync live groups, friends, and expenses.',
                ),
                style: TextStyle(color: p3.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _keyCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Splitwise API key'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop(_keyCtrl.text.trim());
                },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Verify & Connect')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
