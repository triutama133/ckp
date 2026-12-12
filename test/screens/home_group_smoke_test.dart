import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:catatan_keuangan_pintar/screens/home_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

void main() {
  testWidgets('Home opens on a new, empty install', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester, rounds: 10);
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
    await finishScreenTest(tester);
  });

  testWidgets('the bottom tabs open Chat, History and Menu', (tester) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester, rounds: 10);

    // Starts on Home, with its empty-state call to action.
    expect(find.text('Belum ada transaksi di periode ini'), findsOneWidget);

    await tester.tap(find.text('Chat').last);
    await settle(tester, rounds: 10);
    expect(find.text('Catat dengan mengetik'), findsOneWidget);

    await tester.tap(find.text('Riwayat').last);
    await settle(tester, rounds: 10);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Menu').last);
    await settle(tester, rounds: 10);
    expect(find.text('Tabungan Emas'), findsOneWidget);
    expect(find.text('Sinkronisasi'), findsOneWidget);

    await tester.tap(find.text('Beranda').last);
    await settle(tester, rounds: 10);
    expect(find.text('Total aset kamu sekarang'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('Menu search narrows the list of menu items', (tester) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Menu').last);
    await settle(tester, rounds: 10);

    await tester.enterText(find.byType(TextField).last, 'emas');
    await settle(tester, rounds: 8);
    expect(find.text('Tabungan Emas'), findsOneWidget);
    expect(find.text('Sinkronisasi'), findsNothing);
    await finishScreenTest(tester);
  });

  Future<void> seedGroup(WidgetTester tester, String me) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      final db = await DBService.instance.database;
      await db.delete('group_members');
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
          id: 'm-owner',
          groupId: 'g1',
          userId: 'local_user',
          role: 'owner',
          status: 'accepted',
          joinedAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertGroupMember(
        GroupMember(
          id: 'm-siti',
          groupId: 'g1',
          userId: 'siti',
          role: me == 'owner' ? 'member' : 'admin',
          status: 'accepted',
          joinedAt: DateTime(2026),
        ),
      );
    });
  }

  testWidgets('the owner sees members and the owner-only actions', (
    tester,
  ) async {
    await seedGroup(tester, 'owner');
    await tester.pumpWidget(
      MaterialApp(
        home: GroupSettingsScreen(groupId: 'g1', currentUserId: 'local_user'),
      ),
    );
    await settle(tester, rounds: 15);

    expect(find.text('2 anggota'), findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Undang'), findsOneWidget);
    expect(find.text('Transfer Ownership'), findsOneWidget);
    expect(find.text('Keluar dari Grup'), findsWidgets);
    await finishScreenTest(tester);
  });

  testWidgets('the owner can make a member admin and remove them', (
    tester,
  ) async {
    await seedGroup(tester, 'owner');
    await tester.pumpWidget(
      MaterialApp(
        home: GroupSettingsScreen(groupId: 'g1', currentUserId: 'local_user'),
      ),
    );
    await settle(tester, rounds: 15);

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await settle(tester, rounds: 5);
    await tester.tap(find.text('Jadikan admin'));
    await settle(tester, rounds: 10);
    final members = await tester.runAsync(
      () => DBService.instance.getGroupMembers('g1'),
    );
    expect(members!.firstWhere((m) => m.userId == 'siti').role, 'admin');

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await settle(tester, rounds: 5);
    await tester.tap(find.text('Keluarkan dari grup'));
    await settle(tester, rounds: 5);
    expect(find.text('Hapus member'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Hapus'));
    await settle(tester, rounds: 10);
    final left = await tester.runAsync(
      () => DBService.instance.getGroupMembers('g1'),
    );
    expect(left!.where((m) => m.status == 'accepted').map((m) => m.userId), [
      'local_user',
    ]);
    await finishScreenTest(tester);
  });

  testWidgets('a plain member cannot manage anyone or transfer ownership', (
    tester,
  ) async {
    await seedGroup(tester, 'member');
    await tester.pumpWidget(
      MaterialApp(
        home: GroupSettingsScreen(groupId: 'g1', currentUserId: 'nobody'),
      ),
    );
    await settle(tester, rounds: 15);

    // Only the header's own menu may exist, not one per member row.
    expect(find.text('Transfer Ownership'), findsNothing);
    expect(find.text('Jadikan admin'), findsNothing);
    await finishScreenTest(tester);
  });
}
