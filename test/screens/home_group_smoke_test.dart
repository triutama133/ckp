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
}
