import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  sqfliteFfiInit();

  group('catalog data', () {
    test('keys and stored names are unique, every def has keywords', () {
      final keys = CategoryCatalog.all.map((d) => d.key).toList();
      expect(keys.toSet().length, keys.length);
      final names = CategoryCatalog.all
          .map((d) => '${d.type}:${d.stored.toLowerCase()}')
          .toList();
      expect(names.toSet().length, names.length);
      for (final d in CategoryCatalog.all) {
        expect(d.keywords, isNotEmpty, reason: d.key);
        expect(
          ['income', 'expense', 'saving', 'investment'],
          contains(d.type),
          reason: d.key,
        );
      }
    });

    test('legacy Indonesian seed names resolve to a def with icon + label', () {
      const legacy = {
        'Bensin': 'fuel',
        'Eating Out': 'food',
        'Groceries': 'groceries',
        'Gaji & Tunjangan': 'salary',
        'THR': 'bonus',
        'Bonus Anak Sekolah': 'bonus',
        'PDAM (AIR)': 'bills',
        'Berobat/Pengobatan': 'health',
        'Biaya Sekolah': 'education',
        'Pulsa': 'phone',
        'Zakat': 'giving',
        'Cicilan': 'debt',
        'Lain-lain': 'other_expense',
      };
      legacy.forEach((name, key) {
        expect(CategoryCatalog.defFor(name)?.key, key, reason: name);
      });
    });

    test('a name shared by two types resolves by type', () {
      expect(
        CategoryCatalog.defFor('Kontrakan', type: 'income')?.key,
        'rental_income',
      );
      expect(
        CategoryCatalog.defFor('Kontrakan', type: 'expense')?.key,
        'housing',
      );
    });

    test('custom names pass through untouched', () {
      expect(CategoryCatalog.defFor('Arisan RT'), isNull);
      expect(CategoryCatalog.displayName('Arisan RT'), 'Arisan RT');
      expect(
        CategoryCatalog.iconFor('Arisan RT', type: 'expense'),
        Icons.label_rounded,
      );
    });

    test('display name follows the app language', () async {
      await LocaleService.instance.set(AppLanguage.id);
      expect(CategoryCatalog.displayName('Groceries'), 'Belanja Dapur');
      expect(CategoryCatalog.displayName('Bensin'), 'Bensin');
      await LocaleService.instance.set(AppLanguage.en);
      expect(CategoryCatalog.displayName('Groceries'), 'Groceries');
      expect(CategoryCatalog.displayName('Bensin'), 'Fuel');
      expect(CategoryCatalog.displayName('Gaji & Tunjangan'), 'Salary');
      await LocaleService.instance.set(AppLanguage.id);
    });

    test('canonicalName keeps the user\'s own row for the same meaning', () {
      expect(
        CategoryCatalog.canonicalName(
          'Fuel',
          type: 'expense',
          existing: ['Bensin', 'Listrik'],
        ),
        'Bensin',
      );
      expect(CategoryCatalog.canonicalName('Fuel', type: 'expense'), 'Fuel');
      expect(
        CategoryCatalog.canonicalName('Arisan', existing: ['Bensin']),
        'Arisan',
      );
    });

    test('keywords match whole words, not fragments', () {
      expect(CategoryCatalog.keywordHit('bayar air pdam', 'air'), isTrue);
      expect(CategoryCatalog.keywordHit('uang cair 500rb', 'air'), isFalse);
      expect(CategoryCatalog.keywordHit('beli kursi 200rb', 'rs'), isFalse);
      expect(CategoryCatalog.keywordHit('makanan kucing', 'makan'), isTrue);
      expect(
        CategoryCatalog.keywordHit('beli token listrik', 'token listrik'),
        isTrue,
      );
    });
  });

  group('parser picks sensible categories', () {
    late Directory tmpDir;
    late Database db;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
      tmpDir = await Directory.systemTemp.createTemp('ckp_catalog_');
      PathProviderPlatform.instance = _FakePaths(tmpDir.path);
      databaseFactory = databaseFactoryFfi;
      db = await DBService.instance.database;
      await ParserService.instance.reloadCustomCategories();
    });

    tearDownAll(() async {
      await db.close();
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    test(
      'fresh install seeds the catalog, not the old Indonesian list',
      () async {
        final rows = await db.query('categories');
        final names = rows.map((r) => r['name']).toSet();
        expect(names, containsAll(['Food & Drinks', 'Fuel', 'Salary']));
        expect(names, isNot(contains('Bonus Anak Sekolah')));
        expect(names, isNot(contains('Bahan Memasak')));
      },
    );

    Future<String?> cat(String text) async {
      final r = await ParserService.instance.parseIntent(text);
      final list = (r['transactions'] as List?) ?? const [];
      if (list.isEmpty) return 'NOTX:${r['intent']}';
      return (list.first as dynamic).category as String?;
    }

    test('Indonesian and English sentences land in the right bucket', () async {
      expect(await cat('bensin motor 30rb'), 'Fuel');
      expect(await cat('makan siang warteg 25rb'), 'Food & Drinks');
      expect(await cat('lunch at cafe 12'), 'Food & Drinks');
      expect(await cat('bayar token listrik 100rb'), 'Bills');
      expect(await cat('beli pulsa 50rb'), 'Phone & Data');
      expect(await cat('gaji bulan ini 5jt'), 'Salary');
      expect(await cat('nonton bioskop 80rb'), 'Entertainment');
      expect(await cat('bayar spp sekolah 500rb'), 'Education');
    });
  });
}
