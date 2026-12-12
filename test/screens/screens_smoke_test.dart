import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/dashboard_screen.dart';
import 'package:catatan_keuangan_pintar/screens/gold_savings_screen.dart';
import 'package:catatan_keuangan_pintar/screens/manual_transaction_screen.dart';
import 'package:catatan_keuangan_pintar/screens/notifications_screen.dart';

import '../helpers/screen_harness.dart';

/// Opens a screen on an empty database and checks it draws without throwing.
void main() {
  final screens = <String, Widget Function()>{
    'Dashboard': () => const DashboardScreen(),
    'Gold savings': () => const GoldSavingsScreen(),
    'Manual entry': () => const ManualTransactionScreen(),
    'Notifications': () => const NotificationsScreen(),
  };

  for (final e in screens.entries) {
    testWidgets('${e.key} opens on a new, empty install', (tester) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await tester.pumpWidget(MaterialApp(home: e.value()));
      await settle(tester, rounds: 10);
      expect(tester.takeException(), isNull);
      expect(find.byType(Scaffold), findsWidgets);
      await finishScreenTest(tester);
    });
  }
}
