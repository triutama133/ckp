import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/currency_conversion_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

class _Paths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String d;
  _Paths(this.d);
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  sqfliteFfiInit();

  late Directory tmp;
  late Database db;
  late CurrencyConversionService svc;

  setUpAll(() async {
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'k',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmp = await Directory.systemTemp.createTemp('ckp_conv_');
    PathProviderPlatform.instance = _Paths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    svc = CurrencyConversionService();
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<void> seed() async {
    for (final t in [
      'transactions',
      'accounts',
      'goals',
      'budgets',
      'ious',
      'installments',
      'recurring_rules',
    ]) {
      await db.delete(t);
    }
    await CurrencyService.instance.setCurrency('IDR');
    final now = DateTime(2026, 12, 13).millisecondsSinceEpoch;
    await db.insert('accounts', {
      'id': 'bca',
      'name': 'BCA',
      'type': 'bank',
      // 1.700.000 + 80.000 - 82.000 - 140.000 - 5 (the stray USD entry counts
      // as 5 in the sum, as it always has).
      'balance': 1557995,
      'openingBalance': 1700000,
      'createdAt': now,
      'scope': 'personal',
    });
    await db.insert('accounts', {
      'id': 'grp_acc',
      'name': 'Kas Grup',
      'type': 'bank',
      'balance': 500000,
      'openingBalance': 750000,
      'createdAt': now,
      'scope': 'group',
      'groupId': 'g1',
    });
    Future<void> tx(
      String id,
      double amount,
      bool income, {
      String currency = 'IDR',
      String? groupId,
      String account = 'bca',
    }) => db.insert('transactions', {
      'id': id,
      'amount': amount,
      'currency': currency,
      'isIncome': income ? 1 : 0,
      'type': income ? 'income' : 'expense',
      'accountId': account,
      'date': now,
      'createdAt': now,
      'scope': groupId == null ? 'personal' : 'group',
      'groupId': groupId,
    });
    await tx('t1', 82000, false);
    await tx('t2', 140000, false);
    await tx('t3', 80000, true);
    await tx('g1', 250000, false, groupId: 'g1', account: 'grp_acc');
    await tx('old_usd', 5, false, currency: 'USD');
    await db.insert('budgets', {
      'id': 'b1',
      'category': 'Food & Drinks',
      'limitAmount': 1640000,
      'period': 'monthly',
      'scope': 'personal',
      'createdAt': now,
    });
    await db.insert('ious', {
      'id': 'i1',
      'direction': 'receivable',
      'person': 'Budi',
      'amount': 164000,
      'paidAmount': 82000,
      'currency': 'IDR',
      'scope': 'personal',
      'status': 'open',
      'createdAt': now,
    });
  }

  Future<double> amountOf(String table, String id, String col) async =>
      ((await db.query(table, where: 'id = ?', whereArgs: [id])).first[col]
              as num)
          .toDouble();

  test('previews the counts and the balance before and after', () async {
    await seed();
    final p = await svc.preview(1 / 16400, 'USD');
    expect(p.transactions, 4); // 3 + the stray USD one, group row excluded
    expect(p.accounts, 1);
    expect(p.balanceBefore, 1557995);
    expect(p.balanceAfter, closeTo(95.0, 0.01));
    expect(p.isEmpty, isFalse);
  });

  test('converts personal money, labels, and leaves groups alone', () async {
    await seed();
    final changed = await svc.convert(
      from: 'IDR',
      to: 'USD',
      multiplier: 1 / 16400,
    );
    expect(changed, greaterThan(0));

    expect(await amountOf('transactions', 't1', 'amount'), 5);
    expect(
      await amountOf('transactions', 't2', 'amount'),
      closeTo(8.54, 0.001),
    );
    expect(await amountOf('budgets', 'b1', 'limitAmount'), 100);
    expect(await amountOf('ious', 'i1', 'amount'), 10);
    expect(await amountOf('ious', 'i1', 'paidAmount'), 5);
    final t1 = (await db.query('transactions', where: "id = 't1'")).first;
    expect(t1['currency'], 'USD');
    expect(CurrencyService.instance.code, 'USD');

    // Group rows are shared with other people: untouched.
    expect(await amountOf('transactions', 'g1', 'amount'), 250000);
    final g = (await db.query('transactions', where: "id = 'g1'")).first;
    expect(g['currency'], 'IDR');
    expect(await amountOf('accounts', 'grp_acc', 'balance'), 500000);
    // A row already in another currency was never rupiah: left as it was.
    expect(await amountOf('transactions', 'old_usd', 'amount'), 5);
  });

  test('the balance follows the converted entries', () async {
    await seed();
    await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
    final bal = await amountOf('accounts', 'bca', 'balance');
    final opening = await amountOf('accounts', 'bca', 'openingBalance');
    // opening + income - expense of the converted entries (the stray USD
    // entry is not counted in rupiah either way).
    final expected =
        opening + 80000 / 16400 - 82000 / 16400 - 140000 / 16400 - 5;
    expect(bal, closeTo(expected, 0.05));
  });

  test(
    'open screens are told to reload after a switch and after an undo',
    () async {
      await seed();
      final events = <RealtimeChangeEvent>[];
      final sub = RealtimeSyncService.instance.onChange.listen(events.add);
      await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
      await Future<void>.delayed(Duration.zero);
      expect(
        events.map((e) => e.table),
        containsAll(['transactions', 'accounts']),
      );
      events.clear();
      await svc.undo();
      await Future<void>.delayed(Duration.zero);
      expect(
        events.map((e) => e.table),
        containsAll(['transactions', 'accounts']),
      );
      await sub.cancel();
    },
  );

  test('undo puts the exact old numbers back', () async {
    await seed();
    await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
    final pending = await svc.pendingUndo();
    expect(pending, isNotNull);
    expect(pending!.from, 'IDR');
    expect(pending.to, 'USD');

    expect(await svc.undo(), isTrue);
    expect(CurrencyService.instance.code, 'IDR');
    expect(await amountOf('transactions', 't2', 'amount'), 140000);
    expect(await amountOf('budgets', 'b1', 'limitAmount'), 1640000);
    expect(await amountOf('ious', 'i1', 'paidAmount'), 82000);
    final t = (await db.query('transactions', where: "id = 't1'")).first;
    expect(t['currency'], 'IDR');
    expect(await amountOf('transactions', 'g1', 'amount'), 250000);
    expect(await amountOf('accounts', 'bca', 'balance'), 1557995);
    expect(await amountOf('accounts', 'bca', 'openingBalance'), 1700000);
    expect(await svc.pendingUndo(), isNull);
  });

  test('an entry made after converting is converted back by undo', () async {
    await seed();
    await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
    await db.insert('transactions', {
      'id': 'after',
      'amount': 10, // $10 recorded in the new currency
      'currency': 'USD',
      'isIncome': 0,
      'type': 'expense',
      'accountId': 'bca',
      'date': DateTime(2026, 12, 14).millisecondsSinceEpoch,
      'createdAt': DateTime(2026, 12, 14).millisecondsSinceEpoch,
      'scope': 'personal',
    });
    await svc.undo();
    expect(await amountOf('transactions', 'after', 'amount'), 164000);
    final t = (await db.query('transactions', where: "id = 'after'")).first;
    expect(t['currency'], 'IDR');
  });

  test('the undo is offered for a week only, and can be dismissed', () async {
    await seed();
    await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
    expect(
      await svc.pendingUndo(now: DateTime.now().add(const Duration(days: 8))),
      isNull,
    );
    await svc.dismissUndo();
    expect(await svc.pendingUndo(), isNull);
    expect(await svc.undo(), isFalse);
  });

  test('refuses a nonsense conversion before touching anything', () async {
    await seed();
    for (final m in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        () => svc.convert(from: 'IDR', to: 'USD', multiplier: m),
        throwsArgumentError,
      );
    }
    expect(
      () => svc.convert(from: 'IDR', to: 'IDR', multiplier: 1),
      throwsArgumentError,
    );
    expect(await amountOf('transactions', 't1', 'amount'), 82000);
  });

  test(
    'converting to a currency with more value per unit rounds to cents',
    () async {
      await seed();
      await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
      // 140000 / 16400 = 8.5365...: kept to 2 decimals.
      expect(await amountOf('transactions', 't2', 'amount'), 8.54);
    },
  );

  test('USD to IDR multiplies up and drops the cents', () async {
    await seed();
    await svc.convert(from: 'IDR', to: 'USD', multiplier: 1 / 16400);
    await svc.dismissUndo();
    await svc.convert(from: 'USD', to: 'IDR', multiplier: 16400);
    expect(await amountOf('transactions', 't1', 'amount'), 82000);
    final t = (await db.query('transactions', where: "id = 't1'")).first;
    expect(t['currency'], 'IDR');
  });
}
