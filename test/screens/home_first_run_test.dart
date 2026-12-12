import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/home_screen.dart';

import '../helpers/screen_harness.dart';

// Kept in its own file: the first-run setup is remembered for the rest of the
// process, so it must be the only Home test in it.
void main() {
  testWidgets('a first-time user is offered the quick setup', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(tester, rounds: 60);

    expect(find.text('Atur CoinVlo dalam 15 detik'), findsOneWidget);
    expect(find.text('1. Kapan tanggal gajianmu?'), findsOneWidget);
    expect(find.text('Tgl 25'), findsOneWidget);
    expect(find.text('Ke Beranda'), findsOneWidget);
    await finishScreenTest(tester);
  });
}
