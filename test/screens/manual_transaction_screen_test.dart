import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/manual_transaction_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

void main() {
  testWidgets('saving without an amount is refused and stores nothing', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ManualTransactionScreen()));
    await settle(tester, rounds: 10);

    final save = find.textContaining('Simpan');
    expect(save, findsWidgets);
    await tester.ensureVisible(save.last);
    await tester.tap(save.last, warnIfMissed: false);
    await settle(tester, rounds: 5);

    expect(find.text('Masukkan jumlah yang valid'), findsOneWidget);
    final all = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(all, isEmpty);
    await finishScreenTest(tester);
  });
}
