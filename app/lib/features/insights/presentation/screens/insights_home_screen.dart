import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/services/language_service.dart';
import '../../data/insights_repository.dart';
import '../../data/insights_repository_provider.dart';
import '../../../sms/data/transaction_repository.dart';
import '../../../sms/models/parsed_transaction.dart';
import '../../../sms/presentation/filters/transaction_filter.dart' as sms;
import '../../../sms/presentation/screens/transactions_screen.dart';
import '../../domain/category_colors.dart';
import '../../domain/currency_formatter.dart';
import '../../domain/models.dart';
import '../../domain/smart_alerts.dart';
import '../widgets/custom_donut_chart.dart';
import '../widgets/gradient_hero_card.dart';
import '../widgets/month_switcher.dart';
import '../widgets/period_segmented_control.dart';
import '../widgets/progress_target_card.dart';
import '../widgets/sparkline_card_chart.dart';
import 'budgets_goals_screen.dart';
import 'cash_flow_screen.dart';
import 'category_analytics_screen.dart';
import 'smart_alerts_screen.dart';
import 'subscriptions_bills_screen.dart';
import 'top_merchants_screen.dart';
import 'transaction_search_screen.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../phase3/data/phase3_repository_provider.dart';
import '../../../phase3/forecast/forecast_contracts.dart';

class InsightsHomeScreen extends StatefulWidget {
  @visibleForTesting
  final InsightsRepository? insightsRepository;

  @visibleForTesting
  final TransactionRepository? transactionRepository;

  @visibleForTesting
  final ForecastRepository? forecastRepository;

  const InsightsHomeScreen({
    super.key,
    this.insightsRepository,
    this.transactionRepository,
    this.forecastRepository,
  });

  @override
  State<InsightsHomeScreen> createState() => _InsightsHomeScreenState();
}

/// Categories under this share of spending are drawn as one "Others" slice.
const _othersThresholdPercent = 3.0;
const _othersLabel = 'Others';

class _InsightsHomeScreenState extends State<InsightsHomeScreen> {
  late final InsightsRepository _repo =
      widget.insightsRepository ?? InsightsRepositoryProvider.current;
  late final TransactionRepository _txRepo =
      widget.transactionRepository ?? TransactionRepository();
  // A test that injects its own insights data must not reach the real
  // database through the forecast, so it gets an empty forecast instead.
  late final ForecastRepository _forecast =
      widget.forecastRepository ??
      (widget.insightsRepository != null
          ? DefaultForecastRepository()
          : Phase3RepositoryProvider.forecast);
  String _selectedPeriod = 'month';
  DateTime _selectedDate = DateTime(DateTime.now().year, DateTime.now().month, 1);

  bool _loading = true;
  bool _hasLoadedOnce = false;
  bool _showMoreExplore = false;
  int _loadGeneration = 0;
  Timer? _reloadDebounce;
  List<CategorySpend> _categorySpends = [];
  List<BudgetEvaluation> _budgets = [];
  List<SmartAlert> _alerts = [];
  List<double> _trend = [];
  StreamSubscription<List<ParsedTransaction>>? _transactionSubscription;

  @override
  void initState() {
    super.initState();
    _loadData(showSpinner: true);
    _transactionSubscription = _txRepo.watchAll().listen((_) {
      if (!mounted) return;
      _reloadDebounce?.cancel();
      _reloadDebounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted) unawaited(_loadData(showSpinner: false));
      });
    });
  }

  @override
  void dispose() {
    _reloadDebounce?.cancel();
    _transactionSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadData({bool showSpinner = false}) async {
    final gen = ++_loadGeneration;
    if ((!_hasLoadedOnce || showSpinner) && mounted && !_loading) {
      setState(() => _loading = true);
    }
    try {
      final (start, end) = _periodRange();
      final (spends, budgets, history) = await (
        _repo.getCategorySpend(period: _selectedPeriod, date: _selectedDate),
        _repo.getBudgetEvaluations(),
        _repo.confirmedTransactions(from: start, to: end),
      ).wait;
      List<SmartAlert> alerts = const [];
      try {
        alerts = await loadSmartAlerts(
          repository: _repo,
          forecastRepository: _forecast,
          period: _selectedPeriod,
          date: _selectedDate,
        );
      } catch (_) {}

      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _categorySpends = spends.where((s) => s.amountPaise > 0).toList()
          ..sort((a, b) => b.amountPaise.compareTo(a.amountPaise));
        _budgets = budgets;
        _alerts = alerts;
        _trend = _buildTrend(history, start, end);
        _hasLoadedOnce = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || gen != _loadGeneration) return;
      if (_loading) {
        setState(() => _loading = false);
      }
    }
  }

  /// Same ranges the repository uses for category spending.
  (DateTime, DateTime) _periodRange() {
    final day = DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day);
    switch (_selectedPeriod) {
      case 'week':
        final start = day.subtract(Duration(days: day.weekday - 1));
        return (start, DateTime(start.year, start.month, start.day + 7));
      case 'year':
        return (DateTime(day.year), DateTime(day.year + 1));
      default:
        return (DateTime(day.year, day.month), DateTime(day.year, day.month + 1));
    }
  }

  /// Spending per day (per month for a year), up to today for the current
  /// period, for the hero card's trend line.
  List<double> _buildTrend(
    List<InsightTransaction> history,
    DateTime start,
    DateTime end,
  ) {
    final byMonth = _selectedPeriod == 'year';
    final now = DateTime.now();
    final lastBucket = byMonth
        ? (now.year == start.year ? now.month : 12)
        : () {
            final days = DateTime.utc(end.year, end.month, end.day)
                .difference(DateTime.utc(start.year, start.month, start.day))
                .inDays;
            final today = DateTime(now.year, now.month, now.day);
            if (today.isBefore(start)) return 0;
            if (!today.isBefore(end)) return days;
            return DateTime.utc(today.year, today.month, today.day)
                    .difference(DateTime.utc(start.year, start.month, start.day))
                    .inDays +
                1;
          }();
    final buckets = List<double>.filled(lastBucket.clamp(0, 366), 0);
    for (final t in history) {
      if (!t.isDebit) continue;
      final at = t.occurredAt;
      final index = byMonth
          ? at.month - 1
          : DateTime.utc(at.year, at.month, at.day)
                .difference(DateTime.utc(start.year, start.month, start.day))
                .inDays;
      if (index >= 0 && index < buckets.length) {
        buckets[index] += t.amountPaise / 100;
      }
    }
    return buckets;
  }

  bool _isUncategorized(CategorySpend s) =>
      s.category.trim().isEmpty || s.category.trim().toLowerCase() == 'uncategorized';

  int get _totalSpendPaise =>
      _categorySpends.fold<int>(0, (sum, item) => sum + item.amountPaise);

  CategorySpend? get _uncategorized =>
      _categorySpends.where(_isUncategorized).firstOrNull;

  /// Spending in real categories only, leaving out Uncategorized.
  int get _categorizedSpendPaise =>
      _totalSpendPaise - (_uncategorized?.amountPaise ?? 0);

  /// Real categories for the donut and the rows. Shares are of categorised
  /// spending, so Uncategorized does not shrink every real category; small
  /// categories are grouped into "Others".
  List<CategorySpend> get _chartItems {
    final total = _categorizedSpendPaise;
    if (total <= 0) return const [];
    final main = <CategorySpend>[];
    var othersAmount = 0, othersCount = 0, othersPrevious = 0;
    for (final s in _categorySpends) {
      if (_isUncategorized(s)) continue;
      final share = s.amountPaise * 100 / total;
      if (share < _othersThresholdPercent) {
        othersAmount += s.amountPaise;
        othersCount += s.transactionCount;
        othersPrevious += s.previousAmountPaise ?? 0;
        continue;
      }
      main.add(
        CategorySpend(
          category: s.category,
          amountPaise: s.amountPaise,
          transactionCount: s.transactionCount,
          sharePercentage: share,
          previousAmountPaise: s.previousAmountPaise,
          percentageChange: s.percentageChange,
        ),
      );
    }
    if (othersAmount > 0) {
      main.add(
        CategorySpend(
          category: _othersLabel,
          amountPaise: othersAmount,
          transactionCount: othersCount,
          sharePercentage: othersAmount * 100 / total,
          previousAmountPaise: othersPrevious > 0 ? othersPrevious : null,
          percentageChange: othersPrevious > 0
              ? (othersAmount - othersPrevious) * 100 / othersPrevious
              : null,
        ),
      );
    }
    return main;
  }

  /// Change in total spending against the previous period.
  double? get _periodChange {
    final previous = _categorySpends.fold<int>(
      0,
      (sum, s) => sum + (s.previousAmountPaise ?? 0),
    );
    if (previous <= 0) return null;
    return (_totalSpendPaise - previous) * 100 / previous;
  }

  int get _periodDays {
    if (_selectedPeriod == 'week') return 7;
    if (_selectedPeriod == 'year') {
      return DateTime(_selectedDate.year + 1)
          .difference(DateTime(_selectedDate.year))
          .inDays;
    }
    return DateUtils.getDaysInMonth(_selectedDate.year, _selectedDate.month);
  }

  String get _periodWord => switch (_selectedPeriod) {
    'week' => 'week'.tr(),
    'year' => 'year'.tr(),
    _ => 'month'.tr(),
  };

  Future<void> _push(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _loadData();
  }

  void _openCategory(String category) {
    if (category == _othersLabel) {
      _push(const CategoryAnalyticsScreen());
    } else {
      _push(TransactionSearchScreen(initialCategory: category));
    }
  }

  void _openUncategorized() {
    final now = DateTime.now();
    final base = _selectedPeriod == 'month'
        ? sms.TransactionFilter.thisMonth.forMonth(_selectedDate, now)
        : _selectedPeriod == 'year' && _selectedDate.year == now.year
        ? const sms.TransactionFilter(period: sms.PeriodFilter.thisYear)
        : const sms.TransactionFilter();
    _push(
      TransactionsScreen(
        repository: _txRepo,
        onAddManual: () {},
        title: 'Categorise'.tr(),
        initialFilter: base.copyWith(categories: {'Uncategorized'}),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final urgent = _alerts.any(
      (a) =>
          a.kind == SmartAlertKind.budgetOver || a.kind == SmartAlertKind.unusual,
    );

    final scheme = Theme.of(context).colorScheme;
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: scaffoldBg,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.person, color: scheme.primary, size: 24),
          ),
        ),
        title: Text(
          'Insights'.tr(),
          style: GoogleFonts.inter(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        centerTitle: true,
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                tooltip: 'Smart alerts'.tr(),
                icon: Icon(Icons.notifications_none_rounded, color: scheme.onSurface, size: 26),
                onPressed: () => _push(SmartAlertsScreen(repository: _repo, forecastRepository: _forecast)),
              ),
              if (urgent)
                Positioned(
                  top: 10,
                  right: 12,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFD3C4A),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: scheme.primary))
          : RefreshIndicator(
              color: scheme.primary,
              onRefresh: _loadData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PeriodSegmentedControl(
                      selected: _selectedPeriod,
                      onChanged: (p) {
                        setState(() => _selectedPeriod = p);
                        _loadData();
                      },
                    ),
                    const SizedBox(height: 14),
                    MonthSwitcher(
                      selectedMonth: _selectedDate,
                      period: _selectedPeriod,
                      onMonthChanged: (d) {
                        setState(() => _selectedDate = d);
                        _loadData();
                      },
                    ),
                    const SizedBox(height: 18),
                    _buildHeroCard(),
                    const SizedBox(height: 28),
                    _buildSpendingByCategorySection(),
                    const SizedBox(height: 28),
                    _buildSmartAlertsSection(),
                    const SizedBox(height: 28),
                    _buildExploreSection(),
                    const SizedBox(height: 16),
                    _buildCashflowCard(),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildHeroCard() {
    final change = _periodChange;
    final up = (change ?? 0) >= 0;
    final white = Colors.white;
    TextStyle small([double alpha = 0.75]) =>
        GoogleFonts.inter(fontSize: 12, color: white.withValues(alpha: alpha));
    return GradientHeroCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Total spent'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: white.withValues(alpha: 0.85),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (change != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                        size: 12,
                        color: white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${change.abs().toStringAsFixed(0)}% ${'vs last'.tr()} $_periodWord',
                        maxLines: 1,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: white,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            CurrencyFormatter.formatPaise(_totalSpendPaise),
            style: GoogleFonts.inter(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              color: white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Daily pacing'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small(),
                ),
              ),
              Text(
                'Avg ${CurrencyFormatter.formatPaise((_totalSpendPaise / _periodDays).round())}/day',
                style: small(0.95).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Excluding uncategorized'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small(),
                ),
              ),
              Text(
                'Avg ${CurrencyFormatter.formatPaise((_categorizedSpendPaise / _periodDays).round())}/day',
                style: small(0.95).copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_trend.length >= 2)
            SparklineCardChart(values: _trend)
          else
            SizedBox(
              height: 54,
              child: Center(
                child: Text(
                  'The trend line appears after a couple of days of spending.'.tr(),
                  style: small(),
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            _selectedPeriod == 'year'
                ? 'Spending per month'.tr()
                : 'Spending per day'.tr(),
            style: small(0.65).copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildSpendingByCategorySection() {
    final scheme = Theme.of(context).colorScheme;
    final items = _chartItems;
    final uncategorized = _uncategorized;
    final budgets = {
      for (final b in _budgets)
        if (b.budget.period == BudgetPeriod.monthly)
          b.budget.categoryId.toLowerCase(): b.budget,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Spending by category'.tr(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
            GestureDetector(
              onTap: () => _push(const CategoryAnalyticsScreen()),
              child: Text(
                'Details >'.tr(),
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: scheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              CustomDonutChart(
                items: items,
                size: 210,
                onSectionTap: (item) => _openCategory(item.category),
                centerWidget: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'CATEGORISED',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      CurrencyFormatter.formatPaise(_categorizedSpendPaise),
                      style: GoogleFonts.inter(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tap a slice'.tr(),
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (uncategorized != null) ...[
                const SizedBox(height: 16),
                _uncategorizedBanner(uncategorized),
              ],
              const SizedBox(height: 12),
              for (final item in items)
                _categoryRow(item, budgets[item.category.toLowerCase()]),
            ],
          ),
        ),
      ],
    );
  }

  Widget _uncategorizedBanner(CategorySpend uncategorized) {
    final scheme = Theme.of(context).colorScheme;
    final count = uncategorized.transactionCount;
    final share = _totalSpendPaise == 0
        ? 0
        : (uncategorized.amountPaise * 100 / _totalSpendPaise).round();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFCAC12).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFCAC12).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${CurrencyFormatter.formatPaise(uncategorized.amountPaise)} ($share%) ${'is uncategorised and not in the chart'.tr()}',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: _openUncategorized,
              icon: const Icon(Icons.label_outline_rounded, size: 18),
              label: Text(
                '${'Categorise'.tr()} $count ${count == 1 ? 'transaction'.tr() : 'transactions'.tr()}',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryRow(CategorySpend item, Budget? budget) {
    final scheme = Theme.of(context).colorScheme;
    final isOthers = item.category == _othersLabel;
    final color = isOthers
        ? CategoryColors.others
        : CategoryColors.forCategory(item.category);
    final icon = isOthers
        ? Icons.more_horiz_rounded
        : CategoryColors.iconForCategory(item.category);
    final change = item.percentageChange;
    // Spending more is shown in red, less in green.
    final changeColor = (change ?? 0) > 0
        ? const Color(0xFFFD3C4A)
        : const Color(0xFF00A86B);
    final showBudget = budget != null && _selectedPeriod == 'month';

    return InkWell(
      onTap: () => _openCategory(item.category),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          isOthers ? 'Others'.tr() : item.category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        CurrencyFormatter.formatPaise(item.amountPaise),
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (change != null && change.round() != 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '${change > 0 ? '↑' : '↓'}${change.abs().round()}%',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: changeColor,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  if (showBudget) ...[
                    InlineBudgetBar(
                      spentPaise: item.amountPaise,
                      limitPaise: budget.limitAmountPaise,
                      color: color,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.amountPaise > budget.limitAmountPaise
                          ? '${CurrencyFormatter.formatPaise(item.amountPaise - budget.limitAmountPaise)} ${'over the'.tr()} ${CurrencyFormatter.formatPaise(budget.limitAmountPaise)} ${'budget'.tr()}'
                          : '${CurrencyFormatter.formatPaise(budget.limitAmountPaise - item.amountPaise)} ${'left of'.tr()} ${CurrencyFormatter.formatPaise(budget.limitAmountPaise)} ${'budget'.tr()}',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: item.amountPaise > budget.limitAmountPaise
                            ? ProgressTargetCard.overColor
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ] else
                    Text(
                      '${item.sharePercentage.toStringAsFixed(1)}% · ${item.transactionCount} ${item.transactionCount == 1 ? 'payment'.tr() : 'payments'.tr()}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmartAlertsSection() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      'Smart alerts'.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.auto_awesome, size: 18, color: scheme.primary),
                ],
              ),
            ),
            if (_alerts.isNotEmpty)
              GestureDetector(
                onTap: () => _push(SmartAlertsScreen(repository: _repo, forecastRepository: _forecast)),
                child: Text(
                  '${'See all'.tr()} (${_alerts.length})',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (_alerts.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline_rounded, color: Color(0xFF00A86B)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'All clear. No budgets over, nothing unusual, no bills due this week.'.tr(),
                    style: GoogleFonts.inter(fontSize: 13, color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          )
        else
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: _alerts.length.clamp(0, 6),
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) => SmartAlertCard(
                alert: _alerts[i],
                width: 270,
                onTap: () async {
                  final changed = await openSmartAlert(
                    context,
                    _alerts[i],
                    repository: _repo,
                  );
                  if (changed && mounted) await _loadData();
                },
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildExploreSection() {
    final primaryTiles = <InsightsExploreTileData>[
      InsightsExploreTileData(
        icon: Icons.account_balance_wallet_outlined,
        title: 'Budgets & goals'.tr(),
        subtitle: '${_budgets.length} ${'limits'.tr()} · ${'goals & wishlist'.tr()}',
        onTap: () => _push(const BudgetsGoalsScreen()),
      ),
      InsightsExploreTileData(
        icon: Icons.event_repeat_rounded,
        title: 'Subscriptions & bills'.tr(),
        subtitle: 'Due dates & monthly cost'.tr(),
        onTap: () => _push(const SubscriptionsBillsScreen()),
      ),
      InsightsExploreTileData(
        icon: Icons.storefront_outlined,
        title: 'Merchants'.tr(),
        subtitle: 'Where your money goes'.tr(),
        onTap: () => _push(const TopMerchantsScreen()),
      ),
      InsightsExploreTileData(
        icon: Icons.group_outlined,
        title: 'Splitwise'.tr(),
        subtitle: 'Shared bills & settle up'.tr(),
        onTap: () async {
          await Navigator.pushNamed(context, AppRoutes.phase3Splitwise);
          if (mounted) await _loadData();
        },
      ),
    ];

    return InsightsExploreSection(
      primaryTiles: primaryTiles,
      moreTiles: const [],
      showMore: _showMoreExplore,
      onToggleMore: () => setState(() => _showMoreExplore = !_showMoreExplore),
    );
  }

  Widget _buildCashflowCard() {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _push(const CashFlowScreen()),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: scheme.primaryContainer),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.show_chart_rounded, color: scheme.primary, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cash flow'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Balance forecast, upcoming payments & Can I afford this?'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}

/// Metadata for a single card in [InsightsExploreSection].
class InsightsExploreTileData {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const InsightsExploreTileData({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
}

/// Self-sizing 2-column Explore grid showing 4 primary tiles initially with
/// a bottom-left `More` / `Show less` toggle for additional features.
class InsightsExploreSection extends StatelessWidget {
  final List<InsightsExploreTileData> primaryTiles;
  final List<InsightsExploreTileData> moreTiles;
  final bool showMore;
  final VoidCallback onToggleMore;

  const InsightsExploreSection({
    super.key,
    required this.primaryTiles,
    required this.moreTiles,
    required this.showMore,
    required this.onToggleMore,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final visibleTiles = showMore
        ? <InsightsExploreTileData>[...primaryTiles, ...moreTiles]
        : primaryTiles;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Explore'.tr(),
          style: GoogleFonts.inter(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < visibleTiles.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 14),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildTile(context, visibleTiles[i])),
                const SizedBox(width: 14),
                Expanded(
                  child: i + 1 < visibleTiles.length
                      ? _buildTile(context, visibleTiles[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
        if (moreTiles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onToggleMore,
                style: TextButton.styleFrom(
                  minimumSize: const Size(88, 48),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  foregroundColor: scheme.primary,
                ),
                icon: Icon(
                  showMore
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 20,
                ),
                label: Text(
                  showMore ? 'Show less'.tr() : 'More'.tr(),
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTile(BuildContext context, InsightsExploreTileData data) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: data.onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        constraints: const BoxConstraints(minHeight: 118),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(data.icon, color: scheme.primary, size: 20),
            ),
            const SizedBox(height: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  data.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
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
