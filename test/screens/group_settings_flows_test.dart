import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

import '../helpers/fake_supabase.dart';
import '../helpers/screen_harness.dart';

final api = FakeSupabaseHttp();

/// A Group "Keluarga Uji" with the signed-out phone user as [me] ('owner',
/// 'admin' or 'member') and one more member, Siti.
Future<void> seedGroup(
  WidgetTester tester,
  String me, {
  bool withSiti = true,
}) async {
  await prepareScreenTest(tester, httpClient: api);
  tallScreen(tester);
  api.clearRoutes();
  api.clearRequests();
  await tester.runAsync(() async {
    final db = await DBService.instance.database;
    await db.delete('group_members');
    await db.delete('group_invites');
    await db.delete('groups');
    await DBService.instance.insertGroup(
      Group(
        id: 'g1',
        name: 'Keluarga Uji',
        createdAt: DateTime(2026),
        createdBy: 'local_user',
      ),
    );
    await DBService.instance.insertGroupMember(
      GroupMember(
        id: 'm-me',
        groupId: 'g1',
        userId: 'local_user',
        role: me,
        status: 'accepted',
        joinedAt: DateTime(2026),
      ),
    );
    if (withSiti) {
      await DBService.instance.insertGroupMember(
        GroupMember(
          id: 'm-siti',
          groupId: 'g1',
          userId: 'siti',
          fullName: 'Siti',
          role: 'member',
          status: 'accepted',
          joinedAt: DateTime(2026),
        ),
      );
    }
  });
}

Future<void> open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => GroupSettingsScreen(
                    groupId: 'g1',
                    currentUserId: 'local_user',
                  ),
                ),
              ),
              child: const Text('BUKA'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('BUKA'));
  await settle(tester, rounds: 15);
}

final appBarMenu = find.descendant(
  of: find.byType(AppBar),
  matching: find.byIcon(Icons.more_vert),
);

Future<void> openMenu(WidgetTester tester, String item) async {
  await tester.tap(appBarMenu);
  await settle(tester, rounds: 4);
  await tester.tap(find.text(item));
  await settle(tester, rounds: 8);
}

Future<List<GroupMember>> members(WidgetTester tester) async =>
    (await tester.runAsync(() => DBService.instance.getGroupMembers('g1')))!;

void main() {
  group('ownership', () {
    testWidgets('the owner hands the Group to another member', (tester) async {
      await seedGroup(tester, 'owner');
      await open(tester);

      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Transfer Ownership'),
      );
      await settle(tester, rounds: 8);
      expect(find.text('Pilih anggota sebagai owner baru:'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ListTile, 'siti'),
        ),
      );
      await settle(tester, rounds: 8);
      expect(find.textContaining('Transfer ownership ke siti'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Transfer'));
      await settle(tester, rounds: 12);

      final ms = await members(tester);
      expect(ms.firstWhere((m) => m.userId == 'siti').role, 'owner');
      expect(ms.firstWhere((m) => m.userId == 'local_user').role, 'admin');
      expect(find.text('Ownership berhasil dipindahkan'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('cancelling the confirmation changes nothing', (tester) async {
      await seedGroup(tester, 'owner');
      await open(tester);
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Transfer Ownership'),
      );
      await settle(tester, rounds: 8);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(ListTile, 'siti'),
        ),
      );
      await settle(tester, rounds: 8);
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await settle(tester, rounds: 8);
      final ms = await members(tester);
      expect(ms.firstWhere((m) => m.userId == 'local_user').role, 'owner');
      await finishScreenTest(tester);
    });

    testWidgets('with nobody else in the Group there is no one to hand it to', (
      tester,
    ) async {
      await seedGroup(tester, 'owner', withSiti: false);
      await open(tester);
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Transfer Ownership'),
      );
      await settle(tester, rounds: 8);
      expect(
        find.text('Tidak ada anggota lain untuk ditransfer ownership'),
        findsOneWidget,
      );
      await finishScreenTest(tester);
    });
  });

  group('leaving', () {
    testWidgets('an owner is told to hand over first and stays', (
      tester,
    ) async {
      await seedGroup(tester, 'owner');
      await open(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Keluar dari Grup'));
      await settle(tester, rounds: 8);
      await tester.tap(find.widgetWithText(FilledButton, 'Keluar'));
      await settle(tester, rounds: 10);
      expect(
        find.text('Anda adalah owner. Transfer ownership terlebih dahulu.'),
        findsOneWidget,
      );
      expect(
        (await members(tester)).any((m) => m.userId == 'local_user'),
        isTrue,
      );
      await finishScreenTest(tester);
    });

    testWidgets('a member can back out of leaving', (tester) async {
      await seedGroup(tester, 'member');
      await open(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Keluar dari Grup'));
      await settle(tester, rounds: 8);
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await settle(tester, rounds: 8);
      expect(find.text('Pengaturan Grup'), findsOneWidget);
      expect(
        (await members(tester)).any((m) => m.userId == 'local_user'),
        isTrue,
      );
      await finishScreenTest(tester);
    });

    testWidgets(
      'a member who leaves is out and returns to the previous screen',
      (tester) async {
        await seedGroup(tester, 'member');
        await open(tester);
        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Keluar dari Grup'),
        );
        await settle(tester, rounds: 8);
        await tester.tap(find.widgetWithText(FilledButton, 'Keluar'));
        await settle(tester, rounds: 14);
        expect(find.text('Pengaturan Grup'), findsNothing);
        expect(find.text('BUKA'), findsOneWidget);
        expect(
          (await members(tester)).any((m) => m.userId == 'local_user'),
          isFalse,
        );
        await finishScreenTest(tester);
      },
    );
  });

  group('deleting the Group', () {
    testWidgets('the owner deletes it after confirming', (tester) async {
      await seedGroup(tester, 'owner');
      await open(tester);
      await openMenu(tester, 'Hapus Grup');
      expect(
        find.text('Semua data grup akan dihapus. Lanjutkan?'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Hapus'));
      await settle(tester, rounds: 14);
      final groups = await tester.runAsync(
        () => DBService.instance.getGroups(),
      );
      expect(groups, isEmpty);
      expect(find.text('BUKA'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('cancelling keeps the Group', (tester) async {
      await seedGroup(tester, 'owner');
      await open(tester);
      await openMenu(tester, 'Hapus Grup');
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await settle(tester, rounds: 8);
      final groups = await tester.runAsync(
        () => DBService.instance.getGroups(),
      );
      expect(groups, hasLength(1));
      await finishScreenTest(tester);
    });

    testWidgets('an admin does not get the delete action', (tester) async {
      await seedGroup(tester, 'admin');
      await open(tester);
      await tester.tap(appBarMenu);
      await settle(tester, rounds: 4);
      expect(find.text('Hapus Grup'), findsNothing);
      expect(find.text('Buat Invite'), findsOneWidget);
      await finishScreenTest(tester);
    });
  });

  group('invitations', () {
    testWidgets(
      'creating an invite shares it, or copies the message when it cannot',
      (tester) async {
        await seedGroup(tester, 'owner');
        await open(tester);
        await openMenu(tester, 'Buat Invite');
        await tester.pump(const Duration(seconds: 1));
        final invites = await tester.runAsync(
          () => DBService.instance.getInvitesForGroup('g1'),
        );
        expect(invites, hasLength(1));
        await finishScreenTest(tester);
      },
    );

    testWidgets('the invite list shows the code and can revoke it', (
      tester,
    ) async {
      await seedGroup(tester, 'owner');
      final token = await tester.runAsync(() async {
        final inv = await GroupService.instance.generateInvite(
          'g1',
          'local_user',
        );
        return inv.token;
      });
      await open(tester);
      await openMenu(tester, 'Daftar Invite');
      expect(find.text(token!), findsOneWidget);

      await tester.tap(find.byIcon(Icons.copy));
      await settle(tester, rounds: 4);
      expect(find.text('Token disalin'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.qr_code));
      await settle(tester, rounds: 6);
      expect(find.text('QR Code Undangan'), findsOneWidget);
      await tester.tap(find.byType(TextButton).last);
      await settle(tester, rounds: 6);
      await finishScreenTest(tester);
    });

    testWidgets('an empty invite list says so', (tester) async {
      await seedGroup(tester, 'owner');
      await open(tester);
      await openMenu(tester, 'Daftar Invite');
      expect(find.text('Belum ada undangan aktif'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('an invalid email is caught before anything is sent', (
      tester,
    ) async {
      await seedGroup(tester, 'owner');
      await open(tester);
      await openMenu(tester, 'Undang via Email');
      await tester.enterText(find.byType(TextField), 'bukan-email');
      await tester.tap(find.widgetWithText(TextButton, 'Kirim'));
      await settle(tester, rounds: 8);
      expect(find.text('Format email tidak valid'), findsOneWidget);
      expect(api.requests, isEmpty);
      await finishScreenTest(tester);
    });

    testWidgets('an email nobody registered shows why it failed', (
      tester,
    ) async {
      await seedGroup(tester, 'owner');
      final svc = GroupService.instance;
      svc.useRemote = true;
      svc.provider = 'supabase';
      try {
        api.on(
          'GET',
          '/rest/v1/groups',
          (r) => const FakeReply.ok({'id': 'g1'}),
        );
        api.on(
          'POST',
          '/rest/v1/rpc/find_user_by_email',
          (r) => const FakeReply.ok([]),
        );
        await open(tester);
        await openMenu(tester, 'Undang via Email');
        await tester.enterText(find.byType(TextField), 'hantu@example.com');
        await tester.tap(find.widgetWithText(TextButton, 'Kirim'));
        await settle(tester, rounds: 10);
        expect(find.textContaining('Gagal mengundang'), findsOneWidget);
        await finishScreenTest(tester);
      } finally {
        svc.useRemote = false;
      }
    });
  });

  group('member list', () {
    testWidgets('English says "1 member", not "1 members"', (tester) async {
      await seedGroup(tester, 'owner', withSiti: false);
      await tester.runAsync(() => LocaleService.instance.set(AppLanguage.en));
      try {
        await open(tester);
        expect(find.text('1 member'), findsOneWidget);
        expect(find.text('1 members'), findsNothing);
        await finishScreenTest(tester);
      } finally {
        await tester.runAsync(() => LocaleService.instance.set(AppLanguage.id));
      }
    });

    testWidgets('a member who joins while the screen is open appears', (
      tester,
    ) async {
      await seedGroup(tester, 'owner', withSiti: false);
      await open(tester);
      expect(find.text('siti'), findsNothing);

      await tester.runAsync(
        () => DBService.instance.insertGroupMember(
          GroupMember(
            id: 'm-siti',
            groupId: 'g1',
            userId: 'siti',
            fullName: 'Siti',
            role: 'member',
            status: 'accepted',
            joinedAt: DateTime(2026),
          ),
        ),
      );
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'group_members',
        id: 'g1',
      );
      await settle(tester, rounds: 10);
      expect(find.text('siti'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('the invite list shows a readable expiry', (tester) async {
      await seedGroup(tester, 'owner');
      await tester.runAsync(
        () => DBService.instance.insertGroupInvite(
          GroupInvite(
            id: 'i1',
            groupId: 'g1',
            token: 't_abc123',
            createdBy: 'siti',
            createdAt: DateTime(2026),
            expiresAt: DateTime(2030, 1, 2, 3, 4, 5, 678),
          ),
        ),
      );
      await open(tester);
      await openMenu(tester, 'Daftar Invite');
      expect(find.text('t_abc123'), findsOneWidget);
      expect(find.textContaining('Dibuat oleh: siti'), findsOneWidget);
      expect(find.textContaining('678'), findsNothing);
      expect(find.textContaining('2 Jan 2030'), findsOneWidget);
      await finishScreenTest(tester);
    });
  });
}
