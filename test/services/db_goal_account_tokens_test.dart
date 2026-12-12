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
    tmpDir = await Directory.systemTemp.createTemp('ckp_goal_tokens_');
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

  Goal linkedGoal(String id, {double current = 0}) => Goal(
    id: id,
    name: 'Haji',
    targetAmount: 1000,
    currentAmount: current,
    createdAt: DateTime(2026),
    accountId: 'bank',
  );

  Future<void> bank(double balance) => d.insertAccount(
    Account(
      id: 'bank',
      name: 'BRI',
      type: 'bank',
      balance: balance,
      openingBalance: balance,
      createdAt: DateTime(2026),
    ),
  );

  Future<double> bankBalance() async =>
      (await d.getAccounts()).firstWhere((a) => a.id == 'bank').balance;

  group('goals linked to an account', () {
    test('a deposit also raises the linked account balance', () async {
      await bank(500);
      await d.insertGoal(linkedGoal('g1'));
      await d.updateGoalProgress('g1', 200);
      expect(await bankBalance(), 700);
      expect((await d.getGoal('g1'))!.currentAmount, 200);
    });

    test('a withdrawal lowers the linked account balance', () async {
      await bank(500);
      await d.insertGoal(linkedGoal('g1', current: 300));
      await d.updateGoalProgress('g1', -100);
      expect(await bankBalance(), 400);
    });

    test(
      'deleting the goal takes its saved amount out of the account',
      () async {
        await bank(1000);
        await d.insertGoal(linkedGoal('g1', current: 300));
        await d.deleteGoal('g1');
        expect(await bankBalance(), 700);
        expect(await d.getGoal('g1'), isNull);
      },
    );

    test('deleting an empty goal leaves the account alone', () async {
      await bank(1000);
      await d.insertGoal(linkedGoal('g1'));
      await d.deleteGoal('g1');
      expect(await bankBalance(), 1000);
    });

    test(
      'deleting a goal whose account is gone still deletes the goal',
      () async {
        await d.insertGoal(linkedGoal('g1', current: 300));
        await d.deleteGoal('g1');
        expect(await d.getGoal('g1'), isNull);
      },
    );
  });

  group('keyword suggestions', () {
    Future<void> spend(String id, String category, String description) =>
        d.insertTransaction(
          TransactionModel(
            id: id,
            amount: 1000,
            currency: 'IDR',
            category: category,
            description: description,
            date: DateTime.now(),
            createdAt: DateTime.now(),
            isIncome: false,
            type: 'expense',
          ),
        );

    test('the most repeated words of a category come first', () async {
      await spend('1', 'Kopi', 'kopi susu gula aren');
      await spend('2', 'Kopi', 'kopi susu hangat');
      await spend('3', 'Kopi', 'kopi hitam');
      final tokens = await d.topTokensForCategory('Kopi');
      expect(tokens.first, 'kopi');
      expect(tokens.indexOf('susu'), lessThan(tokens.indexOf('hitam')));
    });

    test('short words and stopwords are left out', () async {
      await spend('1', 'Kopi', 'kopi di dan ke yang');
      final tokens = await d.topTokensForCategory('Kopi');
      expect(tokens, contains('kopi'));
      for (final skip in ['di', 'dan', 'ke', 'yang']) {
        expect(tokens, isNot(contains(skip)));
      }
    });

    test('with no category match it falls back to descriptions', () async {
      await spend('1', 'Lain', 'bensin motor pertamax');
      final tokens = await d.topTokensForCategory('bensin');
      expect(tokens, contains('pertamax'));
    });

    test('with no category every description counts', () async {
      await spend('1', 'A', 'sate ayam');
      await spend('2', 'B', 'sate kambing');
      final tokens = await d.topTokensForCategory(null);
      expect(tokens.first, 'sate');
    });

    test('the limit is respected', () async {
      await spend('1', 'Kopi', 'satu dua tiga empat lima enam tujuh delapan');
      expect(await d.topTokensForCategory('Kopi', limit: 3), hasLength(3));
    });

    test('a built-in category brings its own keywords', () async {
      final tokens = await d.topTokensForCategory('Makanan');
      expect(tokens, isNotEmpty);
    });
  });
}
