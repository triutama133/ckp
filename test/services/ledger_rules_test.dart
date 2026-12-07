import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';

// One row per kind of entry the app can save.
final rows = <Map<String, Object?>>[
  {'id': 'salary', 'amount': 5000000.0, 'isIncome': 1, 'type': 'income'},
  {'id': 'untyped_in', 'amount': 100000.0, 'isIncome': 1, 'type': null},
  {'id': 'lunch', 'amount': 35000.0, 'isIncome': 0, 'type': 'expense'},
  {'id': 'untyped_out', 'amount': 20000.0, 'isIncome': 0, 'type': null},
  {
    'id': 'xfer_out',
    'amount': 1000000.0,
    'isIncome': 0,
    'type': 'transfer_out',
  },
  {'id': 'xfer_in', 'amount': 1000000.0, 'isIncome': 1, 'type': 'transfer_in'},
  // Chat's "tarik tabungan" helper leg: money back to cash, saved as not-income.
  {'id': 'helper', 'amount': 500000.0, 'isIncome': 0, 'type': 'transfer_in'},
  {'id': 'saving_in', 'amount': 300000.0, 'isIncome': 0, 'type': 'saving'},
  {'id': 'invest_in', 'amount': 400000.0, 'isIncome': 0, 'type': 'investment'},
  {'id': 'saving_out', 'amount': 500000.0, 'isIncome': 0, 'type': 'saving_out'},
  {
    'id': 'goal_dep',
    'amount': 200000.0,
    'isIncome': 1,
    'type': 'income',
    'goalId': 'g',
  },
  {
    'id': 'goal_wd',
    'amount': 50000.0,
    'isIncome': 0,
    'type': 'expense',
    'goalId': 'g',
  },
];

void main() {
  sqfliteFfiInit();

  late Database db;
  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute(
      'CREATE TABLE transactions (id TEXT, amount REAL, isIncome INTEGER, type TEXT, goalId TEXT)',
    );
    for (final r in rows) {
      await db.insert('transactions', r);
    }
  });
  tearDown(() => db.close());

  Future<double> sum(String where) async {
    final r = await db.rawQuery(
      'SELECT IFNULL(SUM(amount),0) AS t FROM transactions WHERE $where',
    );
    return (r.first['t'] as num).toDouble();
  }

  test('moving money between accounts is not income', () async {
    // Only the salary and the untyped entry are earnings.
    expect(await sum(incomeRowsSql), 5100000);
  });

  test('moving money between accounts is not spending', () async {
    // Only lunch and the untyped expense are spending. Transfer legs, money
    // put into savings or investments, and taking it back out are not.
    expect(await sum(expenseRowsSql), 55000);
  });

  test('a transfer leaves income and expense unchanged', () async {
    final incomeBefore = await sum(incomeRowsSql);
    final expenseBefore = await sum(expenseRowsSql);
    await db.insert('transactions', {
      'id': 'x_out',
      'amount': 750000.0,
      'isIncome': 0,
      'type': 'transfer_out',
    });
    await db.insert('transactions', {
      'id': 'x_in',
      'amount': 750000.0,
      'isIncome': 1,
      'type': 'transfer_in',
    });
    expect(await sum(incomeRowsSql), incomeBefore);
    expect(await sum(expenseRowsSql), expenseBefore);
  });

  test('the Dart rule picks exactly the rows the SQL picks', () async {
    for (final r in rows) {
      final isIncome = r['isIncome'] == 1;
      final type = r['type'] as String?;
      final goalId = r['goalId'] as String?;
      final inSql = (await db.rawQuery(
        'SELECT 1 FROM transactions WHERE id = ? AND $incomeRowsSql',
        [r['id']],
      )).isNotEmpty;
      final outSql = (await db.rawQuery(
        'SELECT 1 FROM transactions WHERE id = ? AND $expenseRowsSql',
        [r['id']],
      )).isNotEmpty;
      expect(
        countsAsIncome(isIncome: isIncome, type: type, goalId: goalId),
        inSql,
        reason: 'income: ${r['id']}',
      );
      expect(
        countsAsExpense(isIncome: isIncome, type: type, goalId: goalId),
        outSql,
        reason: 'expense: ${r['id']}',
      );
    }
  });
}
