import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';

void main() {
  void edit(String text, FollowUpEditKind kind, String value) {
    final e = parseFollowUpEdit(text);
    expect(e?.kind, kind, reason: text);
    expect(e?.value, value, reason: text);
  }

  group('correcting the last entry in your own words', () {
    test('a spoken "oops" marker before the new amount', () {
      edit('eh salah harusnya 30rb', FollowUpEditKind.amount, '30rb');
      edit('salah, 30rb', FollowUpEditKind.amount, '30rb');
      edit('salah input, 30rb', FollowUpEditKind.amount, '30rb');
      edit('maksudnya 30rb', FollowUpEditKind.amount, '30rb');
      edit('maksud saya 1,5jt', FollowUpEditKind.amount, '1,5jt');
      edit('i meant 30', FollowUpEditKind.amount, '30');
      edit('oops wrong, should be 12.5', FollowUpEditKind.amount, '12.5');
      edit('bukan, 40k', FollowUpEditKind.amount, '40k');
    });

    test('a marker before an account, a category or a date', () {
      edit('salah, pakai bca', FollowUpEditKind.account, 'bca');
      edit('eh salah, pake gopay', FollowUpEditKind.account, 'gopay');
      edit('bukan, itu transport', FollowUpEditKind.category, 'transport');
      edit('salah, kategorinya makan', FollowUpEditKind.category, 'makan');
      edit('salah, kemarin', FollowUpEditKind.date, 'kemarin');
    });

    test('"tadi" and "itu" in front are just filler', () {
      edit('tadi pake gopay', FollowUpEditKind.account, 'gopay');
      edit('tadi pakai bca', FollowUpEditKind.account, 'bca');
      edit('itu kemarin', FollowUpEditKind.date, 'kemarin');
      edit('yang tadi jadi 40rb', FollowUpEditKind.amount, '40rb');
    });

    test('"kategorinya transport" is the category transport', () {
      edit('kategorinya transport', FollowUpEditKind.category, 'transport');
      edit('kategori: makan', FollowUpEditKind.category, 'makan');
    });

    test('"again" in several wordings repeats the last entry', () {
      for (final t in [
        'sama kayak tadi',
        'sama seperti tadi',
        'yang sama lagi',
        'sekali lagi',
        'sama lagi',
        'again',
      ]) {
        expect(
          parseFollowUpEdit(t)?.kind,
          FollowUpEditKind.duplicate,
          reason: t,
        );
      }
    });

    test('real entries are never taken for corrections', () {
      for (final t in [
        'salah satu teman bayar 50rb',
        'no 5 kopi 20rb',
        'bukan makan siang 25rb',
        'eh beli kopi 20rb',
        'maksudnya beli kopi 20rb',
        'kopi 20rb',
        'tadi makan 25rb',
        'itu makan 25rb',
        'sama kayak tadi 30rb',
        'wrong',
        'salah',
        'bukan',
      ]) {
        expect(parseFollowUpEdit(t), isNull, reason: t);
      }
    });
  });
}
