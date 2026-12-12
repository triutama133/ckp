import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/models/category.dart';
import 'package:catatan_keuangan_pintar/widgets/manual_entry_parts.dart';

/// Reads the first amount in [input] (15rb, 2k, 1,5jt ...), or 0 if none.
double parseLooseAmount(String input) {
  final text = input.toLowerCase().trim();
  final m = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(rb|ribu|jt|juta|k|m)?\b',
  ).firstMatch(text);
  if (m == null) return 0.0;
  final base = parseFlexibleAmount(m.group(1) ?? '0') ?? 0;
  final unit = m.group(2);
  double multiplier = 1;
  if (unit == 'rb' || unit == 'ribu' || unit == 'k') multiplier = 1000;
  if (unit == 'jt' || unit == 'juta' || unit == 'm') multiplier = 1000000;
  return base * multiplier;
}

/// "bakso 15rb, kopi 2k" typed into Manual Entry becomes one draft per item;
/// a category is picked when its name appears in the description.
List<BatchItemDraft> parseBatchShortcut(
  String input,
  List<Category> expenseCategories,
) {
  final chunks = input
      .split(RegExp(r'[,;\n]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final out = <BatchItemDraft>[];
  for (final raw in chunks) {
    final amount = parseLooseAmount(raw);
    if (amount <= 0) continue;
    final amountMatch = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(rb|ribu|jt|juta|k|m)?',
      caseSensitive: false,
    ).firstMatch(raw);
    var desc = raw;
    if (amountMatch != null) {
      desc = raw.replaceFirst(amountMatch.group(0) ?? '', '').trim();
    }
    if (desc.isEmpty) desc = raw;

    String? categoryId;
    final descLower = desc.toLowerCase();
    for (final c in expenseCategories) {
      if (descLower.contains(c.name.toLowerCase())) {
        categoryId = c.id;
        break;
      }
    }

    out.add(
      BatchItemDraft(
        localId: const Uuid().v4(),
        categoryId: categoryId,
        description: desc,
        amountText: amount % 1 == 0
            ? amount.toStringAsFixed(0)
            : amount.toStringAsFixed(2),
        accountId: null,
      ),
    );
  }
  return out;
}
