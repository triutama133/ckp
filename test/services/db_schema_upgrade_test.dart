import 'package:catatan_keuangan_pintar/services/db_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<Set<String>> columns(Database db, String table) async => {
    for (final r in await db.rawQuery('PRAGMA table_info($table)'))
      r['name'] as String,
  };

  test('a fresh schema already has transactions.transferId', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    try {
      await createSchema(db);
      expect(await columns(db, 'transactions'), contains('transferId'));
    } finally {
      await db.close();
    }
  });

  test('upgrading from v32 adds transferId and keeps existing rows', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    try {
      await db.execute(
        'CREATE TABLE transactions (id TEXT PRIMARY KEY, amount REAL, type TEXT)',
      );
      await db.insert('transactions', {
        'id': 'old1',
        'amount': 5.0,
        'type': 'expense',
      });

      await upgradeSchema(db, 32, 33);
      // Running it again must be harmless.
      await upgradeSchema(db, 32, 33);

      expect(await columns(db, 'transactions'), contains('transferId'));
      final rows = await db.query('transactions');
      expect(rows.single['id'], 'old1');
      expect(rows.single['transferId'], isNull);
    } finally {
      await db.close();
    }
  });
}
