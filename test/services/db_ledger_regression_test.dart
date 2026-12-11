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

  test(
    'deleting one transfer leg deletes its paired counterpart and restores both accounts',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_a',
          name: 'Bank A',
          type: 'bank',
          balance: 800000,
          openingBalance: 1000000,
          createdAt: now,
        ),
      );
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_b',
          name: 'Wallet B',
          type: 'ewallet',
          balance: 200000,
          openingBalance: 0,
          createdAt: now,
        ),
      );

      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_out',
          amount: 200000,
          currency: 'IDR',
          isIncome: false,
          type: 'transfer_out',
          category: 'Transfer',
          description: 'Transfer ke Wallet B',
          date: now,
          createdAt: now,
          accountId: 'acc_a',
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_in',
          amount: 200000,
          currency: 'IDR',
          isIncome: true,
          type: 'transfer_in',
          category: 'Transfer',
          description: 'Transfer dari Bank A',
          date: now,
          createdAt: now,
          accountId: 'acc_b',
        ),
      );

      await DBService.instance.deleteTransaction('tx_out');

      expect(await DBService.instance.getTransactionById('tx_out'), isNull);
      expect(await DBService.instance.getTransactionById('tx_in'), isNull);
      final accA = await DBService.instance.getAccount('acc_a');
      final accB = await DBService.instance.getAccount('acc_b');
      expect(accA?.balance, 1000000);
      expect(accB?.balance, 0);
    },
  );

  Future<void> twoAccounts(DateTime now) async {
    await DBService.instance.insertAccount(
      Account(
        id: 'acc_a',
        name: 'Bank A',
        type: 'bank',
        balance: 600000,
        openingBalance: 1000000,
        createdAt: now,
      ),
    );
    await DBService.instance.insertAccount(
      Account(
        id: 'acc_b',
        name: 'Wallet B',
        type: 'ewallet',
        balance: 400000,
        openingBalance: 0,
        createdAt: now,
      ),
    );
  }

  TransactionModel leg(
    String id, {
    required bool out,
    required DateTime date,
    String? transferId,
  }) => TransactionModel(
    id: id,
    amount: 200000,
    currency: 'IDR',
    isIncome: !out,
    type: out ? 'transfer_out' : 'transfer_in',
    category: 'Transfer',
    date: date,
    createdAt: date,
    accountId: out ? 'acc_a' : 'acc_b',
    transferId: transferId,
  );

  test(
    'a transferId finds the other half even when the times are far apart',
    () async {
      final now = DateTime.now();
      await twoAccounts(now);
      // Half an hour apart: the old amount+time matching could not pair these.
      await DBService.instance.insertTransaction(
        leg('t1_out', out: true, date: now, transferId: 'pair-1'),
      );
      await DBService.instance.insertTransaction(
        leg(
          't1_in',
          out: false,
          date: now.add(const Duration(minutes: 30)),
          transferId: 'pair-1',
        ),
      );

      await DBService.instance.deleteTransaction('t1_out');

      expect(await DBService.instance.getTransactionById('t1_in'), isNull);
    },
  );

  test('with a transferId, an identical twin transfer is left alone', () async {
    final now = DateTime.now();
    await twoAccounts(now);
    // Two identical transfers at the same moment: only the linked half goes.
    await DBService.instance.insertTransaction(
      leg('a_out', out: true, date: now, transferId: 'pair-a'),
    );
    await DBService.instance.insertTransaction(
      leg('b_out', out: true, date: now, transferId: 'pair-b'),
    );
    await DBService.instance.insertTransaction(
      leg('b_in', out: false, date: now, transferId: 'pair-b'),
    );
    await DBService.instance.insertTransaction(
      leg('a_in', out: false, date: now, transferId: 'pair-a'),
    );

    await DBService.instance.deleteTransaction('a_out');

    expect(await DBService.instance.getTransactionById('a_in'), isNull);
    expect(await DBService.instance.getTransactionById('b_out'), isNotNull);
    expect(await DBService.instance.getTransactionById('b_in'), isNotNull);
  });

  test('the transferId survives a save and a read', () async {
    final now = DateTime.now();
    await twoAccounts(now);
    await DBService.instance.insertTransaction(
      leg('s_out', out: true, date: now, transferId: 'pair-s'),
    );
    final back = await DBService.instance.getTransactionById('s_out');
    expect(back?.transferId, 'pair-s');
  });

  test(
    'deleteMessage soft-deletes linked transactions and rolls back balance',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_cash',
          name: 'Cash',
          type: 'cash',
          balance: 450000,
          openingBalance: 500000,
          createdAt: now,
        ),
      );
      await DBService.instance.insertMessage(
        Message(id: 'msg_1', text: 'Beli makan 50rb', createdAt: now),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_msg_1',
          amount: 50000,
          currency: 'IDR',
          isIncome: false,
          type: 'expense',
          category: 'Makan',
          description: 'Beli makan',
          date: now,
          createdAt: now,
          accountId: 'acc_cash',
          messageId: 'msg_1',
        ),
      );

      await DBService.instance.deleteMessage('msg_1');

      expect(await DBService.instance.getTransactionById('tx_msg_1'), isNull);
      final acc = await DBService.instance.getAccount('acc_cash');
      expect(acc?.balance, 500000);
    },
  );

  test(
    'updateTransactionEdited updates account balances and increments version cleanly',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_1',
          name: 'Bank 1',
          type: 'bank',
          balance: 900000,
          openingBalance: 1000000,
          createdAt: now,
        ),
      );
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_2',
          name: 'Bank 2',
          type: 'bank',
          balance: 500000,
          openingBalance: 500000,
          createdAt: now,
        ),
      );
      final oldTx = TransactionModel(
        id: 'tx_edit',
        amount: 100000,
        currency: 'IDR',
        isIncome: false,
        type: 'expense',
        category: 'Belanja',
        description: 'Item lama',
        date: now,
        createdAt: now,
        accountId: 'acc_1',
      );
      await DBService.instance.insertTransaction(oldTx);

      final updatedTx = oldTx.copyWith(amount: 150000, accountId: 'acc_2');
      await DBService.instance.updateTransactionEdited(oldTx, updatedTx);

      final acc1 = await DBService.instance.getAccount('acc_1');
      final acc2 = await DBService.instance.getAccount('acc_2');
      expect(acc1?.balance, 1000000);
      expect(acc2?.balance, 350000);

      final row = (await db.query(
        'transactions',
        where: 'id = ?',
        whereArgs: ['tx_edit'],
      )).first;
      expect(row['version'], 2);
    },
  );

  test(
    'updateGoalProgress clears completedAt when rolled back below target',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertGoal(
        Goal(
          id: 'goal_1',
          name: 'Dana Darurat',
          targetAmount: 1000000,
          currentAmount: 800000,
          createdAt: now,
        ),
      );

      await DBService.instance.updateGoalProgress('goal_1', 200000);
      var g = await DBService.instance.getGoal('goal_1');
      expect(g?.currentAmount, 1000000);
      expect(g?.completedAt, isNotNull);

      await DBService.instance.updateGoalProgress('goal_1', -100000);
      g = await DBService.instance.getGoal('goal_1');
      expect(g?.currentAmount, 900000);
      expect(g?.completedAt, isNull);
    },
  );

  test(
    'recalculateAccountBalances includes goal deposits linked by goals.accountId',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_goal',
          name: 'Rekening Target',
          type: 'bank',
          balance: 0,
          openingBalance: 1000000,
          createdAt: now,
        ),
      );
      await DBService.instance.insertGoal(
        Goal(
          id: 'goal_linked',
          name: 'Rumah',
          targetAmount: 5000000,
          accountId: 'acc_goal',
          createdAt: now,
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_goal_dep',
          amount: 250000,
          currency: 'IDR',
          isIncome: true,
          type: 'income',
          category: 'Tabungan Goal',
          date: now,
          createdAt: now,
          goalId: 'goal_linked',
        ),
      );

      await DBService.instance.recalculateAccountBalances();
      final acc = await DBService.instance.getAccount('acc_goal');
      expect(acc?.balance, 1250000);
    },
  );

  test(
    'getDashboardStats excludes goal-linked withdrawals from topExpenseCategories',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_real_exp',
          amount: 45000,
          currency: 'IDR',
          isIncome: false,
          type: 'expense',
          category: 'Makan',
          date: now,
          createdAt: now,
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_goal_wd',
          amount: 300000,
          currency: 'IDR',
          isIncome: false,
          type: 'expense',
          category: 'Tarik Target',
          date: now,
          createdAt: now,
          goalId: 'goal_x',
        ),
      );

      final stats = await DBService.instance.getDashboardStats(
        start: DateTime(now.year, now.month, 1),
        end: DateTime(now.year, now.month + 1, 0, 23, 59, 59),
      );
      final top = stats['topExpenseCategories'] as List<Map<String, Object?>>;
      expect(top.map((e) => e['category']), ['Makan']);
    },
  );

  test('deleteGoldTransaction reverts gold_holdings grams', () async {
    final now = DateTime.now();
    await DBService.instance.insertGoldTransaction(
      GoldTransaction(
        id: 'gtx_buy_1',
        typeId: 'antam',
        txType: 'buy',
        mode: 'physical',
        grams: 2.5,
        pricePerGram: 1500000,
        totalValue: 3750000,
        date: now,
        createdAt: now,
      ),
    );

    var holdings = await DBService.instance.getGoldHoldings();
    expect(holdings.single.grams, closeTo(2.5, 0.0001));

    await DBService.instance.deleteGoldTransaction('gtx_buy_1');
    holdings = await DBService.instance.getGoldHoldings();
    expect(holdings.single.grams, closeTo(0.0, 0.0001));
  });

  test(
    'getSavingsSummaryByPeriod isolates personal and group rows and excludes soft deletes',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'sav_personal',
          amount: 100000,
          currency: 'IDR',
          isIncome: false,
          type: 'saving',
          category: 'Tabungan',
          date: now,
          createdAt: now,
          scope: 'personal',
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'sav_group_a',
          amount: 250000,
          currency: 'IDR',
          isIncome: false,
          type: 'saving',
          category: 'Tabungan',
          date: now,
          createdAt: now,
          scope: 'group',
          groupId: 'grp_a',
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'sav_group_a_deleted',
          amount: 500000,
          currency: 'IDR',
          isIncome: false,
          type: 'saving',
          category: 'Tabungan',
          date: now,
          createdAt: now,
          scope: 'group',
          groupId: 'grp_a',
        ),
      );
      await DBService.instance.deleteTransaction('sav_group_a_deleted');

      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

      final personal = await DBService.instance.getSavingsSummaryByPeriod(
        start: start,
        end: end,
        period: 'all',
      );
      final groupA = await DBService.instance.getSavingsSummaryByPeriod(
        start: start,
        end: end,
        period: 'all',
        groupId: 'grp_a',
      );

      expect(personal.single['net'], 100000);
      expect(groupA.single['net'], 250000);
    },
  );
}
