import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

void main() {
  sqfliteFfiInit();

  test('DBService.createIndexes creates all expected indexes idempotently', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    try {
      await db.execute(
        'CREATE TABLE transactions (id TEXT PRIMARY KEY, date INTEGER, accountId TEXT, groupId TEXT, updatedAt INTEGER, deletedAt INTEGER)',
      );
      await db.execute(
        'CREATE TABLE accounts (id TEXT PRIMARY KEY, groupId TEXT, deletedAt INTEGER)',
      );
      await db.execute(
        'CREATE TABLE goals (id TEXT PRIMARY KEY, groupId TEXT, deletedAt INTEGER)',
      );
      await db.execute(
        'CREATE TABLE budgets (id TEXT PRIMARY KEY, groupId TEXT, deletedAt INTEGER)',
      );
      await db.execute(
        'CREATE TABLE recurring_rules (id TEXT PRIMARY KEY, groupId TEXT, deletedAt INTEGER)',
      );
      await db.execute(
        'CREATE TABLE messages (id TEXT PRIMARY KEY, groupId TEXT, createdAt INTEGER)',
      );

      await DBService.createIndexes(db);
      // Calling a second time must be a safe no-op.
      await DBService.createIndexes(db);

      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%'",
      );
      final names = rows.map((r) => r['name'] as String).toSet();
      expect(
        names,
        containsAll({
          'idx_transactions_date',
          'idx_transactions_account',
          'idx_transactions_group',
          'idx_transactions_sync',
          'idx_accounts_group',
          'idx_goals_group',
          'idx_budgets_group',
          'idx_recurring_group',
          'idx_messages_group_created',
        }),
      );
    } finally {
      await db.close();
    }
  });
}
