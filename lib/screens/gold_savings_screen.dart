import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'dart:async';
import 'package:showcaseview/showcaseview.dart';

class GoldSavingsScreen extends HookWidget {
  const GoldSavingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nf = NumberFormat('#,##0', 'id');
    final uuid = const Uuid();
    final types = useState<List<GoldType>>([]);
    final holdings = useState<List<GoldHolding>>([]);
    final transactions = useState<List<GoldTransaction>>([]);
    final groups = useState<List<Group>>([]);
    final selectedGroupId = useState<String?>(null);
    final isLoading = useState(true);
    final selectedTab = useState(0); // 0 = Holdings, 1 = Transactions
    final goldTourStarted = useState(false);
    final goldShowcaseContext = useState<BuildContext?>(null);
    final summaryShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final walletShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final tabShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final actionShowcaseKey = useMemoized(() => GlobalKey(), const []);

    Future<void> loadData() async {
      isLoading.value = true;
      types.value = await DBService.instance.getGoldTypes(
        groupId: selectedGroupId.value,
      );
      holdings.value = await DBService.instance.getGoldHoldings(
        groupId: selectedGroupId.value,
      );
      transactions.value = await DBService.instance.getGoldTransactions(
        groupId: selectedGroupId.value,
      );
      isLoading.value = false;
    }

    Future<void> loadGroupsAndSyncSelection() async {
      final gs = await DBService.instance.getGroups();
      groups.value = gs;
      final saved = ActiveSpace.instance.groupId.value;
      if (saved != null && gs.any((g) => g.id == saved)) {
        selectedGroupId.value = saved;
      } else {
        selectedGroupId.value = null;
        if (saved != null) await ActiveSpace.instance.select(null);
      }
    }

    // Follow the shared "Dicatat ke" choice made on any tab.
    useEffect(() {
      void follow() {
        selectedGroupId.value = ActiveSpace.instance.groupId.value;
      }

      ActiveSpace.instance.groupId.addListener(follow);
      return () => ActiveSpace.instance.groupId.removeListener(follow);
    }, const []);

    useEffect(() {
      Future<void> init() async {
        try {
          await loadGroupsAndSyncSelection();
          await loadData();
        } catch (e) {
          print('Error loading gold data: $e');
          isLoading.value = false;
        }
      }

      init();
      return null;
    }, const []);

    useEffect(() {
      loadData();
      return null;
    }, [selectedGroupId.value]);

    // Realtime: reload when gold data changes from other members
    useEffect(() {
      final sub = RealtimeSyncService.instance.onChange.listen((event) {
        if (event.table == 'groups' || event.table == 'group_members') {
          unawaited(loadGroupsAndSyncSelection());
          unawaited(loadData());
          return;
        }
        if ([
          'gold_types',
          'gold_holdings',
          'gold_transactions',
        ].contains(event.table)) {
          loadData();
        }
      });
      return sub.cancel;
    }, const []);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(() async {
          if (goldTourStarted.value) return;
          if (isLoading.value) return;
          final appTourDone = await TutorialService.instance
              .hasCompletedInteractiveAppTour();
          if (!appTourDone) return;
          final completed = await TutorialService.instance
              .hasCompletedGoldTutorial();
          if (completed) return;
          final showcaseCtx = goldShowcaseContext.value;
          if (showcaseCtx == null || !context.mounted) return;
          goldTourStarted.value = true;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!context.mounted) return;
          ShowCaseWidget.of(showcaseCtx).startShowCase([
            summaryShowcaseKey,
            walletShowcaseKey,
            tabShowcaseKey,
            actionShowcaseKey,
          ]);
        }());
      });
      return null;
    }, [isLoading.value, goldShowcaseContext.value]);

    // --- Type Editor ---
    Future<void> _showTypeEditor({GoldType? type}) async {
      final nameCtrl = TextEditingController(text: type?.name ?? '');
      final priceCtrl = TextEditingController(
        text: type?.pricePerGram.toStringAsFixed(0) ?? '',
      );
      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(type == null ? 'Tambah Tipe Emas' : 'Edit Tipe Emas'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Nama (contoh: Antam, UBS)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  prefixIcon: const Icon(Icons.label_outline),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: priceCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Harga jual per gram (Rp)',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  prefixIcon: const Icon(Icons.monetization_on_outlined),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
      if (result == true) {
        final name = nameCtrl.text.trim();
        final price =
            double.tryParse(
              priceCtrl.text.replaceAll('.', '').replaceAll(',', ''),
            ) ??
            0;
        if (name.isEmpty || price <= 0) return;

        // Determine scope and groupId for the type
        final typeScope = selectedGroupId.value == null ? 'personal' : 'group';
        final typeGroupId = selectedGroupId.value;

        if (type == null) {
          await DBService.instance.insertGoldType(
            GoldType(
              id: uuid.v4(),
              name: name,
              pricePerGram: price,
              createdAt: DateTime.now(),
              scope: typeScope,
              groupId: typeGroupId,
            ),
          );
        } else {
          await DBService.instance.updateGoldType(
            GoldType(
              id: type.id,
              name: name,
              pricePerGram: price,
              createdAt: type.createdAt,
              updatedAt: DateTime.now(),
              scope: type.scope,
              groupId: type.groupId,
            ),
          );
        }
        await loadData();
      }
    }

    // --- Holdings Editor with Purchase Price ---
    Future<void> _showHoldingsEditor({GoldHolding? holding}) async {
      if (types.value.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tambahkan tipe emas terlebih dahulu')),
        );
        return;
      }
      final activeGroupId = holding?.groupId ?? selectedGroupId.value;
      final activeScope = activeGroupId == null ? 'personal' : 'group';
      String selectedTypeId = holding?.typeId ?? types.value.first.id;
      final gramsCtrl = TextEditingController(
        text: holding != null ? holding.grams.toStringAsFixed(2) : '',
      );
      final purchasePriceCtrl = TextEditingController(
        text: holding?.purchasePrice?.toStringAsFixed(0) ?? '',
      );

      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) {
            final type = types.value.firstWhere(
              (t) => t.id == selectedTypeId,
              orElse: () => GoldType(
                id: '',
                name: '',
                pricePerGram: 0,
                createdAt: DateTime.now(),
              ),
            );
            final grams =
                double.tryParse(gramsCtrl.text.replaceAll(',', '.')) ?? 0;
            final buyPrice =
                double.tryParse(
                  purchasePriceCtrl.text
                      .replaceAll('.', '')
                      .replaceAll(',', ''),
                ) ??
                0;
            final currentValue = grams * type.pricePerGram;
            final costBasis = grams * buyPrice;
            final gainLoss = buyPrice > 0 ? currentValue - costBasis : 0.0;
            final gainLossPct = costBasis > 0
                ? (gainLoss / costBasis * 100)
                : 0.0;

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                holding == null ? 'Tambah Holdings' : 'Edit Holdings',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: selectedTypeId,
                      items: types.value
                          .map(
                            (t) => DropdownMenuItem(
                              value: t.id,
                              child: Text(t.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => selectedTypeId = v);
                      },
                      decoration: InputDecoration(
                        labelText: 'Tipe Emas',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(Icons.stars),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: gramsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Jumlah (gram)',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(Icons.scale),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: purchasePriceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Harga beli per gram (Rp)',
                        helperText:
                            'Harga jual saat ini: Rp ${nf.format(type.pricePerGram)}/g',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(Icons.shopping_cart_outlined),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (buyPrice > 0 && grams > 0) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: gainLoss >= 0
                              ? context.finance.income.withValues(alpha: 0.14)
                              : context.finance.expense.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: gainLoss >= 0
                                ? context.finance.income
                                : context.finance.expense,
                          ),
                        ),
                        child: Column(
                          children: [
                            _SummaryRow(
                              'Nilai Beli',
                              'Rp ${nf.format(costBasis)}',
                            ),
                            const SizedBox(height: 4),
                            _SummaryRow(
                              'Nilai Jual Saat Ini',
                              'Rp ${nf.format(currentValue)}',
                            ),
                            const Divider(height: 12),
                            _SummaryRow(
                              gainLoss >= 0 ? 'Keuntungan' : 'Kerugian',
                              '${gainLoss >= 0 ? '+' : ''}Rp ${nf.format(gainLoss.abs())} (${gainLossPct >= 0 ? '+' : ''}${gainLossPct.toStringAsFixed(1)}%)',
                              valueColor: gainLoss >= 0
                                  ? context.finance.income
                                  : context.finance.expense,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Simpan'),
                ),
              ],
            );
          },
        ),
      );

      if (result == true) {
        final grams = double.tryParse(gramsCtrl.text.replaceAll(',', '.')) ?? 0;
        final purchasePrice =
            double.tryParse(
              purchasePriceCtrl.text.replaceAll('.', '').replaceAll(',', ''),
            ) ??
            0;
        if (grams <= 0) return;

        if (holding == null) {
          final newHolding = GoldHolding(
            id: uuid.v4(),
            typeId: selectedTypeId,
            grams: grams,
            purchasePrice: purchasePrice > 0 ? purchasePrice : null,
            createdAt: DateTime.now(),
            scope: activeScope,
            groupId: activeGroupId,
          );
          await DBService.instance.upsertGoldHolding(newHolding);
        } else {
          final updatedHolding = GoldHolding(
            id: holding.id,
            typeId: selectedTypeId,
            grams: grams,
            purchasePrice: purchasePrice > 0 ? purchasePrice : null,
            createdAt: holding.createdAt,
            updatedAt: DateTime.now(),
            userId: holding.userId,
            scope: activeScope,
            groupId: activeGroupId,
            deletedAt: holding.deletedAt,
          );
          await DBService.instance.upsertGoldHolding(updatedHolding);
        }
        await loadData();
      }
    }

    // --- Transaction Editor ---
    Future<void> _showTransactionEditor() async {
      if (types.value.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tambahkan tipe emas dulu')),
        );
        return;
      }
      final activeGroupId = selectedGroupId.value;
      final activeScope = activeGroupId == null ? 'personal' : 'group';
      String selectedTypeId = types.value.first.id;
      String txType = 'buy';
      String mode = 'physical';
      DateTime txDate = DateTime.now();
      final gramsCtrl = TextEditingController();
      final priceCtrl = TextEditingController(
        text: types.value.first.pricePerGram.toStringAsFixed(0),
      );
      final noteCtrl = TextEditingController();

      final result = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setState) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text('Transaksi Emas'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedTypeId,
                    items: types.value
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.id,
                            child: Text(t.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        selectedTypeId = v;
                        final t = types.value.firstWhere((e) => e.id == v);
                        priceCtrl.text = t.pricePerGram.toStringAsFixed(0);
                      });
                    },
                    decoration: InputDecoration(
                      labelText: 'Tipe Emas',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: txType,
                    items: const [
                      DropdownMenuItem(value: 'buy', child: Text('Beli')),
                      DropdownMenuItem(value: 'sell', child: Text('Jual')),
                      DropdownMenuItem(
                        value: 'installment',
                        child: Text('Cicilan'),
                      ),
                    ],
                    onChanged: (v) => setState(() => txType = v ?? txType),
                    decoration: InputDecoration(
                      labelText: 'Jenis Transaksi',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: mode,
                    items: const [
                      DropdownMenuItem(value: 'physical', child: Text('Fisik')),
                      DropdownMenuItem(
                        value: 'digital',
                        child: Text('Digital'),
                      ),
                      DropdownMenuItem(
                        value: 'installment',
                        child: Text('Cicilan'),
                      ),
                    ],
                    onChanged: (v) => setState(() => mode = v ?? mode),
                    decoration: InputDecoration(
                      labelText: 'Tipe Pembelian',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: gramsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Jumlah (gram)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Harga per gram (Rp)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(
                      labelText: 'Catatan (opsional)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tanggal'),
                    subtitle: Text(
                      DateFormat('dd MMM yyyy', 'id').format(txDate),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.calendar_today),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: txDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now().add(
                            const Duration(days: 3650),
                          ),
                          locale: const Locale('id'),
                        );
                        if (picked != null) setState(() => txDate = picked);
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      );

      if (result == true) {
        final grams = double.tryParse(gramsCtrl.text.replaceAll(',', '.')) ?? 0;
        final price =
            double.tryParse(
              priceCtrl.text.replaceAll('.', '').replaceAll(',', ''),
            ) ??
            0;
        if (grams <= 0 || price <= 0) return;
        final total = grams * price;
        await DBService.instance.insertGoldTransaction(
          GoldTransaction(
            id: uuid.v4(),
            typeId: selectedTypeId,
            txType: txType,
            mode: mode,
            grams: grams,
            pricePerGram: price,
            totalValue: total,
            date: txDate,
            note: noteCtrl.text.trim().isEmpty ? null : noteCtrl.text.trim(),
            createdAt: DateTime.now(),
            scope: activeScope,
            groupId: activeGroupId,
          ),
        );
        await loadData();
      }
    }

    // --- Delete Holdings ---
    Future<void> _deleteHolding(GoldHolding holding) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hapus Emas?'),
          content: const Text(
            'Apakah Anda yakin ingin menghapus data emas ini?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await DBService.instance.deleteGoldHolding(holding.id);
        await loadData();
      }
    }

    Future<void> _deleteTransaction(GoldTransaction tx) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hapus Transaksi Emas?'),
          content: const Text(
            'Transaksi akan dihapus (soft-delete). Lanjutkan?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await DBService.instance.deleteGoldTransaction(tx.id);
        await loadData();
      }
    }

    if (isLoading.value) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    // --- Calculate Portfolio Summary ---
    double totalGrams = 0;
    double totalCurrentValue = 0;
    double totalCostBasis = 0;
    for (final h in holdings.value) {
      final t = types.value.firstWhere(
        (e) => e.id == h.typeId,
        orElse: () => GoldType(
          id: '',
          name: '',
          pricePerGram: 0,
          createdAt: DateTime.now(),
        ),
      );
      totalGrams += h.grams;
      totalCurrentValue += h.grams * t.pricePerGram;
      if (h.purchasePrice != null) {
        totalCostBasis += h.grams * h.purchasePrice!;
      }
    }
    final totalGainLoss = totalCostBasis > 0
        ? totalCurrentValue - totalCostBasis
        : 0.0;
    final totalGainLossPct = totalCostBasis > 0
        ? (totalGainLoss / totalCostBasis * 100)
        : 0.0;

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markGoldTutorialCompleted();
      },
      builder: (showcaseContext) {
        goldShowcaseContext.value = showcaseContext;
        String goldScopeLabel() {
          if (selectedGroupId.value == null) return 'Pribadi';
          for (final g in groups.value) {
            if (g.id == selectedGroupId.value) return g.name;
          }
          return 'Grup';
        }

        Future<void> pickGoldScope() async {
          final picked = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('Pribadi'),
                    trailing: selectedGroupId.value == null
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.pop(sheetContext, ''),
                  ),
                  ...groups.value.map(
                    (g) => ListTile(
                      leading: const Icon(Icons.groups_outlined),
                      title: Text(g.name),
                      trailing: selectedGroupId.value == g.id
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.pop(sheetContext, g.id),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
          if (picked == null) return;
          final v = picked.isEmpty ? null : picked;
          selectedGroupId.value = v;
          await ActiveSpace.instance.select(v);
        }

        Future<void> showGoldActions() async {
          final choice = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.add_circle_outline),
                    title: const Text('Tambah emas'),
                    subtitle: const Text('Catat emas yang kamu pegang'),
                    onTap: () => Navigator.pop(sheetContext, 'holding'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.swap_horiz),
                    title: const Text('Catat transaksi'),
                    subtitle: const Text('Beli, jual, atau cicilan emas'),
                    onTap: () => Navigator.pop(sheetContext, 'tx'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.sell_outlined),
                    title: const Text('Kelola tipe & harga'),
                    subtitle: const Text('Atur merek dan harga per gram'),
                    onTap: () => Navigator.pop(sheetContext, 'type'),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
          if (choice == 'holding') {
            _showHoldingsEditor();
          } else if (choice == 'tx') {
            _showTransactionEditor();
          } else if (choice == 'type') {
            _showTypeEditor();
          }
        }

        return Scaffold(
          appBar: AppBar(title: const Text('Tabungan Emas')),
          body: Column(
            children: [
              // --- Portfolio Summary Card ---
              Showcase(
                key: summaryShowcaseKey,
                title: 'Ringkasan Emas',
                description:
                    'Cek total gram, nilai saat ini, dan profit/loss portofolio emas secara cepat.',
                child: _GoldSummaryCard(
                  totalGrams: totalGrams,
                  currentValue: totalCurrentValue,
                  costBasis: totalCostBasis,
                  gainLoss: totalGainLoss,
                  gainLossPct: totalGainLossPct,
                ),
              ),

              // Wallet Selector
              Showcase(
                key: walletShowcaseKey,
                title: 'Filter Personal/Grup',
                description:
                    'Pilih dompet personal atau grup agar data holdings dan transaksi emas tidak tercampur.',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: FilterPill(
                    icon: selectedGroupId.value == null
                        ? Icons.person_outline
                        : Icons.groups_outlined,
                    label: goldScopeLabel(),
                    onTap: groups.value.isEmpty ? null : pickGoldScope,
                  ),
                ),
              ),

              // --- Tab Selector ---
              Showcase(
                key: tabShowcaseKey,
                title: 'Tab Emas',
                description:
                    'Pindah antara tab holdings dan riwayat transaksi emas.',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        label: Text('Emas Saya'),
                        icon: Icon(Icons.account_balance_wallet),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text('Transaksi'),
                        icon: Icon(Icons.receipt_long),
                      ),
                    ],
                    selected: {selectedTab.value},
                    onSelectionChanged: (s) => selectedTab.value = s.first,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // --- Tab Content ---
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: selectedTab.value == 0
                      ? _buildHoldingsTab(
                          context,
                          holdings.value,
                          types.value,
                          nf,
                          _showHoldingsEditor,
                          _deleteHolding,
                          _showTypeEditor,
                          loadData,
                        )
                      : _buildTransactionsTab(
                          context,
                          transactions.value,
                          types.value,
                          nf,
                          _deleteTransaction,
                        ),
                ),
              ),
            ],
          ),
          floatingActionButton: Showcase(
            key: actionShowcaseKey,
            title: 'Aksi Cepat Emas',
            description:
                'Tambah holdings, catat transaksi emas, atau kelola tipe emas dari tombol cepat ini.',
            child: FloatingActionButton.extended(
              onPressed: showGoldActions,
              icon: const Icon(Icons.add),
              label: const Text('Tambah'),
            ),
          ),
        );
      },
    );
  }

  // --- Holdings Tab ---
  Widget _buildHoldingsTab(
    BuildContext context,
    List<GoldHolding> holdings,
    List<GoldType> types,
    NumberFormat nf,
    Future<void> Function({GoldHolding? holding}) onEdit,
    Future<void> Function(GoldHolding) onDelete,
    Future<void> Function({GoldType? type}) onTypeEdit,
    Future<void> Function() onLoadData,
  ) {
    final typeSection = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tipe Emas',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (types.isEmpty)
            Text(
              'Belum ada tipe emas',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ...types.map(
            (t) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.name),
              subtitle: Text('Rp ${nf.format(t.pricePerGram)}/g'),
              trailing: PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') {
                    onTypeEdit(type: t);
                  } else if (value == 'delete') {
                    showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        title: const Text('Hapus Tipe Emas?'),
                        content: Text(
                          'Hapus tipe emas "${t.name}"? Holdings dengan tipe ini tidak akan dihapus.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Batal'),
                          ),
                          FilledButton(
                            onPressed: () async {
                              Navigator.pop(ctx, true);
                              await DBService.instance.deleteGoldType(t.id);
                              await onLoadData();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                            ),
                            child: const Text('Hapus'),
                          ),
                        ],
                      ),
                    );
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit, size: 20),
                        SizedBox(width: 8),
                        Text('Edit'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(
                          Icons.delete,
                          size: 20,
                          color: context.finance.expense,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Hapus',
                          style: TextStyle(color: context.finance.expense),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        typeSection,
        if (holdings.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.stars, size: 60, color: context.finance.gold),
                const SizedBox(height: 16),
                Text(
                  'Belum ada kepemilikan emas',
                  style: TextStyle(
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tambahkan tipe emas lalu catat emas yang kamu pegang',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ...holdings.map((holding) {
          final type = types.firstWhere(
            (t) => t.id == holding.typeId,
            orElse: () => GoldType(
              id: '',
              name: 'Unknown',
              pricePerGram: 0,
              createdAt: DateTime.now(),
            ),
          );
          final currentValue = holding.grams * type.pricePerGram;
          final hasPurchasePrice =
              holding.purchasePrice != null && holding.purchasePrice! > 0;
          final costBasis = hasPurchasePrice
              ? holding.grams * holding.purchasePrice!
              : 0.0;
          final gainLoss = hasPurchasePrice ? currentValue - costBasis : 0.0;
          final gainLossPct = costBasis > 0
              ? (gainLoss / costBasis * 100)
              : 0.0;

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onEdit(holding: holding),
              onLongPress: () => onDelete(holding),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: context.finance.gold.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.stars,
                            color: context.finance.gold,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                type.name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${holding.grams.toStringAsFixed(2)} gram',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Rp ${nf.format(currentValue)}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (hasPurchasePrice)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: gainLoss >= 0
                                      ? context.finance.income.withValues(
                                          alpha: 0.14,
                                        )
                                      : context.finance.expense.withValues(
                                          alpha: 0.14,
                                        ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${gainLoss >= 0 ? '+' : ''}${gainLossPct.toStringAsFixed(1)}%',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: gainLoss >= 0
                                        ? context.finance.income
                                        : context.finance.expense,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    if (hasPurchasePrice) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Harga Beli',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    'Rp ${nf.format(holding.purchasePrice!)}/g',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward,
                              size: 16,
                              color: Theme.of(context).colorScheme.outline,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'Harga Jual',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    'Rp ${nf.format(type.pricePerGram)}/g',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            gainLoss >= 0
                                ? 'Keuntungan: +Rp ${nf.format(gainLoss.abs())}'
                                : 'Kerugian: -Rp ${nf.format(gainLoss.abs())}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: gainLoss >= 0
                                  ? context.finance.income
                                  : context.finance.expense,
                            ),
                          ),
                          Text(
                            'long-press untuk hapus',
                            style: TextStyle(
                              fontSize: 10,
                              color: Theme.of(context).colorScheme.outline,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  // --- Transactions Tab ---
  Widget _buildTransactionsTab(
    BuildContext context,
    List<GoldTransaction> transactions,
    List<GoldType> types,
    NumberFormat nf,
    Future<void> Function(GoldTransaction) onDelete,
  ) {
    if (transactions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.receipt_long,
              size: 60,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'Belum ada transaksi emas',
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
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: transactions.length,
      itemBuilder: (context, index) {
        final tx = transactions[index];
        final type = types.firstWhere(
          (t) => t.id == tx.typeId,
          orElse: () => GoldType(
            id: '',
            name: '-',
            pricePerGram: 0,
            createdAt: DateTime.now(),
          ),
        );
        final isSell = tx.txType == 'sell';
        final label = isSell
            ? 'Jual'
            : tx.txType == 'installment'
            ? 'Cicilan'
            : 'Beli';
        final modeLabel = tx.mode == 'digital'
            ? 'Digital'
            : tx.mode == 'installment'
            ? 'Cicilan'
            : 'Fisik';

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            onLongPress: () => onDelete(tx),
            leading: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSell
                    ? context.finance.expense.withValues(alpha: 0.14)
                    : context.finance.income.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isSell ? Icons.sell : Icons.shopping_cart,
                color: isSell
                    ? context.finance.expense
                    : context.finance.income,
                size: 22,
              ),
            ),
            title: Text(
              '${type.name} - $label',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${tx.grams.toStringAsFixed(2)}g x Rp ${nf.format(tx.pricePerGram)}/g - $modeLabel'
              '${tx.note != null ? '\n${tx.note}' : ''}',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Rp ${nf.format(tx.totalValue)}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isSell
                        ? context.finance.expense
                        : context.finance.income,
                    fontSize: 14,
                  ),
                ),
                Text(
                  DateFormat('dd MMM yy', 'id').format(tx.date),
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// --- Helper Widgets ---

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  const _SummaryRow(this.label, this.value, {this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: valueColor ?? Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

class _InfoColumn extends StatelessWidget {
  final String label;
  final String value;
  const _InfoColumn(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.8),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

class _GoldSummaryCard extends StatelessWidget {
  final double totalGrams;
  final double currentValue;
  final double costBasis;
  final double gainLoss;
  final double gainLossPct;

  const _GoldSummaryCard({
    required this.totalGrams,
    required this.currentValue,
    required this.costBasis,
    required this.gainLoss,
    required this.gainLossPct,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Deep amber tones: white text stays readable in light mode, and the
    // card does not glare in dark mode.
    final bg = isDark ? const Color(0xFF33250A) : const Color(0xFFB45309);
    final on = isDark ? const Color(0xFFFDE68A) : Colors.white;
    final up = gainLoss >= 0;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Nilai emas',
                style: tt.labelLarge?.copyWith(
                  color: on.withValues(alpha: 0.85),
                ),
              ),
              const Spacer(),
              if (costBasis > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: on.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        up ? Icons.trending_up : Icons.trending_down,
                        size: 14,
                        color: on,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${up ? '+' : ''}${gainLossPct.toStringAsFixed(1)}%',
                        style: tt.labelSmall?.copyWith(
                          color: on,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: MoneyText(
              currentValue,
              style: tt.headlineLarge?.copyWith(
                color: on,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(
            costBasis > 0
                ? '${totalGrams.toStringAsFixed(2)} g · ${up ? 'Untung' : 'Rugi'} ${formatRupiah(gainLoss.abs())}'
                : '${totalGrams.toStringAsFixed(2)} g',
            style: tt.bodySmall?.copyWith(color: on.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }
}
