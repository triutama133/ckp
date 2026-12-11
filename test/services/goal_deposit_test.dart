import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/goal_deposit.dart';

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

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_ledger_reg_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    for (final table in [
      'transactions',
      'messages',
      'accounts',
      'goals',
      'gold_transactions',
      'gold_holdings',
    ]) {
      await db.delete(table);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  Account acct(String id, String name, double bal, {String type = 'bank'}) =>
      Account(
        id: id,
        name: name,
        type: type,
        balance: bal,
        openingBalance: bal,
        createdAt: DateTime.now(),
      );

  Goal goal({String? groupId}) => Goal(
    id: 'g1',
    name: 'Liburan',
    targetAmount: 1000000,
    createdAt: DateTime.now(),
    scope: groupId == null ? 'personal' : 'group',
    groupId: groupId,
  );

  test('a deposit comes out of the account and into the goal', () async {
    final bank = acct('a1', 'BCA', 500000);
    await DBService.instance.insertAccount(bank);
    final g = goal();
    await DBService.instance.insertGoal(g);

    await GoalDeposit.record(g, [DepositPart(bank, 200000)]);

    expect((await DBService.instance.getAccount('a1'))!.balance, 300000);
    expect((await DBService.instance.getGoal('g1'))!.currentAmount, 200000);
    final txs = await DBService.instance.getRecentTransactions(10);
    expect(txs.map((t) => t.type).toSet(), {'transfer_out', 'transfer_in'});
    // Neither leg is income or spending.
    expect(txs.where((t) => t.type == 'income'), isEmpty);
  });

  test('a deposit can be split across several accounts', () async {
    final a = acct('a1', 'BCA', 500000);
    final b = acct('a2', 'Kas', 100000, type: 'cash');
    await DBService.instance.insertAccount(a);
    await DBService.instance.insertAccount(b);
    final g = goal();
    await DBService.instance.insertGoal(g);

    await GoalDeposit.record(g, [
      DepositPart(a, 150000),
      DepositPart(b, 50000),
    ]);

    expect((await DBService.instance.getAccount('a1'))!.balance, 350000);
    expect((await DBService.instance.getAccount('a2'))!.balance, 50000);
    expect((await DBService.instance.getGoal('g1'))!.currentAmount, 200000);
  });

  test('deleting one leg of a deposit puts the money back', () async {
    final a = acct('a1', 'BCA', 500000);
    await DBService.instance.insertAccount(a);
    final g = goal();
    await DBService.instance.insertGoal(g);
    await GoalDeposit.record(g, [DepositPart(a, 200000)]);
    final out = (await DBService.instance.getRecentTransactions(
      10,
    )).firstWhere((t) => t.type == 'transfer_out');

    await DBService.instance.deleteTransaction(out.id);

    expect((await DBService.instance.getAccount('a1'))!.balance, 500000);
    expect((await DBService.instance.getGoal('g1'))!.currentAmount, 0);
  });

  test('only accounts of the goal space can be a source', () {
    final personal = acct('p', 'Pribadi', 1);
    final grp = Account(
      id: 'gr',
      name: 'Keluarga',
      type: 'bank',
      createdAt: DateTime.now(),
      scope: 'group',
      groupId: 'grp1',
    );
    final virtual = acct('v', 'Belum', 0, type: 'virtual');
    final all = [personal, grp, virtual];
    expect(GoalDeposit.sourceAccountsFor(goal(), all).map((a) => a.id), ['p']);
    expect(
      GoalDeposit.sourceAccountsFor(
        goal(groupId: 'grp1'),
        all,
      ).map((a) => a.id),
      ['gr'],
    );
  });

  test('suggestSplit fills accounts by balance and keeps the total', () {
    final a = acct('a1', 'A', 100000);
    final b = acct('a2', 'B', 100000);
    final parts = GoalDeposit.suggestSplit(150000, [a, b]);
    expect(parts.map((p) => p.amount), [100000, 50000]);
    // Not enough money anywhere: the rest still lands on the first account.
    final over = GoalDeposit.suggestSplit(300000, [a, b]);
    expect(over.fold<double>(0, (s, p) => s + p.amount), 300000);
  });

  test('chat deposit takes the account named in the sentence', () async {
    await DBService.instance.insertAccount(acct('a1', 'BCA', 500000));
    await DBService.instance.insertAccount(
      acct('a2', 'Kas', 900000, type: 'cash'),
    );
    await DBService.instance.insertGoal(goal());

    final res = await ChatCommandService.executeCommand({
      'intent': 'goal_action',
      'goalName': 'liburan',
      'raw': 'nabung target liburan 100rb dari bca',
      'amount': 100000.0,
    }, messageId: 'm1');

    expect(res.handled, isTrue);
    expect(res.replyText, contains('BCA'));
    expect((await DBService.instance.getAccount('a1'))!.balance, 400000);
    expect((await DBService.instance.getAccount('a2'))!.balance, 900000);
    expect((await DBService.instance.getGoal('g1'))!.currentAmount, 100000);
  });

  test('chat deposit without a named account uses the fullest one', () async {
    await DBService.instance.insertAccount(acct('a1', 'BCA', 500000));
    await DBService.instance.insertAccount(
      acct('a2', 'Kas', 900000, type: 'cash'),
    );
    await DBService.instance.insertGoal(goal());

    await ChatCommandService.executeCommand({
      'intent': 'goal_action',
      'goalName': 'liburan',
      'raw': 'nabung target liburan 100rb',
      'amount': 100000.0,
    }, messageId: 'm2');

    expect((await DBService.instance.getAccount('a2'))!.balance, 800000);
    expect((await DBService.instance.getAccount('a1'))!.balance, 500000);
  });
}
