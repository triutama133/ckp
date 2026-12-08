import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_tiles.dart';

void main() {
  Future<List<String>> tapAll(
    WidgetTester tester, {
    bool showMore = true,
  }) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QuickTiles(onOpen: opened.add, showMore: showMore),
          ),
        ),
      ),
    );
    return opened;
  }

  testWidgets('shows the favourites plus Lainnya and reports taps', (
    tester,
  ) async {
    MenuFavorites.instance.ids.value = List.of(defaultFavoriteIds);
    final opened = await tapAll(tester);

    expect(find.text('Catat Chat'), findsOneWidget);
    expect(find.text('Akun'), findsOneWidget);
    expect(find.text('Target'), findsOneWidget);
    expect(find.text('Lainnya'), findsOneWidget);

    await tester.tap(find.text('Akun'));
    await tester.tap(find.text('Lainnya'));
    expect(opened, ['accounts', moreTileId]);
  });

  testWidgets('follows a changed favourites list and can hide Lainnya', (
    tester,
  ) async {
    MenuFavorites.instance.ids.value = ['gold', 'budgets'];
    await tapAll(tester, showMore: false);

    expect(find.text('Emas'), findsOneWidget);
    expect(find.text('Anggaran'), findsOneWidget);
    expect(find.text('Lainnya'), findsNothing);

    MenuFavorites.instance.ids.value = ['sync'];
    await tester.pump();
    expect(find.text('Emas'), findsNothing);
    expect(find.text('Sinkron'), findsOneWidget);
    MenuFavorites.instance.ids.value = List.of(defaultFavoriteIds);
  });
}
