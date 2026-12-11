import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

// Small widgets and drafts used by the manual entry form, moved out of
// manual_transaction_screen.dart.
/// Type accents are tuned for light surfaces; lift them on dark ones so
/// text and icons keep enough contrast.
Color accentFor(BuildContext context, Color color) {
  if (Theme.of(context).brightness == Brightness.light) return color;
  return Color.lerp(color, Colors.white, 0.4)!;
}

class TxTypeVisual {
  final String label;
  final IconData icon;
  final Color color;

  const TxTypeVisual(this.label, this.icon, this.color);
}

TxTypeVisual transactionTypeVisual(String value) {
  switch (value) {
    case 'income':
      return TxTypeVisual(
        tr('Pemasukan', 'Income'),
        Icons.south_west_rounded,
        const Color(0xFF16803A),
      );
    case 'saving':
      return TxTypeVisual(
        tr('Tabungan', 'Savings'),
        Icons.savings_outlined,
        const Color(0xFF155EEF),
      );
    case 'investment':
      return TxTypeVisual(
        tr('Investasi', 'Investment'),
        Icons.trending_up_rounded,
        const Color(0xFF7A3E9D),
      );
    case 'transfer':
      return const TxTypeVisual(
        'Transfer',
        Icons.swap_horiz_rounded,
        Color(0xFF0F766E),
      );
    default:
      return TxTypeVisual(
        tr('Pengeluaran', 'Expense'),
        Icons.north_east_rounded,
        const Color(0xFFB42318),
      );
  }
}

class SectionCard extends StatelessWidget {
  final Widget child;

  const SectionCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: child,
    );
  }
}

/// One of the two big buttons for the most common kinds of entry.
class TypeButton extends StatelessWidget {
  final String label;
  final CoinVloIconKind iconKind;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const TypeButton({
    super.key,
    required this.label,
    required this.iconKind,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = accentFor(context, color);
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.14)
          : cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : cs.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CoinVloIcon(
                iconKind,
                size: 20,
                color: selected ? accent : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BatchItemDraft {
  final String localId;
  final String? categoryId;
  final String description;
  final String amountText;
  final String? accountId;

  const BatchItemDraft({
    required this.localId,
    this.categoryId,
    this.description = '',
    this.amountText = '',
    this.accountId,
  });

  factory BatchItemDraft.empty() {
    return BatchItemDraft(localId: const Uuid().v4());
  }

  BatchItemDraft copyWith({
    String? categoryId,
    bool clearCategory = false,
    String? description,
    String? amountText,
    String? accountId,
    bool clearAccount = false,
  }) {
    return BatchItemDraft(
      localId: localId,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      description: description ?? this.description,
      amountText: amountText ?? this.amountText,
      accountId: clearAccount ? null : (accountId ?? this.accountId),
    );
  }
}

// Category Search Delegate
class CategorySearchDelegate extends SearchDelegate<Category?> {
  final List<Category> categories;
  final String? selectedId;

  CategorySearchDelegate({required this.categories, this.selectedId});

  @override
  String get searchFieldLabel => tr('Cari kategori...', 'Search category...');

  @override
  List<Widget> buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
    ];
  }

  @override
  Widget buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return buildSuggestions(context);
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    final filteredCategories = query.isEmpty
        ? categories
        : categories.where((cat) {
            final q = query.toLowerCase().trim();
            return cat.name.toLowerCase().contains(q) ||
                categoryLabel(
                  cat.name,
                  type: cat.type,
                ).toLowerCase().contains(q) ||
                cat.keywords.toLowerCase().contains(q);
          }).toList();

    if (filteredCategories.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.search_off,
              size: 64,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            const SizedBox(height: 16),
            Text(
              tr('Kategori tidak ditemukan', 'Category not found'),
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: filteredCategories.length,
      itemBuilder: (context, index) {
        final cat = filteredCategories[index];
        final isSelected = cat.id == selectedId;

        return ListTile(
          leading: CategoryBadge(cat.name, type: cat.type, size: 36),
          title: Text(
            categoryLabel(cat.name, type: cat.type),
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              color: isSelected ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          trailing: isSelected
              ? Icon(
                  Icons.check_circle,
                  color: Theme.of(context).colorScheme.primary,
                )
              : null,
          onTap: () => close(context, cat),
        );
      },
    );
  }
}
