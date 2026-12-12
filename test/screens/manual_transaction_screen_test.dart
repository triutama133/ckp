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

  testWidgets('saving an expense with an amount and category stores it', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ManualTransactionScreen()));
    await settle(tester, rounds: 10);

    await tester.enterText(find.byType(TextField).first, '45000');
    await tester.pump();
    await tester.tap(find.text('Makan & Minum'));
    await settle(tester, rounds: 3);
    await tester.tap(find.textContaining('Simpan').last);
    await settle(tester, rounds: 15);

    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs, hasLength(1));
    expect(txs!.single.amount, 45000);
    expect(txs.single.isIncome, isFalse);
    expect(txs.single.type, 'expense');
    await finishScreenTest(tester);
  });

  testWidgets('an amount without a category is refused', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ManualTransactionScreen()));
    await settle(tester, rounds: 10);

    final before = (await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    ))!.length;
    await tester.enterText(find.byType(TextField).first, '12000');
    await tester.pump();
    await tester.tap(find.textContaining('Simpan').last);
    await settle(tester, rounds: 5);

    expect(find.text('Pilih kategori terlebih dahulu'), findsOneWidget);
    final after = (await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    ))!.length;
    expect(after, before);
    await finishScreenTest(tester);
  });

  testWidgets('income uses its own categories and saves as income', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ManualTransactionScreen()));
    await settle(tester, rounds: 10);

    await tester.tap(find.text('Pemasukan'));
    await settle(tester, rounds: 5);
    // Expense-only categories are not offered for income.
    expect(find.text('Bensin'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '3000000');
    await tester.pump();
    await tester.tap(find.text('Bonus & THR'));
    await settle(tester, rounds: 3);
    await tester.tap(find.textContaining('Simpan').last);
    await settle(tester, rounds: 15);

    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    final income = txs!.where((t) => t.isIncome && t.amount == 3000000);
    expect(income, hasLength(1));
    await finishScreenTest(tester);
  });

  testWidgets('a transfer needs both accounts, then moves the money', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertAccount(
        Account(
          id: 'bri',
          name: 'BRI',
          type: 'bank',
          balance: 1000000,
          openingBalance: 1000000,
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertAccount(
        Account(
          id: 'dana',
          name: 'DANA',
          type: 'ewallet',
          balance: 0,
          openingBalance: 0,
          createdAt: DateTime(2026),
        ),
      );
    });
    await tester.pumpWidget(const MaterialApp(home: ManualTransactionScreen()));
    await settle(tester, rounds: 10);

    await tester.tap(find.text('Transfer'));
    await settle(tester, rounds: 8);
    await tester.enterText(find.byType(TextField).first, '200000');
    await tester.pump();

    // No source account yet.
    await tester.tap(find.textContaining('Simpan').last);
    await settle(tester, rounds: 6);
    expect(find.text('Pilih akun sumber transfer'), findsOneWidget);

    Future<void> pick(String field, String account) async {
      await tester.tap(find.textContaining(field).first);
      await settle(tester, rounds: 8);
      await tester.tap(find.textContaining(account).last);
      await settle(tester, rounds: 8);
    }

    await pick('Dari akun', 'BRI');
    // Source chosen, destination still missing. Let the first message pass.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 6));
    await tester.tap(find.textContaining('Simpan').last);
    await settle(tester, rounds: 6);
    final stored = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(stored, isEmpty);

    await pick('Ke akun', 'DANA');
    await tester.tap(find.textContaining('Simpan').last);
    await settle(tester, rounds: 15);

    final accts = await tester.runAsync(() => DBService.instance.getAccounts());
    final bal = {for (final a in accts!) a.id: a.balance};
    expect(bal['bri'], 800000);
    expect(bal['dana'], 200000);
    final txs = await tester.runAsync(
      () => DBService.instance.getRecentTransactions(10),
    );
    expect(txs!.map((t) => t.type).toSet(), {'transfer_out', 'transfer_in'});
    await finishScreenTest(tester);
  });
}
