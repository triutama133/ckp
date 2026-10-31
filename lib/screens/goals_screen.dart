import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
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
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).pop(),
            ),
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
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Showcase(
                      key: filterShowcaseKey,
                      title: 'Filter Target',
                      description:
                          'Atur target berdasarkan Personal atau Grup, dan tampilkan/ sembunyikan target yang sudah selesai.',
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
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
                                    value: selectedGroupId.value,
                                    isExpanded: true,
                                    items: [
                                      const DropdownMenuItem(
                                        value: null,
                                        child: Text('Target Personal'),
                                      ),
                                      ...groups.value.map(
                                        (g) => DropdownMenuItem(
                                          value: g.id,
                                          child: Text('Target Grup: ${g.name}'),
                                        ),
                                      ),
                                    ],
                                    onChanged: (v) => selectedGroupId.value = v,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              icon: Icon(
                                showCompleted.value
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () =>
                                  showCompleted.value = !showCompleted.value,
                              tooltip: showCompleted.value
                                  ? 'Sembunyikan Selesai'
                                  : 'Tampilkan Selesai',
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
                            ? Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.flag,
                                      size: 64,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.outlineVariant,
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'Belum ada target',
                                      style: TextStyle(
                                        fontSize: 18,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Buat target pertama Anda!',
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: loadGoals,
                                child: ListView.builder(
                                  padding: const EdgeInsets.all(16),
                                  itemCount: goals.value.length,
                                  itemBuilder: (context, index) {
                                    final goal = goals.value[index];
                                    final color = Color(
                                      int.parse(
                                            (goal.color ?? '#2196F3').substring(
                                              1,
                                            ),
                                            radix: 16,
                                          ) +
                                          0xFF000000,
                                    );
                                    final progress = goal.progressPercentage;
                                    final isCompleted =
                                        goal.completedAt != null;

                                    String scopeLabel = 'Personal';
                                    if (goal.groupId != null) {
                                      String? groupName;
                                      for (final g in groups.value) {
                                        if (g.id == goal.groupId) {
                                          groupName = g.name;
                                          break;
                                        }
                                      }
                                      scopeLabel =
                                          'Grup${groupName != null ? ': $groupName' : ''}';
                                    }

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 16),
                                      elevation: 2,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: InkWell(
                                        onTap: () =>
                                            _showGoalEditor(goal: goal),
                                        borderRadius: BorderRadius.circular(16),
                                        child: Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    width: 50,
                                                    height: 50,
                                                    decoration: BoxDecoration(
                                                      color: color.withValues(
                                                        alpha: 0.2,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                    ),
                                                    child: Center(
                                                      child: Text(
                                                        goal.icon ?? '🎯',
                                                        style: const TextStyle(
                                                          fontSize: 28,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            Expanded(
                                                              child: Text(
                                                                goal.name,
                                                                style: const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  fontSize: 16,
                                                                ),
                                                              ),
                                                            ),
                                                            if (isCompleted)
                                                              const Icon(
                                                                Icons
                                                                    .check_circle,
                                                                color: Colors
                                                                    .green,
                                                                size: 20,
                                                              ),
                                                          ],
                                                        ),
                                                        Text(
                                                          scopeLabel,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: Colors
                                                                .grey
                                                                .shade500,
                                                          ),
                                                        ),
                                                        if (goal.description !=
                                                            null)
                                                          Text(
                                                            goal.description!,
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              color: Colors
                                                                  .grey
                                                                  .shade600,
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        '${progress.toStringAsFixed(0)}%',
                                                        style: TextStyle(
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 18,
                                                          color: color,
                                                        ),
                                                      ),
                                                      PopupMenuButton<String>(
                                                        onSelected: (value) async {
                                                          if (value == 'edit') {
                                                            _showGoalEditor(
                                                              goal: goal,
                                                            );
                                                          } else if (value ==
                                                              'delete') {
                                                            final confirm = await showDialog<bool>(
                                                              context: context,
                                                              builder: (ctx) => AlertDialog(
                                                                title: const Text(
                                                                  'Hapus Target?',
                                                                ),
                                                                content: Text(
                                                                  'Hapus target "${goal.name}"? Data transaksi tidak akan dihapus.',
                                                                ),
                                                                actions: [
                                                                  TextButton(
                                                                    onPressed: () =>
                                                                        Navigator.pop(
                                                                          ctx,
                                                                          false,
                                                                        ),
                                                                    child:
                                                                        const Text(
                                                                          'Batal',
                                                                        ),
                                                                  ),
                                                                  FilledButton(
                                                                    onPressed: () =>
                                                                        Navigator.pop(
                                                                          ctx,
                                                                          true,
                                                                        ),
                                                                    style: FilledButton.styleFrom(
                                                                      backgroundColor:
                                                                          Colors
                                                                              .red,
                                                                    ),
                                                                    child:
                                                                        const Text(
                                                                          'Hapus',
                                                                        ),
                                                                  ),
                                                                ],
                                                              ),
                                                            );
                                                            if (confirm ==
                                                                true) {
                                                              await DBService
                                                                  .instance
                                                                  .deleteGoal(
                                                                    goal.id,
                                                                  );
                                                              await loadGoals();
                                                              if (context
                                                                  .mounted) {
                                                                ScaffoldMessenger.of(
                                                                  context,
                                                                ).showSnackBar(
                                                                  const SnackBar(
                                                                    content: Text(
                                                                      'Target berhasil dihapus',
                                                                    ),
                                                                  ),
                                                                );
                                                              }
                                                            }
                                                          }
                                                        },
                                                        itemBuilder: (ctx) => [
                                                          const PopupMenuItem(
                                                            value: 'edit',
                                                            child: Row(
                                                              children: [
                                                                Icon(
                                                                  Icons.edit,
                                                                  size: 20,
                                                                ),
                                                                SizedBox(
                                                                  width: 8,
                                                                ),
                                                                Text('Edit'),
                                                              ],
                                                            ),
                                                          ),
                                                          const PopupMenuItem(
                                                            value: 'delete',
                                                            child: Row(
                                                              children: [
                                                                Icon(
                                                                  Icons.delete,
                                                                  size: 20,
                                                                  color: Colors
                                                                      .red,
                                                                ),
                                                                SizedBox(
                                                                  width: 8,
                                                                ),
                                                                Text(
                                                                  'Hapus',
                                                                  style: TextStyle(
                                                                    color: Colors
                                                                        .red,
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 12),
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                child: LinearProgressIndicator(
                                                  value: progress / 100,
                                                  minHeight: 10,
                                                  backgroundColor:
                                                      Theme.of(context)
                                                          .colorScheme
                                                          .surfaceContainerHighest,
                                                  valueColor:
                                                      AlwaysStoppedAnimation<
                                                        Color
                                                      >(color),
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Text(
                                                    'Rp ${nf.format(goal.currentAmount)}',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: color,
                                                    ),
                                                  ),
                                                  Text(
                                                    'Target: Rp ${nf.format(goal.targetAmount)}',
                                                    style: TextStyle(
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              if (goal.targetDate != null)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        top: 4,
                                                      ),
                                                  child: Text(
                                                    'Target: ${DateFormat('dd MMM yyyy').format(goal.targetDate!)}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                              if (!isCompleted) ...[
                                                const SizedBox(height: 12),
                                                SizedBox(
                                                  width: double.infinity,
                                                  child: ElevatedButton.icon(
                                                    onPressed: () =>
                                                        _contributeToGoal(goal),
                                                    icon: const Icon(
                                                      Icons.add,
                                                      size: 18,
                                                    ),
                                                    label: const Text('Setor'),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: color,
                                                      foregroundColor:
                                                          Colors.white,
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              8,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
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
