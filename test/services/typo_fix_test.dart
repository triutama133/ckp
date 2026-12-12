import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/typo_fix.dart';

void main() {
  const vocab = {
    'makan',
    'bensin',
    'gajian',
    'kopi',
    'bayar',
    'belanja',
    'siang',
  };

  test('dropped vowels are repaired', () {
    expect(fixTypos('mkan siang 25rb', vocab), 'makan siang 25rb');
    expect(fixTypos('bnsin 50rb', vocab), 'bensin 50rb');
    expect(fixTypos('gjian 5jt', vocab), 'gajian 5jt');
    expect(fixTypos('blnja 100rb', vocab), 'belanja 100rb');
  });

  test('a letter typed twice is repaired', () {
    expect(fixTypos('makaan 20rb', vocab), 'makan 20rb');
    expect(fixTypos('kopii 15rb', vocab), 'kopi 15rb');
  });

  test('known words, names and other real words are left alone', () {
    expect(fixTypos('makan siang 25rb', vocab), isNull);
    // "bayam" is a vegetable, not "bayar" with a typo.
    expect(fixTypos('beli bayam 10rb', vocab), isNull);
    // A capitalised name in the middle of a sentence is a name.
    expect(fixTypos('traktir Mkan 10rb', vocab), isNull);
    // Too short to tell.
    expect(fixTypos('mkn 10rb', vocab), isNull);
  });

  test('a word that fits two known words is not guessed', () {
    expect(fixTypos('bnsin 10rb', {'bensin', 'bonsin'}), isNull);
  });
}
