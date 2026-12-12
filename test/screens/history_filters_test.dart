import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Future<void> add(String id, String d, double a, bool inc, String cat) =>
    DBService.instance.insertTransaction(
      TransactionModel(
        id: id,
        amount: a,
        currency: 'IDR',
        category: cat,
        description: d,
        date: DateTime.now(),
        createdAt: DateTime.now(),
        isIncome: inc,
        type: inc ? 'income' : 'expense',
      ),
    );

void main() {
  testWidgets('History totals, type filter and search work together', (
    tester,
  ) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
    tallScreen(tester);
    await tester.runAsync(() async {
      await add('1', 'kopi susu', 25000, false, 'Makan & Minum');
      await add('2', 'bensin motor', 50000, false, 'Bensin');
      await add('3', 'gaji bulanan', 5000000, true, 'Gaji');
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: TransactionHistoryScreen(initialPocket: 'personal'),
      ),
    );
    await settle(tester, rounds: 12);

    // Everything, with the period totals on top.
    expect(find.text('Rp 5.000.000'), findsWidgets);
    expect(find.text('Rp 75.000'), findsOneWidget);
    expect(find.text('Rp 4.925.000'), findsOneWidget);
    expect(find.text('gaji bulanan'), findsOneWidget);
    expect(find.text('kopi susu'), findsOneWidget);
    expect(find.text('bensin motor'), findsOneWidget);

    // Only income.
    await tester.tap(find.text('Pemasukan').first);
    await settle(tester, rounds: 8);
    expect(find.text('gaji bulanan'), findsOneWidget);
    expect(find.text('kopi susu'), findsNothing);

    // Searching inside that filter finds nothing.
    final search = find.widgetWithText(
      TextField,
      'Cari catatan atau kategori...',
    );
    await tester.enterText(search, 'kopi');
    await settle(tester, rounds: 8);
    expect(find.text('Tidak ada transaksi'), findsOneWidget);

    // Back to everything: the search now finds only the coffee.
    await tester.tap(find.text('Semua').last);
    await settle(tester, rounds: 8);
    expect(find.text('kopi susu'), findsOneWidget);
    expect(find.text('bensin motor'), findsNothing);
    expect(find.text('gaji bulanan'), findsNothing);

    // A category name is searchable too.
    await tester.enterText(search, 'bensin');
    await settle(tester, rounds: 8);
    expect(find.text('bensin motor'), findsOneWidget);
    expect(find.text('kopi susu'), findsNothing);
    await finishScreenTest(tester);
  });
}
