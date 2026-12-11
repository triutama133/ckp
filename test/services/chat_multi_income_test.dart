import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);

  @override
  Future<String?> getApplicationDocumentsPath() async => dir;

  @override
  Future<String?> getTemporaryPath() async => dir;
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late Database db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
    } catch (_) {}
    tempDir = await Directory.systemTemp.createTemp('coinvlo_multi_');
    PathProviderPlatform.instance = _FakePaths(tempDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
    await CashflowService.instance.setPaydayDay(1);
    for (final table in ['transactions', 'accounts']) {
      await db.delete(table);
    }
    await DBService.instance.insertAccount(
      Account(
        id: 'acc_bri',
        name: 'BRI',
        type: 'bank',
        balance: 0,
        openingBalance: 0,
        createdAt: DateTime.now(),
      ),
    );
    await DBService.instance.insertAccount(
      Account(
        id: 'acc_bca',
        name: 'BCA',
        type: 'bank',
        balance: 0,
        openingBalance: 0,
        createdAt: DateTime.now().subtract(const Duration(days: 5)),
      ),
    );
  });

  tearDownAll(() async {
    await db.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<List<ParsedTransaction>> parse(String text) async {
    final i = await ParserService.instance.parseIntent(text);
    expect(i['intent'], 'create');
    return (i['transactions'] as List).cast<ParsedTransaction>();
  }

  void expectThreeIncomesInBri(List<ParsedTransaction> txs) {
    expect(txs.map((t) => t.amount), [10000000, 5000000, 5000000]);
    expect(txs.every((t) => t.isIncome && t.type == 'income'), isTrue);
    expect(txs.every((t) => t.accountId == 'acc_bri'), isTrue);
    expect(txs.map((t) => t.description?.toLowerCase()), [
      'gaji',
      'bonus',
      'tunjangan',
    ]);
  }

  test('"Pendapatan ke BRI:" header puts every item into BRI', () async {
    expectThreeIncomesInBri(
      await parse(
        'Pendapatan ke BRI:\nGaji 10 Juta, Bonus 5 juta, Tunjangan 5 juta',
      ),
    );
  });

  test(
    '"Semua masuk dalam BRI" closing clause puts every item into BRI',
    () async {
      expectThreeIncomesInBri(
        await parse(
          'Gaji 10 Juta, Bonus 5 juta, Tunjangan 5 juta. Semua masuk dalam BRI',
        ),
      );
    },
  );

  test('other wordings of the same idea', () async {
    for (final text in [
      'Pemasukan di BRI: gaji 10 juta, bonus 5 juta, tunjangan 5 juta',
      'Gaji 10 juta, bonus 5 juta, tunjangan 5 juta, semuanya ke BRI',
      'Gaji 10 juta, bonus 5 juta, tunjangan 5 juta, semua masuk BRI',
    ]) {
      expectThreeIncomesInBri(await parse(text));
    }
  });

  test(
    'an account that does not exist yet is created once, not per item',
    () async {
      final txs = await parse(
        'Pendapatan ke Mandiri:\nGaji 10 Juta, Bonus 5 juta, Tunjangan 5 juta',
      );
      expect(txs.map((t) => t.accountName).toSet(), {'Mandiri'});
      expect(txs.map((t) => t.accountId).toSet().length, 1);
      final mandiri = (await DBService.instance.getAccounts()).where(
        (a) => a.name == 'Mandiri',
      );
      expect(mandiri.length, 1);
    },
  );

  test('"Pengeluaran pakai BRI:" header covers expenses too', () async {
    final txs = await parse('Pengeluaran pakai BRI: makan 20rb, bensin 30rb');
    expect(txs.map((t) => t.amount), [20000, 30000]);
    expect(txs.every((t) => !t.isIncome && t.accountId == 'acc_bri'), isTrue);
    expect(txs.map((t) => t.description), ['makan', 'bensin']);
  });

  test('a header without an account still sets the direction', () async {
    final txs = await parse('Pemasukan: freelance 2jt, ngajar 500rb');
    expect(txs.length, 2);
    expect(txs.every((t) => t.isIncome && t.type == 'income'), isTrue);
  });

  test('English thousand / million / billion are amounts', () async {
    final a = await parse('Income to BRI: salary 10 million, bonus 5 million');
    expect(a.map((t) => t.amount), [10000000, 5000000]);
    expect(a.every((t) => t.isIncome && t.accountId == 'acc_bri'), isTrue);
    expect(a.map((t) => t.description?.toLowerCase()), ['salary', 'bonus']);

    expect((await parse('rent 1.5 million')).single.amount, 1500000);
    expect((await parse('coffee 20 thousand')).single.amount, 20000);
    expect((await parse('car 2 billion')).single.amount, 2000000000);
  });

  test('ordinary sentences are left alone', () async {
    final one = await parse('makan siang 25rb ke BRI');
    expect(one.length, 1);
    expect(one.first.accountId, 'acc_bri');
    expect(one.first.isIncome, isFalse);

    // Two items, each with its own account, keep their own accounts.
    final two = await parse('kopi 20rb pakai BCA, bensin 30rb pakai BRI');
    expect(two.map((t) => t.accountId), ['acc_bca', 'acc_bri']);

    // No amount after the header: not a list, nothing is invented.
    final i = await ParserService.instance.parseIntent('Pendapatan ke BRI:');
    expect(i['intent'], isNot('create'));
  });

  test(
    'saved through the widget/quick-reply path, BRI receives 20 million',
    () async {
      final result = await QuickReplyNotificationService.instance
          .processReplyText(
            'Pendapatan ke BRI:\nGaji 10 Juta, Bonus 5 juta, Tunjangan 5 juta',
          );
      expect(result.replyText, isNotEmpty);
      final accounts = {
        for (final a in await DBService.instance.getAccounts()) a.id: a,
      };
      expect(accounts['acc_bri']!.balance, 20000000);
      expect(accounts['acc_bca']!.balance, 0);
      final txs = await db.query('transactions');
      expect(txs.length, 3);
    },
  );
}
