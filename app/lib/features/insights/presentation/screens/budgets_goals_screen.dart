import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/services/language_service.dart';
import '../../../phase3/affordability/affordability_contracts.dart';
import '../../../phase3/data/phase3_repository_provider.dart';
import '../../data/insights_repository.dart';
import '../../data/insights_repository_provider.dart';
import '../../domain/category_colors.dart';
import '../../domain/currency_formatter.dart';
import '../../domain/models.dart';
import '../widgets/progress_target_card.dart';
import 'budget_form_screen.dart';
import 'cash_flow_screen.dart';

/// Budgets, savings goals and wishlist in one place, all drawn with the same
/// [ProgressTargetCard].
class BudgetsGoalsScreen extends StatefulWidget {
  /// 0 = Spending limits, 1 = Saving targets.
  final int initialTab;
  final InsightsRepository? repository;
  final WishlistRepository? wishlistRepository;

  const BudgetsGoalsScreen({
    super.key,
    this.initialTab = 0,
    this.repository,
    this.wishlistRepository,
  });

  @override
  State<BudgetsGoalsScreen> createState() => _BudgetsGoalsScreenState();
}

class _BudgetsGoalsScreenState extends State<BudgetsGoalsScreen> {
  late final InsightsRepository _repo =
      widget.repository ?? InsightsRepositoryProvider.current;
  late final WishlistRepository _wishlist =
      widget.wishlistRepository ?? Phase3RepositoryProvider.wishlist;

  bool _loading = true;
  List<BudgetEvaluation> _budgets = [];
  List<SavingsGoalEvaluation> _goals = [];
  WishlistSnapshot? _wishlistSnapshot;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait<Object?>([
      _repo.getBudgetEvaluations(),
      _repo.getSavingsGoalEvaluations(),
      _wishlist.loadSnapshot().then<WishlistSnapshot?>(
        (s) => s,
        onError: (_) => null,
      ),
    ]);
    if (!mounted) return;
    setState(() {
      _budgets = results[0] as List<BudgetEvaluation>;
      _goals = results[1] as List<SavingsGoalEvaluation>;
      _wishlistSnapshot = results[2] as WishlistSnapshot?;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab.clamp(0, 1),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text(
              'Budgets & goals'.tr(),
              style: GoogleFonts.inter(fontWeight: FontWeight.w700),
            ),
            centerTitle: true,
            bottom: TabBar(
              labelStyle: GoogleFonts.inter(fontWeight: FontWeight.w700),
              tabs: [
                Tab(text: 'Spending limits'.tr()),
                Tab(text: 'Saving targets'.tr()),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => DefaultTabController.of(context).index == 0
                ? _addBudget()
                : _addTarget(),
            icon: const Icon(Icons.add_rounded),
            label: Text('Add'.tr()),
          ),
          body: _loading
              ? Center(child: CircularProgressIndicator(color: scheme.primary))
              : TabBarView(
                  children: [_buildLimits(context), _buildTargets(context)],
                ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------- Spending limits

  Widget _buildLimits(BuildContext context) {
    final now = DateTime.now();
    final daysLeft = DateTime(
      now.year,
      now.month + 1,
    ).difference(DateTime(now.year, now.month, now.day)).inDays;
    final limit = _budgets.fold<int>(
      0,
      (s, b) => s + b.budget.limitAmountPaise,
    );
    final used = _budgets.fold<int>(0, (s, b) => s + b.actualPaise);
    final left = limit - used;
    final needsAttention = [
      for (final b in _budgets)
        if (b.status != BudgetStatus.onTrack) b,
    ];
    final onTrack = [
      for (final b in _budgets)
        if (b.status == BudgetStatus.onTrack) b,
    ];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          if (_budgets.isNotEmpty)
            _SummaryCard(
              title: left >= 0
                  ? '${CurrencyFormatter.formatPaise(left)} ${'left this month'.tr()}'
                  : '${CurrencyFormatter.formatPaise(-left)} ${'over budget'.tr()}',
              subtitle: left > 0 && daysLeft > 0
                  ? '${'Safe to spend'.tr()} ${CurrencyFormatter.formatPaise(left ~/ daysLeft)}/${'day'.tr()} · $daysLeft ${'days left'.tr()}'
                  : '${CurrencyFormatter.formatPaise(used)} ${'of'.tr()} ${CurrencyFormatter.formatPaise(limit)} ${'used'.tr()}',
              progress: limit == 0 ? 0 : used / limit,
            ),
          if (_budgets.isEmpty)
            _EmptyHint(
              icon: Icons.account_balance_wallet_outlined,
              text:
                  'No spending limits yet. Tap Add to set a monthly budget for a category.'
                      .tr(),
            ),
          if (needsAttention.isNotEmpty) ...[
            _SectionTitle('Needs attention'.tr()),
            for (final b in needsAttention) _budgetCard(b),
          ],
          if (onTrack.isNotEmpty) ...[
            _SectionTitle('On track'.tr()),
            for (final b in onTrack) _budgetCard(b),
          ],
        ],
      ),
    );
  }

  Widget _budgetCard(BudgetEvaluation b) {
    final over = b.actualPaise - b.budget.limitAmountPaise;
    final footnote = switch (b.status) {
      BudgetStatus.over =>
        '${'Over by'.tr()} ${CurrencyFormatter.formatPaise(over)}',
      BudgetStatus.nearLimit =>
        '${'Near limit'.tr()} · ${'safe to spend'.tr()} ${CurrencyFormatter.formatPaise(b.safeDailySpendPaise)}/${'day'.tr()}',
      BudgetStatus.onTrack =>
        '${'Safe to spend'.tr()} ${CurrencyFormatter.formatPaise(b.safeDailySpendPaise)}/${'day'.tr()}',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ProgressTargetCard(
        icon: CategoryColors.iconForCategory(b.budget.categoryId),
        color: CategoryColors.forCategory(b.budget.categoryId),
        title: b.budget.categoryId,
        badge: b.status == BudgetStatus.over
            ? 'Over'.tr()
            : b.status == BudgetStatus.nearLimit
            ? 'Near limit'.tr()
            : null,
        badgeColor: b.status == BudgetStatus.over
            ? ProgressTargetCard.overColor
            : const Color(0xFFFCAC12),
        amountLine:
            '${CurrencyFormatter.formatPaise(b.actualPaise)} ${'of'.tr()} ${CurrencyFormatter.formatPaise(b.budget.limitAmountPaise)}',
        progress: b.budget.limitAmountPaise == 0
            ? 0
            : b.actualPaise / b.budget.limitAmountPaise,
        footnote: footnote,
        onTap: () => _editBudget(b.budget),
      ),
    );
  }

  Future<void> _addBudget() => _editBudget(null);

  Future<void> _editBudget(Budget? budget) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BudgetFormScreen(budget: budget)),
    );
    if (saved == true) await _load();
  }

  // ----------------------------------------------------------- Saving targets

  Widget _buildTargets(BuildContext context) {
    final wishlist = [
      for (final item in _wishlistSnapshot?.items ?? const <WishlistItem>[])
        if (!item.isPurchased) item,
    ];
    final headroom = _wishlistSnapshot?.safeHeadroomPaise ?? 0;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          if (_goals.isEmpty && wishlist.isEmpty)
            _EmptyHint(
              icon: Icons.savings_outlined,
              text:
                  'No saving targets yet. Tap Add to save towards something, or to track an item you want to buy.'
                      .tr(),
            ),
          if (_goals.isNotEmpty) ...[
            _SectionTitle('Savings goals'.tr()),
            for (final g in _goals) _goalCard(g),
          ],
          if (wishlist.isNotEmpty) ...[
            _SectionTitle('Wishlist'.tr()),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '${'Progress is your safe headroom'.tr()} (${CurrencyFormatter.formatPaise(headroom)}) ${'against the price.'.tr()}',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final item in wishlist) _wishCard(item, headroom),
          ],
        ],
      ),
    );
  }

  Widget _goalCard(SavingsGoalEvaluation e) {
    final g = e.goal;
    final left = (g.targetAmountPaise - g.savedAmountPaise).clamp(0, 1 << 62);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ProgressTargetCard(
        icon: Icons.savings_rounded,
        color: const Color(0xFF00A86B),
        title: g.name,
        badge: 'Goal'.tr(),
        badgeColor: const Color(0xFF00A86B),
        amountLine:
            '${CurrencyFormatter.formatPaise(g.savedAmountPaise)} ${'of'.tr()} ${CurrencyFormatter.formatPaise(g.targetAmountPaise)}',
        progress: g.targetAmountPaise == 0
            ? 0
            : g.savedAmountPaise / g.targetAmountPaise,
        footnote: left == 0
            ? 'Goal reached'.tr()
            : '${'Save'.tr()} ${CurrencyFormatter.formatPaise(e.neededPerMonthPaise)}/${'month'.tr()} ${'until'.tr()} ${DateFormat('MMM yyyy').format(g.targetDate)}${e.onTrack ? '' : ' · ${'behind'.tr()}'}',
        onTap: () => _addMoney(g),
        trailing: Icon(
          Icons.add_circle_outline_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _wishCard(WishlistItem item, int headroom) {
    final affordable = headroom >= item.pricePaise;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ProgressTargetCard(
        icon: Icons.shopping_bag_outlined,
        color: const Color(0xFF7F3DFF),
        title: item.title,
        badge: 'Wishlist'.tr(),
        badgeColor: const Color(0xFF7F3DFF),
        amountLine:
            '${CurrencyFormatter.formatPaise(headroom.clamp(0, item.pricePaise))} ${'of'.tr()} ${CurrencyFormatter.formatPaise(item.pricePaise)}',
        progress: item.pricePaise == 0
            ? 0
            : headroom.clamp(0, item.pricePaise) / item.pricePaise,
        footnote: affordable
            ? 'You can afford this now'.tr()
            : '${CurrencyFormatter.formatPaise(item.pricePaise - headroom.clamp(0, item.pricePaise))} ${'to go'.tr()}${item.alertWhenAffordable ? ' · ${'alert on'.tr()}' : ''}',
        onTap: () => _wishActions(item),
      ),
    );
  }

  Future<void> _addTarget() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.savings_outlined),
              title: Text('Savings goal'.tr()),
              subtitle: Text('Put money aside for something'.tr()),
              onTap: () => Navigator.pop(context, 'goal'),
            ),
            ListTile(
              leading: const Icon(Icons.shopping_bag_outlined),
              title: Text('Wishlist item'.tr()),
              subtitle: Text('Get told when you can afford it'.tr()),
              onTap: () => Navigator.pop(context, 'wish'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || kind == null) return;
    if (kind == 'wish') {
      await Navigator.pushNamed(context, AppRoutes.phase3AddWishlist);
      await _load();
      return;
    }
    final result = await showModalBottomSheet<(String, int, DateTime)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _NewGoalSheet(),
    );
    if (result == null) return;
    final now = DateTime.now();
    await _repo.addGoal(
      SavingsGoal(
        name: result.$1,
        targetAmountPaise: result.$2,
        savedAmountPaise: 0,
        targetDate: result.$3,
        createdAt: now,
      ),
    );
    await _load();
  }

  Future<void> _addMoney(SavingsGoal goal) async {
    if (goal.id == null) return;
    final amount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AmountSheet(
        title: '${'Add money to'.tr()} ${goal.name}',
        action: 'Add'.tr(),
      ),
    );
    if (amount == null || amount <= 0) return;
    await _repo.addMoneyToGoal(goal.id!, amount);
    await _load();
  }

  Future<void> _wishActions(WishlistItem item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.show_chart_rounded),
              title: Text('Can I afford this?'.tr()),
              onTap: () => Navigator.pop(context, 'afford'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text('Edit'.tr()),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.check_circle_outline_rounded),
              title: Text('Mark as bought'.tr()),
              onTap: () => Navigator.pop(context, 'bought'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text('Delete'.tr()),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'afford':
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CashFlowScreen(
              initialPurchasePaise: item.pricePaise,
              initialPurchaseTitle: item.title,
            ),
          ),
        );
      case 'edit':
        await Navigator.pushNamed(
          context,
          AppRoutes.phase3AddWishlist,
          arguments: item,
        );
      case 'bought':
        await _wishlist.markPurchased(item.id);
      case 'delete':
        await _wishlist.deleteItem(item.id);
    }
    await _load();
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final double progress;
  const _SummaryCard({
    required this.title,
    required this.subtitle,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: scheme.onPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: scheme.onPrimary.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress.clamp(0, 1).toDouble(),
              minHeight: 8,
              backgroundColor: scheme.onPrimary.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation(scheme.onPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 16, 2, 10),
    child: Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  const _EmptyHint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
      child: Column(
        children: [
          Icon(icon, size: 44, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for a rupee amount and returns it in paise.
class _AmountSheet extends StatefulWidget {
  final String title;
  final String action;
  const _AmountSheet({required this.title, required this.action});

  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              final rupees = int.tryParse(_controller.text) ?? 0;
              Navigator.pop(context, rupees * 100);
            },
            child: Text(widget.action),
          ),
        ],
      ),
    );
  }
}

class _NewGoalSheet extends StatefulWidget {
  const _NewGoalSheet();

  @override
  State<_NewGoalSheet> createState() => _NewGoalSheetState();
}

class _NewGoalSheetState extends State<_NewGoalSheet> {
  final _name = TextEditingController();
  final _amount = TextEditingController();
  DateTime _date = DateTime(DateTime.now().year, DateTime.now().month + 6, 1);

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        _name.text.trim().isNotEmpty && (int.tryParse(_amount.text) ?? 0) > 0;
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
            'New savings goal'.tr(),
            style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Name'.tr(),
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Target amount'.tr(),
              prefixText: '₹ ',
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(
              '${'Target date'.tr()}: ${DateFormat('d MMM yyyy').format(_date)}',
            ),
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: now,
                lastDate: DateTime(now.year + 30),
              );
              if (picked != null) setState(() => _date = picked);
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: valid
                ? () => Navigator.pop(context, (
                    _name.text.trim(),
                    int.parse(_amount.text) * 100,
                    _date,
                  ))
                : null,
            child: Text('Create goal'.tr()),
          ),
        ],
      ),
    );
  }
}
