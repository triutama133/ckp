import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/parser_utils.dart';

void main() {
  group('parseAmount', () {
    final cases = <String, double?>{
      'makan siang 35rb': 35000,
      'makan 35 ribu': 35000,
      'kopi 25k': 25000,
      'gaji 7,5jt': 7500000,
      'gaji 7.5 juta': 7500000,
      'bonus 2 miliar': 2000000000,
      'parkir Rp 5.000': 5000,
      'listrik 1.250.000': 1250000,
      'bensin 25,000': 25000,
      'lunch \$12.50': 12.5,
      'hotel \$1,250.75': 1250.75,
      'dinner 1.250,50 eur': 1250.5,
      'beli 2x 15rb': 30000,
      'beli 3 x 12.000': 36000,
      // regressions: words starting with a suffix letter
      'beli 3 kopi 25000': 25000,
      'beli 2 mangga 30000': 30000,
      'beli 2 botol air 8000': 8000,
      // largest plain number wins
      'beli 2 roti 15000': 15000,
      // dates are not amounts
      '15/10 makan 50000': 50000,
      'tidak ada angka': null,
    };
    cases.forEach((input, expected) {
      test('"$input" -> $expected', () {
        expect(parseAmount(input), expected);
      });
    });
  });

  group('parseAmount: how people really write amounts', () {
    final cases = <String, double?>{
      // "k" means thousand, any case, with or without a space.
      'kopi 1k': 1000,
      'makan 10k': 10000,
      'bensin 100k': 100000,
      'kopi 10K': 10000,
      'kopi 10 K': 10000,
      'beli buku 1.5k': 1500,
      'gaji 5k': 5000,
      // Rough amounts: "20ribuan" is about 20rb.
      'jajan 20ribuan': 20000,
      'sewa 5jutaan': 5000000,
      // Million + thousand written together.
      'beli baju 1jt500': 1500000,
      'beli baju 1jt 500rb': 1500000,
      'servis 2jt300rb': 2300000,
      'servis 2jt300': 2300000,
      // "half a million" and friends.
      'bayar listrik setengah juta': 500000,
      'bayar listrik dua setengah juta': 2500000,
      'bayar listrik 2 setengah juta': 2500000,
      // Slang.
      'goceng buat parkir': 5000,
      'ceban buat parkir': 10000,
      'seceng': 1000,
      'dua ceban': 20000,
      '3 goceng': 15000,
      'goban': 50000,
      'cepek': 100000,
      // A price per piece.
      'kopi 20rb x3': 60000,
      'kopi @20rb x3': 60000,
      '3 kopi 15rb per gelas': 45000,
      '2 kopi @25k': 50000,
      // But a total for several things stays the total.
      'beli 2 kopi 20rb': 20000,
      'beli 3 kopi 25000': 25000,
    };
    cases.forEach((input, expected) {
      test('"$input" -> $expected', () {
        expect(parseAmount(input), expected);
      });
    });
  });

  group('parseDate: how people really write dates', () {
    // Sunday 2026-12-13
    final now = DateTime(2026, 12, 13, 15, 30);
    DateTime? d(String t, {DateTime? at}) => parseDate(t, now: at ?? now);

    final cases = <String, DateTime?>{
      'Tanggal 11 Desember 2026 jajan 10rb': DateTime(2026, 12, 11),
      'tgl 11 des jajan': DateTime(2026, 12, 11),
      '2026-12-11 jajan': DateTime(2026, 12, 11),
      '11-12-2026 jajan': DateTime(2026, 12, 11),
      'Desember 11, 2026': DateTime(2026, 12, 11),
      'dec 11 2026': DateTime(2026, 12, 11),
      'semalam makan sate': DateTime(2026, 12, 12),
      'kemarin lusa isi bensin': DateTime(2026, 12, 11),
      'minggu lalu belanja': DateTime(2026, 12, 6),
      'pekan lalu belanja': DateTime(2026, 12, 6),
      'bulan lalu bayar kos': DateTime(2026, 11, 13),
      'senin kemarin bayar wifi': DateTime(2026, 12, 7),
      'jumat lalu makan': DateTime(2026, 12, 11),
      'tgl 5 bayar kos': DateTime(2026, 12, 5),
      'tanggal 5 bayar': DateTime(2026, 12, 5),
      // A day that has not come yet this month means last month.
      'tgl 20 bayar kos': DateTime(2026, 11, 20),
      // No date words, or only a time of day: no date.
      'tadi pagi sarapan': null,
      'makan siang': null,
    };
    cases.forEach((input, expected) {
      test('"$input" -> $expected', () {
        expect(d(input), expected);
      });
    });

    test('"tadi malam" is yesterday in the morning, today afterwards', () {
      expect(
        d('tadi malam ngopi', at: DateTime(2026, 12, 13, 8)),
        DateTime(2026, 12, 12),
      );
      expect(
        d('tadi malam ngopi', at: DateTime(2026, 12, 13, 21)),
        DateTime(2026, 12, 13),
      );
    });

    test('a weekday + "kemarin" on that same weekday is a week ago', () {
      // Sunday 13th: "senin kemarin" is Monday the 7th; on Monday the 14th it
      // is still the Monday before.
      expect(
        d('senin kemarin', at: DateTime(2026, 12, 14)),
        DateTime(2026, 12, 7),
      );
    });
  });

  group('parseDate', () {
    // Wednesday 2026-10-28
    final now = DateTime(2026, 10, 28, 15, 30);

    test('relative words', () {
      expect(parseDate('makan hari ini', now: now), DateTime(2026, 10, 28));
      expect(parseDate('makan kemarin', now: now), DateTime(2026, 10, 27));
      expect(parseDate('kmrn jajan', now: now), DateTime(2026, 10, 27));
      expect(parseDate('bayar besok', now: now), DateTime(2026, 10, 29));
      expect(parseDate('bayar lusa', now: now), DateTime(2026, 10, 30));
    });

    test('bare weekday means the most recent one, today included', () {
      expect(parseDate('makan senin', now: now), DateTime(2026, 10, 26));
      expect(parseDate('makan rabu', now: now), DateTime(2026, 10, 28));
      expect(parseDate('makan kamis', now: now), DateTime(2026, 10, 22));
      expect(parseDate('makan minggu', now: now), DateTime(2026, 10, 25));
    });

    test('"<day> depan" is the upcoming one', () {
      expect(
        parseDate('bayar kos senin depan', now: now),
        DateTime(2026, 11, 2),
      );
    });

    test('words containing day abbreviations do not trigger dates', () {
      expect(parseDate('beli satu kopi', now: now), isNull);
      expect(parseDate('es lemon tea', now: now), isNull);
      expect(parseDate('wedang jahe', now: now), isNull);
      expect(parseDate('fried chicken', now: now), isNull);
      expect(parseDate('beli jajan', now: now), isNull);
      expect(parseDate('tdk jadi', now: now), isNull);
    });

    test('"minggu lalu" is a week back, not Sunday', () {
      final today = DateTime(now.year, now.month, now.day);
      expect(
        parseDate('belanja minggu lalu', now: now),
        today.subtract(const Duration(days: 7)),
      );
      // "minggu ini" is this week: no particular day.
      expect(parseDate('belanja minggu ini', now: now), isNull);
    });

    test('"N hari/minggu lalu" and "N days ago" count back from today', () {
      final today = DateTime(now.year, now.month, now.day);
      expect(
        parseDate('beli buku 2 hari lalu', now: now),
        today.subtract(const Duration(days: 2)),
      );
      expect(
        parseDate('makan 2 minggu lalu', now: now),
        today.subtract(const Duration(days: 14)),
      );
      expect(
        parseDate('lunch 3 days ago', now: now),
        today.subtract(const Duration(days: 3)),
      );
      expect(
        parseDate('rent a week ago', now: now),
        today.subtract(const Duration(days: 7)),
      );
    });

    test('numeric and named dates', () {
      expect(parseDate('makan 15/10', now: now), DateTime(2026, 10, 15));
      expect(parseDate('makan 15-10-2024', now: now), DateTime(2024, 10, 15));
      expect(parseDate('tgl 3 okt', now: now), DateTime(2026, 10, 3));
      expect(parseDate('15 oktober 2025', now: now), DateTime(2025, 10, 15));
      expect(parseDate('oktober 5', now: now), DateTime(2026, 10, 5));
    });

    test('amounts are not dates', () {
      expect(parseDate('parkir 5.000', now: now), isNull);
      expect(parseDate('makan 35rb', now: now), isNull);
    });
  });

  group('similarity', () {
    test('identical strings', () => expect(similarity('Makan', 'makan'), 1.0));
    test('one edit', () => expect(levenshtein('kopi', 'kopo'), 1));
    test('empty strings', () => expect(similarity('', ''), 1.0));
  });

  group('parseCurrencyCode', () {
    test('detects currency symbols and ISO/colloquial hints', () {
      expect(parseCurrencyCode(r'lunch $12.50 via Chase'), 'USD');
      expect(parseCurrencyCode('uber 15 bucks'), 'USD');
      expect(parseCurrencyCode('kopi 25rb gopay'), 'IDR');
      expect(parseCurrencyCode('dinner €30'), 'EUR');
      expect(parseCurrencyCode('train 1200 jpy'), 'JPY');
      expect(parseCurrencyCode('coffee 5'), isNull);
    });
  });

  group('parseSpelledAmount', () {
    test('reads Indonesian number words', () {
      expect(parseSpelledAmount('bensin lima puluh ribu'), 50000);
      expect(parseSpelledAmount('beli bakso seratus ribu'), 100000);
      expect(parseSpelledAmount('gaji dua juta lima ratus ribu'), 2500000);
      expect(parseSpelledAmount('seribu'), 1000);
      expect(parseSpelledAmount('sejuta'), 1000000);
      expect(parseSpelledAmount('sebelas ribu'), 11000);
      expect(parseSpelledAmount('dua belas ribu'), 12000);
      expect(parseSpelledAmount('makan siang'), isNull);
    });
    test('parseAmount falls back to words only when there are no digits', () {
      expect(parseAmount('bensin lima puluh ribu'), 50000);
      expect(parseAmount('bensin 30rb'), 30000);
    });
  });
}
