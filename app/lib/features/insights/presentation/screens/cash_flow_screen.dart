import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/services/language_service.dart';
import '../../../../services/categories/category_registry.dart';
import '../../../phase3/affordability/affordability_contracts.dart';
import '../../../phase3/data/balance_projection.dart';
import '../../../phase3/data/essential_spend.dart';
import '../../../phase3/data/phase3_cashflow_engine.dart';
import '../../../phase3/data/phase3_repository_provider.dart';
import '../../../phase3/forecast/forecast_contracts.dart';
import '../../../sms/data/database.dart';
import '../../domain/currency_formatter.dart';
import 'subscriptions_bills_screen.dart';

/// Balance over the next 30 days, what is set aside, upcoming payments and
/// "Can I afford this?" in one place.
///
/// The forecast starts from today's balance and takes off, day by day, the
/// average everyday spending in the essential categories, then each bill,
/// subscription and Splitwise due on its date. A purchase is drawn as a
/// second, dotted line.
class CashFlowScreen extends StatefulWidget {
  /// Opens with this purchase already checked (from a wishlist item).
  final int? initialPurchasePaise;
  final String? initialPurchaseTitle;

  @visibleForTesting
  final Future<Phase3CashflowSnapshot> Function()? loadSnapshot;
  @visibleForTesting
  final AppDatabase? database;
  @visibleForTesting
  final AffordabilityRepository? affordabilityRepository;

  const CashFlowScreen({
    super.key,
    this.initialPurchasePaise,
    this.initialPurchaseTitle,
    this.loadSnapshot,
    this.database,
    this.affordabilityRepository,
  });

  @override
  State<CashFlowScreen> createState() => _CashFlowScreenState();
}

class _CashFlowScreenState extends State<CashFlowScreen> {
  static const _days = 30;

  late final AppDatabase _db = widget.database ?? AppDatabase.instance;
  late final AffordabilityRepository _affordability =
      widget.affordabilityRepository ?? Phase3RepositoryProvider.affordability;

  Phase3CashflowSnapshot? _snapshot;
  BalanceProjection? _projection;
  Object? _error;
  int? _purchasePaise;
  String? _purchaseTitle;

  @override
  void initState() {
    super.initState();
    _purchasePaise = widget.initialPurchasePaise;
    _purchaseTitle = widget.initialPurchaseTitle;
    _load();
  }

  Future<void> _load() async {
    try {
      final snapshot =
          await (widget.loadSnapshot ??
              () => Phase3CashflowCalculator(db: _db).compute())();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _error = null;
        _projection = BalanceProjection.project(
          today: DateTime.now(),
          startBalancePaise: snapshot.effectiveBalancePaise,
          outflows: snapshot.outflows,
          essentialMonthlyPaise: snapshot.essentialSpend.monthlyTotalPaise,
          days: _days,
        );
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final snapshot = _snapshot;
    final projection = _projection;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Cash flow'.tr(),
          style: GoogleFonts.inter(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      body: snapshot == null || projection == null
          ? Center(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Could not load your cash flow.'.tr(),
                        style: GoogleFonts.inter(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : CircularProgressIndicator(color: scheme.primary),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  _balanceHeader(context, snapshot),
                  const SizedBox(height: 16),
                  _chartCard(context, snapshot, projection),
                  const SizedBox(height: 12),
                  _affordCard(context, snapshot, projection),
                  const SizedBox(height: 16),
                  _setAsideCard(context, snapshot),
                  const SizedBox(height: 16),
                  _upcomingCard(context, snapshot),
                ],
              ),
            ),
    );
  }

  // ------------------------------------------------------------- Balance

  Widget _balanceHeader(BuildContext context, Phase3CashflowSnapshot s) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _editBalance(s),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Balance today'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: scheme.onPrimary.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    CurrencyFormatter.formatPaise(s.effectiveBalancePaise),
                    style: GoogleFonts.inter(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s.manualBalanceOverridePaise != null
                        ? 'Entered by you · tap to change'.tr()
                        : '${'From your accounts'.tr()} · ${DateFormat('d MMM, h:mm a').format(s.balanceAsOf)}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: scheme.onPrimary.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.edit_outlined, color: scheme.onPrimary),
          ],
        ),
      ),
    );
  }

  Future<void> _editBalance(Phase3CashflowSnapshot s) async {
    final result = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AmountSheet(
        title: 'Your current balance'.tr(),
        hint: 'Leave empty to use your account balances'.tr(),
        initialPaise: s.manualBalanceOverridePaise,
        action: 'Save'.tr(),
        allowEmpty: true,
      ),
    );
    if (result == null) return;
    await _affordability.setManualBalanceOverride(result < 0 ? null : result);
    await _load();
  }

  // --------------------------------------------------------------- Chart

  Widget _chartCard(
    BuildContext context,
    Phase3CashflowSnapshot s,
    BalanceProjection projection,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final purchase = _purchasePaise;
    final withPurchase = purchase == null || purchase <= 0
        ? null
        : projection.withPurchase(purchase);
    final lowest = (withPurchase ?? projection).lowest;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Next 30 days'.tr(),
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '${'Lowest point'.tr()}: ${CurrencyFormatter.formatPaise(lowest.balancePaise)} ${'on'.tr()} ${DateFormat('d MMM').format(lowest.day)}',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: lowest.balancePaise < 0
                  ? const Color(0xFFFD3C4A)
                  : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 190,
            child: _BalanceChart(
              projection: projection,
              withPurchase: withPurchase,
              color: scheme.primary,
              purchaseColor: const Color(0xFFFC8B3D),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _legend(context, scheme.primary, 'Expected balance'.tr(), false),
              if (withPurchase != null)
                _legend(
                  context,
                  const Color(0xFFFC8B3D),
                  'After this purchase'.tr(),
                  true,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(BuildContext context, Color color, String text, bool dotted) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 3,
          decoration: BoxDecoration(
            color: dotted ? null : color,
            border: dotted
                ? Border(bottom: BorderSide(color: color, width: 3))
                : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(text, style: GoogleFonts.inter(fontSize: 12)),
      ],
    );
  }

  // ---------------------------------------------------- Can I afford this?

  Widget _affordCard(
    BuildContext context,
    Phase3CashflowSnapshot s,
    BalanceProjection projection,
  ) {
    final purchase = _purchasePaise;
    if (purchase == null || purchase <= 0) {
      return FilledButton.icon(
        onPressed: _askPurchase,
        icon: const Icon(Icons.help_outline_rounded),
        label: Text('Can I afford this?'.tr()),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      );
    }
    final answer = AffordAnswer.of(
      projection.withPurchase(purchase),
      s.savingsReservePaise,
    );
    final lowest = CurrencyFormatter.formatPaise(answer.lowest.balancePaise);
    final (color, icon, headline, detail) = switch (answer.verdict) {
      AffordVerdict.yes => (
        const Color(0xFF00A86B),
        Icons.check_circle_rounded,
        'Yes'.tr(),
        '${'Your lowest balance stays at'.tr()} $lowest ${'on'.tr()} ${DateFormat('d MMM').format(answer.lowest.day)}.',
      ),
      AffordVerdict.tight => (
        const Color(0xFFFCAC12),
        Icons.error_rounded,
        'Tight'.tr(),
        '${'Your balance drops to'.tr()} $lowest, ${'below your savings reserve of'.tr()} ${CurrencyFormatter.formatPaise(s.savingsReservePaise)}.',
      ),
      AffordVerdict.no => (
        const Color(0xFFFD3C4A),
        Icons.cancel_rounded,
        'No'.tr(),
        '${"You'd go negative on".tr()} ${DateFormat('d MMM').format(answer.negativeOn!)}.',
      ),
    };
    return _Card(
      borderColor: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$headline — ${_purchaseTitle?.isNotEmpty == true ? '${_purchaseTitle!} · ' : ''}${CurrencyFormatter.formatPaise(purchase)}',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(detail, style: GoogleFonts.inter(fontSize: 13.5)),
          const SizedBox(height: 4),
          Text(
            'Counts your bills, subscriptions, Splitwise dues and usual essential spending.'
                .tr(),
            style: GoogleFonts.inter(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              TextButton(
                onPressed: _askPurchase,
                child: Text('Try another amount'.tr()),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _purchasePaise = null;
                  _purchaseTitle = null;
                }),
                child: Text('Clear'.tr()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _askPurchase() async {
    final amount = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AmountSheet(
        title: 'How much will it cost?'.tr(),
        initialPaise: _purchasePaise,
        action: 'Check'.tr(),
      ),
    );
    if (amount == null || amount <= 0) return;
    setState(() {
      _purchasePaise = amount;
      _purchaseTitle = null;
    });
  }

  // ------------------------------------------------------------ Set aside

  Widget _setAsideCard(BuildContext context, Phase3CashflowSnapshot s) {
    final scheme = Theme.of(context).colorScheme;
    final essentials = s.essentialSpend;
    final basis = essentials.monthsSampled == 0
        ? 'this month so far'.tr()
        : '${'last'.tr()} ${essentials.monthsSampled} ${essentials.monthsSampled == 1 ? 'month'.tr() : 'months'.tr()}';
    Widget row(String label, int paise, {String? sub, VoidCallback? onTap}) =>
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          onTap: onTap,
          title: Text(label, style: GoogleFonts.inter(fontSize: 14)),
          subtitle: sub == null
              ? null
              : Text(sub, style: GoogleFonts.inter(fontSize: 12)),
          trailing: Text(
            '− ${CurrencyFormatter.formatPaise(paise)}',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
        );

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Set aside for the next 30 days'.tr(),
            style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          row('Bills & subscriptions'.tr(), s.upcomingBillsPaise),
          row('Splitwise dues'.tr(), s.splitwiseDuesPaise),
          row(
            'Everyday essentials'.tr(),
            s.essentialSpendPaise,
            sub: essentials.categories.isEmpty
                ? 'Tap to choose categories'.tr()
                : '${essentials.categories.join(', ')} · ${'average of'.tr()} $basis',
            onTap: () => _editEssentials(essentials.categories),
          ),
          for (final category in essentials.categories)
            if ((essentials.monthlyByCategory[category] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        category,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Text(
                      '${CurrencyFormatter.formatPaise(essentials.monthlyByCategory[category]!)}/${'month'.tr()}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          row('Savings reserve'.tr(), s.savingsReservePaise),
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Safe to spend'.tr(),
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                CurrencyFormatter.formatPaise(s.safeHeadroomPaise),
                style: GoogleFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: s.safeHeadroomPaise < 0
                      ? const Color(0xFFFD3C4A)
                      : const Color(0xFF00A86B),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editEssentials(List<String> current) async {
    await CategoryRegistry.instance.load();
    if (!mounted) return;
    final names = [
      for (final name in CategoryRegistry.instance.names)
        if (name.toLowerCase() != 'uncategorized') name,
    ];
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EssentialsSheet(all: names, selected: current),
    );
    if (picked == null) return;
    await EssentialCategories.save(_db, picked);
    await _load();
  }

  // ------------------------------------------------------------- Upcoming

  Widget _upcomingCard(BuildContext context, Phase3CashflowSnapshot s) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day + _days);
    final upcoming = [
      for (final o in s.outflows)
        if ((o.status == OutflowStatus.scheduled ||
                o.status == OutflowStatus.overdue) &&
            !o.dueDate.isAfter(end))
          o,
    ]..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Upcoming payments'.tr(),
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const SubscriptionsBillsScreen(),
                    ),
                  );
                  await _load();
                },
                child: Text('Manage'.tr()),
              ),
            ],
          ),
          if (upcoming.isEmpty)
            Text(
              'Nothing due in the next 30 days.'.tr(),
              style: GoogleFonts.inter(color: scheme.onSurfaceVariant),
            ),
          for (final o in upcoming.take(6))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                o.isSplitwiseOrigin
                    ? Icons.group_outlined
                    : Icons.receipt_long_outlined,
                color: scheme.primary,
              ),
              title: Text(
                o.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                o.status == OutflowStatus.overdue
                    ? 'Overdue'.tr()
                    : DateFormat('EEE, d MMM').format(o.dueDate),
              ),
              trailing: Text(
                CurrencyFormatter.formatPaise(o.amountPaise),
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
            ),
          if (upcoming.length > 6)
            Text(
              '+ ${upcoming.length - 6} ${'more'.tr()}',
              style: GoogleFonts.inter(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _BalanceChart extends StatelessWidget {
  final BalanceProjection projection;
  final BalanceProjection? withPurchase;
  final Color color;
  final Color purchaseColor;

  const _BalanceChart({
    required this.projection,
    required this.withPurchase,
    required this.color,
    required this.purchaseColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    List<FlSpot> spots(BalanceProjection p) => [
      for (var i = 0; i < p.points.length; i++)
        FlSpot(i.toDouble(), p.points[i].balancePaise / 100),
    ];
    final main = spots(projection);
    final second = withPurchase == null ? null : spots(withPurchase!);
    final all = [...main, ...?second];
    var minY = all.map((s) => s.y).reduce((a, b) => a < b ? a : b);
    var maxY = all.map((s) => s.y).reduce((a, b) => a > b ? a : b);
    if (minY > 0) minY = 0;
    if (maxY == minY) maxY = minY + 100;
    final pad = (maxY - minY) * 0.08;
    final lowestIndex = (withPurchase ?? projection).points.indexOf(
      (withPurchase ?? projection).lowest,
    );

    return LineChart(
      LineChartData(
        minY: minY - pad,
        maxY: maxY + pad,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: 0,
              color: scheme.outline,
              strokeWidth: 1,
              dashArray: [3, 3],
            ),
          ],
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 48,
              getTitlesWidget: (value, meta) {
                if (value == meta.min || value == meta.max) {
                  return const SizedBox.shrink();
                }
                return Text(
                  CurrencyFormatter.formatCompact((value * 100).round()),
                  style: TextStyle(
                    fontSize: 10,
                    color: scheme.onSurfaceVariant,
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 10,
              getTitlesWidget: (value, meta) {
                final i = value.round();
                if (i < 0 || i >= projection.points.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    DateFormat('d MMM').format(projection.points[i].day),
                    style: TextStyle(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (touched) => [
              for (final t in touched)
                LineTooltipItem(
                  '${DateFormat('d MMM').format(projection.points[t.x.round()].day)}\n${CurrencyFormatter.formatPaise((t.y * 100).round())}',
                  const TextStyle(color: Colors.white, fontSize: 12),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: main,
            color: color,
            barWidth: 2.5,
            isCurved: false,
            dotData: FlDotData(
              show: second == null,
              checkToShowDot: (spot, _) => spot.x.round() == lowestIndex,
            ),
            belowBarData: BarAreaData(
              show: true,
              color: color.withValues(alpha: 0.08),
            ),
          ),
          if (second != null)
            LineChartBarData(
              spots: second,
              color: purchaseColor,
              barWidth: 2.5,
              dashArray: [6, 4],
              dotData: FlDotData(
                show: true,
                checkToShowDot: (spot, _) => spot.x.round() == lowestIndex,
              ),
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  final Color? borderColor;
  const _Card({required this.child, this.borderColor});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Material (not a coloured Container) so the rows' tap ripples show.
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: borderColor ?? scheme.outlineVariant,
          width: borderColor == null ? 1 : 1.5,
        ),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

/// Asks for a rupee amount. Returns it in paise, or -1 when [allowEmpty] and
/// the field was cleared.
class _AmountSheet extends StatefulWidget {
  final String title;
  final String? hint;
  final int? initialPaise;
  final String action;
  final bool allowEmpty;

  const _AmountSheet({
    required this.title,
    required this.action,
    this.hint,
    this.initialPaise,
    this.allowEmpty = false,
  });

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late final _controller = TextEditingController(
    text: widget.initialPaise == null ? '' : '${widget.initialPaise! ~/ 100}',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _controller.text.trim();
    final valid = widget.allowEmpty || (int.tryParse(text) ?? 0) > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          if (widget.hint != null) ...[
            const SizedBox(height: 4),
            Text(widget.hint!, style: GoogleFonts.inter(fontSize: 13)),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              prefixText: '₹ ',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: valid
                ? () {
                    final rupees = int.tryParse(_controller.text.trim());
                    Navigator.pop(context, rupees == null ? -1 : rupees * 100);
                  }
                : null,
            child: Text(widget.action),
          ),
        ],
      ),
    );
  }
}

class _EssentialsSheet extends StatefulWidget {
  final List<String> all;
  final List<String> selected;
  const _EssentialsSheet({required this.all, required this.selected});

  @override
  State<_EssentialsSheet> createState() => _EssentialsSheetState();
}

class _EssentialsSheetState extends State<_EssentialsSheet> {
  late final Set<String> _picked = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Everyday essentials'.tr(),
            style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Your average monthly spending in these categories is set aside in the forecast.'
                .tr(),
            style: GoogleFonts.inter(fontSize: 13),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in widget.all)
                FilterChip(
                  label: Text(name),
                  selected: _picked.contains(name),
                  onSelected: (on) => setState(
                    () => on ? _picked.add(name) : _picked.remove(name),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                onPressed: () => setState(
                  () => _picked
                    ..clear()
                    ..addAll(EssentialCategories.defaults),
                ),
                child: Text('Reset'.tr()),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.pop(context, [
                  for (final name in widget.all)
                    if (_picked.contains(name)) name,
                ]),
                child: Text('Save'.tr()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
