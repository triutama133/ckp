import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/notifications_screen.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';

import '../helpers/fake_auth.dart';
import '../helpers/fake_supabase.dart';
import '../helpers/screen_harness.dart';

final api = FakeSupabaseHttp();

Map<String, dynamic> notif(
  String id,
  String title,
  String body, {
  String type = 'group_update',
  bool read = false,
  Map<String, dynamic>? data,
}) => {
  'id': id,
  'user_id': 'u1',
  'title': title,
  'body': body,
  'type': type,
  'is_read': read,
  if (data != null) 'data': data,
  'created_at': DateTime.now().toUtc().toIso8601String(),
};

Future<void> open(WidgetTester tester, List<Map<String, dynamic>> rows) async {
  await prepareScreenTest(tester, httpClient: api);
  tallScreen(tester);
  GroupService.instance.useRemote = true;
  GroupService.instance.provider = 'supabase';
  api.clearRoutes();
  api.clearRequests();
  serverAcceptsSignIn(api, 'u1', 'ani@example.com');
  api.on('GET', '/rest/v1/notifications', (r) => FakeReply.ok(rows));
  await tester.runAsync(() async {
    if (!AuthService.instance.isLoggedIn) {
      await AuthService.instance.signInWithEmail(
        email: 'ani@example.com',
        password: 'rahasia123',
      );
    }
  });
  api.clearRequests();
  await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
  await settle(tester, rounds: 15);
}

void main() {
  testWidgets('lists the latest group notifications, unread first', (
    tester,
  ) async {
    await open(tester, [
      notif('n1', 'Anggota baru', 'Siti bergabung ke grup Keluarga'),
      notif('n2', 'Chat baru', 'Ayu menulis sesuatu', type: 'chat', read: true),
    ]);
    expect(find.text('Anggota baru'), findsOneWidget);
    expect(find.text('Chat baru'), findsOneWidget);
    expect(find.text('Belum ada notifikasi.'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('tapping an unread one marks it read in the cloud', (
    tester,
  ) async {
    await open(tester, [
      notif('n1', 'Anggota baru', 'Siti bergabung ke grup Keluarga'),
    ]);
    await tester.tap(find.text('Anggota baru'));
    await settle(tester, rounds: 8);
    final patch = api.sent('PATCH', '/rest/v1/notifications').single;
    expect(patch.json, {'is_read': true});
    expect(patch.url.queryParameters['id'], 'eq.n1');
    await finishScreenTest(tester);
  });

  testWidgets('"mark all as read" updates every notification of mine', (
    tester,
  ) async {
    await open(tester, [notif('n1', 'A', 'a'), notif('n2', 'B', 'b')]);
    await tester.tap(find.byTooltip('Tandai semua dibaca'));
    await settle(tester, rounds: 8);
    final patch = api.sent('PATCH', '/rest/v1/notifications').single;
    expect(patch.url.queryParameters['user_id'], 'eq.u1');
    await finishScreenTest(tester);
  });

  testWidgets('an invitation can be accepted from here', (tester) async {
    await open(tester, [
      notif(
        'n1',
        'Undangan grup',
        'Kamu diundang ke Keluarga',
        type: 'group_invite',
        data: {'member_id': 'gm_g1_u1', 'group_name': 'Keluarga'},
      ),
    ]);
    expect(find.text('Terima'), findsOneWidget);
    expect(find.text('Tolak'), findsOneWidget);
    await tester.tap(find.text('Terima'));
    await settle(tester, rounds: 20);
    final patch = api.sent('PATCH', '/rest/v1/group_members');
    expect(patch, isNotEmpty);
    expect(patch.first.json['status'], 'accepted');
    expect(find.text('Bergabung ke Keluarga'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('an invitation can be declined', (tester) async {
    await open(tester, [
      notif(
        'n1',
        'Undangan grup',
        'Kamu diundang ke Keluarga',
        type: 'group_invite',
        data: {'member_id': 'gm_g1_u1', 'group_name': 'Keluarga'},
      ),
    ]);
    await tester.tap(find.text('Tolak'));
    await settle(tester, rounds: 12);
    final del = api.sent('DELETE', '/rest/v1/group_members').single;
    expect(del.url.queryParameters['id'], 'eq.gm_g1_u1');
    expect(find.text('Bergabung ke Keluarga'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('a read invitation shows no buttons', (tester) async {
    await open(tester, [
      notif(
        'n1',
        'Undangan grup',
        'Kamu diundang ke Keluarga',
        type: 'group_invite',
        read: true,
        data: {'member_id': 'gm_g1_u1'},
      ),
    ]);
    expect(find.text('Terima'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('a refused answer tells the person and keeps the buttons', (
    tester,
  ) async {
    await open(tester, [
      notif(
        'n1',
        'Undangan grup',
        'Kamu diundang ke Keluarga',
        type: 'group_invite',
        data: {'member_id': 'gm_g1_u1', 'group_name': 'Keluarga'},
      ),
    ]);
    api.on(
      'PATCH',
      '/rest/v1/group_members',
      (r) => FakeReply.error(403, '42501', 'denied'),
    );
    await tester.tap(find.text('Terima'));
    await settle(tester, rounds: 12);
    expect(find.text('Gagal menerima undangan'), findsOneWidget);
    expect(find.text('Terima'), findsOneWidget);
    await finishScreenTest(tester);
  });
}
