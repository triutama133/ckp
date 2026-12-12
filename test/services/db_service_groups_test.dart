import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/models/account.dart';
import 'package:catatan_keuangan_pintar/models/budget.dart';
import 'package:catatan_keuangan_pintar/models/gold_holding.dart';
import 'package:catatan_keuangan_pintar/models/gold_transaction.dart';
import 'package:catatan_keuangan_pintar/models/gold_type.dart';
import 'package:catatan_keuangan_pintar/models/goal.dart';
import 'package:catatan_keuangan_pintar/models/group.dart';
import 'package:catatan_keuangan_pintar/models/group_member.dart';
import 'package:catatan_keuangan_pintar/models/recurring_rule.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/group_permissions.dart';

import '../helpers/fake_supabase.dart';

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
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;
  late DBService d;
  final now = DateTime(2026, 5, 1);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_db_groups_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    d = DBService.instance;
    db = await d.database;
  });

  setUp(() async {
    api.clearRoutes();
    api.clearRequests();
    for (final t in [
      'transactions',
      'messages',
      'accounts',
      'goals',
      'gold_types',
      'gold_transactions',
      'gold_holdings',
      'budgets',
      'recurring_rules',
      'group_members',
      'group_invites',
      'groups',
    ]) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  Future<void> makeGroup() async {
    await d.insertGroup(
      Group(
        id: 'g1',
        name: 'Keluarga',
        createdAt: now,
        createdBy: 'local_user',
      ),
    );
    await d.insertGroupMember(
      GroupMember(
        id: 'm1',
        groupId: 'g1',
        userId: 'local_user',
        role: 'owner',
        status: 'accepted',
        joinedAt: now,
      ),
    );
    await d.insertGroupMember(
      GroupMember(
        id: 'm2',
        groupId: 'g1',
        userId: 'u2',
        role: 'member',
        status: 'accepted',
        joinedAt: now,
      ),
    );
  }

  group('Group membership', () {
    test('an owner cannot leave until ownership is handed over', () async {
      await makeGroup();
      await expectLater(d.leaveGroup('g1', 'local_user'), throwsException);
      expect((await d.getMemberByUser('g1', 'local_user'))!.role, 'owner');
    });

    test('a member leaves and no longer appears as a member', () async {
      await makeGroup();
      await d.leaveGroup('g1', 'u2');
      expect(await d.getMemberByUser('g1', 'u2'), isNull);
      expect(await d.getMemberByUser('g1', 'local_user'), isNotNull);
    });

    test('leaving a Group you are not in does nothing', () async {
      await makeGroup();
      await d.leaveGroup('g1', 'stranger');
      expect(await d.getMemberByUser('g1', 'u2'), isNotNull);
    });

    test('handing over ownership makes the old owner an admin', () async {
      await makeGroup();
      await d.transferOwnership('g1', 'm2');
      expect((await d.getMemberByUser('g1', 'u2'))!.role, 'owner');
      expect((await d.getMemberByUser('g1', 'local_user'))!.role, 'admin');
      final g = (await d.getGroups()).single;
      expect(g.createdBy, 'u2');
    });

    test('renaming a Group keeps it and changes the name', () async {
      await makeGroup();
      final g = (await d.getGroups()).single;
      await d.updateGroup(
        Group(
          id: g.id,
          name: 'Keluarga Besar',
          createdAt: g.createdAt,
          createdBy: g.createdBy,
        ),
      );
      expect((await d.getGroups()).single.name, 'Keluarga Besar');
    });

    test('deleting a Group hides it, its members and its money rows', () async {
      await makeGroup();
      await d.insertAccount(
        Account(
          id: 'ga',
          name: 'Kas',
          type: 'cash',
          balance: 100,
          openingBalance: 100,
          createdAt: now,
          scope: 'group',
          groupId: 'g1',
        ),
      );
      await d.deleteGroup('g1');
      expect(await d.getGroups(), isEmpty);
      expect(await d.getMemberByUser('g1', 'local_user'), isNull);
      expect(await d.getInvitesForGroup('g1'), isEmpty);
    });
  });

  group('Group data goes to the cloud as it is saved', () {
    test('a Group account is mirrored; a personal one is not', () async {
      await makeGroup();
      await d.insertAccount(
        Account(
          id: 'mine',
          name: 'Pribadi',
          type: 'cash',
          balance: 1,
          openingBalance: 1,
          createdAt: now,
        ),
      );
      await d.insertAccount(
        Account(
          id: 'ga',
          name: 'Kas',
          type: 'cash',
          balance: 100,
          openingBalance: 100,
          createdAt: now,
          scope: 'group',
          groupId: 'g1',
        ),
      );
      final sent = api.sent('POST', '/rest/v1/accounts').toList();
      expect(sent, isNotEmpty);
      final ids = [
        for (final r in sent)
          ...((r.json is List ? r.json : [r.json]) as List).map(
            (e) => (e as Map)['id'],
          ),
      ];
      expect(ids, everyElement('ga'));
    });

    test('gold: type, holding and purchase of a Group are mirrored', () async {
      await makeGroup();
      await d.insertGoldType(
        GoldType(
          id: 'gt',
          name: 'Antam',
          pricePerGram: 1500000,
          createdAt: now,
          scope: 'group',
          groupId: 'g1',
        ),
      );
      await d.upsertGoldHolding(
        GoldHolding(
          id: 'gh',
          typeId: 'gt',
          grams: 2,
          purchasePrice: 3000000,
          createdAt: now,
          scope: 'group',
          groupId: 'g1',
        ),
      );
      await d.insertGoldTransaction(
        GoldTransaction(
          id: 'gx',
          typeId: 'gt',
          txType: 'buy',
          mode: 'physical',
          grams: 1,
          pricePerGram: 1500000,
          totalValue: 1500000,
          date: now,
          createdAt: now,
          scope: 'group',
          groupId: 'g1',
        ),
      );
      expect(api.sent('POST', '/rest/v1/gold_types'), isNotEmpty);
      expect(api.sent('POST', '/rest/v1/gold_holdings'), isNotEmpty);
      expect(api.sent('POST', '/rest/v1/gold_transactions'), isNotEmpty);

      await d.deleteGoldTransaction('gx');
      await d.deleteGoldHolding('gh');
      await d.deleteGoldType('gt');
      final typeUploads = api.sent('POST', '/rest/v1/gold_types').toList();
      expect(
        typeUploads.any((r) => r.body.contains('deleted_at')),
        isTrue,
        reason: 'the delete must reach the cloud as a soft delete',
      );
    });

    test('budgets and recurring rules of a Group are mirrored', () async {
      await makeGroup();
      await d.upsertBudget(
        Budget(
          id: 'b1',
          category: 'Food',
          limitAmount: 500000,
          scope: 'group',
          groupId: 'g1',
          createdAt: now,
        ),
      );
      await d.upsertRecurringRule(
        RecurringRule(
          id: 'r1',
          title: 'Listrik',
          amount: 300000,
          nextDueDate: now,
          scope: 'group',
          groupId: 'g1',
          createdAt: now,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(api.sent('POST', '/rest/v1/budgets'), isNotEmpty);
      expect(api.sent('POST', '/rest/v1/recurring_rules'), isNotEmpty);

      expect((await d.getBudgets(groupId: 'g1')).single.category, 'Food');
      expect((await d.getBudgetForCategory('food', groupId: 'g1')), isNotNull);
      expect(await d.getBudgetForCategory('  ', groupId: 'g1'), isNull);

      await d.deleteBudget('b1');
      await d.deleteRecurringRule('r1');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await d.getBudgets(groupId: 'g1'), isEmpty);
      expect(await d.getRecurringRules(groupId: 'g1'), isEmpty);
    });

    test('deleting a Group goal reaches the cloud', () async {
      await makeGroup();
      await d.insertGoal(
        Goal(
          id: 'gg',
          name: 'Liburan',
          targetAmount: 100,
          createdAt: now,
          scope: 'group',
          groupId: 'g1',
        ),
      );
      api.clearRequests();
      await d.deleteGoal('gg');
      expect(api.sent('POST', '/rest/v1/goals'), isNotEmpty);
    });
  });

  group('Resetting data', () {
    test('a Group reset asks the server and zeroes the Group only', () async {
      await makeGroup();
      await db.insert('accounts', {
        'id': 'ga',
        'name': 'Kas',
        'type': 'cash',
        'balance': 500.0,
        'openingBalance': 500.0,
        'createdAt': now.millisecondsSinceEpoch,
        'scope': 'group',
        'groupId': 'g1',
      });
      await db.insert('accounts', {
        'id': 'pa',
        'name': 'Dompet',
        'type': 'cash',
        'balance': 700.0,
        'openingBalance': 700.0,
        'createdAt': now.millisecondsSinceEpoch,
        'scope': 'personal',
      });
      await d.clearGroupData('g1');
      expect(api.sent('POST', '/functions/v1/group_reset'), hasLength(1));
      expect((await d.getAccount('ga'))!.balance, 0);
      expect((await d.getAccount('pa'))!.balance, 700);
    });

    test('a refused Group reset leaves everything as it was', () async {
      await makeGroup();
      await db.insert('accounts', {
        'id': 'ga',
        'name': 'Kas',
        'type': 'cash',
        'balance': 500.0,
        'openingBalance': 500.0,
        'createdAt': now.millisecondsSinceEpoch,
        'scope': 'group',
        'groupId': 'g1',
      });
      api.on(
        'POST',
        '/functions/v1/group_reset',
        (r) => const FakeReply(403, {'error': 'forbidden'}),
      );
      await expectLater(
        d.clearGroupData('g1'),
        throwsA(isA<GroupResetForbidden>()),
      );
      expect((await d.getAccount('ga'))!.balance, 500);
    });

    test(
      'a personal reset zeroes personal accounts, keeps the Group ones',
      () async {
        await makeGroup();
        await db.insert('accounts', {
          'id': 'ga',
          'name': 'Kas',
          'type': 'cash',
          'balance': 500.0,
          'openingBalance': 500.0,
          'createdAt': now.millisecondsSinceEpoch,
          'scope': 'group',
          'groupId': 'g1',
        });
        await db.insert('accounts', {
          'id': 'pa',
          'name': 'Dompet',
          'type': 'cash',
          'balance': 700.0,
          'openingBalance': 700.0,
          'createdAt': now.millisecondsSinceEpoch,
          'scope': 'personal',
        });
        await d.clearPersonalData();
        expect((await d.getAccount('pa'))!.balance, 0);
        expect((await d.getAccount('ga'))!.balance, 500);
      },
    );
  });
}
