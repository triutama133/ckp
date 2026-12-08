import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/widgets/space_switcher.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

class BudgetsSnapshot {
  final List<BudgetProgress> progress;
  final List<Category> expenseCategories;

  const BudgetsSnapshot({
    required this.progress,
    required this.expenseCategories,
  });
}

class BudgetsScreen extends StatefulWidget {
  final Future<BudgetsSnapshot> Function(DateTime month, String? groupId)?
  loadSnapshotFn;
  final Future<void> Function(Budget budget)? saveBudgetFn;
  final Future<void> Function(String id)? deleteBudgetFn;
  final bool showSpaceSwitcher;
  final Stream<RealtimeChangeEvent>? realtimeChanges;

  const BudgetsScreen({
    super.key,
    this.loadSnapshotFn,
    this.saveBudgetFn,
    this.deleteBudgetFn,
    this.showSpaceSwitcher = true,
    this.realtimeChanges,
  });

  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> {
  late DateTime _selectedMonth;
  bool _loading = true;
  List<BudgetProgress> _items = const [];
  List<Category> _expenseCategories = const [];
  StreamSubscription<RealtimeChangeEvent>? _rtSub;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
    ActiveSpace.instance.groupId.addListener(_onSpaceChanged);
    final stream =
        widget.realtimeChanges ??
        (widget.loadSnapshotFn == null
            ? RealtimeSyncService.instance.onChange
            : null);
    _rtSub = stream?.listen((e) {
      if (e.table == 'budgets' || e.table == 'transactions') {
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    ActiveSpace.instance.groupId.removeListener(_onSpaceChanged);
    _rtSub?.cancel();
    super.dispose();
  }

  void _onSpaceChanged() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final groupId = ActiveSpace.instance.groupId.value;
    try {
      final snap = await (widget.loadSnapshotFn ?? _defaultLoad).call(
        _selectedMonth,
        groupId,
      );
      if (!mounted) return;
      setState(() {
        _items = snap.progress;
        _expenseCategories = snap.expenseCategories;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<BudgetsSnapshot> _defaultLoad(DateTime month, String? groupId) async {
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 0, 23, 59, 59);
    final budgets = await DBService.instance.getBudgets(groupId: groupId);
    final txs = await DBService.instance.getTransactionsBetween(
      start,
      end,
      groupId: groupId,
    );
    final cats = await DBService.instance.getCategories(
      includePersonal: groupId == null,
      includeGroup: groupId != null,
      groupId: groupId,
    );
    final expenseCats = cats.where((c) => c.type == 'expense').toList();
    return BudgetsSnapshot(
      progress: computeBudgetProgress(budgets, txs),
      expenseCategories: expenseCats,
    );
  }

  void _shiftMonth(int delta) {
    setState(() {
      _selectedMonth = DateTime(
        _selectedMonth.year,
        _selectedMonth.month + delta,
        1,
      );
    });
    _load();
  }

  Future<void> _saveBudget(Budget budget) async {
    await (widget.saveBudgetFn ?? DBService.instance.upsertBudget).call(budget);
    if (widget.loadSnapshotFn == null) {
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'budgets',
        id: budget.id,
      );
    }
    await _load();
  }

  Future<void> _deleteBudget(Budget budget) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus anggaran?'),
        content: Text(
          'Anggaran bulanan untuk "${budget.category}" akan dihapus.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await (widget.deleteBudgetFn ?? DBService.instance.deleteBudget).call(
      budget.id,
    );
    if (widget.loadSnapshotFn == null) {
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'budgets',
        id: budget.id,
      );
    }
    await _load();
  }

  Future<void> _openEditor({Budget? existing}) async {
    final amountCtrl = TextEditingController(
      text: existing != null ? existing.limitAmount.toStringAsFixed(0) : '',
    );
    final customCatCtrl = TextEditingController(text: existing?.category ?? '');
    String? selectedCat = existing?.category;
    double threshold = existing?.alertThreshold ?? 0.8;

    final categoryNames = <String>{
      for (final c in _expenseCategories) c.name,
      if (existing != null) existing.category,
    }.toList()..sort();

    final saved = await showModalBottomSheet<Budget>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final cs = Theme.of(ctx).colorScheme;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existing == null
                          ? 'Atur anggaran kategori'
                          : 'Ubah anggaran ${existing.category}',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (existing == null) ...[
                      if (categoryNames.isNotEmpty) ...[
                        Text(
                          'Pilih kategori pengeluaran',
                          style: Theme.of(ctx).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final name in categoryNames.take(12))
                              ChoiceChip(
                                label: Text(name),
                                selected: selectedCat == name,
                                onSelected: (_) {
                                  setSheetState(() {
                                    selectedCat = name;
                                    customCatCtrl.text = name;
                                  });
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: customCatCtrl,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Nama kategori',
                          hintText: 'Contoh: Makanan & Minuman',
                          prefixIcon: Icon(Icons.category_outlined),
                        ),
                        onChanged: (v) => selectedCat = v.trim(),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Batas anggaran per bulan (Rp)',
                        hintText: 'Contoh: 1500000',
                        prefixIcon: Icon(Icons.payments_outlined),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Peringatan dini saat pemakaian mencapai',
                      style: Theme.of(ctx).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final opt in const [0.75, 0.8, 0.9])
                          ChoiceChip(
                            label: Text('${(opt * 100).round()}%'),
                            selected: (threshold - opt).abs() < 0.01,
                            onSelected: (_) =>
                                setSheetState(() => threshold = opt),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        if (existing != null) ...[
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _deleteBudget(existing);
                            },
                            icon: Icon(Icons.delete_outline, color: cs.error),
                            label: Text(
                              'Hapus',
                              style: TextStyle(color: cs.error),
                            ),
                          ),
                          const Spacer(),
                        ],
                        if (existing == null) const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            final cat =
                                (existing?.category ??
                                        customCatCtrl.text.trim())
                                    .trim();
                            final rawLimit = double.tryParse(
                              amountCtrl.text.trim(),
                            );
                            if (cat.isEmpty ||
                                rawLimit == null ||
                                rawLimit <= 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Isi kategori dan batas anggaran lebih dari 0',
                                  ),
                                ),
                              );
                              return;
                            }

                            final groupId = ActiveSpace.instance.groupId.value;
                            // Reuse existing budget ID if editing or updating same category.
                            final match =
                                existing ??
                                _items
                                    .where(
                                      (i) =>
                                          i.budget.category
                                              .trim()
                                              .toLowerCase() ==
                                          cat.toLowerCase(),
                                    )
                                    .map((i) => i.budget)
                                    .firstOrNull;
                            final now = DateTime.now();
                            Navigator.pop(
                              ctx,
                              Budget(
                                id: match?.id ?? const Uuid().v4(),
                                category: match?.category ?? cat,
                                limitAmount: rawLimit,
                                period: 'monthly',
                                alertThreshold: threshold,
                                scope: groupId == null ? 'personal' : 'group',
                                groupId: groupId,
                                userId: match?.userId,
                                createdAt: match?.createdAt ?? now,
                                updatedAt: now,
                                version: (match?.version ?? 0) + 1,
                              ),
                            );
                          },
                          child: const Text('Simpan'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved != null && mounted) {
      await _saveBudget(saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final monthLabel = DateFormat('MMMM yyyy', 'id').format(_selectedMonth);

    final totalLimit = _items.fold<double>(
      0,
      (s, item) => s + item.budget.limitAmount,
    );
    final totalSpent = _items.fold<double>(0, (s, item) => s + item.spent);
    final overallRatio = totalLimit > 0 ? totalSpent / totalLimit : 0.0;
    final overallStatus = statusForRatio(overallRatio, 0.8);

    return Scaffold(
      appBar: AppBar(title: const Text('Anggaran Bulanan')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('Atur anggaran'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            if (widget.showSpaceSwitcher) ...[
              const SpaceSwitcher(label: 'Ruang'),
              const SizedBox(height: 8),
            ],
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Bulan sebelumnya',
                    onPressed: () => _shiftMonth(-1),
                  ),
                  Text(
                    monthLabel,
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Bulan berikutnya',
                    onPressed: () => _shiftMonth(1),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_loading) ...[
              const Skeleton(height: 120),
              const SizedBox(height: 12),
              const Skeleton(height: 96),
              const SizedBox(height: 12),
              const Skeleton(height: 96),
            ] else if (_items.isEmpty) ...[
              EmptyState(
                icon: Icons.pie_chart_outline_rounded,
                title: 'Belum ada anggaran',
                message:
                    'Tetapkan batas pengeluaran bulanan per kategori dan dapatkan peringatan otomatis sebelum kebablasan.',
                actionLabel: 'Atur anggaran pertama',
                onAction: () => _openEditor(),
              ),
            ] else ...[
              _SummaryCard(
                totalLimit: totalLimit,
                totalSpent: totalSpent,
                ratio: overallRatio,
                status: overallStatus,
                palette: f,
              ),
              const SizedBox(height: 16),
              for (final item in _items) ...[
                _BudgetCard(
                  item: item,
                  palette: f,
                  cs: cs,
                  onTap: () => _openEditor(existing: item.budget),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

Color _colorForStatus(BudgetStatus status, FinancePalette f, ColorScheme cs) {
  return switch (status) {
    BudgetStatus.exceeded => f.expense,
    BudgetStatus.warning => const Color(0xFFD97706),
    BudgetStatus.ok => f.income,
  };
}

class _SummaryCard extends StatelessWidget {
  final double totalLimit;
  final double totalSpent;
  final double ratio;
  final BudgetStatus status;
  final FinancePalette palette;

  const _SummaryCard({
    required this.totalLimit,
    required this.totalSpent,
    required this.ratio,
    required this.status,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final barColor = _colorForStatus(status, palette, cs);
    final remaining = totalLimit - totalSpent;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total anggaran bulan ini',
                style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
              ),
              Text(
                '${(ratio * 100).round()}%',
                style: tt.labelLarge?.copyWith(
                  color: barColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                formatRupiah(totalSpent),
                style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 6),
              Text(
                'dari ${formatRupiah(totalLimit)}',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            remaining >= 0
                ? 'Sisa anggaran ${formatRupiah(remaining)}'
                : 'Melebihi anggaran ${formatRupiah(remaining.abs())}',
            style: tt.bodySmall?.copyWith(
              color: remaining >= 0 ? cs.onSurfaceVariant : barColor,
              fontWeight: remaining >= 0 ? FontWeight.normal : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  final BudgetProgress item;
  final FinancePalette palette;
  final ColorScheme cs;
  final VoidCallback onTap;

  const _BudgetCard({
    required this.item,
    required this.palette,
    required this.cs,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final color = _colorForStatus(item.status, palette, cs);
    final statusLabel = switch (item.status) {
      BudgetStatus.exceeded => 'Terlampaui',
      BudgetStatus.warning => 'Hampir habis',
      BudgetStatus.ok => 'Aman',
    };

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.budget.category,
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$statusLabel · ${item.percentUsed}%',
                  style: tt.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: item.ratio.clamp(0.0, 1.0),
              minHeight: 7,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${formatRupiah(item.spent)} / ${formatRupiah(item.budget.limitAmount)}',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
              Text(
                item.remaining >= 0
                    ? 'Sisa ${formatRupiah(item.remaining)}'
                    : 'Lebih ${formatRupiah(item.remaining.abs())}',
                style: tt.bodySmall?.copyWith(
                  color: item.remaining >= 0 ? cs.onSurfaceVariant : color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
