// A bank or e-wallet named in a sentence is WHERE the money went, not WHAT it
// was for. Seen on a real phone: "uang bonus ke BRI 10rb" came out with the
// category "Bank", which looked like the entry had gone to the account "bank".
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
    tmp = await Directory.systemTemp.createTemp('ckp_payment_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    await DBService.instance.database;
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

  test('a bank name is the account, never the category', () async {
    for (final text in [
      'uang bonus ke BRI 10rb',
      'makan siang 25rb pakai BRI',
      'bensin 50rb pakai bca',
      'beli kopi 18rb via gopay',
      'belanja 200rb pakai ovo',
    ]) {
      final p = await parse(text);
      expect(p.category, isNot('Bank'), reason: text);
      expect(p.category, isNot('E-Wallet'), reason: text);
      expect(p.accountName, isNotNull, reason: '$text names an account');
    }
  });

  test('the account is still found by name', () async {
    expect((await parse('uang bonus ke BRI 10rb')).accountName, 'BRI');
    expect(
      (await parse('beli kopi 18rb via gopay')).accountName?.toLowerCase(),
      'gopay',
    );
  });

  test(
    'a sentence that is only about the bank keeps the bank category',
    () async {
      final p = await parse('bayar admin bri 6500');
      expect(p.category, 'Bank');
    },
  );

  test('"dana darurat" is savings, not the DANA e-wallet', () async {
    final p = await parse('tabung dana darurat 300rb');
    expect(p.category, isNot('E-Wallet'));
    expect(p.type, 'saving');
  });
}
