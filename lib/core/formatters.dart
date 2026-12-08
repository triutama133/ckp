import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:intl/intl.dart';

String _formatPlainForSpec(num value, CurrencySpec spec) {
  final hasFraction =
      spec.decimalDigits > 0 && ((value.abs() * 100).round() % 100 != 0);
  final pattern = hasFraction ? '#,##0.00' : '#,##0';
  try {
    return NumberFormat(pattern, spec.numberLocale).format(value);
  } catch (_) {
    return NumberFormat(pattern, 'en_US').format(value);
  }
}

/// Formats [value] without currency prefix using the active currency's locale
/// separators (`1250000` -> `1.250.000` for IDR, `1,250.5` -> `1,250.50` for USD).
String formatNumber(num value, {String? currencyCode}) {
  final spec = currencyCode != null
      ? CurrencySpec.byCode(currencyCode)
      : CurrencyService.instance.spec.value;
  return _formatPlainForSpec(value, spec);
}

/// Formats [value] in the active currency (or [currencyCode] when specified).
/// Example: `Rp 1.250.000` (IDR), `$1,250` or `$12.50` (USD), `-Rp 5.000`.
String formatCurrency(num value, {String? currencyCode}) {
  final spec = currencyCode != null
      ? CurrencySpec.byCode(currencyCode)
      : CurrencyService.instance.spec.value;
  final formatted = '${spec.symbol}${_formatPlainForSpec(value.abs(), spec)}';
  return value < 0 ? '-$formatted' : formatted;
}

/// Backwards-compatible alias that formats using the active currency.
String formatRupiah(num value) => formatCurrency(value);
