import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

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
    'saving' => tr('tabungan', 'savings'),
    'saving_out' => tr('tarik tabungan', 'savings withdrawal'),
    'investment' => tr('investasi', 'investment'),
    'investment_out' => tr('jual investasi', 'investment sale'),
    _ => isIncome ? tr('pemasukan', 'income') : tr('pengeluaran', 'expense'),
  };
  final category = row['category']?.toString().trim() ?? '';
  final amountStr = formatCurrency(
    amount,
    currencyCode: row['currency']?.toString(),
  );
  return tr(
    '$who mencatat $label $amountStr${category.isEmpty ? '' : ' · $category'}',
    '$who recorded $label $amountStr${category.isEmpty ? '' : ' · $category'}',
  );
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

  final isSell = row['tx_type'] == 'sell';
  final action = isSell ? tr('menjual', 'sold') : tr('membeli', 'bought');
  final rawG = grams
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
  final g = LocaleService.instance.isIndonesian
      ? rawG.replaceFirst('.', ',')
      : rawG;
  final total = (row['total_value'] as num?)?.toDouble();
  final totalPart = total == null || total <= 0
      ? ''
      : ' · ${formatRupiah(total)}';
  return tr(
    '$who $action emas $g gram$totalPart',
    '$who $action ${g}g of gold$totalPart',
  );
}
