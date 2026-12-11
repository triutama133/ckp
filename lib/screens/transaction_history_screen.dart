import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/account_history.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:intl/intl.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/statement_import_sheet.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';

class TransactionHistoryScreen extends HookWidget {
  /// 'personal', 'all', or a group id. Defaults to every pocket.
  final String initialPocket;

  /// When set, only this account's entries are shown (opened from Accounts).
  final Account? account;

  const TransactionHistoryScreen({
    super.key,
    this.initialPocket = 'all',
    this.account,
  });

  @override
  Widget build(BuildContext context) {
    // State
    final startDate = useState<DateTime?>(null);
    final endDate = useState<DateTime?>(null);
    final selectedFilter = useState<String>(
      'all',
    ); // all, income, expense, saving, investment, transfer
    final searchQuery = useState<String>('');
    final searchCtrl = useTextEditingController();
    final selectedGroupId = useState<String?>(
      initialPocket,
    ); // personal, all, or group ID
    final groups = useState<List<Group>>([]);
    final categories = useState<List<Category>>([]);
    final transactions = useState<List<TransactionModel>>([]);
    final isLoading = useState(false);

    // Load groups
    Future<void> loadGroups() async {
      try {
        final gs = await DBService.instance.getGroups();
        groups.value = gs;
        final current = selectedGroupId.value;
        final stillValid =
            current == null ||
            current == 'personal' ||
            current == 'all' ||
            gs.any((g) => g.id == current);
        if (!stillValid) {
          selectedGroupId.value = 'personal';
        }
      } catch (e) {
        // Silent fail
      }
    }

    // Load categories
    Future<void> loadCategories() async {
      try {
        final cats = await DBService.instance.getCategories();
        categories.value = cats;
      } catch (e) {
        // Silent fail
      }
    }

    // Load transactions
    Future<void> loadTransactions() async {
      isLoading.value = true;
      try {
        final now = DateTime.now();
        // Default window: the last 3 months, through the end of today.
        final start = startDate.value ?? DateTime(now.year, now.month - 2, 1);
        final end =
            endDate.value ??
            DateTime(
              now.year,
              now.month,
              now.day + 1,
            ).subtract(const Duration(milliseconds: 1));

        // Group filter
        String? groupFilter;
        if (selectedGroupId.value == 'personal') {
          groupFilter = null; // null means personal
        } else if (selectedGroupId.value != 'all') {
          groupFilter = selectedGroupId.value;
        }

        // 'all' = every pocket; without it the query returns personal only.
        final allTx = await DBService.instance.getTransactionsBetween(
          start,
          end,
          groupId: 'all',
        );
        final spaceTx = selectedGroupId.value == 'all'
            ? allTx
            : (groupFilter == null
                  ? allTx.where((t) => t.groupId == null).toList()
                  : allTx.where((t) => t.groupId == groupFilter).toList());
        final acc = account;
        final scopedTx = acc == null
            ? spaceTx
            : spaceTx.where((t) => txBelongsToAccount(t, acc)).toList();

        // Apply type filter aligned with ledger_rules.dart
        List<TransactionModel> filtered;
        switch (selectedFilter.value) {
          case 'income':
            filtered = scopedTx
                .where(
                  (tx) => countsAsIncome(
                    isIncome: tx.isIncome,
                    type: tx.type,
                    goalId: tx.goalId,
                  ),
                )
                .toList();
            break;
          case 'expense':
            filtered = scopedTx
                .where(
                  (tx) => countsAsExpense(
                    isIncome: tx.isIncome,
                    type: tx.type,
                    goalId: tx.goalId,
                  ),
                )
                .toList();
            break;
          case 'saving':
            filtered = scopedTx
                .where((tx) => tx.type == 'saving' || tx.type == 'saving_out')
                .toList();
            break;
          case 'investment':
            filtered = scopedTx
                .where(
                  (tx) =>
                      tx.type == 'investment' || tx.type == 'investment_out',
                )
                .toList();
            break;
          case 'transfer':
            filtered = scopedTx.where((tx) => isTransferType(tx.type)).toList();
            break;
          default:
            filtered = scopedTx;
        }

        final q = searchQuery.value.trim().toLowerCase();
        if (q.isNotEmpty) {
          filtered = filtered.where((tx) {
            final desc = (tx.description ?? '').toLowerCase();
            final cat = (tx.category ?? '').toLowerCase();
            return desc.contains(q) || cat.contains(q);
          }).toList();
        }

        transactions.value = filtered;
      } catch (e) {
        // Handle error
      } finally {
        isLoading.value = false;
      }
    }

    // Calculate totals
    double getTotalIncome() {
      return transactions.value
          .where(
            (tx) => countsAsIncome(
              isIncome: tx.isIncome,
              type: tx.type,
              goalId: tx.goalId,
            ),
          )
          .fold(0.0, (sum, tx) => sum + tx.amount);
    }

    double getTotalExpense() {
      return transactions.value
          .where(
            (tx) => countsAsExpense(
              isIncome: tx.isIncome,
              type: tx.type,
              goalId: tx.goalId,
            ),
          )
          .fold(0.0, (sum, tx) => sum + tx.amount);
    }

    double getTotalSaving() {
      final saved = transactions.value
          .where((tx) => tx.type == 'saving')
          .fold(0.0, (sum, tx) => sum + tx.amount);
      final withdrawn = transactions.value
          .where((tx) => tx.type == 'saving_out')
          .fold(0.0, (sum, tx) => sum + tx.amount);
      return saved - withdrawn;
    }

    double getTotalInvestment() {
      final invested = transactions.value
          .where((tx) => tx.type == 'investment')
          .fold(0.0, (sum, tx) => sum + tx.amount);
      final withdrawn = transactions.value
          .where((tx) => tx.type == 'investment_out')
          .fold(0.0, (sum, tx) => sum + tx.amount);
      return invested - withdrawn;
    }

    String getCategoryName(String? categoryId) {
      if (categoryId == null) return '-';
      final cat = categories.value.firstWhere(
        (c) => c.id == categoryId,
        orElse: () => Category(
          id: '',
          name: categoryId,
          type: '',
          createdAt: DateTime.now(),
        ),
      );
      return cat.name;
    }

    // Edit transaction
    Future<void> editTransaction(TransactionModel tx) async {
      final initialAmountText = (tx.amount % 1 == 0)
          ? tx.amount.toStringAsFixed(0)
          : tx.amount.toStringAsFixed(2);
      final amountCtrl = TextEditingController(text: initialAmountText);
      final initialCategory = getCategoryName(tx.category);
      final categoryCtrl = TextEditingController(text: initialCategory);
      final descCtrl = TextEditingController(text: tx.description ?? '');
      final dateCtrl = TextEditingController(
        text: DateFormat('dd/MM/yyyy').format(tx.date),
      );

      // Load categories appropriate for the transaction context
      final availableCategories = await DBService.instance.getCategories(
        groupId: tx.groupId,
        includePersonal: tx.groupId == null,
        includeGroup: tx.groupId != null,
      );
      if (!context.mounted) {
        amountCtrl.dispose();
        categoryCtrl.dispose();
        descCtrl.dispose();
        dateCtrl.dispose();
        return;
      }
      final txType = tx.type ?? (tx.isIncome ? 'income' : 'expense');
      String? selectedCategoryName = initialCategory;

      // Accounts this entry could live in: the same space, real accounts only.
      // Entries tied to a savings goal keep their goal instead of an account.
      final allAccounts = tx.goalId == null
          ? await DBService.instance.getAccounts()
          : <Account>[];
      final accountChoices = allAccounts
          .where(
            (a) =>
                !a.id.startsWith('saving_') &&
                !DBService.instance.isVirtualUnassignedAccountId(a.id) &&
                (tx.groupId == null
                    ? (a.scope == 'personal' || a.groupId == null)
                    : (a.scope == 'group' && a.groupId == tx.groupId)),
          )
          .toList();
      var ownAccountId = tx.accountId ?? '';
      if (ownAccountId.isNotEmpty &&
          !accountChoices.any((a) => a.id == ownAccountId)) {
        ownAccountId = '';
      }
      String selectedAccountId = ownAccountId;
      if (!context.mounted) {
        amountCtrl.dispose();
        categoryCtrl.dispose();
        descCtrl.dispose();
        dateCtrl.dispose();
        return;
      }

      ModalRoute<dynamic>? route;
      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            route ??= ModalRoute.of(ctx);
            return StatefulBuilder(
              builder: (ctxDialog, setStateDialog) {
                // Filter categories by transaction type
                final filteredCategories = availableCategories
                    .where((c) => c.type == txType)
                    .toList();
                final dropdownValue =
                    filteredCategories.any(
                      (c) => c.name == selectedCategoryName,
                    )
                    ? selectedCategoryName
                    : null;

                return AlertDialog(
                  title: Text(tr('Edit Transaksi', 'Edit Transaction')),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: amountCtrl,
                          decoration: InputDecoration(
                            labelText: tr('Jumlah', 'Amount'),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (filteredCategories.isNotEmpty)
                          SearchableDropdown<String>(
                            initialValue: dropdownValue,
                            decoration: InputDecoration(
                              labelText: tr('Kategori', 'Category'),
                            ),
                            items: filteredCategories
                                .map(
                                  (cat) => DropdownMenuItem(
                                    value: cat.name,
                                    child: Row(
                                      children: [
                                        CategoryBadge(
                                          cat.name,
                                          type: cat.type,
                                          size: 28,
                                        ),
                                        const SizedBox(width: 10),
                                        Flexible(
                                          child: Text(
                                            categoryLabel(
                                              cat.name,
                                              type: cat.type,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (cat.scope != 'personal') ...[
                                          const SizedBox(width: 6),
                                          const Icon(
                                            Icons.groups_rounded,
                                            size: 16,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setStateDialog(() => selectedCategoryName = v),
                          )
                        else
                          TextField(
                            controller: categoryCtrl,
                            decoration: InputDecoration(
                              labelText: tr(
                                'Kategori (manual)',
                                'Category (manual)',
                              ),
                            ),
                          ),
                        if (accountChoices.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          SearchableDropdown<String>(
                            initialValue: selectedAccountId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: tr(
                                'Akun / Dompet',
                                'Account / Wallet',
                              ),
                            ),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(tr('Tanpa akun', 'No account')),
                              ),
                              ...accountChoices.map(
                                (a) => DropdownMenuItem(
                                  value: a.id,
                                  child: Text(
                                    a.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) => setStateDialog(
                              () => selectedAccountId = v ?? '',
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: descCtrl,
                          decoration: InputDecoration(
                            labelText: tr('Deskripsi', 'Description'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: dateCtrl,
                          decoration: InputDecoration(
                            labelText: tr(
                              'Tanggal (dd/MM/yyyy)',
                              'Date (dd/MM/yyyy)',
                            ),
                          ),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctxDialog,
                              initialDate: tx.date,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              dateCtrl.text = DateFormat(
                                'dd/MM/yyyy',
                              ).format(picked);
                            }
                          },
                          readOnly: true,
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctxDialog).pop(false),
                      child: Text(tr('Batal', 'Cancel')),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        final parsedAmount = parseFlexibleAmount(
                          amountCtrl.text,
                        );
                        final newAmount =
                            (parsedAmount != null && parsedAmount > 0)
                            ? parsedAmount
                            : tx.amount;
                        DateTime? newDate;
                        try {
                          final parts = dateCtrl.text.split('/');
                          if (parts.length == 3) {
                            newDate = DateTime(
                              int.parse(parts[2]),
                              int.parse(parts[1]),
                              int.parse(parts[0]),
                              tx.date.hour,
                              tx.date.minute,
                            );
                          }
                        } catch (_) {}

                        final nextCategory = filteredCategories.isNotEmpty
                            ? (selectedCategoryName ?? tx.category)
                            : (categoryCtrl.text.trim().isNotEmpty
                                  ? categoryCtrl.text.trim()
                                  : tx.category);

                        final updated = TransactionModel(
                          id: tx.id,
                          messageId: tx.messageId,
                          amount: newAmount,
                          currency: tx.currency,
                          category: nextCategory,
                          description: descCtrl.text.trim().isEmpty
                              ? tx.description
                              : descCtrl.text.trim(),
                          date: newDate ?? tx.date,
                          createdAt: tx.createdAt,
                          isIncome: tx.isIncome,
                          type: tx.type,
                          scope: tx.scope,
                          groupId: tx.groupId,
                          accountId: accountChoices.isEmpty
                              ? tx.accountId
                              : (selectedAccountId.isEmpty
                                    ? null
                                    : selectedAccountId),
                          goalId: tx.goalId,
                        );

                        await DBService.instance.updateTransactionEdited(
                          tx,
                          updated,
                        );
                        RealtimeSyncService.instance.notifyLocalChange(
                          table: 'transactions',
                          id: tx.id,
                        );
                        if (ctxDialog.mounted)
                          Navigator.of(ctxDialog).pop(true);
                      },
                      child: Text(tr('Simpan', 'Save')),
                    ),
                  ],
                );
              },
            );
          },
        );

        if (result == true) {
          await loadTransactions();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr('Transaksi berhasil diupdate', 'Transaction updated'),
                ),
              ),
            );
          }
        }
      } finally {
        disposeAfterRoute(route, [
          amountCtrl,
          categoryCtrl,
          descCtrl,
          dateCtrl,
        ]);
      }
    }

    // Delete transaction
    Future<void> deleteTransaction(TransactionModel tx) async {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Text(tr('Hapus Transaksi', 'Delete Transaction')),
            content: Text(
              tr(
                'Yakin ingin menghapus transaksi "${tx.description ?? tx.category ?? 'Tidak ada deskripsi'}"?',
                'Delete transaction "${tx.description ?? tx.category ?? 'No description'}"?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(tr('Batal', 'Cancel')),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(tr('Hapus', 'Delete')),
              ),
            ],
          );
        },
      );

      if (confirm == true) {
        await DBService.instance.deleteTransaction(tx.id);
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'transactions',
          id: tx.id,
          eventType: 'DELETE',
        );
        await loadTransactions();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Transaksi berhasil dihapus', 'Transaction deleted'),
              ),
            ),
          );
        }
      }
    }

    // Pick month
    Future<void> pickDateRange() async {
      final now = DateTime.now();

      // Show template selection dialog
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Pilih Periode', 'Select Period')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.today),
                title: Text(tr('Hari Ini', 'Today')),
                onTap: () => Navigator.of(ctx).pop('today'),
              ),
              ListTile(
                leading: const Icon(Icons.view_week),
                title: Text(tr('Minggu Ini', 'This Week')),
                onTap: () => Navigator.of(ctx).pop('week'),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_month),
                title: Text(tr('Bulan Ini', 'This Month')),
                onTap: () => Navigator.of(ctx).pop('month'),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_today),
                title: Text(tr('Tahun Ini', 'This Year')),
                onTap: () => Navigator.of(ctx).pop('year'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.date_range),
                title: Text(tr('Pilih Tanggal Custom', 'Custom Date Range')),
                onTap: () => Navigator.of(ctx).pop('custom'),
              ),
            ],
          ),
        ),
      );

      if (choice == null || !context.mounted) return;

      DateTime start, end;

      switch (choice) {
        case 'today':
          start = DateTime(now.year, now.month, now.day);
          end = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'week':
          start = now.subtract(Duration(days: now.weekday - 1));
          end = start.add(
            const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
          );
          break;
        case 'month':
          start = DateTime(now.year, now.month, 1);
          end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
          break;
        case 'year':
          start = DateTime(now.year, 1, 1);
          end = DateTime(now.year, 12, 31, 23, 59, 59);
          break;
        case 'custom':
          final initialStart =
              startDate.value ?? DateTime(now.year, now.month, now.day - 7);
          final initialEnd = endDate.value ?? now;
          final initialRange = DateTimeRange(
            start: initialStart,
            end: initialEnd,
          );

          final picked = await showDateRangePicker(
            context: context,
            firstDate: DateTime(2000),
            lastDate: DateTime(now.year + 5),
            initialDateRange: initialRange,
          );

          if (picked == null) return;
          start = DateTime(
            picked.start.year,
            picked.start.month,
            picked.start.day,
          );
          end = DateTime(
            picked.end.year,
            picked.end.month,
            picked.end.day,
            23,
            59,
            59,
          );
          break;
        default:
          return;
      }

      startDate.value = start;
      endDate.value = end;
      await loadTransactions();
    }

    // Initialize
    useEffect(
      () {
        loadGroups();
        loadCategories();
        loadTransactions();
        return null;
      },
      [
        startDate.value,
        endDate.value,
        selectedFilter.value,
        selectedGroupId.value,
        searchQuery.value,
      ],
    );

    // Realtime: reload when transactions change from other members
    useEffect(() {
      final sub = RealtimeSyncService.instance.onChange.listen((event) {
        if (event.table == 'groups' || event.table == 'group_members') {
          loadGroups();
          loadTransactions();
          return;
        }
        if (['transactions', 'categories'].contains(event.table)) {
          loadTransactions();
        }
      });
      return sub.cancel;
    }, const []);

    String pocketLabel() {
      final v = selectedGroupId.value;
      if (v == 'personal') return tr('Pribadi', 'Personal');
      if (v == 'all') return tr('Semua kantong', 'All spaces');
      for (final g in groups.value) {
        if (g.id == v) return g.name;
      }
      return tr('Kantong', 'Space');
    }

    Future<void> pickPocket() async {
      final picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) {
          Widget option(String value, IconData icon, String label) {
            return ListTile(
              leading: Icon(icon),
              title: Text(label),
              trailing: selectedGroupId.value == value
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(sheetContext, value),
            );
          }

          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                option(
                  'personal',
                  Icons.person_outline,
                  tr('Pribadi', 'Personal'),
                ),
                option(
                  'all',
                  Icons.layers_outlined,
                  tr('Semua kantong', 'All spaces'),
                ),
                ...groups.value.map(
                  (g) => option(g.id, Icons.groups_outlined, g.name),
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      );
      if (picked != null) selectedGroupId.value = picked;
    }

    final income = getTotalIncome();
    final expense = getTotalExpense();
    final rangeText = startDate.value != null && endDate.value != null
        ? '${formatLocalizedDate(startDate.value!, 'd MMM')} – ${formatLocalizedDate(endDate.value!, 'd MMM yy')}'
        : tr('3 bulan terakhir', 'Last 3 months');

    // Flatten into day headers + rows and precompute daily totals in O(N).
    final items = <Object>[];
    final dayTotals = <DateTime, double>{};
    DateTime? lastDay;
    for (final tx in transactions.value) {
      final day = DateTime(tx.date.year, tx.date.month, tx.date.day);
      if (lastDay == null || day != lastDay) {
        items.add(day);
        lastDay = day;
      }
      items.add(tx);
      if (!isTransferType(tx.type) || selectedFilter.value == 'transfer') {
        dayTotals[day] =
            (dayTotals[day] ?? 0.0) + (tx.isIncome ? tx.amount : -tx.amount);
      }
    }

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    Future<void> openExportSheet() async {
      final hasData = transactions.value.isNotEmpty;
      final format = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetCtx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.upload_file_rounded),
                title: Text(
                  tr(
                    'Impor Mutasi Bank / Wallet (CSV)',
                    'Import Bank / Wallet Statement (CSV)',
                  ),
                ),
                subtitle: Text(
                  tr(
                    'Deteksi otomatis duplikat & kategorikan sekali klik',
                    'Auto-skips duplicates & categorizes in 1 tap',
                  ),
                ),
                onTap: () => Navigator.pop(sheetCtx, 'import_csv'),
              ),
              if (hasData) ...[
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.table_chart_outlined),
                  title: Text(
                    tr(
                      'Ekspor CSV (Excel / Sheets)',
                      'Export CSV (Excel / Sheets)',
                    ),
                  ),
                  subtitle: Text(
                    '${transactions.value.length} ${tr('transaksi', 'transactions')} · $rangeText',
                  ),
                  onTap: () => Navigator.pop(sheetCtx, 'csv'),
                ),
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: Text(
                    tr(
                      'Ekspor PDF (Laporan Cetak)',
                      'Export PDF (Printable Report)',
                    ),
                  ),
                  subtitle: Text(
                    tr(
                      'Ringkasan pemasukan, pengeluaran & daftar transaksi',
                      'Summary of income, expenses & transaction list',
                    ),
                  ),
                  onTap: () => Navigator.pop(sheetCtx, 'pdf'),
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (format == null || !context.mounted) return;
      try {
        if (format == 'import_csv') {
          final count = await pickAndImportStatementCsv(
            context,
            groupId:
                selectedGroupId.value == null ||
                    selectedGroupId.value == 'all' ||
                    selectedGroupId.value == 'personal'
                ? null
                : selectedGroupId.value,
          );
          if (count > 0 && context.mounted) {
            await loadTransactions();
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    '$count transaksi berhasil diimpor dari CSV.',
                    'Imported $count transactions from CSV.',
                  ),
                ),
              ),
            );
          }
        } else if (format == 'csv') {
          await ReportExportService.instance.shareCsv(
            context,
            transactions.value,
          );
        } else {
          await ReportExportService.instance.sharePdf(
            context,
            transactions.value,
            periodLabel: rangeText,
            spaceLabel: pocketLabel(),
          );
        }
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${tr('Gagal mengekspor', 'Export failed')}: $e'),
          ),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: account == null
            ? Text(tr('Riwayat', 'History'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(account!.name),
                  Text(
                    '${tr('Saldo', 'Balance')} ${formatRupiah(account!.balance)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: tr('Ekspor CSV / PDF', 'Export CSV / PDF'),
            onPressed: openExportSheet,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              children: [
                TextField(
                  controller: searchCtrl,
                  onChanged: (v) => searchQuery.value = v,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    hintText: tr(
                      'Cari catatan atau kategori...',
                      'Search description or category...',
                    ),
                    suffixIcon: searchQuery.value.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () {
                              searchCtrl.clear();
                              searchQuery.value = '';
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _Pill(
                        icon: Icons.calendar_today_outlined,
                        label: rangeText,
                        onTap: pickDateRange,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      // An account lives in one space, so there is nothing to
                      // pick when looking at a single account.
                      child: _Pill(
                        icon: selectedGroupId.value == 'personal'
                            ? Icons.person_outline
                            : Icons.groups_outlined,
                        label: pocketLabel(),
                        onTap: account == null ? pickPocket : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      _SummaryCell(
                        label: tr('Masuk', 'Income'),
                        amount: income,
                        color: context.finance.income,
                      ),
                      _SummaryCell(
                        label: tr('Keluar', 'Expense'),
                        amount: expense,
                        color: context.finance.expense,
                      ),
                      _SummaryCell(
                        label: tr('Selisih', 'Net'),
                        amount: income - expense,
                        color: cs.onSurface,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final f in [
                        ['all', tr('Semua', 'All')],
                        ['income', tr('Pemasukan', 'Income')],
                        ['expense', tr('Pengeluaran', 'Expense')],
                        ['saving', tr('Tabungan', 'Savings')],
                        ['investment', tr('Investasi', 'Investments')],
                        ['transfer', tr('Transfer', 'Transfers')],
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(f[1]),
                            selected: selectedFilter.value == f[0],
                            showCheckmark: false,
                            onSelected: (_) => selectedFilter.value = f[0],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: isLoading.value && transactions.value.isEmpty
                ? ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (var i = 0; i < 6; i++) ...[
                        const Skeleton(height: 60),
                        const SizedBox(height: 10),
                      ],
                    ],
                  )
                : RefreshIndicator(
                    onRefresh: () async => loadTransactions(),
                    child: transactions.value.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 60),
                              EmptyState(
                                icon: Icons.receipt_long_outlined,
                                customIcon: CoinVloIconKind.history,
                                title: tr(
                                  'Tidak ada transaksi',
                                  'No transactions found',
                                ),
                                message: tr(
                                  'Coba ubah periode, kantong, atau filter.',
                                  'Try changing the period, space, or filter.',
                                ),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              if (item is DateTime) {
                                final net = dayTotals[item] ?? 0.0;
                                return Padding(
                                  padding: EdgeInsets.only(
                                    top: index == 0 ? 0 : 16,
                                    bottom: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _dayLabel(item),
                                          style: tt.labelLarge?.copyWith(
                                            color: cs.onSurfaceVariant,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      MoneyText(
                                        net,
                                        signed: true,
                                        style: tt.labelLarge?.copyWith(
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              final tx = item as TransactionModel;
                              return _HistoryRow(
                                tx: tx,
                                categoryName: getCategoryName(tx.category),
                                onTap: () => editTransaction(tx),
                                onDelete: () => deleteTransaction(tx),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

String _dayLabel(DateTime day) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return tr('Hari ini', 'Today');
  if (diff == 1) return tr('Kemarin', 'Yesterday');
  if (day.year == now.year) return formatLocalizedDate(day, 'EEE, d MMM');
  return formatLocalizedDate(day, 'd MMM yyyy');
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _Pill({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (onTap != null)
                Icon(Icons.expand_more, size: 18, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCell extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;

  const _SummaryCell({
    required this.label,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: tt.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: MoneyText(
              amount,
              color: color,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final TransactionModel tx;
  final String? categoryName;
  final VoidCallback onTap;
  final Future<void> Function() onDelete;

  const _HistoryRow({
    required this.tx,
    required this.categoryName,
    required this.onTap,
    required this.onDelete,
  });

  String get _typeLabel {
    if (tx.isIncome) return tr('Pemasukan', 'Income');
    switch (tx.type) {
      case 'saving':
        return tr('Tabungan', 'Savings');
      case 'saving_out':
        return tr('Tarik tabungan', 'Savings withdrawal');
      case 'investment':
        return tr('Investasi', 'Investment');
      case 'investment_out':
        return tr('Jual investasi', 'Investment sale');
      default:
        return tr('Pengeluaran', 'Expense');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final type = (tx.type ?? '').replaceAll('_out', '');
    final color = f.forType(type, isIncome: tx.isIncome);
    final customKind = coinVloIconForTxType(tx.type, isIncome: tx.isIncome);
    final catType = tx.isIncome ? 'income' : type;
    final hasCat =
        categoryName != null &&
        categoryName != '-' &&
        categoryName!.trim().isNotEmpty;
    final catLabel = hasCat ? categoryLabel(categoryName, type: catType) : null;
    final title = (tx.description?.trim().isNotEmpty ?? false)
        ? tx.description!.trim()
        : (catLabel ?? tr('Transaksi', 'Transaction'));
    final subtitle = [
      _typeLabel,
      if (catLabel != null && catLabel != title) catLabel,
      DateFormat('HH:mm').format(tx.date),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Dismissible(
        key: ValueKey('tx_${tx.id}'),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: cs.errorContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(Icons.delete_outline, color: cs.onErrorContainer),
        ),
        // deleteTransaction confirms and reloads the list itself.
        confirmDismiss: (_) async {
          await onDelete();
          return false;
        },
        child: AppCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              if (hasCat &&
                  CategoryCatalog.defFor(categoryName, type: catType) != null)
                CategoryBadge(categoryName, type: catType, size: 40)
              else
                CoinVloBadge(customKind, color: color, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MoneyText(
                tx.isIncome ? tx.amount : -tx.amount,
                currencyCode: tx.currency,
                signed: true,
                color: tx.isIncome ? f.income : cs.onSurface,
                style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
