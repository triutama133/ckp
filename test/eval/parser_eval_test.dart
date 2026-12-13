import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'parser_corpus.dart';

class _Paths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String d;
  _Paths(this.d);
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
}

/// Runs every phrase of [parserCorpus] through the parser, one named test per
/// phrase, so a regression says exactly which sentence broke.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  sqfliteFfiInit();

  late Directory tmp;
  late Database db;

  setUpAll(() async {
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'k',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmp = await Directory.systemTemp.createTemp('ckp_eval_');
    PathProviderPlatform.instance = _Paths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    await ParserService.instance.reloadCustomCategories();
    // No accounts, so no phrase is influenced by one.
    await db.delete('accounts');
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  parserCorpus.forEach((group, cases) {
    group_(group, cases);
  });
}

void group_(String name, List<EvalCase> cases) {
  group(name, () {
    for (final c in cases) {
      test(c.text, () async {
        final r = await ParserService.instance.parseIntent(c.text);
        expect(r['intent'], c.intent, reason: 'intent of "${c.text}"');

        if (c.intent == 'create') {
          final txs = (r['transactions'] as List).cast<dynamic>();
          if (c.amounts != null) {
            expect(
              txs.map((t) => t.amount as num).toList(),
              c.amounts,
              reason: 'amounts of "${c.text}"',
            );
          }
          if (c.type != null) {
            expect(txs.first.type, c.type, reason: 'type of "${c.text}"');
          }
          if (c.category != null) {
            expect(
              txs.first.category,
              c.category,
              reason: 'category of "${c.text}"',
            );
          }
        }
        c.fields.forEach((key, want) {
          expect(r[key], want, reason: '$key of "${c.text}"');
        });
      });
    }
  });
}
