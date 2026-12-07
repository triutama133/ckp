import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/models/category.dart';
import 'package:catatan_keuangan_pintar/services/category_ranking.dart';

Category cat(String id, String name) =>
    Category(id: id, name: name, type: 'expense', createdAt: DateTime(2026));

void main() {
  final all = [
    cat('1', 'Makanan'),
    cat('2', 'Transport'),
    cat('3', 'Belanja'),
    cat('4', 'Hiburan'),
    cat('5', 'Kesehatan'),
    cat('6', 'Pendidikan'),
    cat('7', 'Tagihan'),
    cat('8', 'Lainnya'),
  ];

  group('countCategoryUse', () {
    test('counts names regardless of case and spaces, skipping blanks', () {
      expect(countCategoryUse(['Makanan', 'makanan ', null, '', 'Belanja']), {
        'makanan': 2,
        'belanja': 1,
      });
    });
  });

  group('topCategories', () {
    test('with no history keeps the original order', () {
      expect(topCategories(all, {}).map((c) => c.name), [
        'Makanan',
        'Transport',
        'Belanja',
        'Hiburan',
        'Kesehatan',
        'Pendidikan',
      ]);
    });

    test('the most used come first', () {
      final top = topCategories(all, {
        'tagihan': 9,
        'lainnya': 4,
        'belanja': 4,
      });
      expect(top.take(3).map((c) => c.name), ['Tagihan', 'Belanja', 'Lainnya']);
      expect(top, hasLength(6));
    });

    test('a chosen category outside the top stays visible', () {
      final top = topCategories(all, {}, keepId: '8');
      expect(top.map((c) => c.id), contains('8'));
      expect(top, hasLength(6));
      expect(top.first.name, 'Makanan'); // the rest are untouched
    });

    test('a chosen category already in the top changes nothing', () {
      expect(topCategories(all, {}, keepId: '2').map((c) => c.id), [
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
      ]);
    });

    test('fewer categories than the limit shows them all', () {
      expect(topCategories(all.take(3).toList(), {}), hasLength(3));
      expect(topCategories([], {}), isEmpty);
    });

    test('an unknown chosen id is ignored', () {
      expect(topCategories(all, {}, keepId: 'nope'), hasLength(6));
    });
  });
}
