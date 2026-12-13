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
    tmp = await Directory.systemTemp.createTemp('ckp_bulk_');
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

  String ymd(DateTime? d) => d == null ? 'none' : d.toString().substring(0, 10);
  String ago(int days) => ymd(DateTime.now().subtract(Duration(days: days)));

  group('a long message with dates and accounts', () {
    test('every item takes the date and account written for its block', () async {
      final list = await txs(
        'Tanggal 11 Desember 2026 jajan 10rb, beli baju 150rb, dan beli makan 10rb. Semua dari BRI.\n\n'
        'Tanggal 12 Desember 2026 jajan 50rb, beli sepatu 150rb. Semua dari Bank jago',
      );
      expect(list.map((t) => t.amount), [10000, 150000, 10000, 50000, 150000]);
      expect(list.map((t) => ymd(t.date)), [
        '2026-12-11',
        '2026-12-11',
        '2026-12-11',
        '2026-12-12',
        '2026-12-12',
      ]);
      expect(list.map((t) => t.accountId), [
        'acc_bri',
        'acc_bri',
        'acc_bri',
        'acc_bank_jago',
        'acc_bank_jago',
      ]);
      expect(list.map((t) => t.description), [
        'jajan',
        'beli baju',
        'beli makan',
        'jajan',
        'beli sepatu',
      ]);
    });

    test('a date on its own line heads the lines under it', () async {
      final list = await txs(
        '11 desember:\njajan 10rb\nbaju 150rb\nsemua dari BRI\n'
        '12 desember:\nsepatu 150rb\nsemua dari jago',
      );
      expect(list.map((t) => ymd(t.date)), [
        '2026-12-11',
        '2026-12-11',
        '2026-12-12',
      ]);
      expect(list.map((t) => t.accountId), [
        'acc_bri',
        'acc_bri',
        'acc_bank_jago',
      ]);
    });

    test('a date heading separated by a blank line still applies', () async {
      final list = await txs('11 desember 2026\n\njajan 10rb\nbaju 150rb');
      expect(list.map((t) => ymd(t.date)), ['2026-12-11', '2026-12-11']);
    });

    test('the date can close the "semua" clause instead of opening it', () async {
      final list = await txs(
        '- jajan 10rb\n- baju 150rb\n- makan 10rb\nsemua dari BRI tanggal 11 desember',
      );
      expect(list, hasLength(3));
      expect(list.every((t) => t.accountId == 'acc_bri'), isTrue);
      expect(
        list.every((t) => t.date?.month == 12 && t.date?.day == 11),
        isTrue,
      );
      // The bullets are not part of the notes.
      expect(list.map((t) => t.description), ['jajan', 'baju', 'makan']);
    });

    test('a leading date covers every entry that names none', () async {
      final list = await txs('kemarin jajan 10rb, beli baju 150rb');
      expect(list.map((t) => ymd(t.date)), [ago(1), ago(1)]);
    });

    test('an entry with its own date keeps it', () async {
      final list = await txs('11 desember: jajan 10rb, baju 150rb kemarin');
      expect(ymd(list[0].date), '2026-12-11');
      expect(ymd(list[1].date), ago(1));
    });

    test('one account for the whole list wins over a single default', () async {
      // Two accounts exist, so this is the shared clause at work, not a default.
      final list = await txs('jajan 10k, makan 20k, bensin 50k semua dari bri');
      expect(list.map((t) => t.accountId), ['acc_bri', 'acc_bri', 'acc_bri']);
      expect(list.map((t) => t.amount), [10000, 20000, 50000]);
    });

    test(
      'sentences that each start with a day are separate dated entries',
      () async {
        final list = await txs('senin beli kopi 20rb. selasa beli bakso 15rb');
        expect(list, hasLength(2));
        expect(list[0].date!.weekday, DateTime.monday);
        expect(list[1].date!.weekday, DateTime.tuesday);
        expect(list.map((t) => t.description), ['beli kopi', 'beli bakso']);
      },
    );
  });

  group('amounts written the way people talk', () {
    test('"k" is thousand: 1k, 10k, 100k', () async {
      final list = await txs('kopi 1k, makan 10k, bensin 100k');
      expect(list.map((t) => t.amount), [1000, 10000, 100000]);
    });

    test('"1jt500" is one and a half million', () async {
      expect((await txs('beli baju 1jt500')).first.amount, 1500000);
    });

    test('"20ribuan" is about 20rb and the note stays clean', () async {
      final t = (await txs('jajan 20ribuan')).first;
      expect(t.amount, 20000);
      expect(t.description, 'jajan');
    });

    test('slang and spoken amounts', () async {
      expect((await txs('goceng buat parkir')).first.amount, 5000);
      expect((await txs('ceban buat parkir')).first.amount, 10000);
      expect((await txs('bayar listrik setengah juta')).first.amount, 500000);
      expect((await txs('beli bakso sepuluh ribu')).first.amount, 10000);
    });

    test('the amount words do not stay in the note', () async {
      expect(
        (await txs('beli bakso sepuluh ribu')).first.description,
        'beli bakso',
      );
      expect((await txs('makan 25.000 an')).first.description, 'makan');
      expect((await txs('jajan 15rb-an')).first.description, 'jajan');
    });

    test('a price per piece is multiplied', () async {
      expect((await txs('beli kopi @20rb x3')).first.amount, 60000);
      expect((await txs('3 kopi 15rb per gelas')).first.amount, 45000);
      // A total for several things stays the total.
      expect((await txs('beli 2 kopi 20rb')).first.amount, 20000);
    });
  });

  group('dates people write inside an entry', () {
    test('words for a day are read and left out of the note', () async {
      final a = (await txs('semalam makan sate 40rb')).first;
      expect(ymd(a.date), ago(1));
      expect(a.description, 'makan sate');

      final b = (await txs('kemarin lusa isi bensin 50rb')).first;
      expect(ymd(b.date), ago(2));

      final c = (await txs('minggu lalu belanja 300rb')).first;
      expect(ymd(c.date), ago(7));
      expect(c.description, 'belanja');
    });

    test('"5 desember beli buku" keeps only the item as the note', () async {
      final t = (await txs('5 desember beli buku 80rb')).first;
      expect(t.date?.month, 12);
      expect(t.date?.day, 5);
      expect(t.description, 'beli buku');
    });

    test(
      'an account named with a shorter name does not leak into the note',
      () async {
        expect((await txs('kopi 20rb dari jago')).first.description, 'kopi');
      },
    );
  });

  group('notes read like what you meant', () {
    test('joining words, filler and "@" do not stay in the note', () async {
      final two = await txs('nasi goreng 20rb sama es teh 5rb');
      expect(two.map((t) => t.description), ['nasi goreng', 'es teh']);
      expect((await txs('habis 50rb buat makan')).first.description, 'makan');
      expect((await txs('beli kopi @20rb x3')).first.description, 'beli kopi');
      expect((await txs('3 kopi 15rb per gelas')).first.description, '3 kopi');
    });

    test('an English day name is not left in the note', () async {
      final t = (await txs('last friday dinner 45')).first;
      expect(t.description, 'dinner');
      expect(t.date?.weekday, DateTime.friday);
    });

    test('"traktir" is a treat, so Gifts & Giving', () async {
      expect(
        (await txs('traktir temen 150rb')).first.category,
        'Gifts & Giving',
      );
    });

    test(
      'a recurring bill is named after the bill, not the words around it',
      () async {
        final r = await parse('bayar spotify tiap tanggal 5 sebesar 55rb');
        expect(r['intent'], 'recurring');
        expect(r['title'], 'Spotify');
      },
    );
  });

  group('dates written the English way', () {
    test(
      '"December 11: snacks 10, shirt 150. All from BCA." dates both',
      () async {
        final list = await txs(
          'December 11: snacks 10, shirt 150. All from BCA.',
        );
        expect(list, hasLength(2));
        expect(list.map((t) => t.amount), [10, 150]);
        for (final t in list) {
          expect(t.date.month, 12);
          expect(t.date.day, 11);
          expect(t.accountName, 'BCA');
        }
        expect(list.first.description, 'snacks');
      },
    );

    test('a month and a number that is an amount stays an amount', () async {
      final list = await txs('kopi des 10rb');
      expect(list.single.amount, 10000);
    });
  });
}
