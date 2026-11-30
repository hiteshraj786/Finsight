import 'package:flutter/material.dart';
import '../../data/transaction_repository.dart';
import '../../models/parsed_transaction.dart';
import '../../models/transaction_status.dart';
import '../../models/transaction_type.dart';
import '../../utils/currency_formatter.dart';
import '../../../../core/services/finance_data_service.dart';
import '../theme/app_theme.dart';
import '../widgets/finsight_app_bar.dart';
import '../widgets/payment_method_widgets.dart';
import '../widgets/stat_counter.dart';
import '../widgets/transaction_card.dart';
import 'transaction_detail_sheet.dart';
import '../filters/transaction_filter.dart';
import '../widgets/transaction_filter_sheet.dart';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class TransactionsScreen extends StatefulWidget {
  final TransactionRepository repository;
  final VoidCallback onAddManual;
  final String title;

  /// App bar actions. Defaults to a single "add manually" button.
  final List<Widget>? actions;

  /// Shown above the summary card, e.g. the SMS review card on Activity.
  final Widget? header;

  /// Filter the list opens with. Defaults to this month's transactions.
  final TransactionFilter initialFilter;

  const TransactionsScreen({
    super.key,
    required this.repository,
    required this.onAddManual,
    this.title = 'Transactions',
    this.actions,
    this.header,
    this.initialFilter = TransactionFilter.thisMonth,
  });

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  late TransactionFilter _filter = widget.initialFilter;
  Map<String, String> _bankByLast4 = const {};
  List<AccountFilterOption> _accountOptions = const [];

  /// How many transactions the list shows; "Load more" adds a page.
  static const _pageSize = 50;
  int _shownCount = _pageSize;

  /// Filter [_shownCount] belongs to; a new filter starts from one page.
  TransactionFilter? _shownCountFilter;

  /// Month the summary card shows when the list covers a longer period.
  DateTime _independentMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
  );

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
    // Once accounts are added, only those are offered as filters.
    final registeredOnly = _bankByLast4.isNotEmpty;
    final counts = <String, int>{};
    for (final tx in all) {
      final last4 = tx.accountLast4;
      if (last4 != null &&
          last4.isNotEmpty &&
          (!registeredOnly || _bankByLast4.containsKey(last4))) {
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

  /// First day of the month shown in the summary card. When the list shows a
  /// single month, the card follows it.
  DateTime get _summaryMonth =>
      _filter.shownMonth(DateTime.now()) ?? _independentMonth;

  /// Moves the summary card, and the list if it shows a single month.
  void _goToMonth(DateTime month) {
    setState(() {
      if (_filter.shownMonth(DateTime.now()) != null) {
        _filter = _filter.forMonth(month, DateTime.now());
      } else {
        _independentMonth = month;
      }
    });
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool _inMonth(DateTime date, DateTime month) =>
      date.year == month.year && date.month == month.month;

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
      final month = _monthNames[dt.month - 1].substring(0, 3);
      return '${dt.day.toString().padLeft(2, '0')} $month ${dt.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SmsColors.of(context);
    return Scaffold(
      backgroundColor: s.background,
      appBar: FinSightAppBar(
        title: widget.title,
        actions: widget.actions ?? [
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
          final filtered = _filter.apply(all);
          if (!identical(_shownCountFilter, _filter)) {
            _shownCountFilter = _filter;
            _shownCount = _pageSize;
          }
          final remaining = filtered.length - _shownCount;

          // Flatten into header + card rows so the list can build lazily.
          // Day headers only make sense when sorted by date.
          final groupByDay = _filter.sort == SortOrder.newest ||
              _filter.sort == SortOrder.oldest;
          final rows = <Object>[];
          String? lastHeader;
          for (final tx in filtered.take(_shownCount)) {
            if (groupByDay) {
              final header = _getDateHeader(tx.date);
              if (header != lastHeader) {
                rows.add(header);
                lastHeader = header;
              }
            }
            rows.add(tx);
          }

          final top = <Widget>[
            ?widget.header,
            _buildSummaryCard(s, all),
            const SizedBox(height: 14),
            _buildFilterBar(s, filtered.length),
            if (_filter.hasFilters) ...[
              const SizedBox(height: 10),
              _buildActiveFilterChips(s),
            ],
            const SizedBox(height: 8),
            if (filtered.isEmpty) _buildEmptyResults(s, all.isEmpty),
          ];

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 72),
            itemCount: top.length + rows.length + (remaining > 0 ? 1 : 0),
            itemBuilder: (context, index) {
              if (index < top.length) return top[index];
              if (index == top.length + rows.length) {
                return _buildLoadMore(s, remaining);
              }
              final row = rows[index - top.length];
              if (row is String) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                  child: Text(
                    row,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: s.textSecondary,
                    ),
                  ),
                );
              }
              final tx = row as ParsedTransaction;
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
            },
          );
        },
      ),
    );
  }

  /// Spent / income / net for [_summaryMonth]. Respects the active filters
  /// (except the period, which the month switcher replaces) and leaves out
  /// ignored transactions.
  Widget _buildSummaryCard(SmsColors s, List<ParsedTransaction> all) {
    final now = DateTime.now();
    final isCurrentMonth = _summaryMonth == DateTime(now.year, now.month);

    int spentPaise = 0;
    int incomePaise = 0;
    int count = 0;
    for (final t in all) {
      if (t.status == TransactionStatus.ignored) continue;
      if (!_inMonth(t.date, _summaryMonth)) continue;
      if (!_filter.matches(t, ignorePeriod: true)) continue;
      count++;
      if (t.type == TransactionType.debit) {
        spentPaise += t.amountPaise;
      } else {
        incomePaise += t.amountPaise;
      }
    }
    final netPaise = incomePaise - spentPaise;
    final netPrefix = netPaise >= 0 ? '+' : '-';

    final previousMonth = DateTime(_summaryMonth.year, _summaryMonth.month - 1);
    final previousHasData = all.any(
      (t) =>
          t.status != TransactionStatus.ignored &&
          _inMonth(t.date, previousMonth),
    );
    final monthLabel =
        '${_monthNames[_summaryMonth.month - 1]} ${_summaryMonth.year}';

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 18),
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
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                icon: Icon(Icons.chevron_left_rounded, color: s.textPrimary),
                onPressed: () => _goToMonth(previousMonth),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      isCurrentMonth ? 'This month' : monthLabel,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: s.textPrimary,
                      ),
                    ),
                    if (isCurrentMonth || _filter.hasFilters)
                      Text(
                        [
                          if (isCurrentMonth) monthLabel,
                          if (_filter.hasFilters) 'filtered',
                        ].join(' · '),
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 11,
                          color: s.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                icon: Icon(Icons.chevron_right_rounded, color: s.textPrimary),
                onPressed: isCurrentMonth
                    ? null
                    : () => _goToMonth(
                          DateTime(_summaryMonth.year, _summaryMonth.month + 1),
                        ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: StatCounter(
                    label: 'Spent',
                    value: '₹${formatIndianRupees(spentPaise)}',
                    valueColor: s.debit,
                  ),
                ),
                Container(width: 1, height: 36, color: s.border),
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
                Container(width: 1, height: 36, color: s.border),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12.0),
                    child: StatCounter(
                      label: 'Net',
                      value:
                          '$netPrefix₹${formatIndianRupees(netPaise.abs())}',
                      valueColor: netPaise >= 0 ? s.credit : s.debit,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (count == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'No transactions in $monthLabel yet.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        color: s.textSecondary,
                      ),
                    ),
                  ),
                  if (previousHasData)
                    TextButton(
                      onPressed: () => _goToMonth(previousMonth),
                      child: Text(
                        'See ${_monthNames[previousMonth.month - 1]}',
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(SmsColors s, int resultCount) {
    final active = _filter.activeCount;
    return Row(
      children: [
        OutlinedButton.icon(
          onPressed: _openFilter,
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: Text(active == 0 ? 'Filter' : 'Filter · $active'),
          style: OutlinedButton.styleFrom(
            foregroundColor: active == 0 ? s.textPrimary : s.primary,
            backgroundColor: active == 0 ? s.surface : s.primaryContainer,
            side: BorderSide(
              color: active == 0 ? s.borderLight : s.primary,
            ),
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<SortOrder>(
          tooltip: 'Sort',
          initialValue: _filter.sort,
          onSelected: (sort) =>
              setState(() => _filter = _filter.copyWith(sort: sort)),
          itemBuilder: (_) => [
            for (final sort in SortOrder.values)
              PopupMenuItem(value: sort, child: Text(sort.label)),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: s.surface,
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              border: Border.all(color: s.borderLight),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.swap_vert_rounded,
                  size: 18,
                  color: s.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  _filter.sort.label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: s.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Spacer(),
        Text(
          '$resultCount',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: s.textMuted,
          ),
        ),
      ],
    );
  }

  /// One removable chip per active filter, plus "Clear all".
  Widget _buildActiveFilterChips(SmsColors s) {
    final f = _filter;
    final chips = <Widget>[
      if (f.type != TypeFilter.all)
        _activeChip(
          s,
          f.type.label,
          () => _filter = f.copyWith(type: TypeFilter.all),
        ),
      if (f.period != PeriodFilter.allTime)
        _activeChip(
          s,
          f.periodLabel,
          () => _filter = f.copyWith(period: PeriodFilter.allTime),
        ),
      for (final method in f.methods)
        _activeChip(
          s,
          method.label,
          () => _filter = f.copyWith(methods: {...f.methods}..remove(method)),
          icon: method.icon,
        ),
      for (final last4 in f.accounts)
        _activeChip(
          s,
          AccountFilterOption(last4: last4, bankName: _bankByLast4[last4])
              .label,
          () => _filter = f.copyWith(accounts: {...f.accounts}..remove(last4)),
          icon: Icons.account_balance_rounded,
        ),
      for (final category in f.categories)
        _activeChip(
          s,
          category,
          () => _filter = f.copyWith(
            categories: {...f.categories}..remove(category),
          ),
        ),
      for (final status in f.statuses)
        _activeChip(
          s,
          switch (status) {
            TransactionStatus.pending => 'To review',
            TransactionStatus.confirmed => 'Confirmed',
            TransactionStatus.ignored => 'Ignored',
          },
          () => _filter = f.copyWith(statuses: {...f.statuses}..remove(status)),
        ),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...chips,
        TextButton(
          onPressed: () => setState(() => _filter = _filter.cleared()),
          child: const Text('Clear all'),
        ),
      ],
    );
  }

  Widget _activeChip(
    SmsColors s,
    String label,
    VoidCallback remove, {
    IconData? icon,
  }) {
    return InputChip(
      avatar: icon == null ? null : Icon(icon, size: 14, color: s.primary),
      label: Text(label),
      labelStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: s.primary,
      ),
      backgroundColor: s.primaryContainer,
      side: BorderSide.none,
      deleteIconColor: s.primary,
      onDeleted: () => setState(remove),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildLoadMore(SmsColors s, int remaining) {
    final next = remaining < _pageSize ? remaining : _pageSize;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: OutlinedButton.icon(
        onPressed: () => setState(() => _shownCount += _pageSize),
        icon: const Icon(Icons.expand_more_rounded),
        label: Text('Load $next more ($remaining left)'),
        style: OutlinedButton.styleFrom(
          foregroundColor: s.primary,
          side: BorderSide(color: s.borderLight),
          minimumSize: const Size.fromHeight(46),
        ),
      ),
    );
  }

  Widget _buildEmptyResults(SmsColors s, bool noTransactionsAtAll) {
    return Container(
      padding: const EdgeInsets.all(32),
      alignment: Alignment.center,
      child: Column(
        children: [
          Text(
            noTransactionsAtAll
                ? 'No transactions yet.'
                : 'No transactions match these filters.',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              color: s.textSecondary,
            ),
          ),
          if (!noTransactionsAtAll && _filter.hasFilters)
            TextButton(
              onPressed: () => setState(() => _filter = _filter.cleared()),
              child: const Text('Clear filters'),
            ),
        ],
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
