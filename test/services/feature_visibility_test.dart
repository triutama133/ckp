import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_tiles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fv = FeatureVisibility.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fv.resetForTest();
    MenuFavorites.instance.ids.value = List.of(defaultFavoriteIds);
  });

  test('a brand-new install starts simple, with small tiles', () async {
    await fv.load(isExistingInstall: () async => false);

    expect(fv.enabled.value, isEmpty);
    expect(fv.isOn('budgets'), isFalse);
    expect(fv.isOn('history'), isTrue, reason: 'core features are always on');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('menu_favorites'), simpleFavoriteIds);
  });

  test('an install that already has data keeps everything on', () async {
    await fv.load(isExistingInstall: () async => true);

    expect(fv.enabled.value, optionalFeatureIds.toSet());
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('menu_favorites'),
      isNull,
      reason: 'their tiles are not touched',
    );
  });

  test('a saved choice wins and the data check is not asked again', () async {
    SharedPreferences.setMockInitialValues({
      'features_enabled': ['goals', 'not-a-feature'],
    });
    var asked = false;
    await fv.load(
      isExistingInstall: () async {
        asked = true;
        return false;
      },
    );

    expect(fv.enabled.value, {'goals'});
    expect(asked, isFalse);
  });

  test('switching on remembers it and puts the tile on Beranda', () async {
    await fv.load(isExistingInstall: () async => false);
    MenuFavorites.instance.ids.value = List.of(simpleFavoriteIds);

    await fv.setFeature('budgets', true);

    expect(fv.isOn('budgets'), isTrue);
    expect(MenuFavorites.instance.ids.value, contains('budgets'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('features_enabled'), ['budgets']);

    await fv.setFeature('budgets', false);
    expect(fv.isOn('budgets'), isFalse);
  });

  test('switching on does not overflow a full tile row', () async {
    await fv.load(isExistingInstall: () async => false);
    MenuFavorites.instance.ids.value = [
      'chat',
      'manual',
      'history',
      'accounts',
      'settings',
    ];
    await fv.setFeature('gold', true);
    expect(MenuFavorites.instance.ids.value.length, maxFavorites);
    expect(MenuFavorites.instance.ids.value, isNot(contains('gold')));
  });

  test(
    'the menu hides switched-off features but search can still find them',
    () async {
      await fv.load(isExistingInstall: () async => false);

      final shown = filterMenuItems().map((m) => m.id);
      expect(shown, isNot(contains('budgets')));
      expect(shown, contains('history'));

      final found = filterMenuItems(query: 'anggaran', includeHidden: true);
      expect(found.map((m) => m.id), contains('budgets'));
      expect(filterMenuItems(query: 'anggaran'), isEmpty);
    },
  );

  testWidgets('Beranda tiles skip a hidden feature and return when on', (
    tester,
  ) async {
    await fv.load(isExistingInstall: () async => false);
    MenuFavorites.instance.ids.value = ['history', 'goals', 'accounts'];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: QuickTiles(onOpen: (_) {})),
        ),
      ),
    );
    expect(find.text('Target'), findsNothing);
    expect(find.text('Akun'), findsOneWidget);

    await tester.runAsync(() => fv.setFeature('goals', true));
    await tester.pump();
    expect(find.text('Target'), findsOneWidget);
  });
}
