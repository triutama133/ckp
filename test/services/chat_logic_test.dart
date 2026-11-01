import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';

void main() {
  group('classifyReply', () {
    test('plain answers', () {
      expect(classifyReply('ya'), ReplyKind.yes);
      expect(classifyReply('Iya'), ReplyKind.yes);
      expect(classifyReply('oke'), ReplyKind.yes);
      expect(classifyReply('ok, simpan'), ReplyKind.yes);
      expect(classifyReply('batal'), ReplyKind.cancel);
      expect(classifyReply('tidak'), ReplyKind.cancel);
      expect(classifyReply('gak jadi'), ReplyKind.cancel);
      expect(classifyReply('ubah'), ReplyKind.edit);
      expect(classifyReply('edit'), ReplyKind.edit);
    });

    test('words that merely contain "ya" or "ok" are new messages', () {
      expect(classifyReply('bayar listrik'), ReplyKind.other);
      expect(classifyReply('token listrik'), ReplyKind.other);
      expect(classifyReply('saya makan'), ReplyKind.other);
      expect(classifyReply('booking hotel'), ReplyKind.other);
    });

    test('anything with digits or many words is a new message', () {
      expect(classifyReply('ok 50rb'), ReplyKind.other);
      expect(classifyReply('ya ya ya ya'), ReplyKind.other);
      expect(classifyReply('makan siang 35rb'), ReplyKind.other);
      expect(classifyReply(''), ReplyKind.other);
    });

    test('cancel beats yes, edit beats yes', () {
      expect(classifyReply('ya batal'), ReplyKind.cancel);
      expect(classifyReply('ya ubah'), ReplyKind.edit);
    });

    test('extra yes words for destructive flows', () {
      expect(classifyReply('hapus'), ReplyKind.other);
      expect(classifyReply('hapus', extraYes: const {'hapus'}), ReplyKind.yes);
    });
  });

  group('learned categories', () {
    test('contentWords drops filler, units and short words', () {
      expect(contentWords('beli kopi susu 25rb di starbucks'), {
        'kopi',
        'susu',
        'starbucks',
      });
    });

    test('learns and suggests', () {
      var memory = <String, String>{};
      memory = learnCategory(memory, 'kopi susu 25rb', 'Minuman');
      expect(suggestCategory(memory, 'kopi 30rb kemarin'), 'Minuman');
      expect(suggestCategory(memory, 'bensin 50rb'), isNull);
    });

    test('the most frequent hit wins; later learning overrides', () {
      var memory = <String, String>{};
      memory = learnCategory(memory, 'kopi starbucks', 'Nongkrong');
      memory = learnCategory(memory, 'kopi', 'Minuman');
      // kopi -> Minuman (relearned), starbucks -> Nongkrong: tie, first wins
      expect(suggestCategory(memory, 'kopi'), 'Minuman');
    });

    test('memory is capped, dropping the oldest words', () {
      var memory = <String, String>{};
      for (var i = 0; i < 600; i++) {
        memory = learnCategory(
          memory,
          'kata${String.fromCharCodes([97 + i % 26, 97 + (i ~/ 26) % 26, 97 + (i ~/ 676) % 26])}',
          'X',
        );
      }
      expect(memory.length <= 500, isTrue);
    });
  });

  group('rankCategories', () {
    test('suggestion first, then usage, then alphabet; capped', () {
      final out = rankCategories(
        ['Transport', 'Makanan', 'Belanja', 'Hiburan', 'Tagihan'],
        {'Belanja': 9, 'Makanan': 4},
        suggested: 'Hiburan',
        max: 4,
      );
      expect(out, ['Hiburan', 'Belanja', 'Makanan', 'Tagihan']);
    });

    test('does not duplicate the suggestion', () {
      final out = rankCategories(['A', 'B'], {}, suggested: 'B');
      expect(out, ['B', 'A']);
    });
  });

  test('looksLikeTransactionAttempt', () {
    expect(looksLikeTransactionAttempt('halo'), isFalse);
    expect(looksLikeTransactionAttempt('makan siang'), isTrue);
    expect(looksLikeTransactionAttempt('35rb'), isTrue);
  });
}
