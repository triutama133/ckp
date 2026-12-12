import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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

  group('the period dialog', () {
    Future<void> openDialog(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Lainnya'));
      await tester.tap(find.text('Lainnya'));
      await settle(tester, rounds: 6);
      expect(find.text('Pilih Periode'), findsOneWidget);
    }

    Future<void> seedTwoMonths(WidgetTester tester) =>
        tester.runAsync(() async {
          final now = DateTime.now();
          await DBService.instance.insertTransaction(
            TransactionModel(
              id: 'lalu',
              amount: 400000,
              currency: 'IDR',
              category: 'Bensin',
              description: 'bulan lalu',
              date: DateTime(now.year, now.month - 1, 10, 12),
              createdAt: DateTime(now.year, now.month - 1, 10, 12),
              type: 'expense',
            ),
          );
          await add('kini', 100000, false, 'Bensin');
        });

    testWidgets('"Bulan Lalu" shows last month only, labelled with its dates', (
      tester,
    ) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await seedTwoMonths(tester);
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await settle(tester, rounds: 10);

      await openDialog(tester);
      await tester.tap(find.text('Bulan Lalu'));
      await settle(tester, rounds: 12);
      expect(find.textContaining('—'), findsWidgets);
      expect(find.text('bulan lalu'), findsOneWidget);
      expect(find.text('Rp 400.000'), findsWidgets);
      await finishScreenTest(tester);
    });

    testWidgets('"Minggu Lalu" opens a custom range too', (tester) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await settle(tester, rounds: 10);
      await openDialog(tester);
      await tester.tap(find.text('Minggu Lalu'));
      await settle(tester, rounds: 12);
      expect(find.textContaining('—'), findsWidgets);
      expect(tester.takeException(), isNull);
      await finishScreenTest(tester);
    });

    testWidgets('the month comparison shows both months', (tester) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await seedTwoMonths(tester);
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await settle(tester, rounds: 10);
      await openDialog(tester);
      await tester.tap(find.text('Bulan Ini vs Bulan Lalu'));
      await settle(tester, rounds: 14);
      expect(find.text('Bulan Ini vs Lalu'), findsWidgets);
      expect(tester.takeException(), isNull);
      await finishScreenTest(tester);
    });

    testWidgets('the year comparison loads without errors', (tester) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await seedTwoMonths(tester);
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await settle(tester, rounds: 10);
      await openDialog(tester);
      await tester.tap(find.text('Tahun Ini vs Tahun Lalu'));
      await settle(tester, rounds: 14);
      expect(find.text('Tahun Ini vs Lalu'), findsWidgets);
      expect(tester.takeException(), isNull);
      await finishScreenTest(tester);
    });

    testWidgets('the quick presets go back to the normal periods', (
      tester,
    ) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await settle(tester, rounds: 10);
      for (final label in [
        'Hari Ini',
        'Minggu Ini',
        'Bulan Ini',
        'Tahun Ini',
      ]) {
        await openDialog(tester);
        await tester.tap(find.text(label).last);
        await settle(tester, rounds: 8);
        expect(tester.takeException(), isNull, reason: label);
      }
      await finishScreenTest(tester);
    });

    testWidgets('closing the date picker keeps the current period', (
      tester,
    ) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: [Locale('id'), Locale('en')],
          home: DashboardScreen(),
        ),
      );
      await settle(tester, rounds: 10);
      await openDialog(tester);
      await tester.tap(find.text('Pilih Tanggal Custom'));
      await settle(tester, rounds: 8);
      await tester.tap(find.byType(CloseButton));
      await settle(tester, rounds: 8);
      expect(find.text('Lainnya'), findsOneWidget);
      await finishScreenTest(tester);
    });

    testWidgets('the payday cycle chip loads', (tester) async {
      await prepareScreenTest(tester);
      tallScreen(tester);
      await tester.runAsync(() => add('x', 100000, false, 'Bensin'));
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await settle(tester, rounds: 10);
      await tester.ensureVisible(find.text('Siklus gaji'));
      await tester.tap(find.text('Siklus gaji'));
      await settle(tester, rounds: 10);
      expect(tester.takeException(), isNull);
      await finishScreenTest(tester);
    });
  });
}
