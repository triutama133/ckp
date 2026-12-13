import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';

class _Paths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String d;
  _Paths(this.d);
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
}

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
    tmp = await Directory.systemTemp.createTemp('ckp_cmds_');
    PathProviderPlatform.instance = _Paths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    await ParserService.instance.reloadCustomCategories();
    // Three real accounts, so nothing is picked by default.
    await db.delete('accounts');
    for (final n in ['Kas', 'BRI', 'Bank Jago']) {
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_${n.toLowerCase().replaceAll(' ', '_')}',
          name: n,
          type: 'bank',
          balance: 0,
          createdAt: DateTime.now(),
        ),
      );
    }
  });

  setUp(() async {
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<Map<String, dynamic>> parse(String t) =>
      ParserService.instance.parseIntent(t);

  Future<List<dynamic>> txs(String t) async {
    final r = await parse(t);
    expect(r['intent'], 'create', reason: t);
    return (r['transactions'] as List).cast<dynamic>();
  }

  group('setting a budget is not spending money', () {
    test(
      '"anggaran makan 1jt per bulan" is a budget, not a 1jt expense',
      () async {
        for (final text in [
          'anggaran makan 1jt per bulan',
          'set budget makan 1jt',
          'atur anggaran makan 1jt',
          'budget makan 1jt',
          'batasi pengeluaran makan 1jt',
        ]) {
          final r = await parse(text);
          expect(r['intent'], 'budget_set', reason: text);
          expect(r['limit'], 1000000, reason: text);
          expect(r['category'], 'Food & Drinks', reason: text);
        }
      },
    );

    test(
      'the chat saves it and names the old limit when it changes one',
      () async {
        final first = await ChatCommandService.executeCommand(
          await parse('anggaran makan 1jt per bulan'),
          messageId: 'm1',
        );
        expect(first.handled, isTrue);
        expect(first.replyText, contains('Food & Drinks'));
        var b = await DBService.instance.getBudgetForCategory('Food & Drinks');
        expect(b?.limitAmount, 1000000);

        final second = await ChatCommandService.executeCommand(
          await parse('anggaran makan 1,5jt'),
          messageId: 'm2',
        );
        expect(second.replyText, contains('1.000.000'));
        b = await DBService.instance.getBudgetForCategory('Food & Drinks');
        expect(b?.limitAmount, 1500000);
        expect((await DBService.instance.getBudgets()).length, 1);
      },
    );

    test(
      'a budget with a category it cannot place asks instead of guessing',
      () async {
        final r = await parse('anggaran blablabla 1jt');
        expect(r['intent'], 'budget_set');
        final res = await ChatCommandService.executeCommand(r, messageId: 'm3');
        expect(res.handled, isTrue);
        expect(res.replyText, contains('blablabla'));
        expect((await DBService.instance.getBudgets()).length, 1);
      },
    );

    test('questions about a budget stay questions', () async {
      for (final text in [
        'sisa budget makan',
        'budget makan berapa',
        'cek anggaran bulan ini',
      ]) {
        final r = await parse(text);
        expect(r['intent'], isNot('budget_set'), reason: text);
        expect(r['intent'], isNot('create'), reason: text);
      }
    });
  });

  group('who sent the money', () {
    test('"ditransfer ibu 500rb" is money coming in', () async {
      final t = (await txs('ditransfer ibu 500rb')).first;
      expect(t.isIncome, isTrue);
      expect(t.amount, 500000);
      expect((await txs('dikirimin budi 200rb')).first.isIncome, isTrue);
    });

    test('"ditransfer ke ibu" is money going out', () async {
      expect((await txs('ditransfer ke ibu 500rb')).first.isIncome, isFalse);
    });

    test('"pinjemin siti 300rb" is a loan to Siti', () async {
      final r = await parse('pinjemin siti 300rb');
      expect(r['intent'], 'iou_create');
      expect(r['direction'], 'receivable');
      expect(r['person'], 'Siti');
      expect(r['amount'], 300000);
    });

    test('"pinjem uang ke andi 500rb" is a loan from Andi', () async {
      final r = await parse('pinjem uang ke andi 500rb');
      expect(r['intent'], 'iou_create');
      expect(r['direction'], 'payable');
      expect(r['person'], 'Andi');
    });
  });

  group('transfers between my own accounts', () {
    test('the destination can come first', () async {
      final r = await parse('transfer ke bri 200rb dari jago');
      expect(r['intent'], 'transfer');
      expect(r['toAccount'], 'bri');
      expect(r['fromAccount'], 'jago');
      expect(r['amount'], 200000);
    });

    test('money paid to a person stays an expense', () async {
      final t = (await txs('kirim ke ibu 300rb dari bri')).first;
      expect(t.amount, 300000);
      expect(t.isIncome, isFalse);
      expect(t.accountId, 'acc_bri');
    });
  });

  group('typed too fast', () {
    test('dropped vowels are still understood', () async {
      final a = (await txs('mkan siang 25rb')).first;
      expect(a.category, 'Food & Drinks');
      expect(a.description, 'makan siang');
      expect((await txs('bnsin 50rb')).first.category, 'Fuel');
      final g = (await txs('gjian 5jt')).first;
      expect(g.isIncome, isTrue);
      expect(g.category, 'Salary');
    });

    test('a sentence that already parses is not rewritten', () async {
      expect((await txs('beli bayam 10rb')).first.description, 'beli bayam');
    });
  });

  group('everyday things people buy', () {
    test('electronics and accessories are shopping, not groceries', () async {
      for (final text in [
        'beli laptop 12,5 juta',
        'beli hp baru 3jt',
        'beli tv 3jt',
        'beli charger 80rb',
        'beli jam tangan 500rb',
        'beli kacamata 400rb',
      ]) {
        expect((await txs(text)).first.category, 'Shopping', reason: text);
      }
    });

    test('selling an old phone is still income', () async {
      final t = (await txs('jual hp bekas 1,5jt')).first;
      expect(t.isIncome, isTrue);
      expect(t.category, 'Other Income');
    });

    test('phone credit stays phone credit', () async {
      expect((await txs('pulsa hp 50rb')).first.category, 'Phone & Data');
    });
  });

  group('a bill shared between people', () {
    test('the number of people is noticed, the total is kept', () async {
      final a = (await txs('patungan makan 4 orang 200rb')).first;
      expect(a.amount, 200000);
      expect(a.splitCount, 4);
      final b = (await txs('bagi tagihan 600rb berempat')).first;
      expect(b.amount, 600000);
      expect(b.splitCount, 3 + 1);
    });

    test('an ordinary entry has no split', () async {
      expect((await txs('makan siang 25rb')).first.splitCount, isNull);
      expect((await txs('beli 4 orang tiket 200rb')).first.splitCount, isNull);
    });
  });

  group('somebody else paid, and withdrawals without a source', () {
    test(
      '"dibayarin"/"ditraktir" flags the entry, normal ones are not',
      () async {
        for (final t in [
          'dibayarin temen makan 50rb',
          'makan siang dibayarin ibu 40rb',
          'ditraktir andi makan 60rb',
          'lunch paid for me 30rb',
        ]) {
          expect((await txs(t)).first.paidByOther, isTrue, reason: t);
        }
        for (final t in [
          'traktir andi makan 60rb',
          'aku traktir temen makan 100rb',
          'makan siang 25rb',
          'gaji dibayar 5jt',
        ]) {
          expect((await txs(t)).first.paidByOther, isFalse, reason: t);
        }
      },
    );

    test('"tarik tunai 500rb" needs a source account', () async {
      final r = await parse('tarik tunai 500rb');
      expect(r['intent'], 'transfer');
      expect(r['needsSource'], isTrue);
      expect(r['amount'], 500000);
      final withSource = await parse('tarik tunai 500rb dari bri');
      expect(withSource['needsSource'], isNull);
      expect(withSource['fromAccount'], 'bri');
    });
  });

  group('exchange rates by chat', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await FxService.instance.load();
    });

    test('"kurs usd 16500" and friends set a rate', () async {
      for (final t in [
        'kurs usd 16500',
        'kurs 1 usd = 16.500',
        'atur kurs dolar jadi 16500',
        '1 usd = rp 16.500',
        'set rate usd to 16500',
      ]) {
        final r = await parse(t);
        expect(r['intent'], 'fx_rate', reason: t);
        expect(r['code'], 'USD', reason: t);
        expect(r['perUnit'], 16500, reason: t);
      }
    });

    test('"kurs usd" only asks, and "perbarui kurs" refreshes', () async {
      for (final t in ['kurs usd', 'berapa kurs dolar hari ini?', 'rate eur']) {
        final r = await parse(t);
        expect(r['intent'], 'fx_rate', reason: t);
        expect(r['perUnit'], isNull, reason: t);
      }
      for (final t in ['perbarui kurs', 'update kurs', 'refresh rates']) {
        expect((await parse(t))['intent'], 'fx_refresh', reason: t);
      }
    });

    test('ordinary entries are not mistaken for rates', () async {
      for (final t in ['kopi 5 usd', 'makan 35rb', 'beli dolar 100rb']) {
        expect((await parse(t))['intent'], 'create', reason: t);
      }
      // The main currency has no rate against itself.
      expect((await parse('kurs idr 16500'))['intent'], isNot('fx_rate'));
    });

    test('the chat saves the rate and says what it is', () async {
      final set = await ChatCommandService.executeCommand(
        await parse('kurs usd 16500'),
        messageId: 'fx1',
      );
      expect(set.handled, isTrue);
      expect(set.replyText, contains('1 USD = Rp 16.500'));
      expect(FxService.instance.convert(1, 'USD', 'IDR')!.toAmount, 16500);

      final ask = await ChatCommandService.executeCommand(
        await parse('kurs usd'),
        messageId: 'fx2',
      );
      expect(ask.replyText, contains('kamu yang atur'));
    });

    test('a foreign amount in an entry is detected as that currency', () async {
      final t = (await txs('kopi 5 usd')).first;
      expect(t.currency, 'USD');
      expect(t.amount, 5);
    });
  });
}
