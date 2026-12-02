import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../../data/catalogs/predefined_categories.dart';

part 'database.g.dart';

class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get amountPaise => integer()();
  TextColumn get type => text()();
  TextColumn get party => text()();
  TextColumn get category => text()();
  TextColumn get accountLast4 => text().nullable()();
  TextColumn get reference => text().nullable()();
  DateTimeColumn get date => dateTime()();
  TextColumn get status => text()();
  BoolColumn get lowConfidence =>
      boolean().withDefault(const Constant(false))();
  TextColumn get confidenceReason => text().nullable()();
  TextColumn get senderId => text()();
  TextColumn get dedupeKey => text().unique()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get normalizedParty => text().withDefault(const Constant(''))();
  TextColumn get categorySource => text().withDefault(const Constant('auto'))();
  TextColumn get paymentMethod =>
      text().withDefault(const Constant('unknown'))();
}

class MerchantRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get normalizedParty => text().unique()();
  TextColumn get category => text()();
  DateTimeColumn get updatedAt => dateTime()();
}

class AppStates extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

class CustomCategories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  TextColumn get iconKey => text().withDefault(const Constant('category'))();
  TextColumn get keywords => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime()();
}

@DriftDatabase(
  tables: [Transactions, MerchantRules, AppStates, CustomCategories],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e])
    : super(e ?? driftDatabase(name: 'finsight_sms'));

  static final AppDatabase instance = AppDatabase();

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) async {
      await customStatement('PRAGMA busy_timeout = 5000');
      await customStatement('PRAGMA journal_mode = WAL');
      // Databases created by older builds can already be at the current
      // schemaVersion without the Phase 2/3 tables (onUpgrade never ran for
      // them). The statements are idempotent, so ensure they exist on every
      // open before indexing them.
      await _createPhase2Tables();
      await _createPhase3Tables();
      await _createIndexes();
    },
    onCreate: (m) async {
      await m.createAll();
      await _createPhase2Tables();
      await _createPhase3Tables();
      await _createIndexes();
      await seedBuiltInCategories();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(transactions, transactions.normalizedParty);
        await m.addColumn(transactions, transactions.categorySource);
        await m.createTable(merchantRules);
        await m.createTable(appStates);
      }
      if (from < 3) {
        await _createPhase2Tables();
        await m.createTable(customCategories);
      }
      if (from < 4) {
        if (from >= 3) {
          await m.createTable(customCategories);
        }
        await m.addColumn(transactions, transactions.paymentMethod);
      }
      if (from < 5) {
        await seedBuiltInCategories();
      }
      if (from < 6) {
        await _createPhase3Tables();
      }
      if (from < 9) {
        await seedBuiltInCategories();
      }
    },
  );

  Future<int> seedBuiltInCategories() async {
    final existing = {
      for (final row in await select(customCategories).get())
        row.name.toLowerCase(),
    };
    var added = 0;
    for (final category in predefinedCategories) {
      if (category.name == uncategorizedCategory ||
          existing.contains(category.name.toLowerCase())) {
        continue;
      }
      await into(customCategories).insert(
        CustomCategoriesCompanion.insert(
          name: category.name,
          iconKey: Value(category.iconKey),
          keywords: Value(category.keywords.join(',')),
          createdAt: DateTime.now().toUtc(),
        ),
      );
      added++;
    }
    return added;
  }

  Future<void> _createPhase2Tables() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS budgets (
      id INTEGER PRIMARY KEY AUTOINCREMENT, category_id TEXT NOT NULL,
      limit_amount INTEGER NOT NULL, period TEXT NOT NULL,
      alert_threshold REAL NOT NULL DEFAULT 0.8, notify_on_over INTEGER NOT NULL DEFAULT 1,
      created_at INTEGER NOT NULL)''');
    await customStatement(
      '''CREATE TABLE IF NOT EXISTS recurring_patterns (
      id INTEGER PRIMARY KEY AUTOINCREMENT, merchant TEXT NOT NULL, amount INTEGER NOT NULL,
      interval_days INTEGER NOT NULL, next_expected_date INTEGER NOT NULL, status TEXT NOT NULL,
      last_seen_at INTEGER NOT NULL, confidence REAL NOT NULL)''',
    );
    await customStatement(
      '''CREATE TABLE IF NOT EXISTS savings_goals (
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, target_amount INTEGER NOT NULL,
      saved_amount INTEGER NOT NULL DEFAULT 0, target_date INTEGER NOT NULL, created_at INTEGER NOT NULL)''',
    );
    await customStatement('''CREATE TABLE IF NOT EXISTS insights (
      id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, message TEXT NOT NULL,
      generated_at INTEGER NOT NULL, related_txn_ids TEXT NOT NULL DEFAULT '[]',
      is_read INTEGER NOT NULL DEFAULT 0)''');
    await customStatement(
      '''CREATE TABLE IF NOT EXISTS unusual_flags (
      id INTEGER PRIMARY KEY AUTOINCREMENT, txn_id INTEGER NOT NULL, reason TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'open', created_at INTEGER NOT NULL)''',
    );
  }

  Future<void> _createPhase3Tables() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS scheduled_outflows (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      category TEXT NOT NULL,
      amount_paise INTEGER NOT NULL,
      due_date INTEGER NOT NULL,
      billing_day INTEGER NOT NULL,
      frequency TEXT NOT NULL,
      payment_mode TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'scheduled',
      reminder_enabled INTEGER NOT NULL DEFAULT 1,
      reminder_days_before INTEGER NOT NULL DEFAULT 2,
      auto_match_sms INTEGER NOT NULL DEFAULT 0,
      is_splitwise_origin INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await customStatement('''CREATE TABLE IF NOT EXISTS wishlist_items (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      price_paise INTEGER NOT NULL,
      priority TEXT NOT NULL DEFAULT 'medium',
      target_date INTEGER NOT NULL,
      alert_when_affordable INTEGER NOT NULL DEFAULT 1,
      is_purchased INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await customStatement('''CREATE TABLE IF NOT EXISTS splitwise_groups (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      member_count INTEGER NOT NULL DEFAULT 2,
      next_due_date INTEGER,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL)''');
    await customStatement('''CREATE TABLE IF NOT EXISTS splitwise_friends (
      id TEXT PRIMARY KEY,
      group_id TEXT,
      name TEXT NOT NULL,
      subtitle TEXT NOT NULL DEFAULT '',
      net_balance_paise INTEGER NOT NULL DEFAULT 0,
      upi_id TEXT,
      can_nudge INTEGER NOT NULL DEFAULT 1,
      last_nudged_at INTEGER,
      updated_at INTEGER NOT NULL)''');
    await customStatement('''CREATE TABLE IF NOT EXISTS splitwise_expenses (
      id TEXT PRIMARY KEY,
      group_id TEXT NOT NULL,
      title TEXT NOT NULL,
      category TEXT NOT NULL DEFAULT 'Shared Expense',
      paid_by_id TEXT NOT NULL,
      paid_by_name TEXT NOT NULL,
      total_paise INTEGER NOT NULL,
      your_share_paise INTEGER NOT NULL,
      occurred_at INTEGER NOT NULL,
      linked_sms_id TEXT,
      match_badge TEXT,
      member_shares_json TEXT NOT NULL DEFAULT '[]',
      created_at INTEGER NOT NULL)''');
    await customStatement('''CREATE TABLE IF NOT EXISTS splitwise_settlements (
      id TEXT PRIMARY KEY,
      counterparty_id TEXT NOT NULL,
      counterparty_name TEXT NOT NULL,
      amount_paise INTEGER NOT NULL,
      method TEXT NOT NULL,
      upi_id TEXT,
      linked_sms_id TEXT,
      settled_at INTEGER NOT NULL)''',
    );
  }

  Future<void> _createIndexes() async {
    const statements = [
      'CREATE INDEX IF NOT EXISTS idx_transactions_status_date ON transactions(status, date DESC)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_status_type_date ON transactions(status, type, date)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_dedupe_window ON transactions(amount_paise, type, party, date)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_normalized_party ON transactions(normalized_party)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_category ON transactions(category)',
      'CREATE INDEX IF NOT EXISTS idx_unusual_flags_txn ON unusual_flags(txn_id)',
      'CREATE INDEX IF NOT EXISTS idx_unusual_flags_status ON unusual_flags(status)',
      'CREATE INDEX IF NOT EXISTS idx_recurring_merchant_amount ON recurring_patterns(merchant, amount)',
      'CREATE INDEX IF NOT EXISTS idx_insights_type_message ON insights(type, message)',
      'CREATE INDEX IF NOT EXISTS idx_insights_read_date ON insights(is_read, generated_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_scheduled_outflows_due ON scheduled_outflows(status, due_date)',
      'CREATE INDEX IF NOT EXISTS idx_wishlist_purchased_target ON wishlist_items(is_purchased, target_date)',
      'CREATE INDEX IF NOT EXISTS idx_splitwise_expenses_group_date ON splitwise_expenses(group_id, occurred_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_splitwise_expenses_linked_sms ON splitwise_expenses(linked_sms_id)',
      'CREATE INDEX IF NOT EXISTS idx_splitwise_friends_group ON splitwise_friends(group_id)',
    ];
    for (final sql in statements) {
      await customStatement(sql);
    }
  }
}
