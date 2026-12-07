import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:intl/intl.dart';
import 'package:showcaseview/showcaseview.dart';

class AccountsScreen extends HookWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final nf = NumberFormat('#,##0', 'id');
    final accounts = useState<List<Account>>([]);
    final groups = useState<List<Group>>([]);
    final isLoading = useState(true);

    // Filter state - untuk memilih Personal atau Grup
    final filterScope = useState<String>('personal'); // 'personal' or 'group'
    final selectedFilterGroupId = useState<String?>(null);
    final accountsTourStarted = useState(false);
    final accountsShowcaseContext = useState<BuildContext?>(null);
    final filterShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final totalShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final listShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final addShowcaseKey = useMemoized(() => GlobalKey(), const []);

    Future<void> loadAccounts() async {
      isLoading.value = true;
      try {
        final data = await DBService.instance.getAccounts();
        final groupData = await DBService.instance.getGroups();
        accounts.value = data;
        groups.value = groupData;
        if (filterScope.value == 'group' &&
            (selectedFilterGroupId.value == null ||
                !groupData.any((g) => g.id == selectedFilterGroupId.value))) {
          filterScope.value = 'personal';
          selectedFilterGroupId.value = null;
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Gagal memuat akun: $e')));
        }
      }
      isLoading.value = false;
    }

    useEffect(() {
      loadAccounts();
      return null;
    }, const []);

    // Realtime: reload when accounts change from other members
    useEffect(() {
      final sub = RealtimeSyncService.instance.onChange.listen((event) {
        if (event.table == 'accounts' ||
            event.table == 'groups' ||
            event.table == 'group_members' ||
            event.table == 'transactions') {
          loadAccounts();
        }
      });
      return sub.cancel;
    }, const []);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>(() async {
          if (accountsTourStarted.value) return;
          if (isLoading.value) return;
          final appTourDone = await TutorialService.instance
              .hasCompletedInteractiveAppTour();
          if (!appTourDone) return;
          final completed = await TutorialService.instance
              .hasCompletedAccountsTutorial();
          if (completed) return;
          final showcaseCtx = accountsShowcaseContext.value;
          if (showcaseCtx == null || !context.mounted) return;
          accountsTourStarted.value = true;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!context.mounted) return;
          ShowCaseWidget.of(showcaseCtx).startShowCase([
            filterShowcaseKey,
            totalShowcaseKey,
            listShowcaseKey,
            addShowcaseKey,
          ]);
        });
      });
      return null;
    }, [isLoading.value, accountsShowcaseContext.value]);

    Future<void> _showAccountEditor({Account? account}) async {
      final nameCtrl = TextEditingController(text: account?.name ?? '');
      final balanceCtrl = TextEditingController(
        text: account != null ? account.balance.toStringAsFixed(0) : '0',
      );

      String selectedType = account?.type ?? 'cash';
      String selectedIcon = account?.icon ?? '💵';
      String selectedColor = account?.color ?? '#4CAF50';
      String selectedScope = account?.scope ?? 'personal';
      String? selectedGroupId = account?.groupId;

      final typeOptions = {
        'cash': 'Tunai',
        'bank': 'Bank',
        'ewallet': 'Dompet Digital',
        'credit_card': 'Kartu Kredit',
      };

      final iconsByType = {
        'cash': ['💵', '💰', '💸', '💴', '💶', '💷'],
        'bank': ['🏦', '🏧', '💳', '💎', '🔐', '📊'],
        'ewallet': ['📱', '💻', '📲', '🌐', '⚡', '🔷'],
        'credit_card': ['💳', '💎', '🎫', '🎴', '📇', '🔖'],
      };

      final colors = [
        '#4CAF50',
        '#2196F3',
        '#FF9800',
        '#9C27B0',
        '#F44336',
        '#00BCD4',
        '#FFC107',
        '#E91E63',
        '#673AB7',
        '#009688',
        '#FF5722',
        '#795548',
      ];

      final result = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(account == null ? 'Tambah Akun Baru' : 'Edit Akun'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // SCOPE SELECTION - MOVED TO TOP FOR VISIBILITY
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.blue.withValues(alpha: 0.14),
                          Colors.blue.withValues(alpha: 0.14),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade300, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.blue.withValues(alpha: 0.2),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade700,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.info_outline,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Kategori Akun',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Pilih apakah akun ini untuk Personal atau Grup',
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                showCheckmark: false,
                                label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (selectedScope == 'personal')
                                      const Padding(
                                        padding: EdgeInsets.only(right: 4),
                                        child: Icon(
                                          Icons.check,
                                          size: 14,
                                          color: Colors.green,
                                        ),
                                      ),
                                    const Text('👤 '),
                                    const Text(
                                      'Personal',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                selected: selectedScope == 'personal',
                                selectedColor: Colors.green.withValues(
                                  alpha: 0.14,
                                ),
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerLow,
                                side: BorderSide(
                                  color: selectedScope == 'personal'
                                      ? Colors.green
                                      : Theme.of(
                                          context,
                                        ).colorScheme.outlineVariant,
                                  width: 2,
                                ),
                                onSelected: (selected) {
                                  if (selected) {
                                    setState(() {
                                      selectedScope = 'personal';
                                      selectedGroupId = null;
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ChoiceChip(
                                showCheckmark: false,
                                label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (selectedScope == 'group')
                                      const Padding(
                                        padding: EdgeInsets.only(right: 4),
                                        child: Icon(
                                          Icons.check,
                                          size: 14,
                                          color: Colors.purple,
                                        ),
                                      ),
                                    const Text('👥 '),
                                    const Text(
                                      'Grup',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                                selected: selectedScope == 'group',
                                selectedColor: Colors.purple.withValues(
                                  alpha: 0.14,
                                ),
                                backgroundColor: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerLow,
                                side: BorderSide(
                                  color: selectedScope == 'group'
                                      ? Colors.purple
                                      : Theme.of(
                                          context,
                                        ).colorScheme.outlineVariant,
                                  width: 2,
                                ),
                                onSelected: (selected) {
                                  if (selected) {
                                    setState(() {
                                      selectedScope = 'group';
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        if (selectedScope == 'group') ...[
                          const SizedBox(height: 16),
                          if (groups.value.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.orange.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.orange.shade300,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber,
                                    color: Colors.orange.shade700,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Belum ada grup. Buat grup terlebih dahulu.',
                                      style: TextStyle(
                                        color: Colors.orange.shade700,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            DropdownButtonFormField<String>(
                              value: selectedGroupId,
                              decoration: InputDecoration(
                                labelText: 'Pilih Grup',
                                border: const OutlineInputBorder(),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                filled: true,
                                fillColor: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHigh,
                                prefixIcon: const Icon(Icons.groups),
                              ),
                              items: groups.value
                                  .map(
                                    (g) => DropdownMenuItem(
                                      value: g.id,
                                      child: Text(g.name),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => selectedGroupId = v),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Tipe Akun:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: typeOptions.entries.map((entry) {
                      final isSelected = entry.key == selectedType;
                      return ChoiceChip(
                        label: Text(entry.value),
                        selected: isSelected,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              selectedType = entry.key;
                              selectedIcon = iconsByType[entry.key]!.first;
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nama Akun',
                      hintText: selectedType == 'bank'
                          ? 'mis: BCA, Mandiri'
                          : selectedType == 'ewallet'
                          ? 'mis: GoPay, OVO'
                          : 'mis: Kas Kecil',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: balanceCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Saldo Awal',
                      border: OutlineInputBorder(),
                      prefixText: 'Rp ',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Pilih Icon:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: iconsByType[selectedType]!.map((icon) {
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
        final balance =
            double.tryParse(balanceCtrl.text.replaceAll(',', '')) ?? 0;

        if (name.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Nama akun harus diisi!')),
          );
          return;
        }
        if (selectedScope == 'group' && selectedGroupId == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pilih grup untuk akun kategori grup!'),
            ),
          );
          return;
        }

        final newAccount = Account(
          id: account?.id ?? uuid.v4(),
          name: name,
          type: selectedType,
          icon: selectedIcon,
          balance: balance,
          // New account: what you type is its starting balance. Editing: the
          // change moves the starting balance too, so it survives recalculation.
          openingBalance: account == null
              ? balance
              : account.openingBalance + (balance - account.balance),
          color: selectedColor,
          createdAt: account?.createdAt ?? DateTime.now(),
          scope: selectedScope == 'group' ? 'group' : 'personal',
          groupId: selectedScope == 'group' ? selectedGroupId : null,
        );

        if (account == null) {
          await DBService.instance.insertAccount(newAccount);
        } else {
          await DBService.instance.updateAccount(newAccount);
        }
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'accounts',
          id: newAccount.id,
        );

        await loadAccounts();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              account == null
                  ? 'Akun berhasil dibuat!'
                  : 'Akun berhasil diupdate!',
            ),
          ),
        );
      }
    }

    Future<void> _adjustBalance(Account account) async {
      final amountCtrl = TextEditingController();
      String adjustType = 'add';

      final result = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text('Sesuaikan Saldo ${account.name}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Saldo saat ini: Rp ${nf.format(account.balance)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Tambah'),
                        selected: adjustType == 'add',
                        onSelected: (selected) {
                          if (selected) setState(() => adjustType = 'add');
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Kurangi'),
                        selected: adjustType == 'subtract',
                        onSelected: (selected) {
                          if (selected) setState(() => adjustType = 'subtract');
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: amountCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Jumlah',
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
                child: const Text('Simpan'),
              ),
            ],
          ),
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

        final newBalance = adjustType == 'add'
            ? account.balance + amount
            : account.balance - amount;

        await DBService.instance.adjustAccountBalance(
          account.id,
          newBalance - account.balance,
        );
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'accounts',
          id: account.id,
        );
        await loadAccounts();

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Saldo berhasil disesuaikan!')),
        );
      }
    }

    Future<void> _deleteAccount(Account account) async {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hapus Akun'),
          content: Text(
            'Yakin ingin menghapus akun "${account.name}"?\n\n'
            'Transaksi yang terkait dengan akun ini tidak akan dihapus, '
            'tetapi sumber dananya akan dikosongkan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (confirm == true) {
        await DBService.instance.deleteAccount(account.id);
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'accounts',
          id: account.id,
          eventType: 'DELETE',
        );
        await loadAccounts();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Akun "${account.name}" berhasil dihapus')),
          );
        }
      }
    }

    Future<void> _resetCurrentWallet() async {
      final isPersonal = filterScope.value == 'personal';
      final activeGroupId = selectedFilterGroupId.value;
      final walletLabel = isPersonal ? 'Personal' : 'Grup ini';

      if (!isPersonal && (activeGroupId == null || activeGroupId.isEmpty)) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pilih grup terlebih dahulu')),
        );
        return;
      }

      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Reset Dompet $walletLabel'),
          content: Text(
            'Ini akan mereset saldo akun menjadi 0 dan menandai transaksi lama sebagai terhapus untuk dompet $walletLabel.\n\nLanjutkan?',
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
              child: const Text('Reset'),
            ),
          ],
        ),
      );

      if (confirm != true) return;

      try {
        if (isPersonal) {
          await DBService.instance.clearPersonalData();
        } else {
          await DBService.instance.clearGroupData(activeGroupId!);
        }

        // Force sync with local_wins for reset operation so cloud does not
        // overwrite freshly reset local state when conflict strategy is cloud-first.
        await SyncService.instance.syncAll(strategyOverride: 'local_wins');

        final refreshTables = <String>[
          'transactions',
          'accounts',
          'goals',
          'gold_holdings',
          'gold_transactions',
          'messages',
        ];
        final refreshId = isPersonal
            ? 'personal_reset'
            : (activeGroupId ?? 'group_reset');
        for (final table in refreshTables) {
          RealtimeSyncService.instance.notifyLocalChange(
            table: table,
            id: refreshId,
          );
        }

        await loadAccounts();

        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Reset dompet $walletLabel berhasil')),
        );
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal reset dompet: $e')));
      }
    }

    void _showAccountOptions(Account account) {
      showModalBottomSheet(
        context: context,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 8),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  account.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.edit, color: Colors.blue),
                title: const Text('Edit Akun'),
                onTap: () {
                  Navigator.pop(context);
                  _showAccountEditor(account: account);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.account_balance_wallet,
                  color: Colors.orange,
                ),
                title: const Text('Sesuaikan Saldo'),
                onTap: () {
                  Navigator.pop(context);
                  _adjustBalance(account);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete, color: Colors.red),
                title: const Text('Hapus Akun'),
                subtitle: const Text('Akun akan dihapus permanen'),
                onTap: () {
                  Navigator.pop(context);
                  _deleteAccount(account);
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    }

    // Filter accounts berdasarkan scope dan groupId
    final filteredAccounts = accounts.value.where((account) {
      if (filterScope.value == 'personal') {
        return account.scope == 'personal' || account.groupId == null;
      } else {
        // group
        if (selectedFilterGroupId.value == null) return false;
        return account.scope == 'group' &&
            account.groupId == selectedFilterGroupId.value;
      }
    }).toList();

    final totalBalance = filteredAccounts.fold<double>(
      0,
      (sum, account) => sum + account.balance,
    );

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markAccountsTutorialCompleted();
      },
      builder: (showcaseContext) {
        accountsShowcaseContext.value = showcaseContext;
        String scopeLabel() {
          if (filterScope.value == 'personal') return 'Personal';
          for (final g in groups.value) {
            if (g.id == selectedFilterGroupId.value) return g.name;
          }
          return 'Grup';
        }

        Future<void> pickScope() async {
          final picked = await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('Personal'),
                    trailing: filterScope.value == 'personal'
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.pop(sheetContext, 'personal'),
                  ),
                  ...groups.value.map(
                    (g) => ListTile(
                      leading: Text(
                        g.icon ?? '👥',
                        style: const TextStyle(fontSize: 22),
                      ),
                      title: Text(g.name),
                      trailing:
                          filterScope.value == 'group' &&
                              selectedFilterGroupId.value == g.id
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
          if (picked == 'personal') {
            filterScope.value = 'personal';
            selectedFilterGroupId.value = null;
          } else {
            filterScope.value = 'group';
            selectedFilterGroupId.value = picked;
          }
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('Akun & Sumber Dana'),
            actions: [
              HintIcon(
                title: 'Tentang Akun & Sumber Dana',
                message:
                    'Kelola berbagai akun keuangan Anda seperti rekening bank, kas tunai, '
                    'dompet digital, dan kartu kredit. Setiap akun memiliki saldo yang ter-track otomatis. '
                    'Anda bisa customize icon dan warna untuk setiap akun agar mudah dikenali.',
              ),
              IconButton(
                tooltip: 'Reset dompet aktif',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: _resetCurrentWallet,
              ),
            ],
          ),
          body: isLoading.value
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  physics: const NeverScrollableScrollPhysics(),
                  children: const [
                    Skeleton(height: 44, radius: 12),
                    SizedBox(height: 12),
                    Skeleton(height: 124, radius: 24),
                    SizedBox(height: 16),
                    Skeleton(height: 68),
                    SizedBox(height: 8),
                    Skeleton(height: 68),
                    SizedBox(height: 8),
                    Skeleton(height: 68),
                  ],
                )
              : Column(
                  children: [
                    Showcase(
                      key: filterShowcaseKey,
                      title: 'Filter Dompet Akun',
                      description:
                          'Pilih Personal atau Grup untuk melihat akun sesuai konteks dompet aktif.',
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: _ScopePill(
                          icon: filterScope.value == 'personal'
                              ? Icons.person_outline
                              : Icons.groups_outlined,
                          label: scopeLabel(),
                          onTap: groups.value.isEmpty ? null : pickScope,
                        ),
                      ),
                    ),
                    Showcase(
                      key: totalShowcaseKey,
                      title: 'Total Saldo',
                      description:
                          'Ringkasan total saldo semua akun pada filter yang sedang dipilih.',
                      child: _TotalBalanceCard(
                        total: totalBalance,
                        count: filteredAccounts.length,
                      ),
                    ),
                    Expanded(
                      child: Showcase(
                        key: listShowcaseKey,
                        title: 'Daftar Akun',
                        description:
                            'Ketuk akun untuk edit cepat. Tekan lama untuk opsi lanjutan seperti sesuaikan saldo atau hapus akun.',
                        child: filteredAccounts.isEmpty
                            ? EmptyState(
                                icon: Icons.account_balance_wallet_outlined,
                                title: filterScope.value == 'personal'
                                    ? 'Belum ada akun personal'
                                    : 'Belum ada akun untuk grup ini',
                                message:
                                    'Tambahkan rekening, e-wallet, atau kas agar saldo tercatat per sumber dana.',
                                actionLabel: 'Tambah akun',
                                onAction: () => _showAccountEditor(),
                              )
                            : RefreshIndicator(
                                onRefresh: loadAccounts,
                                child: ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    4,
                                    16,
                                    96,
                                  ),
                                  itemCount: filteredAccounts.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: (context, index) {
                                    final account = filteredAccounts[index];
                                    final isVirtual = DBService.instance
                                        .isVirtualUnassignedAccountId(
                                          account.id,
                                        );
                                    return _AccountRow(
                                      account: account,
                                      groupName: account.scope == 'group'
                                          ? (groups.value
                                                    .where(
                                                      (g) =>
                                                          g.id ==
                                                          account.groupId,
                                                    )
                                                    .firstOrNull
                                                    ?.name ??
                                                'Grup')
                                          : 'Personal',
                                      isVirtual: isVirtual,
                                      onTap: isVirtual
                                          ? null
                                          : () => _showAccountEditor(
                                              account: account,
                                            ),
                                      onLongPress: isVirtual
                                          ? null
                                          : () => _showAccountOptions(account),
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
            title: 'Tambah Akun',
            description:
                'Buat akun baru, atur scope personal/grup, tipe akun, icon, dan saldo awal.',
            child: FloatingActionButton.extended(
              onPressed: () => _showAccountEditor(),
              icon: const Icon(Icons.add),
              label: const Text('Tambah Akun'),
            ),
          ),
        );
      },
    );
  }
}

Color _parseAccountColor(String? hex, Color fallback) {
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) {
    return fallback;
  }
  return Color(int.parse(hex.substring(1), radix: 16) + 0xFF000000);
}

String _accountTypeLabel(String? type) {
  switch (type) {
    case 'virtual':
      return 'Akun virtual';
    case 'bank':
      return 'Bank';
    case 'ewallet':
      return 'E-Wallet';
    case 'credit_card':
      return 'Kartu kredit';
    default:
      return 'Tunai';
  }
}

class _ScopePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ScopePill({required this.icon, required this.label, this.onTap});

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

class _TotalBalanceCard extends StatelessWidget {
  final double total;
  final int count;

  const _TotalBalanceCard({required this.total, required this.count});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? cs.primaryContainer : cs.primary;
    final on = isDark ? cs.onPrimaryContainer : cs.onPrimary;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Total saldo',
            style: tt.labelLarge?.copyWith(color: on.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: MoneyText(
              total,
              style: tt.headlineLarge?.copyWith(
                color: on,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$count akun',
            style: tt.bodySmall?.copyWith(color: on.withValues(alpha: 0.75)),
          ),
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  final Account account;
  final String groupName;
  final bool isVirtual;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const _AccountRow({
    required this.account,
    required this.groupName,
    required this.isVirtual,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final color = _parseAccountColor(account.color, cs.primary);
    return AppCard(
      onTap: onTap,
      onLongPress: onLongPress,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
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
              account.icon ?? '💰',
              style: const TextStyle(fontSize: 22),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  isVirtual
                      ? 'Saldo dari transaksi tanpa sumber dana'
                      : '${_accountTypeLabel(account.type)} · $groupName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          MoneyText(
            account.balance,
            color: account.balance < 0 ? context.finance.expense : null,
            style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
