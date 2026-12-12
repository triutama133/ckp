import 'package:catatan_keuangan_pintar/models/category.dart';
import 'package:catatan_keuangan_pintar/services/batch_shortcut.dart';
import 'package:flutter_test/flutter_test.dart';

Category cat(String id, String name) => Category(
  id: id,
  name: name,
  type: 'expense',
  keywords: '',
  scope: 'personal',
  createdAt: DateTime(2026),
);

void main() {
  group('parseLooseAmount', () {
    test('reads rb / ribu / k as thousands', () {
      expect(parseLooseAmount('bakso 15rb'), 15000);
      expect(parseLooseAmount('kopi 2k'), 2000);
      expect(parseLooseAmount('parkir 3 ribu'), 3000);
    });
    test('reads jt / juta / m as millions', () {
      expect(parseLooseAmount('servis 1jt'), 1000000);
      expect(parseLooseAmount('laptop 2 juta'), 2000000);
    });
    test('a plain number stays as it is and no number is 0', () {
      expect(parseLooseAmount('parkir 500'), 500);
      expect(parseLooseAmount('tanpa angka'), 0);
    });
  });

  group('parseBatchShortcut', () {
    test('splits on commas, semicolons and new lines', () {
      final d = parseBatchShortcut(
        'bakso 15rb, kopi 2k;parkir 3rb\nojek 20rb',
        [],
      );
      expect(d.map((e) => e.description), ['bakso', 'kopi', 'parkir', 'ojek']);
      expect(d.map((e) => e.amountText), ['15000', '2000', '3000', '20000']);
    });
    test('skips chunks with no amount', () {
      final d = parseBatchShortcut('halo, bakso 15rb', []);
      expect(d, hasLength(1));
      expect(d.single.description, 'bakso');
    });
    test('picks a category whose name is in the description', () {
      final d = parseBatchShortcut('bakso 15rb, kopi 2k', [cat('c1', 'Bakso')]);
      expect(d[0].categoryId, 'c1');
      expect(d[1].categoryId, isNull);
    });
    test('every draft gets its own id', () {
      final d = parseBatchShortcut('a 1rb, b 2rb', []);
      expect(d[0].localId == d[1].localId, isFalse);
    });
    test('empty input gives nothing', () {
      expect(parseBatchShortcut('', []), isEmpty);
    });
  });
}
