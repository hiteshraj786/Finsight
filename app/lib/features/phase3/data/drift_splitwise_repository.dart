import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_routes.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/finance_data_service.dart';
import '../../../core/services/profile_service.dart';
import '../../sms/data/database.dart';
import '../../sms/models/transaction_status.dart';
import '../../sms/models/transaction_type.dart';
import '../core/phase3_formatters.dart';
import '../splitwise/splitwise_contracts.dart';
import 'phase3_cashflow_engine.dart';
import 'phase3_native_channel.dart';

/// Secure key-value store abstraction for Splitwise OAuth/API tokens.
abstract class SplitwiseTokenStore {
  Future<String?> readToken();
  Future<void> writeToken(String token);
  Future<void> deleteToken();
}

class SecureSplitwiseTokenStore implements SplitwiseTokenStore {
  static const _tokenKey = 'finsight_splitwise_api_token_v1';
  static const _storage = FlutterSecureStorage();

  const SecureSplitwiseTokenStore();

  @override
  Future<String?> readToken() async {
    try {
      return await _storage.read(key: _tokenKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeToken(String token) async {
    try {
      await _storage.write(key: _tokenKey, value: token);
    } catch (_) {}
  }

  @override
  Future<void> deleteToken() async {
    try {
      await _storage.delete(key: _tokenKey);
    } catch (_) {}
  }
}

/// Optional local workspace management extension supported by [DriftSplitwiseRepository]
/// without breaking the core [SplitwiseRepository] test contract.
abstract class SplitwiseLocalManagement {
  Future<SplitwiseGroup> createGroup({
    required String name,
    required List<({String name, String? upiId})> members,
    DateTime? nextDueDate,
  });

  Future<SplitwiseFriendBalance> addFriend({
    required String name,
    String subtitle = '',
    String? upiId,
    String? groupId,
  });

  Future<List<SplitMemberShare>> loadGroupMembers(String groupId);

  Future<SplitwiseProfile> connectLocalWorkspace({
    String? displayName,
    String? email,
  });

  Future<SplitwiseProfile> connectWithApiKey(String apiKey);
}

/// SQLite-backed implementation of [SplitwiseRepository],
/// [SplitwiseDedupRepository], and [SplitwiseLocalManagement] with optional
/// live Splitwise REST API v3.0 synchronization.
class DriftSplitwiseRepository
    implements
        SplitwiseRepository,
        SplitwiseDedupRepository,
        SplitwiseLocalManagement {
  final AppDatabase _db;
  final Phase3AppStateStore _stateStore;
  final SplitwiseTokenStore _tokenStore;
  final Future<void> Function(String text)? _shareCallback;
  final HttpClient Function()? _httpClientFactory;
  final Clock _clock;
  int _idSequence = 0;

  String _nextId(String prefix, int nowMs) =>
      '${prefix}_${nowMs}_${_idSequence++}';

  DriftSplitwiseRepository({
    AppDatabase? database,
    SplitwiseTokenStore? tokenStore,
    Future<void> Function(String text)? shareCallback,
    HttpClient Function()? httpClientFactory,
    Clock clock = DateTime.now,
  }) : _db = database ?? AppDatabase.instance,
       _tokenStore = tokenStore ?? const SecureSplitwiseTokenStore(),
       _shareCallback = shareCallback,
       _httpClientFactory = httpClientFactory,
       _clock = clock,
       _stateStore = Phase3AppStateStore(
         database ?? AppDatabase.instance,
         clock: clock,
       );

  static const String _envSplitwiseApiKey = String.fromEnvironment(
    'SPLITWISE_API_KEY',
  );

  @override
  Future<SplitwiseProfile> connectLocalWorkspace({
    String? displayName,
    String? email,
  }) async {
    String? resolvedName = displayName?.trim();
    String? resolvedEmail = email?.trim();

    if (resolvedName == null || resolvedName.isEmpty) {
      try {
        final profile = await ProfileService.load();
        resolvedName = profile.name.trim();
        resolvedEmail ??= profile.email.trim();
      } catch (_) {}
    }
    if (resolvedName == null || resolvedName.isEmpty) {
      final user = AuthService.currentUser;
      final metaName = user?.userMetadata?['full_name'];
      if (metaName is String && metaName.trim().isNotEmpty) {
        resolvedName = metaName.trim();
      }
      resolvedEmail ??= user?.email?.trim() ?? '';
    }

    final finalName =
        (resolvedName == null || resolvedName.isEmpty)
            ? 'FinSight Split Workspace'
            : resolvedName;
    final finalEmail = resolvedEmail ?? '';

    await _stateStore.setString(Phase3AppStateKeys.splitwiseConnected, 'true');
    await _stateStore.setString(
      Phase3AppStateKeys.splitwiseProfileName,
      finalName,
    );
    await _stateStore.setString(
      Phase3AppStateKeys.splitwiseProfileEmail,
      finalEmail,
    );
    await _stateStore.setInt(
      Phase3AppStateKeys.splitwiseLastSyncedAt,
      _clock().toUtc().millisecondsSinceEpoch,
    );
    FinanceDataService.changes.value++;

    return SplitwiseProfile(
      displayName: finalName,
      email: finalEmail,
      isConnected: true,
    );
  }

  @override
  Future<SplitwiseProfile> connectWithApiKey(String apiKey) async {
    final cleanKey = apiKey.trim();
    if (cleanKey.isEmpty) {
      throw ArgumentError('Enter a valid Splitwise API key.');
    }

    final userJson = await _apiGet('/api/v3.0/get_current_user', cleanKey);
    final userObj = userJson['user'];
    if (userObj is! Map) {
      throw const FormatException('Invalid response from Splitwise API.');
    }
    final first = (userObj['first_name'] as String?)?.trim() ?? '';
    final last = (userObj['last_name'] as String?)?.trim() ?? '';
    final fullName = '$first $last'.trim().isEmpty
        ? 'Splitwise User'
        : '$first $last'.trim();
    final email = (userObj['email'] as String?)?.trim() ?? '';

    await _tokenStore.writeToken(cleanKey);
    await _stateStore.setString(Phase3AppStateKeys.splitwiseConnected, 'true');
    await _stateStore.setString(
      Phase3AppStateKeys.splitwiseProfileName,
      fullName,
    );
    await _stateStore.setString(Phase3AppStateKeys.splitwiseProfileEmail, email);
    await syncNow();

    return SplitwiseProfile(
      displayName: fullName,
      email: email,
      isConnected: true,
    );
  }

  @override
  Future<SplitwiseGroup> createGroup({
    required String name,
    required List<({String name, String? upiId})> members,
    DateTime? nextDueDate,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 80) {
      throw ArgumentError.value(
        name,
        'name',
        'Group name must be 1 to 80 characters.',
      );
    }

    final now = _clock();
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    final groupId = _nextId('grp', nowMs);

    final cleanMembers = members
        .where((m) => m.name.trim().isNotEmpty)
        .toList();

    await _db.transaction(() async {
      await _db.customStatement(
        '''INSERT INTO splitwise_groups (
             id, name, member_count, next_due_date, created_at, updated_at
           ) VALUES (?, ?, ?, ?, ?, ?)''',
        <Object?>[
          groupId,
          cleanName,
          1 + cleanMembers.length,
          nextDueDate?.toUtc().millisecondsSinceEpoch,
          nowMs,
          nowMs,
        ],
      );

      for (var i = 0; i < cleanMembers.length; i++) {
        final m = cleanMembers[i];
        final fid = _nextId('fr', nowMs);
        await _db.customStatement(
          '''INSERT INTO splitwise_friends (
               id, group_id, name, subtitle, net_balance_paise,
               upi_id, can_nudge, updated_at
             ) VALUES (?, ?, ?, ?, 0, ?, 1, ?)''',
          <Object?>[
            fid,
            groupId,
            m.name.trim(),
            cleanName,
            m.upiId?.trim().isEmpty ?? true ? null : m.upiId!.trim(),
            nowMs,
          ],
        );
      }
    });
    FinanceDataService.changes.value++;

    return SplitwiseGroup(
      id: groupId,
      name: cleanName,
      memberCount: 1 + cleanMembers.length,
      netBalancePaise: 0,
      nextDueDate: nextDueDate,
    );
  }

  @override
  Future<SplitwiseFriendBalance> addFriend({
    required String name,
    String subtitle = '',
    String? upiId,
    String? groupId,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty || cleanName.length > 80) {
      throw ArgumentError.value(
        name,
        'name',
        'Friend name must be 1 to 80 characters.',
      );
    }
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final fid = _nextId('fr', nowMs);
    final cleanUpi =
        (upiId != null && upiId.trim().isNotEmpty) ? upiId.trim() : null;

    await _db.transaction(() async {
      await _db.customStatement(
        '''INSERT INTO splitwise_friends (
             id, group_id, name, subtitle, net_balance_paise,
             upi_id, can_nudge, updated_at
           ) VALUES (?, ?, ?, ?, 0, ?, 1, ?)''',
        <Object?>[
          fid,
          groupId,
          cleanName,
          subtitle.trim(),
          cleanUpi,
          nowMs,
        ],
      );
      if (groupId != null && groupId.isNotEmpty) {
        await _db.customStatement(
          'UPDATE splitwise_groups SET member_count = member_count + 1, updated_at = ? WHERE id = ?',
          <Object?>[nowMs, groupId],
        );
      }
    });
    FinanceDataService.changes.value++;

    return SplitwiseFriendBalance(
      id: fid,
      name: cleanName,
      subtitle: subtitle.trim(),
      netBalancePaise: 0,
      upiId: cleanUpi,
    );
  }

  @override
  Future<List<SplitMemberShare>> loadGroupMembers(String groupId) async {
    final rows = await _db
        .customSelect(
          'SELECT id, name FROM splitwise_friends WHERE group_id = ? ORDER BY name ASC',
          variables: <Variable>[Variable.withString(groupId)],
        )
        .get();
    return <SplitMemberShare>[
      const SplitMemberShare(memberId: 'you', name: 'You'),
      for (final row in rows)
        SplitMemberShare(
          memberId: row.read<String>('id'),
          name: row.read<String>('name'),
        ),
    ];
  }

  @override
  Future<SplitwiseHubSnapshot> loadHub() async {
    final settings = await loadSettings();
    if (settings.preventDoubleCounting) {
      await _reconcileSmsMatches();
    }

    final groupRows = await _db
        .customSelect('SELECT * FROM splitwise_groups ORDER BY updated_at DESC')
        .get();
    final friendRows = await _db
        .customSelect('SELECT * FROM splitwise_friends ORDER BY name ASC')
        .get();
    final expenseRows = await _db
        .customSelect('SELECT * FROM splitwise_expenses ORDER BY occurred_at DESC')
        .get();
    final txRows = await _db.select(_db.transactions).get();

    final txById = <String, Transaction>{
      for (final tx in txRows) tx.id.toString(): tx,
    };

    final groupNet = <String, int>{};
    final friends = <SplitwiseFriendBalance>[];
    var totalNetBalance = 0;

    for (final row in friendRows) {
      final net = row.read<int>('net_balance_paise');
      final gid = row.data['group_id'] as String?;
      if (gid != null) {
        groupNet[gid] = (groupNet[gid] ?? 0) + net;
      }
      totalNetBalance += net;
      friends.add(
        SplitwiseFriendBalance(
          id: row.read<String>('id'),
          name: row.read<String>('name'),
          subtitle: row.read<String>('subtitle'),
          netBalancePaise: net,
          upiId: row.data['upi_id'] as String?,
          canNudge: row.read<int>('can_nudge') != 0,
        ),
      );
    }

    final groups = groupRows.map((row) {
      final gid = row.read<String>('id');
      final rawDue = row.data['next_due_date'];
      return SplitwiseGroup(
        id: gid,
        name: row.read<String>('name'),
        memberCount: row.read<int>('member_count'),
        netBalancePaise: groupNet[gid] ?? 0,
        nextDueDate:
            rawDue == null ? null : Phase3CashflowCalculator.readDate(rawDue),
      );
    }).toList();

    final matchedRecords = <SplitwiseMatchedRecord>[];
    final linkedSmsIds = <String>{};
    var doubleCountedAvoided = 0;

    for (final row in expenseRows) {
      final linkedSmsId = row.data['linked_sms_id'] as String?;
      if (linkedSmsId != null && linkedSmsId.isNotEmpty) {
        linkedSmsIds.add(linkedSmsId);
      }
      final rawBadge = row.data['match_badge'] as String?;
      final badge = _badgeFromString(rawBadge);
      final totalPaise = row.read<int>('total_paise');
      final yourSharePaise = row.read<int>('your_share_paise');
      if (linkedSmsId != null &&
          settings.preventDoubleCounting &&
          (badge == MatchBadgeType.autoMatched ||
              badge == MatchBadgeType.manuallyLinked)) {
        doubleCountedAvoided += math.max(0, totalPaise - yourSharePaise);
      }
      if (badge != null || linkedSmsId != null) {
        final tx = linkedSmsId != null ? txById[linkedSmsId] : null;
        final smsTotal = tx?.amountPaise ?? totalPaise;
        final smsSummary = tx != null
            ? '${tx.party} · ${MoneyFormatter.format(tx.amountPaise)}'
            : 'Splitwise expense · ${row.read<String>('paid_by_name')}';
        matchedRecords.add(
          SplitwiseMatchedRecord(
            id: row.read<String>('id'),
            title: row.read<String>('title'),
            smsSummary: smsSummary,
            smsTotalPaise: smsTotal,
            countedSharePaise: yourSharePaise,
            occurredAt: Phase3CashflowCalculator.readDate(
              row.data['occurred_at'],
            ),
            badgeType: badge ?? MatchBadgeType.needsReview,
            linkedSmsId: linkedSmsId,
          ),
        );
      }
    }

    final settlementLinked = await _db
        .customSelect(
          'SELECT linked_sms_id FROM splitwise_settlements WHERE linked_sms_id IS NOT NULL',
        )
        .get();
    for (final s in settlementLinked) {
      final smsId = s.data['linked_sms_id'] as String?;
      if (smsId != null && smsId.isNotEmpty) linkedSmsIds.add(smsId);
    }

    final unlinkedCandidates = txRows
        .where(
          (tx) =>
              tx.status == TransactionStatus.confirmed.name &&
              tx.type == TransactionType.debit.name &&
              tx.amountPaise >= settings.promptSmsThresholdPaise &&
              !linkedSmsIds.contains(tx.id.toString()),
        )
        .take(25)
        .map(
          (tx) => UnlinkedSmsCandidate(
            smsId: tx.id.toString(),
            merchant: tx.party.isEmpty ? 'Bank Debit' : tx.party,
            amountPaise: tx.amountPaise,
            occurredAt: tx.date.toLocal(),
          ),
        )
        .toList();

    return SplitwiseHubSnapshot(
      profile: settings.profile,
      sync: settings.sync,
      netBalancePaise: totalNetBalance,
      doubleCountedAvoidedPaise: doubleCountedAvoided,
      groups: groups,
      friends: friends,
      matchedRecords: matchedRecords,
      unlinkedSmsCandidates: unlinkedCandidates,
    );
  }

  @override
  Future<SplitwiseSyncState> syncNow() async {
    final token = (await _tokenStore.readToken())?.trim() ??
        (_envSplitwiseApiKey.trim().isNotEmpty
            ? _envSplitwiseApiKey.trim()
            : null);

    if (token != null && token.isNotEmpty) {
      try {
        await _syncFromRemoteApi(token);
      } catch (e) {
        return SplitwiseSyncState(
          isSyncing: false,
          lastSyncedAt: await _lastSyncedAt(),
          errorMessage: 'Splitwise sync issue: $e',
        );
      }
    }

    await _reconcileSmsMatches();
    final now = _clock();
    await _stateStore.setInt(
      Phase3AppStateKeys.splitwiseLastSyncedAt,
      now.toUtc().millisecondsSinceEpoch,
    );
    FinanceDataService.changes.value++;
    return SplitwiseSyncState(isSyncing: false, lastSyncedAt: now);
  }

  @override
  Future<SplitwiseSettingsState> loadSettings() async {
    final connected =
        (await _stateStore.getString(Phase3AppStateKeys.splitwiseConnected)) ==
            'true';
    final name =
        (await _stateStore.getString(Phase3AppStateKeys.splitwiseProfileName))
                ?.trim() ??
            '';
    final email =
        (await _stateStore.getString(Phase3AppStateKeys.splitwiseProfileEmail))
                ?.trim() ??
            '';
    final lastSyncedAt = await _lastSyncedAt();
    final rawJson =
        await _stateStore.getString(Phase3AppStateKeys.splitwiseSettingsJson);

    Map<String, dynamic> decoded = const <String, dynamic>{};
    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        final obj = jsonDecode(rawJson);
        if (obj is Map) decoded = Map<String, dynamic>.from(obj);
      } catch (_) {}
    }

    return SplitwiseSettingsState(
      profile: SplitwiseProfile(
        displayName:
            connected ? (name.isEmpty ? 'Splitwise Workspace' : name) : 'Not connected',
        email: email,
        isConnected: connected,
      ),
      sync: SplitwiseSyncState(lastSyncedAt: lastSyncedAt),
      autoSyncEnabled: decoded['autoSyncEnabled'] as bool? ?? true,
      promptSmsThresholdPaise:
          (decoded['promptSmsThresholdPaise'] as num?)?.toInt() ?? 50000,
      preventDoubleCounting:
          decoded['preventDoubleCounting'] as bool? ?? true,
      settleUpRemindersEnabled:
          decoded['settleUpRemindersEnabled'] as bool? ?? true,
      remindWhenIOwe: decoded['remindWhenIOwe'] as bool? ?? true,
      remindWhenOwed: decoded['remindWhenOwed'] as bool? ?? true,
      reminderLeadDays:
          ((decoded['reminderLeadDays'] as num?)?.toInt() ?? 2).clamp(1, 30),
    );
  }

  @override
  Future<void> saveSettings(SplitwiseSettingsState settings) async {
    final encoded = jsonEncode(<String, dynamic>{
      'autoSyncEnabled': settings.autoSyncEnabled,
      'promptSmsThresholdPaise': settings.promptSmsThresholdPaise.clamp(
        0,
        100000000,
      ),
      'preventDoubleCounting': settings.preventDoubleCounting,
      'settleUpRemindersEnabled': settings.settleUpRemindersEnabled,
      'remindWhenIOwe': settings.remindWhenIOwe,
      'remindWhenOwed': settings.remindWhenOwed,
      'reminderLeadDays': settings.reminderLeadDays.clamp(1, 30),
    });
    await _stateStore.setString(
      Phase3AppStateKeys.splitwiseSettingsJson,
      encoded,
    );
  }

  @override
  Future<void> disconnect() async {
    await _tokenStore.deleteToken();
    await _stateStore.setString(Phase3AppStateKeys.splitwiseConnected, 'false');
    FinanceDataService.changes.value++;
  }

  @override
  Future<SplitwiseGroupDetail> loadGroupDetail(String groupId) async {
    final groupRows = await _db
        .customSelect(
          'SELECT * FROM splitwise_groups WHERE id = ? LIMIT 1',
          variables: <Variable>[Variable.withString(groupId)],
        )
        .get();
    if (groupRows.isEmpty) {
      throw StateError('Splitwise group "$groupId" not found.');
    }
    final gRow = groupRows.first;
    final rawDue = gRow.data['next_due_date'];
    final dueDate =
        rawDue == null ? null : Phase3CashflowCalculator.readDate(rawDue);

    final friendRows = await _db
        .customSelect(
          'SELECT * FROM splitwise_friends WHERE group_id = ? ORDER BY name ASC',
          variables: <Variable>[Variable.withString(groupId)],
        )
        .get();
    var groupNet = 0;
    final payables = <SplitwiseGroupMemberDue>[];
    for (final f in friendRows) {
      final net = f.read<int>('net_balance_paise');
      groupNet += net;
      if (net < 0) {
        payables.add(
          SplitwiseGroupMemberDue(
            memberId: f.read<String>('id'),
            memberName: f.read<String>('name'),
            amountYouOwePaise: -net,
            upiId: f.data['upi_id'] as String?,
          ),
        );
      }
    }

    final expenseRows = await _db
        .customSelect(
          'SELECT * FROM splitwise_expenses WHERE group_id = ? ORDER BY occurred_at DESC',
          variables: <Variable>[Variable.withString(groupId)],
        )
        .get();
    final expenses = expenseRows.map((row) {
      return SplitwiseGroupExpense(
        id: row.read<String>('id'),
        title: row.read<String>('title'),
        paidByName: row.read<String>('paid_by_name'),
        totalPaise: row.read<int>('total_paise'),
        yourSharePaise: row.read<int>('your_share_paise'),
        occurredAt: Phase3CashflowCalculator.readDate(row.data['occurred_at']),
        matchBadge: _badgeFromString(row.data['match_badge'] as String?),
      );
    }).toList();

    return SplitwiseGroupDetail(
      group: SplitwiseGroup(
        id: groupId,
        name: gRow.read<String>('name'),
        memberCount: gRow.read<int>('member_count'),
        netBalancePaise: groupNet,
        nextDueDate: dueDate,
      ),
      dueDate: dueDate,
      expenses: expenses,
      payablesToMembers: payables,
      sync: SplitwiseSyncState(lastSyncedAt: await _lastSyncedAt()),
    );
  }

  @override
  Future<void> updateGroupDueDate(String groupId, DateTime dueDate) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db.customStatement(
      'UPDATE splitwise_groups SET next_due_date = ?, updated_at = ? WHERE id = ?',
      <Object?>[dueDate.toUtc().millisecondsSinceEpoch, nowMs, groupId],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> sendNudge(String friendId) async {
    final rows = await _db
        .customSelect(
          'SELECT name, net_balance_paise FROM splitwise_friends WHERE id = ? LIMIT 1',
          variables: <Variable>[Variable.withString(friendId)],
        )
        .get();
    if (rows.isEmpty) {
      throw StateError('Friend record not found.');
    }
    final name = rows.first.read<String>('name');
    final balance = rows.first.read<int>('net_balance_paise');
    final amountText = MoneyFormatter.format(balance.abs());
    final msg =
        'Hi $name, quick reminder from FinSight: $amountText is pending on our Splitwise split. Thanks!';

    if (_shareCallback != null) {
      await _shareCallback(msg);
    } else {
      try {
        await Share.share(msg);
      } catch (_) {
        // Ignore headless share platform unavailability.
      }
    }
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    await _db.customStatement(
      'UPDATE splitwise_friends SET last_nudged_at = ?, updated_at = ? WHERE id = ?',
      <Object?>[nowMs, nowMs, friendId],
    );
  }

  @override
  Future<void> pushSplitExpense(SplitSmsDraft draft) async {
    final desc = draft.description.trim();
    if (desc.isEmpty) {
      throw ArgumentError('Enter an expense description.');
    }
    if (draft.totalPaise <= 0) {
      throw ArgumentError('Expense amount must exceed ₹0.');
    }
    final groupId = draft.groupId?.trim();
    if (groupId == null || groupId.isEmpty) {
      throw ArgumentError('Select a Splitwise group first.');
    }
    final included = draft.members.where((m) => m.included).toList();
    if (included.isEmpty) {
      throw ArgumentError('Include at least one member in the split.');
    }

    final shares = _computeMemberShares(
      totalPaise: draft.totalPaise,
      mode: draft.mode,
      included: included,
    );
    final yourSharePaise = shares['you'] ?? 0;

    final payerMember = draft.members
        .where((m) => m.memberId == draft.paidByMemberId)
        .firstOrNull;
    final paidByName =
        payerMember?.name ?? (draft.paidByMemberId == 'you' ? 'You' : 'Member');

    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final expenseId = _nextId('sw_exp', nowMs);
    final badge = draft.smsId != null && draft.smsId!.isNotEmpty
        ? MatchBadgeType.autoMatched.name
        : null;

    await _db.transaction(() async {
      await _db.customStatement(
        '''INSERT INTO splitwise_expenses (
             id, group_id, title, category, paid_by_id, paid_by_name,
             total_paise, your_share_paise, occurred_at, linked_sms_id,
             match_badge, member_shares_json, created_at
           ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''',
        <Object?>[
          expenseId,
          groupId,
          desc,
          draft.category.trim().isEmpty ? 'Shared Expense' : draft.category.trim(),
          draft.paidByMemberId,
          paidByName,
          draft.totalPaise,
          yourSharePaise,
          draft.occurredAt.toUtc().millisecondsSinceEpoch,
          draft.smsId,
          badge,
          jsonEncode(shares),
          nowMs,
        ],
      );

      // Update friend balances atomically
      if (draft.paidByMemberId == 'you') {
        for (final member in included) {
          if (member.memberId == 'you') continue;
          final friendShare = shares[member.memberId] ?? 0;
          if (friendShare == 0) continue;
          await _adjustFriendBalance(
            friendId: member.memberId,
            friendName: member.name,
            groupId: groupId,
            deltaPaise: friendShare,
            nowMs: nowMs,
          );
        }
      } else {
        // Another friend paid the total; you owe that friend your share.
        if (yourSharePaise > 0) {
          await _adjustFriendBalance(
            friendId: draft.paidByMemberId,
            friendName: paidByName,
            groupId: groupId,
            deltaPaise: -yourSharePaise,
            nowMs: nowMs,
          );
        }
      }

      // Mark workspace connected if pushing from an SMS debit directly.
      await _stateStore.setString(
        Phase3AppStateKeys.splitwiseConnected,
        'true',
      );
      await _db.customStatement(
        'UPDATE splitwise_groups SET updated_at = ? WHERE id = ?',
        <Object?>[nowMs, groupId],
      );
    });

    final token = (await _tokenStore.readToken())?.trim();
    if (token != null && token.isNotEmpty) {
      try {
        await _apiPost(
          '/api/v3.0/create_expense',
          token,
          <String, dynamic>{
            'cost': (draft.totalPaise / 100.0).toStringAsFixed(2),
            'description': desc,
            'split_equally': draft.mode == SplitMode.equal,
            if (int.tryParse(groupId) != null) 'group_id': int.parse(groupId),
          },
        );
      } catch (_) {
        // Local split is saved; remote sync can retry cleanly.
      }
    }

    FinanceDataService.changes.value++;
  }

  @override
  Future<void> confirmMatch(String matchId) async {
    await _db.customStatement(
      'UPDATE splitwise_expenses SET match_badge = ? WHERE id = ?',
      <Object?>[MatchBadgeType.autoMatched.name, matchId],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> unlinkMatch(String matchId) async {
    await _db.customStatement(
      'UPDATE splitwise_expenses SET linked_sms_id = NULL, match_badge = NULL WHERE id = ?',
      <Object?>[matchId],
    );
    FinanceDataService.changes.value++;
  }

  @override
  Future<void> linkSmsToExpense({
    required String recordId,
    required String smsId,
  }) async {
    await _db.customStatement(
      'UPDATE splitwise_expenses SET linked_sms_id = ?, match_badge = ? WHERE id = ?',
      <Object?>[smsId, MatchBadgeType.manuallyLinked.name, recordId],
    );
    FinanceDataService.changes.value++;
  }

  Map<String, int> _computeMemberShares({
    required int totalPaise,
    required SplitMode mode,
    required List<SplitMemberShare> included,
  }) {
    final result = <String, int>{};
    switch (mode) {
      case SplitMode.equal:
        final count = included.length;
        final base = totalPaise ~/ count;
        final rem = totalPaise % count;
        for (var i = 0; i < count; i++) {
          result[included[i].memberId] = i < rem ? base + 1 : base;
        }
      case SplitMode.exact:
        final sum = included.fold<int>(0, (s, m) => s + m.exactPaise);
        if (sum != totalPaise) {
          throw ArgumentError('Exact shares must sum to total amount.');
        }
        for (final m in included) {
          result[m.memberId] = m.exactPaise;
        }
      case SplitMode.percentage:
        final pctSum = included.fold<double>(0, (s, m) => s + m.percentage);
        if ((pctSum - 100.0).abs() > 0.1) {
          throw ArgumentError('Percentage shares must total 100%.');
        }
        var allocated = 0;
        for (var i = 0; i < included.length; i++) {
          final m = included[i];
          if (i == included.length - 1) {
            result[m.memberId] = math.max(0, totalPaise - allocated);
          } else {
            final share = ((totalPaise * m.percentage) / 100.0).round();
            result[m.memberId] = share;
            allocated += share;
          }
        }
    }
    return result;
  }

  Future<void> _adjustFriendBalance({
    required String friendId,
    required String friendName,
    required String groupId,
    required int deltaPaise,
    required int nowMs,
  }) async {
    final existing = await _db
        .customSelect(
          'SELECT id, net_balance_paise FROM splitwise_friends WHERE id = ? LIMIT 1',
          variables: <Variable>[Variable.withString(friendId)],
        )
        .get();
    if (existing.isEmpty) {
      await _db.customStatement(
        '''INSERT INTO splitwise_friends (
             id, group_id, name, subtitle, net_balance_paise,
             upi_id, can_nudge, updated_at
           ) VALUES (?, ?, ?, '', ?, NULL, 1, ?)''',
        <Object?>[friendId, groupId, friendName, deltaPaise, nowMs],
      );
    } else {
      final current = existing.first.read<int>('net_balance_paise');
      await _db.customStatement(
        'UPDATE splitwise_friends SET net_balance_paise = ?, updated_at = ? WHERE id = ?',
        <Object?>[current + deltaPaise, nowMs, friendId],
      );
    }
  }

  Future<void> _reconcileSmsMatches() async {
    final expRows = await _db
        .customSelect(
          'SELECT id, total_paise, occurred_at FROM splitwise_expenses WHERE linked_sms_id IS NULL',
        )
        .get();
    if (expRows.isEmpty) return;

    final linkedRows = await _db
        .customSelect(
          'SELECT linked_sms_id FROM splitwise_expenses WHERE linked_sms_id IS NOT NULL',
        )
        .get();
    final usedSmsIds = <String>{
      for (final r in linkedRows)
        if (r.data['linked_sms_id'] is String)
          r.data['linked_sms_id'] as String,
    };

    final debits =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.status.equals(TransactionStatus.confirmed.name) &
                  t.type.equals(TransactionType.debit.name),
            ))
            .get();

    for (final exp in expRows) {
      final expId = exp.read<String>('id');
      final totalPaise = exp.read<int>('total_paise');
      final occurred = Phase3CashflowCalculator.readDate(exp.data['occurred_at']);

      Transaction? exactMatch;
      Transaction? looseMatch;

      for (final tx in debits) {
        final smsId = tx.id.toString();
        if (usedSmsIds.contains(smsId)) continue;
        final hoursDiff =
            tx.date.toLocal().difference(occurred).inHours.abs();
        final amtDiff = (tx.amountPaise - totalPaise).abs();
        if (amtDiff <= 100 && hoursDiff <= 48) {
          exactMatch = tx;
          break;
        }
        if (looseMatch == null &&
            amtDiff <= (totalPaise * 0.05).round() + 100 &&
            hoursDiff <= 72) {
          looseMatch = tx;
        }
      }

      final chosen = exactMatch ?? looseMatch;
      if (chosen != null) {
        final chosenId = chosen.id.toString();
        usedSmsIds.add(chosenId);
        final badge = exactMatch != null
            ? MatchBadgeType.autoMatched.name
            : MatchBadgeType.needsReview.name;
        await _db.customStatement(
          'UPDATE splitwise_expenses SET linked_sms_id = ?, match_badge = ? WHERE id = ?',
          <Object?>[chosenId, badge, expId],
        );
      }
    }
  }

  Future<void> _syncFromRemoteApi(String token) async {
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final groupsRes = await _apiGet('/api/v3.0/get_groups', token);
    final friendsRes = await _apiGet('/api/v3.0/get_friends', token);
    final expensesRes = await _apiGet('/api/v3.0/get_expenses?limit=50', token);

    await _db.transaction(() async {
      final groupsList = groupsRes['groups'];
      if (groupsList is List) {
        for (final raw in groupsList) {
          if (raw is! Map) continue;
          final gid = raw['id']?.toString();
          final gname = raw['name']?.toString().trim() ?? '';
          if (gid == null || gname.isEmpty) continue;
          final members = raw['members'] is List ? (raw['members'] as List) : const [];
          await _db.customStatement(
            '''INSERT INTO splitwise_groups (id, name, member_count, next_due_date, created_at, updated_at)
               VALUES (?, ?, ?, NULL, ?, ?)
               ON CONFLICT(id) DO UPDATE SET name = excluded.name, member_count = excluded.member_count, updated_at = excluded.updated_at''',
            <Object?>[gid, gname, math.max(1, members.length), nowMs, nowMs],
          );
        }
      }

      final friendsList = friendsRes['friends'];
      if (friendsList is List) {
        for (final raw in friendsList) {
          if (raw is! Map) continue;
          final fid = raw['id']?.toString();
          if (fid == null) continue;
          final first = raw['first_name']?.toString().trim() ?? '';
          final last = raw['last_name']?.toString().trim() ?? '';
          final name = '$first $last'.trim();
          if (name.isEmpty) continue;
          var netPaise = 0;
          final balances = raw['balance'];
          if (balances is List && balances.isNotEmpty && balances.first is Map) {
            final amtStr = (balances.first as Map)['amount']?.toString() ?? '0';
            netPaise = ((double.tryParse(amtStr) ?? 0.0) * 100).round();
          }
          await _db.customStatement(
            '''INSERT INTO splitwise_friends (id, group_id, name, subtitle, net_balance_paise, upi_id, can_nudge, updated_at)
               VALUES (?, NULL, ?, '', ?, NULL, 1, ?)
               ON CONFLICT(id) DO UPDATE SET name = excluded.name, net_balance_paise = excluded.net_balance_paise, updated_at = excluded.updated_at''',
            <Object?>[fid, name, netPaise, nowMs],
          );
        }
      }

      final expList = expensesRes['expenses'];
      if (expList is List) {
        for (final raw in expList) {
          if (raw is! Map || raw['deleted_at'] != null) continue;
          final eid = raw['id']?.toString();
          final gid = raw['group_id']?.toString() ?? 'default';
          final desc = raw['description']?.toString().trim() ?? 'Expense';
          final cost = ((double.tryParse(raw['cost']?.toString() ?? '0') ?? 0) * 100).round();
          if (eid == null || cost <= 0) continue;
          final occurred = DateTime.tryParse(raw['date']?.toString() ?? '') ?? _clock();
          await _db.customStatement(
            '''INSERT OR IGNORE INTO splitwise_expenses (
                 id, group_id, title, category, paid_by_id, paid_by_name,
                 total_paise, your_share_paise, occurred_at, linked_sms_id,
                 match_badge, member_shares_json, created_at
               ) VALUES (?, ?, ?, 'Shared Expense', 'remote', 'Group member', ?, ?, ?, NULL, NULL, '[]', ?)''',
            <Object?>[
              eid,
              gid,
              desc,
              cost,
              cost ~/ 2,
              occurred.toUtc().millisecondsSinceEpoch,
              nowMs,
            ],
          );
        }
      }
    });
  }

  Future<Map<String, dynamic>> _apiGet(String path, String token) async {
    final client = _httpClientFactory?.call() ?? HttpClient();
    try {
      final req = await client.getUrl(Uri.parse('https://secure.splitwise.com$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final res = await req.close().timeout(const Duration(seconds: 12));
      final body = await utf8.decoder.bind(res).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Splitwise returned HTTP ${res.statusCode}');
      }
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) return parsed;
      if (parsed is Map) return Map<String, dynamic>.from(parsed);
      return const <String, dynamic>{};
    } finally {
      client.close();
    }
  }

  Future<void> _apiPost(
    String path,
    String token,
    Map<String, dynamic> payload,
  ) async {
    final client = _httpClientFactory?.call() ?? HttpClient();
    try {
      final req = await client.postUrl(Uri.parse('https://secure.splitwise.com$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));
      await req.close().timeout(const Duration(seconds: 12));
    } finally {
      client.close();
    }
  }

  Future<DateTime?> _lastSyncedAt() async {
    final ms = await _stateStore.getInt(Phase3AppStateKeys.splitwiseLastSyncedAt);
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }

  static MatchBadgeType? _badgeFromString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in MatchBadgeType.values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}

/// Live Splitwise connection controller connecting the user's real FinSight
/// local Splitwise workspace (and Splitwise REST API if a key is provided).
class LiveSplitwiseAuthController implements SplitwiseAuthController {
  final DriftSplitwiseRepository _repository;
  final SplitwiseTokenStore _tokenStore;
  bool _cancelled = false;

  LiveSplitwiseAuthController({
    required DriftSplitwiseRepository repository,
    SplitwiseTokenStore? tokenStore,
  }) : _repository = repository,
       _tokenStore = tokenStore ?? const SecureSplitwiseTokenStore();

  @override
  SplitwiseOAuthPhase get initialPhase => SplitwiseOAuthPhase.idle;

  @override
  Stream<SplitwiseOAuthPhase> connect() async* {
    _cancelled = false;
    yield SplitwiseOAuthPhase.openingBrowser;
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (_cancelled) {
      yield SplitwiseOAuthPhase.cancelledOrDenied;
      return;
    }

    yield SplitwiseOAuthPhase.waitingForCallback;
    try {
      const envKey = String.fromEnvironment('SPLITWISE_API_KEY');
      final storedKey = await _tokenStore.readToken();
      final candidateKey =
          envKey.trim().isNotEmpty ? envKey.trim() : storedKey?.trim();
      if (candidateKey != null && candidateKey.isNotEmpty) {
        await _repository.connectWithApiKey(candidateKey);
      } else {
        await _repository.connectLocalWorkspace();
      }
      if (_cancelled) {
        yield SplitwiseOAuthPhase.cancelledOrDenied;
        return;
      }
      yield SplitwiseOAuthPhase.connected;
    } on SocketException {
      yield SplitwiseOAuthPhase.networkError;
    } on HttpException {
      yield SplitwiseOAuthPhase.tokenExchangeFailed;
    } on FormatException {
      yield SplitwiseOAuthPhase.tokenExchangeFailed;
    } catch (_) {
      yield SplitwiseOAuthPhase.networkError;
    }
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
  }

  Future<void> connectUsingApiKey(String apiKey) async {
    await _repository.connectWithApiKey(apiKey);
  }
}

/// SQLite + Android native UPI intent settlement controller.
class DriftSettlementController implements SettlementController {
  final AppDatabase _db;
  final Phase3CashflowCalculator _calculator;
  final Phase3NativeBridge _nativeBridge;
  final Clock _clock;

  DriftSettlementController({
    AppDatabase? database,
    Future<List<FinanceAccount>> Function()? accountsLoader,
    Phase3NativeBridge? nativeBridge,
    Clock clock = DateTime.now,
  }) : _db = database ?? AppDatabase.instance,
       _nativeBridge = nativeBridge ?? MethodChannelPhase3NativeBridge.instance,
       _clock = clock,
       _calculator = Phase3CashflowCalculator(
         db: database ?? AppDatabase.instance,
         accountsLoader: accountsLoader,
         clock: clock,
       );

  @override
  Future<SettlementContext> loadSettlement({String? counterpartyId}) async {
    final cashflow = await _calculator.compute();

    final rows = counterpartyId != null && counterpartyId.isNotEmpty
        ? await _db
              .customSelect(
                'SELECT * FROM splitwise_friends WHERE id = ? LIMIT 1',
                variables: <Variable>[Variable.withString(counterpartyId)],
              )
              .get()
        : await _db
              .customSelect(
                'SELECT * FROM splitwise_friends WHERE net_balance_paise < 0 ORDER BY net_balance_paise ASC LIMIT 1',
              )
              .get();

    late final SettlementCounterparty counterparty;
    if (rows.isEmpty) {
      counterparty = SettlementCounterparty(
        id: counterpartyId ?? 'none',
        name: 'No pending Splitwise due',
        amountYouOwePaise: 0,
      );
    } else {
      final f = rows.first;
      final net = f.read<int>('net_balance_paise');
      final gid = f.data['group_id'] as String?;
      var groupNames = const <String>[];
      if (gid != null) {
        final gRows = await _db
            .customSelect(
              'SELECT name FROM splitwise_groups WHERE id = ? LIMIT 1',
              variables: <Variable>[Variable.withString(gid)],
            )
            .get();
        if (gRows.isNotEmpty) {
          groupNames = <String>[gRows.first.read<String>('name')];
        }
      }
      counterparty = SettlementCounterparty(
        id: f.read<String>('id'),
        name: f.read<String>('name'),
        upiId: f.data['upi_id'] as String?,
        amountYouOwePaise: net < 0 ? -net : 0,
        groupNames: groupNames,
      );
    }

    // Load recent unlinked confirmed debit SMS so the user can link an already-paid transfer.
    final linkedExp = await _db
        .customSelect(
          'SELECT linked_sms_id FROM splitwise_expenses WHERE linked_sms_id IS NOT NULL',
        )
        .get();
    final linkedSet = await _db
        .customSelect(
          'SELECT linked_sms_id FROM splitwise_settlements WHERE linked_sms_id IS NOT NULL',
        )
        .get();
    final usedSms = <String>{
      for (final r in [...linkedExp, ...linkedSet])
        if (r.data['linked_sms_id'] is String)
          r.data['linked_sms_id'] as String,
    };

    final debits =
        await (_db.select(_db.transactions)
              ..where(
                (t) =>
                    t.status.equals(TransactionStatus.confirmed.name) &
                    t.type.equals(TransactionType.debit.name),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.date)]))
            .get();

    final linkableSms = debits
        .where((tx) => !usedSms.contains(tx.id.toString()))
        .take(10)
        .map(
          (tx) => UnlinkedSmsCandidate(
            smsId: tx.id.toString(),
            merchant: tx.party.isEmpty ? 'Bank Transfer' : tx.party,
            amountPaise: tx.amountPaise,
            occurredAt: tx.date.toLocal(),
          ),
        )
        .toList();

    return SettlementContext(
      counterparty: counterparty,
      currentCashBalancePaise: cashflow.effectiveBalancePaise,
      projectedSafeHeadroomPaise: cashflow.safeHeadroomPaise,
      dueAlreadyDeductedFromHeadroom: true,
      asOf: cashflow.balanceAsOf,
      linkableSms: linkableSms,
    );
  }

  @override
  Future<bool> launchUpiIntent({
    required String upiId,
    required int amountPaise,
    required String payeeName,
  }) {
    return _nativeBridge.launchUpiIntent(
      upiId: upiId,
      amountPaise: amountPaise,
      payeeName: payeeName,
      note: 'FinSight Splitwise Settlement (${AppRoutes.phase3Splitwise})',
    );
  }

  @override
  Future<void> markSettled(SettlementRequest request) async {
    if (request.amountPaise <= 0) {
      throw ArgumentError('Settlement amount must exceed ₹0.');
    }

    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final settlementId = 'settle_${nowMs}_${request.counterpartyId.hashCode.abs()}';

    await _db.transaction(() async {
      final rows = await _db
          .customSelect(
            'SELECT name, net_balance_paise, upi_id FROM splitwise_friends WHERE id = ? LIMIT 1',
            variables: <Variable>[Variable.withString(request.counterpartyId)],
          )
          .get();
      if (rows.isEmpty) {
        throw StateError('Counterparty not found for settlement.');
      }

      final f = rows.first;
      final name = f.read<String>('name');
      final currentNet = f.read<int>('net_balance_paise');
      final nextNet =
          currentNet < 0 ? math.min(0, currentNet + request.amountPaise) : currentNet;
      final savedUpi = request.upiId?.trim().isNotEmpty == true
          ? request.upiId!.trim()
          : (f.data['upi_id'] as String?);

      await _db.customStatement(
        '''INSERT INTO splitwise_settlements (
             id, counterparty_id, counterparty_name, amount_paise,
             method, upi_id, linked_sms_id, settled_at
           ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
        <Object?>[
          settlementId,
          request.counterpartyId,
          name,
          request.amountPaise,
          request.method.name,
          savedUpi,
          request.linkedSmsId,
          nowMs,
        ],
      );

      await _db.customStatement(
        'UPDATE splitwise_friends SET net_balance_paise = ?, upi_id = COALESCE(?, upi_id), updated_at = ? WHERE id = ?',
        <Object?>[nextNet, savedUpi, nowMs, request.counterpartyId],
      );
    });

    FinanceDataService.changes.value++;
  }
}
