import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/dashboard_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Future<void> add(String id, double amount, bool income, String category) =>
    DBService.instance.insertTransaction(
      TransactionModel(
        id: id,
        amount: amount,
        currency: 'IDR',
        category: category,
        description: id,
        date: DateTime.now(),
        createdAt: DateTime.now(),
        isIncome: income,
        type: income ? 'income' : 'expense',
      ),
    );

void main() {
  testWidgets('shows this month\'s totals, recent entries and spending', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      await add('gajian', 8000000, true, 'Gaji');
      await add('makan', 1250000, false, 'Makan & Minum');
      await add('bensin', 300000, false, 'Bensin');
    });
    await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
    await settle(tester, rounds: 15);

    expect(find.text('Pemasukan'), findsOneWidget);
    expect(find.text('Rp 8.000.000'), findsWidgets);
    expect(find.text('Pengeluaran'), findsOneWidget);
    // 1.250.000 + 300.000
    expect(find.text('Rp 1.550.000'), findsWidgets);
    // Left over: 8.000.000 - 1.550.000, also the cash balance.
    expect(find.text('Rp 6.450.000'), findsWidgets);

    expect(find.text('Transaksi terbaru'), findsOneWidget);
    expect(find.text('gajian'), findsOneWidget);
    expect(find.text('-Rp 1.250.000'), findsWidgets);
    expect(find.text('+Rp 8.000.000'), findsWidgets);
    expect(find.textContaining('Makan & Minum (Rp 1.250.000)'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('switching the period reloads without errors', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() => add('x', 100000, false, 'Bensin'));
    await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
    await settle(tester, rounds: 10);

    for (final label in ['Hari ini', 'Minggu ini', 'Tahun ini', 'Bulan ini']) {
      await tester.tap(find.text(label).first);
      await settle(tester, rounds: 8);
      expect(tester.takeException(), isNull, reason: label);
      expect(find.text('Pengeluaran'), findsOneWidget, reason: label);
    }
    // Today's entry belongs to every one of those periods.
    expect(find.text('x'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('an empty ledger shows zero totals, not an error', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
    await settle(tester, rounds: 10);

    expect(find.text('Rp 0'), findsWidgets);
    expect(find.textContaining('Gagal memuat'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('total assets add cash, savings goals and gold', (tester) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
    tallScreen(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertAccount(
        Account(
          id: 'bri',
          name: 'BRI',
          type: 'bank',
          balance: 5000000,
          openingBalance: 5000000,
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertGoal(
        Goal(
          id: 'haji',
          name: 'Haji',
          targetAmount: 5000000,
          currentAmount: 1000000,
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertGoldType(
        GoldType(
          id: 'antam',
          name: 'Antam',
          pricePerGram: 1500000,
          currency: 'IDR',
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.upsertGoldHolding(
        GoldHolding(
          id: 'h',
          typeId: 'antam',
          grams: 2,
          purchasePrice: 1400000,
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 't',
          amount: 450000,
          currency: 'IDR',
          category: 'Makan & Minum',
          description: 'x',
          date: DateTime.now(),
          createdAt: DateTime.now(),
          isIncome: false,
          type: 'expense',
          accountId: 'bri',
        ),
      );
    });
    await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
    await settle(tester, rounds: 15);

    // 5.000.000 cash + 1.000.000 saved + 2 g x 1.500.000 gold
    expect(find.text('Total aset kamu sekarang'), findsOneWidget);
    expect(find.text('Rp 9.000.000'), findsOneWidget);
    expect(find.text('Rp 1.000.000'), findsWidgets);
    expect(find.text('2.00 g'), findsWidgets);

    // Goals card and gold portfolio.
    expect(find.text('Haji'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    expect(find.text('Rp 4.000.000'), findsOneWidget);
    expect(find.text('Portfolio Emas'), findsWidgets);
    expect(find.textContaining('Antam (2.00g)'), findsOneWidget);

    // Spending beyond income is called out.
    expect(find.text('Defisit Keuangan'), findsOneWidget);
    expect(find.text('Makan & Minum (Rp 450.000)'), findsOneWidget);
    await finishScreenTest(tester);
  });
}
