import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

import '../helpers/fake_supabase.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

String iso(DateTime d) => d.toUtc().toIso8601String();

void main() {
  sqfliteFfiInit();
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;
  late SyncService sync;
  final created = DateTime(2026, 1, 1);

  Map<String, dynamic> cloudMember() => {
    'id': 'gm1',
    'group_id': 'g1',
    'user_id': 'local_user',
    'role': 'owner',
    'status': 'accepted',
    'joined_at': iso(created),
    'created_at': iso(created),
    'updated_at': iso(created),
  };
  Map<String, dynamic> cloudGroup() => {
    'id': 'g1',
    'name': 'Keluarga',
    'created_by': 'local_user',
    'created_at': iso(created),
    'updated_at': iso(created),
  };
  Map<String, dynamic> cloudGoal({
    String name = 'Liburan',
    DateTime? updated,
    bool deleted = false,
  }) => {
    'id': 'goal1',
    'name': name,
    'target_amount': 1000,
    'current_amount': 100,
    'is_active': true,
    'scope': 'group',
    'group_id': 'g1',
    'user_id': 'local_user',
    'created_at': iso(created),
    'updated_at': iso(updated ?? created),
    if (deleted) 'deleted_at': iso(updated ?? created),
  };

  void cloudHasGroup({List<Map<String, dynamic>> goals = const []}) {
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => FakeReply.ok([cloudMember()]),
    );
    api.on('GET', '/rest/v1/groups', (r) => FakeReply.ok([cloudGroup()]));
    api.on('GET', '/rest/v1/goals', (r) => FakeReply.ok(goals));
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_sync_cloud_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    sync = SyncService.instance;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api.clearRoutes();
    api.clearRequests();
    for (final t in [
      'goals',
      'transactions',
      'accounts',
      'group_members',
      'groups',
    ]) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    await tmpDir.delete(recursive: true);
  });

  test(
    'a Group, its membership and its goal come down from the cloud',
    () async {
      cloudHasGroup(goals: [cloudGoal()]);
      await sync.syncAll();

      final groups = await DBService.instance.getGroups();
      expect(groups.map((g) => g.name), ['Keluarga']);
      final goals = await DBService.instance.getGoals(
        activeOnly: false,
        groupId: 'g1',
        scope: 'group',
      );
      expect(goals.single.name, 'Liburan');
      expect(goals.single.targetAmount, 1000);
      expect(goals.single.currentAmount, 100);
      expect(goals.single.groupId, 'g1');
    },
  );

  test(
    'a finished sync remembers when, and asks only for newer data next time',
    () async {
      cloudHasGroup();
      await sync.syncAll();
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt('sync_last_at');
      expect(saved, isNotNull);
      expect(
        DateTime.now().millisecondsSinceEpoch - saved!,
        lessThan(60 * 1000),
      );

      api.clearRequests();
      cloudHasGroup();
      await sync.syncAll();
      final ask = api.sent('GET', '/rest/v1/group_members').first;
      // Two hours of slack are subtracted on purpose (clock differences).
      final since = DateTime.parse(
        ask.url.queryParameters['updated_at']!.replaceFirst('gte.', ''),
      );
      expect(
        since.millisecondsSinceEpoch,
        closeTo(saved - 2 * 60 * 60 * 1000, 5000),
      );
    },
  );

  test(
    'a change to a Group goal is uploaded; a personal goal never is',
    () async {
      cloudHasGroup();
      await sync.syncAll();
      api.clearRequests();

      await DBService.instance.insertGoal(
        Goal(
          id: 'mine',
          name: 'Pribadi',
          targetAmount: 50,
          createdAt: DateTime.now(),
        ),
      );
      await DBService.instance.insertGoal(
        Goal(
          id: 'shared',
          name: 'Bersama',
          targetAmount: 70,
          createdAt: DateTime.now(),
          scope: 'group',
          groupId: 'g1',
        ),
      );
      await sync.syncAll();

      final uploads = api.sent('POST', '/rest/v1/goals').toList();
      expect(uploads, isNotEmpty);
      // The Group goal may go up twice (right away, then in the sync pass);
      // the personal goal must never appear.
      final ids = [
        for (final u in uploads)
          for (final r in (u.json is List ? u.json as List : [u.json]))
            (r as Map)['id'],
      ];
      expect(ids, everyElement('shared'));
      final row = (uploads.last.json as List).single as Map;
      expect(row['target_amount'], 70);
      expect(row['group_id'], 'g1');
      expect(row['user_id'], 'local_user');
    },
  );

  group('when the same row changed in both places', () {
    Future<void> localRename(String name, DateTime when) async {
      await db.insert('goals', {
        'id': 'goal1',
        'name': name,
        'targetAmount': 1000.0,
        'currentAmount': 100.0,
        'isActive': 1,
        'scope': 'group',
        'groupId': 'g1',
        'userId': 'local_user',
        'createdAt': created.millisecondsSinceEpoch,
        'updatedAt': when.millisecondsSinceEpoch,
        'version': 1,
      });
    }

    Future<String> nameAfter(String strategy) async {
      await sync.setStrategy(strategy);
      await sync.syncAll();
      final g = await DBService.instance.getGoal('goal1');
      return g!.name;
    }

    test('the newer copy wins by default', () async {
      await localRename('Lokal lama', DateTime(2026, 2, 1));
      cloudHasGroup(
        goals: [cloudGoal(name: 'Cloud baru', updated: DateTime(2026, 3, 1))],
      );
      expect(await nameAfter('last_write_wins'), 'Cloud baru');
    });

    test('an older cloud copy does not overwrite a newer local one', () async {
      await localRename('Lokal baru', DateTime(2026, 4, 1));
      cloudHasGroup(
        goals: [cloudGoal(name: 'Cloud lama', updated: DateTime(2026, 3, 1))],
      );
      expect(await nameAfter('last_write_wins'), 'Lokal baru');
    });

    test('"cloud always wins" takes the cloud copy even if older', () async {
      await localRename('Lokal baru', DateTime(2026, 4, 1));
      cloudHasGroup(
        goals: [cloudGoal(name: 'Cloud lama', updated: DateTime(2026, 3, 1))],
      );
      expect(await nameAfter('remote_wins'), 'Cloud lama');
    });

    test('"this phone always wins" keeps the local copy', () async {
      await localRename('Lokal lama', DateTime(2026, 2, 1));
      cloudHasGroup(
        goals: [cloudGoal(name: 'Cloud baru', updated: DateTime(2026, 3, 1))],
      );
      expect(await nameAfter('local_wins'), 'Lokal lama');
    });
  });

  test('a row deleted in the cloud disappears from the phone', () async {
    await db.insert('groups', {
      'id': 'g1',
      'name': 'Keluarga',
      'createdBy': 'local_user',
      'createdAt': created.millisecondsSinceEpoch,
      'updatedAt': created.millisecondsSinceEpoch,
      'version': 1,
    });
    await db.insert('group_members', {
      'id': 'gm1',
      'groupId': 'g1',
      'userId': 'local_user',
      'role': 'owner',
      'status': 'accepted',
      'createdAt': created.millisecondsSinceEpoch,
      'updatedAt': created.millisecondsSinceEpoch,
      'version': 1,
    });
    await DBService.instance.insertGoal(
      Goal(
        id: 'goal1',
        name: 'Liburan',
        targetAmount: 1000,
        createdAt: created,
        scope: 'group',
        groupId: 'g1',
      ),
    );
    // Cloud says it was deleted later.
    cloudHasGroup(
      goals: [cloudGoal(updated: DateTime(2026, 6, 1), deleted: true)],
    );
    await sync.syncAll();

    final goals = await DBService.instance.getGoals(
      activeOnly: false,
      groupId: 'g1',
      scope: 'group',
    );
    expect(goals, isEmpty);
  });

  test(
    'a refused upload (permissions) does not stop the other tables',
    () async {
      cloudHasGroup(goals: [cloudGoal()]);
      api.on(
        'POST',
        '/rest/v1/goals',
        (r) => FakeReply.error(
          403,
          '42501',
          'new row violates row-level security policy for table "goals"',
        ),
      );
      await DBService.instance.insertGoal(
        Goal(
          id: 'shared',
          name: 'Bersama',
          targetAmount: 70,
          createdAt: DateTime.now(),
          scope: 'group',
          groupId: 'g1',
        ),
      );
      // Membership has to exist first for the goal to be uploaded.
      await db.insert('group_members', {
        'id': 'gm1',
        'groupId': 'g1',
        'userId': 'local_user',
        'role': 'owner',
        'status': 'accepted',
        'createdAt': created.millisecondsSinceEpoch,
        'updatedAt': created.millisecondsSinceEpoch,
        'version': 1,
      });
      await sync.syncAll();

      // Still completed: later tables were requested after the refusal.
      expect(api.sent('GET', '/rest/v1/transactions'), isNotEmpty);
      // And the local goal is untouched.
      final g = await DBService.instance.getGoal('shared');
      expect(g!.name, 'Bersama');
    },
  );

  test('a server error on one table does not stop the rest', () async {
    cloudHasGroup();
    api.on(
      'GET',
      '/rest/v1/accounts',
      (r) => FakeReply.error(500, 'XX000', 'database is on fire'),
    );
    await sync.syncAll();
    expect(api.sent('GET', '/rest/v1/accounts'), isNotEmpty);
    expect(api.sent('GET', '/rest/v1/transactions'), isNotEmpty);
    expect((await DBService.instance.getGroups()).map((g) => g.name), [
      'Keluarga',
    ]);
  });
}
