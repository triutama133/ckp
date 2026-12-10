import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/group_permissions.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:catatan_keuangan_pintar/widgets/space_switcher.dart';
import 'package:showcaseview/showcaseview.dart';

class AccountsScreen extends HookWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final accounts = useState<List<Account>>([]);
    final groups = useState<List<Group>>([]);
    final isLoading = useState(true);

    // Filter state - untuk memilih Personal atau Grup
    final initialSpace = ActiveSpace.instance.groupId.value;
    final filterScope = useState<String>(
      initialSpace == null ? 'personal' : 'group',
    ); // 'personal' or 'group'
    final selectedFilterGroupId = useState<String?>(initialSpace);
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
          await ActiveSpace.instance.select(null);
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Gagal memuat akun: $e', 'Failed to load accounts: $e'),
              ),
            ),
          );
        }
      }
      isLoading.value = false;
    }

    // Follow the shared "Dicatat ke" choice made on any tab.
    useEffect(() {
      void follow() {
        final id = ActiveSpace.instance.groupId.value;
        filterScope.value = id == null ? 'personal' : 'group';
        selectedFilterGroupId.value = id;
      }

      ActiveSpace.instance.groupId.addListener(follow);
      return () => ActiveSpace.instance.groupId.removeListener(follow);
    }, const []);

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
      final hasFraction =
          account != null &&
          (account.balance - account.balance.truncateToDouble()).abs() > 0.005;
      final nameCtrl = TextEditingController(text: account?.name ?? '');
      final balanceCtrl = TextEditingController(
        text: account != null
            ? (hasFraction
                  ? account.balance.toStringAsFixed(2)
                  : account.balance.toStringAsFixed(0))
            : '0',
      );

      String selectedType = account?.type ?? 'cash';
      String selectedIcon = account?.icon ?? '💵';
      String selectedColor = account?.color ?? '#4CAF50';
      String selectedScope =
          account?.scope ??
          (filterScope.value == 'group' ? 'group' : 'personal');
      String? selectedGroupId = account?.groupId ?? selectedFilterGroupId.value;
      final currencyPrefix = CurrencyService.instance.spec.value.symbol;

      final typeOptions = {
        'cash': tr('Tunai', 'Cash'),
        'bank': 'Bank',
        'ewallet': tr('Dompet Digital', 'E-Wallet'),
        'credit_card': tr('Kartu Kredit', 'Credit Card'),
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

      ModalRoute<dynamic>? route;
      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (context) {
            route ??= ModalRoute.of(context);
            return StatefulBuilder(
              builder: (context, setState) {
                final cs = Theme.of(context).colorScheme;
                final f = context.finance;
                final validGroupId =
                    selectedGroupId != null &&
                        groups.value.any((g) => g.id == selectedGroupId)
                    ? selectedGroupId
                    : null;
                final typeIcons =
                    iconsByType[selectedType] ?? iconsByType['cash']!;
                return AlertDialog(
                  title: Text(
                    account == null
                        ? tr('Tambah Akun Baru', 'Add New Account')
                        : tr('Edit Akun', 'Edit Account'),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: cs.primary.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: cs.primary.withValues(alpha: 0.4),
                              width: 1.5,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: cs.primary,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.info_outline,
                                      color: cs.onPrimary,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      tr('Kategori Akun', 'Account Space'),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                tr(
                                  'Pilih apakah akun ini untuk Pribadi atau Grup',
                                  'Choose whether this account is Personal or Group',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: cs.onSurfaceVariant,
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
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          if (selectedScope == 'personal')
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                right: 4,
                                              ),
                                              child: Icon(
                                                Icons.check,
                                                size: 14,
                                                color: f.income,
                                              ),
                                            ),
                                          const Text('👤 '),
                                          Text(
                                            tr('Pribadi', 'Personal'),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                      selected: selectedScope == 'personal',
                                      selectedColor: f.income.withValues(
                                        alpha: 0.14,
                                      ),
                                      backgroundColor: cs.surfaceContainerLow,
                                      side: BorderSide(
                                        color: selectedScope == 'personal'
                                            ? f.income
                                            : cs.outlineVariant,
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
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          if (selectedScope == 'group')
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                right: 4,
                                              ),
                                              child: Icon(
                                                Icons.check,
                                                size: 14,
                                                color: f.saving,
                                              ),
                                            ),
                                          const Text('👥 '),
                                          Text(
                                            tr('Grup', 'Group'),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                      selected: selectedScope == 'group',
                                      selectedColor: f.saving.withValues(
                                        alpha: 0.14,
                                      ),
                                      backgroundColor: cs.surfaceContainerLow,
                                      side: BorderSide(
                                        color: selectedScope == 'group'
                                            ? f.saving
                                            : cs.outlineVariant,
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
                                      color: f.gold.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: f.gold),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.warning_amber,
                                          color: f.gold,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            tr(
                                              'Belum ada grup. Buat grup terlebih dahulu.',
                                              'No groups yet. Create a group first.',
                                            ),
                                            style: TextStyle(
                                              color: f.gold,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  SearchableDropdown<String>(
                                    initialValue: validGroupId,
                                    decoration: InputDecoration(
                                      labelText: tr(
                                        'Pilih Grup',
                                        'Select Group',
                                      ),
                                      border: const OutlineInputBorder(),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 12,
                                          ),
                                      filled: true,
                                      fillColor: cs.surfaceContainerHigh,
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
                        Text(
                          tr('Tipe Akun:', 'Account Type:'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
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
                                    if (account == null) {
                                      selectedIcon =
                                          iconsByType[entry.key]!.first;
                                    }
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
                            labelText: tr('Nama Akun', 'Account Name'),
                            hintText: selectedType == 'bank'
                                ? tr('mis: BCA, Mandiri', 'e.g. Chase, BCA')
                                : selectedType == 'ewallet'
                                ? tr('mis: GoPay, OVO', 'e.g. PayPal, GoPay')
                                : tr('mis: Kas Kecil', 'e.g. Petty Cash'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: balanceCtrl,
                          decoration: InputDecoration(
                            labelText: tr('Saldo Awal', 'Initial Balance'),
                            border: const OutlineInputBorder(),
                            prefixText: currencyPrefix,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr('Pilih Icon:', 'Choose Icon:'),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: typeIcons.map((icon) {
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
          final balance = parseFlexibleAmount(balanceCtrl.text) ?? 0;

          if (name.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr('Nama akun harus diisi!', 'Account name is required!'),
                ),
              ),
            );
            return;
          }
          if (selectedScope == 'group' && selectedGroupId == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Pilih grup untuk akun kategori grup!',
                    'Choose a group for group accounts!',
                  ),
                ),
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
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                account == null
                    ? tr('Akun berhasil dibuat!', 'Account created!')
                    : tr('Akun berhasil diupdate!', 'Account updated!'),
              ),
            ),
          );
        }
      } finally {
        disposeAfterRoute(route, [nameCtrl, balanceCtrl]);
      }
    }

    Future<void> _adjustBalance(Account account) async {
      final amountCtrl = TextEditingController();
      String adjustType = 'add';
      final currencyPrefix = CurrencyService.instance.spec.value.symbol;
      ModalRoute<dynamic>? route;

      try {
        final result = await showDialog<bool>(
          context: context,
          builder: (context) {
            route ??= ModalRoute.of(context);
            return StatefulBuilder(
              builder: (context, setState) => AlertDialog(
                title: Text(
                  tr(
                    'Sesuaikan Saldo ${account.name}',
                    'Adjust Balance: ${account.name}',
                  ),
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr(
                        'Saldo saat ini: ${formatCurrency(account.balance)}',
                        'Current balance: ${formatCurrency(account.balance)}',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: Text(tr('Tambah', 'Add')),
                            selected: adjustType == 'add',
                            onSelected: (selected) {
                              if (selected) setState(() => adjustType = 'add');
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: Text(tr('Kurangi', 'Subtract')),
                            selected: adjustType == 'subtract',
                            onSelected: (selected) {
                              if (selected) {
                                setState(() => adjustType = 'subtract');
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: amountCtrl,
                      decoration: InputDecoration(
                        labelText: tr('Jumlah', 'Amount'),
                        border: const OutlineInputBorder(),
                        prefixText: currencyPrefix,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      autofocus: true,
                    ),
                  ],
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
              ),
            );
          },
        );

        if (result == true && context.mounted) {
          final amount = parseFlexibleAmount(amountCtrl.text) ?? 0;
          if (amount <= 0) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Jumlah harus lebih dari 0!',
                    'Amount must be greater than 0!',
                  ),
                ),
              ),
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

          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Saldo berhasil disesuaikan!', 'Balance adjusted!'),
              ),
            ),
          );
        }
      } finally {
        disposeAfterRoute(route, [amountCtrl]);
      }
    }

    Future<void> _deleteAccount(Account account) async {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Hapus Akun', 'Delete Account')),
          content: Text(
            tr(
              'Yakin ingin menghapus akun "${account.name}"?\n\n'
                  'Transaksi yang terkait dengan akun ini tidak akan dihapus, '
                  'tetapi sumber dananya akan dikosongkan.',
              'Are you sure you want to delete "${account.name}"?\n\n'
                  'Transactions linked to this account will not be deleted, '
                  'but their account link will be cleared.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Batal', 'Cancel')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('Hapus', 'Delete')),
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
            SnackBar(
              content: Text(
                tr(
                  'Akun "${account.name}" berhasil dihapus',
                  'Account "${account.name}" deleted',
                ),
              ),
            ),
          );
        }
      }
    }

    Future<void> _resetCurrentWallet() async {
      final isPersonal = filterScope.value == 'personal';
      final activeGroupId = selectedFilterGroupId.value;
      final walletLabel = isPersonal
          ? tr('Pribadi', 'Personal')
          : tr('Grup ini', 'This group');

      if (!isPersonal && (activeGroupId == null || activeGroupId.isEmpty)) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Pilih grup terlebih dahulu', 'Please select a group first'),
            ),
          ),
        );
        return;
      }

      if (!isPersonal) {
        final me = AuthService.instance.userId;
        final member = me == null
            ? null
            : await DBService.instance.getMemberByUser(activeGroupId!, me);
        if (!canResetGroup(member?.role)) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(GroupResetForbidden().toString())),
          );
          return;
        }
      }

      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            tr('Reset Dompet $walletLabel', 'Reset $walletLabel Wallet'),
          ),
          content: Text(
            tr(
              'Ini akan mereset saldo akun menjadi 0 dan menandai transaksi lama sebagai terhapus untuk dompet $walletLabel.\n\nLanjutkan?',
              'This resets account balances to 0 and marks past transactions as deleted for $walletLabel.\n\nContinue?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr('Batal', 'Cancel')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr('Reset', 'Reset')),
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
          SnackBar(
            content: Text(
              tr(
                'Reset dompet $walletLabel berhasil',
                '$walletLabel wallet reset successfully',
              ),
            ),
          ),
        );
      } on GroupResetForbidden catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Gagal reset dompet: $e', 'Failed to reset wallet: $e'),
            ),
          ),
        );
      }
    }

    void _showAccountOptions(Account account) {
      final cs = Theme.of(context).colorScheme;
      final f = context.finance;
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
                  color: cs.outlineVariant,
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
                leading: Icon(Icons.edit, color: cs.primary),
                title: Text(tr('Edit Akun', 'Edit Account')),
                onTap: () {
                  Navigator.pop(context);
                  _showAccountEditor(account: account);
                },
              ),
              ListTile(
                leading: Icon(Icons.account_balance_wallet, color: f.gold),
                title: Text(tr('Sesuaikan Saldo', 'Adjust Balance')),
                onTap: () {
                  Navigator.pop(context);
                  _adjustBalance(account);
                },
              ),
              ListTile(
                leading: Icon(Icons.delete, color: cs.error),
                title: Text(tr('Hapus Akun', 'Delete Account')),
                subtitle: Text(
                  tr(
                    'Akun akan dihapus permanen',
                    'Account will be permanently deleted',
                  ),
                ),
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
        return Scaffold(
          appBar: AppBar(
            title: Text(tr('Akun & Sumber Dana', 'Accounts & Wallets')),
            actions: [
              HintIcon(
                title: tr(
                  'Tentang Akun & Sumber Dana',
                  'About Accounts & Wallets',
                ),
                message: tr(
                  'Kelola berbagai akun keuangan Anda seperti rekening bank, kas tunai, '
                      'dompet digital, dan kartu kredit. Setiap akun memiliki saldo yang ter-track otomatis. '
                      'Anda bisa customize icon dan warna untuk setiap akun agar mudah dikenali.',
                  'Manage your bank accounts, cash, e-wallets, and credit cards. '
                      'Each account tracks its balance automatically. '
                      'Customize icons and colors so they are easy to spot.',
                ),
              ),
              IconButton(
                tooltip: tr('Reset dompet aktif', 'Reset active wallet'),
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
                      title: tr('Filter Dompet Akun', 'Account Space Filter'),
                      description: tr(
                        'Pilih Pribadi atau grup untuk melihat akun sesuai konteks dompet aktif.',
                        'Choose Personal or a group to view matching accounts.',
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: SpaceSwitcher(
                          label: tr('Akun di', 'Accounts in'),
                          showWhenAlone: true,
                        ),
                      ),
                    ),
                    Showcase(
                      key: totalShowcaseKey,
                      title: tr('Total Saldo', 'Total Balance'),
                      description: tr(
                        'Ringkasan total saldo semua akun pada filter yang sedang dipilih.',
                        'Summary balance of all accounts in the active space.',
                      ),
                      child: _TotalBalanceCard(
                        total: totalBalance,
                        count: filteredAccounts.length,
                      ),
                    ),
                    Expanded(
                      child: Showcase(
                        key: listShowcaseKey,
                        title: tr('Daftar Akun', 'Account List'),
                        description: tr(
                          'Ketuk akun untuk edit cepat. Tekan lama untuk opsi lanjutan seperti sesuaikan saldo atau hapus akun.',
                          'Tap an account to edit, or long press to adjust balance or delete.',
                        ),
                        child: filteredAccounts.isEmpty
                            ? EmptyState(
                                icon: Icons.account_balance_wallet_outlined,
                                title: filterScope.value == 'personal'
                                    ? tr(
                                        'Belum ada akun personal',
                                        'No personal accounts yet',
                                      )
                                    : tr(
                                        'Belum ada akun untuk grup ini',
                                        'No accounts in this group yet',
                                      ),
                                message: tr(
                                  'Tambahkan rekening, e-wallet, atau kas agar saldo tercatat per sumber dana.',
                                  'Add a bank account, e-wallet, or cash wallet to track balances per source.',
                                ),
                                actionLabel: tr('Tambah akun', 'Add account'),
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
                                                tr('Grup', 'Group'))
                                          : tr('Pribadi', 'Personal'),
                                      isVirtual: isVirtual,
                                      // Tap: this account's entries. Edit,
                                      // adjust and delete are behind the ⋮.
                                      onTap: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              TransactionHistoryScreen(
                                                account: account,
                                                initialPocket:
                                                    account.scope == 'group' &&
                                                        account.groupId != null
                                                    ? account.groupId!
                                                    : 'personal',
                                              ),
                                        ),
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
            title: tr('Tambah Akun', 'Add Account'),
            description: tr(
              'Buat akun baru, atur scope personal/grup, tipe akun, icon, dan saldo awal.',
              'Create a new account with space, type, icon, and starting balance.',
            ),
            child: FloatingActionButton.extended(
              onPressed: () => _showAccountEditor(),
              icon: const Icon(Icons.add),
              label: Text(tr('Tambah Akun', 'Add Account')),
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
      return tr('Akun virtual', 'Virtual account');
    case 'bank':
      return 'Bank';
    case 'ewallet':
      return 'E-Wallet';
    case 'credit_card':
      return tr('Kartu kredit', 'Credit card');
    default:
      return tr('Tunai', 'Cash');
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
            tr('Total saldo', 'Total balance'),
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
            tr('$count akun', '$count accounts'),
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
                      ? tr(
                          'Saldo dari transaksi tanpa sumber dana',
                          'Balance from transactions without an account',
                        )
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
          if (onLongPress != null)
            IconButton(
              tooltip: tr('Opsi akun', 'Account options'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
              onPressed: onLongPress,
            ),
        ],
      ),
    );
  }
}
