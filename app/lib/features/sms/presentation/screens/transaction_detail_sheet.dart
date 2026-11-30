import 'package:flutter/material.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../services/categories/category_registry.dart';
import '../../../insights/data/insights_repository_provider.dart';
import '../../../insights/domain/models.dart';
import '../../../phase3/splitwise/splitwise_contracts.dart';
import '../../data/transaction_repository.dart';
import '../../models/parsed_transaction.dart';
import '../../models/transaction_status.dart';
import '../../models/transaction_type.dart';
import '../theme/app_theme.dart';
import '../widgets/amount_text.dart';
import '../widgets/category_widgets.dart';
import '../widgets/masking_helpers.dart';
import '../widgets/pill_buttons.dart';
import '../widgets/status_tag.dart';

class TransactionDetailSheet extends StatefulWidget {
  final ParsedTransaction transaction;
  final TransactionRepository repository;
  final VoidCallback onSaved;

  const TransactionDetailSheet({
    super.key,
    required this.transaction,
    required this.repository,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    required ParsedTransaction transaction,
    required TransactionRepository repository,
    required VoidCallback onSaved,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => TransactionDetailSheet(
        transaction: transaction,
        repository: repository,
        onSaved: onSaved,
      ),
    );
  }

  @override
  State<TransactionDetailSheet> createState() => _TransactionDetailSheetState();
}

class _TransactionDetailSheetState extends State<TransactionDetailSheet> {
  late TextEditingController _partyController;
  late TextEditingController _noteController;
  late String _selectedCategory;
  bool _applyToPast = false;
  int _otherPastCount = 0;
  bool _isLoadingOtherCount = true;

  /// Recurring payment saved for this merchant, if any.
  RecurringPattern? _recurring;
  bool _savingRecurring = false;

  bool get _isRecurring => _recurring?.status == RecurringStatus.confirmed;

  @override
  void initState() {
    super.initState();
    _partyController = TextEditingController(text: widget.transaction.party);
    _noteController = TextEditingController();
    _selectedCategory = CategoryMeta.sanitize(widget.transaction.category);
    _ensureCategoriesLoaded();
    _loadOtherPastTransactions();
    _loadRecurring();
  }

  Future<RecurringPattern?> _findRecurring() async {
    final merchant = widget.transaction.party.trim().toLowerCase();
    final patterns =
        await InsightsRepositoryProvider.current.getRecurringPatterns();
    return patterns
        .where((p) => p.merchant.trim().toLowerCase() == merchant)
        .firstOrNull;
  }

  Future<void> _loadRecurring() async {
    try {
      final found = await _findRecurring();
      if (mounted) setState(() => _recurring = found);
    } catch (_) {
      // The toggle just starts off.
    }
  }

  /// Marks this merchant as a monthly payment, or stops treating it as one.
  Future<void> _setRecurring(bool monthly) async {
    final tx = widget.transaction;
    final repo = InsightsRepositoryProvider.current;
    setState(() => _savingRecurring = true);
    try {
      final existing = _recurring ?? await _findRecurring();
      if (existing?.id != null) {
        await repo.setRecurringStatus(
          existing!.id!,
          monthly ? RecurringStatus.confirmed : RecurringStatus.ignored,
        );
      } else if (monthly) {
        await repo.saveDetectedPatterns([
          RecurringPattern(
            merchant: tx.party.trim(),
            amountPaise: tx.amountPaise,
            intervalDays: 30,
            nextExpectedDate: DateTime(tx.date.year, tx.date.month + 1, tx.date.day),
            status: RecurringStatus.confirmed,
            lastSeenAt: tx.date,
            confidence: 1,
          ),
        ]);
      }
      final saved = await _findRecurring();
      if (mounted) setState(() => _recurring = saved);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update recurring payment.')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingRecurring = false);
    }
  }

  Future<void> _ensureCategoriesLoaded() async {
    await CategoryRegistry.instance.load();
    if (mounted) {
      setState(() {
        _selectedCategory = CategoryMeta.sanitize(_selectedCategory);
      });
    }
  }

  Future<void> _loadOtherPastTransactions() async {
    final all = await widget.repository.getAll();
    final norm = TransactionRepository.normalizeParty(widget.transaction.party);
    final count = all.where((t) {
      return t.id != widget.transaction.id &&
          TransactionRepository.normalizeParty(t.party) == norm;
    }).length;

    if (mounted) {
      setState(() {
        _otherPastCount = count;
        _isLoadingOtherCount = false;
        _applyToPast = count > 0;
      });
    }
  }

  @override
  void dispose() {
    _partyController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _formatDateTime(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = dt.day.toString().padLeft(2, '0');
    final month = months[dt.month - 1];
    final year = dt.year;
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final minute = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$day $month $year, $hour:$minute $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.transaction;
    final maskedAcct = maskAccount(tx.accountLast4);
    final maskedRef = maskReference(tx.reference);
    final s = SmsColors.of(context);
    final dateStr = _formatDateTime(tx.date);
    final isAuto = tx.categorySource == 'auto';

    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.cardRadius),
        ),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 12,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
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
              const SizedBox(height: 16),
              // Amount with Debit/Credit and Status tag
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: AmountText(
                      amountPaise: tx.amountPaise,
                      type: tx.type,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      if (tx.status == TransactionStatus.pending)
                        const StatusTag.pending(),
                      if (tx.lowConfidence) const StatusTag.needsCheck(),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Merchant text field
              TextField(
                controller: _partyController,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: s.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: 'Merchant / Party',
                  labelStyle: TextStyle(
                    fontFamily: 'Inter',
                    color: s.textSecondary,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide(color: s.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide(color: s.primary, width: 1.5),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Category dropdown
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedCategory,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Category',
                        labelStyle: TextStyle(
                          fontFamily: 'Inter',
                          color: s.textSecondary,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(12),
                          ),
                          borderSide: BorderSide(color: s.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: const BorderRadius.all(
                            Radius.circular(12),
                          ),
                          borderSide: BorderSide(color: s.primary, width: 1.5),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      items:
                          (() {
                            final names = CategoryRegistry.instance.names;
                            final base = names.isNotEmpty
                                ? List<String>.from(names)
                                : List<String>.from(
                                    CategoryMeta.validCategories,
                                  );
                            if (!base.contains(_selectedCategory)) {
                              base.add(_selectedCategory);
                            }
                            return base;
                          })().map((c) {
                            return DropdownMenuItem(
                              value: c,
                              child: Row(
                                children: [
                                  CategoryIcon(
                                    category: c,
                                    size: 24,
                                    iconSize: 14,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      c,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedCategory = val);
                        }
                      },
                    ),
                  ),
                  if (isAuto) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: s.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Suggested',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: s.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              // Meta info card (Account, Date, Reference)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: s.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    _buildMetaRow(s, 'Account', maskedAcct),
                    const SizedBox(height: 6),
                    _buildMetaRow(s, 'Date & Time', dateStr),
                    if (maskedRef != null) ...[
                      const SizedBox(height: 6),
                      _buildMetaRow(s, 'Reference', maskedRef),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Note field
              TextField(
                controller: _noteController,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  color: s.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: 'Note (Optional)',
                  labelStyle: TextStyle(
                    fontFamily: 'Inter',
                    color: s.textSecondary,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide(color: s.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide(color: s.primary, width: 1.5),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
              // Checkbox for past transactions (hidden if n == 0)
              if (!_isLoadingOtherCount && _otherPastCount > 0) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _applyToPast,
                  dense: true,
                  activeColor: s.primary,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Apply to all past transactions from ${tx.party} ($_otherPastCount others)',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: s.textPrimary,
                    ),
                  ),
                  onChanged: (val) {
                    setState(() => _applyToPast = val ?? false);
                  },
                ),
              ],
              if (tx.type == TransactionType.debit && tx.amountPaise > 0) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isRecurring,
                  activeThumbColor: s.primary,
                  secondary: Icon(Icons.event_repeat_rounded, color: s.primary),
                  title: Text(
                    'Monthly recurring payment',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: s.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Payments to ${tx.party} show in Recurring payments',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12,
                      color: s.textSecondary,
                    ),
                  ),
                  onChanged: _savingRecurring ? null : _setRecurring,
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    final draft = SplitSmsDraft(
                      smsId: tx.id?.toString(),
                      description: _partyController.text.trim().isEmpty
                          ? tx.party
                          : _partyController.text.trim(),
                      category: _selectedCategory,
                      occurredAt: tx.date,
                      totalPaise: tx.amountPaise,
                      paidByMemberId: 'you',
                      members: const <SplitMemberShare>[
                        SplitMemberShare(memberId: 'you', name: 'You'),
                      ],
                    );
                    Navigator.of(context).pop();
                    Navigator.of(
                      context,
                    ).pushNamed(AppRoutes.phase3SplitSms, arguments: draft);
                  },
                  icon: const Icon(Icons.call_split_rounded, size: 18),
                  label: const Text('Split on Splitwise'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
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
                      onPressed: () async {
                        if (tx.id != null) {
                          await widget.repository.updateStatus(
                            tx.id!,
                            TransactionStatus.ignored,
                          );
                        }
                        if (context.mounted) {
                          Navigator.of(context).pop();
                          widget.onSaved();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PrimaryPillButton(
                      label: 'Confirm',
                      onPressed: () async {
                        final newParty = _partyController.text.trim().isEmpty
                            ? tx.party
                            : _partyController.text.trim();
                        if (tx.id != null) {
                          await widget.repository.updatePartyAndCategory(
                            tx.id!,
                            party: newParty,
                            category: _selectedCategory,
                            applyToPast: _applyToPast,
                          );
                          await widget.repository.updateStatus(
                            tx.id!,
                            TransactionStatus.confirmed,
                          );
                        }
                        if (context.mounted) {
                          Navigator.of(context).pop();
                          widget.onSaved();
                        }
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetaRow(SmsColors s, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            color: s.textSecondary,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: s.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
