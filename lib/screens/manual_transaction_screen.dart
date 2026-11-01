import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';

class ManualTransactionScreen extends HookWidget {
  const ManualTransactionScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final transactionType = useState<String>('expense');
    final amountCtrl = useTextEditingController();
    final descriptionCtrl = useTextEditingController();
    final selectedCategory = useState<String?>(null);
    final selectedAccount = useState<String?>(null);
    final selectedToAccount = useState<String?>(null);
    final selectedGroupId = useState<String?>(null);
    final selectedGoal = useState<String?>(null);
    final selectedDate = useState<DateTime>(DateTime.now());
    final isLoading = useState<bool>(false);
    final formattedAmount = useState<String>('0');
    final showAdvanced = useState<bool>(false);
    final isBatchMode = useState<bool>(false);
    final batchQuickInputCtrl = useTextEditingController();
    final batchItems = useState<List<_BatchItemDraft>>([
      _BatchItemDraft.empty(),
    ]);

    final categories = useState<List<Category>>([]);
    final accounts = useState<List<Account>>([]);
    final goals = useState<List<Goal>>([]);
    final groups = useState<List<Group>>([]);
    final nf = NumberFormat('#,##0', 'id');
    final manualTourStarted = useState<bool>(false);
    final manualShowcaseContext = useState<BuildContext?>(null);
    final walletFilterShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final typeShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final categoryShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final accountShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final batchShowcaseKey = useMemoized(() => GlobalKey(), const []);
    final saveButtonShowcaseKey = useMemoized(() => GlobalKey(), const []);

    List<Account> normalizeAccounts(List<Account> input) {
      final unique = <String, Account>{};
      for (final acc in input) {
        unique.putIfAbsent(acc.id, () => acc);
      }
      return unique.values.toList();
    }

    Future<void> loadGroupsAndSyncSelection() async {
      final gs = await DBService.instance.getGroups();
      groups.value = gs;
      final prefs = await SharedPreferences.getInstance();
      final saved = selectedGroupId.value ?? prefs.getString('selectedGroupId');
      if (saved != null && gs.any((g) => g.id == saved)) {
        selectedGroupId.value = saved;
      } else {
        selectedGroupId.value = null;
        await prefs.remove('selectedGroupId');
      }
    }

    Future<void> loadCategoriesForScope(String? groupId) async {
      List<Category> rows;
      if (groupId == null) {
        rows = await DBService.instance.getCategories(
          includePersonal: true,
          includeGroup: false,
        );
      } else {
        rows = await DBService.instance.getCategories(
          groupId: groupId,
          includePersonal: false,
          includeGroup: true,
        );
      }
      final unique = <String, Category>{};
      for (final c in rows) {
        final key =
            '${c.type}|${c.name.trim().toLowerCase().replaceAll(RegExp(r'\\s+'), ' ')}';
        unique.putIfAbsent(key, () => c);
      }
      categories.value = unique.values.toList();
      if (selectedCategory.value != null &&
          !categories.value.any((c) => c.id == selectedCategory.value)) {
        selectedCategory.value = null;
      }
    }

    useEffect(() {
      // Load data
      loadCategoriesForScope(selectedGroupId.value);
      DBService.instance
          .getAccountsWithSavings(groupId: selectedGroupId.value)
          .then((a) => accounts.value = normalizeAccounts(a));
      DBService.instance
          .getGoals(
            activeOnly: false,
            groupId: selectedGroupId.value,
            scope: selectedGroupId.value == null ? 'personal' : 'group',
          )
          .then((g) => goals.value = g);
      unawaited(loadGroupsAndSyncSelection());
      return null;
    }, const []);

    useEffect(() {
      final sub = RealtimeSyncService.instance.onChange.listen((event) {
        const refreshTables = {
          'groups',
          'group_members',
          'accounts',
          'goals',
          'categories',
        };
        if (!refreshTables.contains(event.table)) return;

        unawaited(loadGroupsAndSyncSelection());
        loadCategoriesForScope(selectedGroupId.value);
        DBService.instance
            .getAccountsWithSavings(groupId: selectedGroupId.value)
            .then((a) {
              final normalized = normalizeAccounts(a);
              accounts.value = normalized;
              final validIds = normalized.map((e) => e.id).toSet();
              if (selectedAccount.value != null &&
                  !validIds.contains(selectedAccount.value)) {
                selectedAccount.value = null;
              }
              if (selectedToAccount.value != null &&
                  !validIds.contains(selectedToAccount.value)) {
                selectedToAccount.value = null;
              }
            });
        DBService.instance
            .getGoals(
              activeOnly: false,
              groupId: selectedGroupId.value,
              scope: selectedGroupId.value == null ? 'personal' : 'group',
            )
            .then((g) {
              goals.value = g;
              final validGoalIds = g.map((e) => e.id).toSet();
              if (selectedGoal.value != null &&
                  !validGoalIds.contains(selectedGoal.value)) {
                selectedGoal.value = null;
              }
            });
      });
      return sub.cancel;
    }, const []);

    useEffect(() {
      loadCategoriesForScope(selectedGroupId.value);
      DBService.instance
          .getAccountsWithSavings(groupId: selectedGroupId.value)
          .then((a) {
            final normalized = normalizeAccounts(a);
            accounts.value = normalized;
            final validIds = normalized.map((e) => e.id).toSet();
            if (selectedAccount.value != null &&
                !validIds.contains(selectedAccount.value)) {
              selectedAccount.value = null;
            }
            if (selectedToAccount.value != null &&
                !validIds.contains(selectedToAccount.value)) {
              selectedToAccount.value = null;
            }
          });
      DBService.instance
          .getGoals(
            activeOnly: false,
            groupId: selectedGroupId.value,
            scope: selectedGroupId.value == null ? 'personal' : 'group',
          )
          .then((g) {
            goals.value = g;
            final validGoalIds = g.map((e) => e.id).toSet();
            if (selectedGoal.value != null &&
                !validGoalIds.contains(selectedGoal.value)) {
              selectedGoal.value = null;
            }
          });
      return null;
    }, [selectedGroupId.value]);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(() async {
          if (manualTourStarted.value) return;
          final appTourDone = await TutorialService.instance
              .hasCompletedInteractiveAppTour();
          if (!appTourDone) return;
          final completed = await TutorialService.instance
              .hasCompletedTransactionTutorial();
          if (completed) return;
          final showcaseCtx = manualShowcaseContext.value;
          if (showcaseCtx == null || !context.mounted) return;
          manualTourStarted.value = true;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          if (!context.mounted) return;
          ShowCaseWidget.of(showcaseCtx).startShowCase([
            walletFilterShowcaseKey,
            typeShowcaseKey,
            categoryShowcaseKey,
            accountShowcaseKey,
            saveButtonShowcaseKey,
          ]);
        }());
      });
      return null;
    }, [manualShowcaseContext.value, categories.value.length]);

    // Update formatted amount when text changes
    void updateFormattedAmount(String value) {
      final raw = value.replaceAll(RegExp(r'[^0-9]'), '');
      if (raw.isEmpty) {
        formattedAmount.value = '0';
      } else {
        final amount = double.tryParse(raw) ?? 0;
        formattedAmount.value = nf.format(amount);
      }
    }

    double parseLooseAmount(String input) {
      final text = input.toLowerCase().replaceAll('.', '').trim();
      final m = RegExp(
        r'(\d+(?:[.,]\d+)?)\s*(rb|ribu|jt|juta|k|m)?',
      ).firstMatch(text);
      if (m == null) return 0.0;
      final base =
          double.tryParse((m.group(1) ?? '0').replaceAll(',', '.')) ?? 0;
      final unit = m.group(2);
      double multiplier = 1;
      if (unit == 'rb' || unit == 'ribu' || unit == 'k') multiplier = 1000;
      if (unit == 'jt' || unit == 'juta' || unit == 'm') multiplier = 1000000;
      return base * multiplier;
    }

    List<_BatchItemDraft> parseBatchShortcut(
      String input,
      List<Category> expenseCategories,
    ) {
      final chunks = input
          .split(RegExp(r'[,;\n]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final out = <_BatchItemDraft>[];
      for (final raw in chunks) {
        final amount = parseLooseAmount(raw);
        if (amount <= 0) continue;
        final amountMatch = RegExp(
          r'(\d+(?:[.,]\d+)?)\s*(rb|ribu|jt|juta|k|m)?',
          caseSensitive: false,
        ).firstMatch(raw);
        var desc = raw;
        if (amountMatch != null) {
          desc = raw.replaceFirst(amountMatch.group(0) ?? '', '').trim();
        }
        if (desc.isEmpty) desc = raw;

        String? categoryId;
        final descLower = desc.toLowerCase();
        for (final c in expenseCategories) {
          if (descLower.contains(c.name.toLowerCase())) {
            categoryId = c.id;
            break;
          }
        }

        out.add(
          _BatchItemDraft(
            localId: const Uuid().v4(),
            categoryId: categoryId,
            description: desc,
            amountText: amount.round().toString(),
            accountId: null,
          ),
        );
      }
      return out;
    }

    Future<void> _saveTransaction() async {
      if (isLoading.value) return;
      final availableAccountsLocal = normalizeAccounts(accounts.value);
      final isExpenseBatch =
          transactionType.value == 'expense' && isBatchMode.value;

      double parseAmountText(String rawInput) {
        final clean = rawInput.replaceAll(RegExp(r'[^0-9]'), '');
        return double.tryParse(clean) ?? 0.0;
      }

      if (isExpenseBatch) {
        final validItems = batchItems.value
            .where(
              (item) =>
                  item.categoryId != null &&
                  parseAmountText(item.amountText) > 0,
            )
            .toList();
        if (validItems.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Tambahkan minimal 1 item pengeluaran yang valid'),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        isLoading.value = true;
        try {
          double total = 0.0;
          for (final item in validItems) {
            final amount = parseAmountText(item.amountText);
            total += amount;
            final sourceAccountId = item.accountId ?? selectedAccount.value;
            final isVirtual =
                sourceAccountId != null &&
                DBService.instance.isVirtualUnassignedAccountId(
                  sourceAccountId,
                );
            final persistedAccountId = isVirtual ? null : sourceAccountId;
            final categoryName = categories.value
                .firstWhere(
                  (c) => c.id == item.categoryId,
                  orElse: () => Category(
                    id: item.categoryId ?? '',
                    name: '-',
                    type: 'expense',
                    createdAt: DateTime.now(),
                  ),
                )
                .name;

            final tx = TransactionModel(
              id: const Uuid().v4(),
              amount: amount,
              currency: 'IDR',
              date: selectedDate.value,
              createdAt: DateTime.now(),
              isIncome: false,
              type: 'expense',
              category: categoryName,
              description: item.description.trim().isEmpty
                  ? (descriptionCtrl.text.trim().isEmpty
                        ? null
                        : descriptionCtrl.text.trim())
                  : item.description.trim(),
              accountId: persistedAccountId,
              scope: selectedGroupId.value == null ? 'personal' : 'group',
              groupId: selectedGroupId.value,
            );

            await DBService.instance.insertTransaction(tx);

            if (persistedAccountId != null) {
              final acc = await DBService.instance.getAccount(
                persistedAccountId,
              );
              if (acc != null) {
                await DBService.instance.updateAccountBalance(
                  acc.id,
                  acc.balance - amount,
                );
              }
            }

            try {
              await AutoSyncService.instance.syncTransaction(tx);
            } catch (_) {}
          }

          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.white),
                  const SizedBox(width: 12),
                  Text(
                    '${validItems.length} transaksi disimpan (Rp ${nf.format(total)})',
                  ),
                ],
              ),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );

          amountCtrl.clear();
          descriptionCtrl.clear();
          formattedAmount.value = '0';
          selectedCategory.value = null;
          selectedAccount.value = null;
          selectedToAccount.value = null;
          selectedGoal.value = null;
          selectedDate.value = DateTime.now();
          batchItems.value = [_BatchItemDraft.empty()];
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Gagal menyimpan batch: $e'),
                backgroundColor: Colors.red,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        } finally {
          if (context.mounted) {
            isLoading.value = false;
          }
        }
        return;
      }

      final raw = amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
      final amount = double.tryParse(raw) ?? 0.0;

      if (amount <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Masukkan jumlah yang valid'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (transactionType.value != 'transfer' &&
          selectedCategory.value == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pilih kategori terlebih dahulu'),
            backgroundColor: Colors.orange,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (transactionType.value == 'transfer') {
        if (selectedAccount.value == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pilih akun sumber transfer'),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (selectedToAccount.value == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pilih akun tujuan transfer'),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (selectedAccount.value == selectedToAccount.value) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Akun sumber dan tujuan tidak boleh sama'),
              backgroundColor: Colors.orange,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
      }

      isLoading.value = true;
      debugPrint(
        '💾 [ManualTx] Save started - Type: ${transactionType.value}, Amount: $amount, GroupId: ${selectedGroupId.value}',
      );
      final id = const Uuid().v4();

      // Handle transfer type
      if (transactionType.value == 'transfer') {
        final fromAcc = availableAccountsLocal.firstWhere(
          (a) => a.id == selectedAccount.value,
        );
        final toAcc = availableAccountsLocal.firstWhere(
          (a) => a.id == selectedToAccount.value,
        );
        final fromIsVirtual = DBService.instance.isVirtualUnassignedAccountId(
          fromAcc.id,
        );
        final toIsVirtual = DBService.instance.isVirtualUnassignedAccountId(
          toAcc.id,
        );
        final fromAccountId = fromIsVirtual ? null : selectedAccount.value;
        final toAccountId = toIsVirtual ? null : selectedToAccount.value;

        // Create transfer out transaction (from account)
        final transferOut = TransactionModel(
          id: id,
          amount: amount,
          currency: 'IDR',
          date: selectedDate.value,
          createdAt: DateTime.now(),
          isIncome: false,
          type: 'transfer_out',
          category: 'Transfer',
          description:
              'Transfer ke ${toAcc.name}${descriptionCtrl.text.isNotEmpty ? ' - ${descriptionCtrl.text}' : ''}',
          accountId: fromAccountId,
          scope: selectedGroupId.value == null ? 'personal' : 'group',
          groupId: selectedGroupId.value,
        );

        // Create transfer in transaction (to account)
        final transferIn = TransactionModel(
          id: const Uuid().v4(),
          amount: amount,
          currency: 'IDR',
          date: selectedDate.value,
          createdAt: DateTime.now(),
          isIncome: true,
          type: 'transfer_in',
          category: 'Transfer',
          description:
              'Transfer dari ${fromAcc.name}${descriptionCtrl.text.isNotEmpty ? ' - ${descriptionCtrl.text}' : ''}',
          accountId: toAccountId,
          scope: selectedGroupId.value == null ? 'personal' : 'group',
          groupId: selectedGroupId.value,
        );

        try {
          await DBService.instance.insertTransaction(transferOut);
          await DBService.instance.insertTransaction(transferIn);

          // Update account balances
          if (!fromIsVirtual) {
            await DBService.instance.updateAccountBalance(
              selectedAccount.value!,
              fromAcc.balance - amount,
            );
          }
          if (!toIsVirtual) {
            await DBService.instance.updateAccountBalance(
              selectedToAccount.value!,
              toAcc.balance + amount,
            );
          }

          // Auto-sync to cloud
          try {
            await AutoSyncService.instance.syncTransaction(transferOut);
            await AutoSyncService.instance.syncTransaction(transferIn);
          } catch (_) {}

          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Row(
                children: [
                  Icon(Icons.check_circle, color: Colors.white),
                  SizedBox(width: 12),
                  Text('Transfer berhasil disimpan'),
                ],
              ),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
            ),
          );
          // Reset form
          amountCtrl.clear();
          descriptionCtrl.clear();
          formattedAmount.value = '0';
          selectedCategory.value = null;
          selectedAccount.value = null;
          selectedToAccount.value = null;
          transactionType.value = 'expense';
          selectedDate.value = DateTime.now();
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Gagal menyimpan: $e'),
                backgroundColor: Colors.red,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        } finally {
          if (context.mounted) {
            isLoading.value = false;
          }
        }
        return;
      }

      // Handle savings account withdrawal
      String? actualAccountId = selectedAccount.value;
      String? actualGoalId = selectedGoal.value;

      // Virtual unassigned account is UI-only and must not be persisted as FK.
      if (actualAccountId != null &&
          DBService.instance.isVirtualUnassignedAccountId(actualAccountId)) {
        actualAccountId = null;
      }

      if (selectedAccount.value != null &&
          selectedAccount.value!.startsWith('saving_')) {
        // Extract goal ID from virtual savings account
        final goalId = selectedAccount.value!.replaceFirst('saving_', '');
        actualAccountId = null; // No physical account
        actualGoalId = goalId; // Link to the goal
      }

      final categoryName = categories.value
          .firstWhere(
            (c) => c.id == selectedCategory.value,
            orElse: () => Category(
              id: selectedCategory.value ?? '',
              name: selectedCategory.value ?? '-',
              type: transactionType.value,
              createdAt: DateTime.now(),
            ),
          )
          .name;

      // If goal selected, override type based on transactionType (income=deposit, expense=withdrawal)
      String actualType = transactionType.value;
      bool actualIsIncome = transactionType.value == 'income';

      if (actualGoalId != null) {
        // Goal transaction: always use income/expense type (not 'saving')
        actualType = transactionType.value == 'income' ? 'income' : 'expense';
        actualIsIncome = transactionType.value == 'income';
      }

      final tx = TransactionModel(
        id: id,
        amount: amount,
        currency: 'IDR',
        date: selectedDate.value,
        createdAt: DateTime.now(),
        isIncome: actualIsIncome,
        type: actualType,
        category: categoryName,
        description: descriptionCtrl.text.isEmpty ? null : descriptionCtrl.text,
        accountId: actualAccountId,
        goalId: actualGoalId,
        scope: selectedGroupId.value == null ? 'personal' : 'group',
        groupId: selectedGroupId.value,
      );

      try {
        debugPrint('📝 [ManualTx] Inserting transaction to DB...');
        await DBService.instance.insertTransaction(tx);
        debugPrint('✅ [ManualTx] Transaction inserted successfully');

        // Update account balance for regular accounts (non-goal)
        // CRITICAL: Skip if goal selected - goal sync will handle account update
        if (actualAccountId != null &&
            actualGoalId == null &&
            !actualAccountId.startsWith('saving_')) {
          try {
            debugPrint(
              '💰 [ManualTx] Updating account balance for: $actualAccountId',
            );
            final acc = await DBService.instance.getAccount(actualAccountId);
            if (acc != null) {
              final delta = transactionType.value == 'income'
                  ? amount
                  : -amount;
              await DBService.instance.updateAccountBalance(
                acc.id,
                acc.balance + delta,
              );
              debugPrint('✅ [ManualTx] Account balance updated');
            }
          } catch (e) {
            debugPrint('❌ [ManualTx] Account balance update error: $e');
          }
        }

        // For savings account (goal), update goal progress AND linked account
        if (actualGoalId != null) {
          try {
            debugPrint(
              '🎯 [ManualTx] Updating goal progress for: $actualGoalId',
            );
            final goal = await DBService.instance.getGoal(actualGoalId);
            if (goal != null) {
              final goalDelta = transactionType.value == 'income'
                  ? amount
                  : -amount;
              // Use DBService method so realtime/group publish + notification stays consistent.
              await DBService.instance.updateGoalProgress(goal.id, goalDelta);
              debugPrint('✅ [ManualTx] Goal progress updated');
            }
          } catch (e) {
            debugPrint('❌ [ManualTx] Goal progress update error: $e');
          }
        }

        // Auto-sync to cloud (with timeout to prevent hang)
        try {
          debugPrint(
            '🔄 [ManualTx] Starting auto-sync for groupId: ${selectedGroupId.value}',
          );
          await AutoSyncService.instance
              .syncTransaction(tx)
              .timeout(
                const Duration(seconds: 5),
                onTimeout: () {
                  debugPrint(
                    '⚠️ [ManualTx] Auto-sync timeout, continuing anyway',
                  );
                },
              );
          debugPrint('✅ [ManualTx] Auto-sync completed');
        } catch (e) {
          debugPrint('❌ [ManualTx] Auto-sync error: $e');
        }

        if (!context.mounted) return;
        debugPrint(
          '🎉 [ManualTx] Transaction saved successfully, showing success message',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 12),
                Text('Transaksi berhasil disimpan'),
              ],
            ),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );
        // Reset form instead of popping, since this screen is part of the main tab
        amountCtrl.clear();
        descriptionCtrl.clear();
        formattedAmount.value = '0';
        selectedCategory.value = null;
        selectedAccount.value = null;
        selectedGoal.value = null;
        transactionType.value = 'expense';
        selectedDate.value = DateTime.now();
      } catch (e) {
        debugPrint('❌ [ManualTx] Save transaction error: $e');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Gagal menyimpan: $e'),
              backgroundColor: Colors.red,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } finally {
        debugPrint(
          '🏁 [ManualTx] Save transaction completed, resetting loading state',
        );
        if (context.mounted) {
          isLoading.value = false;
        }
      }
    }

    // Filtered lists
    final availableAccounts = normalizeAccounts(accounts.value);
    final isExpenseBatch =
        transactionType.value == 'expense' && isBatchMode.value;

    final filteredCategories = <Category>[
      for (final c in categories.value)
        if (c.type == transactionType.value) c,
    ];
    final filteredGoals = goals.value.where((g) {
      if (selectedGroupId.value == null) return g.groupId == null;
      return g.groupId == selectedGroupId.value;
    }).toList();

    // Calculate amount for preview
    final rawAmount = amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
    final previewAmount = double.tryParse(rawAmount) ?? 0.0;
    final batchTotal = batchItems.value.fold<double>(0.0, (sum, item) {
      final raw = item.amountText.replaceAll(RegExp(r'[^0-9]'), '');
      return sum + (double.tryParse(raw) ?? 0.0);
    });

    // Get selected category name
    String? selectedCategoryName;
    if (selectedCategory.value != null) {
      final cat = categories.value
          .where((c) => c.id == selectedCategory.value)
          .firstOrNull;
      selectedCategoryName = cat?.name;
    }

    final typeVisual = _transactionTypeVisual(transactionType.value);
    final canShowPreview = isExpenseBatch
        ? batchTotal > 0
        : (previewAmount > 0 &&
              (transactionType.value == 'transfer' ||
                  selectedCategory.value != null));

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markTransactionTutorialCompleted();
      },
      builder: (showcaseContext) {
        manualShowcaseContext.value = showcaseContext;
        return Scaffold(
          backgroundColor: cs.surfaceContainerLow,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Input Transaksi'),
            elevation: 0,
            actions: [
              HintIcon(
                title: 'Input Transaksi Manual',
                message:
                    'Isi nominal, pilih jenis, lalu tentukan akun/kategori. '
                    'Opsi lanjutan (target, catatan, tanggal) bisa dibuka bila perlu.',
                icon: Icons.help_outline,
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: Showcase(
                key: saveButtonShowcaseKey,
                title: 'Simpan Transaksi',
                description:
                    'Satu tombol untuk validasi form, simpan lokal, dan trigger sinkronisasi/realtime sesuai konteks.',
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: isLoading.value ? null : _saveTransaction,
                    child: isLoading.value
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: cs.onSurface.withValues(alpha: 0.5),
                            ),
                          )
                        : Text(
                            canShowPreview
                                ? 'Simpan ${typeVisual.label.toLowerCase()} · ${formatRupiah(isExpenseBatch ? batchTotal : previewAmount)}'
                                : 'Simpan transaksi',
                          ),
                  ),
                ),
              ),
            ),
          ),
          body: GestureDetector(
            onTap: () => FocusScope.of(context).unfocus(),
            child: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Showcase(
                      key: typeShowcaseKey,
                      title: 'Jenis Transaksi',
                      description:
                          'Tentukan tipe transaksi. Untuk pengeluaran, mode Batch bisa dipakai untuk banyak item sekaligus.',
                      child: _SectionCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  typeVisual.icon,
                                  size: 18,
                                  color: _accentFor(context, typeVisual.color),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  typeVisual.label,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: _accentFor(
                                      context,
                                      typeVisual.color,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  DateFormat(
                                    'dd MMM yyyy',
                                    'id',
                                  ).format(selectedDate.value),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (!isExpenseBatch) ...[
                              TextField(
                                controller: amountCtrl,
                                decoration: InputDecoration(
                                  hintText: '0',
                                  hintStyle: TextStyle(
                                    color: cs.outline,
                                    fontSize: 34,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  prefixText: 'Rp ',
                                  prefixStyle: TextStyle(
                                    color: cs.onSurface,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                ),
                                onChanged: updateFormattedAmount,
                              ),
                              Text(
                                formattedAmount.value,
                                style: TextStyle(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    for (final add in const [
                                      10000,
                                      50000,
                                      100000,
                                      500000,
                                    ])
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: ActionChip(
                                          label: Text(
                                            '+${add >= 1000000 ? '${add ~/ 1000000}jt' : '${add ~/ 1000}rb'}',
                                          ),
                                          onPressed: () {
                                            final cur =
                                                int.tryParse(
                                                  amountCtrl.text.replaceAll(
                                                    RegExp(r'[^0-9]'),
                                                    '',
                                                  ),
                                                ) ??
                                                0;
                                            final next = (cur + add).toString();
                                            amountCtrl.value = TextEditingValue(
                                              text: next,
                                              selection:
                                                  TextSelection.collapsed(
                                                    offset: next.length,
                                                  ),
                                            );
                                            updateFormattedAmount(next);
                                          },
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Text(
                                'Rp ${nf.format(batchTotal)}',
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Total otomatis dari seluruh item pengeluaran',
                                style: TextStyle(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Showcase(
                      key: walletFilterShowcaseKey,
                      title: 'Filter Dompet',
                      description:
                          'Pilih konteks Personal atau Grup sebelum input transaksi agar data masuk ke dompet yang tepat.',
                      child: _SectionCard(
                        child: DropdownButtonFormField<String?>(
                          value: selectedGroupId.value,
                          decoration: _fieldDecoration(
                            context,
                            label: 'Ruang Catatan',
                            prefix: const Icon(
                              Icons.group_work_outlined,
                              size: 18,
                            ),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('Personal'),
                            ),
                            ...groups.value.map(
                              (g) => DropdownMenuItem(
                                value: g.id,
                                child: Text(g.name),
                              ),
                            ),
                          ],
                          onChanged: (v) => selectedGroupId.value = v,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Jenis Transaksi',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _TypePill(
                                label: 'Pemasukan',
                                icon: Icons.south_west_rounded,
                                selected: transactionType.value == 'income',
                                color: const Color(0xFF16803A),
                                onTap: () {
                                  transactionType.value = 'income';
                                  selectedCategory.value = null;
                                  isBatchMode.value = false;
                                },
                              ),
                              _TypePill(
                                label: 'Pengeluaran',
                                icon: Icons.north_east_rounded,
                                selected: transactionType.value == 'expense',
                                color: const Color(0xFFB42318),
                                onTap: () {
                                  transactionType.value = 'expense';
                                  selectedCategory.value = null;
                                },
                              ),
                              _TypePill(
                                label: 'Tabungan',
                                icon: Icons.savings_outlined,
                                selected: transactionType.value == 'saving',
                                color: const Color(0xFF155EEF),
                                onTap: () {
                                  transactionType.value = 'saving';
                                  selectedCategory.value = null;
                                  isBatchMode.value = false;
                                },
                              ),
                              _TypePill(
                                label: 'Investasi',
                                icon: Icons.trending_up_rounded,
                                selected: transactionType.value == 'investment',
                                color: const Color(0xFF7A3E9D),
                                onTap: () {
                                  transactionType.value = 'investment';
                                  selectedCategory.value = null;
                                  isBatchMode.value = false;
                                },
                              ),
                              _TypePill(
                                label: 'Transfer',
                                icon: Icons.swap_horiz_rounded,
                                selected: transactionType.value == 'transfer',
                                color: const Color(0xFF0F766E),
                                onTap: () {
                                  transactionType.value = 'transfer';
                                  selectedCategory.value = null;
                                  isBatchMode.value = false;
                                },
                              ),
                            ],
                          ),
                          if (transactionType.value == 'expense') ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  label: const Text('Single'),
                                  selected: !isBatchMode.value,
                                  onSelected: (_) => isBatchMode.value = false,
                                ),
                                ChoiceChip(
                                  label: const Text('Batch (multi item)'),
                                  selected: isBatchMode.value,
                                  onSelected: (_) {
                                    isBatchMode.value = true;
                                    if (batchItems.value.isEmpty) {
                                      batchItems.value = [
                                        _BatchItemDraft.empty(),
                                      ];
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (transactionType.value != 'transfer' && !isExpenseBatch)
                      Showcase(
                        key: categoryShowcaseKey,
                        title: 'Kategori',
                        description:
                            'Kategori difilter otomatis sesuai tipe transaksi dan dompet aktif.',
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Kategori',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (filteredCategories.isEmpty)
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: cs.tertiaryContainer,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    'Belum ada kategori untuk tipe ini.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: cs.onTertiaryContainer,
                                    ),
                                  ),
                                )
                              else
                                InkWell(
                                  onTap: () async {
                                    final selected =
                                        await showSearch<Category?>(
                                          context: context,
                                          delegate: CategorySearchDelegate(
                                            categories: filteredCategories,
                                            selectedId: selectedCategory.value,
                                          ),
                                        );
                                    if (selected != null) {
                                      selectedCategory.value = selected.id;
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(10),
                                  child: InputDecorator(
                                    decoration: _fieldDecoration(
                                      context,
                                      hint: 'Pilih kategori',
                                      prefix: Icon(
                                        selectedCategoryName == null
                                            ? Icons.category_outlined
                                            : _getCategoryIcon(
                                                selectedCategoryName,
                                              ),
                                        size: 18,
                                      ),
                                    ),
                                    child: Text(
                                      selectedCategoryName ?? 'Pilih kategori',
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: selectedCategoryName == null
                                            ? cs.outline
                                            : cs.onSurface,
                                        fontWeight: selectedCategoryName == null
                                            ? FontWeight.w400
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (transactionType.value != 'transfer' && !isExpenseBatch)
                      const SizedBox(height: 12),
                    Showcase(
                      key: accountShowcaseKey,
                      title: 'Sumber Dana',
                      description:
                          'Pilih akun sumber agar saldo akun ter-update otomatis saat transaksi disimpan.',
                      child: _SectionCard(
                        child: DropdownButtonFormField<String?>(
                          value: selectedAccount.value,
                          decoration: _fieldDecoration(
                            context,
                            label: transactionType.value == 'transfer'
                                ? 'Akun Sumber'
                                : isExpenseBatch
                                ? 'Sumber Dana Default (opsional)'
                                : 'Sumber Dana (opsional)',
                            prefix: const Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 18,
                            ),
                          ),
                          items: [
                            if (transactionType.value != 'transfer')
                              const DropdownMenuItem(
                                value: null,
                                child: Text('Tidak dipilih'),
                              ),
                            ...availableAccounts.map(
                              (a) => DropdownMenuItem(
                                value: a.id,
                                child: Text(
                                  a.scope == 'personal'
                                      ? '👤 ${a.name}'
                                      : '👥 ${a.name}',
                                ),
                              ),
                            ),
                          ],
                          onChanged: (v) => selectedAccount.value = v,
                        ),
                      ),
                    ),
                    if (isExpenseBatch) ...[
                      const SizedBox(height: 12),
                      Showcase(
                        key: batchShowcaseKey,
                        title: 'Batch Pengeluaran',
                        description:
                            'Input banyak item sekaligus, termasuk parse cepat dari format seperti "telor 5rb, jajan 10rb".',
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Item Pengeluaran',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: batchQuickInputCtrl,
                                decoration: _fieldDecoration(
                                  context,
                                  label: 'Paste cepat',
                                  hint:
                                      'Contoh: telor 5rb, jajan 10rb, mie ayam 10rb',
                                  prefix: const Icon(
                                    Icons.paste_outlined,
                                    size: 18,
                                  ),
                                ),
                                minLines: 1,
                                maxLines: 2,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      final parsed = parseBatchShortcut(
                                        batchQuickInputCtrl.text,
                                        filteredCategories,
                                      );
                                      if (parsed.isEmpty) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Format belum terbaca. Contoh: telor 5rb, jajan 10rb',
                                            ),
                                            backgroundColor: Colors.orange,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                        return;
                                      }
                                      batchItems.value = parsed;
                                      batchQuickInputCtrl.clear();
                                    },
                                    icon: const Icon(Icons.auto_awesome),
                                    label: const Text('Parse cepat'),
                                  ),
                                  Text(
                                    'Tip: pisahkan item pakai koma.',
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ...batchItems.value.asMap().entries.map((entry) {
                                final index = entry.key;
                                final item = entry.value;
                                final itemAmount =
                                    double.tryParse(
                                      item.amountText.replaceAll(
                                        RegExp(r'[^0-9]'),
                                        '',
                                      ),
                                    ) ??
                                    0.0;
                                return Padding(
                                  padding: EdgeInsets.only(
                                    bottom: index == batchItems.value.length - 1
                                        ? 0
                                        : 10,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: cs.surfaceContainerLow,
                                      border: Border.all(
                                        color: cs.outlineVariant,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              'Item ${index + 1}',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                color: cs.onSurface,
                                              ),
                                            ),
                                            const Spacer(),
                                            if (batchItems.value.length > 1)
                                              IconButton(
                                                tooltip: 'Hapus item',
                                                onPressed: () {
                                                  final next =
                                                      List<
                                                        _BatchItemDraft
                                                      >.from(batchItems.value);
                                                  next.removeAt(index);
                                                  batchItems.value = next;
                                                },
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        DropdownButtonFormField<String?>(
                                          value: item.categoryId,
                                          decoration: _fieldDecoration(
                                            context,
                                            label: 'Kategori',
                                            prefix: const Icon(
                                              Icons.category_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          items: [
                                            const DropdownMenuItem(
                                              value: null,
                                              child: Text('Pilih kategori'),
                                            ),
                                            ...filteredCategories.map(
                                              (c) => DropdownMenuItem(
                                                value: c.id,
                                                child: Text(c.name),
                                              ),
                                            ),
                                          ],
                                          onChanged: (v) {
                                            final next =
                                                List<_BatchItemDraft>.from(
                                                  batchItems.value,
                                                );
                                            next[index] = next[index].copyWith(
                                              categoryId: v,
                                            );
                                            batchItems.value = next;
                                          },
                                        ),
                                        const SizedBox(height: 8),
                                        TextFormField(
                                          key: ValueKey(
                                            'batch_desc_${item.localId}',
                                          ),
                                          initialValue: item.description,
                                          decoration: _fieldDecoration(
                                            context,
                                            label: 'Catatan item (opsional)',
                                            prefix: const Icon(
                                              Icons.notes_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          onChanged: (v) {
                                            final next =
                                                List<_BatchItemDraft>.from(
                                                  batchItems.value,
                                                );
                                            next[index] = next[index].copyWith(
                                              description: v,
                                            );
                                            batchItems.value = next;
                                          },
                                        ),
                                        const SizedBox(height: 8),
                                        TextFormField(
                                          key: ValueKey(
                                            'batch_amount_${item.localId}',
                                          ),
                                          initialValue: item.amountText,
                                          keyboardType: TextInputType.number,
                                          inputFormatters: [
                                            FilteringTextInputFormatter
                                                .digitsOnly,
                                          ],
                                          decoration: _fieldDecoration(
                                            context,
                                            label: 'Nominal',
                                            hint: 'Contoh: 5000',
                                            prefix: const Icon(
                                              Icons.payments_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          onChanged: (v) {
                                            final next =
                                                List<_BatchItemDraft>.from(
                                                  batchItems.value,
                                                );
                                            next[index] = next[index].copyWith(
                                              amountText: v,
                                            );
                                            batchItems.value = next;
                                          },
                                          onFieldSubmitted: (v) {
                                            final isLast =
                                                index ==
                                                batchItems.value.length - 1;
                                            final hasAmount = v
                                                .replaceAll(
                                                  RegExp(r'[^0-9]'),
                                                  '',
                                                )
                                                .isNotEmpty;
                                            if (isLast && hasAmount) {
                                              batchItems.value = [
                                                ...batchItems.value,
                                                _BatchItemDraft.empty(),
                                              ];
                                            }
                                          },
                                        ),
                                        const SizedBox(height: 6),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            'Subtotal item: Rp ${nf.format(itemAmount)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: cs.onSurfaceVariant,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        DropdownButtonFormField<String?>(
                                          value: item.accountId,
                                          decoration: _fieldDecoration(
                                            context,
                                            label: 'Akun item (opsional)',
                                            prefix: const Icon(
                                              Icons
                                                  .account_balance_wallet_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          items: [
                                            const DropdownMenuItem(
                                              value: null,
                                              child: Text(
                                                'Pakai sumber dana default',
                                              ),
                                            ),
                                            ...availableAccounts.map(
                                              (a) => DropdownMenuItem(
                                                value: a.id,
                                                child: Text(
                                                  a.scope == 'personal'
                                                      ? '👤 ${a.name}'
                                                      : '👥 ${a.name}',
                                                ),
                                              ),
                                            ),
                                          ],
                                          onChanged: (v) {
                                            final next =
                                                List<_BatchItemDraft>.from(
                                                  batchItems.value,
                                                );
                                            next[index] = next[index].copyWith(
                                              accountId: v,
                                            );
                                            batchItems.value = next;
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: () {
                                  batchItems.value = [
                                    ...batchItems.value,
                                    _BatchItemDraft.empty(),
                                  ];
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('Tambah Item'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (transactionType.value == 'transfer') ...[
                      const SizedBox(height: 12),
                      _SectionCard(
                        child: DropdownButtonFormField<String?>(
                          value: selectedToAccount.value,
                          decoration: _fieldDecoration(
                            context,
                            label: 'Akun Tujuan',
                            prefix: const Icon(
                              Icons.account_balance_outlined,
                              size: 18,
                            ),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('Pilih akun tujuan'),
                            ),
                            ...availableAccounts
                                .where((a) => a.id != selectedAccount.value)
                                .map(
                                  (a) => DropdownMenuItem(
                                    value: a.id,
                                    child: Text(
                                      a.scope == 'personal'
                                          ? '👤 ${a.name}'
                                          : '👥 ${a.name}',
                                    ),
                                  ),
                                ),
                          ],
                          onChanged: (v) => selectedToAccount.value = v,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: () => showAdvanced.value = !showAdvanced.value,
                      icon: Icon(
                        showAdvanced.value
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                      ),
                      label: Text(
                        showAdvanced.value
                            ? 'Sembunyikan opsi lanjutan'
                            : 'Tampilkan opsi lanjutan',
                      ),
                    ),
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: Column(
                        children: [
                          if (transactionType.value == 'saving' ||
                              transactionType.value == 'investment')
                            _SectionCard(
                              child: DropdownButtonFormField<String?>(
                                value: selectedGoal.value,
                                decoration: _fieldDecoration(
                                  context,
                                  label: 'Target / Goals (opsional)',
                                  prefix: const Icon(
                                    Icons.flag_outlined,
                                    size: 18,
                                  ),
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('Tidak dihubungkan ke target'),
                                  ),
                                  ...filteredGoals.map(
                                    (g) => DropdownMenuItem(
                                      value: g.id,
                                      child: Text(g.name),
                                    ),
                                  ),
                                ],
                                onChanged: (v) => selectedGoal.value = v,
                              ),
                            ),
                          if (transactionType.value == 'saving' ||
                              transactionType.value == 'investment')
                            const SizedBox(height: 12),
                          _SectionCard(
                            child: TextField(
                              controller: descriptionCtrl,
                              maxLines: 2,
                              decoration: _fieldDecoration(
                                context,
                                label: 'Catatan (opsional)',
                                hint: 'Contoh: beli kebutuhan dapur',
                                prefix: const Icon(
                                  Icons.notes_outlined,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _SectionCard(
                            child: InkWell(
                              onTap: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: selectedDate.value,
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime.now().add(
                                    const Duration(days: 365),
                                  ),
                                  locale: const Locale('id'),
                                );
                                if (picked != null) {
                                  selectedDate.value = picked;
                                }
                              },
                              borderRadius: BorderRadius.circular(10),
                              child: InputDecorator(
                                decoration: _fieldDecoration(
                                  context,
                                  label: 'Tanggal transaksi',
                                  prefix: const Icon(
                                    Icons.calendar_today_outlined,
                                    size: 18,
                                  ),
                                ),
                                child: Text(
                                  DateFormat(
                                    'EEEE, dd MMMM yyyy',
                                    'id',
                                  ).format(selectedDate.value),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      crossFadeState: showAdvanced.value
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 180),
                    ),
                    if (canShowPreview) ...[
                      const SizedBox(height: 12),
                      _SectionCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Ringkasan',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _SummaryRow(
                              label: 'Tipe',
                              value: typeVisual.label,
                              color: cs.onSurface,
                            ),
                            const SizedBox(height: 8),
                            _SummaryRow(
                              label: 'Kategori',
                              value: isExpenseBatch
                                  ? '${batchItems.value.length} item pengeluaran'
                                  : transactionType.value == 'transfer'
                                  ? 'Transfer antar akun'
                                  : (selectedCategoryName ?? '-'),
                              color: cs.onSurface,
                            ),
                            const SizedBox(height: 8),
                            _SummaryRow(
                              label: 'Jumlah',
                              value:
                                  'Rp ${nf.format(isExpenseBatch ? batchTotal : previewAmount)}',
                              color: cs.onSurface,
                              isAmount: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  IconData _getCategoryIcon(String categoryName) {
    final name = categoryName.toLowerCase();
    if (name.contains('makanan') || name.contains('makan')) {
      return Icons.restaurant;
    }
    if (name.contains('transport')) return Icons.directions_car;
    if (name.contains('belanja')) return Icons.shopping_cart;
    if (name.contains('hiburan')) return Icons.movie;
    if (name.contains('kesehatan')) return Icons.local_hospital;
    if (name.contains('pendidikan')) return Icons.school;
    if (name.contains('tagihan')) return Icons.receipt;
    if (name.contains('gaji')) return Icons.account_balance_wallet;
    if (name.contains('bonus')) return Icons.card_giftcard;
    if (name.contains('investasi')) return Icons.trending_up;
    if (name.contains('tabungan')) return Icons.savings;
    return Icons.category;
  }
}

InputDecoration _fieldDecoration(
  BuildContext context, {
  String? label,
  String? hint,
  Widget? prefix,
}) {
  final cs = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: label,
    hintText: hint,
    prefixIcon: prefix,
    filled: true,
    fillColor: cs.surfaceContainerLow,
    isDense: true,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: cs.outlineVariant),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: cs.outlineVariant),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: cs.primary),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  );
}

/// Type accents are tuned for light surfaces; lift them on dark ones so
/// text and icons keep enough contrast.
Color _accentFor(BuildContext context, Color color) {
  if (Theme.of(context).brightness == Brightness.light) return color;
  return Color.lerp(color, Colors.white, 0.4)!;
}

class _TxTypeVisual {
  final String label;
  final IconData icon;
  final Color color;

  const _TxTypeVisual(this.label, this.icon, this.color);
}

_TxTypeVisual _transactionTypeVisual(String value) {
  switch (value) {
    case 'income':
      return const _TxTypeVisual(
        'Pemasukan',
        Icons.south_west_rounded,
        Color(0xFF16803A),
      );
    case 'saving':
      return const _TxTypeVisual(
        'Tabungan',
        Icons.savings_outlined,
        Color(0xFF155EEF),
      );
    case 'investment':
      return const _TxTypeVisual(
        'Investasi',
        Icons.trending_up_rounded,
        Color(0xFF7A3E9D),
      );
    case 'transfer':
      return const _TxTypeVisual(
        'Transfer',
        Icons.swap_horiz_rounded,
        Color(0xFF0F766E),
      );
    default:
      return const _TxTypeVisual(
        'Pengeluaran',
        Icons.north_east_rounded,
        Color(0xFFB42318),
      );
  }
}

class _SectionCard extends StatelessWidget {
  final Widget child;

  const _SectionCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: child,
    );
  }
}

class _TypePill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _TypePill({
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = _accentFor(context, this.color);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.12)
              : cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? color : cs.outlineVariant,
            width: 1.2,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: selected ? color : cs.onSurfaceVariant, size: 16),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? color : cs.onSurface,
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final bool isAmount;

  const _SummaryRow({
    required this.label,
    required this.value,
    required this.color,
    this.isAmount = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 14, color: color.withValues(alpha: 0.7)),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: isAmount ? 18 : 14,
            fontWeight: isAmount ? FontWeight.bold : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _BatchItemDraft {
  final String localId;
  final String? categoryId;
  final String description;
  final String amountText;
  final String? accountId;

  const _BatchItemDraft({
    required this.localId,
    this.categoryId,
    this.description = '',
    this.amountText = '',
    this.accountId,
  });

  factory _BatchItemDraft.empty() {
    return _BatchItemDraft(localId: const Uuid().v4());
  }

  _BatchItemDraft copyWith({
    String? categoryId,
    bool clearCategory = false,
    String? description,
    String? amountText,
    String? accountId,
    bool clearAccount = false,
  }) {
    return _BatchItemDraft(
      localId: localId,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      description: description ?? this.description,
      amountText: amountText ?? this.amountText,
      accountId: clearAccount ? null : (accountId ?? this.accountId),
    );
  }
}

// Category Search Delegate
class CategorySearchDelegate extends SearchDelegate<Category?> {
  final List<Category> categories;
  final String? selectedId;

  CategorySearchDelegate({required this.categories, this.selectedId});

  @override
  String get searchFieldLabel => 'Cari kategori...';

  @override
  List<Widget> buildActions(BuildContext context) {
    return [
      if (query.isNotEmpty)
        IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
    ];
  }

  @override
  Widget buildLeading(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.arrow_back),
      onPressed: () => close(context, null),
    );
  }

  @override
  Widget buildResults(BuildContext context) {
    return buildSuggestions(context);
  }

  @override
  Widget buildSuggestions(BuildContext context) {
    final filteredCategories = query.isEmpty
        ? categories
        : categories
              .where(
                (cat) => cat.name.toLowerCase().contains(query.toLowerCase()),
              )
              .toList();

    if (filteredCategories.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.search_off,
              size: 64,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'Kategori tidak ditemukan',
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
      itemCount: filteredCategories.length,
      itemBuilder: (context, index) {
        final cat = filteredCategories[index];
        final isSelected = cat.id == selectedId;

        return ListTile(
          leading: Icon(
            _getCategoryIcon(cat.name),
            color: isSelected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          title: Text(
            cat.name,
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              color: isSelected ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
          trailing: isSelected
              ? Icon(
                  Icons.check_circle,
                  color: Theme.of(context).colorScheme.primary,
                )
              : null,
          onTap: () => close(context, cat),
        );
      },
    );
  }

  IconData _getCategoryIcon(String name) {
    final lowerName = name.toLowerCase();
    if (lowerName.contains('makan') || lowerName.contains('food')) {
      return Icons.restaurant;
    } else if (lowerName.contains('transport')) {
      return Icons.directions_car;
    } else if (lowerName.contains('belanja') || lowerName.contains('shop')) {
      return Icons.shopping_bag;
    } else if (lowerName.contains('hiburan') ||
        lowerName.contains('entertainment')) {
      return Icons.movie;
    } else if (lowerName.contains('kesehatan') ||
        lowerName.contains('health')) {
      return Icons.local_hospital;
    } else if (lowerName.contains('pendidikan') ||
        lowerName.contains('education')) {
      return Icons.school;
    } else if (lowerName.contains('tagihan') || lowerName.contains('bill')) {
      return Icons.receipt;
    } else if (lowerName.contains('gaji') || lowerName.contains('salary')) {
      return Icons.attach_money;
    } else if (lowerName.contains('investasi') ||
        lowerName.contains('invest')) {
      return Icons.trending_up;
    } else if (lowerName.contains('tabungan') || lowerName.contains('saving')) {
      return Icons.savings;
    }
    return Icons.category;
  }
}
