import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';

void main() {
  test('formatRupiah uses Indonesian separators', () {
    expect(formatRupiah(1250000), 'Rp 1.250.000');
    expect(formatRupiah(0), 'Rp 0');
    expect(formatRupiah(-5000), '-Rp 5.000');
  });

  test('formatNumber has no currency prefix', () {
    expect(formatNumber(35000), '35.000');
  });
}
