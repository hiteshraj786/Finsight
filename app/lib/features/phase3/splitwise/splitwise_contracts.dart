/// Lifecycle states for the Splitwise OAuth flow (`CS-6`).
enum SplitwiseOAuthPhase {
  idle,
  openingBrowser,
  waitingForCallback,
  cancelledOrDenied,
  networkError,
  tokenExchangeFailed,
  connected,
}

/// Deduplication / cross-source match confidence (`SX-4`).
enum MatchBadgeType { autoMatched, needsReview, manuallyLinked }

/// Expense split calculation strategy (`SX-SMS-3`).
enum SplitMode { equal, exact, percentage }

/// Group expense filter options (`GD-1`).
enum SplitwiseGroupFilter { all, matchedOnly, needsReview }

/// Settlement payment rail (`SB-4`).
enum SettlementPayMethod { upi, cashOrManual }

class SplitwiseProfile {
  final String displayName;
  final String email;
  final bool isConnected;

  const SplitwiseProfile({
    required this.displayName,
    required this.email,
    required this.isConnected,
  });
}

class SplitwiseSyncState {
  final bool isSyncing;
  final DateTime? lastSyncedAt;
  final String? errorMessage;
  final bool isOffline;

  const SplitwiseSyncState({
    this.isSyncing = false,
    this.lastSyncedAt,
    this.errorMessage,
    this.isOffline = false,
  });

  SplitwiseSyncState copyWith({
    bool? isSyncing,
    DateTime? lastSyncedAt,
    String? errorMessage,
    bool? isOffline,
  }) {
    return SplitwiseSyncState(
      isSyncing: isSyncing ?? this.isSyncing,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      errorMessage: errorMessage,
      isOffline: isOffline ?? this.isOffline,
    );
  }
}

class SplitwiseSettingsState {
  final SplitwiseProfile profile;
  final SplitwiseSyncState sync;
  final bool autoSyncEnabled;
  final int promptSmsThresholdPaise;
  final bool preventDoubleCounting;
  final bool settleUpRemindersEnabled;
  final bool remindWhenIOwe;
  final bool remindWhenOwed;
  final int reminderLeadDays;

  const SplitwiseSettingsState({
    required this.profile,
    required this.sync,
    this.autoSyncEnabled = true,
    this.promptSmsThresholdPaise = 50000,
    this.preventDoubleCounting = true,
    this.settleUpRemindersEnabled = true,
    this.remindWhenIOwe = true,
    this.remindWhenOwed = true,
    this.reminderLeadDays = 2,
  });

  SplitwiseSettingsState copyWith({
    SplitwiseProfile? profile,
    SplitwiseSyncState? sync,
    bool? autoSyncEnabled,
    int? promptSmsThresholdPaise,
    bool? preventDoubleCounting,
    bool? settleUpRemindersEnabled,
    bool? remindWhenIOwe,
    bool? remindWhenOwed,
    int? reminderLeadDays,
  }) {
    return SplitwiseSettingsState(
      profile: profile ?? this.profile,
      sync: sync ?? this.sync,
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      promptSmsThresholdPaise:
          promptSmsThresholdPaise ?? this.promptSmsThresholdPaise,
      preventDoubleCounting:
          preventDoubleCounting ?? this.preventDoubleCounting,
      settleUpRemindersEnabled:
          settleUpRemindersEnabled ?? this.settleUpRemindersEnabled,
      remindWhenIOwe: remindWhenIOwe ?? this.remindWhenIOwe,
      remindWhenOwed: remindWhenOwed ?? this.remindWhenOwed,
      reminderLeadDays: reminderLeadDays ?? this.reminderLeadDays,
    );
  }
}

class SplitwiseGroup {
  final String id;
  final String name;
  final int memberCount;

  /// Positive if owed back to you; negative if you owe the group.
  final int netBalancePaise;
  final DateTime? nextDueDate;

  const SplitwiseGroup({
    required this.id,
    required this.name,
    required this.memberCount,
    required this.netBalancePaise,
    this.nextDueDate,
  });
}

class SplitwiseFriendBalance {
  final String id;
  final String name;
  final String subtitle;

  /// Positive = friend owes you; negative = you owe friend.
  final int netBalancePaise;
  final String? upiId;
  final bool canNudge;

  const SplitwiseFriendBalance({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.netBalancePaise,
    this.upiId,
    this.canNudge = true,
  });
}

class SplitwiseMatchedRecord {
  final String id;
  final String title;
  final String smsSummary;
  final int smsTotalPaise;
  final int countedSharePaise;
  final DateTime occurredAt;
  final MatchBadgeType badgeType;
  final String? linkedSmsId;

  const SplitwiseMatchedRecord({
    required this.id,
    required this.title,
    required this.smsSummary,
    required this.smsTotalPaise,
    required this.countedSharePaise,
    required this.occurredAt,
    required this.badgeType,
    this.linkedSmsId,
  });
}

class UnlinkedSmsCandidate {
  final String smsId;
  final String merchant;
  final int amountPaise;
  final DateTime occurredAt;

  const UnlinkedSmsCandidate({
    required this.smsId,
    required this.merchant,
    required this.amountPaise,
    required this.occurredAt,
  });
}

class SplitwiseGroupExpense {
  final String id;
  final String title;
  final String paidByName;
  final int totalPaise;
  final int yourSharePaise;
  final DateTime occurredAt;
  final MatchBadgeType? matchBadge;

  const SplitwiseGroupExpense({
    required this.id,
    required this.title,
    required this.paidByName,
    required this.totalPaise,
    required this.yourSharePaise,
    required this.occurredAt,
    this.matchBadge,
  });
}

class SplitwiseGroupMemberDue {
  final String memberId;
  final String memberName;
  final int amountYouOwePaise;
  final String? upiId;

  const SplitwiseGroupMemberDue({
    required this.memberId,
    required this.memberName,
    required this.amountYouOwePaise,
    this.upiId,
  });
}

class SplitwiseGroupDetail {
  final SplitwiseGroup group;
  final DateTime? dueDate;
  final List<SplitwiseGroupExpense> expenses;
  final List<SplitwiseGroupMemberDue> payablesToMembers;
  final SplitwiseSyncState sync;

  const SplitwiseGroupDetail({
    required this.group,
    this.dueDate,
    this.expenses = const <SplitwiseGroupExpense>[],
    this.payablesToMembers = const <SplitwiseGroupMemberDue>[],
    this.sync = const SplitwiseSyncState(),
  });
}

class SplitwiseHubSnapshot {
  final SplitwiseProfile profile;
  final SplitwiseSyncState sync;
  final int netBalancePaise;
  final int doubleCountedAvoidedPaise;
  final List<SplitwiseGroup> groups;
  final List<SplitwiseFriendBalance> friends;
  final List<SplitwiseMatchedRecord> matchedRecords;
  final List<UnlinkedSmsCandidate> unlinkedSmsCandidates;

  const SplitwiseHubSnapshot({
    required this.profile,
    required this.sync,
    required this.netBalancePaise,
    required this.doubleCountedAvoidedPaise,
    this.groups = const <SplitwiseGroup>[],
    this.friends = const <SplitwiseFriendBalance>[],
    this.matchedRecords = const <SplitwiseMatchedRecord>[],
    this.unlinkedSmsCandidates = const <UnlinkedSmsCandidate>[],
  });
}

class SplitMemberShare {
  final String memberId;
  final String name;
  final bool included;
  final int exactPaise;
  final double percentage;

  const SplitMemberShare({
    required this.memberId,
    required this.name,
    this.included = true,
    this.exactPaise = 0,
    this.percentage = 0,
  });

  SplitMemberShare copyWith({
    bool? included,
    int? exactPaise,
    double? percentage,
  }) {
    return SplitMemberShare(
      memberId: memberId,
      name: name,
      included: included ?? this.included,
      exactPaise: exactPaise ?? this.exactPaise,
      percentage: percentage ?? this.percentage,
    );
  }
}

class SplitSmsDraft {
  final String? smsId;
  final String description;
  final String category;
  final DateTime occurredAt;
  final int totalPaise;
  final String? groupId;
  final List<SplitwiseGroup> availableGroups;
  final String paidByMemberId;
  final SplitMode mode;
  final List<SplitMemberShare> members;

  const SplitSmsDraft({
    this.smsId,
    required this.description,
    required this.category,
    required this.occurredAt,
    required this.totalPaise,
    this.groupId,
    this.availableGroups = const <SplitwiseGroup>[],
    required this.paidByMemberId,
    this.mode = SplitMode.equal,
    this.members = const <SplitMemberShare>[],
  });
}

class SettlementCounterparty {
  final String id;
  final String name;
  final String? upiId;
  final int amountYouOwePaise;
  final List<String> groupNames;

  const SettlementCounterparty({
    required this.id,
    required this.name,
    this.upiId,
    required this.amountYouOwePaise,
    this.groupNames = const <String>[],
  });
}

class SettlementContext {
  final SettlementCounterparty counterparty;
  final int currentCashBalancePaise;
  final int projectedSafeHeadroomPaise;

  /// True when the owed balance is already subtracted inside [projectedSafeHeadroomPaise].
  final bool dueAlreadyDeductedFromHeadroom;
  final DateTime asOf;
  final bool isOffline;
  final List<UnlinkedSmsCandidate> linkableSms;

  const SettlementContext({
    required this.counterparty,
    required this.currentCashBalancePaise,
    required this.projectedSafeHeadroomPaise,
    this.dueAlreadyDeductedFromHeadroom = true,
    required this.asOf,
    this.isOffline = false,
    this.linkableSms = const <UnlinkedSmsCandidate>[],
  });
}

class SettlementRequest {
  final String counterpartyId;
  final int amountPaise;
  final SettlementPayMethod method;
  final String? upiId;
  final String? linkedSmsId;

  const SettlementRequest({
    required this.counterpartyId,
    required this.amountPaise,
    required this.method,
    this.upiId,
    this.linkedSmsId,
  });
}

/// Splitwise OAuth controller (`BLOCKED-P3-1`).
abstract class SplitwiseAuthController {
  SplitwiseOAuthPhase get initialPhase;
  Stream<SplitwiseOAuthPhase> connect();
  Future<void> cancel();
}

/// Splitwise two-way sync, settings & reminder repository (`BLOCKED-P3-2`).
abstract class SplitwiseRepository {
  Future<SplitwiseHubSnapshot> loadHub();
  Future<SplitwiseSyncState> syncNow();
  Future<SplitwiseSettingsState> loadSettings();
  Future<void> saveSettings(SplitwiseSettingsState settings);
  Future<void> disconnect();
  Future<SplitwiseGroupDetail> loadGroupDetail(String groupId);
  Future<void> updateGroupDueDate(String groupId, DateTime dueDate);
  Future<void> sendNudge(String friendId);
  Future<void> pushSplitExpense(SplitSmsDraft draft);
}

/// Cross-source SMS <-> Splitwise deduplication matcher (`BLOCKED-P3-3`).
abstract class SplitwiseDedupRepository {
  Future<void> confirmMatch(String matchId);
  Future<void> unlinkMatch(String matchId);
  Future<void> linkSmsToExpense({
    required String recordId,
    required String smsId,
  });
}

/// UPI settlement intent + return verification controller (`BLOCKED-P3-4`).
abstract class SettlementController {
  Future<SettlementContext> loadSettlement({String? counterpartyId});
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
  });
  Future<void> markSettled(SettlementRequest request);
}

class DefaultSplitwiseAuthController implements SplitwiseAuthController {
  @override
  SplitwiseOAuthPhase get initialPhase => SplitwiseOAuthPhase.idle;

  @override
  Stream<SplitwiseOAuthPhase> connect() async* {
    yield SplitwiseOAuthPhase.openingBrowser;
    yield SplitwiseOAuthPhase.networkError;
  }

  @override
  Future<void> cancel() async {}
}

class DefaultSplitwiseRepository implements SplitwiseRepository {
  @override
  Future<void> disconnect() async {
    throw UnsupportedError('Splitwise account store is not configured yet.');
  }

  @override
  Future<SplitwiseGroupDetail> loadGroupDetail(String groupId) async {
    throw UnsupportedError('Splitwise group details are not configured yet.');
  }

  @override
  Future<SplitwiseHubSnapshot> loadHub() async {
    return const SplitwiseHubSnapshot(
      profile: SplitwiseProfile(
        displayName: 'Not connected',
        email: '',
        isConnected: false,
      ),
      sync: SplitwiseSyncState(),
      netBalancePaise: 0,
      doubleCountedAvoidedPaise: 0,
    );
  }

  @override
  Future<SplitwiseSettingsState> loadSettings() async {
    return const SplitwiseSettingsState(
      profile: SplitwiseProfile(
        displayName: 'Not connected',
        email: '',
        isConnected: false,
      ),
      sync: SplitwiseSyncState(),
    );
  }

  @override
  Future<void> pushSplitExpense(SplitSmsDraft draft) async {
    throw UnsupportedError('Splitwise push API is not configured yet.');
  }

  @override
  Future<void> saveSettings(SplitwiseSettingsState settings) async {
    throw UnsupportedError('Splitwise settings persistence is not configured yet.');
  }

  @override
  Future<void> sendNudge(String friendId) async {
    throw UnsupportedError('Splitwise nudge action is not configured yet.');
  }

  @override
  Future<SplitwiseSyncState> syncNow() async {
    throw UnsupportedError('Splitwise two-way sync is not configured yet.');
  }

  @override
  Future<void> updateGroupDueDate(String groupId, DateTime dueDate) async {
    throw UnsupportedError('Group due date persistence is not configured yet.');
  }
}

class DefaultSplitwiseDedupRepository implements SplitwiseDedupRepository {
  @override
  Future<void> confirmMatch(String matchId) async {
    throw UnsupportedError('Dedup confirmation is not configured yet.');
  }

  @override
  Future<void> linkSmsToExpense({
    required String recordId,
    required String smsId,
  }) async {
    throw UnsupportedError('Manual SMS linking is not configured yet.');
  }

  @override
  Future<void> unlinkMatch(String matchId) async {
    throw UnsupportedError('Dedup unlink is not configured yet.');
  }
}

class DefaultSettlementController implements SettlementController {
  @override
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
  }) async {
    throw UnsupportedError('UPI intent launcher is not configured yet.');
  }

  @override
  Future<SettlementContext> loadSettlement({String? counterpartyId}) async {
    return SettlementContext(
      counterparty: SettlementCounterparty(
        id: counterpartyId ?? 'none',
        name: 'No counterparty selected',
        amountYouOwePaise: 0,
      ),
      currentCashBalancePaise: 0,
      projectedSafeHeadroomPaise: 0,
      asOf: DateTime.now(),
    );
  }

  @override
  Future<void> markSettled(SettlementRequest request) async {
    throw UnsupportedError('Settlement recording is not configured yet.');
  }
}
