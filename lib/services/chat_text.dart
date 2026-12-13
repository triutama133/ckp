import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';

// Pure text and date helpers for the Chat screen: no widgets, no state, so they
// can be tested on their own.

bool isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

String formatDateSeparator(DateTime date) {
  final now = DateTime.now();
  final yesterday = now.subtract(const Duration(days: 1));

  if (isSameDay(date, now)) {
    return tr('Hari Ini', 'Today');
  } else if (isSameDay(date, yesterday)) {
    return tr('Kemarin', 'Yesterday');
  } else {
    return formatLocalizedDate(date, 'EEEE, dd MMMM yyyy');
  }
}

String typeLabelOf(ParsedTransaction p) => p.type == 'saving'
    ? tr('Tabungan', 'Savings')
    : p.type == 'investment'
    ? tr('Investasi', 'Investment')
    : (p.isIncome ? tr('Pemasukan', 'Income') : tr('Pengeluaran', 'Expense'));

/// "1 USD = Rp 16.400": the rate, written the way that reads naturally (the
/// bigger number on the right).
String fxRateText(FxConversion c) {
  if (c.rate >= 1) {
    return '1 ${c.fromCurrency} = ${formatCurrency(c.rate, currencyCode: c.toCurrency)}';
  }
  return '1 ${c.toCurrency} = ${formatCurrency(1 / c.rate, currencyCode: c.fromCurrency)}';
}

/// "US$5 -> Rp 82.000 (1 USD = Rp 16.400)", with a hint while the rate is only
/// the built-in guess.
String fxLine(FxConversion c) {
  final line =
      '💱 ${formatCurrency(c.fromAmount, currencyCode: c.fromCurrency)} → ${formatCurrency(c.toAmount, currencyCode: c.toCurrency)} (${fxRateText(c)})';
  if (!c.approximate) return line;
  return '$line\n${tr('Kurs perkiraan. Ketik "kurs ${c.fromCurrency.toLowerCase()} 16500" untuk mengubahnya.', 'Estimated rate. Type "rate ${c.fromCurrency.toLowerCase()} 16500" to change it.')}';
}

/// The note kept on a converted entry, so the original amount stays visible
/// everywhere (history, reports, other phones): "kopi · US$5".
String? withFxNote(String? description, FxConversion? fx) {
  if (fx == null) return description;
  final original = formatCurrency(fx.fromAmount, currencyCode: fx.fromCurrency);
  final d = description?.trim() ?? '';
  return d.isEmpty ? original : '$d · $original';
}

String savedLine(ParsedTransaction p) {
  final cat = (p.category?.trim().isNotEmpty ?? false)
      ? ' · ${p.category}'
      : '';
  final date = (p.date != null && !isSameDay(p.date!, DateTime.now()))
      ? ' · ${formatLocalizedDate(p.date!, 'd MMM')}'
      : '';
  final fx = p.fx == null ? '' : '\n${fxLine(p.fx!)}';
  return tr(
    '✓ Tercatat: ${typeLabelOf(p)} ${formatRupiah(p.amount)}$cat$date$fx',
    '✓ Saved: ${typeLabelOf(p)} ${formatRupiah(p.amount)}$cat$date$fx',
  );
}

String batchSummary(List<ParsedTransaction> list) {
  final sb = StringBuffer();
  sb.writeln(
    tr(
      'Saya tangkap ${list.length} transaksi:',
      'I detected ${enCount(list.length, 'transaction')}:',
    ),
  );
  var i = 1;
  for (final p in list) {
    final label = typeLabelOf(p);
    final dateLabel = p.date != null
        ? formatLocalizedDate(p.date!, 'dd MMM yyyy')
        : tr('hari ini', 'today');
    final account = (p.accountName ?? '').trim();
    sb.writeln(
      '  ${i++}. $label - ${formatCurrency(p.amount, currencyCode: p.currency)} - ${p.category ?? '-'} - $dateLabel${account.isEmpty ? '' : ' - $account'}',
    );
  }
  sb.writeln(
    tr(
      'Simpan semuanya? Pakai tombol di bawah, atau ketik "edit N" untuk ubah item ke-N.',
      'Save all? Use the buttons below, or type "edit N" to modify item #N.',
    ),
  );
  return sb.toString();
}

DateTime? parseFollowUpDateToken(String token) {
  final lower = token.trim().toLowerCase();
  final now = DateTime.now();
  if (lower == 'hari ini' || lower == 'today') {
    return DateTime(now.year, now.month, now.day, now.hour, now.minute);
  }
  if (lower == 'kemarin' || lower == 'yesterday') {
    final y = now.subtract(const Duration(days: 1));
    return DateTime(y.year, y.month, y.day, now.hour, now.minute);
  }
  if (lower == 'lusa') {
    final a = now.subtract(const Duration(days: 2));
    return DateTime(a.year, a.month, a.day, now.hour, now.minute);
  }
  final m = RegExp(
    r'^(\d{1,2})[\/\-](\d{1,2})(?:[\/\-](\d{2,4}))?$',
  ).firstMatch(lower);
  if (m != null) {
    final d = int.tryParse(m.group(1)!) ?? 0;
    final mo = int.tryParse(m.group(2)!) ?? 0;
    var y = int.tryParse(m.group(3) ?? '') ?? now.year;
    if (y < 100) y += 2000;
    if (d >= 1 && d <= 31 && mo >= 1 && mo <= 12) {
      return DateTime(y, mo, d, now.hour, now.minute);
    }
  }
  return null;
}
