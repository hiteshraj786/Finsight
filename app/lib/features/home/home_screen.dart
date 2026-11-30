import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants/app_routes.dart';
import '../../core/services/currency_service.dart';
import '../../core/services/finance_data_service.dart';
import '../../core/services/language_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/bank_logo.dart';
import '../insights/data/insights_repository_provider.dart';
import '../insights/domain/models.dart';
import '../insights/presentation/widgets/custom_donut_chart.dart';
import '../sms/data/transaction_repository.dart';
import '../sms/models/parsed_transaction.dart';
import '../sms/models/transaction_status.dart';
import '../sms/models/transaction_type.dart';
import '../sms/presentation/widgets/category_widgets.dart';

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
const _monthShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

class HomeScreen extends StatefulWidget {
  /// Switches the main shell to another tab (1=Activity, 2=Insights, 3=Profile).
  final ValueChanged<int>? onOpenTab;
  const HomeScreen({super.key, this.onOpenTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TransactionRepository _repository = TransactionRepository();
  FinanceDashboardData? _data;
  List<BudgetEvaluation> _budgets = const [];
  int _pendingCount = 0;
  List<ParsedTransaction> _recent = const [];
  DateTime? _updatedAt;
  bool _loading = true;
  bool _hasError = false;
  bool _showBalance = true;
  bool _sixMonths = false;
  StreamSubscription<List<ParsedTransaction>>? _txSubscription;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _load(showSpinner: true);
    _txSubscription = _repository.watchAll().listen((all) {
      if (!mounted) return;
      final pending = all
          .where((t) => t.status == TransactionStatus.pending)
          .length;
      // [all] is newest first.
      final recent = all
          .where((t) => t.status != TransactionStatus.ignored)
          .take(5)
          .toList();
      setState(() {
        _pendingCount = pending;
        _recent = recent;
      });
      unawaited(_load(showSpinner: false));
    });
    FinanceDataService.changes.addListener(_onFinanceDataChanged);
    // Keeps the "Updated x min ago" label fresh.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _onFinanceDataChanged() {
    if (mounted) unawaited(_load(showSpinner: false));
  }

  @override
  void dispose() {
    _txSubscription?.cancel();
    _clock?.cancel();
    FinanceDataService.changes.removeListener(_onFinanceDataChanged);
    super.dispose();
  }

  Future<void> _load({bool showSpinner = false}) async {
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _hasError = false;
      });
    }
    try {
      final result = await FinanceDataService.loadDashboard();
      List<BudgetEvaluation> budgets;
      try {
        budgets = await InsightsRepositoryProvider.current
            .getBudgetEvaluations();
      } catch (e) {
        // Budgets are optional on Home: fall back to "no budget set".
        debugPrint('Home budget load failed (${e.runtimeType})');
        budgets = const [];
      }
      if (!mounted) return;
      setState(() {
        _data = result;
        _budgets = budgets;
        _updatedAt = DateTime.now();
        _loading = false;
        _hasError = false;
      });
    } catch (_) {
      // Keep showing the last loaded data; only show the error state when
      // nothing has been loaded yet.
      if (!mounted) return;
      setState(() {
        _loading = false;
        _hasError = _data == null;
      });
    }
  }

  Future<void> _refresh() => _load(showSpinner: _data == null);

  void _openTab(int index) => widget.onOpenTab?.call(index);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: LanguageService.selectedLanguage,
    builder: (context, _, child) => ValueListenableBuilder<String>(
      valueListenable: CurrencyService.selected,
      builder: (context, _, child) => Scaffold(
        backgroundColor: context.adaptiveTint(
          const Color(0xFFF7F6FB),
          Theme.of(context).scaffoldBackgroundColor,
        ),
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: Builder(
                  builder: (context) {
                    if (_loading && _data == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (_hasError && _data == null) {
                      return _ErrorState(
                        onRetry: () => _load(showSpinner: true),
                      );
                    }
                    final data = _data!;
                    if (data.accounts.isEmpty) return const _EmptyState();
                    return RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                        children: [
                          _greeting(data.firstName),
                          const SizedBox(height: 22),
                          _balanceCard(data),
                          const SizedBox(height: 22),
                          _spendingCard(data),
                          const SizedBox(height: 18),
                          _insightsCard(data),
                          const SizedBox(height: 18),
                          _recentActivityCard(),
                          const SizedBox(height: 26),
                          Text(
                            'Accounts'.tr().toUpperCase(),
                            style: _text(
                              14,
                              Theme.of(context).colorScheme.onSurfaceVariant,
                              FontWeight.w700,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _accounts(data.accounts),
                          if (data.creditCardDue > 0) ...[
                            const SizedBox(height: 18),
                            _creditDue(data.creditCardDue),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // ── Top bar ────────────────────────────────────────────────────────────

  Widget _topBar() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
      color: context.adaptiveTint(Colors.white, scheme.surface),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [Color(0xFF9A62FF), AppColors.primary],
              ),
            ),
            child: const Icon(
              Icons.account_balance_wallet_outlined,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Home'.tr(),
              style: _text(22, scheme.onSurface, FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Alerts'.tr(),
            onPressed: () => Navigator.pushNamed(context, AppRoutes.alerts),
            icon: Icon(
              Icons.notifications_none_rounded,
              color: scheme.onSurface,
              size: 26,
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _openTab(3),
            child: Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary,
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: Colors.white,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Greeting ───────────────────────────────────────────────────────────

  Widget _greeting(String name) {
    final scheme = Theme.of(context).colorScheme;
    final initial = name.isNotEmpty && name != 'there'
        ? name.characters.first.toUpperCase()
        : 'F';
    return Row(
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF9A62FF), AppColors.primaryDark],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: .25),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Text(initial, style: _text(22, Colors.white, FontWeight.w700)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your finances'.tr().toUpperCase(),
                style: _text(
                  12,
                  scheme.onSurfaceVariant,
                  FontWeight.w600,
                  letterSpacing: 1.2,
                ),
              ),
              Text(
                '${'Hi,'.tr()} $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _text(24, scheme.onSurface, FontWeight.w700),
              ),
              Text(
                _updatedLabel(),
                style: _text(13, scheme.onSurfaceVariant, FontWeight.w500),
              ),
            ],
          ),
        ),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: AppTheme.themeMode,
          builder: (context, _, _) {
            final dark = Theme.of(context).brightness == Brightness.dark;
            return _circleButton(
              icon: dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              tooltip: dark ? 'Switch to light mode' : 'Switch to dark mode',
              onTap: () => AppTheme.setPreference(dark ? 'light' : 'dark'),
            );
          },
        ),
        const SizedBox(width: 10),
        _circleButton(
          icon: Icons.sync_rounded,
          tooltip: 'Refresh'.tr(),
          onTap: _refresh,
        ),
      ],
    );
  }

  String _updatedLabel() {
    final at = _updatedAt;
    if (at == null) return '';
    final minutes = DateTime.now().difference(at).inMinutes;
    if (minutes < 1) return 'Updated just now'.tr();
    if (minutes < 60) return '${'Updated'.tr()} $minutes ${'min ago'.tr()}';
    final hours = minutes ~/ 60;
    return '${'Updated'.tr()} $hours ${hours == 1 ? 'hour ago'.tr() : 'hours ago'.tr()}';
  }

  Widget _circleButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: context.adaptiveTint(
          const Color(0xFFEBEAF0),
          scheme.surfaceContainerHigh,
        ),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 50,
            height: 50,
            child: Icon(icon, color: scheme.onSurface, size: 24),
          ),
        ),
      ),
    );
  }

  // ── Balance card ───────────────────────────────────────────────────────

  Widget _balanceCard(FinanceDashboardData data) {
    final usableAccounts = data.accounts
        .where((a) => a.isDepositAccount || a.accountType == 'wallet')
        .length;
    final income = data.monthIncome;
    final spent = data.monthSpend;
    final net = income - spent;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 22, 22, 24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9A62FF), AppColors.primary, Color(0xFF6A2BE6)],
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: .35),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Usable Balance'.tr().toUpperCase(),
                style: _text(
                  15,
                  Colors.white.withValues(alpha: .85),
                  FontWeight.w500,
                  letterSpacing: 1.1,
                ),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _showBalance = !_showBalance),
                icon: Icon(
                  _showBalance
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: Colors.white.withValues(alpha: .85),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _showBalance
                  ? _currency(data.usableBalance)
                  : '${CurrencyService.symbolFor(CurrencyService.current)} ••••••••',
              style: _text(34, Colors.white, FontWeight.w700, letterSpacing: -.5),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${'Across'.tr()} $usableAccounts ${usableAccounts == 1 ? 'account'.tr() : 'accounts'.tr()}',
            style: _text(15, Colors.white.withValues(alpha: .8), FontWeight.w400),
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF3B1490).withValues(alpha: .35),
              borderRadius: BorderRadius.circular(14),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  _flowStat(
                    'Income'.tr(),
                    Icons.trending_up_rounded,
                    '+${_compact(income)}',
                    const Color(0xFF4ADE80),
                  ),
                  _flowDivider(),
                  _flowStat(
                    'Spent'.tr(),
                    Icons.trending_down_rounded,
                    '-${_compact(spent)}',
                    const Color(0xFFFF5A6E),
                  ),
                  _flowDivider(),
                  _flowStat(
                    'Net'.tr(),
                    null,
                    '${net >= 0 ? '+' : '-'}${_compact(net.abs())}',
                    net >= 0 ? const Color(0xFF4ADE80) : const Color(0xFFFF5A6E),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _flowStat(String label, IconData? icon, String value, Color color) =>
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    label,
                    style: _text(
                      13,
                      Colors.white.withValues(alpha: .85),
                      FontWeight.w600,
                    ),
                  ),
                  if (icon != null) ...[
                    const SizedBox(width: 4),
                    Icon(icon, size: 14, color: color),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _showBalance ? value : '••••',
                  style: _text(18, color, FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _flowDivider() => Container(
    width: 1,
    margin: const EdgeInsets.symmetric(horizontal: 4),
    color: Colors.white.withValues(alpha: .18),
  );

  // ── Spending card ──────────────────────────────────────────────────────

  Widget _spendingCard(FinanceDashboardData data) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final debits = data.transactions
        .where((t) => t.direction == TransactionDirection.debit)
        .toList();

    final List<double> values;
    // Same as [values] but leaving out uncategorized spending.
    final List<double> categorized;
    final int highlight;
    final Map<int, String> labels;
    final double total;
    double? changePct;

    if (_sixMonths) {
      values = List.filled(6, 0);
      categorized = List.filled(6, 0);
      for (final t in debits) {
        final at = t.occurredAt.toLocal();
        final ago = (now.year - at.year) * 12 + (now.month - at.month);
        if (ago >= 0 && ago < 6) {
          values[5 - ago] += t.amount;
          if (!_isUncategorized(t)) categorized[5 - ago] += t.amount;
        }
      }
      highlight = 5;
      labels = {
        for (var i = 0; i < 6; i++)
          i: _monthShort[(DateTime(now.year, now.month - 5 + i).month) - 1],
      };
      total = values.fold(0, (a, b) => a + b);
    } else {
      final days = DateUtils.getDaysInMonth(now.year, now.month);
      values = List.filled(days, 0);
      categorized = List.filled(days, 0);
      // Month-to-date of last month for a like-for-like comparison.
      double lastMonthToDate = 0;
      final prev = DateTime(now.year, now.month - 1);
      for (final t in debits) {
        final at = t.occurredAt.toLocal();
        if (at.year == now.year && at.month == now.month) {
          values[at.day - 1] += t.amount;
          if (!_isUncategorized(t)) categorized[at.day - 1] += t.amount;
        } else if (at.year == prev.year &&
            at.month == prev.month &&
            at.day <= now.day) {
          lastMonthToDate += t.amount;
        }
      }
      highlight = now.day - 1;
      final marks = <int>{1, 10, 20, days}
        ..removeWhere((d) => (d - now.day).abs() <= 2)
        ..add(now.day);
      labels = {for (final d in marks) d - 1: '$d'};
      total = data.monthSpend;
      if (lastMonthToDate > 0) {
        changePct = (total - lastMonthToDate) / lastMonthToDate * 100;
      }
    }

    // Averages over the days (or months) so far, with and without
    // uncategorized spending.
    final slots = highlight + 1;
    final categorizedTotal = categorized
        .take(slots)
        .fold<double>(0, (a, b) => a + b);
    final allTotal = values.take(slots).fold<double>(0, (a, b) => a + b);
    final per = _sixMonths ? '/${'month'.tr()}' : '/${'day'.tr()}';

    return _card(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _sixMonths
                      ? 'Spending, 6 months'.tr()
                      : 'Spending this month'.tr(),
                  style: _text(19, scheme.onSurface, FontWeight.w600),
                ),
              ),
              _periodToggle(),
            ],
          ),
          const SizedBox(height: 10),
          // Wraps the chip onto its own line on narrow screens instead of
          // overflowing.
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _currency(total),
                style: _text(26, scheme.onSurface, FontWeight.w700),
              ),
              if (changePct != null) _changeChip(changePct),
            ],
          ),
          const SizedBox(height: 18),
          _LineChart(
            series: [values, categorized],
            colors: const [AppColors.primary, AppColors.secondary],
            averages: [allTotal / slots, categorizedTotal / slots],
            lastIndex: highlight,
            labels: labels,
          ),
          const SizedBox(height: 14),
          _legendRow(
            AppColors.primary,
            'All spending'.tr(),
            '${'avg'.tr()} ${_compact(allTotal / slots)}$per',
          ),
          const SizedBox(height: 6),
          _legendRow(
            AppColors.secondary,
            'Excluding uncategorized'.tr(),
            '${'avg'.tr()} ${_compact(categorizedTotal / slots)}$per',
          ),
        ],
      ),
    );
  }

  bool _isUncategorized(FinanceTransaction t) {
    final category = t.category?.trim().toLowerCase() ?? '';
    return category.isEmpty || category == 'uncategorized';
  }

  Widget _legendRow(Color color, String label, String value) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 14,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: _text(13, scheme.onSurfaceVariant, FontWeight.w500),
          ),
        ),
        Text(value, style: _text(13, scheme.onSurface, FontWeight.w600)),
      ],
    );
  }

  Widget _periodToggle() {
    final scheme = Theme.of(context).colorScheme;
    Widget option(String label, bool selected, VoidCallback onTap) => InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: _text(
            13,
            selected ? Colors.white : scheme.onSurfaceVariant,
            FontWeight.w600,
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.adaptiveTint(
          const Color(0xFFF1F0F5),
          scheme.surfaceContainerHigh,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          option('This month'.tr(), !_sixMonths,
              () => setState(() => _sixMonths = false)),
          option('6 months'.tr(), _sixMonths,
              () => setState(() => _sixMonths = true)),
        ],
      ),
    );
  }

  Widget _changeChip(double pct) {
    final lower = pct <= 0;
    final color = lower ? AppColors.success : AppColors.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            lower ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            '${pct.abs().round()}% ${'vs last month'.tr()}',
            style: _text(12.5, color, FontWeight.w600),
          ),
        ],
      ),
    );
  }

  // ── Insights card ──────────────────────────────────────────────────────

  Widget _insightsCard(FinanceDashboardData data) {
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final byCategory = <String, double>{};
    for (final t in data.monthTransactions) {
      if (t.direction != TransactionDirection.debit) continue;
      final name = (t.category?.trim().isNotEmpty ?? false)
          ? t.category!.trim()
          : 'Uncategorized';
      byCategory[name] = (byCategory[name] ?? 0) + t.amount;
    }
    // Uncategorized is not a real category, so it never counts as the top
    // one or appears in the chart. It still counts towards the total spent.
    final total = byCategory.values.fold<double>(0, (s, v) => s + v);
    final sorted = byCategory.entries
        .where((e) => e.key.toLowerCase() != 'uncategorized')
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.firstOrNull;
    final topCount = top == null
        ? 0
        : data.monthTransactions
              .where(
                (t) =>
                    t.direction == TransactionDirection.debit &&
                    ((t.category?.trim().isNotEmpty ?? false)
                            ? t.category!.trim()
                            : 'Uncategorized') ==
                        top.key,
              )
              .length;
    final budget = top == null
        ? null
        : _budgets
              .where(
                (b) =>
                    b.budget.categoryId.toLowerCase() == top.key.toLowerCase(),
              )
              .firstOrNull;

    return _card(
      onTap: () => _openTab(2),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Insights'.tr(),
                style: _text(19, const Color(0xFF8A5A12), FontWeight.w600)
                    .copyWith(
                      color: context.adaptiveTint(
                        const Color(0xFF8A5A12),
                        const Color(0xFFE5B567),
                      ),
                    ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: context.adaptiveTint(
                  const Color(0xFF8A5A12),
                  const Color(0xFFE5B567),
                ),
              ),
              const Spacer(),
              Text(
                _monthNames[now.month - 1].tr(),
                style: _text(13.5, scheme.onSurfaceVariant, FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (top == null)
            Text(
              total > 0
                  ? 'Categorise your transactions to see your top category.'
                        .tr()
                  : 'No spending recorded this month yet.'.tr(),
              style: _text(14, scheme.onSurfaceVariant, FontWeight.w500),
            )
          else
            Row(
              children: [
                CustomDonutChart(
                  size: 84,
                  items: [
                    for (final e in sorted)
                      CategorySpend(
                        category: e.key,
                        amountPaise: (e.value * 100).round(),
                        transactionCount: 0,
                      ),
                  ],
                  centerWidget: const Icon(
                    Icons.pie_chart_outline_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${'Top category:'.tr()} ${top.key}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _text(
                                17,
                                scheme.onSurface,
                                FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            '${total > 0 ? (top.value / total * 100).round() : 0}%',
                            style: _text(
                              13.5,
                              AppColors.primary,
                              FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_currency(top.value)} ${'spent across'.tr()} $topCount ${topCount == 1 ? 'transaction'.tr() : 'transactions'.tr()}',
                        style: _text(
                          14.5,
                          scheme.onSurfaceVariant,
                          FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (budget != null) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${'Budget'.tr()} ${_currency(budget.budget.limitAmountPaise / 100)}',
                                style: _text(
                                  13,
                                  scheme.onSurfaceVariant,
                                  FontWeight.w500,
                                ),
                              ),
                            ),
                            Text(
                              '${(budget.progress * 100).round()}% ${'used'.tr()}',
                              style: _text(
                                13,
                                scheme.onSurface,
                                FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: budget.progress.clamp(0.0, 1.0),
                            minHeight: 7,
                            color: budget.progress > 1
                                ? AppColors.error
                                : AppColors.primary,
                            backgroundColor: context.adaptiveTint(
                              const Color(0xFFEDEBF2),
                              scheme.surfaceContainerHighest,
                            ),
                          ),
                        ),
                      ] else
                        Text(
                          'No budget set for this category'.tr(),
                          style: _text(
                            13,
                            scheme.onSurfaceVariant,
                            FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // ── Recent activity ────────────────────────────────────────────────────

  /// The 5 latest transactions and a link to the full Activity tab.
  Widget _recentActivityCard() {
    final scheme = Theme.of(context).colorScheme;
    return _card(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent activity'.tr(),
                  style: _text(19, scheme.onSurface, FontWeight.w600),
                ),
              ),
              if (_pendingCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFE3B3),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$_pendingCount ${'to review'.tr()}',
                    style: _text(
                      12.5,
                      const Color(0xFF3A2A06),
                      FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_recent.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No transactions yet.'.tr(),
                style: _text(14, scheme.onSurfaceVariant, FontWeight.w500),
              ),
            )
          else
            for (final tx in _recent) _recentRow(tx),
          const SizedBox(height: 10),
          Material(
            color: context.adaptiveTint(
              AppColors.primary.withValues(alpha: .08),
              AppColors.primary.withValues(alpha: .18),
            ),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _openTab(1),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'View all activity'.tr(),
                        style: _text(15, AppColors.primary, FontWeight.w600),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recentRow(ParsedTransaction tx) {
    final scheme = Theme.of(context).colorScheme;
    final isDebit = tx.type == TransactionType.debit;
    final amount = _currency(tx.amountPaise / 100);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          CategoryIcon(category: tx.category, size: 38, iconSize: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tx.party,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(15, scheme.onSurface, FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${tx.category} · ${tx.date.day} ${_monthShort[tx.date.month - 1]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _text(12.5, scheme.onSurfaceVariant, FontWeight.w400),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${isDebit ? '-' : '+'}$amount',
            style: _text(
              15,
              isDebit ? AppColors.error : AppColors.success,
              FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // ── Accounts ───────────────────────────────────────────────────────────

  Widget _accounts(List<FinanceAccount> accounts) => SizedBox(
    height: 128,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      itemCount: accounts.length + 1,
      separatorBuilder: (_, _) => const SizedBox(width: 16),
      itemBuilder: (_, index) => index < accounts.length
          ? _AccountCard(
              account: accounts[index],
              showBalance: _showBalance,
              onTap: () => Navigator.pushNamed(
                context,
                AppRoutes.accountDetail,
                arguments: accounts[index].id,
              ),
            )
          : _AddAccountTile(
              onTap: () => Navigator.pushNamed(context, AppRoutes.addAccount),
            ),
    ),
  );

  Widget _creditDue(double amount) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.adaptiveTint(
          const Color(0xFFFFF2ED),
          const Color(0xFF33201B),
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(Icons.credit_card_rounded, color: AppColors.secondary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Credit card balance reported'.tr(),
              style: _text(14, scheme.onSurface, FontWeight.w700),
            ),
          ),
          Text(
            _currency(amount),
            style: _text(14, scheme.onSurface, FontWeight.w800),
          ),
        ],
      ),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────

  Widget _card({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(20),
    VoidCallback? onTap,
  }) => _HomeCard(padding: padding, onTap: onTap, child: child);

  /// Whole-unit amount for the compact income/spent/net row.
  String _compact(double value) {
    final formatted = _currency(value);
    return formatted.endsWith('.00')
        ? formatted.substring(0, formatted.length - 3)
        : formatted;
  }

  TextStyle _text(
    double size,
    Color color,
    FontWeight weight, {
    double? letterSpacing,
  }) => GoogleFonts.inter(
    fontSize: size,
    color: color,
    fontWeight: weight,
    letterSpacing: letterSpacing,
  );
}

class _HomeCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  const _HomeCard({required this.child, required this.padding, this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(24);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: context.isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF2A1A5E).withValues(alpha: .06),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Material(
        color: context.adaptiveTint(Colors.white, scheme.surfaceContainerLow),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Line chart with one line per [series], each with a dashed line at its
/// average. Lines stop at [lastIndex] (today, or the current month);
/// [labels] maps slot index → axis label.
class _LineChart extends StatelessWidget {
  final List<List<double>> series;
  final List<Color> colors;
  final List<double> averages;
  final int lastIndex;
  final Map<int, String> labels;
  const _LineChart({
    required this.series,
    required this.colors,
    required this.averages,
    required this.lastIndex,
    required this.labels,
  });

  static const double _height = 120;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final slots = series.first.length;
    return Column(
      children: [
        SizedBox(
          height: _height,
          width: double.infinity,
          child: CustomPaint(
            painter: _LineChartPainter(
              series: series,
              colors: colors,
              averages: averages,
              lastIndex: lastIndex,
              gridColor: scheme.outlineVariant.withValues(alpha: .6),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 18,
          child: LayoutBuilder(
            builder: (context, constraints) => Stack(
              clipBehavior: Clip.none,
              children: [
                for (final entry in labels.entries)
                  Positioned(
                    left: _LineChartPainter.xFor(
                          entry.key,
                          slots,
                          constraints.maxWidth,
                        ) -
                        20,
                    width: 40,
                    child: Text(
                      entry.value,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: entry.key == lastIndex
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: entry.key == lastIndex
                            ? AppColors.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<List<double>> series;
  final List<Color> colors;
  final List<double> averages;
  final int lastIndex;
  final Color gridColor;

  _LineChartPainter({
    required this.series,
    required this.colors,
    required this.averages,
    required this.lastIndex,
    required this.gridColor,
  });

  /// Horizontal position of slot [i], leaving room for the end dots.
  static double xFor(int i, int slots, double width) {
    const inset = 6.0;
    if (slots <= 1) return width / 2;
    return inset + i / (slots - 1) * (width - 2 * inset);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const top = 6.0;
    final chartHeight = size.height - top - 2;
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final f in const [0.0, 0.5, 1.0]) {
      final y = top + chartHeight * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    var maxValue = 0.0;
    for (final values in series) {
      for (var i = 0; i <= lastIndex && i < values.length; i++) {
        if (values[i] > maxValue) maxValue = values[i];
      }
    }
    if (maxValue <= 0) return;
    double yFor(double v) => top + chartHeight * (1 - v / maxValue);

    for (var s = 0; s < series.length; s++) {
      final values = series[s];
      final color = colors[s];
      final end = lastIndex.clamp(0, values.length - 1);

      // Dashed average line.
      final avgY = yFor(averages[s]);
      final dash = Paint()
        ..color = color.withValues(alpha: .45)
        ..strokeWidth = 1.2;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, avgY), Offset(x + 4, avgY), dash);
      }

      final path = Path();
      for (var i = 0; i <= end; i++) {
        final point = Offset(xFor(i, values.length, size.width), yFor(values[i]));
        i == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        Offset(xFor(end, values.length, size.width), yFor(values[end])),
        4,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_LineChartPainter old) =>
      old.series != series ||
      old.averages != averages ||
      old.lastIndex != lastIndex ||
      old.gridColor != gridColor;
}

class _AccountCard extends StatelessWidget {
  final FinanceAccount account;
  final bool showBalance;
  final VoidCallback onTap;
  const _AccountCard({
    required this.account,
    required this.showBalance,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final balance = account.latestBalance;
    return SizedBox(
      width: 290,
      child: _HomeCard(
        padding: const EdgeInsets.fromLTRB(18, 18, 20, 16),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BankLogo(
                  providerName: account.providerName,
                  size: 46,
                  fallbackIcon: account.isCreditCard
                      ? Icons.credit_card_rounded
                      : Icons.account_balance_rounded,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.providerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      Text(
                        account.isCreditCard
                            ? '${'Card'.tr()} ${account.maskedAccountNumber}'
                            : 'A/C ${account.maskedAccountNumber}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Spacer(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  account.isCreditCard ? 'Due'.tr() : 'Balance'.tr(),
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  balance == null
                      ? '—'
                      : showBalance
                      ? _currency(balance)
                      : '••••••',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddAccountTile extends StatelessWidget {
  final VoidCallback onTap;
  const _AddAccountTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 180,
      child: Material(
        color: context.adaptiveTint(
          const Color(0xFFF1F0F5),
          scheme.surfaceContainer,
        ),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.adaptiveTint(
                    const Color(0xFFE2E1E8),
                    scheme.surfaceContainerHighest,
                  ),
                ),
                child: Icon(Icons.add_rounded, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Text(
                'Add account'.tr(),
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_outlined,
              size: 52,
              color: scheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'No accounts yet'.tr(),
              style: GoogleFonts.inter(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Add a bank, wallet, or credit card to start tracking your finances.'
                  .tr(),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => Navigator.pushNamed(context, AppRoutes.addAccount),
              icon: const Icon(Icons.add),
              label: Text('Add new account'.tr()),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final Future<void> Function() onRetry;
  const _ErrorState({required this.onRetry});
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 52,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'We could not load your data',
              style: GoogleFonts.inter(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

String _currency(double value) => CurrencyService.format(value);
