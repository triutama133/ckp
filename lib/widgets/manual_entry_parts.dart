import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/services.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/batch_shortcut.dart';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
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

/// The look shared by every text field and dropdown in Manual Entry.
InputDecoration manualFieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  Widget? prefix,
}) {
  final cs = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: prefix,
    filled: true,
    fillColor: cs.surfaceContainerLow,
    isDense: true,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: cs.outlineVariant),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: cs.outlineVariant),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: cs.primary),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  );
}

/// The "many items at once" editor in Manual Entry: a paste box that turns
/// "telor 5rb, jajan 10rb" into rows, and one editable card per item.
class ExpenseBatchEditor extends StatelessWidget {
  final List<BatchItemDraft> items;
  final ValueChanged<List<BatchItemDraft>> onChanged;
  final TextEditingController quickInputController;
  final List<Category> categories;
  final List<Account> accounts;
  final int decimalDigits;
  final VoidCallback onSingleItem;

  const ExpenseBatchEditor({
    super.key,
    required this.items,
    required this.onChanged,
    required this.quickInputController,
    required this.categories,
    required this.accounts,
    required this.decimalDigits,
    required this.onSingleItem,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Item Pengeluaran', 'Expense item'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
            ),
            TextButton(
              onPressed: () => onSingleItem(),
              child: Text(tr('Satu item saja', 'Single item only')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: quickInputController,
          decoration: manualFieldDecoration(
            context,
            label: tr('Paste cepat', 'Quick paste'),
            hint: tr(
              'Contoh: telor 5rb, jajan 10rb, mie ayam 10rb',
              'Example: eggs 5k, snack 10k, noodles 10k',
            ),
            prefix: const Icon(Icons.paste_outlined, size: 18),
          ),
          minLines: 1,
          maxLines: 2,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () {
                final parsed = parseBatchShortcut(
                  quickInputController.text,
                  categories,
                );
                if (parsed.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        tr(
                          'Format belum terbaca. Contoh: telor 5rb, jajan 10rb',
                          'Could not read that. Example: eggs 5, snacks 10',
                        ),
                      ),
                      backgroundColor: Colors.orange,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                  return;
                }
                onChanged(parsed);
                quickInputController.clear();
              },
              icon: CoinVloIcon(
                CoinVloIconKind.sparkles,
                size: 18,
                color: Theme.of(context).colorScheme.onPrimary,
              ),
              label: Text(tr('Parse cepat', 'Read the list')),
            ),
            Text(
              tr(
                'Tip: pisahkan item pakai koma.',
                'Tip: separate the items with commas.',
              ),
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...items.asMap().entries.map((entry) {
          final index = entry.key;
          final item = entry.value;
          final itemAmount = parseFlexibleAmount(item.amountText) ?? 0.0;
          return Padding(
            padding: EdgeInsets.only(
              bottom: index == items.length - 1 ? 0 : 10,
            ),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                border: Border.all(color: cs.outlineVariant),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'Item ${index + 1}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                      const Spacer(),
                      if (items.length > 1)
                        IconButton(
                          tooltip: tr('Hapus item', 'Remove item'),
                          onPressed: () {
                            final next = List<BatchItemDraft>.from(items);
                            next.removeAt(index);
                            onChanged(next);
                          },
                          icon: const CoinVloIcon(
                            CoinVloIconKind.trash,
                            size: 18,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SearchableDropdown<String?>(
                    initialValue: categories.any((c) => c.id == item.categoryId)
                        ? item.categoryId
                        : null,
                    decoration: manualFieldDecoration(
                      context,
                      label: tr('Kategori', 'Category'),
                      prefix: const Padding(
                        padding: EdgeInsets.all(11),
                        child: CoinVloIcon(CoinVloIconKind.category, size: 18),
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(tr('Pilih kategori', 'Select category')),
                      ),
                      ...categories.map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(categoryLabel(c.name, type: c.type)),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      final next = List<BatchItemDraft>.from(items);
                      next[index] = next[index].copyWith(categoryId: v);
                      onChanged(next);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    key: ValueKey('batch_desc_${item.localId}'),
                    initialValue: item.description,
                    decoration: manualFieldDecoration(
                      context,
                      label: tr(
                        'Catatan item (opsional)',
                        'Item note (optional)',
                      ),
                      prefix: const Padding(
                        padding: EdgeInsets.all(11),
                        child: CoinVloIcon(
                          CoinVloIconKind.manualEdit,
                          size: 18,
                        ),
                      ),
                    ),
                    onChanged: (v) {
                      final next = List<BatchItemDraft>.from(items);
                      next[index] = next[index].copyWith(description: v);
                      onChanged(next);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    key: ValueKey('batch_amount_${item.localId}'),
                    initialValue: item.amountText,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: manualFieldDecoration(
                      context,
                      label: tr('Nominal', 'Amount'),
                      hint: decimalDigits > 0 ? '12.50' : '5000',
                      prefix: const Icon(Icons.payments_outlined, size: 18),
                    ),
                    onChanged: (v) {
                      final next = List<BatchItemDraft>.from(items);
                      next[index] = next[index].copyWith(amountText: v);
                      onChanged(next);
                    },
                    onFieldSubmitted: (v) {
                      final isLast = index == items.length - 1;
                      final hasAmount = (parseFlexibleAmount(v) ?? 0) > 0;
                      if (isLast && hasAmount) {
                        onChanged([...items, BatchItemDraft.empty()]);
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${tr('Subtotal item', 'Item subtotal')}: ${formatCurrency(itemAmount)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SearchableDropdown<String?>(
                    initialValue: accounts.any((a) => a.id == item.accountId)
                        ? item.accountId
                        : null,
                    decoration: manualFieldDecoration(
                      context,
                      label: tr(
                        'Akun item (opsional)',
                        'Item account (optional)',
                      ),
                      prefix: const Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 18,
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(
                          tr(
                            'Pakai sumber dana default',
                            'Use default account',
                          ),
                        ),
                      ),
                      ...accounts.map(
                        (a) => DropdownMenuItem(
                          value: a.id,
                          child: Text(
                            a.scope == 'personal'
                                ? '👤 ${a.name}'
                                : '👥 ${a.name}',
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      final next = List<BatchItemDraft>.from(items);
                      next[index] = next[index].copyWith(accountId: v);
                      onChanged(next);
                    },
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () {
            onChanged([...items, BatchItemDraft.empty()]);
          },
          icon: const Icon(Icons.add),
          label: Text(tr('Tambah Item', 'Add item')),
        ),
      ],
    );
  }
}
