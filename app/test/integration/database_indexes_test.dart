import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/features/sms/data/database.dart';

void main() {
  test('AppDatabase creates all expected performance indexes on schemaVersion 5', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .get();
    final indexes = rows.map((r) => r.read<String>('name')).toSet();

    expect(
      indexes,
      containsAll(<String>[
        'idx_transactions_status_date',
        'idx_transactions_status_type_date',
        'idx_transactions_dedupe_window',
        'idx_transactions_normalized_party',
        'idx_transactions_category',
        'idx_unusual_flags_txn',
        'idx_unusual_flags_status',
        'idx_recurring_merchant_amount',
        'idx_insights_type_message',
        'idx_insights_read_date',
      ]),
    );
    await db.close();
  });
}
