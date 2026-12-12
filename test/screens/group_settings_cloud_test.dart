import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

import '../helpers/fake_auth.dart';
import '../helpers/fake_supabase.dart';
import '../helpers/screen_harness.dart';

final api = FakeSupabaseHttp();

String iso(DateTime d) => d.toUtc().toIso8601String();

void main() {
  testWidgets('opening Group Settings signed in shows members the cloud has', (
    tester,
  ) async {
    await prepareScreenTest(tester, httpClient: api);
    tallScreen(tester);
    api.clearRoutes();
    api.clearRequests();
    await tester.runAsync(() async {
      serverAcceptsSignIn(api, 'u1', 'ani@example.com');
      await AuthService.instance.signInWithEmail(
        email: 'ani@example.com',
        password: 'rahasia123',
      );
      final db = await DBService.instance.database;
      await db.delete('group_members');
      await db.delete('groups');
      await DBService.instance.insertGroup(
        Group(
          id: 'g1',
          name: 'Keluarga',
          createdAt: DateTime(2026),
          createdBy: 'u1',
        ),
      );
      await DBService.instance.insertGroupMember(
        GroupMember(
          id: 'm-me',
          groupId: 'g1',
          userId: 'u1',
          role: 'owner',
          status: 'accepted',
          joinedAt: DateTime(2026),
        ),
      );
    });
    // Siti joined on another phone; only the cloud knows.
    api.clearRoutes();
    api.on(
      'GET',
      '/rest/v1/users',
      (r) => FakeReply.ok(
        r.wantsObject
            ? {'id': 'u1'}
            : [
                {'id': 'u1'},
              ],
      ),
    );
    api.on('GET', '/rest/v1/group_members', (r) {
      Map<String, dynamic> row(String id, String user, String role) => {
        'id': id,
        'group_id': 'g1',
        'user_id': user,
        'role': role,
        'status': 'accepted',
        'created_at': iso(DateTime(2026)),
        'updated_at': iso(DateTime.now()),
      };
      return FakeReply.ok([
        row('m-me', 'u1', 'owner'),
        row('m-siti', 'siti', 'member'),
      ]);
    });
    api.on(
      'GET',
      '/rest/v1/groups',
      (r) => FakeReply.ok([
        {
          'id': 'g1',
          'name': 'Keluarga',
          'created_by': 'u1',
          'created_at': iso(DateTime(2026)),
          'updated_at': iso(DateTime(2026)),
        },
      ]),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: GroupSettingsScreen(groupId: 'g1', currentUserId: 'u1'),
      ),
    );
    await settle(tester, rounds: 40);

    expect(find.text('siti'), findsOneWidget);
    expect(find.text('2 anggota'), findsOneWidget);

    await tester.runAsync(RealtimeSyncService.instance.unsubscribeAll);
    await tester.runAsync(Supabase.instance.client.removeAllChannels);
    await tester.runAsync(Supabase.instance.client.realtime.disconnect);
    await finishScreenTest(tester);
  });
}
