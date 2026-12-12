import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/widgets/installment_sheet.dart';

import '../helpers/screen_harness.dart';

Future<void> open(WidgetTester tester) async {
  await prepareScreenTest(
    tester,
    prefs: {'app_language': 'id', 'app_currency': 'IDR'},
  );
  tallScreen(tester);
  await tester.runAsync(() async {
    final db = await DBService.instance.database;
    await db.delete('installments');
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => showInstallmentsSheet(context),
              child: const Text('BUKA'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('BUKA'));
  await settle(tester, rounds: 10);
}

Future<void> addPlan(
  WidgetTester tester,
  String title,
  String monthly,
  String months,
) async {
  await tester.tap(find.text('Tambah'));
  await settle(tester, rounds: 5);
  await tester.enterText(find.byType(TextField).at(0), title);
  await tester.enterText(find.byType(TextField).at(1), monthly);
  await tester.enterText(find.byType(TextField).at(2), months);
  await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
  await settle(tester, rounds: 12);
}

void main() {
  testWidgets('with no plans the sheet says so', (tester) async {
    await open(tester);
    expect(find.text('Tidak ada cicilan aktif.'), findsOneWidget);
    expect(find.text('Cicilan & PayLater'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('a plan can be added and shows its progress', (tester) async {
    await open(tester);
    await addPlan(tester, 'Laptop', '500000', '6');
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.textContaining('0/6 bln'), findsOneWidget);
    expect(find.textContaining('sisa Rp 3.000.000'), findsOneWidget);
    final plans = await tester.runAsync(
      () => DBService.instance.getActiveInstallments(),
    );
    expect(plans!.single.monthlyAmount, 500000);
    expect(plans.single.totalMonths, 6);
    await finishScreenTest(tester);
  });

  testWidgets('an incomplete form adds nothing', (tester) async {
    await open(tester);
    await addPlan(tester, 'Laptop', '500000', '1'); // tenor must be 2 or more
    await addPlan(tester, '', '500000', '6');
    await addPlan(tester, 'Laptop', '0', '6');
    final plans = await tester.runAsync(
      () => DBService.instance.getActiveInstallments(),
    );
    expect(plans, isEmpty);
    expect(find.text('Tidak ada cicilan aktif.'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('cancelling the form adds nothing', (tester) async {
    await open(tester);
    await tester.tap(find.text('Tambah'));
    await settle(tester, rounds: 5);
    await tester.tap(find.widgetWithText(TextButton, 'Batal'));
    await settle(tester, rounds: 6);
    expect(find.text('Tidak ada cicilan aktif.'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('paying a month records an expense and moves the progress', (
    tester,
  ) async {
    await open(tester);
    await addPlan(tester, 'Laptop', '500000', '6');
    await tester.tap(find.text('Bayar bln ini'));
    await settle(tester, rounds: 20);
    expect(find.text('Pembayaran 1/6 dicatat.'), findsOneWidget);
    expect(find.textContaining('1/6 bln'), findsOneWidget);
    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs!.single.amount, 500000);
    expect(txs.single.isIncome, isFalse);
    await finishScreenTest(tester);
  });

  testWidgets('paying the same plan twice in a row is refused', (tester) async {
    await open(tester);
    await addPlan(tester, 'Laptop', '500000', '6');
    await tester.tap(find.text('Bayar bln ini'));
    await settle(tester, rounds: 20);
    await tester.tap(find.text('Bayar bln ini'));
    await settle(tester, rounds: 12);
    expect(find.textContaining('baru saja dibayar'), findsOneWidget);
    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs, hasLength(1));
    await finishScreenTest(tester);
  });
}
