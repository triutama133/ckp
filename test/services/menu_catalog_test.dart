import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';

void main() {
  test('every id is unique and every default exists', () {
    final ids = menuItems.map((m) => m.id).toList();
    expect(ids.toSet().length, ids.length);
    for (final id in defaultFavoriteIds) {
      expect(menuItemById(id), isNotNull, reason: id);
    }
    expect(defaultFavoriteIds.length, maxFavorites);
  });

  test('cleanFavorites drops unknown and repeated ids and caps the list', () {
    expect(cleanFavorites(['goals', 'nope', 'goals', 'sync']), [
      'goals',
      'sync',
    ]);
    expect(cleanFavorites(menuItems.map((m) => m.id)).length, maxFavorites);
    expect(cleanFavorites(null), defaultFavoriteIds);
    expect(cleanFavorites(['x', 'y']), defaultFavoriteIds);
  });

  test('search matches titles, descriptions and keywords', () {
    expect(filterMenuItems(query: 'emas').map((m) => m.id), contains('gold'));
    expect(
      filterMenuItems(query: 'SALDO').map((m) => m.id),
      contains('accounts'),
    );
    expect(
      filterMenuItems(query: 'cadangan').map((m) => m.id),
      contains('sync'),
    );
    expect(filterMenuItems(query: 'zzzz'), isEmpty);
    expect(filterMenuItems(query: '  ').length, menuItems.length);
  });

  test('search ranks names first and ignores mid-word description hits', () {
    // "emas" sits inside "pemasukan" (income) in other descriptions.
    final emas = filterMenuItems(query: 'emas').map((m) => m.id).toList();
    expect(emas.first, 'gold');
    expect(emas, isNot(contains('categories')));
    expect(emas, isNot(contains('recurring')));

    // A name match comes before a description-only match.
    final riwayat = filterMenuItems(query: 'riwayat').map((m) => m.id).toList();
    expect(riwayat.first, 'history');
  });

  test('each group has items and groups add up to the whole', () {
    var total = 0;
    for (final g in MenuGroup.values) {
      final n = filterMenuItems(group: g).length;
      expect(n, greaterThan(0), reason: g.name);
      total += n;
    }
    expect(total, menuItems.length);
    expect(filterMenuItems(query: 'riwayat', group: MenuGroup.uang), isEmpty);
  });

  test('favourites are saved, shared and survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    await MenuFavorites.instance.load();
    expect(MenuFavorites.instance.ids.value, defaultFavoriteIds);

    await MenuFavorites.instance.save(['budgets', 'gold']);
    expect(MenuFavorites.instance.ids.value, ['budgets', 'gold']);

    MenuFavorites.instance.ids.value = List.of(defaultFavoriteIds);
    await MenuFavorites.instance.load();
    expect(MenuFavorites.instance.ids.value, ['budgets', 'gold']);
  });
}
