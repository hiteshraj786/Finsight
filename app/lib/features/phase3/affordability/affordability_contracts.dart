/// Affordability decision returned by the affordability engine.
enum AffordabilityVerdict { safe, caution, blocked }

/// Priority level for a wishlist item.
enum WishlistPriority { high, medium, low }

/// Single item inside the balance breakdown or blocking obligations list.
class AffordabilityBreakdownItem {
  final String id;
  final String title;
  final int amountPaise;
  final DateTime? dueDate;
  final bool isBlocking;
  final String? detailNote;

  const AffordabilityBreakdownItem({
    required this.id,
    required this.title,
    required this.amountPaise,
    this.dueDate,
    this.isBlocking = false,
    this.detailNote,
  });
}

/// Complete affordability evaluation for a candidate purchase (`CA-1..6`).
class AffordabilityAssessment {
  final String? itemId;
  final String itemTitle;
  final int itemPricePaise;
  final bool includeTaxNote;
  final int currentBalancePaise;
  final DateTime balanceAsOf;
  final int? manualBalanceOverridePaise;
  final int savingsReservePaise;
  final int upcomingBillsPaise;
  final int splitwiseDuesPaise;

  /// Average essential spending (food, groceries, travel, bills) expected in
  /// the next 30 days, set aside like Splitwise dues.
  final int essentialSpendPaise;
  final List<AffordabilityBreakdownItem> essentialBreakdown;
  final int leftAfterPurchasePaise;
  final AffordabilityVerdict verdict;
  final String reasoning;
  final List<AffordabilityBreakdownItem> billsBreakdown;
  final List<AffordabilityBreakdownItem> splitwiseBreakdown;
  final List<AffordabilityBreakdownItem> blockingObligations;
  final DateTime? targetAlertDate;
  final int? emiMonthlyPaise;
  final DateTime? salaryDate;
  final bool isOffline;

  const AffordabilityAssessment({
    this.itemId,
    required this.itemTitle,
    required this.itemPricePaise,
    this.includeTaxNote = true,
    required this.currentBalancePaise,
    required this.balanceAsOf,
    this.manualBalanceOverridePaise,
    required this.savingsReservePaise,
    required this.upcomingBillsPaise,
    required this.splitwiseDuesPaise,
    this.essentialSpendPaise = 0,
    this.essentialBreakdown = const <AffordabilityBreakdownItem>[],
    required this.leftAfterPurchasePaise,
    required this.verdict,
    required this.reasoning,
    this.billsBreakdown = const <AffordabilityBreakdownItem>[],
    this.splitwiseBreakdown = const <AffordabilityBreakdownItem>[],
    this.blockingObligations = const <AffordabilityBreakdownItem>[],
    this.targetAlertDate,
    this.emiMonthlyPaise,
    this.salaryDate,
    this.isOffline = false,
  });

  int get effectiveBalancePaise =>
      manualBalanceOverridePaise ?? currentBalancePaise;
}

/// Domain model for a tracked wishlist purchase (`WL-1..5`, `AW-1..6`).
class WishlistItem {
  final String id;
  final String title;
  final int pricePaise;
  final WishlistPriority priority;
  final DateTime targetDate;
  final bool alertWhenAffordable;
  final bool isPurchased;
  final String? notes;

  const WishlistItem({
    required this.id,
    required this.title,
    required this.pricePaise,
    this.priority = WishlistPriority.medium,
    required this.targetDate,
    this.alertWhenAffordable = true,
    this.isPurchased = false,
    this.notes,
  });

  WishlistItem copyWith({
    String? id,
    String? title,
    int? pricePaise,
    WishlistPriority? priority,
    DateTime? targetDate,
    bool? alertWhenAffordable,
    bool? isPurchased,
    String? notes,
  }) {
    return WishlistItem(
      id: id ?? this.id,
      title: title ?? this.title,
      pricePaise: pricePaise ?? this.pricePaise,
      priority: priority ?? this.priority,
      targetDate: targetDate ?? this.targetDate,
      alertWhenAffordable: alertWhenAffordable ?? this.alertWhenAffordable,
      isPurchased: isPurchased ?? this.isPurchased,
      notes: notes ?? this.notes,
    );
  }
}

/// Snapshot pairing active wishlist entries with current safe headroom.
class WishlistSnapshot {
  final int safeHeadroomPaise;
  final DateTime asOf;
  final bool isOffline;
  final List<WishlistItem> items;

  const WishlistSnapshot({
    required this.safeHeadroomPaise,
    required this.asOf,
    this.isOffline = false,
    this.items = const <WishlistItem>[],
  });
}

/// Contract for computing affordability & updating reserve/balance overrides (`BLOCKED-P3-6`).
abstract class AffordabilityRepository {
  Future<AffordabilityAssessment> evaluate({
    String? itemId,
    String? itemTitle,
    int? itemPricePaise,
  });

  Future<void> updateSavingsReserve(int savingsReservePaise);

  Future<void> setManualBalanceOverride(int? overrideBalancePaise);
}

/// Contract for loading & mutating wishlist items (`BLOCKED-P3-6`).
abstract class WishlistRepository {
  Future<WishlistSnapshot> loadSnapshot();
  Future<void> saveItem(WishlistItem item);
  Future<void> markPurchased(String id);
  Future<void> deleteItem(String id);
}

/// Empty production default until the Phase 3 affordability engine (`BLOCKED-P3-6`) exists.
class DefaultAffordabilityRepository implements AffordabilityRepository {
  @override
  Future<AffordabilityAssessment> evaluate({
    String? itemId,
    String? itemTitle,
    int? itemPricePaise,
  }) async {
    final price = itemPricePaise ?? 0;
    return AffordabilityAssessment(
      itemId: itemId,
      itemTitle: itemTitle ?? 'Select an item to evaluate',
      itemPricePaise: price,
      currentBalancePaise: 0,
      balanceAsOf: DateTime.now(),
      savingsReservePaise: 0,
      upcomingBillsPaise: 0,
      splitwiseDuesPaise: 0,
      leftAfterPurchasePaise: -price,
      verdict: price == 0
          ? AffordabilityVerdict.safe
          : AffordabilityVerdict.blocked,
      reasoning:
          'Connect accounts or enter a balance override to compute affordability.',
    );
  }

  @override
  Future<void> setManualBalanceOverride(int? overrideBalancePaise) async {
    throw UnsupportedError('Balance override persistence is not configured yet.');
  }

  @override
  Future<void> updateSavingsReserve(int savingsReservePaise) async {
    throw UnsupportedError('Savings reserve persistence is not configured yet.');
  }
}

/// Empty production default until the Phase 3 wishlist store (`BLOCKED-P3-6`) exists.
class DefaultWishlistRepository implements WishlistRepository {
  @override
  Future<WishlistSnapshot> loadSnapshot() async {
    return WishlistSnapshot(
      safeHeadroomPaise: 0,
      asOf: DateTime.now(),
      items: const <WishlistItem>[],
    );
  }

  @override
  Future<void> deleteItem(String id) async {
    throw UnsupportedError('Wishlist persistence is not configured yet.');
  }

  @override
  Future<void> markPurchased(String id) async {
    throw UnsupportedError('Wishlist persistence is not configured yet.');
  }

  @override
  Future<void> saveItem(WishlistItem item) async {
    throw UnsupportedError('Wishlist persistence is not configured yet.');
  }
}
