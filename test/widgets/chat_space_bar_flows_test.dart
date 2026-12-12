import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_space_bar.dart';

import '../helpers/fake_auth.dart';
import '../helpers/fake_supabase.dart';
import '../helpers/screen_harness.dart';

final api = FakeSupabaseHttp();

class Harness {
  final List<List<Group>> changes = [];
  final List<String?> selections = [];
}

Future<Harness> open(
  WidgetTester tester, {
  String? selected,
  bool signedIn = false,
  bool seedGroup = true,
}) async {
  await prepareScreenTest(tester, httpClient: api);
  tallScreen(tester);
  api.clearRoutes();
  api.clearRequests();
  final h = Harness();
  await tester.runAsync(() async {
    if (signedIn && !AuthService.instance.isLoggedIn) {
      serverAcceptsSignIn(api, 'u1', 'ani@example.com');
      await AuthService.instance.signInWithEmail(
        email: 'ani@example.com',
        password: 'rahasia123',
      );
    }
    final db = await DBService.instance.database;
    await db.delete('group_members');
    await db.delete('groups');
    if (seedGroup) {
      await DBService.instance.insertGroup(
        Group(
          id: 'g1',
          name: 'Keluarga',
          createdAt: DateTime(2026),
          createdBy: AuthService.instance.userId,
        ),
      );
      await DBService.instance.insertGroupMember(
        GroupMember(
          id: 'm1',
          groupId: 'g1',
          userId: AuthService.instance.userId,
          role: 'owner',
          status: 'accepted',
          joinedAt: DateTime(2026),
        ),
      );
    }
  });
  final groups = (await tester.runAsync(() => DBService.instance.getGroups()))!;
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: ChatSpaceBar(
            groups: groups,
            selectedGroupId: selected,
            onGroupsChanged: h.changes.add,
            onSelect: (id, {bool catchUp = false}) async =>
                h.selections.add(id),
          ),
        ),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('HALAMAN LOGIN')),
      ),
    ],
  );
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await settle(tester, rounds: 6);
  return h;
}

Future<void> holdGroup(WidgetTester tester) async {
  await tester.longPress(find.text('Keluarga'));
  await settle(tester, rounds: 6);
}

void main() {
  testWidgets('without an account the Group button asks to sign in', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Grup'));
    await settle(tester, rounds: 6);
    expect(find.textContaining('Masuk dulu untuk membuat'), findsOneWidget);
    await tester.tap(find.text('Masuk'));
    await settle(tester, rounds: 6);
    expect(find.text('HALAMAN LOGIN'), findsOneWidget);
    await finishScreenTest(tester);
  });

  group('managing a Group by holding its chip', () {
    testWidgets('the menu offers rename, members and delete', (tester) async {
      await open(tester, signedIn: true);
      await holdGroup(tester);
      expect(find.text('Ubah nama grup'), findsOneWidget);
      expect(find.text('Kelola anggota'), findsOneWidget);
      expect(find.text('Hapus grup'), findsOneWidget);
      await tester.tap(find.text('Tutup'));
      await settle(tester, rounds: 5);
      await finishScreenTest(tester);
    });

    testWidgets('renaming keeps the Group and reports the new list', (
      tester,
    ) async {
      final h = await open(tester, signedIn: true);
      await holdGroup(tester);
      await tester.tap(find.text('Ubah nama grup'));
      await settle(tester, rounds: 6);
      await tester.enterText(find.byType(TextField), 'Keluarga Besar');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
      await settle(tester, rounds: 12);
      expect(h.changes.last.single.name, 'Keluarga Besar');
      await finishScreenTest(tester);
    });

    testWidgets('an empty new name changes nothing', (tester) async {
      final h = await open(tester, signedIn: true);
      await holdGroup(tester);
      await tester.tap(find.text('Ubah nama grup'));
      await settle(tester, rounds: 6);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
      await settle(tester, rounds: 10);
      expect(h.changes, isEmpty);
      await finishScreenTest(tester);
    });

    testWidgets('deleting asks first, then removes it and leaves the space', (
      tester,
    ) async {
      final h = await open(tester, signedIn: true, selected: 'g1');
      await holdGroup(tester);
      await tester.tap(find.text('Hapus grup'));
      await settle(tester, rounds: 6);
      expect(find.text('Yakin ingin menghapus grup ini?'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
      await settle(tester, rounds: 14);
      expect(h.changes.last, isEmpty);
      // The deleted Group was selected, so the app goes back to Personal.
      expect(h.selections, [null]);
      // The deletion is sent to the cloud now, not at the next app resume.
      expect(api.sent('POST', '/rest/v1/groups'), isNotEmpty);
      await tester.runAsync(RealtimeSyncService.instance.unsubscribeAll);
      await finishScreenTest(tester);
    });

    testWidgets('cancelling the delete keeps the Group', (tester) async {
      final h = await open(tester, signedIn: true);
      await holdGroup(tester);
      await tester.tap(find.text('Hapus grup'));
      await settle(tester, rounds: 6);
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await settle(tester, rounds: 8);
      expect(h.changes, isEmpty);
      final groups = await tester.runAsync(
        () => DBService.instance.getGroups(),
      );
      expect(groups, hasLength(1));
      await finishScreenTest(tester);
    });

    testWidgets('"Kelola anggota" opens the Group settings', (tester) async {
      await open(tester, signedIn: true);
      await holdGroup(tester);
      await tester.tap(find.text('Kelola anggota'));
      await settle(tester, rounds: 14);
      expect(find.text('Pengaturan Grup'), findsOneWidget);
      // Opening the settings refreshes from the cloud, which subscribes.
      await settle(tester, rounds: 30);
      await tester.runAsync(RealtimeSyncService.instance.unsubscribeAll);
      await finishScreenTest(tester);
    });
  });

  group('creating or joining while signed in', () {
    testWidgets('the Group button offers create and join', (tester) async {
      await open(tester, signedIn: true, seedGroup: false);
      await tester.tap(find.text('Grup'));
      await settle(tester, rounds: 6);
      expect(find.text('Buat grup baru'), findsOneWidget);
      expect(find.text('Gabung dengan undangan'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('a new Group is saved with me as owner and selected', (
      tester,
    ) async {
      final h = await open(tester, signedIn: true, seedGroup: false);
      await tester.tap(find.text('Grup'));
      await settle(tester, rounds: 6);
      await tester.tap(find.text('Buat grup baru'));
      await settle(tester, rounds: 6);
      await tester.enterText(find.byType(TextField).first, 'Kantor');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Buat'));
      await settle(tester, rounds: 150);

      expect(h.changes.last.single.name, 'Kantor');
      expect(h.selections.single, h.changes.last.single.id);
      final members = await tester.runAsync(
        () => DBService.instance.getGroupMembers(h.changes.last.single.id),
      );
      expect(members!.single.role, 'owner');
      expect(members.single.userId, 'u1');
      // It is sent to the cloud right away, not on the next app resume.
      expect(api.sent('POST', '/rest/v1/groups'), isNotEmpty);
      await tester.runAsync(RealtimeSyncService.instance.unsubscribeAll);
      await finishScreenTest(tester);
    });

    testWidgets('a nameless Group is not created', (tester) async {
      final h = await open(tester, signedIn: true, seedGroup: false);
      await tester.tap(find.text('Grup'));
      await settle(tester, rounds: 6);
      await tester.tap(find.text('Buat grup baru'));
      await settle(tester, rounds: 6);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Buat'));
      await settle(tester, rounds: 8);
      expect(h.changes, isEmpty);
      expect(find.text('Buat Grup Baru'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('"Gabung dengan undangan" opens the invite screen', (
      tester,
    ) async {
      await open(tester, signedIn: true, seedGroup: false);
      await tester.tap(find.text('Grup'));
      await settle(tester, rounds: 6);
      await tester.tap(find.text('Gabung dengan undangan'));
      await settle(tester, rounds: 12);
      expect(find.text('Grup'), findsNothing);
      await finishScreenTest(tester);
    });
  });
}
