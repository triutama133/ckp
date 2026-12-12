import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';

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
  late GroupService svc;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_group_cloud_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    await DBService.instance.database;
    svc = GroupService.instance;
    svc.useRemote = true;
    svc.provider = 'supabase';
  });

  setUp(() {
    api.clearRoutes();
    api.clearRequests();
  });

  tearDownAll(() async {
    svc.useRemote = false;
    await (await DBService.instance.database).close();
    await tmpDir.delete(recursive: true);
  });

  test('inviting by email adds an invited member and a notification', () async {
    api.on('GET', '/rest/v1/groups', (r) {
      return r.wantsObject
          ? const FakeReply.ok({'id': 'g1', 'name': 'Keluarga'})
          : const FakeReply.ok([
              {'id': 'g1'},
            ]);
    });
    api.on(
      'POST',
      '/rest/v1/rpc/find_user_by_email',
      (r) => const FakeReply.ok([
        {'id': 'u2', 'email': 'siti@example.com', 'full_name': 'Siti'},
      ]),
    );

    await svc.inviteByEmail(
      'g1',
      'owner',
      '  Siti@Example.com ',
      groupName: 'Keluarga',
    );

    final member = api.sent('POST', '/rest/v1/group_members').single.json;
    expect(member['id'], 'gm_g1_u2');
    expect(member['user_id'], 'u2');
    expect(member['status'], 'invited');
    expect(member['role'], 'member');
    final lookup = api.sent('POST', '/rest/v1/rpc/find_user_by_email').single;
    expect(lookup.json['p_email'], 'siti@example.com');
    final notif = api.sent('POST', '/rest/v1/notifications').single.json;
    expect(notif['type'], 'group_invite');
    expect(notif['user_id'], 'u2');
    expect(notif['body'], contains('Keluarga'));
  });

  test('an email nobody registered is explained', () async {
    api.on('GET', '/rest/v1/groups', (r) => const FakeReply.ok({'id': 'g1'}));
    api.on(
      'POST',
      '/rest/v1/rpc/find_user_by_email',
      (r) => const FakeReply.ok([]),
    );
    await expectLater(
      svc.inviteByEmail('g1', 'owner', 'ghost@example.com'),
      throwsA(predicate((e) => e.toString().contains('belum terdaftar'))),
    );
    expect(api.sent('POST', '/rest/v1/group_members'), isEmpty);
  });

  test('inviting yourself or an empty email is refused', () async {
    api.on('GET', '/rest/v1/groups', (r) => const FakeReply.ok({'id': 'g1'}));
    api.on(
      'POST',
      '/rest/v1/rpc/find_user_by_email',
      (r) => const FakeReply.ok([
        {'id': 'owner', 'email': 'me@example.com'},
      ]),
    );
    await expectLater(
      svc.inviteByEmail('g1', 'owner', 'me@example.com'),
      throwsA(predicate((e) => e.toString().contains('diri sendiri'))),
    );
    await expectLater(
      svc.inviteByEmail('g1', 'owner', '   '),
      throwsA(predicate((e) => e.toString().contains('kosong'))),
    );
  });

  test('someone already in the Group cannot be invited again', () async {
    api.on('GET', '/rest/v1/groups', (r) => const FakeReply.ok({'id': 'g1'}));
    api.on(
      'POST',
      '/rest/v1/rpc/find_user_by_email',
      (r) => const FakeReply.ok([
        {'id': 'u2', 'email': 's@example.com'},
      ]),
    );
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => const FakeReply.ok({'id': 'gm_g1_u2', 'status': 'accepted'}),
    );
    await expectLater(
      svc.inviteByEmail('g1', 'owner', 's@example.com'),
      throwsA(predicate((e) => e.toString().contains('sudah menjadi anggota'))),
    );
  });

  test('a person who left is invited again by updating their row', () async {
    api.on('GET', '/rest/v1/groups', (r) => const FakeReply.ok({'id': 'g1'}));
    api.on(
      'POST',
      '/rest/v1/rpc/find_user_by_email',
      (r) => const FakeReply.ok([
        {'id': 'u2', 'email': 's@example.com'},
      ]),
    );
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => const FakeReply.ok({'id': 'gm_old', 'status': 'left'}),
    );
    await svc.inviteByEmail('g1', 'owner', 's@example.com');
    final patch = api.sent('PATCH', '/rest/v1/group_members').single;
    expect(patch.json['status'], 'invited');
    expect(patch.url.queryParameters['id'], 'eq.gm_old');
    expect(api.sent('POST', '/rest/v1/group_members'), isEmpty);
  });

  test('promoting and removing a member talk to the cloud', () async {
    await svc.promoteMember('gm1', 'admin');
    final patch = api.sent('PATCH', '/rest/v1/group_members').single;
    expect(patch.json, {'role': 'admin'});
    expect(patch.url.queryParameters['id'], 'eq.gm1');

    await svc.removeMember('gm1');
    final del = api.sent('DELETE', '/rest/v1/group_members').single;
    expect(del.url.queryParameters['id'], 'eq.gm1');
  });

  test('a failed promotion is reported, not swallowed', () async {
    api.on(
      'PATCH',
      '/rest/v1/group_members',
      (r) => FakeReply.error(403, '42501', 'denied'),
    );
    await expectLater(svc.promoteMember('gm1', 'admin'), throwsException);
  });

  test('members come back with the name and email of each person', () async {
    api.on(
      'GET',
      '/rest/v1/group_members',
      (r) => const FakeReply.ok([
        {
          'id': 'gm1',
          'group_id': 'g1',
          'user_id': 'u1',
          'role': 'owner',
          'status': 'accepted',
          'users': {'email': 'a@example.com', 'full_name': 'Ayu'},
        },
      ]),
    );
    final members = await svc.getMembers('g1');
    expect(members, hasLength(1));
    expect(members.single.email, 'a@example.com');
    expect(members.single.fullName, 'Ayu');
    expect(members.single.role, 'owner');
  });

  test(
    'an invite link is created in the cloud and kept on the phone',
    () async {
      final inv = await svc.generateInvite('g1', 'owner');
      final row = api.sent('POST', '/rest/v1/group_invites').single.json;
      expect(row['token'], inv.token);
      expect(row['group_id'], 'g1');
      expect(
        (await DBService.instance.getInviteByToken(inv.token))?.id,
        inv.id,
      );

      await svc.revokeInvite(inv.id);
      final del = api.sent('DELETE', '/rest/v1/group_invites').single;
      expect(del.url.queryParameters['id'], 'eq.${inv.id}');
    },
  );

  test('joining and declining answer through the members table', () async {
    await svc.respondToInvite('gm9', accept: true);
    final patch = api.sent('PATCH', '/rest/v1/group_members').single;
    expect(patch.json['status'], 'accepted');
    expect(patch.json['joined_at'], isNotNull);

    await svc.respondToInvite('gm9', accept: false);
    expect(api.sent('DELETE', '/rest/v1/group_members'), hasLength(1));
  });
}
