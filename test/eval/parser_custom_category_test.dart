// Categories the user made themselves (and keywords they gave them) must win
// over the built-in guesses, and "kategori: ..." in the sentence is obeyed.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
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
  sqfliteFfiInit();
  late Directory tmp;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmp = await Directory.systemTemp.createTemp('ckp_parser_custom_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    await DBService.instance.database;
    await DBService.instance.insertCategory(
      Category(
        id: 'hobi',
        name: 'Hobi Burung',
        type: 'expense',
        keywords: 'sangkar,kicau mania,jambul,pakan burung',
        createdAt: DateTime(2026),
      ),
    );
    await ParserService.instance.reloadCustomCategories();
  });

  tearDownAll(() async {
    await (await DBService.instance.database).close();
    await tmp.delete(recursive: true);
  });

  Future<ParsedTransaction> parse(String text) async {
    final p = await ParserService.instance.parseText(text);
    expect(p, isNotNull, reason: text);
    return p!;
  }

  test('a keyword the user gave a category picks that category', () async {
    final p = await parse('beli sangkar 45rb');
    expect(p.category, 'Hobi Burung');
    expect(p.amount, 45000);
    expect(p.isIncome, isFalse);
  });

  test(
    'the user\'s own phrase beats a built-in category with a similar one',
    () async {
      // "pakan burung" is also a built-in Pets phrase; the person's own wins.
      final p = await parse('beli pakan burung 30rb');
      expect(p.category, 'Hobi Burung');
      expect(p.amount, 30000);
    },
  );

  test('"kategori:" in the sentence names the category', () async {
    final p = await parse('beli sesuatu 30rb kategori hobi burung');
    expect(p.category, 'Hobi Burung');
    expect(p.amount, 30000);
  });

  test('a partly typed category name still matches', () async {
    final p = await parse('beli ini 12rb kategori burung');
    expect(p.category, 'Hobi Burung');
  });

  test('an unknown category name is not forced onto the entry', () async {
    final p = await parse('beli kopi 20rb kategori zzzxqv');
    expect(p.category, isNot('Hobi Burung'));
    expect(p.amount, 20000);
  });

  test('a custom category added later is picked up after a reload', () async {
    await DBService.instance.insertCategory(
      Category(
        id: 'ikan',
        name: 'Ikan Hias',
        type: 'expense',
        keywords: 'akuarium,cupang',
        createdAt: DateTime(2026),
      ),
    );
    await ParserService.instance.reloadCustomCategories();
    final p = await parse('beli cupang 35rb');
    expect(p.category, 'Ikan Hias');
  });
}
