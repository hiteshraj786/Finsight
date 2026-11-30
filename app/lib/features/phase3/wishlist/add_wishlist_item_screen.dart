import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../affordability/affordability_contracts.dart';
import '../core/phase3_formatters.dart';
import '../core/phase3_strings.dart';
import '../core/phase3_theme.dart';
import '../core/phase3_widgets.dart';
import '../data/phase3_repository_provider.dart';

/// Form to add or edit a wishlist item (`AW-1..6`).
class AddWishlistItemScreen extends StatefulWidget {
  final WishlistRepository? repository;
  final WishlistItem? initialItem;
  final Clock clock;

  const AddWishlistItemScreen({
    super.key,
    this.repository,
    this.initialItem,
    this.clock = DateTime.now,
  });

  @override
  State<AddWishlistItemScreen> createState() => _AddWishlistItemScreenState();
}

class _AddWishlistItemScreenState extends State<AddWishlistItemScreen> {
  final _formKey = GlobalKey<FormState>();
  late final WishlistRepository _repository;
  late final RelativeDateFormatter _dateFormatter;
  late final TextEditingController _titleController;
  late final TextEditingController _priceController;

  late WishlistPriority _priority;
  late DateTime _targetDate;
  late bool _alertWhenAffordable;

  bool _isDirty = false;
  bool _isSaving = false;

  bool get _isEditing => widget.initialItem != null;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? Phase3RepositoryProvider.wishlist;
    _dateFormatter = RelativeDateFormatter(clock: widget.clock);

    final initial = widget.initialItem;
    _titleController = TextEditingController(text: initial?.title ?? '');
    _priceController = TextEditingController(
      text: initial == null ? '' : _rupeesText(initial.pricePaise),
    );
    _priority = initial?.priority ?? WishlistPriority.medium;
    _targetDate = initial?.targetDate ?? widget.clock().add(const Duration(days: 10));
    _alertWhenAffordable = initial?.alertWhenAffordable ?? true;

    _titleController.addListener(_onFieldChanged);
    _priceController.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    setState(() => _isDirty = true);
  }

  int get _parsedPricePaise {
    final clean = _priceController.text.replaceAll(',', '').trim();
    if (clean.isEmpty) return 0;
    final parts = clean.split('.');
    final r = int.tryParse(parts.first) ?? 0;
    var p = 0;
    if (parts.length > 1) {
      p = int.tryParse(parts[1].padRight(2, '0').substring(0, 2)) ?? 0;
    }
    return (r * 100) + p;
  }

  Future<void> _pickTargetDate() async {
    final now = widget.clock().toLocal();
    final firstDate = DateTime(now.year, now.month, now.day);
    final initialDate = _targetDate.isBefore(firstDate) ? firstDate : _targetDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: firstDate.add(const Duration(days: 1095)),
    );
    if (picked != null && mounted) {
      setState(() {
        _targetDate = picked;
        _isDirty = true;
      });
    }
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

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _isSaving = true);
    final item = WishlistItem(
      id: widget.initialItem?.id ??
          'wish_${widget.clock().millisecondsSinceEpoch}',
      title: _titleController.text.trim(),
      pricePaise: _parsedPricePaise,
      priority: _priority,
      targetDate: _targetDate,
      alertWhenAffordable: _alertWhenAffordable,
      isPurchased: widget.initialItem?.isPurchased ?? false,
    );

    try {
      await _repository.saveItem(item);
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

    return PopScope(
      canPop: !_isDirty && !_isSaving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handleBackPressed();
      },
      child: StickyBottomScaffold(
        // AW-1: accurate Add Wishlist Item title (never "Add Expense")
        appBar: Phase3AppBar(
          title: Phase3Strings.t(
            _isEditing ? 'Edit Wishlist Item' : 'Add Wishlist Item',
          ),
          onBack: _handleBackPressed,
        ),
        body: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // AW-3: live price & target date hero preview
              Phase3HeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _titleController.text.trim().isEmpty
                          ? Phase3Strings.t('New wishlist item')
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
                      MoneyFormatter.format(_parsedPricePaise),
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
                      icon: Icons.event_available_rounded,
                      label:
                          '${Phase3Strings.t('Target')}: ${_dateFormatter.formatAbsolute(_targetDate, includeYear: true)} (${_dateFormatter.formatDue(_targetDate)})',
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
                        labelText: Phase3Strings.t('Item name'),
                        hintText: Phase3Strings.t('e.g. Noise-cancelling headphones'),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) {
                          return Phase3Strings.t('Enter an item name');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _priceController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                      ],
                      decoration: InputDecoration(
                        labelText: Phase3Strings.t('Price (₹)'),
                        prefixText: '₹ ',
                      ),
                      validator: (_) {
                        if (_parsedPricePaise <= 0) {
                          return Phase3Strings.t('Enter a price above ₹0');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      Phase3Strings.t('Priority'),
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // AW-5: consistent concise High / Medium / Low labels
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final p in WishlistPriority.values)
                          ChoiceChip(
                            label: Text(_priorityLabel(p)),
                            selected: _priority == p,
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            onSelected: (_) => setState(() {
                              _priority = p;
                              _isDirty = true;
                            }),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: p3.sectionGap),
              Phase3SurfaceCard(
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SettingRow(
                      leadingIcon: Icons.calendar_today_rounded,
                      title: Phase3Strings.t('Target buy date'),
                      subtitle: _dateFormatter.formatDueSemantics(_targetDate),
                      trailingText:
                          _dateFormatter.formatAbsolute(_targetDate),
                      onTap: _pickTargetDate,
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      value: _alertWhenAffordable,
                      onChanged: (v) => setState(() {
                        _alertWhenAffordable = v;
                        _isDirty = true;
                      }),
                      title: Text(
                        Phase3Strings.t('Smart Affordability Alert'),
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        // AW-4: "Savings reserve" terminology
                        '${Phase3Strings.t('Notify me when')} ${Phase3Strings.safeHeadroom} ${Phase3Strings.t('covers this item while protecting your')} ${Phase3Strings.savingsReserve}.',
                        style: TextStyle(
                          color: p3.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: p3.sectionGap),
              // AW-2: separate non-overlapping tip card with light bulb icon
              Phase3SurfaceCard(
                accentTone: Phase3SemanticTone.brand,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.lightbulb_outline_rounded,
                      color: p3.brandFg,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        Phase3Strings.t(
                          'Items stay synced with your upcoming bills and Splitwise dues so you only get a green light when cashflow is truly safe.',
                        ),
                        style: TextStyle(
                          color: p3.textSecondary,
                          fontSize: 13,
                          height: 1.4,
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
                    _isEditing ? 'Save Wishlist Item' : 'Add to Wishlist',
                  ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  static String _priorityLabel(WishlistPriority p) {
    return switch (p) {
      WishlistPriority.high => Phase3Strings.t('High'),
      WishlistPriority.medium => Phase3Strings.t('Medium'),
      WishlistPriority.low => Phase3Strings.t('Low'),
    };
  }

  static String _rupeesText(int paise) {
    final whole = paise ~/ 100;
    final rem = (paise % 100).abs();
    return rem == 0 ? '$whole' : '$whole.${rem.toString().padLeft(2, '0')}';
  }
}
