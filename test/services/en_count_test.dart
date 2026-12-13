import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

void main() {
  test('enCount says "1 day" and "3 days"', () {
    expect(enCount(1, 'day'), '1 day');
    expect(enCount(0, 'day'), '0 days');
    expect(enCount(3, 'day'), '3 days');
    expect(enCount(2, 'category', 'categories'), '2 categories');
    expect(enCount(1, 'category', 'categories'), '1 category');
  });
}
