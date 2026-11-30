import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/features/sms/data/database.dart';

void main() {
  test('creates all Phase 1 and Phase 2 tables on schemaVersion 5', () async {
    final database = AppDatabase(NativeDatabase.memory());
    final rows = await database
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final tables = rows.map((row) => row.read<String>('name')).toSet();

    expect(database.schemaVersion, 5);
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
}
