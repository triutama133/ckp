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
}
