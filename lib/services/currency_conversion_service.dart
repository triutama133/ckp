import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'currency_service.dart';
import 'db_service.dart';
import 'realtime_sync_service.dart';

/// One table with money in it.
class _MoneyTable {
  const _MoneyTable(this.name, this.columns);
  final String name;
  final List<String> columns;
}

const _moneyTables = [
  _MoneyTable('transactions', ['amount']),
  _MoneyTable('accounts', ['balance', 'openingBalance']),
  _MoneyTable('goals', ['targetAmount', 'currentAmount']),
  _MoneyTable('budgets', ['limitAmount']),
  _MoneyTable('recurring_rules', ['amount']),
  _MoneyTable('gold_types', ['pricePerGram']),
  _MoneyTable('gold_holdings', ['purchasePrice']),
  _MoneyTable('gold_transactions', ['pricePerGram', 'totalValue']),
  _MoneyTable('ious', ['amount', 'paidAmount']),
  _MoneyTable('installments', ['monthlyAmount']),
  _MoneyTable('detected_transactions', ['amount']),
];

/// What a conversion would touch, shown before the person agrees.
class ConversionPreview {
  const ConversionPreview({
    required this.transactions,
    required this.accounts,
    required this.balanceBefore,
    required this.balanceAfter,
  });

  final int transactions;
  final int accounts;

  /// The sum of all account balances, before and after.
  final double balanceBefore;
  final double balanceAfter;

  bool get isEmpty => transactions == 0 && accounts == 0;
}

/// A conversion that can still be undone.
class ConversionRecord {
  const ConversionRecord({
    required this.from,
    required this.to,
    required this.multiplier,
    required this.at,
  });

  final String from;
  final String to;

  /// Every amount was multiplied by this.
  final double multiplier;
  final DateTime at;
}

/// Changing the main currency for real: every personal amount is multiplied by
/// the rate, so what the person owns stays the same value in the new currency.
///
/// Only personal rows (no group) are touched. Group rows are shared with other
/// members and stay as they are. Before anything changes, the old amounts are
/// written to a file, so the change can be undone exactly (converting back by
/// the inverse would lose what rounding dropped). Everything runs in one
/// database transaction: it all changes or none of it does.
class CurrencyConversionService {
  CurrencyConversionService({Database? db, Directory? dir})
    : _db = db,
      _dir = dir;

  static final CurrencyConversionService instance = CurrencyConversionService();

  /// How long an undo stays offered.
  static const undoWindow = Duration(days: 7);

  final Database? _db;
  final Directory? _dir;

  Future<Database> get _database async =>
      _db ?? await DBService.instance.database;

  Future<File> _undoFile() async {
    final d = _dir ?? await getApplicationDocumentsDirectory();
    return File('${d.path}/currency_conversion_undo.json');
  }

  Future<Set<String>> _columns(DatabaseExecutor db, String table) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    return {for (final c in info) c['name'] as String};
  }

  /// The rows of [table] that belong to the person: no group.
  String _personalWhere(Set<String> cols) =>
      cols.contains('groupId') ? 'groupId IS NULL' : '1 = 1';

  /// Counts and totals, for the confirmation screen.
  Future<ConversionPreview> preview(double multiplier, String to) async {
    final db = await _database;
    var transactions = 0;
    var accounts = 0;
    var balance = 0.0;
    final tx = await _columns(db, 'transactions');
    if (tx.isNotEmpty) {
      transactions =
          Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT COUNT(*) FROM transactions WHERE deletedAt IS NULL AND ${_personalWhere(tx)}',
            ),
          ) ??
          0;
    }
    final acc = await _columns(db, 'accounts');
    if (acc.isNotEmpty) {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS n, COALESCE(SUM(balance), 0) AS s FROM accounts WHERE deletedAt IS NULL AND ${_personalWhere(acc)}',
      );
      accounts = (rows.first['n'] as num).toInt();
      balance = (rows.first['s'] as num).toDouble();
    }
    final digits = CurrencySpec.byCode(to).decimalDigits;
    return ConversionPreview(
      transactions: transactions,
      accounts: accounts,
      balanceBefore: balance,
      balanceAfter: _round(balance * multiplier, digits),
    );
  }

  static double _round(double v, int digits) {
    var f = 1.0;
    for (var i = 0; i < digits; i++) {
      f *= 10;
    }
    return (v * f).round() / f;
  }

  /// Multiplies the money in the rows [where] picks, and sets their currency.
  Future<int> _multiply(
    DatabaseExecutor db,
    _MoneyTable t,
    double multiplier,
    int digits, {
    required String currencyIn,
    required String currencyOut,
    String? extraWhere,
    List<Object?> extraArgs = const [],
  }) async {
    final cols = await _columns(db, t.name);
    if (cols.isEmpty) return 0;
    final money = t.columns.where(cols.contains).toList();
    if (money.isEmpty) return 0;
    final sets = [for (final c in money) '$c = ROUND($c * ?, $digits)'];
    final args = <Object?>[for (final _ in money) multiplier];
    final where = [_personalWhere(cols)];
    final whereArgs = <Object?>[];
    final hasCurrency = cols.contains('currency');
    if (hasCurrency) {
      sets.add('currency = ?');
      args.add(currencyOut);
      // A row in some third currency was never in the old main currency; it is
      // left alone rather than multiplied by the wrong rate.
      where.add("(currency IS NULL OR currency = '' OR currency = ?)");
      whereArgs.add(currencyIn);
    }
    if (extraWhere != null) {
      where.add(extraWhere);
      whereArgs.addAll(extraArgs);
    }
    return db.rawUpdate(
      'UPDATE ${t.name} SET ${sets.join(', ')} WHERE ${where.join(' AND ')}',
      [...args, ...whereArgs],
    );
  }

  /// Converts everything and switches the main currency to [to]. Returns the
  /// number of rows changed.
  Future<int> convert({
    required String from,
    required String to,
    required double multiplier,
  }) async {
    if (from == to ||
        multiplier <= 0 ||
        multiplier.isNaN ||
        multiplier.isInfinite) {
      throw ArgumentError(
        'A conversion needs two currencies and a rate above 0',
      );
    }
    final db = await _database;
    final digits = CurrencySpec.byCode(to).decimalDigits;

    // The old amounts first, so a failure later leaves a way back.
    final snapshot = <String, Map<String, Map<String, Object?>>>{};
    for (final t in _moneyTables) {
      final cols = await _columns(db, t.name);
      if (cols.isEmpty) continue;
      final money = t.columns.where(cols.contains).toList();
      if (money.isEmpty) continue;
      final rows = await db.query(
        t.name,
        columns: ['id', ...money, if (cols.contains('currency')) 'currency'],
        where: _personalWhere(cols),
      );
      snapshot[t.name] = {
        for (final r in rows)
          r['id'] as String: {
            for (final e in r.entries)
              if (e.key != 'id') e.key: e.value,
          },
      };
    }
    final file = await _undoFile();
    final written = jsonEncode({
      'from': from,
      'to': to,
      'multiplier': multiplier,
      'at': DateTime.now().toIso8601String(),
      'tables': snapshot,
    });
    await file.writeAsString(written, flush: true);
    if (await file.readAsString() != written) {
      throw Exception('The backup before converting was not saved correctly');
    }

    var changed = 0;
    try {
      await db.transaction((txn) async {
        for (final t in _moneyTables) {
          changed += await _multiply(
            txn,
            t,
            multiplier,
            digits,
            currencyIn: from,
            currencyOut: to,
          );
        }
      });
    } catch (_) {
      await file.delete();
      rethrow;
    }

    // Balances follow the rounded entries.
    await DBService.instance.recalculateAccountBalances();
    await CurrencyService.instance.setCurrency(to);
    _announceChange();
    return changed;
  }

  /// The conversion that can still be undone, or null.
  Future<ConversionRecord?> pendingUndo({DateTime? now}) async {
    try {
      final file = await _undoFile();
      if (!await file.exists()) return null;
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final at = DateTime.parse(j['at'] as String);
      if ((now ?? DateTime.now()).difference(at) > undoWindow) return null;
      return ConversionRecord(
        from: j['from'] as String,
        to: j['to'] as String,
        multiplier: (j['multiplier'] as num).toDouble(),
        at: at,
      );
    } catch (_) {
      return null;
    }
  }

  /// Puts the old amounts back. Entries made after the conversion are in the
  /// new currency, so those are converted back by the inverse rate.
  Future<bool> undo() async {
    final file = await _undoFile();
    if (!await file.exists()) return false;
    final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final from = j['from'] as String;
    final to = j['to'] as String;
    final multiplier = (j['multiplier'] as num).toDouble();
    final tables = j['tables'] as Map<String, dynamic>;
    final db = await _database;
    final digitsBack = CurrencySpec.byCode(from).decimalDigits;

    await db.transaction((txn) async {
      for (final t in _moneyTables) {
        final saved = (tables[t.name] as Map<String, dynamic>?) ?? {};
        final cols = await _columns(txn, t.name);
        if (cols.isEmpty) continue;

        // Convert every row back by the inverse rate (this is what puts the
        // entries made after the conversion right), then give the rows that
        // were there before their exact old values.
        await _multiply(
          txn,
          t,
          1 / multiplier,
          digitsBack,
          currencyIn: to,
          currencyOut: from,
        );

        // Everything that was there: its exact old values.
        for (final e in saved.entries) {
          final values = (e.value as Map<String, dynamic>);
          if (values.isEmpty) continue;
          await txn.update(
            t.name,
            {for (final v in values.entries) v.key: v.value},
            where: 'id = ?',
            whereArgs: [e.key],
          );
        }
      }
    });

    await DBService.instance.recalculateAccountBalances();
    await CurrencyService.instance.setCurrency(from);
    await file.delete();
    _announceChange();
    return true;
  }

  /// Every amount changed, so open screens must reload instead of showing
  /// the old numbers next to the new symbol.
  void _announceChange() {
    for (final table in const [
      'transactions',
      'accounts',
      'goals',
      'budgets',
    ]) {
      RealtimeSyncService.instance.notifyLocalChange(
        table: table,
        id: 'currency-conversion',
      );
    }
  }

  /// Gives up the undo (the person is happy with the new currency).
  Future<void> dismissUndo() async {
    final file = await _undoFile();
    if (await file.exists()) await file.delete();
  }
}
