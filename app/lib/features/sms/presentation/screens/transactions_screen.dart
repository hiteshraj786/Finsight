import 'package:flutter/material.dart';
import '../../data/transaction_repository.dart';
import '../../models/parsed_transaction.dart';
import '../../models/transaction_status.dart';
import '../../models/transaction_type.dart';
import '../../utils/currency_formatter.dart';
import '../../../../core/services/finance_data_service.dart';
import '../../../../services/categories/category_registry.dart';
import '../theme/app_theme.dart';
import '../widgets/category_widgets.dart';
import '../widgets/finsight_app_bar.dart';
import '../widgets/stat_counter.dart';
import '../widgets/transaction_card.dart';
import 'transaction_detail_sheet.dart';
import '../filters/transaction_filter.dart';
import '../widgets/transaction_filter_sheet.dart';

class TransactionsScreen extends StatefulWidget {
  final TransactionRepository repository;
  final VoidCallback onAddManual;

  const TransactionsScreen({
    super.key,
    required this.repository,
    required this.onAddManual,
  });

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String? _selectedCategory;
  TransactionFilter _filter = const TransactionFilter();
  Map<String, String> _bankByLast4 = const {};
  List<AccountFilterOption> _accountOptions = const [];

  @override
  void initState() {
    super.initState();
    _loadSavedAccounts();
  }

  Future<void> _loadSavedAccounts() async {
    final accounts = await FinanceDataService.getCachedAccounts();
    final byLast4 = <String, String>{};
    for (final account in accounts) {
      final digits = account.maskedAccountNumber.replaceAll(RegExp(r'\D'), '');
      if (digits.length >= 4) {
        byLast4[digits.substring(digits.length - 4)] = account.providerName;
      }
    }
    if (mounted) setState(() => _bankByLast4 = byLast4);
  }

  List<AccountFilterOption> _accountsIn(List<ParsedTransaction> all) {
    final counts = <String, int>{};
    for (final tx in all) {
      final last4 = tx.accountLast4;
      if (last4 != null && last4.isNotEmpty) {
        counts[last4] = (counts[last4] ?? 0) + 1;
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return [
      for (final last4 in keys)
        AccountFilterOption(last4: last4, bankName: _bankByLast4[last4]),
    ];
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _getDateHeader(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final itemDate = DateTime(dt.year, dt.month, dt.day);

    if (_isSameDay(itemDate, today)) {
      return 'Today';
    } else if (_isSameDay(itemDate, yesterday)) {
      return 'Yesterday';
    } else {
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
      return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SmsColors.of(context);
    return Scaffold(
      backgroundColor: s.background,
      appBar: FinSightAppBar(
        title: 'Transactions',
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _filter.hasFilters,
              label: Text('${_filter.activeCount}'),
              child: const Icon(Icons.tune_rounded),
            ),
            tooltip: 'Filter transactions',
            onPressed: _openFilter,
          ),
          IconButton(
            icon: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: s.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.add_rounded,
                color: s.primary,
                size: 20,
              ),
            ),
            tooltip: 'Add manually',
            onPressed: widget.onAddManual,
          ),
        ],
      ),
      body: StreamBuilder<List<ParsedTransaction>>(
        stream: widget.repository.watchAll(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final all = snapshot.data ?? [];
          _accountOptions = _accountsIn(all);
          final now = DateTime.now();

          // Calculate "This month" totals (confirmed only, not ignored)
          int spentPaise = 0;
          int incomePaise = 0;

          for (final t in all) {
            if (t.status == TransactionStatus.ignored) continue;
            if (t.date.year == now.year && t.date.month == now.month) {
              if (t.type == TransactionType.debit) {
                spentPaise += t.amountPaise;
              } else {
                incomePaise += t.amountPaise;
              }
            }
          }

          final netPaise = incomePaise - spentPaise;
          final netPrefix = netPaise >= 0 ? '+' : '-';
          final netAbs = netPaise.abs();

          // Filter by category if selected
          final categoryFiltered = all.where((t) {
            if (_selectedCategory == null) return true;
            return t.category.toLowerCase() == _selectedCategory!.toLowerCase();
          }).toList();
          final filtered = _filter.apply(categoryFiltered);

          // Group by date
          final Map<String, List<ParsedTransaction>> grouped = {};
          for (final tx in filtered) {
            final header = _getDateHeader(tx.date);
            grouped.putIfAbsent(header, () => []).add(tx);
          }

          return ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 8.0,
            ),
            children: [
              // Summary card for "This month"
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: s.surface,
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(color: s.border, width: 1.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0A7F3DFF),
                      blurRadius: 14,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This month',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: s.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: StatCounter(
                            label: 'Spent',
                            value: '₹${formatIndianRupees(spentPaise)}',
                            valueColor: s.debit,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 36,
                          color: s.border,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12.0),
                            child: StatCounter(
                              label: 'Income',
                              value: '₹${formatIndianRupees(incomePaise)}',
                              valueColor: s.credit,
                              indicatorColor: s.credit,
                            ),
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 36,
                          color: s.border,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12.0),
                            child: StatCounter(
                              label: 'Net',
                              value: '$netPrefix₹${formatIndianRupees(netAbs)}',
                              valueColor: netPaise >= 0
                                  ? s.credit
                                  : s.debit,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Category filter chips (All + 8)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    CategoryChip(
                      category: 'All',
                      isSelected: _selectedCategory == null,
                      onTap: () => setState(() => _selectedCategory = null),
                    ),
                    ...(CategoryRegistry.instance.names.isNotEmpty
                            ? CategoryRegistry.instance.names
                            : CategoryMeta.validCategories)
                        .map((c) {
                      return Padding(
                        padding: const EdgeInsets.only(left: 6.0),
                        child: CategoryChip(
                          category: c,
                          isSelected: _selectedCategory == c,
                          showIcon: true,
                          onTap: () => setState(() => _selectedCategory = c),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Empty or Grouped List
              if (filtered.isEmpty)
                Container(
                  padding: const EdgeInsets.all(32),
                  alignment: Alignment.center,
                  child: Text(
                    'No transactions in this category.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      color: s.textSecondary,
                    ),
                  ),
                )
              else
                ...grouped.entries.map((entry) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4.0,
                          vertical: 8.0,
                        ),
                        child: Text(
                          entry.key,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: s.textSecondary,
                          ),
                        ),
                      ),
                      ...entry.value.map((tx) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: TransactionCard(
                            transaction: tx,
                            showActions: false,
                            onTap: () {
                              TransactionDetailSheet.show(
                                context,
                                transaction: tx,
                                repository: widget.repository,
                                onSaved: () => setState(() {}),
                              );
                            },
                          ),
                        );
                      }),
                      const SizedBox(height: 4),
                    ],
                  );
                }),
              const SizedBox(height: 72), // Clearance for bottom nav
            ],
          );
        },
      ),
    );
  }

  Future<void> _openFilter() async {
    final result = await TransactionFilterSheet.show(
      context,
      _filter,
      accounts: _accountOptions,
    );
    if (result != null && mounted) setState(() => _filter = result);
  }
}
