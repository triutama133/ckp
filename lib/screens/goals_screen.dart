import 'dart:async';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/goal_deposit.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:catatan_keuangan_pintar/widgets/space_switcher.dart';
import 'package:intl/intl.dart';
import 'package:showcaseview/showcaseview.dart';

class GoalsScreen extends HookWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final goals = useState<List<Goal>>([]);
    final groups = useState<List<Group>>([]);
    final accounts = useState<List<Account>>([]);
    final selectedGroupId = useState<String?>(
      ActiveSpace.instance.groupId.value,
    );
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
        final scopeStr = selectedGroupId.value == null ? 'personal' : 'group';
        final data = await DBService.instance.getGoals(
          activeOnly: !showCompleted.value,
          groupId: selectedGroupId.value,
          scope: scopeStr,
        );

        // Auto-create emergency fund goal if none exists (check completed goals too).
        final targetGroupId = selectedGroupId.value;
        final allGoalsForSpace = showCompleted.value
            ? data
            : await DBService.instance.getGoals(
                activeOnly: false,
                groupId: targetGroupId,
                scope: scopeStr,
              );
        final emergencyExists = allGoalsForSpace.any(
          (g) =>
              g.name.toLowerCase().contains('dana darurat') ||
              g.name.toLowerCase().contains('emergency fund'),
        );
        if (!emergencyExists) {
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
          final target = avgMonthly * 6 > 0
              ? avgMonthly * 6
              : CurrencyService.instance.spec.value.starterEmergencyTarget;
          await DBService.instance.insertGoalIfNameMissing(
            Goal(
              id: uuid.v4(),
              name: tr('Dana Darurat', 'Emergency Fund'),
              description: tr(
                'Target 6x rata-rata pendapatan bulanan',
                'Target 6x average monthly income',
              ),
              targetAmount: target,
              icon: '🛡️',
              color: '#F44336',
              createdAt: DateTime.now(),
              scope: scopeStr,
              groupId: targetGroupId,
            ),
          );
          final updated = await DBService.instance.getGoals(
            activeOnly: !showCompleted.value,
            groupId: targetGroupId,
            scope: scopeStr,
          );
          goals.value = updated;
          isLoading.value = false;
          return;
        }

        goals.value = data;
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Gagal memuat target: $e', 'Failed to load goals: $e'),
              ),
            ),
          );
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
          await ActiveSpace.instance.select(null);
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

    // Follow the shared "Dicatat ke" choice made on any tab.
    useEffect(() {
      void follow() {
        selectedGroupId.value = ActiveSpace.instance.groupId.value;
      }

      ActiveSpace.instance.groupId.addListener(follow);
      return () => ActiveSpace.instance.groupId.removeListener(follow);
    }, const []);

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
      final hasFraction =
          goal != null &&
          (goal.targetAmount - goal.targetAmount.truncateToDouble()).abs() >
              0.005;
      final nameCtrl = TextEditingController(text: goal?.name ?? '');
      final descCtrl = TextEditingController(text: goal?.description ?? '');
      final targetCtrl = TextEditingController(
        text: goal != null
            ? (hasFraction
                  ? goal.targetAmount.toStringAsFixed(2)
                  : goal.targetAmount.toStringAsFixed(0))
            : '',
      );

      String selectedIcon = goal?.icon ?? '🎯';
      String selectedColor = goal?.color ?? '#2196F3';
      DateTime? targetDate = goal?.targetDate;
      String? goalGroupId = goal?.groupId ?? selectedGroupId.value;
      String? selectedAccountId = goal?.accountId;
      final currencyCode = CurrencyService.instance.code;
      final currencyPrefix = CurrencyService.instance.spec.value.symbol;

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

      ModalRoute<dynamic>? route;
      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (context) {
            route ??= ModalRoute.of(context);
            return StatefulBuilder(
              builder: (context, setState) {
                final cs = Theme.of(context).colorScheme;
                final validGoalGroupId =
                    goalGroupId == null ||
                        groups.value.any((g) => g.id == goalGroupId)
                    ? goalGroupId
                    : null;
                return AlertDialog(
                  title: Text(
                    goal == null
                        ? tr('Buat Target Baru', 'Create New Goal')
                        : tr('Edit Target', 'Edit Goal'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: nameCtrl,
                          decoration: InputDecoration(
                            labelText: tr('Nama Target', 'Goal Name'),
                            hintText: tr(
                              'mis: Haji, Rumah, Mobil',
                              'e.g. Vacation, Home, Car',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: descCtrl,
                          decoration: InputDecoration(
                            labelText: tr(
                              'Deskripsi (opsional)',
                              'Description (optional)',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                          maxLines: 2,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: targetCtrl,
                          decoration: InputDecoration(
                            labelText: tr(
                              'Target Jumlah ($currencyCode)',
                              'Target Amount ($currencyCode)',
                            ),
                            border: const OutlineInputBorder(),
                            prefixText: currencyPrefix,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                        if (groups.value.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            tr('Target Untuk', 'Goal Space'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: cs.outlineVariant),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: SearchableDropdown<String?>(
                                value: validGoalGroupId,
                                isExpanded: true,
                                items: [
                                  DropdownMenuItem(
                                    value: null,
                                    child: Text(tr('Pribadi', 'Personal')),
                                  ),
                                  ...groups.value.map(
                                    (g) => DropdownMenuItem(
                                      value: g.id,
                                      child: Text(
                                        '${tr('Grup', 'Group')}: ${g.name}',
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (value) => setState(() {
                                  goalGroupId = value;
                                  if (selectedAccountId != null) {
                                    final selectedAccount = accounts.value
                                        .where((a) => a.id == selectedAccountId)
                                        .firstOrNull;
                                    if (selectedAccount == null ||
                                        (value == null &&
                                            selectedAccount.scope !=
                                                'personal') ||
                                        (value != null &&
                                            selectedAccount.groupId != value)) {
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
                            final filteredAccounts = accounts.value.where((
                              acct,
                            ) {
                              if (goalGroupId == null) {
                                return acct.scope == 'personal' ||
                                    acct.groupId == null;
                              } else {
                                return acct.scope == 'group' &&
                                    acct.groupId == goalGroupId;
                              }
                            }).toList();

                            if (filteredAccounts.isEmpty) {
                              return const SizedBox.shrink();
                            }

                            final validAccountId =
                                selectedAccountId != null &&
                                    filteredAccounts.any(
                                      (a) => a.id == selectedAccountId,
                                    )
                                ? selectedAccountId
                                : null;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 16),
                                Text(
                                  tr(
                                    'Hubungkan ke Akun (Opsional)',
                                    'Link to Account (Optional)',
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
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
                                      color: cs.outlineVariant,
                                    ),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: SearchableDropdown<String?>(
                                      value: validAccountId,
                                      isExpanded: true,
                                      hint: Text(
                                        tr(
                                          'Pilih akun untuk ditautkan',
                                          'Select account to link',
                                        ),
                                      ),
                                      items: [
                                        DropdownMenuItem(
                                          value: null,
                                          child: Text(
                                            tr(
                                              'Tidak ada (Hanya catat saja)',
                                              'None (Track progress only)',
                                            ),
                                          ),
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
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        acct.name,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      Text(
                                                        '(${formatCurrency(acct.balance)})',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          color: cs
                                                              .onSurfaceVariant,
                                                        ),
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged: (value) => setState(
                                        () => selectedAccountId = value,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr('Pilih Icon:', 'Choose Icon:'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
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
                                      ? cs.primary.withValues(alpha: 0.14)
                                      : cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                  border: isSelected
                                      ? Border.all(color: cs.primary, width: 2)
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
                        Text(
                          tr('Pilih Warna:', 'Choose Color:'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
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
                              onTap: () =>
                                  setState(() => selectedColor = colorHex),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                  border: isSelected
                                      ? Border.all(
                                          color: cs.onSurface,
                                          width: 3,
                                        )
                                      : null,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tr(
                              'Target Tanggal (opsional)',
                              'Target Date (optional)',
                            ),
                          ),
                          subtitle: Text(
                            targetDate != null
                                ? formatLocalizedDate(
                                    targetDate!,
                                    'dd MMM yyyy',
                                  )
                                : tr('Belum diset', 'Not set'),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.calendar_today),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate:
                                    targetDate ??
                                    DateTime.now().add(
                                      const Duration(days: 365),
                                    ),
                                firstDate: DateTime.now(),
                                lastDate: DateTime.now().add(
                                  const Duration(days: 3650),
                                ),
                                locale: LocaleService.instance.isIndonesian
                                    ? const Locale('id')
                                    : const Locale('en'),
                                builder: (ctx, child) {
                                  return Theme(
                                    data: Theme.of(ctx).copyWith(
                                      datePickerTheme:
                                          const DatePickerThemeData(
                                            headerHelpStyle: TextStyle(
                                              fontSize: 12,
                                            ),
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
                      child: Text(tr('Batal', 'Cancel')),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(tr('Simpan', 'Save')),
                    ),
                  ],
                );
              },
            );
          },
        );

        if (result == true && context.mounted) {
          final name = nameCtrl.text.trim();
          final target = parseFlexibleAmount(targetCtrl.text) ?? 0;

          if (name.isEmpty || target <= 0) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Nama dan target harus diisi!',
                    'Name and target amount are required!',
                  ),
                ),
              ),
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

          if (goalGroupId != selectedGroupId.value) {
            selectedGroupId.value = goalGroupId;
            await ActiveSpace.instance.select(goalGroupId);
          }
          await loadGoals();
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                goal == null
                    ? tr('Target berhasil dibuat!', 'Goal created!')
                    : tr('Target berhasil diupdate!', 'Goal updated!'),
              ),
            ),
          );
        }
      } finally {
        disposeAfterRoute(route, [nameCtrl, descCtrl, targetCtrl]);
      }
    }

    Future<void> _contributeToGoal(Goal goal) async {
      final all = await DBService.instance.getAccounts();
      final sources = GoalDeposit.sourceAccountsFor(goal, all);
      if (!context.mounted) return;
      final amountCtrl = TextEditingController();
      final partCtrls = <String, TextEditingController>{
        for (final a in sources) a.id: TextEditingController(),
      };
      final currencyPrefix = CurrencyService.instance.spec.value.symbol;
      ModalRoute<dynamic>? route;

      // Most money in an account first: that is the likeliest source.
      final ordered = [...sources]
        ..sort((a, b) => b.balance.compareTo(a.balance));
      String? pickedId = ordered.isEmpty ? null : ordered.first.id;

      try {
        final parts = await showDialog<List<DepositPart>>(
          context: context,
          builder: (context) {
            route ??= ModalRoute.of(context);
            var split = false;
            String? error;
            return StatefulBuilder(
              builder: (context, setLocal) {
                final cs = Theme.of(context).colorScheme;
                double splitTotal() => partCtrls.values.fold(
                  0.0,
                  (sum, c) => sum + (parseFlexibleAmount(c.text) ?? 0),
                );

                Account? byId(String? id) =>
                    ordered.where((a) => a.id == id).firstOrNull;

                void submit() {
                  if (!split) {
                    final amount = parseFlexibleAmount(amountCtrl.text) ?? 0;
                    if (amount <= 0) {
                      setLocal(
                        () => error = tr(
                          'Jumlah harus lebih dari 0!',
                          'Amount must be greater than 0!',
                        ),
                      );
                      return;
                    }
                    final account = byId(pickedId);
                    Navigator.pop(
                      context,
                      account == null
                          ? const []
                          : [DepositPart(account, amount)],
                    );
                    // With no account at all the caller records plain income.
                    return;
                  }
                  final chosen = <DepositPart>[
                    for (final a in ordered)
                      if ((parseFlexibleAmount(partCtrls[a.id]!.text) ?? 0) > 0)
                        DepositPart(
                          a,
                          parseFlexibleAmount(partCtrls[a.id]!.text)!,
                        ),
                  ];
                  if (chosen.isEmpty) {
                    setLocal(
                      () => error = tr(
                        'Isi jumlah di minimal satu akun.',
                        'Enter an amount for at least one account.',
                      ),
                    );
                    return;
                  }
                  Navigator.pop(context, chosen);
                }

                final single = byId(pickedId);
                final singleAmount = parseFlexibleAmount(amountCtrl.text) ?? 0;
                final short =
                    !split &&
                    single != null &&
                    single.type != 'credit_card' &&
                    singleAmount > single.balance;

                return AlertDialog(
                  title: Text(
                    tr('Setor ke ${goal.name}', 'Contribute to ${goal.name}'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${tr('Sisa', 'Remaining')}: ${formatCurrency(goal.targetAmount - goal.currentAmount)}',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 16),
                        if (!split)
                          TextField(
                            controller: amountCtrl,
                            decoration: InputDecoration(
                              labelText: tr(
                                'Jumlah Setor',
                                'Contribution Amount',
                              ),
                              border: const OutlineInputBorder(),
                              prefixText: currencyPrefix,
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            autofocus: true,
                            onChanged: (_) => setLocal(() => error = null),
                          ),
                        if (ordered.isEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            tr(
                              'Belum ada akun, jadi setoran dicatat tanpa akun. Buat akun agar saldo ikut berkurang.',
                              'No account yet, so the deposit is recorded without one. Add an account so its balance goes down.',
                            ),
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ] else if (!split) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: pickedId,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: tr('Diambil dari akun', 'Taken from'),
                              border: const OutlineInputBorder(),
                            ),
                            items: [
                              for (final a in ordered)
                                DropdownMenuItem(
                                  value: a.id,
                                  child: Text(
                                    '${a.name} · ${formatCurrency(a.balance)}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) => setLocal(() => pickedId = v),
                          ),
                          if (short)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                single.balance > 0
                                    ? tr(
                                        'Saldo ${single.name} hanya ${formatCurrency(single.balance)}.',
                                        '${single.name} only has ${formatCurrency(single.balance)}.',
                                      )
                                    : tr(
                                        'Saldo ${single.name} sudah tidak cukup.',
                                        '${single.name} has no balance left.',
                                      ),
                                style: TextStyle(color: cs.error, fontSize: 12),
                              ),
                            ),
                          if (ordered.length > 1)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => setLocal(() {
                                  split = true;
                                  error = null;
                                  final total = amountCtrl.text.trim().isEmpty
                                      ? 0.0
                                      : (parseFlexibleAmount(amountCtrl.text) ??
                                            0);
                                  for (final p in GoalDeposit.suggestSplit(
                                    total,
                                    ordered,
                                  )) {
                                    partCtrls[p.account.id]!.text = p.amount
                                        .toStringAsFixed(
                                          p.amount % 1 == 0 ? 0 : 2,
                                        );
                                  }
                                }),
                                icon: const Icon(Icons.call_split, size: 18),
                                label: Text(
                                  tr(
                                    'Bagi ke beberapa akun',
                                    'Split across accounts',
                                  ),
                                ),
                              ),
                            ),
                        ],
                        if (split) ...[
                          Text(
                            tr(
                              'Isi berapa dari tiap akun:',
                              'How much from each account:',
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 8),
                          for (final a in ordered)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: TextField(
                                controller: partCtrls[a.id],
                                decoration: InputDecoration(
                                  labelText:
                                      '${a.name} (${formatCurrency(a.balance)})',
                                  border: const OutlineInputBorder(),
                                  prefixText: currencyPrefix,
                                  isDense: true,
                                ),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                onChanged: (_) => setLocal(() => error = null),
                              ),
                            ),
                          Text(
                            '${tr('Total', 'Total')}: ${formatCurrency(splitTotal())}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () => setLocal(() {
                                split = false;
                                amountCtrl.text = splitTotal() > 0
                                    ? splitTotal().toStringAsFixed(
                                        splitTotal() % 1 == 0 ? 0 : 2,
                                      )
                                    : '';
                              }),
                              child: Text(
                                tr('Satu akun saja', 'Just one account'),
                              ),
                            ),
                          ),
                        ],
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              error!,
                              style: TextStyle(color: cs.error, fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('Batal', 'Cancel')),
                    ),
                    ElevatedButton(
                      onPressed: submit,
                      child: Text(tr('Setor', 'Contribute')),
                    ),
                  ],
                );
              },
            );
          },
        );

        if (parts == null || !context.mounted) return;

        double amount;
        if (parts.isEmpty) {
          // No account exists: plain income into the goal.
          amount = parseFlexibleAmount(amountCtrl.text) ?? 0;
          if (amount <= 0) return;
          await GoalDeposit.recordWithoutAccount(goal, amount);
        } else {
          amount = parts.fold(0.0, (sum, p) => sum + p.amount);
          await GoalDeposit.record(goal, parts);
        }

        await loadGoals();
        if (!context.mounted) return;

        final newAmount = goal.currentAmount + amount;
        final from = parts == null || parts.isEmpty
            ? ''
            : ' · ${tr('dari', 'from')} ${parts.map((p) => p.account.name).join(', ')}';
        if (newAmount >= goal.targetAmount) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  '🎉 Selamat! Target "${goal.name}" telah tercapai!',
                  '🎉 Congrats! Goal "${goal.name}" reached!',
                ),
              ),
              backgroundColor: context.finance.income,
              duration: const Duration(seconds: 3),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${tr('Setoran berhasil dicatat!', 'Contribution recorded!')}$from',
              ),
            ),
          );
        }
      } finally {
        disposeAfterRoute(route, [amountCtrl, ...partCtrls.values]);
      }
    }

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markGoalsTutorialCompleted();
      },
      builder: (showcaseContext) {
        goalsShowcaseContext.value = showcaseContext;
        Future<void> confirmDeleteGoal(Goal goal) async {
          final confirm = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(tr('Hapus target?', 'Delete goal?')),
              content: Text(
                tr(
                  'Hapus target "${goal.name}"? Data transaksi tidak akan dihapus.',
                  'Delete "${goal.name}"? Existing transactions will not be deleted.',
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
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                    foregroundColor: Theme.of(ctx).colorScheme.onError,
                  ),
                  child: Text(tr('Hapus', 'Delete')),
                ),
              ],
            ),
          );
          if (confirm == true) {
            await DBService.instance.deleteGoal(goal.id);
            await loadGoals();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(tr('Target berhasil dihapus', 'Goal deleted')),
                ),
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
                    title: Text(tr('Edit', 'Edit')),
                    onTap: () => Navigator.pop(sheetContext, 'edit'),
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline,
                      color: Theme.of(sheetContext).colorScheme.error,
                    ),
                    title: Text(
                      tr('Hapus', 'Delete'),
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
            title: Text(tr('Target Keuangan', 'Financial Goals')),
            actions: [
              HintIcon(
                title: tr('Tentang Target Keuangan', 'About Financial Goals'),
                message: tr(
                  'Buat target tabungan untuk tujuan tertentu seperti Haji, Umroh, Rumah, '
                      'Kendaraan, Pendidikan, atau investasi lainnya. Track progress dengan grafik visual. '
                      'Set jumlah target dan tanggal target, lalu setor secara berkala untuk mencapai goal Anda.',
                  'Create savings goals for milestones like travel, housing, vehicle, education, '
                      'or an emergency fund. Track your progress and make deposits regularly.',
                ),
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
                      title: tr('Filter Target', 'Filter Goals'),
                      description: tr(
                        'Pilih target Pribadi atau grup, dan tampilkan/ sembunyikan target yang sudah selesai.',
                        'Choose Personal or group goals, and toggle completed goals.',
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: SpaceSwitcher(
                                label: tr('Target untuk', 'Goals for'),
                                showWhenAlone: true,
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilterChip(
                              label: Text(tr('Selesai', 'Completed')),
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
                        title: tr('Daftar Target', 'Goal List'),
                        description: tr(
                          'Pantau progres target, setor dana, edit detail target, atau hapus target yang tidak dipakai.',
                          'Track goal progress, contribute funds, edit details, or remove old goals.',
                        ),
                        child: goals.value.isEmpty
                            ? EmptyState(
                                icon: Icons.flag_outlined,
                                customIcon: CoinVloIconKind.goal,
                                title: tr('Belum ada target', 'No goals yet'),
                                message: tr(
                                  'Buat target seperti dana darurat, liburan, atau Haji, lalu setor sedikit demi sedikit.',
                                  'Create a savings goal for an emergency fund or trip, and contribute over time.',
                                ),
                                actionLabel: tr('Buat target', 'Create goal'),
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
                                    String scope = tr('Pribadi', 'Personal');
                                    if (goal.groupId != null) {
                                      scope = tr('Grup', 'Group');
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
            title: tr('Buat Target Baru', 'Create New Goal'),
            description: tr(
              'Tambahkan target dengan nominal, tanggal, icon, warna, dan relasi akun bila diperlukan.',
              'Add a goal with amount, target date, icon, color, and optional account link.',
            ),
            child: FloatingActionButton.extended(
              onPressed: () => _showGoalEditor(),
              icon: const Icon(Icons.add),
              label: Text(tr('Buat Target', 'Create Goal')),
            ),
          ),
        );
      },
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
        formatLocalizedDate(goal.targetDate!, 'd MMM yyyy'),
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
                tooltip: tr('Opsi', 'Options'),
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
                        text:
                            '  ${tr('dari', 'of')} ${formatRupiah(goal.targetAmount)}',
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
                  label: Text(tr('Setor', 'Contribute')),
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
