import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';
import 'forecast_contracts.dart';

/// Form for creating or editing a scheduled outflow (`AO-1..6`).
class AddScheduledOutflowScreen extends StatefulWidget {
  final ForecastRepository? repository;
  final ScheduledOutflow? initialOutflow;
  final Clock clock;

  const AddScheduledOutflowScreen({
    super.key,
    this.repository,
    this.initialOutflow,
    this.clock = DateTime.now,
  });

  @override
  State<AddScheduledOutflowScreen> createState() =>
      _AddScheduledOutflowScreenState();
}

class _AddScheduledOutflowScreenState extends State<AddScheduledOutflowScreen> {
  final _formKey = GlobalKey<FormState>();
  late final ForecastRepository _repository;
  late final RelativeDateFormatter _dateFormatter;
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _categoryController;

  late int _billingDay;
  late OutflowFrequency _frequency;
  late OutflowPaymentMode _paymentMode;
  late bool _reminderEnabled;
  late int _reminderDaysBefore;
  late bool _autoMatchSms;

  bool _isDirty = false;
  bool _isSaving = false;

  bool get _isEditing => widget.initialOutflow != null;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.forecast;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);
    final initial = widget.initialOutflow;

    _titleController = TextEditingController(text: initial?.title ?? '');
    _amountController = TextEditingController(
      text: initial == null
          ? ''
          : _formatEditableRupees(initial.amountPaise),
    );
    _categoryController = TextEditingController(
      text: initial?.category ?? 'Bills & Utilities',
    );
    _billingDay = initial?.billingDay ?? widget.clock().day.clamp(1, 28);
    _frequency = initial?.frequency ?? OutflowFrequency.monthly;
    _paymentMode = initial?.paymentMode ?? OutflowPaymentMode.autoDebit;
    _reminderEnabled = initial?.reminderEnabled ?? true;
    _reminderDaysBefore = initial?.reminderDaysBefore ?? 2;
    _autoMatchSms = initial?.autoMatchSms ?? true;

    _titleController.addListener(_markDirty);
    _amountController.addListener(_markDirty);
    _categoryController.addListener(_markDirty);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _categoryController.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_isDirty) {
      setState(() => _isDirty = true);
    } else {
      setState(() {});
    }
  }

  int get _parsedAmountPaise {
    final clean = _amountController.text.replaceAll(',', '').trim();
    if (clean.isEmpty) return 0;
    final parts = clean.split('.');
    final rupees = int.tryParse(parts.first) ?? 0;
    var paise = 0;
    if (parts.length > 1) {
      final frac = parts[1].padRight(2, '0').substring(0, 2);
      paise = int.tryParse(frac) ?? 0;
    }
    return (rupees * 100) + paise;
  }

  DateTime _computeNextDueDate() {
    final now = widget.clock().toLocal();
    final safeDay = _billingDay.clamp(1, 28);
    var candidate = DateTime(now.year, now.month, safeDay);
    if (candidate.isBefore(DateTime(now.year, now.month, now.day))) {
      candidate = DateTime(now.year, now.month + 1, safeDay);
    }
    return candidate;
  }

  Future<void> _handleBackPressed() async {
    if (!_isDirty || _isSaving) {
      Navigator.of(context).pop(false);
      return;
    }
    final discard = await showDiscardChangesDialog(context);
    if (discard && mounted) {
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _pickBillingDay() async {
    final p3 = context.p3;
    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(p3.pagePadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Select billing day of month'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 28,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemBuilder: (_, idx) {
                  final day = idx + 1;
                  final selected = day == _billingDay;
                  return InkWell(
                    onTap: () => Navigator.of(sheetContext).pop(day),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: selected ? p3.brandFg : p3.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected ? p3.brandFg : p3.borderSubtle,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$day',
                          style: TextStyle(
                            color: selected ? Colors.white : p3.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _billingDay = chosen;
        _isDirty = true;
      });
    }
  }

  Future<void> _pickPaymentMode() async {
    final p3 = context.p3;
    final chosen = await showModalBottomSheet<OutflowPaymentMode>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: EdgeInsets.all(p3.pagePadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Phase3Strings.t('Payment mode'),
                style: TextStyle(
                  color: p3.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              for (final mode in OutflowPaymentMode.values) ...<Widget>[
                Phase3RadioRow<OutflowPaymentMode>(
                  value: mode,
                  groupValue: _paymentMode,
                  onChanged: (value) => Navigator.of(sheetContext).pop(value),
                  title: _paymentModeLabel(mode),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _paymentMode = chosen;
        _isDirty = true;
      });
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);
    final nextDue = _computeNextDueDate();
    final outflow = ScheduledOutflow(
      id: widget.initialOutflow?.id ??
          'outflow_${widget.clock().millisecondsSinceEpoch}',
      title: _titleController.text.trim(),
      category: _categoryController.text.trim().isEmpty
          ? 'Bills & Utilities'
          : _categoryController.text.trim(),
      amountPaise: _parsedAmountPaise,
      dueDate: widget.initialOutflow?.dueDate ?? nextDue,
      billingDay: _billingDay,
      frequency: _frequency,
      paymentMode: _paymentMode,
      reminderEnabled: _reminderEnabled,
      reminderDaysBefore: _reminderDaysBefore,
      autoMatchSms: _autoMatchSms,
      isSplitwiseOrigin: _paymentMode == OutflowPaymentMode.splitwise,
    );

    try {
      await _repository.saveOutflow(outflow);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final nextDue = _computeNextDueDate();
    final reminderDate = nextDue.subtract(Duration(days: _reminderDaysBefore));
    final frequencySuffix = switch (_frequency) {
      OutflowFrequency.weekly => '/ wk',
      OutflowFrequency.monthly => '/ mo',
      OutflowFrequency.quarterly => '/ qtr',
      OutflowFrequency.yearly => '/ yr',
    };

    return PopScope(
      canPop: !_isDirty && !_isSaving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handleBackPressed();
      },
      child: StickyBottomScaffold(
        appBar: Phase3AppBar(
          title: Phase3Strings.t(
            _isEditing ? 'Edit Scheduled Outflow' : 'Add Scheduled Outflow',
          ),
          onBack: _handleBackPressed,
        ),
        body: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Live hero preview bound directly to form values (AO-2)
              Phase3HeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _titleController.text.trim().isEmpty
                          ? Phase3Strings.t('Scheduled outflow preview')
                          : _titleController.text.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p3.heroSecondaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${MoneyFormatter.format(_parsedAmountPaise)} $frequencySuffix',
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
                      icon: Icons.event_rounded,
                      label:
                          '${Phase3Strings.t('Next due')}: ${_dateFormatter.formatAbsolute(nextDue, includeYear: true)}',
                    ),
                  ],
                ),
              ),
              SizedBox(height: p3.sectionGap),
              Phase3SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextFormField(
                      controller: _titleController,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: Phase3Strings.t('Outflow name'),
                        hintText: Phase3Strings.t('e.g. House Rent, Home Wi-Fi'),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return Phase3Strings.t('Enter an outflow name');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _amountController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                      ],
                      decoration: InputDecoration(
                        labelText: Phase3Strings.t('Amount (₹)'),
                        prefixText: '₹ ',
                      ),
                      validator: (_) {
                        if (_parsedAmountPaise <= 0) {
                          return Phase3Strings.t(
                            'Enter an amount greater than ₹0',
                          );
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _categoryController,
                      decoration: InputDecoration(
                        labelText: Phase3Strings.t('Category'),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: p3.sectionGap),
              // Separate controls for Billing Day, Frequency, Payment Mode (AO-3, AO-5)
              Phase3SurfaceCard(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SettingRow(
                      leadingIcon: Icons.calendar_today_rounded,
                      title: Phase3Strings.t('Billing day'),
                      subtitle:
                          'Day $_billingDay (${_dateFormatter.formatAbsolute(nextDue)})',
                      trailingText: 'Day $_billingDay',
                      onTap: _pickBillingDay,
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                      child: Text(
                        Phase3Strings.t('Frequency'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          for (final freq in OutflowFrequency.values)
                            ChoiceChip(
                              label: Text(_frequencyLabel(freq)),
                              selected: _frequency == freq,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              onSelected: (_) {
                                setState(() {
                                  _frequency = freq;
                                  _isDirty = true;
                                });
                              },
                            ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    SettingRow(
                      leadingIcon: Icons.account_balance_wallet_outlined,
                      title: Phase3Strings.t('Payment mode'),
                      subtitle: _paymentModeLabel(_paymentMode),
                      trailingText: _paymentModeLabel(_paymentMode),
                      onTap: _pickPaymentMode,
                    ),
                  ],
                ),
              ),
              SizedBox(height: p3.sectionGap),
              // Separate toggles for Reminders vs SMS Auto-match (AO-4, AO-6)
              Phase3SurfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SwitchListTile(
                      value: _reminderEnabled,
                      onChanged: (v) => setState(() {
                        _reminderEnabled = v;
                        _isDirty = true;
                      }),
                      title: Text(
                        Phase3Strings.t('Due reminder'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        _reminderEnabled
                            ? '${Phase3Strings.t('Next alert')}: ${_dateFormatter.formatAbsolute(reminderDate)} ($_reminderDaysBefore ${_reminderDaysBefore == 1 ? 'day' : 'days'} before)'
                            : Phase3Strings.t('No reminder alerts for this outflow'),
                        style: TextStyle(
                          color: p3.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (_reminderEnabled)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            for (final days in const <int>[1, 2, 3, 7])
                              ChoiceChip(
                                label: Text(
                                  '$days ${days == 1 ? 'day before' : 'days before'}',
                                ),
                                selected: _reminderDaysBefore == days,
                                onSelected: (_) => setState(() {
                                  _reminderDaysBefore = days;
                                  _isDirty = true;
                                }),
                              ),
                          ],
                        ),
                      ),
                    const Divider(height: 1),
                    SwitchListTile(
                      value: _autoMatchSms,
                      onChanged: (v) => setState(() {
                        _autoMatchSms = v;
                        _isDirty = true;
                      }),
                      title: Text(
                        Phase3Strings.t('Auto-match bank SMS'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        Phase3Strings.t(
                          'Mark paid when a matching bank debit SMS arrives near the due date.',
                        ),
                        style: TextStyle(
                          color: p3.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        stickyBar: FilledButton(
          onPressed: _isSaving ? null : _save,
          style: FilledButton.styleFrom(
            minimumSize: Size.fromHeight(p3.minTouchTarget),
          ),
          child: Text(
            _isSaving
                ? Phase3Strings.t('Saving...')
                : Phase3Strings.t(
                    _isEditing ? 'Save Changes' : 'Save Scheduled Outflow',
                  ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  static String _formatEditableRupees(int paise) {
    final whole = paise ~/ 100;
    final rem = (paise % 100).abs();
    if (rem == 0) return '$whole';
    return '$whole.${rem.toString().padLeft(2, '0')}';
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
