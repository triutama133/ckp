import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/widgets/detected_tx_sheet.dart';

import '../helpers/screen_harness.dart';

DetectedTransaction detected(
  String id,
  double amount, {
  bool income = false,
  String? merchant,
}) => DetectedTransaction(
  id: id,
  sourcePackage: 'id.dana',
  sourceApp: 'DANA',
  amount: amount,
  isIncome: income,
  type: income ? 'income' : 'expense',
  merchant: merchant,
  suggestedCategory: 'Makan & Minum',
  detectedAt: DateTime.now(),
);

Future<void> seed(WidgetTester tester, List<DetectedTransaction> items) async {
  await prepareScreenTest(tester);
  tallScreen(tester);
  await tester.runAsync(() async {
    final db = await DBService.instance.database;
    await db.delete('detected_transactions');
    for (final i in items) {
      await DBService.instance.insertDetectedTransaction(i);
    }
    await DetectedTransactionService.instance.refreshPending();
  });
}

Future<void> show(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: PendingSuggestionsBanner())),
  );
  await settle(tester, rounds: 5);
}

void main() {
  testWidgets('shows nothing when there is nothing to confirm', (tester) async {
    await seed(tester, []);
    await show(tester);
    expect(find.text('Simpan'), findsNothing);
    expect(find.textContaining('terdeteksi'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('one detected payment can be saved as a transaction', (
    tester,
  ) async {
    await seed(tester, [detected('d1', 35000, merchant: 'Warung Bu Tini')]);
    await show(tester);

    expect(find.text('Terdeteksi dari notifikasi'), findsOneWidget);
    expect(find.textContaining('DANA'), findsOneWidget);
    expect(find.textContaining('Warung Bu Tini'), findsOneWidget);

    await tester.tap(find.text('Simpan'));
    await settle(tester, rounds: 10);

    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs, hasLength(1));
    expect(txs!.single.amount, 35000);
    expect(txs.single.isIncome, isFalse);
    expect(txs.single.category, 'Makan & Minum');
    // The banner goes away once it is handled.
    expect(find.text('Terdeteksi dari notifikasi'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('dismissing a suggestion records nothing', (tester) async {
    await seed(tester, [detected('d2', 12000)]);
    await show(tester);

    await tester.tap(find.byTooltip('Abaikan'));
    await settle(tester, rounds: 10);

    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs, isEmpty);
    expect(find.text('Terdeteksi dari notifikasi'), findsNothing);
    final left = await tester.runAsync(
      () => DBService.instance.getPendingDetectedTransactions(),
    );
    expect(left, isEmpty);
    await finishScreenTest(tester);
  });

  testWidgets('several detections ask for a review instead of one-tap save', (
    tester,
  ) async {
    await seed(tester, [
      detected('a', 10000),
      detected('b', 20000, income: true),
    ]);
    await show(tester);

    expect(find.text('2 transaksi terdeteksi'), findsOneWidget);
    expect(find.text('Tinjau'), findsOneWidget);
    expect(find.text('Simpan'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('the review sheet saves one and can dismiss all the rest', (
    tester,
  ) async {
    await seed(tester, [
      detected('a', 10000, merchant: 'Kopi Kenangan'),
      detected('b', 20000, income: true),
    ]);
    await show(tester);
    await tester.tap(find.text('Tinjau'));
    await settle(tester, rounds: 10);
    expect(find.text('Transaksi dari Notifikasi'), findsOneWidget);

    // Save the first row only.
    await tester.tap(find.text('Simpan').first);
    await settle(tester, rounds: 10);
    var txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs, hasLength(1));

    // Dismiss everything that is left.
    await tester.tap(find.text('Abaikan semua'));
    await settle(tester, rounds: 10);
    final left = await tester.runAsync(
      () => DBService.instance.getPendingDetectedTransactions(),
    );
    expect(left, isEmpty);
    txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs, hasLength(1));
    await finishScreenTest(tester);
  });
}
