import 'package:intl/intl.dart';

final NumberFormat _idNumber = NumberFormat('#,##0', 'id');

/// `1250000` → `1.250.000`
String formatNumber(num value) => _idNumber.format(value);

/// `1250000` → `Rp 1.250.000`, `-5000` → `-Rp 5.000`
String formatRupiah(num value) {
  final formatted = 'Rp ${_idNumber.format(value.abs())}';
  return value < 0 ? '-$formatted' : formatted;
}
