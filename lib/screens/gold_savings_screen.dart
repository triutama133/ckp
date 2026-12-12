import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'dart:async';
import 'package:showcaseview/showcaseview.dart';

class GoldSavingsScreen extends HookWidget {
  const GoldSavingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final types = useState<List<GoldType>>([]);
    final holdings = useState<List<GoldHolding>>([]);
    final transactions = useState<List<GoldTransaction>>([]);
    final groups = useState<List<Group>>([]);
    final selectedGroupId = useState<String?>(null);
    final isLoading = useState(true);
    final didInit = useRef(false);
    final selectedTab = useState(0); // 0 = Holdings, 1 = Transactions
    final goldTourStarted = useState(false);
    final goldShowcaseContext = useState<BuildContext?>(null);
    final summaryShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final walletShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final tabShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final actionShowcaseKey = useMemoized(() => GlobalKey(), const []);

    Future<void> loadData() async {
      isLoading.value = true;
      try {
        types.value = await DBService.instance.getGoldTypes(
          groupId: selectedGroupId.value,
        );
        holdings.value = await DBService.instance.getGoldHoldings(
          groupId: selectedGroupId.value,
        );
        transactions.value = await DBService.instance.getGoldTransactions(
          groupId: selectedGroupId.value,
        );
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Gagal memuat data emas: $e',
                  'Failed to load gold data: $e',
                ),
              ),
            ),
          );
        }
      } finally {
        isLoading.value = false;
      }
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
          didInit.value = true;
          await loadData();
        } catch (e) {
          didInit.value = true;
          isLoading.value = false;
        }
      }

      init();
      return null;
    }, const []);

    useEffect(() {
      if (!didInit.value) return null;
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
      final hasFraction =
          type != null &&
          (type.pricePerGram - type.pricePerGram.truncateToDouble()).abs() >
              0.005;
      final nameCtrl = TextEditingController(text: type?.name ?? '');
      final priceCtrl = TextEditingController(
        text: type != null
            ? (hasFraction
                  ? type.pricePerGram.toStringAsFixed(2)
                  : type.pricePerGram.toStringAsFixed(0))
            : '',
      );
      final currencyCode = CurrencyService.instance.code;
      ModalRoute<dynamic>? route;
      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            route ??= ModalRoute.of(ctx);
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                type == null
                    ? tr('Tambah Tipe Emas', 'Add Gold Type')
                    : tr('Edit Tipe Emas', 'Edit Gold Type'),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: tr(
                        'Nama (contoh: Antam, UBS)',
                        'Name (e.g. Antam, PAMP)',
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      prefixIcon: const Icon(Icons.label_outline),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: tr(
                        'Harga jual per gram ($currencyCode)',
                        'Sell price per gram ($currencyCode)',
                      ),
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
                  child: Text(tr('Batal', 'Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr('Simpan', 'Save')),
                ),
              ],
            );
          },
        );
        if (result == true) {
          final name = nameCtrl.text.trim();
          final price = parseFlexibleAmount(priceCtrl.text) ?? 0;
          if (name.isEmpty || price <= 0) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Isi nama dan harga per gram lebih dari 0',
                      'Enter a name and price per gram above 0',
                    ),
                  ),
                ),
              );
            }
            return;
          }

          final typeScope = selectedGroupId.value == null
              ? 'personal'
              : 'group';
          final typeGroupId = selectedGroupId.value;
          final typeId = type?.id ?? uuid.v4();

          if (type == null) {
            await DBService.instance.insertGoldType(
              GoldType(
                id: typeId,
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
                id: typeId,
                name: name,
                pricePerGram: price,
                createdAt: type.createdAt,
                updatedAt: DateTime.now(),
                scope: type.scope,
                groupId: type.groupId,
              ),
            );
          }
          RealtimeSyncService.instance.notifyLocalChange(
            table: 'gold_types',
            id: typeId,
          );
          await loadData();
        }
      } finally {
        disposeAfterRoute(route, [nameCtrl, priceCtrl]);
      }
    }

    // --- Holdings Editor with Purchase Price ---
    Future<void> _showHoldingsEditor({GoldHolding? holding}) async {
      if (types.value.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Tambahkan tipe emas terlebih dahulu',
                'Please add a gold type first',
              ),
            ),
          ),
        );
        return;
      }
      final activeGroupId = holding?.groupId ?? selectedGroupId.value;
      final activeScope = activeGroupId == null ? 'personal' : 'group';
      String selectedTypeId =
          holding != null && types.value.any((t) => t.id == holding.typeId)
          ? holding.typeId
          : types.value.first.id;
      final buyPrice = holding?.purchasePrice;
      final hasBuyFrac =
          buyPrice != null &&
          (buyPrice - buyPrice.truncateToDouble()).abs() > 0.005;
      final gramsCtrl = TextEditingController(
        text: holding != null ? holding.grams.toStringAsFixed(2) : '',
      );
      final purchasePriceCtrl = TextEditingController(
        text: buyPrice != null
            ? (hasBuyFrac
                  ? buyPrice.toStringAsFixed(2)
                  : buyPrice.toStringAsFixed(0))
            : '',
      );
      final currencyCode = CurrencyService.instance.code;
      ModalRoute<dynamic>? route;

      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            route ??= ModalRoute.of(ctx);
            return StatefulBuilder(
              builder: (ctx, setState) {
                final type = types.value.firstWhere(
                  (t) => t.id == selectedTypeId,
                  orElse: () => types.value.first,
                );
                final grams = parseFlexibleAmount(gramsCtrl.text) ?? 0;
                final buyPrice =
                    parseFlexibleAmount(purchasePriceCtrl.text) ?? 0;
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
                    holding == null
                        ? tr('Tambah Holdings', 'Add Holdings')
                        : tr('Edit Holdings', 'Edit Holdings'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SearchableDropdown<String>(
                          initialValue:
                              types.value.any((t) => t.id == selectedTypeId)
                              ? selectedTypeId
                              : types.value.first.id,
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
                            labelText: tr('Tipe Emas', 'Gold Type'),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            prefixIcon: const Icon(Icons.stars),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: gramsCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: tr('Jumlah (gram)', 'Amount (grams)'),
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
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: tr(
                              'Harga beli per gram ($currencyCode)',
                              'Buy price per gram ($currencyCode)',
                            ),
                            helperText: tr(
                              'Harga jual saat ini: ${formatCurrency(type.pricePerGram)}/g',
                              'Current sell price: ${formatCurrency(type.pricePerGram)}/g',
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            prefixIcon: const Icon(
                              Icons.shopping_cart_outlined,
                            ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        if (buyPrice > 0 && grams > 0) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: gainLoss >= 0
                                  ? context.finance.income.withValues(
                                      alpha: 0.14,
                                    )
                                  : context.finance.expense.withValues(
                                      alpha: 0.14,
                                    ),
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
                                  tr('Nilai Beli', 'Cost Basis'),
                                  formatCurrency(costBasis),
                                ),
                                const SizedBox(height: 4),
                                _SummaryRow(
                                  tr('Nilai Jual Saat Ini', 'Current Value'),
                                  formatCurrency(currentValue),
                                ),
                                const Divider(height: 12),
                                _SummaryRow(
                                  gainLoss >= 0
                                      ? tr('Keuntungan', 'Gain')
                                      : tr('Kerugian', 'Loss'),
                                  '${gainLoss >= 0 ? '+' : '-'}${formatCurrency(gainLoss.abs())} (${gainLossPct >= 0 ? '+' : ''}${gainLossPct.toStringAsFixed(1)}%)',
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
                      child: Text(tr('Batal', 'Cancel')),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(tr('Simpan', 'Save')),
                    ),
                  ],
                );
              },
            );
          },
        );

        if (result == true) {
          final grams = parseFlexibleAmount(gramsCtrl.text) ?? 0;
          final purchasePrice =
              parseFlexibleAmount(purchasePriceCtrl.text) ?? 0;
          if (grams <= 0) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Jumlah gram harus lebih dari 0',
                      'Grams must be greater than 0',
                    ),
                  ),
                ),
              );
            }
            return;
          }

          final holdingId = holding?.id ?? uuid.v4();
          if (holding == null) {
            final newHolding = GoldHolding(
              id: holdingId,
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
              id: holdingId,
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
          RealtimeSyncService.instance.notifyLocalChange(
            table: 'gold_holdings',
            id: holdingId,
          );
          await loadData();
        }
      } finally {
        disposeAfterRoute(route, [gramsCtrl, purchasePriceCtrl]);
      }
    }

    // --- Transaction Editor ---
    Future<void> _showTransactionEditor() async {
      if (types.value.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Tambahkan tipe emas dulu', 'Add a gold type first'),
            ),
          ),
        );
        return;
      }
      final activeGroupId = selectedGroupId.value;
      final activeScope = activeGroupId == null ? 'personal' : 'group';
      String selectedTypeId = types.value.first.id;
      String txType = 'buy';
      String mode = 'physical';
      DateTime txDate = DateTime.now();
      final currencyCode = CurrencyService.instance.code;
      final firstPrice = types.value.first.pricePerGram;
      final firstFrac =
          (firstPrice - firstPrice.truncateToDouble()).abs() > 0.005;
      final gramsCtrl = TextEditingController();
      final priceCtrl = TextEditingController(
        text: firstFrac
            ? firstPrice.toStringAsFixed(2)
            : firstPrice.toStringAsFixed(0),
      );
      final noteCtrl = TextEditingController();
      ModalRoute<dynamic>? route;

      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            route ??= ModalRoute.of(ctx);
            return StatefulBuilder(
              builder: (ctx, setState) => AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: Text(tr('Transaksi Emas', 'Gold Transaction')),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SearchableDropdown<String>(
                        initialValue:
                            types.value.any((t) => t.id == selectedTypeId)
                            ? selectedTypeId
                            : types.value.first.id,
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
                            final t = types.value
                                .where((e) => e.id == v)
                                .firstOrNull;
                            if (t != null) {
                              final frac =
                                  (t.pricePerGram -
                                          t.pricePerGram.truncateToDouble())
                                      .abs() >
                                  0.005;
                              priceCtrl.text = frac
                                  ? t.pricePerGram.toStringAsFixed(2)
                                  : t.pricePerGram.toStringAsFixed(0);
                            }
                          });
                        },
                        decoration: InputDecoration(
                          labelText: tr('Tipe Emas', 'Gold Type'),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SearchableDropdown<String>(
                        initialValue: txType,
                        items: [
                          DropdownMenuItem(
                            value: 'buy',
                            child: Text(tr('Beli', 'Buy')),
                          ),
                          DropdownMenuItem(
                            value: 'sell',
                            child: Text(tr('Jual', 'Sell')),
                          ),
                          DropdownMenuItem(
                            value: 'installment',
                            child: Text(tr('Cicilan', 'Installment')),
                          ),
                        ],
                        onChanged: (v) => setState(() => txType = v ?? txType),
                        decoration: InputDecoration(
                          labelText: tr('Jenis Transaksi', 'Transaction Type'),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SearchableDropdown<String>(
                        initialValue: mode,
                        items: [
                          DropdownMenuItem(
                            value: 'physical',
                            child: Text(tr('Fisik', 'Physical')),
                          ),
                          const DropdownMenuItem(
                            value: 'digital',
                            child: Text('Digital'),
                          ),
                          DropdownMenuItem(
                            value: 'installment',
                            child: Text(tr('Cicilan', 'Installment')),
                          ),
                        ],
                        onChanged: (v) => setState(() => mode = v ?? mode),
                        decoration: InputDecoration(
                          labelText: tr('Tipe Pembelian', 'Purchase Mode'),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: gramsCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr('Jumlah (gram)', 'Amount (grams)'),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: priceCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: tr(
                            'Harga per gram ($currencyCode)',
                            'Price per gram ($currencyCode)',
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: noteCtrl,
                        decoration: InputDecoration(
                          labelText: tr(
                            'Catatan (opsional)',
                            'Note (optional)',
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(tr('Tanggal', 'Date')),
                        subtitle: Text(
                          formatLocalizedDate(txDate, 'dd MMM yyyy'),
                        ),
                        trailing: IconButton(
                          icon: const CoinVloIcon(
                            CoinVloIconKind.calendar,
                            inheritColor: true,
                          ),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: txDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now().add(
                                const Duration(days: 3650),
                              ),
                              locale: LocaleService.instance.isIndonesian
                                  ? const Locale('id')
                                  : const Locale('en'),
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
                    child: Text(tr('Batal', 'Cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(tr('Simpan', 'Save')),
                  ),
                ],
              ),
            );
          },
        );

        if (result == true) {
          final grams = parseFlexibleAmount(gramsCtrl.text) ?? 0;
          final price = parseFlexibleAmount(priceCtrl.text) ?? 0;
          if (grams <= 0 || price <= 0) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Jumlah gram dan harga harus lebih dari 0',
                      'Grams and price must be greater than 0',
                    ),
                  ),
                ),
              );
            }
            return;
          }
          final total = grams * price;
          final txId = uuid.v4();
          await DBService.instance.insertGoldTransaction(
            GoldTransaction(
              id: txId,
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
          RealtimeSyncService.instance.notifyLocalChange(
            table: 'gold_transactions',
            id: txId,
          );
          RealtimeSyncService.instance.notifyLocalChange(
            table: 'gold_holdings',
            id: selectedTypeId,
          );
          await loadData();
        }
      } finally {
        disposeAfterRoute(route, [gramsCtrl, priceCtrl, noteCtrl]);
      }
    }

    // --- Delete Holdings ---
    Future<void> _deleteHolding(GoldHolding holding) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Hapus Emas?', 'Delete Holding?')),
          content: Text(
            tr(
              'Apakah Anda yakin ingin menghapus data emas ini?',
              'Are you sure you want to delete this gold holding?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Batal', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: Text(tr('Hapus', 'Delete')),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await DBService.instance.deleteGoldHolding(holding.id);
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'gold_holdings',
          id: holding.id,
          eventType: 'DELETE',
        );
        await loadData();
      }
    }

    Future<void> _deleteTransaction(GoldTransaction tx) async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Hapus Transaksi Emas?', 'Delete Gold Transaction?')),
          content: Text(
            tr(
              'Transaksi akan dihapus (soft-delete) dan saldo gram disesuaikan. Lanjutkan?',
              'This transaction will be removed and your gold holdings adjusted. Continue?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Batal', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              child: Text(tr('Hapus', 'Delete')),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await DBService.instance.deleteGoldTransaction(tx.id);
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'gold_transactions',
          id: tx.id,
          eventType: 'DELETE',
        );
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'gold_holdings',
          id: tx.typeId,
        );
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
        // Remember the tour's context after this frame: changing hook state
        // while building is an error in debug builds and in tests.
        if (goldShowcaseContext.value != showcaseContext) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) goldShowcaseContext.value = showcaseContext;
          });
        }
        String goldScopeLabel() {
          if (selectedGroupId.value == null) return tr('Pribadi', 'Personal');
          for (final g in groups.value) {
            if (g.id == selectedGroupId.value) return g.name;
          }
          return tr('Grup', 'Group');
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
                    leading: const CoinVloIcon(
                      CoinVloIconKind.person,
                      size: 22,
                    ),
                    title: Text(tr('Pribadi', 'Personal')),
                    trailing: selectedGroupId.value == null
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.pop(sheetContext, ''),
                  ),
                  ...groups.value.map(
                    (g) => ListTile(
                      leading: const CoinVloIcon(
                        CoinVloIconKind.group,
                        size: 22,
                      ),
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
                    leading: const CoinVloIcon(CoinVloIconKind.gold, size: 22),
                    title: Text(tr('Tambah emas', 'Add holding')),
                    subtitle: Text(
                      tr('Catat emas yang kamu pegang', 'Record gold you own'),
                    ),
                    onTap: () => Navigator.pop(sheetContext, 'holding'),
                  ),
                  ListTile(
                    leading: const CoinVloIcon(
                      CoinVloIconKind.transfer,
                      size: 22,
                    ),
                    title: Text(tr('Catat transaksi', 'Record transaction')),
                    subtitle: Text(
                      tr(
                        'Beli, jual, atau cicilan emas',
                        'Buy, sell, or gold installment',
                      ),
                    ),
                    onTap: () => Navigator.pop(sheetContext, 'tx'),
                  ),
                  ListTile(
                    leading: const CoinVloIcon(
                      CoinVloIconKind.category,
                      size: 22,
                    ),
                    title: Text(
                      tr('Kelola tipe & harga', 'Manage types & prices'),
                    ),
                    subtitle: Text(
                      tr(
                        'Atur merek dan harga per gram',
                        'Configure brands and price per gram',
                      ),
                    ),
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
          appBar: AppBar(title: Text(tr('Tabungan Emas', 'Gold Savings'))),
          body: Column(
            children: [
              // --- Portfolio Summary Card ---
              Showcase(
                key: summaryShowcaseKey,
                title: tr('Ringkasan Emas', 'Gold Summary'),
                description: tr(
                  'Cek total gram, nilai saat ini, dan profit/loss portofolio emas secara cepat.',
                  'Quickly check total grams, current value, and profit/loss.',
                ),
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
                title: tr('Filter Personal/Grup', 'Personal/Group Filter'),
                description: tr(
                  'Pilih dompet personal atau grup agar data holdings dan transaksi emas tidak tercampur.',
                  'Switch between personal and group gold portfolios.',
                ),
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
                title: tr('Tab Emas', 'Gold Tabs'),
                description: tr(
                  'Pindah antara tab holdings dan riwayat transaksi emas.',
                  'Switch between holdings and gold transaction history.',
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<int>(
                    segments: [
                      ButtonSegment(
                        value: 0,
                        label: Text(tr('Emas Saya', 'Holdings')),
                        icon: const CoinVloIcon(CoinVloIconKind.gold, size: 18),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text(tr('Transaksi', 'Transactions')),
                        icon: const CoinVloIcon(
                          CoinVloIconKind.history,
                          size: 18,
                        ),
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
                          _showHoldingsEditor,
                          _deleteHolding,
                          _showTypeEditor,
                          loadData,
                        )
                      : _buildTransactionsTab(
                          context,
                          transactions.value,
                          types.value,
                          _deleteTransaction,
                        ),
                ),
              ),
            ],
          ),
          floatingActionButton: Showcase(
            key: actionShowcaseKey,
            title: tr('Aksi Cepat Emas', 'Quick Gold Actions'),
            description: tr(
              'Tambah holdings, catat transaksi emas, atau kelola tipe emas dari tombol cepat ini.',
              'Add holdings, record transactions, or manage gold types.',
            ),
            child: FloatingActionButton.extended(
              onPressed: showGoldActions,
              icon: const Icon(Icons.add),
              label: Text(tr('Tambah', 'Add')),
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
          Text(
            tr('Tipe Emas', 'Gold Types'),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (types.isEmpty)
            Text(
              tr('Belum ada tipe emas', 'No gold types yet'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ...types.map(
            (t) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.name),
              subtitle: Text('${formatCurrency(t.pricePerGram)}/g'),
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
                        title: Text(
                          tr('Hapus Tipe Emas?', 'Delete Gold Type?'),
                        ),
                        content: Text(
                          tr(
                            'Hapus tipe emas "${t.name}"? Holdings dengan tipe ini tidak akan dihapus.',
                            'Delete "${t.name}"? Holdings with this type will remain.',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(tr('Batal', 'Cancel')),
                          ),
                          FilledButton(
                            onPressed: () async {
                              Navigator.pop(ctx, true);
                              await DBService.instance.deleteGoldType(t.id);
                              RealtimeSyncService.instance.notifyLocalChange(
                                table: 'gold_types',
                                id: t.id,
                                eventType: 'DELETE',
                              );
                              await onLoadData();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.onError,
                            ),
                            child: Text(tr('Hapus', 'Delete')),
                          ),
                        ],
                      ),
                    );
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        const CoinVloIcon(
                          CoinVloIconKind.manualEdit,
                          size: 20,
                          inheritColor: true,
                        ),
                        const SizedBox(width: 8),
                        Text(tr('Edit', 'Edit')),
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
                        const SizedBox(width: 8),
                        Text(
                          tr('Hapus', 'Delete'),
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
                CoinVloIcon(
                  CoinVloIconKind.gold,
                  size: 60,
                  color: context.finance.gold,
                ),
                const SizedBox(height: 16),
                Text(
                  tr('Belum ada kepemilikan emas', 'No gold holdings yet'),
                  style: TextStyle(
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Tambahkan tipe emas lalu catat emas yang kamu pegang',
                    'Add a gold type and record the gold you hold',
                  ),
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
              name: tr('Lainnya', 'Unknown'),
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
                          child: CoinVloIcon(
                            CoinVloIconKind.gold,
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
                                '${holding.grams.toStringAsFixed(2)} ${tr('gram', 'grams')}',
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
                              formatCurrency(currentValue),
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
                        IconButton(
                          icon: CoinVloIcon(
                            CoinVloIconKind.trash,
                            size: 20,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          tooltip: tr('Hapus', 'Delete'),
                          onPressed: () => onDelete(holding),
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
                                    tr('Harga Beli', 'Buy Price'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    '${formatCurrency(holding.purchasePrice!)}/g',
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
                                    tr('Harga Jual', 'Sell Price'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    '${formatCurrency(type.pricePerGram)}/g',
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
                      Text(
                        gainLoss >= 0
                            ? '${tr('Keuntungan', 'Gain')}: +${formatCurrency(gainLoss.abs())}'
                            : '${tr('Kerugian', 'Loss')}: -${formatCurrency(gainLoss.abs())}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: gainLoss >= 0
                              ? context.finance.income
                              : context.finance.expense,
                        ),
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
    Future<void> Function(GoldTransaction) onDelete,
  ) {
    if (transactions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CoinVloIcon(
              CoinVloIconKind.history,
              size: 60,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            const SizedBox(height: 16),
            Text(
              tr('Belum ada transaksi emas', 'No gold transactions yet'),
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
            ? tr('Jual', 'Sell')
            : tx.txType == 'installment'
            ? tr('Cicilan', 'Installment')
            : tr('Beli', 'Buy');
        final modeLabel = tx.mode == 'digital'
            ? 'Digital'
            : tx.mode == 'installment'
            ? tr('Cicilan', 'Installment')
            : tr('Fisik', 'Physical');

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
              '${tx.grams.toStringAsFixed(2)}g x ${formatCurrency(tx.pricePerGram)}/g - $modeLabel'
              '${tx.note != null ? '\n${tx.note}' : ''}',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatCurrency(tx.totalValue),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isSell
                            ? context.finance.expense
                            : context.finance.income,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      formatLocalizedDate(tx.date, 'dd MMM yy'),
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: CoinVloIcon(
                    CoinVloIconKind.trash,
                    size: 20,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  tooltip: tr('Hapus', 'Delete'),
                  onPressed: () => onDelete(tx),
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
                tr('Nilai emas', 'Gold value'),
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
                      CoinVloIcon(
                        up
                            ? CoinVloIconKind.trendUp
                            : CoinVloIconKind.trendDown,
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
                ? '${totalGrams.toStringAsFixed(2)} g · ${up ? tr('Untung', 'Gain') : tr('Rugi', 'Loss')} ${formatRupiah(gainLoss.abs())}'
                : '${totalGrams.toStringAsFixed(2)} g',
            style: tt.bodySmall?.copyWith(color: on.withValues(alpha: 0.8)),
          ),
        ],
      ),
    );
  }
}
