import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/notification_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  late Directory tmpDir;
  late Database db;
  late DBService d;
  final calls = <MethodCall>[];
  final svc = SmartNotificationService.instance;
  final now = DateTime.now();
  // Mid-month dates that always belong to the month they are meant for.
  final thisMonth = DateTime(now.year, now.month, 1, 12);
  final lastMonth = DateTime(now.year, now.month - 1, 10, 12);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            calls.add(call);
            return call.method == 'initialize' ||
                    call.method.startsWith('request')
                ? true
                : null;
          },
        );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_insights_more_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    d = DBService.instance;
    db = await d.database;
  });

  setUp(() async {
    calls.clear();
    for (final t in [
      'transactions',
      'goals',
      'budgets',
      'accounts',
      'recurring_rules',
    ]) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  Future<void> add(
    String id,
    double amount, {
    required bool income,
    String category = 'Umum',
    DateTime? date,
  }) => d.insertTransaction(
    TransactionModel(
      id: id,
      amount: amount,
      currency: 'IDR',
      category: category,
      description: id,
      date: date ?? thisMonth,
      createdAt: date ?? thisMonth,
      isIncome: income,
      type: income ? 'income' : 'expense',
    ),
  );

  Future<List<String>> titles() async =>
      (await svc.generateInsights()).map((i) => i.title).toList();

  group('spending compared with last month', () {
    test('a jump of more than 20% is flagged as high priority', () async {
      await add('old', 100000, income: false, date: lastMonth);
      await add('new', 150000, income: false);
      final list = await svc.generateInsights();
      final up = list.singleWhere(
        (i) => i.title == 'Pengeluaran Naik Signifikan',
      );
      expect(up.type, InsightType.warning);
      expect(up.priority, InsightPriority.high);
      expect(up.message, contains('50%'));
    });

    test('a drop of more than 15% is praised', () async {
      await add('old', 200000, income: false, date: lastMonth);
      await add('new', 100000, income: false);
      expect(await titles(), contains('Pengeluaran Menurun!'));
    });

    test('a small change says nothing', () async {
      await add('old', 100000, income: false, date: lastMonth);
      await add('new', 105000, income: false);
      final t = await titles();
      expect(t, isNot(contains('Pengeluaran Naik Signifikan')));
      expect(t, isNot(contains('Pengeluaran Menurun!')));
    });
  });

  group('categories', () {
    test('one category over 30% of spending is named', () async {
      await add('a', 700000, income: false, category: 'Makanan');
      await add('b', 100000, income: false, category: 'Transport');
      expect(await titles(), contains('Kategori Terbesar: Makanan'));
    });

    test('evenly spread spending names no category', () async {
      for (final (i, c) in ['A', 'B', 'C', 'D', 'E'].indexed) {
        await add('x$i', 100000, income: false, category: c);
      }
      expect(
        (await titles()).where((t) => t.startsWith('Kategori Terbesar')),
        isEmpty,
      );
    });
  });

  group('budgets', () {
    Future<void> budget(double limit) => d.upsertBudget(
      Budget(
        id: 'b1',
        category: 'Makanan',
        limitAmount: limit,
        createdAt: DateTime(2026),
      ),
    );

    test('an exceeded budget is a high-priority warning', () async {
      await budget(100000);
      await add('a', 150000, income: false, category: 'Makanan');
      final list = await svc.generateInsights();
      final b = list.singleWhere((i) => i.title.contains('Terlampaui'));
      expect(b.title, 'Anggaran Makanan Terlampaui');
      expect(b.priority, InsightPriority.high);
    });

    test('a nearly used budget warns before it is exceeded', () async {
      await budget(100000);
      await add('a', 90000, income: false, category: 'Makanan');
      expect(await titles(), contains('Anggaran Makanan Hampir Habis'));
    });

    test('a budget with room left says nothing', () async {
      await budget(1000000);
      await add('a', 90000, income: false, category: 'Makanan');
      expect((await titles()).where((t) => t.startsWith('Anggaran')), isEmpty);
    });
  });

  group('bills', () {
    Future<void> bill(String id, DateTime due) => d.upsertRecurringRule(
      RecurringRule(
        id: id,
        title: 'Listrik',
        amount: 300000,
        nextDueDate: due,
        createdAt: DateTime(2026),
      ),
    );

    test('an overdue bill is a high-priority warning', () async {
      await bill('r1', DateTime(now.year, now.month, now.day - 2));
      expect(await titles(), contains('Tagihan Terlambat: Listrik'));
    });

    test('a bill due today is flagged', () async {
      await bill('r1', DateTime(now.year, now.month, now.day));
      expect(await titles(), contains('Jatuh Tempo Hari Ini: Listrik'));
    });

    test('a bill due in 2 days is an early heads-up', () async {
      await bill('r1', DateTime(now.year, now.month, now.day + 2));
      final list = await svc.generateInsights();
      final i = list.singleWhere(
        (i) => i.title == 'Segera Jatuh Tempo: Listrik',
      );
      expect(i.type, InsightType.info);
      expect(i.message, contains('2 hari'));
    });

    test('a bill far away is not mentioned', () async {
      await bill('r1', DateTime(now.year, now.month, now.day + 20));
      expect((await titles()).where((t) => t.contains('Listrik')), isEmpty);
    });
  });

  group('savings and cushion', () {
    test(
      'a low emergency fund against a regular salary is pointed out',
      () async {
        await add(
          's1',
          8000000,
          income: true,
          category: 'Gaji',
          date: lastMonth,
        );
        await add('s2', 8000000, income: true, category: 'Gaji');
        await d.insertAccount(
          Account(
            id: 'a1',
            name: 'BCA',
            type: 'bank',
            balance: 1000000,
            openingBalance: 1000000,
            createdAt: DateTime(2026),
          ),
        );
        final list = await svc.generateInsights();
        final fund = list.singleWhere((i) => i.title == 'Dana Darurat');
        expect(fund.type, InsightType.warning);
        // 6 x the average monthly salary over the last three months.
        expect(fund.message, contains('Rp 32.000.000'));
      },
    );

    test('a big balance relative to salary suggests investing', () async {
      await add('s1', 1000000, income: true, category: 'Gaji', date: lastMonth);
      await d.insertAccount(
        Account(
          id: 'a1',
          name: 'BCA',
          type: 'bank',
          balance: 100000000,
          openingBalance: 100000000,
          createdAt: DateTime(2026),
        ),
      );
      expect(await titles(), contains('Pertimbangkan Investasi'));
    });

    test(
      'keeping 20% or more is highlighted; under 10% gets a nudge',
      () async {
        await add('i', 10000000, income: true, category: 'Gaji');
        await add('e', 2000000, income: false);
        expect(await titles(), contains('Rasio Menabung Bagus'));

        await db.delete('transactions');
        await add('i', 10000000, income: true, category: 'Gaji');
        await add('e', 9500000, income: false);
        expect(await titles(), contains('Rasio Menabung Rendah'));
      },
    );

    test('any recorded transaction gives a tracking-habit note', () async {
      await add('e', 20000, income: false);
      expect(await titles(), contains('Kebiasaan Transaksi'));
    });

    test('the most urgent insights come first', () async {
      await add('old', 100000, income: false, date: lastMonth);
      await add('new', 300000, income: false);
      final list = await svc.generateInsights();
      for (var i = 1; i < list.length; i++) {
        expect(
          list[i - 1].priority.index,
          greaterThanOrEqualTo(list[i].priority.index),
        );
      }
    });
  });

  group('showing notifications', () {
    test('a notification is handed to the system with its text', () async {
      await svc.showNotification(id: 7, title: 'Halo', body: 'Isi pesan');
      final show = calls.lastWhere((c) => c.method == 'show');
      expect(show.arguments['id'], 7);
      expect(show.arguments['title'], 'Halo');
      expect(show.arguments['body'], 'Isi pesan');
    });

    test('the daily insight shows the most urgent one', () async {
      await add('old', 100000, income: false, date: lastMonth);
      await add('new', 300000, income: false);
      await svc.showDailyInsight();
      final show = calls.lastWhere((c) => c.method == 'show');
      expect(show.arguments['title'], 'Pengeluaran Naik Signifikan');
    });

    test('with nothing to say no daily insight is shown', () async {
      await svc.showDailyInsight();
      expect(calls.where((c) => c.method == 'show'), isEmpty);
    });

    test('the daily reminder is scheduled and can be cancelled', () async {
      await svc.scheduleDailyInsights();
      final sched = calls.lastWhere((c) => c.method == 'periodicallyShow');
      expect(sched.arguments['id'], 1001);
      await svc.cancelDailyInsights();
      final cancel = calls.lastWhere((c) => c.method == 'cancel');
      expect(cancel.arguments['id'], 1001);
    });
  });
}
