import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/categories_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Category cat(String id, String name, String type) =>
    Category(id: id, name: name, type: type, createdAt: DateTime(2026));

void main() {
  testWidgets('lists, searches and deletes categories', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertCategory(cat('c1', 'Warteg', 'expense'));
      await DBService.instance.insertCategory(
        cat('c2', 'Royalti Buku', 'income'),
      );
      await DBService.instance.insertCategory(cat('c3', 'Ngojek', 'expense'));
    });

    await tester.pumpWidget(const MaterialApp(home: CategoriesScreen()));
    await settle(tester);

    expect(find.text('Warteg'), findsOneWidget);
    expect(find.text('Royalti Buku'), findsOneWidget);
    expect(find.text('Ngojek'), findsOneWidget);

    // Searching narrows the list.
    await tester.enterText(
      find.widgetWithText(TextField, 'Cari kategori atau kata kunci...'),
      'royalti',
    );
    await settle(tester, rounds: 8); // list cross-fade is 300 ms
    expect(find.text('Royalti Buku'), findsOneWidget);
    expect(find.text('Warteg'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, 'Cari kategori atau kata kunci...'),
      '',
    );
    await settle(tester, rounds: 8); // list cross-fade is 300 ms

    // Deleting asks first, then removes the category.
    await tester.tap(find.byTooltip('Hapus').first);
    await settle(tester, rounds: 5);
    expect(find.text('Hapus kategori?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Batal'));
    await settle(tester, rounds: 5);
    final before = (await tester.runAsync(
      () => DBService.instance.getCategories(),
    ))!.length;
    var left = await tester.runAsync(() => DBService.instance.getCategories());
    expect(left!, hasLength(before));

    await tester.tap(find.byTooltip('Hapus').first);
    await settle(tester, rounds: 5);
    await tester.tap(find.text('Hapus').last);
    await settle(tester);
    left = await tester.runAsync(() => DBService.instance.getCategories());
    expect(left!, hasLength(before - 1));
    await finishScreenTest(tester);
  });

  testWidgets('adds a category from the editor', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertCategory(cat('add1', 'Warteg', 'expense'));
    });
    await tester.pumpWidget(const MaterialApp(home: CategoriesScreen()));
    await settle(tester);

    await tester.tap(find.byType(FloatingActionButton));
    await settle(tester, rounds: 10);
    await tester.enterText(find.widgetWithText(TextField, 'Nama'), 'Kopi');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    await settle(tester);

    final all = await tester.runAsync(() => DBService.instance.getCategories());
    expect(all!.map((c) => c.name), contains('Kopi'));
    await finishScreenTest(tester);
  });
}
