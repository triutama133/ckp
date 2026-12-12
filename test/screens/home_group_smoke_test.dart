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

  testWidgets('Group settings opens for a Group the user owns', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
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
          id: 'm1',
          groupId: 'g1',
          userId: 'local_user',
          fullName: 'Pemilik Uji',
          role: 'owner',
          status: 'accepted',
          joinedAt: DateTime(2026),
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: GroupSettingsScreen(groupId: 'g1', currentUserId: 'local_user'),
      ),
    );
    await settle(tester, rounds: 10);
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
    await finishScreenTest(tester);
  });

  testWidgets('the bottom tabs open Chat, History and Menu', (tester) async {
    await prepareScreenTest(tester);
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
    await prepareScreenTest(tester);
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
}
