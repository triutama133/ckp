import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

/// GroupService with `useRemote` off: everything stays on this phone.
void main() {
  sqfliteFfiInit();
  late Directory tmpDir;
  late Database db;
  late GroupService svc;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_group_local_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    svc = GroupService.instance;
    svc.useRemote = false;
    db = await DBService.instance.database;
  });

  setUp(() async {
    for (final t in ['group_invites', 'group_members', 'groups']) {
      await db.delete(t);
    }
    await DBService.instance.insertGroup(
      Group(
        id: 'g1',
        name: 'Keluarga',
        createdAt: DateTime(2026),
        createdBy: 'owner',
      ),
    );
    await DBService.instance.insertGroupMember(
      GroupMember(
        id: 'm-owner',
        groupId: 'g1',
        userId: 'owner',
        role: 'owner',
        status: 'accepted',
        joinedAt: DateTime(2026),
      ),
    );
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test('an invite is stored, expires in a week and has a token', () async {
    final inv = await svc.generateInvite('g1', 'owner');
    expect(inv.token, isNotEmpty);
    expect(inv.usedAt, isNull);
    final days = inv.expiresAt!.difference(inv.createdAt).inDays;
    expect(days, 7);
    expect((await DBService.instance.getInviteByToken(inv.token))?.id, inv.id);
  });

  test('two invites never share a token', () async {
    final a = await svc.generateInvite('g1', 'owner');
    final b = await svc.generateInvite('g1', 'owner');
    expect(a.token, isNot(b.token));
    expect(a.id, isNot(b.id));
  });

  test('a custom lifetime is honoured', () async {
    final inv = await svc.generateInvite(
      'g1',
      'owner',
      ttl: const Duration(hours: 2),
    );
    expect(inv.expiresAt!.difference(inv.createdAt).inHours, 2);
  });

  test(
    'accepting a valid invite adds an accepted member and uses it up',
    () async {
      final inv = await svc.generateInvite('g1', 'owner');
      final member = await svc.acceptInvite(inv.token, 'newbie');
      expect(member, isNotNull);
      expect(member!.userId, 'newbie');
      expect(member.role, 'member');
      expect(member.status, 'accepted');

      final members = await svc.getMembers('g1');
      expect(members.map((m) => m.userId), containsAll(['owner', 'newbie']));
      final stored = await DBService.instance.getInviteByToken(inv.token);
      expect(stored!.usedAt, isNotNull);
    },
  );

  test('an unknown or expired invite adds nobody', () async {
    expect(await svc.acceptInvite('nope', 'newbie'), isNull);

    final old = await svc.generateInvite(
      'g1',
      'owner',
      ttl: const Duration(milliseconds: 1),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await svc.acceptInvite(old.token, 'newbie'), isNull);
    final members = await svc.getMembers('g1');
    expect(members.map((m) => m.userId), isNot(contains('newbie')));
  });

  test('an invite that was already used cannot be used again', () async {
    final inv = await svc.generateInvite('g1', 'owner');
    expect(await svc.acceptInvite(inv.token, 'first'), isNotNull);
    expect(await svc.acceptInvite(inv.token, 'second'), isNull);
    final members = await svc.getMembers('g1');
    expect(members.map((m) => m.userId), isNot(contains('second')));
  });

  test('a revoked invite can no longer be accepted', () async {
    final inv = await svc.generateInvite('g1', 'owner');
    await svc.revokeInvite(inv.id);
    expect(await svc.acceptInvite(inv.token, 'newbie'), isNull);
  });

  test('a member can be promoted and then removed', () async {
    final inv = await svc.generateInvite('g1', 'owner');
    final member = (await svc.acceptInvite(inv.token, 'newbie'))!;

    await svc.promoteMember(member.id, 'admin');
    var found = (await svc.getMembers(
      'g1',
    )).firstWhere((m) => m.userId == 'newbie');
    expect(found.role, 'admin');

    await svc.removeMember(member.id);
    final left = (await svc.getMembers('g1')).map((m) => m.userId);
    expect(left, isNot(contains('newbie')));
    expect(left, contains('owner'));
  });

  test('inviting by email and replying to invites need the cloud', () async {
    await expectLater(
      svc.inviteByEmail('g1', 'owner', 'a@example.com'),
      throwsException,
    );
    await expectLater(svc.respondToInvite('m1', accept: true), throwsException);
  });
}
