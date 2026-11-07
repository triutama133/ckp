import 'package:catatan_keuangan_pintar/core/formatters.dart';

/// Notification text for group activity. Rows are in Supabase (snake_case)
/// shape. Each function returns null when nothing should be shown.

/// "Budi mencatat pengeluaran Rp 35.000 · Makanan"
String? transactionActivityBody(String who, Map<String, dynamic> row) {
  if (row['deleted_at'] != null) return null;

  final type = row['type']?.toString() ?? '';
  // Helper row created when withdrawing from savings/investment.
  if (type == 'transfer_in') return null;

  final amount = (row['amount'] as num?)?.toDouble();
  if (amount == null || amount <= 0) return null;

  final isIncome = row['is_income'] == true;
  final label = switch (type) {
    'saving' => 'tabungan',
    'saving_out' => 'tarik tabungan',
    'investment' => 'investasi',
    'investment_out' => 'jual investasi',
    _ => isIncome ? 'pemasukan' : 'pengeluaran',
  };
  final category = row['category']?.toString().trim() ?? '';
  return '$who mencatat $label ${formatRupiah(amount)}'
      '${category.isEmpty ? '' : ' · $category'}';
}

/// "Budi: makan di warung enak banget" (system/bot replies are skipped).
String? messageActivityBody(String who, Map<String, dynamic> row) {
  if (row['deleted_at'] != null || row['is_system'] == true) return null;
  final text = row['text']?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  final shown = text.length > 80 ? '${text.substring(0, 80)}...' : text;
  return '$who: $shown';
}

/// "Budi membeli emas 2,5 gram · Rp 3.500.000"
String? goldActivityBody(String who, Map<String, dynamic> row) {
  if (row['deleted_at'] != null) return null;
  final grams = (row['grams'] as num?)?.toDouble();
  if (grams == null || grams <= 0) return null;

  final action = row['tx_type'] == 'sell' ? 'menjual' : 'membeli';
  final g = grams
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .replaceFirst('.', ',');
  final total = (row['total_value'] as num?)?.toDouble();
  return '$who $action emas $g gram'
      '${total == null || total <= 0 ? '' : ' · ${formatRupiah(total)}'}';
}
