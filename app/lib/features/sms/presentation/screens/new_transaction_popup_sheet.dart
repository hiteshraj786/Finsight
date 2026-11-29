import 'package:flutter/material.dart';
import '../../models/parsed_transaction.dart';
import '../theme/app_theme.dart';
import '../widgets/amount_text.dart';
import '../widgets/category_widgets.dart';
import '../widgets/masking_helpers.dart';
import '../widgets/pill_buttons.dart';
import '../../../../services/categories/category_registry.dart';

class NewTransactionPopupSheet extends StatefulWidget {
  final ParsedTransaction transaction;
  final ValueChanged<String> onConfirm;
  final VoidCallback onIgnore;
  final VoidCallback onEdit;

  const NewTransactionPopupSheet({
    super.key,
    required this.transaction,
    required this.onConfirm,
    required this.onIgnore,
    required this.onEdit,
  });

  static Future<void> show(
    BuildContext context, {
    required ParsedTransaction transaction,
    required ValueChanged<String> onConfirm,
    required VoidCallback onIgnore,
    required VoidCallback onEdit,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => NewTransactionPopupSheet(
        transaction: transaction,
        onConfirm: onConfirm,
        onIgnore: onIgnore,
        onEdit: onEdit,
      ),
    );
  }

  @override
  State<NewTransactionPopupSheet> createState() =>
      _NewTransactionPopupSheetState();
}

class _NewTransactionPopupSheetState extends State<NewTransactionPopupSheet> {
  late String _selectedCategory;
  bool _showFullGrid = false;

  final List<String> _topCategories = const [
    'Food',
    'Grocery',
    'Shopping',
    'Travel',
    'Bills',
  ];

  @override
  void initState() {
    super.initState();
    _selectedCategory = CategoryMeta.sanitize(widget.transaction.category);
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.transaction;
    final s = SmsColors.of(context);
    final maskedAcct = maskAccount(tx.accountLast4);
    final suggestedCategory = CategoryMeta.sanitize(tx.category);

    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.cardRadius),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: s.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            // Header tag
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: s.primaryContainer,
                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.flash_on_rounded,
                        size: 12,
                        color: s.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'New transaction detected',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: s.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Merchant and Amount
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    tx.party,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: s.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                AmountText(
                  amountPaise: tx.amountPaise,
                  type: tx.type,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$maskedAcct · Just now',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 12,
                color: s.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            // Suggested category line
            Text(
              'Suggested: $suggestedCategory',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: s.primary,
              ),
            ),
            const SizedBox(height: 10),
            // Category selection: Compact vs Full Grid
            if (!_showFullGrid) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ..._topCategories.map((c) {
                    final isSelected = _selectedCategory == c;
                    return CategoryChip(
                      category: c,
                      isSelected: isSelected,
                      onTap: () => setState(() => _selectedCategory = c),
                    );
                  }),
                  InkWell(
                    onTap: () => setState(() => _showFullGrid = true),
                    borderRadius: BorderRadius.circular(AppTheme.pillRadius),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: s.surface,
                        borderRadius: BorderRadius.circular(
                          AppTheme.pillRadius,
                        ),
                        border: Border.all(
                          color: s.borderLight,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Other…',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: s.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 14,
                            color: s.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ] else ...[
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.95,
                children: CategoryRegistry.instance.names.map((c) {
                  final isSelected = _selectedCategory == c;
                  return InkWell(
                    onTap: () => setState(() => _selectedCategory = c),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? s.primaryContainer
                            : s.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isSelected
                              ? s.primary
                              : Colors.transparent,
                          width: 1.5,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CategoryIcon(
                            category: c,
                            size: 28,
                            iconSize: 16,
                            backgroundColor: isSelected
                                ? s.primaryDark
                                : s.border,
                            iconColor: isSelected
                                ? Colors.white
                                : s.textSecondary,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            c,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? s.primary
                                  : s.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 20),
            // Actions
            Row(
              children: [
                Expanded(
                  child: SecondaryPillButton(
                    label: 'Ignore',
                    outlined: true,
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onIgnore();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SecondaryPillButton(
                    label: 'Edit',
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onEdit();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: PrimaryPillButton(
                    label: 'Confirm',
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onConfirm(_selectedCategory);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                'Not answered? We\'ll keep it as $suggestedCategory and mark it for review.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  color: s.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
