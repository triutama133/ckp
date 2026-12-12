// "hapus ..." commands must reach the delete flow (which asks to confirm),
// not be mistaken for a reset or a transaction without an amount.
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
    tmp = await Directory.systemTemp.createTemp('ckp_parser_delete_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    await DBService.instance.database;
  });

  tearDownAll(() async {
    await (await DBService.instance.database).close();
    await tmp.delete(recursive: true);
  });

  Future<Map<String, dynamic>> intent(String text) =>
      ParserService.instance.parseIntent(text);

  test('"hapus semua transaksi" is a delete of everything', () async {
    final i = await intent('hapus semua transaksi');
    expect(i['intent'], 'delete');
    expect((i['delete'] as Map)['mode'], 'all');
  });

  test('"hapus seluruh transaksi" too', () async {
    final i = await intent('Hapus seluruh transaksi');
    expect(i['intent'], 'delete');
    expect((i['delete'] as Map)['mode'], 'all');
  });

  test(
    '"hapus transaksi bulan ini" deletes a period, not everything',
    () async {
      final i = await intent('hapus transaksi bulan ini');
      expect(i['intent'], 'delete');
      final d = i['delete'] as Map;
      expect(d['mode'], 'range');
      expect((d['start'] as DateTime).day, 1);
    },
  );

  test('"hapus 3 transaksi terakhir" keeps its count', () async {
    final i = await intent('hapus 3 transaksi terakhir');
    expect((i['delete'] as Map)['mode'], 'last');
    expect((i['delete'] as Map)['count'], 3);
  });

  test('English commands work too', () async {
    final i = await intent('delete last 2');
    expect(i['intent'], 'delete');
    expect((i['delete'] as Map)['count'], 2);
  });

  test('a reset without the word "transaksi" is still a reset', () async {
    final i = await intent('reset pribadi');
    expect(i['intent'], 'reset');
    expect(i['target'], 'personal');
  });

  test('a normal expense is not taken for a delete', () async {
    final i = await intent('makan siang 25rb');
    expect(i['intent'], isNot('delete'));
  });
}
