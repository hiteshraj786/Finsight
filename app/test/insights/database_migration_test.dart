import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/features/sms/data/database.dart';

void main() {
  test('creates all Phase 1, Phase 2, and Phase 3 tables on schemaVersion 6', () async {
    final database = AppDatabase(NativeDatabase.memory());
    final rows = await database
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final tables = rows.map((row) => row.read<String>('name')).toSet();

    expect(database.schemaVersion, 6);
    expect(
      tables,
      containsAll(<String>[
        'transactions',
        'merchant_rules',
        'app_states',
        'budgets',
        'recurring_patterns',
        'savings_goals',
        'insights',
        'unusual_flags',
        'custom_categories',
        'scheduled_outflows',
        'wishlist_items',
        'splitwise_groups',
        'splitwise_friends',
        'splitwise_expenses',
        'splitwise_settlements',
      ]),
    );
    final columns = await database
        .customSelect('PRAGMA table_info(transactions)')
        .get();
    expect(
      columns.map((row) => row.read<String>('name')),
      contains('payment_method'),
    );
    await database.close();
  });

  test(
    'opens a v5 database from an older build that lacks Phase 2 tables '
    'without losing transactions',
    () async {
      final dir = await Directory.systemTemp.createTemp('finsight_db_');
      final file = File('${dir.path}/legacy.sqlite');
      addTearDown(() => dir.delete(recursive: true));

      // Simulate the SMS-only build: schema at v5, but no Phase 2 tables.
      final legacy = AppDatabase(NativeDatabase(file));
      await legacy.into(legacy.transactions).insert(
        TransactionsCompanion.insert(
          amountPaise: 12345,
          type: 'debit',
          party: 'Cafe',
          category: 'Food',
          date: DateTime.utc(2026, 11, 1),
          status: 'confirmed',
          senderId: 'AX-BANK',
          dedupeKey: 'legacy-1',
          createdAt: DateTime.utc(2026, 11, 1),
        ),
      );
      for (final table in const [
        'budgets',
        'recurring_patterns',
        'savings_goals',
        'insights',
        'unusual_flags',
      ]) {
        await legacy.customStatement('DROP TABLE $table');
      }
      await legacy.close();

      final reopened = AppDatabase(NativeDatabase(file));
      final tables = (await reopened
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'table'",
              )
              .get())
          .map((row) => row.read<String>('name'))
          .toSet();
      expect(
        tables,
        containsAll(<String>[
          'budgets',
          'recurring_patterns',
          'savings_goals',
          'insights',
          'unusual_flags',
        ]),
      );
      final rows = await reopened.select(reopened.transactions).get();
      expect(rows.single.amountPaise, 12345);
      await reopened.close();
    },
  );

  test('upgrades a legacy v5 database cleanly to schemaVersion 6', () async {
    final executor = NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = 5');
        rawDb.execute(
          'CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, amount_paise INTEGER NOT NULL, type TEXT NOT NULL, party TEXT NOT NULL, category TEXT NOT NULL, account_last4 TEXT, reference TEXT, date INTEGER NOT NULL, status TEXT NOT NULL, low_confidence INTEGER NOT NULL DEFAULT 0, confidence_reason TEXT, sender_id TEXT NOT NULL, dedupe_key TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL, normalized_party TEXT NOT NULL DEFAULT "", category_source TEXT NOT NULL DEFAULT "auto", payment_method TEXT NOT NULL DEFAULT "unknown")',
        );
        rawDb.execute(
          'CREATE TABLE merchant_rules (id INTEGER PRIMARY KEY AUTOINCREMENT, normalized_party TEXT NOT NULL UNIQUE, category TEXT NOT NULL, updated_at INTEGER NOT NULL)',
        );
        rawDb.execute(
          'CREATE TABLE app_states (key TEXT PRIMARY KEY, value TEXT, updated_at INTEGER NOT NULL)',
        );
        rawDb.execute(
          'CREATE TABLE custom_categories (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, icon_key TEXT NOT NULL DEFAULT "category", keywords TEXT NOT NULL DEFAULT "", created_at INTEGER NOT NULL)',
        );
        rawDb.execute(
          'CREATE TABLE budgets (id INTEGER PRIMARY KEY AUTOINCREMENT, category_id TEXT NOT NULL, limit_amount INTEGER NOT NULL, period TEXT NOT NULL, alert_threshold REAL NOT NULL DEFAULT 0.8, notify_on_over INTEGER NOT NULL DEFAULT 1, created_at INTEGER NOT NULL)',
        );
        rawDb.execute(
          'CREATE TABLE recurring_patterns (id INTEGER PRIMARY KEY AUTOINCREMENT, merchant TEXT NOT NULL, amount INTEGER NOT NULL, interval_days INTEGER NOT NULL, next_expected_date INTEGER NOT NULL, status TEXT NOT NULL, last_seen_at INTEGER NOT NULL, confidence REAL NOT NULL)',
        );
        rawDb.execute(
          'CREATE TABLE savings_goals (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, target_amount INTEGER NOT NULL, saved_amount INTEGER NOT NULL DEFAULT 0, target_date INTEGER NOT NULL, created_at INTEGER NOT NULL)',
        );
        rawDb.execute(
          'CREATE TABLE insights (id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, message TEXT NOT NULL, generated_at INTEGER NOT NULL, related_txn_ids TEXT NOT NULL DEFAULT "[]", is_read INTEGER NOT NULL DEFAULT 0)',
        );
        rawDb.execute(
          'CREATE TABLE unusual_flags (id INTEGER PRIMARY KEY AUTOINCREMENT, txn_id INTEGER NOT NULL, reason TEXT NOT NULL, status TEXT NOT NULL DEFAULT "open", created_at INTEGER NOT NULL)',
        );
      },
    );
    final database = AppDatabase(executor);
    final rows = await database
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final tables = rows.map((row) => row.read<String>('name')).toSet();

    expect(
      tables,
      containsAll(<String>[
        'scheduled_outflows',
        'wishlist_items',
        'splitwise_groups',
        'splitwise_friends',
        'splitwise_expenses',
        'splitwise_settlements',
      ]),
    );
    await database.close();
  });
}
