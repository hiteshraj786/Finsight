import 'dart:async';

import 'package:drift/drift.dart';

import '../models/parsed_transaction.dart';
import '../models/transaction_status.dart';
import '../models/transaction_type.dart';
import '../models/payment_method.dart';
import '../../../data/models/category_definition.dart';
import '../../../data/catalogs/predefined_categories.dart';
import '../rules/merchant_directory.dart';
import '../services/sms_categorizer.dart';
import '../services/dedupe.dart';
import 'database.dart';

class ScanInsertResult {
  final int inserted;
  final int alreadyExisting;

  const ScanInsertResult({
    required this.inserted,
    required this.alreadyExisting,
  });
}

class TransactionRepository {
  static const int maxAmountPaise = 100000000000;
  static final Expando<Future<void>> _dbWriteQueues = Expando<Future<void>>();

  final AppDatabase _db;
  final SmsCategorizer _defaultCategorizer;

  Future<T> _serializedWrite<T>(Future<T> Function() action) async {
    final prev = _dbWriteQueues[_db];
    final gate = Completer<void>();
    _dbWriteQueues[_db] = gate.future;
    if (prev != null) {
      await prev;
    }
    try {
      return await action();
    } finally {
      if (identical(_dbWriteQueues[_db], gate.future)) {
        _dbWriteQueues[_db] = null;
      }
      gate.complete();
    }
  }

  TransactionRepository({
    AppDatabase? db,
    SmsCategorizer defaultCategorizer = const SmsCategorizer(),
  }) : _db = db ?? AppDatabase.instance,
       _defaultCategorizer = defaultCategorizer;

  AppDatabase get db => _db;

  static String normalizeParty(String party) {
    return party
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String computeDedupeKey(ParsedTransaction tx) {
    final sender = (tx.sender ?? 'Unknown').trim();
    if (tx.reference != null && tx.reference!.trim().isNotEmpty) {
      return 'ref:$sender:${tx.reference!.trim()}';
    }
    final dateUtc = tx.date.toUtc();
    final dayKey =
        '${dateUtc.year}-${dateUtc.month.toString().padLeft(2, '0')}-${dateUtc.day.toString().padLeft(2, '0')}';
    final account = (tx.accountLast4 ?? '').trim();
    final partyLower = tx.party.trim().toLowerCase();
    return 'fp:${tx.amountPaise}:${tx.type.name}:$account:$partyLower:$dayKey';
  }

  /// Whether [norm] names a real receiver. "Unknown" is what the parser
  /// stores when it cannot read one, so rules must never be saved for it.
  static bool isNamedParty(String norm) => norm.isNotEmpty && norm != 'unknown';

  Future<String> suggestCategory(String party) async {
    final norm = normalizeParty(party);
    if (!isNamedParty(norm)) return 'Uncategorized';

    // 1. User rule exact normalized match
    final exactRule = await (_db.select(
      _db.merchantRules,
    )..where((r) => r.normalizedParty.equals(norm))).getSingleOrNull();
    if (exactRule != null) {
      return exactRule.category;
    }

    // 2. User rule contains match (longest user rule wins)
    final allUserRules = await _db.select(_db.merchantRules).get();
    MerchantRule? bestRule;
    int bestRuleLength = 0;
    for (final rule in allUserRules) {
      if (norm.contains(rule.normalizedParty) ||
          rule.normalizedParty.contains(norm)) {
        if (rule.normalizedParty.length > bestRuleLength) {
          bestRuleLength = rule.normalizedParty.length;
          bestRule = rule;
        }
      }
    }
    if (bestRule != null) {
      return bestRule.category;
    }

    // 3. Editable category keywords, including user-created categories.
    final categories = await (_db.select(
      _db.customCategories,
    )..orderBy([(category) => OrderingTerm(expression: category.id)])).get();

    // 3a. Well-known merchants (Swiggy, Amazon, Uber, ...).
    final known = _knownMerchantCategory(party, categories);
    if (known != null) return known;

    String? keywordCategory;
    var keywordLength = 0;
    final lowerParty = party.toLowerCase();
    for (final category in categories) {
      for (final keyword in CategoryDefinition.parseKeywords(
        category.keywords,
      )) {
        if (SmsCategorizer.keywordMatches(lowerParty, keyword) &&
            keyword.length >= keywordLength) {
          keywordLength = keyword.length;
          keywordCategory = category.name;
        }
      }
    }
    if (keywordCategory != null) return keywordCategory;

    // 4. Existing merchant rules remain the final built-in fallback.
    final defaultCat = _defaultCategorizer.categorize(party);
    return defaultCat == uncategorizedCategory
        ? uncategorizedCategory
        : defaultCat;
  }

  /// The category of a well-known merchant, if that category still exists
  /// (the user may have deleted it).
  static String? _knownMerchantCategory(
    String party,
    List<CustomCategory> categories,
  ) {
    final known = MerchantDirectory.match(party);
    if (known == null) return null;
    final wanted = known.category.toLowerCase();
    for (final category in categories) {
      if (category.name.toLowerCase() == wanted) return category.name;
    }
    return null;
  }

  Future<void> saveMerchantRule(
    String party,
    String category, {
    bool applyToPast = false,
  }) async {
    final norm = normalizeParty(party);
    if (!isNamedParty(norm)) return;

    final existing = await (_db.select(
      _db.merchantRules,
    )..where((r) => r.normalizedParty.equals(norm))).getSingleOrNull();

    if (existing != null) {
      await (_db.update(
        _db.merchantRules,
      )..where((r) => r.normalizedParty.equals(norm))).write(
        MerchantRulesCompanion(
          category: Value(category),
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
    } else {
      await _db
          .into(_db.merchantRules)
          .insert(
            MerchantRulesCompanion.insert(
              normalizedParty: norm,
              category: category,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
    }

    if (applyToPast) {
      await (_db.update(_db.transactions)..where(
            (t) =>
                t.normalizedParty.equals(norm) &
                t.categorySource.equals('auto'),
          ))
          .write(TransactionsCompanion(category: Value(category)));
    }
  }

  Future<ScanInsertResult> insertNewFromScan(
    List<ParsedTransaction> list,
  ) => _serializedWrite(() async {
    int insertedCount = 0;
    int existingCount = 0;

    for (final tx in list) {
      if (tx.amountPaise <= 0 || tx.amountPaise > maxAmountPaise) {
        throw ArgumentError.value(
          tx.amountPaise,
          'amountPaise',
          'Transaction amount must be positive and within safe limits',
        );
      }
    }

    await _db.transaction(() async {
      final allUserRules = await _db.select(_db.merchantRules).get();
      final ruleByNorm = <String, String>{
        for (final r in allUserRules) r.normalizedParty: r.category,
      };
      final categories = await (_db.select(
        _db.customCategories,
      )..orderBy([(category) => OrderingTerm(expression: category.id)])).get();

      for (final tx in list) {
        final key = computeDedupeKey(tx);
        final existing = await _findExisting(tx, key);

        if (existing != null) {
          existingCount++;
          await _fillUnknownParty(
            existing,
            tx,
            ruleByNorm,
            allUserRules,
            categories,
          );
        } else {
          final norm = normalizeParty(tx.party);
          final userChoseCategory =
              tx.categorySource == 'user' && tx.category.isNotEmpty;
          final resolvedCategory = userChoseCategory
              ? tx.category
              : _suggestCategoryFromCache(
                  tx.party,
                  norm,
                  ruleByNorm,
                  allUserRules,
                  categories,
                );
          final finalCategory = userChoseCategory
              ? tx.category
              : (resolvedCategory != 'Uncategorized'
                    ? resolvedCategory
                    : tx.category);

          await _db
              .into(_db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  amountPaise: tx.amountPaise,
                  type: tx.type.name,
                  party: tx.party,
                  category: finalCategory,
                  accountLast4: Value(tx.accountLast4),
                  reference: Value(tx.reference),
                  date: tx.date.toUtc(),
                  status: tx.status.name,
                  lowConfidence: Value(tx.lowConfidence),
                  confidenceReason: Value(tx.confidenceReason),
                  senderId: (tx.sender ?? 'Unknown').trim(),
                  dedupeKey: key,
                  createdAt: DateTime.now().toUtc(),
                  normalizedParty: Value(norm),
                  categorySource: Value(userChoseCategory ? 'user' : 'auto'),
                  paymentMethod: Value(tx.paymentMethod.name),
                ),
                mode: InsertMode.insertOrIgnore,
              );
          insertedCount++;
        }
      }
    });

    return ScanInsertResult(
      inserted: insertedCount,
      alreadyExisting: existingCount,
    );
  });

  /// Older versions could not read some bank SMS layouts and stored the
  /// receiver as "Unknown". When the same SMS is imported again and the
  /// receiver can now be read, save it, and recategorise the transaction
  /// unless the user picked its category.
  Future<void> _fillUnknownParty(
    Transaction existing,
    ParsedTransaction tx,
    Map<String, String> ruleByNorm,
    List<MerchantRule> allUserRules,
    List<CustomCategory> categories,
  ) async {
    if (isNamedParty(normalizeParty(existing.party))) return;
    final norm = normalizeParty(tx.party);
    if (!isNamedParty(norm)) return;
    final keepCategory = existing.categorySource == 'user';
    final category = keepCategory
        ? existing.category
        : _suggestCategoryFromCache(
            tx.party,
            norm,
            ruleByNorm,
            allUserRules,
            categories,
          );
    await (_db.update(
      _db.transactions,
    )..where((t) => t.id.equals(existing.id))).write(
      TransactionsCompanion(
        party: Value(tx.party),
        normalizedParty: Value(norm),
        category: Value(
          keepCategory || category != uncategorizedCategory
              ? category
              : tx.category,
        ),
      ),
    );
  }

  String _suggestCategoryFromCache(
    String party,
    String norm,
    Map<String, String> ruleByNorm,
    List<MerchantRule> allUserRules,
    List<CustomCategory> categories,
  ) {
    if (!isNamedParty(norm)) return uncategorizedCategory;
    final exact = ruleByNorm[norm];
    if (exact != null) return exact;

    MerchantRule? bestRule;
    int bestRuleLength = 0;
    for (final rule in allUserRules) {
      if (norm.contains(rule.normalizedParty) ||
          rule.normalizedParty.contains(norm)) {
        if (rule.normalizedParty.length > bestRuleLength) {
          bestRuleLength = rule.normalizedParty.length;
          bestRule = rule;
        }
      }
    }
    if (bestRule != null) return bestRule.category;

    final known = _knownMerchantCategory(party, categories);
    if (known != null) return known;

    String? keywordCategory;
    var keywordLength = 0;
    final lowerParty = party.toLowerCase();
    for (final category in categories) {
      for (final keyword in CategoryDefinition.parseKeywords(
        category.keywords,
      )) {
        if (SmsCategorizer.keywordMatches(lowerParty, keyword) &&
            keyword.length >= keywordLength) {
          keywordLength = keyword.length;
          keywordCategory = category.name;
        }
      }
    }
    if (keywordCategory != null) return keywordCategory;

    final defaultCat = _defaultCategorizer.categorize(party);
    return defaultCat == uncategorizedCategory
        ? uncategorizedCategory
        : defaultCat;
  }

  Future<Transaction?> _findExisting(ParsedTransaction tx, String key) async {
    final exact = await (_db.select(
      _db.transactions,
    )..where((row) => row.dedupeKey.equals(key))).getSingleOrNull();
    if (exact != null) return exact;
    final lower = tx.date.toUtc().subtract(
      TransactionDeduplicator.timestampWindow,
    );
    final upper = tx.date.toUtc().add(TransactionDeduplicator.timestampWindow);
    final candidates =
        await (_db.select(_db.transactions)..where(
              (row) =>
                  row.amountPaise.equals(tx.amountPaise) &
                  row.type.equals(tx.type.name) &
                  row.party.equals(tx.party) &
                  row.date.isBiggerOrEqualValue(lower) &
                  row.date.isSmallerOrEqualValue(upper),
            ))
            .get();
    if (candidates.isNotEmpty) return candidates.first;

    // The receiver used to be stored as "Unknown" for some SMS layouts, so
    // an SMS without a reference number is matched by amount and time too.
    final unnamed =
        await (_db.select(_db.transactions)..where(
              (row) =>
                  row.amountPaise.equals(tx.amountPaise) &
                  row.type.equals(tx.type.name) &
                  row.senderId.equals((tx.sender ?? 'Unknown').trim()) &
                  row.party.equals('Unknown') &
                  row.date.isBiggerOrEqualValue(lower) &
                  row.date.isSmallerOrEqualValue(upper),
            ))
            .get();
    if (unnamed.isNotEmpty) return unnamed.first;

    // Cross-channel dedupe (UPI notification <-> Bank SMS) within ±2 minutes.
    final incomingIsNotif = (tx.sender ?? '').startsWith('NOTIF:');
    final crossLower = tx.date.toUtc().subtract(const Duration(minutes: 2));
    final crossUpper = tx.date.toUtc().add(const Duration(minutes: 2));
    final crossCandidates =
        await (_db.select(_db.transactions)..where(
              (row) =>
                  row.amountPaise.equals(tx.amountPaise) &
                  row.type.equals(tx.type.name) &
                  row.date.isBiggerOrEqualValue(crossLower) &
                  row.date.isSmallerOrEqualValue(crossUpper),
            ))
            .get();
    final normIncoming = normalizeParty(tx.party);
    for (final row in crossCandidates) {
      final existingIsNotif = row.senderId.startsWith('NOTIF:');
      if (incomingIsNotif == existingIsNotif) continue;
      final normExisting = normalizeParty(row.party);
      final eitherUnknown =
          normIncoming.isEmpty ||
          normExisting.isEmpty ||
          normIncoming == 'unknown' ||
          normExisting == 'unknown';
      final partyOverlap =
          normIncoming == normExisting ||
          normIncoming.contains(normExisting) ||
          normExisting.contains(normIncoming);
      if (eitherUnknown || partyOverlap) {
        return row;
      }
    }
    return null;
  }

  Stream<List<ParsedTransaction>> watchAll({
    TransactionStatus? statusFilter,
    bool hideLowConfidence = false,
  }) {
    final query = _db.select(_db.transactions);

    query.where((t) {
      Expression<bool> predicate = const Constant(true);
      if (statusFilter != null) {
        predicate = predicate & t.status.equals(statusFilter.name);
      }
      if (hideLowConfidence) {
        predicate = predicate & t.lowConfidence.equals(false);
      }
      return predicate;
    });

    query.orderBy([
      (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
    ]);

    return query.watch().map((rows) => rows.map(_rowToModel).toList());
  }

  Future<List<ParsedTransaction>> getAll() async {
    final rows =
        await (_db.select(_db.transactions)..orderBy([
              (t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc),
            ]))
            .get();
    return rows.map(_rowToModel).toList();
  }

  Future<ParsedTransaction?> findById(int id) async {
    final row = await (_db.select(
      _db.transactions,
    )..where((transaction) => transaction.id.equals(id))).getSingleOrNull();
    return row == null ? null : _rowToModel(row);
  }

  Future<ParsedTransaction?> findByDedupeKey(String key) async {
    final row =
        await (_db.select(_db.transactions)
              ..where((transaction) => transaction.dedupeKey.equals(key)))
            .getSingleOrNull();
    return row == null ? null : _rowToModel(row);
  }

  /// Fills payment methods for transactions imported before the detector was
  /// added. The SMS text is re-parsed by the sync service and matched using
  /// the same dedupe key used during insertion.
  Future<int> fillMissingPaymentMethods(List<ParsedTransaction> scanned) async {
    var updated = 0;
    for (final tx in scanned) {
      if (tx.paymentMethod == PaymentMethod.unknown) continue;
      final key = computeDedupeKey(tx);
      final row = await (_db.select(
        _db.transactions,
      )..where((item) => item.dedupeKey.equals(key))).getSingleOrNull();
      if (row == null || row.paymentMethod != PaymentMethod.unknown.name) {
        continue;
      }
      await (_db.update(
        _db.transactions,
      )..where((item) => item.id.equals(row.id))).write(
        TransactionsCompanion(paymentMethod: Value(tx.paymentMethod.name)),
      );
      updated++;
    }
    if (updated > 0) notifyExternalChanges();
    return updated;
  }

  Future<String?> getAppState(String key) async {
    final row = await (_db.select(
      _db.appStates,
    )..where((state) => state.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setAppState(String key, String value) async {
    await _db
        .into(_db.appStates)
        .insertOnConflictUpdate(
          AppStatesCompanion.insert(
            key: key,
            value: Value(value),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  void notifyExternalChanges() {
    _db.markTablesUpdated({_db.transactions});
  }

  Future<void> updateStatus(int id, TransactionStatus status) async {
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(status: Value(status.name)),
    );
  }

  Future<void> updatePartyAndCategory(
    int id, {
    String? party,
    String? category,
    bool applyToPast = false,
  }) async {
    final current = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(id))).getSingleOrNull();

    String? cleanParty = party?.trim();
    if (cleanParty != null) {
      if (cleanParty.isEmpty) {
        cleanParty = null;
      } else if (cleanParty.length > 100) {
        cleanParty = cleanParty.substring(0, 100);
      }
    }
    String? cleanCategory = category?.trim();
    if (cleanCategory != null && cleanCategory.length > 40) {
      cleanCategory = cleanCategory.substring(0, 40);
    }

    final effectiveParty = cleanParty ?? current?.party ?? '';
    final effectiveCategory =
        cleanCategory ?? current?.category ?? 'Uncategorized';
    final norm = normalizeParty(effectiveParty);

    if (effectiveCategory.isNotEmpty && effectiveCategory != 'Uncategorized') {
      await saveMerchantRule(
        effectiveParty,
        effectiveCategory,
        applyToPast: applyToPast,
      );
    }

    // Always update the selected row after applying the merchant rule. The
    // past-transaction query intentionally targets only auto-categorized rows,
    // so the current user-edited row must be written explicitly.
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        party: cleanParty != null ? Value(cleanParty) : const Value.absent(),
        category: cleanCategory != null
            ? Value(cleanCategory)
            : const Value.absent(),
        normalizedParty: Value(norm),
        categorySource: const Value('user'),
      ),
    );
  }

  Future<void> confirmAllVisible(List<int> ids) async {
    if (ids.isEmpty) return;
    await (_db.update(_db.transactions)..where((t) => t.id.isIn(ids))).write(
      TransactionsCompanion(status: Value(TransactionStatus.confirmed.name)),
    );
  }

  /// Categorises stored transactions that are still Uncategorized but belong
  /// to a well-known merchant. Categories the user chose are never changed.
  /// Returns how many were updated.
  Future<int> categorizeKnownMerchants() => _serializedWrite(() async {
    final rows =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.category.equals(uncategorizedCategory) &
                  t.categorySource.equals('auto'),
            ))
            .get();
    if (rows.isEmpty) return 0;
    final categories = await _db.select(_db.customCategories).get();
    var updated = 0;
    for (final row in rows) {
      final category = _knownMerchantCategory(row.party, categories);
      if (category == null) continue;
      await (_db.update(_db.transactions)..where((t) => t.id.equals(row.id)))
          .write(TransactionsCompanion(category: Value(category)));
      updated++;
    }
    return updated;
  });

  /// Deletes transactions from accounts outside [last4s]. Transactions that
  /// name no account, and card payments, are kept. Returns how many were deleted.
  Future<int> deleteOutsideAccounts(Set<String> last4s) async {
    if (last4s.isEmpty) return 0;
    return (_db.delete(_db.transactions)..where(
          (t) =>
              t.accountLast4.isNotNull() &
              t.accountLast4.equals('').not() &
              t.paymentMethod.equals(PaymentMethod.card.name).not() &
              t.accountLast4.isNotIn(last4s),
        ))
        .go();
  }

  Future<void> deleteAll() async {
    await _db.delete(_db.transactions).go();
    await _db.delete(_db.merchantRules).go();
    await _db.delete(_db.appStates).go();
  }

  Future<int?> getLastCheckedSmsTimestamp() async {
    final row = await (_db.select(
      _db.appStates,
    )..where((s) => s.key.equals('lastCheckedSmsTimestamp'))).getSingleOrNull();
    if (row?.value != null) {
      return int.tryParse(row!.value!);
    }
    return null;
  }

  Future<void> setLastCheckedSmsTimestamp(int timestampMillis) async {
    await _db
        .into(_db.appStates)
        .insertOnConflictUpdate(
          AppStatesCompanion.insert(
            key: 'lastCheckedSmsTimestamp',
            value: Value(timestampMillis.toString()),
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  ParsedTransaction _rowToModel(Transaction row) {
    final type = row.type == TransactionType.credit.name
        ? TransactionType.credit
        : TransactionType.debit;

    TransactionStatus status = TransactionStatus.pending;
    if (row.status == TransactionStatus.confirmed.name) {
      status = TransactionStatus.confirmed;
    } else if (row.status == TransactionStatus.ignored.name) {
      status = TransactionStatus.ignored;
    }

    return ParsedTransaction(
      id: row.id,
      amountPaise: row.amountPaise,
      type: type,
      party: row.party,
      category: row.category,
      accountLast4: row.accountLast4,
      reference: row.reference,
      date: row.date.toLocal(),
      sender: row.senderId,
      matchedPhrase: null,
      lowConfidence: row.lowConfidence,
      confidenceReason: row.confidenceReason,
      status: status,
      categorySource: row.categorySource,
      paymentMethod: PaymentMethod.fromName(row.paymentMethod),
    );
  }
}
