import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/gold_savings_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

void main() {
  testWidgets('adds a gold type from the quick actions', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: GoldSavingsScreen()));
    await settle(tester, rounds: 10);

    await tester.tap(find.text('Tambah'));
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Kelola tipe & harga'));
    await settle(tester, rounds: 10);
    await tester.enterText(find.byType(TextField).at(0), 'Antam');
    await tester.enterText(find.byType(TextField).at(1), '1500000');
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await settle(tester, rounds: 15);

    final types = await tester.runAsync(
      () => DBService.instance.getGoldTypes(),
    );
    expect(types, hasLength(1));
    expect(types!.single.name, 'Antam');
    expect(types.single.pricePerGram, 1500000);
    expect(find.text('Antam'), findsWidgets);
    expect(find.text('Belum ada tipe emas'), findsNothing);
    await finishScreenTest(tester);
  });

  testWidgets('adds a holding of a gold type and shows the value', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(
      () => DBService.instance.insertGoldType(
        GoldType(
          id: 'antam',
          name: 'Antam',
          pricePerGram: 1500000,
          currency: 'IDR',
          createdAt: DateTime(2026),
        ),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: GoldSavingsScreen()));
    await settle(tester, rounds: 10);

    await tester.tap(find.text('Tambah'));
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Tambah emas'));
    await settle(tester, rounds: 10);
    expect(find.text('Tambah Holdings'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Jumlah (gram)'),
      '2',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await settle(tester, rounds: 15);

    final holdings = await tester.runAsync(
      () => DBService.instance.getGoldHoldings(),
    );
    expect(holdings, hasLength(1));
    expect(holdings!.single.grams, 2);
    expect(holdings.single.typeId, 'antam');
    // 2 g x Rp 1.500.000
    expect(find.textContaining('3.000.000'), findsWidgets);
    await finishScreenTest(tester);
  });

  testWidgets('a holding of 0 grams is refused', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(
      () => DBService.instance.insertGoldType(
        GoldType(
          id: 'ubs',
          name: 'UBS',
          pricePerGram: 1400000,
          currency: 'IDR',
          createdAt: DateTime(2026),
        ),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: GoldSavingsScreen()));
    await settle(tester, rounds: 10);

    await tester.tap(find.text('Tambah'));
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Tambah emas'));
    await settle(tester, rounds: 10);
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await settle(tester, rounds: 8);

    expect(find.text('Jumlah gram harus lebih dari 0'), findsOneWidget);
    final holdings = await tester.runAsync(
      () => DBService.instance.getGoldHoldings(),
    );
    expect(holdings, isEmpty);
    await finishScreenTest(tester);
  });
}
