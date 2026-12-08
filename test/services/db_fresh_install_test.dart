import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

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

  test('a brand-new install opens the database with every table', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // DBService holds a Supabase client; no request is made in this test.
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    final tmp = await Directory.systemTemp.createTemp('ckp_fresh_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    databaseFactory = databaseFactoryFfi;

    final db = await DBService.instance.database;
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    )).map((r) => r['name']).toSet();

    for (final t in [
      'transactions',
      'accounts',
      'goals',
      'budgets',
      'messages',
      'gold_holdings',
      'gold_transactions',
    ]) {
      expect(tables, contains(t), reason: t);
    }
    final cols = (await db.rawQuery(
      'PRAGMA table_info(accounts)',
    )).map((r) => r['name']).toSet();
    expect(cols, contains('openingBalance'));

    await db.close();
    await tmp.delete(recursive: true);
  });
}
