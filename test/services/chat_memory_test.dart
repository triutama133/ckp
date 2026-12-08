import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/models/models.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';

TransactionModel tx(
  String description,
  String category, {
  String type = 'expense',
  String? accountId,
}) => TransactionModel(
  id: '$description-$category',
  amount: 10000,
  currency: 'IDR',
  category: category,
  description: description,
  date: DateTime(2026, 12, 1),
  createdAt: DateTime(2026, 12, 1),
  isIncome: type == 'income',
  type: type,
  accountId: accountId,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ChatMemory', () {
    test('a single observation is not enough, two are', () {
      final m = ChatMemory()..learn('kopi pak joko', category: 'Kebun');
      expect(m.guess('kopi pak joko').category, isNull);
      m.learn('titip pak joko', category: 'Kebun');
      expect(m.guess('bayar pak joko').category, 'Kebun');
    });

    test('a word that meant many things is not suggested with confidence', () {
      final m = ChatMemory();
      for (final c in ['Makan', 'Transport', 'Belanja', 'Hiburan']) {
        m.learn('indomaret', category: c);
        m.learn('indomaret', category: c);
      }
      expect(m.guess('indomaret').category, isNull);
    });

    test('recent habits win when a habit changes', () {
      final m = ChatMemory();
      for (var i = 0; i < 4; i++) {
        m.learn('jajan sore', category: 'Jajan');
      }
      for (var i = 0; i < 8; i++) {
        m.learn('jajan sore', category: 'Anak');
      }
      expect(m.guess('jajan sore').category, 'Anak');
    });

    test(
      'account habit needs three observations and the sentence to match',
      () {
        final m = ChatMemory();
        m.learn('makan siang', category: 'Makan', accountId: 'acc-tunai');
        m.learn(
          'makan siang kantor',
          category: 'Makan',
          accountId: 'acc-tunai',
        );
        expect(m.guess('makan siang').accountId, isNull);
        m.learn(
          'makan siang warteg',
          category: 'Makan',
          accountId: 'acc-tunai',
        );
        expect(m.guess('makan siang').accountId, 'acc-tunai');
        expect(m.guess('bensin').accountId, isNull);
      },
    );

    test('survives being saved and loaded', () {
      final m = ChatMemory()
        ..learn('arisan rt', category: 'Arisan')
        ..learn('arisan keluarga', category: 'Arisan');
      final back = ChatMemory.fromJson(m.toJson());
      expect(back.guess('bayar arisan').category, 'Arisan');
    });

    test('keeps at most maxWords words', () {
      final m = ChatMemory();
      for (var i = 0; i < ChatMemory.maxWords + 50; i++) {
        m.learn(
          'kata${String.fromCharCodes([97 + i % 26, 97 + (i ~/ 26) % 26, 97 + (i ~/ 676) % 26])}',
          category: 'X',
        );
      }
      expect(
        ChatMemory.fromJson(m.toJson()).toJson()['category'] as Map,
        hasLength(lessThanOrEqualTo(ChatMemory.maxWords)),
      );
    });
  });

  group('ChatMemoryStore', () {
    final store = ChatMemoryStore.instance;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      store.resetForTest();
    });

    test('learns from saved expenses and incomes, ignores the rest', () async {
      await store.learnFrom(tx('kopi susu', 'Minuman'));
      await store.learnFrom(tx('kopi hitam', 'Minuman'));
      await store.learnFrom(tx('setor tabungan', 'Tabungan', type: 'saving'));
      await store.learnFrom(tx('', 'Minuman')); // no words
      await store.learnFrom(tx('es kopi', '')); // no category

      final m = await store.memory();
      expect(m.guess('kopi').category, 'Minuman');
      expect(m.guess('setor tabungan').category, isNull);
    });

    test('the memory is kept between runs', () async {
      await store.learnFrom(tx('galon air', 'Rumah'));
      await store.learnFrom(tx('galon aqua', 'Rumah'));
      store.resetForTest(); // like closing and reopening the app
      expect((await store.memory()).guess('galon').category, 'Rumah');
    });

    test('backfill learns from history once', () async {
      var calls = 0;
      Future<List<TransactionModel>> history() async {
        calls++;
        return [
          tx('ronda malam', 'Iuran'),
          tx('ronda minggu', 'Iuran'),
          tx('ronda bulan', 'Iuran'),
        ];
      }

      await store.backfill(history);
      await store.backfill(history);

      expect(calls, 1);
      expect((await store.memory()).guess('ronda').category, 'Iuran');
    });
  });

  test('a month of a household\'s habits makes the next guesses right', () {
    // Pretend two people logged a month of entries; the memory should then
    // name the right category for new sentences using the same words, which
    // the built-in rules cannot know.
    final m = ChatMemory();
    final month = <(String, String)>[
      ('pak joko kebun', 'Kebun'),
      ('upah pak joko', 'Kebun'),
      ('pupuk pak joko', 'Kebun'),
      ('titip bu sari', 'Warung Bu Sari'),
      ('belanja bu sari', 'Warung Bu Sari'),
      ('hutang bu sari', 'Warung Bu Sari'),
      ('les anak sore', 'Pendidikan Anak'),
      ('bayar les anak', 'Pendidikan Anak'),
      ('buku les anak', 'Pendidikan Anak'),
    ];
    for (final (text, cat) in month) {
      m.learn(text, category: cat);
    }
    final next = <(String, String)>[
      ('bayar pak joko', 'Kebun'),
      ('bu sari 45rb', 'Warung Bu Sari'),
      ('les anak bulan ini', 'Pendidikan Anak'),
    ];
    var right = 0;
    for (final (text, cat) in next) {
      if (m.guess(text).category == cat) right++;
    }
    expect(right, next.length);
  });
}
