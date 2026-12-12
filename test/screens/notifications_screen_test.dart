import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/screens/notifications_screen.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

import '../helpers/screen_harness.dart';

void main() {
  testWidgets('lists the settings and says when there is nothing new', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
    await settle(tester, rounds: 10);

    expect(find.text('Belum ada notifikasi.'), findsOneWidget);
    expect(find.text('Baca notifikasi transaksi'), findsOneWidget);
    expect(find.text('Aktivitas grup'), findsWidgets);
    expect(find.text('Insight harian'), findsOneWidget);
    // Group activity is on by default; the others are off until chosen.
    final values = tester
        .widgetList<SwitchListTile>(find.byType(SwitchListTile))
        .map((s) => s.value)
        .toList();
    expect(values, [false, false, true, false]);
    await finishScreenTest(tester);
  });

  testWidgets('turning group activity off is remembered', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: NotificationsScreen()));
    await settle(tester, rounds: 10);

    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    await tester.tap(find.byType(SwitchListTile).at(2));
    await settle(tester, rounds: 5);

    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile).at(2)).value,
      isFalse,
    );
    expect(
      prefs!.getBool(RealtimeSyncService.prefNotifyGroupActivity),
      isFalse,
    );

    await tester.tap(find.byType(SwitchListTile).at(2));
    await settle(tester, rounds: 5);
    expect(prefs.getBool(RealtimeSyncService.prefNotifyGroupActivity), isTrue);
    await finishScreenTest(tester);
  });
}
