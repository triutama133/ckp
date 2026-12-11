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
    tmp = await Directory.systemTemp.createTemp('ckp_corpus_');
    PathProviderPlatform.instance = _Paths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    await ParserService.instance.reloadCustomCategories();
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

  group('Indonesian entries', () {
    final cases = <String, (double, String?, bool)>{
      'makan siang 25rb': (25000, 'Food & Drinks', false),
      'kopi 18.000': (18000, 'Food & Drinks', false),
      'bensin 50rb': (50000, 'Fuel', false),
      'parkir 5rb': (5000, 'Transport', false),
      'bayar listrik 350rb': (350000, 'Bills', false),
      'token listrik 100rb': (100000, 'Bills', false),
      'pulsa 50rb': (50000, 'Phone & Data', false),
      'gaji 8jt': (8000000, 'Salary', true),
      'thr 3jt': (3000000, 'Bonus', true),
      'jual hp bekas 1,5jt': (1500000, 'Other Income', true),
      'cicilan motor 850rb': (850000, 'Installments & Debt', false),
      'bayar kost 1.2jt': (1200000, 'Rent & Home', false),
      'belanja bulanan 450rb di indomaret': (450000, 'Groceries', false),
      'beli baju 200rb': (200000, 'Shopping', false),
      'nonton bioskop 80rb': (80000, 'Entertainment', false),
      'spp sekolah anak 750rb': (750000, 'Education', false),
      'dokter gigi 300rb': (300000, 'Health', false),
      'zakat 100rb': (100000, 'Gifts & Giving', false),
      'servis motor 250rb': (250000, 'Vehicle Care', false),
      'dikasih uang jajan 100rb': (100000, 'Gifts Received', true),
      'pendapatan freelance 2jt': (2000000, null, true),
      'beli catatan 20rb': (20000, null, false),
    };
    cases.forEach((text, want) {
      test(text, () async {
        final t = (await txs(text)).first;
        expect(t.amount, want.$1);
        if (want.$2 != null) expect(t.category, want.$2);
        expect(t.isIncome, want.$3);
      });
    });

    test('"1,5jt" is one amount, not 1 and 5jt', () async {
      final list = await txs('jual hp bekas 1,5jt');
      expect(list, hasLength(1));
    });

    test('three items in one message stay three entries', () async {
      final list = await txs('makan 20rb, kopi 15rb, parkir 3rb');
      expect(list.map((e) => e.amount), [20000.0, 15000.0, 3000.0]);
    });

    test('"2 hari lalu" is a date, not an amount of 2', () async {
      final list = await txs('2 hari lalu beli buku 80rb');
      expect(list, hasLength(1));
      expect(list.first.amount, 80000);
      final want = DateTime.now().subtract(const Duration(days: 2));
      expect(list.first.date?.day, want.day);
    });

    test('a nearby word is never turned into a bank account', () async {
      final before = (await db.query('accounts')).length;
      await parse('nonton bioskop 80rb');
      await parse('grab ke kantor 35rb');
      await parse('dapat uang dari ibu 500rb');
      final names = (await db.query(
        'accounts',
      )).map((r) => (r['name'] as String).toLowerCase()).toList();
      expect(names, isNot(contains('bioskop')));
      expect(names, isNot(contains('kantor')));
      expect(names, isNot(contains('ibu')));
      expect(names.length, before);
    });

    test('"dana darurat" is a fund, not the DANA wallet', () async {
      final t = (await txs('nabung dana darurat 1jt')).first;
      expect(t.type, 'saving');
      expect(t.category, 'Emergency Fund');
      expect(t.accountName, isNull);
    });

    test('wallet top-up reads as a transfer', () async {
      final r = await parse('isi gopay 100rb dari bca');
      expect(r['intent'], 'transfer');
      expect(r['fromAccount'], 'bca');
      expect(r['toAccount'], 'gopay');
      expect(r['amount'], 100000);
    });
  });

  group('notes', () {
    test('the stored note leaves out amount, date and account', () async {
      Future<String?> note(String t) async => (await txs(t)).first.description;
      expect(await note('makan siang 25rb'), 'makan siang');
      expect(await note('bayar listrik 350rb kemarin'), 'bayar listrik');
      expect(await note('belanja 2 hari lalu 120rb'), 'belanja');
      expect(await note('beli bensin 50rb pakai gopay'), 'beli bensin');
      expect(await note('iphone 15 case 20'), 'iphone 15 case');
      // Nothing left: keep what the person typed.
      expect(await note('25rb'), '25rb');
    });

    test('repeats of the same thing share one note', () async {
      final a = (await txs('makan siang 25rb')).first.description;
      final b = (await txs('makan siang 30rb')).first.description;
      expect(a, b);
    });

    test('quantity words do not leak into the note', () async {
      await LocaleService.instance.set(AppLanguage.en);
      await CurrencyService.instance.setCurrency('USD');
      expect((await txs('coffee 2x 5')).first.description, 'coffee');
      expect((await txs('gas 30 yesterday')).first.description, 'gas');
    });
  });

  group('account default', () {
    late List<Map<String, Object?>> saved;

    Account acc(String id, String name) => Account(
      id: id,
      name: name,
      type: 'bank',
      balance: 0,
      createdAt: DateTime.now(),
    );

    setUp(() async {
      saved = await db.query('accounts');
      await db.delete('accounts');
    });

    tearDown(() async {
      await db.delete('accounts');
      for (final row in saved) {
        await db.insert('accounts', row);
      }
    });

    test('a single real account is used without asking', () async {
      await DBService.instance.insertAccount(acc('acc_only', 'Dompet Utama'));
      final tx = (await txs('makan siang 25rb')).first;
      expect(tx.accountId, 'acc_only');
    });

    test('with two accounts it stays unassigned so the chat can ask', () async {
      await DBService.instance.insertAccount(acc('acc_a', 'Dompet Utama'));
      await DBService.instance.insertAccount(acc('acc_b', 'Zebra Bank'));
      expect((await txs('makan siang 25rb')).first.accountId, isNull);
    });

    test('an account named in the text still wins', () async {
      await DBService.instance.insertAccount(acc('acc_a', 'Dompet Utama'));
      await DBService.instance.insertAccount(acc('acc_b', 'Zebra Bank'));
      final tx = (await txs('makan siang 25rb pakai zebra bank')).first;
      expect(tx.accountId, 'acc_b');
    });
  });

  group('IOUs, withdrawals and family', () {
    test('English IOU phrases', () async {
      final owes = await parse('john owes me 50');
      expect(owes['intent'], 'iou_create');
      expect(owes['direction'], 'receivable');
      expect(owes['person'], 'John');
      final iOwe = await parse('i owe sara 20');
      expect(iOwe['intent'], 'iou_create');
      expect(iOwe['direction'], 'payable');
      expect(iOwe['person'], 'Sara');
      final back = await parse('paid back john 20');
      expect(back['intent'], 'iou_settle');
      expect(back['person'], 'john');
      expect(back['amount'], 20);
      expect((await parse('john paid me back 20'))['intent'], 'iou_settle');
    });

    test('bayar utang settles instead of creating a debt', () async {
      final r = await parse('bayar utang ke budi 200rb');
      expect(r['intent'], 'iou_settle');
      expect(r['person'], 'budi');
      expect(r['amount'], 200000);
    });

    test(
      'cash withdrawal from a named account is a transfer to cash',
      () async {
        final r = await parse('tarik tunai 500rb dari bca');
        expect(r['intent'], 'transfer');
        expect(r['fromAccount'], 'bca');
        expect(r['toAccount'], 'kas');
        expect(r['amount'], 500000);
        // Taking money out of a savings goal is not a bank withdrawal.
        expect(
          (await parse('tarik dari tabungan 500rb'))['intent'],
          isNot('transfer'),
        );
      },
    );

    test('sending money to parents is Kids & Family', () async {
      expect(
        (await txs('transfer ke ibu 500rb')).first.category,
        'Kids & Family',
      );
      expect(
        (await txs('kirim ke orang tua 1jt')).first.category,
        'Kids & Family',
      );
    });
  });

  group('English', () {
    setUp(() async {
      await LocaleService.instance.set(AppLanguage.en);
      await CurrencyService.instance.setCurrency('USD');
    });

    test('everyday entries', () async {
      expect((await txs('uber 18')).first.category, 'Transport');
      expect((await txs('grocery 85')).first.category, 'Groceries');
      expect((await txs('bought shoes 60')).first.category, 'Shopping');
      expect((await txs('electricity bill 120')).first.category, 'Bills');
      expect((await txs('paid rent 1200')).first.category, 'Rent & Home');
      final salary = (await txs('got salary 3000')).first;
      expect(salary.isIncome, isTrue);
      expect(salary.category, 'Salary');
    });

    test('"gas" follows the app language', () async {
      expect((await txs('gas 30 yesterday')).first.category, 'Fuel');
      expect((await txs('lpg gas 25')).first.category, 'Bills');
      await LocaleService.instance.set(AppLanguage.id);
      expect((await txs('beli gas 25rb')).first.category, 'Bills');
    });

    test('keeps cents in a currency that has them', () async {
      expect((await txs('lunch 12.50')).first.amount, 12.5);
      expect((await txs('coffee 4.50 at starbucks')).first.amount, 4.5);
    });

    test('questions are answered, not logged', () async {
      expect((await parse('what is my balance'))['intent'], 'summary');
      expect(
        (await parse('how much did i spend this month'))['intent'],
        'summary',
      );
      final top = await parse('biggest expense this week');
      expect(top['intent'], 'query');
      expect(top['queryType'], 'top_expense');
      expect((await parse('show last 5 transactions'))['intent'], 'list');
    });
  });

  group('stress pass: splitting, repayments, undo', () {
    test('two amounts with no "dan" become two entries', () async {
      final t = await txs('parkir 5rb tol 20rb');
      expect(t.map((e) => e.amount), [5000, 20000]);
      expect(t.map((e) => e.description), ['parkir', 'tol']);
      expect((await txs('kopi 20rb roti 15rb')).length, 2);
    });

    test('but one item with a modifier or a quantity stays one', () async {
      expect((await txs('sepatu 500rb diskon 50rb')).length, 1);
      expect((await txs('makan 2x 25rb')).length, 1);
      expect((await txs('beli 2 roti 15000')).length, 1);
      expect((await txs('kopi 25rb pakai gopay')).length, 1);
      expect((await txs('bayar kos 1,5jt')).length, 1);
    });

    test('a discount lowers the amount that is saved', () async {
      final a = await txs('beli baju 250rb diskon 20%');
      expect(a.single.amount, 200000);
      expect(a.single.description!.toLowerCase().contains('diskon'), false);
      expect((await txs('sepatu 500rb diskon 50rb')).single.amount, 450000);
      expect((await txs('shoes 100 discount 10%')).single.amount, 90);
      // A discount bigger than the price is ignored.
      expect((await txs('kopi 20rb diskon 50rb')).single.amount, 20000);
    });

    test('arisan is giving, "kasih adik" is family', () async {
      expect((await txs('arisan 100rb')).single.category, 'Gifts & Giving');
      expect((await txs('kasih adik 100rb')).single.category, 'Kids & Family');
    });

    test('"<name> bayar utang" means they repaid me', () async {
      final r = await parse('budi bayar utang 50rb');
      expect(r['intent'], 'iou_settle');
      expect((r['person'] as String).toLowerCase(), 'budi');
      expect(r['amount'], 50000);
      // And my own repayment is unchanged, with or without "aku".
      for (final t in ['bayar utang ke budi', 'aku bayar utang ke budi']) {
        final m = await parse(t);
        expect(m['intent'], 'iou_settle', reason: t);
        expect((m['person'] as String).toLowerCase(), 'budi', reason: t);
      }
      expect((await parse('utang ke budi 50rb'))['intent'], 'iou_create');
    });

    test('English undo / delete last', () async {
      await LocaleService.instance.set(AppLanguage.en);
      for (final t in ['delete last transaction', 'remove last', 'undo']) {
        final r = await parse(t);
        expect(r['intent'], 'delete', reason: t);
        expect(r['delete'], {'mode': 'last', 'count': 1}, reason: t);
      }
      final three = await parse('delete last 3 transactions');
      expect(three['delete'], {'mode': 'last', 'count': 3});
    });

    test('"nongkrong" is food and drinks', () async {
      expect((await txs('nongkrong 120rb')).first.category, 'Food & Drinks');
    });

    test('the name can come after the amount in a loan', () async {
      for (final (text, person, dir) in [
        ('pinjam 50rb dari rudi', 'Rudi', 'payable'),
        ('pinjam 1jt ke bank', 'Bank', 'payable'),
        ('talangin 30rb ke budi', 'Budi', 'receivable'),
        ('pinjamin 100rb ke siti', 'Siti', 'receivable'),
        ('borrowed 50 from sam', 'Sam', 'payable'),
      ]) {
        final r = await parse(text);
        expect(r['intent'], 'iou_create', reason: text);
        expect(r['person'], person, reason: text);
        expect(r['direction'], dir, reason: text);
      }
    });
  });
}
