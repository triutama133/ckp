import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

import '../helpers/fake_auth.dart';
import '../helpers/fake_supabase.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;

  final longAgo = DateTime(2026, 1, 1).millisecondsSinceEpoch;
  final lastSync = DateTime(2026, 6, 1).millisecondsSinceEpoch;

  Future<void> seedGroup({int? memberUpdatedAt}) async {
    await DBService.instance.insertGroup(
      Group(
        id: 'g1',
        name: 'Keluarga',
        createdAt: DateTime(2026, 1, 1),
        createdBy: 'owner1',
      ),
    );
    await DBService.instance.insertGroupMember(
      GroupMember(
        id: 'gm-me',
        groupId: 'g1',
        userId: 'u1',
        role: 'member',
        status: 'accepted',
      ),
    );
    await db.update(
      'group_members',
      {'updatedAt': memberUpdatedAt ?? longAgo},
      where: 'id = ?',
      whereArgs: ['gm-me'],
    );
    await DBService.instance.insertMessage(
      Message(
        id: 'm-group',
        text: 'catatan grup',
        createdAt: DateTime(2026, 2, 1),
        groupId: 'g1',
        userId: 'owner1',
      ),
    );
    await DBService.instance.insertMessage(
      Message(
        id: 'm-mine',
        text: 'catatan pribadi',
        createdAt: DateTime(2026, 2, 2),
      ),
    );
  }

  /// The server knows me; it lists [memberOf] as my memberships.
  void serverAnswers({required List<String> memberOf, bool knowsMe = true}) {
    api.on(
      'GET',
      '/rest/v1/users',
      (r) => knowsMe
          ? FakeReply.ok(
              r.wantsObject
                  ? {'id': 'u1'}
                  : [
                      {'id': 'u1'},
                    ],
            )
          : (r.wantsObject
                ? FakeReply.error(406, 'PGRST116', 'no rows')
                : const FakeReply.ok([])),
    );
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => FakeReply.ok([
        for (final g in memberOf)
          {
            'id': 'gm-me',
            'group_id': g,
            'user_id': 'u1',
            'role': 'member',
            'status': 'accepted',
            'created_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
            'updated_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
          },
      ]),
    );
    api.on(
      'GET',
      '/rest/v1/groups',
      (r) => FakeReply.ok([
        for (final g in memberOf)
          {
            'id': g,
            'name': 'Keluarga',
            'created_by': 'owner1',
            'created_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
            'updated_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
          },
      ]),
    );
  }

  Future<void> signIn() async {
    api.on(
      'POST',
      '/auth/v1/token',
      (r) => FakeReply.ok(sessionJson('u1', 'ani@example.com')),
    );
    await AuthService.instance.signInWithEmail(
      email: 'ani@example.com',
      password: 'rahasia123',
    );
  }

  Future<int> count(String table, String where, List<Object?> args) async =>
      (await db.query(table, where: where, whereArgs: args)).length;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/google_sign_in'),
          (call) async => null,
        );
    final secure = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            final args = (call.arguments as Map?) ?? const {};
            final key = args['key'] as String?;
            switch (call.method) {
              case 'read':
                return secure[key];
              case 'write':
                secure[key!] = args['value'] as String;
                return null;
              case 'delete':
                secure.remove(key);
                return null;
              case 'readAll':
                return Map<String, String>.from(secure);
              case 'containsKey':
                return secure.containsKey(key);
            }
            return null;
          },
        );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_removed_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    // Signing in starts a background sync of its own; let it finish before any
    // test sets up its own "last sync" time.
    await signIn();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await RealtimeSyncService.instance.unsubscribeAll();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'sync_last_at': lastSync});
    api.clearRoutes();
    api.clearRequests();
    for (final t in ['messages', 'group_members', 'group_invites', 'groups']) {
      await db.delete(t);
    }
  });

  tearDown(() async {
    await RealtimeSyncService.instance.unsubscribeAll();
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test('a Group the server no longer lists me in is forgotten here', () async {
    await seedGroup();
    expect(await DBService.instance.getGroups(), hasLength(1));
    serverAnswers(memberOf: []);

    await SyncService.instance.syncAll();

    expect(await DBService.instance.getGroups(), isEmpty);
    expect(await count('groups', 'id = ?', ['g1']), 0);
    expect(await count('group_members', 'groupId = ?', ['g1']), 0);
    // Its chat is gone from this phone, my personal chat stays.
    expect(await count('messages', 'groupId = ?', ['g1']), 0);
    expect(await count('messages', 'id = ?', ['m-mine']), 1);
    // The phone must not try to write to a Group it was removed from.
    expect(api.sent('POST', '/rest/v1/groups'), isEmpty);
    expect(api.sent('POST', '/rest/v1/group_members'), isEmpty);
  });

  test('a removed Group is no longer the selected space', () async {
    await seedGroup();
    await ActiveSpace.instance.select('g1');
    serverAnswers(memberOf: []);

    await SyncService.instance.syncAll();

    expect(ActiveSpace.instance.groupId.value, isNull);
  });

  test('a Group I am still in is kept', () async {
    await seedGroup();
    serverAnswers(memberOf: ['g1']);

    await SyncService.instance.syncAll();

    expect(await DBService.instance.getGroups(), hasLength(1));
    expect(await count('messages', 'groupId = ?', ['g1']), 1);
  });

  test('nothing is forgotten when the server does not recognise me', () async {
    await seedGroup();
    serverAnswers(memberOf: [], knowsMe: false);

    await SyncService.instance.syncAll();

    expect(await DBService.instance.getGroups(), hasLength(1));
  });

  test('a membership not uploaded yet is never treated as removed', () async {
    await seedGroup(memberUpdatedAt: lastSync + 1000);
    serverAnswers(memberOf: []);

    await SyncService.instance.syncAll();

    expect(await count('group_members', 'id = ?', ['gm-me']), 1);
  });

  test('before the first sync nothing is forgotten', () async {
    SharedPreferences.setMockInitialValues({});
    await seedGroup();
    serverAnswers(memberOf: []);

    await SyncService.instance.syncAll();

    expect(await DBService.instance.getGroups(), hasLength(1));
  });

  test('a server error keeps everything for the next sync', () async {
    await seedGroup();
    serverAnswers(memberOf: []);
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => FakeReply.error(500, 'XX000', 'boom'),
    );

    await SyncService.instance.syncAll();

    expect(await DBService.instance.getGroups(), hasLength(1));
  });

  test('a Group the owner deleted disappears from a member phone', () async {
    await seedGroup();
    serverAnswers(memberOf: ['g1']);
    final deleted = DateTime(2026, 6, 2).toUtc().toIso8601String();
    api.on(
      'GET',
      '/rest/v1/groups',
      (r) => FakeReply.ok([
        {
          'id': 'g1',
          'name': 'Keluarga',
          'created_by': 'owner1',
          'created_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
          'updated_at': deleted,
          'deleted_at': deleted,
        },
      ]),
    );

    // Only a Group admin may write the Group row; the server refuses others.
    api.on(
      'POST',
      '/rest/v1/groups',
      (r) => FakeReply.error(
        403,
        '42501',
        'new row violates row-level security policy for table "groups"',
      ),
    );

    await SyncService.instance.syncAll();

    expect(await DBService.instance.getGroups(), isEmpty);
    // A plain member never tries to write the Group row, so the download of
    // the deletion is not skipped.
    expect(api.sent('POST', '/rest/v1/groups'), isEmpty);
  });

  test('an admin still uploads the Group row', () async {
    await seedGroup();
    await db.update('group_members', {'role': 'admin'});
    serverAnswers(memberOf: ['g1']);
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => FakeReply.ok([
        {
          'id': 'gm-me',
          'group_id': 'g1',
          'user_id': 'u1',
          'role': 'admin',
          'status': 'accepted',
          'created_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
          'updated_at': DateTime(2026, 1, 1).toUtc().toIso8601String(),
        },
      ]),
    );

    await SyncService.instance.syncAll();

    expect(api.sent('POST', '/rest/v1/groups'), isNotEmpty);
  });
}
