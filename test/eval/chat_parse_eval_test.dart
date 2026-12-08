// A measuring stick for the Chat parser: realistic one-line entries a household
// would type, each with what a person would call the right answer. It prints a
// table and fails if the pass rate drops below the floor, so changes to the
// parser cannot quietly make Chat worse.
//
// The expected answers are written by a human reading the sentence, never copied
// from the parser's own output. Add your own real phrases to [cases].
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

class Case {
  final String text;
  final double amount;
  final String type; // expense | income | saving | investment
  final String? account; // account named in the sentence, lower case
  const Case(this.text, this.amount, this.type, {this.account});
}

const cases = <Case>[
  // Everyday spending
  Case('makan siang 35rb', 35000, 'expense'),
  Case('beli kopi 18000 pakai gopay', 18000, 'expense', account: 'gopay'),
  Case('bensin 50rb', 50000, 'expense'),
  Case('isi bensin motor 30.000', 30000, 'expense'),
  Case('bayar listrik 250rb', 250000, 'expense'),
  Case('bayar wifi 350000', 350000, 'expense'),
  Case('belanja bulanan 1,5jt', 1500000, 'expense'),
  Case('grab ke kantor 25rb', 25000, 'expense'),
  Case('parkir 2000', 2000, 'expense'),
  Case('beli pulsa 50rb', 50000, 'expense'),
  Case('bayar kos 1jt', 1000000, 'expense'),
  Case('jajan anak 15rb', 15000, 'expense'),
  Case('nasi goreng 20 ribu', 20000, 'expense'),
  Case('es teh 5rb', 5000, 'expense'),
  Case('bayar cicilan motor 800rb', 800000, 'expense'),
  Case('beli galon 20rb', 20000, 'expense'),
  Case('spp anak 500rb', 500000, 'expense'),
  Case('obat flu 25rb', 25000, 'expense'),
  Case('netflix 54rb', 54000, 'expense'),
  Case('traktir teman makan 150 ribu', 150000, 'expense'),
  Case('makan di warteg 25k', 25000, 'expense'),
  Case('ojol 15rb', 15000, 'expense'),
  Case('bayar pdam 85rb', 85000, 'expense'),
  Case('beli sepatu 350rb', 350000, 'expense'),
  Case('service motor 200rb', 200000, 'expense'),
  Case('beli beras 65.000', 65000, 'expense'),
  Case('Rp 25.000 parkir', 25000, 'expense'),
  Case('25rb parkir', 25000, 'expense'),
  Case('ngopi 28rb', 28000, 'expense'),
  Case('bensin 50 rb', 50000, 'expense'),
  Case('beli sayur di pasar 45rb dari tunai', 45000, 'expense'),
  Case('bayar zakat 100rb', 100000, 'expense'),
  Case('beli mainan anak 120rb', 120000, 'expense'),
  Case('mkn siang 30rb', 30000, 'expense'),
  Case('kopi 15rb tadi pagi', 15000, 'expense'),
  Case('makan malam 85rb kemarin', 85000, 'expense'),
  // Income
  Case('gajian 5jt', 5000000, 'income'),
  Case('terima gaji 7,5 juta', 7500000, 'income'),
  Case('dapat bonus 500rb', 500000, 'income'),
  Case('thr 2jt', 2000000, 'income'),
  Case('dapat transferan dari ibu 300rb', 300000, 'income'),
  Case('terima uang kontrakan 1jt', 1000000, 'income'),
  Case('jual hp bekas 1,2jt', 1200000, 'income'),
  Case('cashback gopay 5rb', 5000, 'income'),
  Case('freelance desain 750rb', 750000, 'income'),
  Case('refund tiket 200rb', 200000, 'income'),
  Case('diterima uang saku 400rb', 400000, 'income'),
  Case('pemasukan warung hari ini 850rb', 850000, 'income'),
  // Saving and investing
  Case('nabung 200rb', 200000, 'saving'),
  Case('setor tabungan 500rb', 500000, 'saving'),
  Case('tabung dana darurat 300rb', 300000, 'saving'),
  Case('beli reksadana 1jt', 1000000, 'investment'),
  Case('beli saham 500rb', 500000, 'investment'),
  Case('investasi emas 1jt', 1000000, 'investment'),
  // Numbers written as words
  Case('bensin lima puluh ribu', 50000, 'expense'),
  Case('beli bakso seratus ribu', 100000, 'expense'),
  // English
  Case('lunch 12.50 usd', 12.5, 'expense'),
  Case('bought coffee 4.5 usd', 4.5, 'expense'),
  Case('salary 3000 usd', 3000, 'income'),
];

/// A second set written AFTER the parser was tuned on [cases]: sentences it has
/// never been adjusted for. This is the honest number.
const heldOut = <Case>[
  Case('beli pempek 40rb', 40000, 'expense'),
  Case('bayar uang sekolah 750rb', 750000, 'expense'),
  Case('isi token listrik 100rb', 100000, 'expense'),
  Case('transfer ke ibu 300rb', 300000, 'expense'),
  Case('kirim uang ke adik 500rb', 500000, 'expense'),
  Case('bayar arisan 200rb', 200000, 'expense'),
  Case('beli susu anak 180rb', 180000, 'expense'),
  Case('potong rambut 50rb', 50000, 'expense'),
  Case('laundry 35rb', 35000, 'expense'),
  Case('beli tiket kereta 250rb', 250000, 'expense'),
  Case('sedekah jumat 20rb', 20000, 'expense'),
  Case('bayar parkir mall 10rb', 10000, 'expense'),
  Case('beli gas elpiji 25rb', 25000, 'expense'),
  Case('makan bakso 15rb pakai ovo', 15000, 'expense', account: 'ovo'),
  Case('ganti oli 85rb', 85000, 'expense'),
  Case('beli tas 450rb', 450000, 'expense'),
  Case('nonton bioskop 100rb', 100000, 'expense'),
  Case('beli buku anak 75rb', 75000, 'expense'),
  Case('bayar asuransi 300rb', 300000, 'expense'),
  Case('jajan 10k', 10000, 'expense'),
  Case('minyak goreng 2 liter 36rb', 36000, 'expense'),
  Case('tadi beli ayam 55rb', 55000, 'expense'),
  Case('gajian bulan ini 6jt', 6000000, 'income'),
  Case('dapat honor 1,5jt', 1500000, 'income'),
  Case('terima transfer dari kantor 2jt', 2000000, 'income'),
  Case('komisi penjualan 600rb', 600000, 'income'),
  Case('bunga deposito 150rb', 150000, 'income'),
  Case('dikasih ayah 250rb', 250000, 'income'),
  Case('hasil jualan online 900rb', 900000, 'income'),
  Case('arisan cair 3jt', 3000000, 'income'),
  Case('nabung buat liburan 400rb', 400000, 'saving'),
  Case('simpan ke dana darurat 1jt', 1000000, 'saving'),
  Case('beli emas 2jt', 2000000, 'investment'),
  Case('beli obligasi 5jt', 5000000, 'investment'),
  Case('beli bensin seratus ribu', 100000, 'expense'),
  Case('gaji dua juta lima ratus ribu', 2500000, 'income'),
  Case('dinner 45 usd', 45, 'expense'),
  Case('paid rent 800 usd', 800, 'expense'),
  Case('got paid 1200 usd', 1200, 'income'),
  Case('groceries 60 usd', 60, 'expense'),
];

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
    tmp = await Directory.systemTemp.createTemp('ckp_parse_eval_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    await DBService.instance.database;
  });

  tearDownAll(() async {
    final db = await DBService.instance.database;
    await db.close();
    await tmp.delete(recursive: true);
  });

  Future<double> score(String label, List<Case> set) async {
    var amountOk = 0, typeOk = 0, bothOk = 0, noReading = 0;
    final misses = <String>[];
    for (final c in set) {
      final p = await ParserService.instance.parseText(c.text);
      if (p == null) {
        noReading++;
        misses.add('NO READING  ${c.text}');
        continue;
      }
      final a = (p.amount - c.amount).abs() < 0.005;
      // The app stores a parsed income as isIncome=true (type stays "expense").
      final kind = p.isIncome ? 'income' : p.type;
      final t = kind == c.type;
      if (a) amountOk++;
      if (t) typeOk++;
      if (a && t) {
        bothOk++;
      } else {
        misses.add(
          '${a ? '   ' : 'AMT'} ${t ? '    ' : 'TYPE'}  "${c.text}"  '
          'wanted ${c.amount} ${c.type}, got ${p.amount} $kind (${p.category})',
        );
      }
    }
    final n = set.length;
    // ignore: avoid_print
    print(
      '\n=== $label: $bothOk/$n fully right '
      '(${(bothOk * 100 / n).toStringAsFixed(0)}%) · amount $amountOk/$n · '
      'type $typeOk/$n · no reading $noReading ===\n${misses.join('\n')}\n',
    );
    return bothOk / n;
  }

  test('Chat reads the tuned set', () async {
    expect(await score('Tuned set', cases), greaterThanOrEqualTo(0.95));
  });

  test('Chat reads sentences it was never tuned on', () async {
    // Floor: raise it as the parser improves; never let it fall.
    expect(await score('Held-out set', heldOut), greaterThanOrEqualTo(0.9));
  });
}
