import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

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

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_goals_gold_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    d = DBService.instance;
    db = await d.database;
  });

  setUp(() async {
    for (final t in [
      'transactions',
      'accounts',
      'goals',
      'categories',
      'gold_types',
      'gold_transactions',
      'gold_holdings',
    ]) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  Goal goal(String id, {double target = 1000, bool active = true}) => Goal(
    id: id,
    name: 'Target $id',
    targetAmount: target,
    createdAt: DateTime(2026),
    isActive: active,
  );

  group('goals', () {
    test(
      'progress adds up, completes at the target and reopens on rollback',
      () async {
        await d.insertGoal(goal('g1'));
        await d.updateGoalProgress('g1', 400);
        var g = (await d.getGoal('g1'))!;
        expect(g.currentAmount, 400);
        expect(g.completedAt, isNull);

        await d.updateGoalProgress('g1', 600);
        g = (await d.getGoal('g1'))!;
        expect(g.currentAmount, 1000);
        expect(g.completedAt, isNotNull);

        await d.updateGoalProgress('g1', -300);
        g = (await d.getGoal('g1'))!;
        expect(g.currentAmount, 700);
        expect(g.completedAt, isNull);
      },
    );

    test('progress on a missing goal changes nothing', () async {
      await d.updateGoalProgress('nope', 50);
      expect(await d.getGoals(activeOnly: false), isEmpty);
    });

    test('updating renames; deleting hides it from the list', () async {
      await d.insertGoal(goal('g1'));
      await d.insertGoal(goal('g2'));
      await d.updateGoal(
        Goal(
          id: 'g1',
          name: 'Haji',
          targetAmount: 5000,
          createdAt: DateTime(2026),
        ),
      );
      expect((await d.getGoal('g1'))!.name, 'Haji');

      await d.deleteGoal('g2');
      final left = await d.getGoals(activeOnly: false);
      expect(left.map((g) => g.id), ['g1']);
    });

    test(
      'a deleted goal is not found by id and takes no more deposits',
      () async {
        await d.insertGoal(goal('gone'));
        await d.deleteGoal('gone');
        expect(await d.getGoal('gone'), isNull);
        await d.updateGoalProgress('gone', 100);
        expect(await d.getGoal('gone'), isNull);
      },
    );

    test('inactive goals only show when asked for', () async {
      await d.insertGoal(goal('on'));
      await d.insertGoal(goal('off', active: false));
      expect((await d.getGoals()).map((g) => g.id), ['on']);
      expect((await d.getGoals(activeOnly: false)).map((g) => g.id).toSet(), {
        'on',
        'off',
      });
    });

    test('insertGoalIfNameMissing does not duplicate a name', () async {
      expect(await d.insertGoalIfNameMissing(goal('a')), isTrue);
      final again = Goal(
        id: 'b',
        name: 'Target a',
        targetAmount: 1,
        createdAt: DateTime(2026),
      );
      expect(await d.insertGoalIfNameMissing(again), isFalse);
      expect(await d.getGoals(activeOnly: false), hasLength(1));
    });
  });

  group('gold', () {
    GoldType type(String id, double price) => GoldType(
      id: id,
      name: 'Emas $id',
      pricePerGram: price,
      currency: 'IDR',
      createdAt: DateTime(2026),
    );
    GoldHolding holding(String id, String typeId, double grams) => GoldHolding(
      id: id,
      typeId: typeId,
      grams: grams,
      purchasePrice: 900000,
      createdAt: DateTime(2026),
    );

    test('summary multiplies grams by each type\'s price', () async {
      await d.insertGoldType(type('antam', 1500000));
      await d.insertGoldType(type('ubs', 1400000));
      await d.upsertGoldHolding(holding('h1', 'antam', 2));
      await d.upsertGoldHolding(holding('h2', 'ubs', 1.5));
      final s = await d.getGoldSummary();
      expect(s['grams'], 3.5);
      expect(s['value'], 2 * 1500000 + 1.5 * 1400000);
    });

    test('a price change flows into the summary', () async {
      await d.insertGoldType(type('antam', 1000000));
      await d.upsertGoldHolding(holding('h1', 'antam', 1));
      await d.updateGoldType(type('antam', 1200000));
      expect((await d.getGoldSummary())['value'], 1200000);
    });

    test('upserting a holding twice keeps one row', () async {
      await d.insertGoldType(type('antam', 1000000));
      await d.upsertGoldHolding(holding('h1', 'antam', 1));
      await d.upsertGoldHolding(holding('h1', 'antam', 3));
      final all = await d.getGoldHoldings();
      expect(all, hasLength(1));
      expect(all.single.grams, 3);
    });

    test(
      'deleting a holding or a type removes it from lists and summary',
      () async {
        await d.insertGoldType(type('antam', 1000000));
        await d.insertGoldType(type('ubs', 1000000));
        await d.upsertGoldHolding(holding('h1', 'antam', 1));
        await d.upsertGoldHolding(holding('h2', 'ubs', 2));

        await d.deleteGoldHolding('h1');
        expect((await d.getGoldHoldings()).map((h) => h.id), ['h2']);
        expect((await d.getGoldSummary())['grams'], 2);

        await d.deleteGoldType('ubs');
        expect((await d.getGoldTypes()).map((t) => t.id), ['antam']);
      },
    );

    test('transactions are stored and can be filtered by type', () async {
      await d.insertGoldType(type('antam', 1000000));
      await d.insertGoldType(type('ubs', 1000000));
      GoldTransaction tx(String id, String typeId) => GoldTransaction(
        id: id,
        typeId: typeId,
        txType: 'buy',
        mode: 'physical',
        grams: 1,
        pricePerGram: 1000000,
        totalValue: 1000000,
        date: DateTime(2026, 1, 5),
        createdAt: DateTime(2026, 1, 5),
      );
      await d.insertGoldTransaction(tx('t1', 'antam'));
      await d.insertGoldTransaction(tx('t2', 'ubs'));
      expect(await d.getGoldTransactions(), hasLength(2));
      final onlyAntam = await d.getGoldTransactions(typeId: 'antam');
      expect(onlyAntam.map((t) => t.id), ['t1']);
    });
  });

  group('accounts and categories', () {
    test('updating an account renames it; deleting removes it', () async {
      await d.insertAccount(
        Account(id: 'a1', name: 'BRI', type: 'bank', createdAt: DateTime(2026)),
      );
      await d.updateAccount(
        Account(
          id: 'a1',
          name: 'BRI Utama',
          type: 'bank',
          createdAt: DateTime(2026),
        ),
      );
      expect((await d.getAccounts()).map((a) => a.name), contains('BRI Utama'));
      await d.deleteAccount('a1');
      expect((await d.getAccounts()).map((a) => a.id), isNot(contains('a1')));
    });

    test('updating a category keeps one row with the new keywords', () async {
      final c = Category(
        id: 'warteg',
        name: 'Warteg',
        type: 'expense',
        keywords: 'warteg',
        createdAt: DateTime(2026),
      );
      await d.insertCategory(c);
      await d.updateCategory(
        Category(
          id: 'warteg',
          name: 'Warteg',
          type: 'expense',
          keywords: 'warteg,warung',
          createdAt: DateTime(2026),
        ),
      );
      final rows = (await d.getCategories()).where((x) => x.name == 'Warteg');
      expect(rows, hasLength(1));
      expect(rows.single.keywords, contains('warung'));
    });
  });

  group('clearing data', () {
    test('clearPersonalData wipes entries and zeroes balances', () async {
      await d.insertAccount(
        Account(
          id: 'a1',
          name: 'BRI',
          type: 'bank',
          balance: 500000,
          openingBalance: 500000,
          createdAt: DateTime(2026),
        ),
      );
      await d.insertTransaction(
        TransactionModel(
          id: 't1',
          amount: 10000,
          currency: 'IDR',
          category: 'Umum',
          description: 'x',
          date: DateTime.now(),
          createdAt: DateTime.now(),
          isIncome: false,
          type: 'expense',
          accountId: 'a1',
        ),
      );
      await d.clearPersonalData();
      expect(await d.getRecentTransactions(10), isEmpty);
      final acct = (await d.getAccounts()).where((a) => a.id == 'a1');
      for (final a in acct) {
        expect(a.balance, 0);
      }
    });

    test('clearAllLocalData empties goals and entries', () async {
      await d.insertGoal(goal('g1'));
      await d.clearAllLocalData();
      expect(await d.getGoals(activeOnly: false), isEmpty);
    });
  });
}
