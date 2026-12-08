import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:intl/intl.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';

class TransactionHistoryScreen extends HookWidget {
  /// 'personal', 'all', or a group id. Defaults to every pocket.
  final String initialPocket;

  const TransactionHistoryScreen({super.key, this.initialPocket = 'all'});

  @override
  Widget build(BuildContext context) {
    final nf = NumberFormat('#,##0', 'id');
    final df = DateFormat('dd MMM yyyy', 'id');

    // State
    final startDate = useState<DateTime?>(null);
    final endDate = useState<DateTime?>(null);
    final selectedFilter = useState<String>(
      'all',
    ); // all, income, expense, saving, investment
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
        final scopedTx = selectedGroupId.value == 'all'
            ? allTx
            : (groupFilter == null
                  ? allTx.where((t) => t.groupId == null).toList()
                  : allTx.where((t) => t.groupId == groupFilter).toList());

        // Apply filter
        List<TransactionModel> filtered;
        switch (selectedFilter.value) {
          case 'income':
            filtered = scopedTx.where((tx) => tx.isIncome).toList();
            break;
          case 'expense':
            filtered = scopedTx
                .where(
                  (tx) =>
                      !tx.isIncome &&
                      tx.type != 'saving' &&
                      tx.type != 'investment',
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
          default:
            filtered = scopedTx;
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
      final amountCtrl = TextEditingController(
        text: tx.amount.toStringAsFixed(0),
      );
      final categoryCtrl = TextEditingController(
        text: getCategoryName(tx.category),
      );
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
      final txType = tx.type ?? (tx.isIncome ? 'income' : 'expense');
      String? selectedCategoryId = tx.category;

      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctxDialog, setStateDialog) {
            // Filter categories by transaction type
            final filteredCategories = availableCategories
                .where((c) => c.type == txType)
                .toList();

            return AlertDialog(
              title: const Text('Edit Transaksi'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: amountCtrl,
                      decoration: const InputDecoration(labelText: 'Jumlah'),
                      keyboardType: TextInputType.number,
                    ),
                    const SizedBox(height: 12),
                    if (filteredCategories.isNotEmpty)
                      DropdownButtonFormField<String>(
                        value:
                            filteredCategories.any(
                              (c) => c.name == selectedCategoryId,
                            )
                            ? selectedCategoryId
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Kategori',
                        ),
                        items: filteredCategories
                            .map(
                              (cat) => DropdownMenuItem(
                                value: cat.name,
                                child: Text(
                                  '${cat.scope == 'personal' ? '👤 ' : '👥 '}${cat.name}',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) =>
                            setStateDialog(() => selectedCategoryId = v),
                      )
                    else
                      TextField(
                        controller: categoryCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Kategori (manual)',
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(labelText: 'Deskripsi'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: dateCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tanggal (dd/MM/yyyy)',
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
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final newAmount =
                        double.tryParse(
                          amountCtrl.text
                              .replaceAll('.', '')
                              .replaceAll(',', ''),
                        ) ??
                        tx.amount;
                    DateTime? newDate;
                    try {
                      final parts = dateCtrl.text.split('/');
                      if (parts.length == 3) {
                        newDate = DateTime(
                          int.parse(parts[2]),
                          int.parse(parts[1]),
                          int.parse(parts[0]),
                        );
                      }
                    } catch (_) {}

                    final updated = TransactionModel(
                      id: tx.id,
                      messageId: tx.messageId,
                      amount: newAmount,
                      currency: tx.currency,
                      category:
                          selectedCategoryId ??
                          tx.category, // Use selectedCategoryId from dropdown
                      description: descCtrl.text.trim().isEmpty
                          ? tx.description
                          : descCtrl.text.trim(),
                      date: newDate ?? tx.date,
                      createdAt: tx.createdAt,
                      isIncome: tx.isIncome,
                      type: tx.type,
                      scope: tx.scope,
                      groupId: tx.groupId,
                      accountId: tx.accountId,
                    );

                    await DBService.instance.insertTransaction(updated);
                    Navigator.of(ctxDialog).pop(true);
                  },
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        ),
      );

      if (result == true) {
        await loadTransactions();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Transaksi berhasil diupdate')),
          );
        }
      }
    }

    // Delete transaction
    Future<void> deleteTransaction(TransactionModel tx) async {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hapus Transaksi'),
          content: Text(
            'Yakin ingin menghapus transaksi "${tx.description ?? tx.category ?? 'Tidak ada deskripsi'}"?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );

      if (confirm == true) {
        await DBService.instance.deleteTransaction(tx.id);
        await loadTransactions();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Transaksi berhasil dihapus')),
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
          title: const Text('Pilih Periode'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.today),
                title: const Text('Hari Ini'),
                onTap: () => Navigator.of(ctx).pop('today'),
              ),
              ListTile(
                leading: const Icon(Icons.view_week),
                title: const Text('Minggu Ini'),
                onTap: () => Navigator.of(ctx).pop('week'),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_month),
                title: const Text('Bulan Ini'),
                onTap: () => Navigator.of(ctx).pop('month'),
              ),
              ListTile(
                leading: const Icon(Icons.calendar_today),
                title: const Text('Tahun Ini'),
                onTap: () => Navigator.of(ctx).pop('year'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.date_range),
                title: const Text('Pilih Tanggal Custom'),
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
      if (v == 'personal') return 'Personal';
      if (v == 'all') return 'Semua kantong';
      for (final g in groups.value) {
        if (g.id == v) return g.name;
      }
      return 'Kantong';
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
                option('personal', Icons.person_outline, 'Personal'),
                option('all', Icons.layers_outlined, 'Semua kantong'),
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
        ? '${DateFormat('d MMM', 'id').format(startDate.value!)} – ${DateFormat('d MMM yy', 'id').format(endDate.value!)}'
        : '3 bulan terakhir';

    // Flatten into day headers + rows.
    final items = <Object>[];
    DateTime? lastDay;
    for (final tx in transactions.value) {
      final day = DateTime(tx.date.year, tx.date.month, tx.date.day);
      if (lastDay == null || day != lastDay) {
        items.add(day);
        lastDay = day;
      }
      items.add(tx);
    }

    double dayNet(DateTime day) {
      var total = 0.0;
      for (final tx in transactions.value) {
        if (tx.date.year == day.year &&
            tx.date.month == day.month &&
            tx.date.day == day.day) {
          total += tx.isIncome ? tx.amount : -tx.amount;
        }
      }
      return total;
    }

    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    Future<void> openExportSheet() async {
      if (transactions.value.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tidak ada transaksi untuk diekspor pada filter ini'),
          ),
        );
        return;
      }
      final format = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetCtx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.table_chart_outlined),
                title: const Text('Ekspor CSV (Excel / Sheets)'),
                subtitle: Text(
                  '${transactions.value.length} transaksi · $rangeText',
                ),
                onTap: () => Navigator.pop(sheetCtx, 'csv'),
              ),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: const Text('Ekspor PDF (Laporan Cetak)'),
                subtitle: const Text(
                  'Ringkasan pemasukan, pengeluaran & daftar transaksi',
                ),
                onTap: () => Navigator.pop(sheetCtx, 'pdf'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (format == null || !context.mounted) return;
      try {
        if (format == 'csv') {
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal mengekspor: $e')));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Ekspor CSV / PDF',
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
                      child: _Pill(
                        icon: selectedGroupId.value == 'personal'
                            ? Icons.person_outline
                            : Icons.groups_outlined,
                        label: pocketLabel(),
                        onTap: pickPocket,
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
                        label: 'Masuk',
                        amount: income,
                        color: context.finance.income,
                      ),
                      _SummaryCell(
                        label: 'Keluar',
                        amount: expense,
                        color: context.finance.expense,
                      ),
                      _SummaryCell(
                        label: 'Selisih',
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
                      for (final f in const [
                        ['all', 'Semua'],
                        ['income', 'Pemasukan'],
                        ['expense', 'Pengeluaran'],
                        ['saving', 'Tabungan'],
                        ['investment', 'Investasi'],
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
                            children: const [
                              SizedBox(height: 60),
                              EmptyState(
                                icon: Icons.receipt_long_outlined,
                                title: 'Tidak ada transaksi',
                                message:
                                    'Coba ubah periode, kantong, atau filter.',
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              if (item is DateTime) {
                                final net = dayNet(item);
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
  if (diff == 0) return 'Hari ini';
  if (diff == 1) return 'Kemarin';
  if (day.year == now.year) return DateFormat('EEE, d MMM', 'id').format(day);
  return DateFormat('d MMM yyyy', 'id').format(day);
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
    if (tx.isIncome) return 'Pemasukan';
    switch (tx.type) {
      case 'saving':
        return 'Tabungan';
      case 'saving_out':
        return 'Tarik tabungan';
      case 'investment':
        return 'Investasi';
      case 'investment_out':
        return 'Jual investasi';
      default:
        return 'Pengeluaran';
    }
  }

  IconData get _icon {
    if (tx.isIncome) return Icons.south_west_rounded;
    if (tx.type == 'saving' || tx.type == 'saving_out') {
      return Icons.savings_outlined;
    }
    if (tx.type == 'investment' || tx.type == 'investment_out') {
      return Icons.trending_up_rounded;
    }
    return Icons.north_east_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final type = (tx.type ?? '').replaceAll('_out', '');
    final color = f.forType(type, isIncome: tx.isIncome);
    final title = (tx.description?.trim().isNotEmpty ?? false)
        ? tx.description!.trim()
        : (categoryName ?? 'Transaksi');
    final subtitle = [
      _typeLabel,
      if (categoryName != null && categoryName != title) categoryName!,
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
              IconBadge(_icon, color: color, size: 40),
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
