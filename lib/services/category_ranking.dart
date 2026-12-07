import 'package:catatan_keuangan_pintar/models/category.dart';

/// How often each category name was used, from past transactions' category
/// names. Keys are lower-cased so "Makanan" and "makanan " count together.
Map<String, int> countCategoryUse(Iterable<String?> usedNames) {
  final counts = <String, int>{};
  for (final raw in usedNames) {
    final key = (raw ?? '').trim().toLowerCase();
    if (key.isEmpty) continue;
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts;
}

/// The categories to show as quick buttons: the most used first, the rest in
/// their original order, at most [limit]. A category that is already chosen
/// ([keepId]) is always included so the choice never disappears from view.
List<Category> topCategories(
  List<Category> all,
  Map<String, int> use, {
  int limit = 6,
  String? keepId,
}) {
  int used(Category c) => use[c.name.trim().toLowerCase()] ?? 0;
  final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
  final sorted = [...all]
    ..sort((a, b) {
      final byUse = used(b) - used(a);
      return byUse != 0 ? byUse : order[a.id]! - order[b.id]!;
    });
  final top = sorted.take(limit).toList();
  if (keepId != null && !top.any((c) => c.id == keepId)) {
    final chosen = all.where((c) => c.id == keepId);
    if (chosen.isNotEmpty) {
      top
        ..removeLast()
        ..add(chosen.first);
    }
  }
  return top;
}
