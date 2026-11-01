import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:intl/intl.dart';
import 'package:showcaseview/showcaseview.dart';

class GoalsScreen extends HookWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final nf = NumberFormat('#,##0', 'id');
    final goals = useState<List<Goal>>([]);
    final groups = useState<List<Group>>([]);
    final accounts = useState<List<Account>>([]);
    final selectedGroupId = useState<String?>(null);
    final isLoading = useState(true);
    final showCompleted = useState(false);
    final goalsTourStarted = useState(false);
    final goalsShowcaseContext = useState<BuildContext?>(null);
    final filterShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final listShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final addShowcaseKey = useMemoized(() => GlobalKey(), const []);

    Future<void> loadGoals() async {
      isLoading.value = true;
      try {
        final data = await DBService.instance.getGoals(
          activeOnly: !showCompleted.value,
          groupId: selectedGroupId.value,
        );

        // Auto-create Dana Darurat goal if not exists
        if (selectedGroupId.value == null || selectedGroupId.value is String) {
          final targetGroupId =
              selectedGroupId.value; // null = personal, String = group
          final danaDaruratExists = data.any(
            (g) => g.name.toLowerCase().contains('dana darurat'),
          );
          if (!danaDaruratExists) {
            final now = DateTime.now();
            double totalIncome = 0;
            int count = 0;
            for (int i = 1; i <= 3; i++) {
              try {
                final mStart = DateTime(now.year, now.month - i, 1);
                final mEnd = DateTime(
                  now.year,
                  now.month - i + 1,
                  1,
                ).subtract(const Duration(milliseconds: 1));
                final totals = await DBService.instance.getTotalsBetween(
                  mStart,
                  mEnd,
                  groupId: targetGroupId,
                );
                totalIncome += (totals['income'] as num).toDouble();
                count++;
              } catch (_) {}
            }
            final avgMonthly = count > 0 ? totalIncome / count : 0.0;
            // Default 18jt jika belum ada data pemasukan
            final target = avgMonthly * 6 > 0 ? avgMonthly * 6 : 18000000.0;
            await DBService.instance.insertGoal(
              Goal(
                id: uuid.v4(),
                name: 'Dana Darurat',
                description: 'Target 6x rata-rata pendapatan bulanan',
                targetAmount: target,
                icon: '🛡️',
                color: '#F44336',
                createdAt: DateTime.now(),
                scope: targetGroupId == null ? 'personal' : 'group',
                groupId: targetGroupId,
              ),
            );
            // Reload setelah membuat goal
            final updated = await DBService.instance.getGoals(
              activeOnly: !showCompleted.value,
              groupId: targetGroupId,
            );
            goals.value = updated;
            isLoading.value = false;
            return;
          }
        }

        goals.value = data;
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Gagal memuat target: $e')));
        }
      }
      isLoading.value = false;
    }

    Future<void> loadGroupsAndAccounts() async {
      try {
        final gs = await DBService.instance.getGroups();
        groups.value = gs;
        if (selectedGroupId.value != null &&
            !gs.any((g) => g.id == selectedGroupId.value)) {
          selectedGroupId.value = null;
        }
        final accts = await DBService.instance.getAccounts();
        accounts.value = accts;
      } catch (_) {}
    }

    useEffect(() {
      loadGoals();
      unawaited(loadGroupsAndAccounts());
      return null;
    }, [showCompleted.value, selectedGroupId.value]);

    // CRITICAL: Auto-reload when tab becomes visible after manual transaction
    useEffect(() {
      void checkAndReload() async {
        await Future.delayed(const Duration(milliseconds: 100));
        if (context.mounted) {
          await loadGoals();
        }
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        checkAndReload();
      });

      return null;
    }, []); // Empty deps = run every time widget rebuilds

    // Realtime: reload when goals/transactions change from other members
    useEffect(() {
      final sub = RealtimeSyncService.instance.onChange.listen((event) {
        if (event.table == 'groups' || event.table == 'group_members') {
          loadGroupsAndAccounts();
          loadGoals();
          return;
        }
        if (['goals', 'transactions', 'accounts'].contains(event.table)) {
          loadGoals();
        }
      });
      return sub.cancel;
    }, const []);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(() async {
          if (goalsTourStarted.value) return;
          if (isLoading.value) return;
          final appTourDone = await TutorialService.instance
              .hasCompletedInteractiveAppTour();
          if (!appTourDone) return;
          final completed = await TutorialService.instance
              .hasCompletedGoalsTutorial();
          if (completed) return;
          final showcaseCtx = goalsShowcaseContext.value;
          if (showcaseCtx == null || !context.mounted) return;
          goalsTourStarted.value = true;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!context.mounted) return;
          ShowCaseWidget.of(
            showcaseCtx,
          ).startShowCase([filterShowcaseKey, listShowcaseKey, addShowcaseKey]);
        }());
      });
      return null;
    }, [isLoading.value, goalsShowcaseContext.value]);

    Future<void> _showGoalEditor({Goal? goal}) async {
      final nameCtrl = TextEditingController(text: goal?.name ?? '');
      final descCtrl = TextEditingController(text: goal?.description ?? '');
      final targetCtrl = TextEditingController(
        text: goal != null ? goal.targetAmount.toStringAsFixed(0) : '',
      );

      String selectedIcon = goal?.icon ?? '🎯';
      String selectedColor = goal?.color ?? '#2196F3';
      DateTime? targetDate = goal?.targetDate;
      String? goalGroupId = goal?.groupId ?? selectedGroupId.value;
      String? selectedAccountId = goal?.accountId;

      final icons = [
        '🎯',
        '🕌',
        '✈️',
        '🏠',
        '🚗',
        '🎓',
        '💍',
        '🏥',
        '💰',
        '🌟',
      ];
      final colors = [
        '#2196F3',
        '#4CAF50',
        '#FF9800',
        '#9C27B0',
        '#F44336',
        '#00BCD4',
        '#FFC107',
        '#E91E63',
      ];

      final result = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(goal == null ? 'Buat Target Baru' : 'Edit Target'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Target',
                      hintText: 'mis: Haji, Rumah, Mobil',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Deskripsi (opsional)',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: targetCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Target Jumlah (Rp)',
                      border: OutlineInputBorder(),
                      prefixText: 'Rp ',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  if (groups.value.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'Target Untuk',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String?>(
                          value: goalGroupId,
                          isExpanded: true,
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('Personal'),
                            ),
                            ...groups.value.map(
                              (g) => DropdownMenuItem(
                                value: g.id,
                                child: Text('Grup: ${g.name}'),
                              ),
                            ),
                          ],
                          onChanged: (value) => setState(() {
                            goalGroupId = value;
                            // Reset selectedAccountId jika tidak sesuai scope baru
                            if (selectedAccountId != null) {
                              final selectedAccount = accounts.value.firstWhere(
                                (a) => a.id == selectedAccountId,
                                orElse: () => accounts.value.first,
                              );
                              if (value == null &&
                                  selectedAccount.scope != 'personal') {
                                selectedAccountId = null;
                              } else if (value != null &&
                                  selectedAccount.groupId != value) {
                                selectedAccountId = null;
                              }
                            }
                          }),
                        ),
                      ),
                    ),
                  ],
                  Builder(
                    builder: (context) {
                      // Filter accounts based on goal scope
                      final filteredAccounts = accounts.value.where((acct) {
                        if (goalGroupId == null) {
                          // Personal goal → only personal accounts
                          return acct.scope == 'personal' ||
                              acct.groupId == null;
                        } else {
                          // Group goal → only accounts from that group
                          return acct.scope == 'group' &&
                              acct.groupId == goalGroupId;
                        }
                      }).toList();

                      if (filteredAccounts.isEmpty)
                        return const SizedBox.shrink();

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 16),
                          const Text(
                            'Hubungkan ke Akun (Opsional)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String?>(
                                value: selectedAccountId,
                                isExpanded: true,
                                hint: const Text('Pilih akun untuk ditautkan'),
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('Tidak ada (Hanya catat saja)'),
                                  ),
                                  ...filteredAccounts.map(
                                    (acct) => DropdownMenuItem(
                                      value: acct.id,
                                      child: Row(
                                        children: [
                                          Text(acct.icon ?? '💰'),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  acct.name,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                Text(
                                                  '(Rp ${nf.format(acct.balance)})',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (value) =>
                                    setState(() => selectedAccountId = value),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Pilih Icon:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: icons.map((icon) {
                      final isSelected = icon == selectedIcon;
                      return GestureDetector(
                        onTap: () => setState(() => selectedIcon = icon),
                        child: Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Colors.blue.withValues(alpha: 0.14)
                                : Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                            border: isSelected
                                ? Border.all(color: Colors.blue, width: 2)
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              icon,
                              style: const TextStyle(fontSize: 24),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Pilih Warna:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: colors.map((colorHex) {
                      final color = Color(
                        int.parse(colorHex.substring(1), radix: 16) +
                            0xFF000000,
                      );
                      final isSelected = colorHex == selectedColor;
                      return GestureDetector(
                        onTap: () => setState(() => selectedColor = colorHex),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: isSelected
                                ? Border.all(color: Colors.black, width: 3)
                                : null,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Target Tanggal (opsional)'),
                    subtitle: Text(
                      targetDate != null
                          ? DateFormat('dd MMM yyyy').format(targetDate!)
                          : 'Belum diset',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.calendar_today),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate:
                              targetDate ??
                              DateTime.now().add(const Duration(days: 365)),
                          firstDate: DateTime.now(),
                          lastDate: DateTime.now().add(
                            const Duration(days: 3650),
                          ),
                          locale: const Locale('id'),
                          builder: (ctx, child) {
                            return Theme(
                              data: Theme.of(ctx).copyWith(
                                datePickerTheme: const DatePickerThemeData(
                                  headerHelpStyle: TextStyle(fontSize: 12),
                                ),
                              ),
                              child: child!,
                            );
                          },
                        );
                        if (picked != null) {
                          setState(() => targetDate = picked);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      );

      if (result == true) {
        final name = nameCtrl.text.trim();
        final target =
            double.tryParse(targetCtrl.text.replaceAll(',', '')) ?? 0;

        if (name.isEmpty || target <= 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Nama dan target harus diisi!')),
          );
          return;
        }

        final newGoal = Goal(
          id: goal?.id ?? uuid.v4(),
          name: name,
          description: descCtrl.text.trim().isEmpty
              ? null
              : descCtrl.text.trim(),
          targetAmount: target,
          currentAmount: goal?.currentAmount ?? 0,
          targetDate: targetDate,
          icon: selectedIcon,
          color: selectedColor,
          createdAt: goal?.createdAt ?? DateTime.now(),
          isActive: goal?.isActive ?? true,
          scope: goalGroupId == null ? 'personal' : 'group',
          groupId: goalGroupId,
          accountId: selectedAccountId,
        );

        if (goal == null) {
          await DBService.instance.insertGoal(newGoal);
        } else {
          await DBService.instance.updateGoal(newGoal);
        }

        await loadGoals();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              goal == null
                  ? 'Target berhasil dibuat!'
                  : 'Target berhasil diupdate!',
            ),
          ),
        );
      }
    }

    Future<void> _contributeToGoal(Goal goal) async {
      final amountCtrl = TextEditingController();

      final result = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Setor ke ${goal.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Sisa: Rp ${nf.format(goal.targetAmount - goal.currentAmount)}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: amountCtrl,
                decoration: const InputDecoration(
                  labelText: 'Jumlah Setor',
                  border: OutlineInputBorder(),
                  prefixText: 'Rp ',
                ),
                keyboardType: TextInputType.number,
                autofocus: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Setor'),
            ),
          ],
        ),
      );

      if (result == true) {
        final amount =
            double.tryParse(amountCtrl.text.replaceAll(',', '')) ?? 0;
        if (amount <= 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Jumlah harus lebih dari 0!')),
          );
          return;
        }

        // Create transaction record for dashboard
        final tx = TransactionModel(
          id: 'tx_${uuid.v4()}',
          amount: amount,
          currency: 'IDR',
          date: DateTime.now(),
          createdAt: DateTime.now(),
          isIncome: true, // Deposit to goal
          type: 'income',
          category: 'Tabungan',
          description: 'Setor ke ${goal.name}',
          accountId:
              null, // Don't set accountId - updateGoalProgress will handle sync
          goalId: goal.id,
          scope: goal.scope ?? 'personal',
          groupId: goal.groupId,
        );
        await DBService.instance.insertTransaction(tx);

        // Note: AutoSync might fail if account/goal not yet synced, wrap in try-catch
        try {
          await AutoSyncService.instance.syncTransaction(tx);
        } catch (_) {
          // Ignore sync errors for goal deposits
        }

        await DBService.instance.updateGoalProgress(goal.id, amount);
        await loadGoals();

        final newAmount = goal.currentAmount + amount;
        if (newAmount >= goal.targetAmount) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '🎉 Selamat! Target "${goal.name}" telah tercapai!',
              ),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 3),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Setoran berhasil dicatat!')),
          );
        }
      }
    }

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markGoalsTutorialCompleted();
      },
      builder: (showcaseContext) {
        goalsShowcaseContext.value = showcaseContext;
        String goalScopeLabel() {
          if (selectedGroupId.value == null) return 'Target personal';
          for (final g in groups.value) {
            if (g.id == selectedGroupId.value) return 'Grup: ${g.name}';
          }
          return 'Target grup';
        }

        Future<void> pickGoalScope() async {
          final picked = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('Target personal'),
                    trailing: selectedGroupId.value == null
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.pop(sheetContext, ''),
                  ),
                  ...groups.value.map(
                    (g) => ListTile(
                      leading: const Icon(Icons.groups_outlined),
                      title: Text('Grup: ${g.name}'),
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
          if (picked != null)
            selectedGroupId.value = picked.isEmpty ? null : picked;
        }

        Future<void> confirmDeleteGoal(Goal goal) async {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Hapus target?'),
              content: Text(
                'Hapus target "${goal.name}"? Data transaksi tidak akan dihapus.',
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
          if (confirm == true) {
            await DBService.instance.deleteGoal(goal.id);
            await loadGoals();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Target berhasil dihapus')),
              );
            }
          }
        }

        Future<void> showGoalOptions(Goal goal) async {
          final choice = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Text('Edit'),
                    onTap: () => Navigator.pop(sheetContext, 'edit'),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      color: Theme.of(sheetContext).colorScheme.error,
                    ),
                    title: Text(
                      'Hapus',
                      style: TextStyle(
                        color: Theme.of(sheetContext).colorScheme.error,
                      ),
                    ),
                    onTap: () => Navigator.pop(sheetContext, 'delete'),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
          if (choice == 'edit') {
            _showGoalEditor(goal: goal);
          } else if (choice == 'delete') {
            await confirmDeleteGoal(goal);
          }
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Target Keuangan'),
            actions: [
              HintIcon(
                title: 'Tentang Target Keuangan',
                message:
                    'Buat target tabungan untuk tujuan tertentu seperti Haji, Umroh, Rumah, '
                    'Kendaraan, Pendidikan, atau investasi lainnya. Track progress dengan grafik visual. '
                    'Set jumlah target dan tanggal target, lalu setor secara berkala untuk mencapai goal Anda.',
              ),
            ],
          ),
          body: isLoading.value
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  physics: const NeverScrollableScrollPhysics(),
                  children: const [
                    Skeleton(height: 44, radius: 12),
                    SizedBox(height: 16),
                    Skeleton(height: 150),
                    SizedBox(height: 12),
                    Skeleton(height: 150),
                  ],
                )
              : Column(
                  children: [
                    Showcase(
                      key: filterShowcaseKey,
                      title: 'Filter Target',
                      description:
                          'Atur target berdasarkan Personal atau Grup, dan tampilkan/ sembunyikan target yang sudah selesai.',
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: _GoalScopePill(
                                icon: selectedGroupId.value == null
                                    ? Icons.person_outline
                                    : Icons.groups_outlined,
                                label: goalScopeLabel(),
                                onTap: groups.value.isEmpty
                                    ? null
                                    : pickGoalScope,
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilterChip(
                              label: const Text('Selesai'),
                              selected: showCompleted.value,
                              onSelected: (v) => showCompleted.value = v,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Showcase(
                        key: listShowcaseKey,
                        title: 'Daftar Target',
                        description:
                            'Pantau progres target, setor dana, edit detail target, atau hapus target yang tidak dipakai.',
                        child: goals.value.isEmpty
                            ? EmptyState(
                                icon: Icons.flag_outlined,
                                title: 'Belum ada target',
                                message:
                                    'Buat target seperti dana darurat, liburan, atau Haji, lalu setor sedikit demi sedikit.',
                                actionLabel: 'Buat target',
                                onAction: () => _showGoalEditor(),
                              )
                            : RefreshIndicator(
                                onRefresh: loadGoals,
                                child: ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    4,
                                    16,
                                    96,
                                  ),
                                  itemCount: goals.value.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (context, index) {
                                    final goal = goals.value[index];
                                    String scope = 'Personal';
                                    if (goal.groupId != null) {
                                      scope = 'Grup';
                                      for (final g in groups.value) {
                                        if (g.id == goal.groupId) {
                                          scope = g.name;
                                          break;
                                        }
                                      }
                                    }
                                    return _GoalCard(
                                      goal: goal,
                                      scopeLabel: scope,
                                      onTap: () => _showGoalEditor(goal: goal),
                                      onContribute: () =>
                                          _contributeToGoal(goal),
                                      onMore: () => showGoalOptions(goal),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
          floatingActionButton: Showcase(
            key: addShowcaseKey,
            title: 'Buat Target Baru',
            description:
                'Tambahkan target dengan nominal, tanggal, icon, warna, dan relasi akun bila diperlukan.',
            child: FloatingActionButton.extended(
              onPressed: () => _showGoalEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Buat Target'),
            ),
          ),
        );
      },
    );
  }
}

class _GoalScopePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _GoalScopePill({required this.icon, required this.label, this.onTap});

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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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

class _GoalCard extends StatelessWidget {
  final Goal goal;
  final String scopeLabel;
  final VoidCallback onTap;
  final VoidCallback onContribute;
  final VoidCallback onMore;

  const _GoalCard({
    required this.goal,
    required this.scopeLabel,
    required this.onTap,
    required this.onContribute,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final color = colorFromHex(goal.color, f.saving);
    final progress = goal.progressPercentage.clamp(0, 100).toDouble();
    final done = goal.completedAt != null;
    final meta = [
      scopeLabel,
      if (goal.targetDate != null)
        DateFormat('d MMM yyyy', 'id').format(goal.targetDate!),
    ].join(' · ');

    return AppCard(
      onTap: onTap,
      onLongPress: onMore,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  goal.icon ?? '🎯',
                  style: const TextStyle(fontSize: 22),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            goal.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (done) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.check_circle, size: 18, color: f.income),
                        ],
                      ],
                    ),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(
                '${progress.toStringAsFixed(0)}%',
                style: tt.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Opsi',
                icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
                onPressed: onMore,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress / 100,
              minHeight: 8,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: formatRupiah(goal.currentAmount),
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: '  dari ${formatRupiah(goal.targetAmount)}',
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                  style: tt.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!done)
                FilledButton.tonalIcon(
                  onPressed: onContribute,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Setor'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
