import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'splitwise_contracts.dart';

enum _SettlementAmountChoice { fullBalance, customAmount }

/// Settle up Splitwise balance via UPI with 2-step verification (`SB-1..5`).
class SettleUpBalanceScreen extends StatefulWidget {
  final String? counterpartyId;
  final SettlementController? controller;
  final Clock clock;

  const SettleUpBalanceScreen({
    super.key,
    this.counterpartyId,
    this.controller,
    this.clock = DateTime.now,
  });

  @override
  State<SettleUpBalanceScreen> createState() => _SettleUpBalanceScreenState();
}

class _SettleUpBalanceScreenState extends State<SettleUpBalanceScreen> {
  static final RegExp _vpaRegex = RegExp(r'^[a-zA-Z0-9.\-_]{2,}@[a-zA-Z]{2,}$');

  late final SettlementController _controller;
  late final RelativeDateFormatter _dateFormatter;
  late final TextEditingController _upiController;

  bool _isLoading = true;
  bool _isBusy = false;
  String? _errorMessage;
  SettlementContext? _ctx;

  _SettlementAmountChoice _amountChoice = _SettlementAmountChoice.fullBalance;
  int _customAmountPaise = 0;
  SettlementPayMethod _method = SettlementPayMethod.upi;
  String? _selectedLinkedSmsId;
  bool _awaitingUpiReturnConfirm = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? Phase3RepositoryProvider.settlement;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    _upiController = TextEditingController();
    _upiController.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _upiController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final loaded = await _controller.loadSettlement(
        counterpartyId: widget.counterpartyId,
      );
      if (!mounted) return;
      _upiController.text = loaded.counterparty.upiId ?? '';
      _customAmountPaise = loaded.counterparty.amountYouOwePaise;
      setState(() {
        _ctx = loaded;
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

  int _selectedAmountPaise(SettlementContext ctx) {
    return _amountChoice == _SettlementAmountChoice.fullBalance
        ? ctx.counterparty.amountYouOwePaise
        : _customAmountPaise;
  }

  bool get _isVpaValid {
    if (_method != SettlementPayMethod.upi) return true;
    return _vpaRegex.hasMatch(_upiController.text.trim());
  }

  Future<void> _editCustomAmount(SettlementContext ctx) async {
    final updated = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CustomSettlementAmountSheet(
        initialText: '${_customAmountPaise ~/ 100}',
      ),
    );
    if (updated != null && updated > 0 && mounted) {
      setState(() {
        _amountChoice = _SettlementAmountChoice.customAmount;
        _customAmountPaise = updated;
      });
    }
  }

  Future<void> _initiatePayment(SettlementContext ctx) async {
    final amount = _selectedAmountPaise(ctx);
    if (amount <= 0 || !_isVpaValid) return;

    if (_method == SettlementPayMethod.cashOrManual) {
      await _recordSettled(ctx, amount);
      return;
    }

    setState(() => _isBusy = true);
    try {
      final launched = await _controller.launchUpiIntent(
        upiId: _upiController.text.trim(),
        amountPaise: amount,
        payeeName: ctx.counterparty.name,
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        // SB-4: Do NOT mark settled before explicit confirmation after UPI return
        _awaitingUpiReturnConfirm = launched;
      });
      if (!launched) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              Phase3Strings.t('No UPI app opened. Balance has not been marked settled.'),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _recordSettled(SettlementContext ctx, int amountPaise) async {
    setState(() => _isBusy = true);
    try {
      await _controller.markSettled(
        SettlementRequest(
          counterpartyId: ctx.counterparty.id,
          amountPaise: amountPaise,
          method: _method,
          upiId: _method == SettlementPayMethod.upi
              ? _upiController.text.trim()
              : null,
          linkedSmsId: _selectedLinkedSmsId,
        ),
      );
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _awaitingUpiReturnConfirm = false;
      });
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final ctx = _ctx;

    return StickyBottomScaffold(
      appBar: Phase3AppBar(title: Phase3Strings.settleUp),
      offlineBanner:
          ctx != null && ctx.isOffline ? const Phase3OfflineBanner() : null,
      body: _buildBody(p3, ctx),
      stickyBar: ctx == null ? null : _buildStickyBar(p3, ctx),
    );
  }

  Widget _buildStickyBar(Phase3ThemeExtension p3, SettlementContext ctx) {
    final amount = _selectedAmountPaise(ctx);
    if (_awaitingUpiReturnConfirm) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FilledButton.icon(
            onPressed: _isBusy ? null : () => _recordSettled(ctx, amount),
            icon: const Icon(Icons.check_circle_outline_rounded),
            label: Text(
              '${Phase3Strings.t('Confirm UPI Payment')} (${MoneyFormatter.format(amount)})',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            style: FilledButton.styleFrom(
              minimumSize: Size.fromHeight(p3.minTouchTarget),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _isBusy
                ? null
                : () => setState(() => _awaitingUpiReturnConfirm = false),
            style: OutlinedButton.styleFrom(
              minimumSize: Size.fromHeight(p3.minTouchTarget),
            ),
            child: Text(
              Phase3Strings.t('Payment Not Completed'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }

    final valid = amount > 0 && _isVpaValid;
    return FilledButton.icon(
      onPressed: (!_isBusy && valid) ? () => _initiatePayment(ctx) : null,
      icon: Icon(
        _method == SettlementPayMethod.upi
            ? Icons.payments_outlined
            : Icons.check_rounded,
      ),
      label: Text(
        _method == SettlementPayMethod.upi
            ? '${Phase3Strings.t('Pay')} ${MoneyFormatter.format(amount)} ${Phase3Strings.t('via UPI')}'
            : '${Phase3Strings.t('Record')} ${MoneyFormatter.format(amount)} ${Phase3Strings.t('Settlement')}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
      style: FilledButton.styleFrom(
        minimumSize: Size.fromHeight(p3.minTouchTarget),
      ),
    );
  }

  Widget _buildBody(Phase3ThemeExtension p3, SettlementContext? ctx) {
    if (_isLoading) {
      return const Phase3LoadingSkeleton();
    }
    if (_errorMessage != null || ctx == null) {
      return Phase3ErrorState(
        message: _errorMessage ?? Phase3Strings.defaultErrorMessage,
        onRetry: _load,
      );
    }

    final amount = _selectedAmountPaise(ctx);
    // SB-2: Cash drops by settlement; already-reserved Safe Headroom is NOT double-subtracted.
    final cashAfter = ctx.currentCashBalancePaise - amount;
    final safeHeadroomAfter = ctx.dueAlreadyDeductedFromHeadroom
        ? ctx.projectedSafeHeadroomPaise
        : ctx.projectedSafeHeadroomPaise - amount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Phase3HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${Phase3Strings.settleUp}: ${ctx.counterparty.name}',
                style: TextStyle(
                  color: p3.heroSecondaryText,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                MoneyFormatter.format(amount),
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroPrimaryText,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${Phase3Strings.t('Cash balance after payment')}: ${MoneyFormatter.format(cashAfter)}',
                style: MoneyFormatter.tabular(
                  TextStyle(
                    color: p3.heroSecondaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Phase3StatusChip(
                onHero: true,
                icon: Icons.verified_user_outlined,
                label: ctx.dueAlreadyDeductedFromHeadroom
                    ? '${Phase3Strings.safeHeadroom}: ${MoneyFormatter.format(safeHeadroomAfter)} (${Phase3Strings.t('dues already reserved')})'
                    : '${Phase3Strings.safeHeadroom}: ${MoneyFormatter.format(safeHeadroomAfter)}',
              ),
            ],
          ),
        ),
        if (_awaitingUpiReturnConfirm) ...<Widget>[
          SizedBox(height: p3.sectionGap),
          Phase3SurfaceCard(
            accentTone: Phase3SemanticTone.caution,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.hourglass_top_rounded, color: p3.cautionFg),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    Phase3Strings.t(
                      'Confirm below only if the UPI transfer succeeded in your payment app.',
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
        ],
        SizedBox(height: p3.sectionGap),
        // SB-3: Uniform radio rows for amount choice
        Phase3SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Amount to settle'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Phase3RadioRow<_SettlementAmountChoice>(
                value: _SettlementAmountChoice.fullBalance,
                groupValue: _amountChoice,
                onChanged: (v) {
                  if (v != null) setState(() => _amountChoice = v);
                },
                title: Phase3Strings.t('Full balance owed'),
                trailingText: MoneyFormatter.format(
                  ctx.counterparty.amountYouOwePaise,
                ),
              ),
              const SizedBox(height: 8),
              Phase3RadioRow<_SettlementAmountChoice>(
                value: _SettlementAmountChoice.customAmount,
                groupValue: _amountChoice,
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _amountChoice = v);
                  }
                },
                title: Phase3Strings.t('Custom amount'),
                trailingText: MoneyFormatter.format(_customAmountPaise),
              ),
              const SizedBox(height: 8),
              // SB-5: >=48dp Edit amount button
              Align(
                alignment: Alignment.centerRight,
                child: Phase3ActionChipButton(
                  label: Phase3Strings.t('Edit amount'),
                  icon: Icons.edit_outlined,
                  onPressed: () => _editCustomAmount(ctx),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        // Payment method + VPA validation (SB-3, SB-5)
        Phase3SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Payment method'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Phase3RadioRow<SettlementPayMethod>(
                value: SettlementPayMethod.upi,
                groupValue: _method,
                onChanged: (v) {
                  if (v != null) setState(() => _method = v);
                },
                title: Phase3Strings.t('UPI payment'),
                subtitle: Phase3Strings.t(
                  'Opens your UPI app and asks confirmation on return',
                ),
              ),
              if (_method == SettlementPayMethod.upi) ...<Widget>[
                const SizedBox(height: 10),
                TextField(
                  controller: _upiController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: Phase3Strings.t('Recipient UPI ID (VPA)'),
                    hintText: 'name@bank',
                    errorText: _upiController.text.isEmpty || _isVpaValid
                        ? null
                        : Phase3Strings.t('Enter a valid UPI ID (e.g. name@bank)'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Phase3RadioRow<SettlementPayMethod>(
                value: SettlementPayMethod.cashOrManual,
                groupValue: _method,
                onChanged: (v) {
                  if (v != null) setState(() => _method = v);
                },
                title: Phase3Strings.t('Cash or already paid manually'),
              ),
            ],
          ),
        ),
        SizedBox(height: p3.sectionGap),
        // SB-1: Link Existing Bank SMS card always remains accessible above sticky bar
        Phase3SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Link Existing Bank SMS'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                Phase3Strings.t(
                  'Already paid by bank transfer? Link that debit SMS so Splitwise & balances reconcile.',
                ),
                style: TextStyle(color: p3.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 10),
              if (ctx.linkableSms.isEmpty)
                Text(
                  Phase3Strings.t('No matching unlinked bank SMS found.'),
                  style: TextStyle(
                    color: p3.textSecondary,
                    fontSize: 13,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                for (final sms in ctx.linkableSms) ...<Widget>[
                  Phase3RadioRow<String?>(
                    value: sms.smsId,
                    groupValue: _selectedLinkedSmsId,
                    onChanged: (v) =>
                        setState(() => _selectedLinkedSmsId = v),
                    title: sms.merchant,
                    subtitle: _dateFormatter.formatAbsolute(
                      sms.occurredAt,
                      includeYear: true,
                    ),
                    trailingText: MoneyFormatter.format(-sms.amountPaise),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CustomSettlementAmountSheet extends StatefulWidget {
  final String initialText;

  const _CustomSettlementAmountSheet({required this.initialText});

  @override
  State<_CustomSettlementAmountSheet> createState() =>
      _CustomSettlementAmountSheetState();
}

class _CustomSettlementAmountSheetState
    extends State<_CustomSettlementAmountSheet> {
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
                Phase3Strings.t('Custom settlement amount'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                ],
                decoration: InputDecoration(
                  labelText: Phase3Strings.t('Amount (₹)'),
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  final val =
                      ((double.tryParse(_ctrl.text.trim()) ?? 0) * 100).round();
                  FocusScope.of(context).unfocus();
                  Navigator.of(context).pop(val);
                },
                style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(p3.minTouchTarget),
                ),
                child: Text(Phase3Strings.t('Apply Amount')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
