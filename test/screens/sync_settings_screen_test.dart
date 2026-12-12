import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/screens/sync_settings_screen.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

import '../helpers/screen_harness.dart';

Future<void> open(WidgetTester tester) async {
  await prepareScreenTest(tester);
  tallScreen(tester);
  await tester.pumpWidget(const MaterialApp(home: SyncSettingsScreen()));
  await settle(tester, rounds: 8);
}

void main() {
  tearDownAll(() => SyncService.instance.stopAutoSync());

  testWidgets('a phone that never synced says so', (tester) async {
    await open(tester);
    expect(find.text('Terakhir sinkron'), findsOneWidget);
    expect(find.text('Belum pernah'), findsOneWidget);
    expect(find.text('Prioritas terbaru'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('Sync now while signed out asks to sign in and stays local', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Sinkronkan sekarang'));
    await settle(tester, rounds: 5);
    expect(
      find.text('Masuk dulu untuk sinkronisasi. Data di HP ini tetap aman.'),
      findsOneWidget,
    );
    expect(find.text('Belum pernah'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('the auto-sync switch is remembered', (tester) async {
    await open(tester);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

    await tester.tap(find.byType(Switch));
    await settle(tester, rounds: 5);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(prefs!.getBool('sync_auto_enabled'), isFalse);

    await tester.tap(find.byType(Switch));
    await settle(tester, rounds: 5);
    expect(prefs.getBool('sync_auto_enabled'), isTrue);
    // Turning it on starts a background timer; stop it so the test can end.
    SyncService.instance.stopAutoSync();
    await finishScreenTest(tester);
  });

  testWidgets('a saved last-sync time and strategy are shown on open', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    SharedPreferences.setMockInitialValues({
      'sync_last_at': DateTime(2026, 5, 6, 7, 8).millisecondsSinceEpoch,
      'sync_conflict_strategy': 'local_wins',
    });
    await tester.pumpWidget(const MaterialApp(home: SyncSettingsScreen()));
    await settle(tester, rounds: 8);
    expect(find.text('Belum pernah'), findsNothing);
    expect(find.text('Prioritas terbaru'), findsNothing);
    await finishScreenTest(tester);
  });
}
