import 'dart:async';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/category_ranking.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:catatan_keuangan_pintar/widgets/space_switcher.dart';
import 'package:showcaseview/showcaseview.dart';

/// Lets the "+" sheet open the form already on Pengeluaran or Pemasukan.
class ManualEntryPreset {
  ManualEntryPreset._();
  static final ValueNotifier<String?> type = ValueNotifier(null);

  /// [t] is 'expense' or 'income'. Notifies even when asked twice in a row.
  static void request(String t) {
    type.value = null;
    type.value = t;
  }
}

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
    final categoryUse = useState<Map<String, int>>({});
    final refreshOnSave = useState<int>(0);
    final accountPickedFor = useState<String?>(null);
    final batchItems = useState<List<_BatchItemDraft>>([
      _BatchItemDraft.empty(),
    ]);

    final categories = useState<List<Category>>([]);
    final accounts = useState<List<Account>>([]);
    final goals = useState<List<Goal>>([]);
    final groups = useState<List<Group>>([]);
    final habitTemplates = useState<List<HabitQuickTemplate>>([]);
    final noteAutoHint = useState<String?>(null);
    final activeCurrency = CurrencyService.instance.spec.value;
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
      final saved = ActiveSpace.instance.groupId.value;
      if (saved != null && gs.any((g) => g.id == saved)) {
        selectedGroupId.value = saved;
      } else {
        selectedGroupId.value = null;
        if (saved != null) await ActiveSpace.instance.select(null);
      }
    }

    // The "+" sheet can ask for a type before this tab is even built.
    useEffect(() {
      void apply() {
        final t = ManualEntryPreset.type.value;
        if (t == null) return;
        transactionType.value = t;
        selectedCategory.value = null;
        if (t != 'expense') isBatchMode.value = false;
      }

      apply();
      ManualEntryPreset.type.addListener(apply);
      return () => ManualEntryPreset.type.removeListener(apply);
    }, const []);

    // Follow the shared "Dicatat ke" choice, so a switch made on the
    // dashboard or in chat is already here when this tab is opened.
    useEffect(() {
      void follow() {
        selectedGroupId.value = ActiveSpace.instance.groupId.value;
      }

      ActiveSpace.instance.groupId.addListener(follow);
      return () => ActiveSpace.instance.groupId.removeListener(follow);
    }, const []);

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

    // Which categories this space uses most, for the quick buttons.
    useEffect(() {
      var cancelled = false;
      DBService.instance
          .getRecentTransactions(300, groupId: selectedGroupId.value)
          .then((txs) {
            if (cancelled) return;
            final type = transactionType.value;
            categoryUse.value = countCategoryUse([
              for (final t in txs)
                if ((t.type ?? (t.isIncome ? 'income' : 'expense')) == type)
                  t.category,
            ]);
            habitTemplates.value =
                SmartSuggestionsService.buildTemplatesFromTransactions(
                  txs,
                  limit: 4,
                );
          });
      return () => cancelled = true;
    }, [selectedGroupId.value, transactionType.value, refreshOnSave.value]);

    // Start on the account used last time in this space (once per space),
    // so most entries need no account tap at all.
    useEffect(() {
      final space = selectedGroupId.value ?? 'personal';
      if (accountPickedFor.value == space || accounts.value.isEmpty) {
        return null;
      }
      accountPickedFor.value = space;
      () async {
        final prefs = await SharedPreferences.getInstance();
        final id = prefs.getString('manual_last_account_$space');
        final valid =
            id != null &&
            !id.startsWith('saving_') &&
            !DBService.instance.isVirtualUnassignedAccountId(id) &&
            accounts.value.any((a) => a.id == id);
        if (valid && selectedAccount.value == null) {
          selectedAccount.value = id;
        }
      }();
      return null;
    }, [selectedGroupId.value, accounts.value.length]);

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
      final parsed = parseFlexibleAmount(value);
      if (parsed == null || parsed <= 0) {
        formattedAmount.value = '0';
      } else {
        formattedAmount.value = formatNumber(parsed);
      }
    }

    double parseLooseAmount(String input) {
      final text = input.toLowerCase().trim();
      final m = RegExp(
        r'(\d+(?:[.,]\d+)?)\s*(rb|ribu|jt|juta|k|m)?\b',
      ).firstMatch(text);
      if (m == null) return 0.0;
      final base = parseFlexibleAmount(m.group(1) ?? '0') ?? 0;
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
            amountText: amount % 1 == 0
                ? amount.toStringAsFixed(0)
                : amount.toStringAsFixed(2),
            accountId: null,
          ),
        );
      }
      return out;
    }

    Future<void> rememberAccount() async {
      final space = selectedGroupId.value ?? 'personal';
      final id = selectedAccount.value;
      final prefs = await SharedPreferences.getInstance();
      if (id == null || id.startsWith('saving_')) {
        await prefs.remove('manual_last_account_$space');
      } else {
        await prefs.setString('manual_last_account_$space', id);
      }
    }

    Future<void> _saveTransaction() async {
      if (isLoading.value) return;
      final availableAccountsLocal = normalizeAccounts(accounts.value);
      final isExpenseBatch =
          transactionType.value == 'expense' && isBatchMode.value;

      double parseAmountText(String rawInput) =>
          parseFlexibleAmount(rawInput) ?? 0.0;

      (String? accountId, String? goalId) resolveAccountTarget(
        String? pickedId,
        String? fallbackGoalId,
      ) {
        if (pickedId == null || pickedId.isEmpty) return (null, fallbackGoalId);
        if (DBService.instance.isVirtualUnassignedAccountId(pickedId)) {
          return (null, fallbackGoalId);
        }
        if (pickedId.startsWith('saving_')) {
          return (null, pickedId.replaceFirst('saving_', ''));
        }
        return (pickedId, fallbackGoalId);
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
            SnackBar(
              content: Text(
                tr(
                  'Tambahkan minimal 1 item pengeluaran yang valid',
                  'Add at least 1 valid expense item',
                ),
              ),
              backgroundColor: cs.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        final skippedCount = batchItems.value.length - validItems.length;

        isLoading.value = true;
        try {
          double total = 0.0;
          for (final item in validItems) {
            final amount = parseAmountText(item.amountText);
            total += amount;
            final sourceAccountId = item.accountId ?? selectedAccount.value;
            final (persistedAccountId, linkedGoalId) = resolveAccountTarget(
              sourceAccountId,
              null,
            );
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
              currency: CurrencyService.instance.code,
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
              goalId: linkedGoalId,
              scope: selectedGroupId.value == null ? 'personal' : 'group',
              groupId: selectedGroupId.value,
            );

            await TransactionRecorder.record(tx);
          }

          if (!context.mounted) return;
          final savedText = tr(
            '${validItems.length} transaksi disimpan (${formatCurrency(total)})',
            '${validItems.length} transactions saved (${formatCurrency(total)})',
          );
          final skippedNote = skippedCount > 0
              ? tr(
                  ' · $skippedCount item kosong dilewati',
                  ' · $skippedCount incomplete skipped',
                )
              : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.white),
                  const SizedBox(width: 12),
                  Expanded(child: Text('$savedText$skippedNote')),
                ],
              ),
              backgroundColor: context.finance.income,
              behavior: SnackBarBehavior.floating,
            ),
          );

          amountCtrl.clear();
          descriptionCtrl.clear();
          formattedAmount.value = '0';
          selectedCategory.value = null;
          selectedToAccount.value = null;
          selectedGoal.value = null;
          selectedDate.value = DateTime.now();
          batchItems.value = [_BatchItemDraft.empty()];
          unawaited(rememberAccount());
          refreshOnSave.value++;
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  '${tr('Gagal menyimpan batch', 'Failed to save batch')}: $e',
                ),
                backgroundColor: cs.error,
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

      final amount = parseAmountText(amountCtrl.text);

      if (amount <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Masukkan jumlah yang valid', 'Enter a valid amount'),
            ),
            backgroundColor: cs.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (transactionType.value != 'transfer' &&
          selectedCategory.value == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Pilih kategori terlebih dahulu', 'Select a category first'),
            ),
            backgroundColor: cs.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (transactionType.value == 'transfer') {
        if (selectedAccount.value == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Pilih akun sumber transfer', 'Select a source account'),
              ),
              backgroundColor: cs.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (selectedToAccount.value == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Pilih akun tujuan transfer',
                  'Select a destination account',
                ),
              ),
              backgroundColor: cs.error,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        if (selectedAccount.value == selectedToAccount.value) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Akun sumber dan tujuan tidak boleh sama',
                  'Source and destination accounts must differ',
                ),
              ),
              backgroundColor: cs.error,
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
        final fromAcc = availableAccountsLocal
            .where((a) => a.id == selectedAccount.value)
            .firstOrNull;
        final toAcc = availableAccountsLocal
            .where((a) => a.id == selectedToAccount.value)
            .firstOrNull;
        if (fromAcc == null || toAcc == null) {
          if (context.mounted) {
            isLoading.value = false;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Akun transfer tidak ditemukan',
                    'Transfer account not found',
                  ),
                ),
                backgroundColor: cs.error,
              ),
            );
          }
          return;
        }
        final (fromAccountId, fromGoalId) = resolveAccountTarget(
          fromAcc.id,
          null,
        );
        final (toAccountId, toGoalId) = resolveAccountTarget(toAcc.id, null);

        // Create transfer out transaction (from account)
        final transferOut = TransactionModel(
          id: id,
          amount: amount,
          currency: CurrencyService.instance.code,
          date: selectedDate.value,
          createdAt: DateTime.now(),
          isIncome: false,
          type: 'transfer_out',
          category: 'Transfer',
          description:
              '${tr('Transfer ke', 'Transfer to')} ${toAcc.name}${descriptionCtrl.text.isNotEmpty ? ' - ${descriptionCtrl.text}' : ''}',
          accountId: fromAccountId,
          goalId: fromGoalId,
          scope: selectedGroupId.value == null ? 'personal' : 'group',
          groupId: selectedGroupId.value,
        );

        // Create transfer in transaction (to account)
        final transferIn = TransactionModel(
          id: const Uuid().v4(),
          amount: amount,
          currency: CurrencyService.instance.code,
          date: selectedDate.value,
          createdAt: DateTime.now(),
          isIncome: true,
          type: 'transfer_in',
          category: 'Transfer',
          description:
              '${tr('Transfer dari', 'Transfer from')} ${fromAcc.name}${descriptionCtrl.text.isNotEmpty ? ' - ${descriptionCtrl.text}' : ''}',
          accountId: toAccountId,
          goalId: toGoalId,
          scope: selectedGroupId.value == null ? 'personal' : 'group',
          groupId: selectedGroupId.value,
        );

        try {
          await TransactionRecorder.record(transferOut);
          await TransactionRecorder.record(transferIn);

          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.white),
                  const SizedBox(width: 12),
                  Text(tr('Transfer berhasil disimpan', 'Transfer saved')),
                ],
              ),
              backgroundColor: context.finance.income,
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
                content: Text(tr('Gagal menyimpan: $e', 'Could not save: $e')),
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

      final (finalAccountId, finalGoalId) = resolveAccountTarget(
        selectedAccount.value,
        selectedGoal.value,
      );
      actualAccountId = finalAccountId;
      actualGoalId = finalGoalId;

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
        // Goal transaction: always use income/expense type (not 'saving').
        // Tabungan and Investasi put money into the goal, so they count as a
        // deposit; only a Pengeluaran takes money out of it.
        final isDeposit =
            transactionType.value == 'income' ||
            transactionType.value == 'saving' ||
            transactionType.value == 'investment';
        actualType = isDeposit ? 'income' : 'expense';
        actualIsIncome = isDeposit;
      }

      final tx = TransactionModel(
        id: id,
        amount: amount,
        currency: CurrencyService.instance.code,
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
        // One shared routine keeps the account balance and goal progress in
        // step, the same as an entry typed in chat.
        await TransactionRecorder.record(tx);

        if (!context.mounted) return;
        debugPrint(
          '🎉 [ManualTx] Transaction saved successfully, showing success message',
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 12),
                Text(tr('Transaksi berhasil disimpan', 'Transaction saved')),
              ],
            ),
            backgroundColor: context.finance.income,
            behavior: SnackBarBehavior.floating,
          ),
        );
        // Reset form instead of popping, since this screen is part of the main tab
        amountCtrl.clear();
        descriptionCtrl.clear();
        formattedAmount.value = '0';
        selectedCategory.value = null;
        selectedGoal.value = null;
        transactionType.value = 'expense';
        selectedDate.value = DateTime.now();
        unawaited(rememberAccount());
        refreshOnSave.value++;
      } catch (e) {
        debugPrint('❌ [ManualTx] Save transaction error: $e');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${tr('Gagal menyimpan', 'Failed to save')}: $e'),
              backgroundColor: cs.error,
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
    final previewAmount = parseFlexibleAmount(amountCtrl.text) ?? 0.0;
    final batchTotal = batchItems.value.fold<double>(
      0.0,
      (sum, item) => sum + (parseFlexibleAmount(item.amountText) ?? 0.0),
    );

    final typeVisual = _transactionTypeVisual(transactionType.value);
    final canShowPreview = isExpenseBatch
        ? batchTotal > 0
        : (previewAmount > 0 &&
              (transactionType.value == 'transfer' ||
                  selectedCategory.value != null));

    void selectType(String type) {
      transactionType.value = type;
      selectedCategory.value = null;
      if (type != 'expense') isBatchMode.value = false;
    }

    final quickCategories = topCategories(
      filteredCategories,
      categoryUse.value,
      keepId: selectedCategory.value,
    );

    bool isDay(int daysAgo) {
      final d = DateTime.now().subtract(Duration(days: daysAgo));
      return DateUtils.isSameDay(selectedDate.value, d);
    }

    void pickDay(int daysAgo) {
      selectedDate.value = DateTime.now().subtract(Duration(days: daysAgo));
    }

    Widget accountDropdown({
      required String label,
      required String? value,
      required bool allowNone,
      required ValueChanged<String?> onChanged,
      String? exclude,
    }) {
      return SearchableDropdown<String?>(
        value: availableAccounts.any((a) => a.id == value) ? value : null,
        decoration: _fieldDecoration(
          context,
          label: label,
          prefix: const Icon(Icons.account_balance_wallet_outlined, size: 18),
        ),
        items: [
          if (allowNone)
            DropdownMenuItem(
              value: null,
              child: Text(tr('Tidak dipilih', 'Not selected')),
            ),
          // "Unassigned" is a view of entries with no account, not a real
          // account, so it is never a place to move money from or to.
          ...availableAccounts
              .where((a) => a.id != exclude && a.type != 'virtual')
              .map(
                (a) => DropdownMenuItem(
                  value: a.id,
                  child: Text(
                    a.scope == 'personal' ? '👤 ${a.name}' : '👥 ${a.name}',
                  ),
                ),
              ),
        ],
        onChanged: onChanged,
      );
    }

    // "Detail" says what is inside it, so you know without opening it.
    final pickedAccount = availableAccounts
        .where((a) => a.id == selectedAccount.value)
        .firstOrNull;
    final detailSummary = showAdvanced.value
        ? tr('Sembunyikan detail', 'Hide details')
        : pickedAccount == null
        ? tr('Detail: akun, catatan', 'Details: account, note')
        : '${tr('Detail', 'Details')} · ${pickedAccount.name}';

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
            title: Text(tr('Input Transaksi', 'Add Transaction')),
            elevation: 0,
            actions: [
              HintIcon(
                title: tr('Input Transaksi Manual', 'Manual Transaction Entry'),
                message: tr(
                  'Pilih Pengeluaran atau Pemasukan, isi nominal, pilih kategori, '
                      'lalu Simpan. Akun, catatan, dan mencatat banyak item sekaligus '
                      'ada di "Detail".',
                  'Pick Expense or Income, enter an amount, select a category, '
                      'then Save. Accounts, notes, and batch items live under "Details".',
                ),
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
                                ? '${tr('Simpan', 'Save')} ${typeVisual.label.toLowerCase()} · ${formatRupiah(isExpenseBatch ? batchTotal : previewAmount)}'
                                : tr('Simpan transaksi', 'Save transaction'),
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
                    // 1. Where it is recorded (same choice on every tab)
                    Showcase(
                      key: walletFilterShowcaseKey,
                      title: 'Dicatat ke',
                      description:
                          'Pilih Pribadi atau grup sebelum mencatat, supaya transaksi masuk ke tempat yang tepat. Pilihan ini sama di semua tab.',
                      child: const SpaceSwitcher(showWhenAlone: true),
                    ),
                    if (habitTemplates.value.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        tr('Kebiasaan cepat', 'Quick repeat'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final h in habitTemplates.value)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ActionChip(
                                  avatar: CoinVloIcon(
                                    h.isIncome
                                        ? CoinVloIconKind.income
                                        : CoinVloIconKind.expense,
                                    size: 16,
                                    color: h.isIncome
                                        ? context.finance.income
                                        : context.finance.expense,
                                  ),
                                  label: Text(h.label),
                                  onPressed: () {
                                    isBatchMode.value = false;
                                    transactionType.value = h.type;
                                    amountCtrl.text =
                                        h.amount.truncateToDouble() == h.amount
                                        ? h.amount.toStringAsFixed(0)
                                        : h.amount.toStringAsFixed(2);
                                    updateFormattedAmount(amountCtrl.text);
                                    if (h.description != null) {
                                      descriptionCtrl.text = h.description!;
                                    }
                                    if (h.category != null) {
                                      final catMatch = categories.value
                                          .where(
                                            (c) =>
                                                c.type == h.type &&
                                                c.name.toLowerCase() ==
                                                    h.category!.toLowerCase(),
                                          )
                                          .firstOrNull;
                                      selectedCategory.value = catMatch?.id;
                                    }
                                    if (h.accountId != null &&
                                        availableAccounts.any(
                                          (a) => a.id == h.accountId,
                                        )) {
                                      selectedAccount.value = h.accountId;
                                    }
                                    noteAutoHint.value = null;
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // 2. Pengeluaran or Pemasukan: the two things most entries are
                    Showcase(
                      key: typeShowcaseKey,
                      title: 'Jenis Transaksi',
                      description:
                          'Pilih Pengeluaran atau Pemasukan. Tabungan, Investasi, dan Transfer ada di bawahnya.',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _TypeButton(
                                  label: tr('Pengeluaran', 'Expense'),
                                  iconKind: CoinVloIconKind.expense,
                                  color: const Color(0xFFB42318),
                                  selected: transactionType.value == 'expense',
                                  onTap: () => selectType('expense'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _TypeButton(
                                  label: tr('Pemasukan', 'Income'),
                                  iconKind: CoinVloIconKind.income,
                                  color: const Color(0xFF16803A),
                                  selected: transactionType.value == 'income',
                                  onTap: () => selectType('income'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                tr('Atau', 'Or'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              for (final other in [
                                (
                                  'saving',
                                  tr('Tabungan', 'Savings'),
                                  CoinVloIconKind.saving,
                                ),
                                (
                                  'investment',
                                  tr('Investasi', 'Investment'),
                                  CoinVloIconKind.investment,
                                ),
                                (
                                  'transfer',
                                  'Transfer',
                                  CoinVloIconKind.transfer,
                                ),
                              ])
                                ChoiceChip(
                                  avatar: CoinVloIcon(
                                    other.$3,
                                    size: 16,
                                    color: transactionType.value == other.$1
                                        ? cs.onSecondaryContainer
                                        : cs.onSurfaceVariant,
                                  ),
                                  label: Text(other.$2),
                                  visualDensity: VisualDensity.compact,
                                  showCheckmark: false,
                                  selected: transactionType.value == other.$1,
                                  onSelected: (_) => selectType(other.$1),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Amount
                    _SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!isExpenseBatch) ...[
                            TextField(
                              controller: amountCtrl,
                              decoration: InputDecoration(
                                hintText: activeCurrency.decimalDigits > 0
                                    ? '0.00'
                                    : '0',
                                hintStyle: TextStyle(
                                  color: cs.outline,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                ),
                                prefixText: activeCurrency.symbol,
                                prefixStyle: TextStyle(
                                  color: cs.onSurface,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                ),
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.,]'),
                                ),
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
                                  for (final add
                                      in activeCurrency.code == 'IDR'
                                          ? const [10000, 50000, 100000, 500000]
                                          : activeCurrency.decimalDigits == 0
                                          ? const [1000, 5000, 10000, 50000]
                                          : const [5, 10, 25, 100])
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: ActionChip(
                                        label: Text(
                                          activeCurrency.code == 'IDR'
                                              ? '+${add >= 1000000 ? '${add ~/ 1000000}jt' : '${add ~/ 1000}rb'}'
                                              : '+${activeCurrency.symbol.trim()}$add',
                                        ),
                                        onPressed: () {
                                          final cur =
                                              parseFlexibleAmount(
                                                amountCtrl.text,
                                              ) ??
                                              0.0;
                                          final sum = cur + add;
                                          final next = (sum % 1 == 0)
                                              ? sum.toStringAsFixed(0)
                                              : sum.toStringAsFixed(2);
                                          amountCtrl.value = TextEditingValue(
                                            text: next,
                                            selection: TextSelection.collapsed(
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
                              formatCurrency(batchTotal),
                              style: TextStyle(
                                color: cs.onSurface,
                                fontSize: 34,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              tr(
                                'Total otomatis dari seluruh item pengeluaran',
                                'Automatic total across all expense items',
                              ),
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 4. Category: the six you use most, then the rest on demand
                    if (transactionType.value != 'transfer' && !isExpenseBatch)
                      Showcase(
                        key: categoryShowcaseKey,
                        title: 'Kategori',
                        description:
                            'Kategori yang paling sering kamu pakai muncul lebih dulu. Ketuk "Lainnya" untuk mencari yang lain.',
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Kategori', 'Category'),
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (filteredCategories.isEmpty)
                                Text(
                                  tr(
                                    'Belum ada kategori untuk tipe ini.',
                                    'No categories for this type yet.',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: cs.onSurfaceVariant,
                                  ),
                                )
                              else
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final c in quickCategories)
                                      ChoiceChip(
                                        avatar: Icon(
                                          _getCategoryIcon(c.name, c.type),
                                          size: 16,
                                          color: CategoryCatalog.colorFor(
                                            c.name,
                                            type: c.type,
                                          ),
                                        ),
                                        label: Text(
                                          categoryLabel(c.name, type: c.type),
                                        ),
                                        showCheckmark: false,
                                        selected:
                                            selectedCategory.value == c.id,
                                        onSelected: (_) =>
                                            selectedCategory.value = c.id,
                                      ),
                                    if (filteredCategories.length >
                                        quickCategories.length)
                                      ActionChip(
                                        avatar: const Icon(
                                          Icons.search,
                                          size: 16,
                                        ),
                                        label: Text(tr('Lainnya', 'More')),
                                        onPressed: () async {
                                          final selected =
                                              await showSearch<Category?>(
                                                context: context,
                                                delegate:
                                                    CategorySearchDelegate(
                                                      categories:
                                                          filteredCategories,
                                                      selectedId:
                                                          selectedCategory
                                                              .value,
                                                    ),
                                              );
                                          if (selected != null) {
                                            selectedCategory.value =
                                                selected.id;
                                          }
                                        },
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),

                    // Transfer: where from, where to (both needed)
                    if (transactionType.value == 'transfer')
                      _SectionCard(
                        child: Column(
                          children: [
                            accountDropdown(
                              label: tr('Dari akun', 'From account'),
                              value: selectedAccount.value,
                              allowNone: false,
                              onChanged: (v) => selectedAccount.value = v,
                            ),
                            const SizedBox(height: 12),
                            accountDropdown(
                              label: tr('Ke akun', 'To account'),
                              value: selectedToAccount.value,
                              allowNone: false,
                              exclude: selectedAccount.value,
                              onChanged: (v) => selectedToAccount.value = v,
                            ),
                          ],
                        ),
                      ),
                    if (transactionType.value != 'transfer' && !isExpenseBatch)
                      const SizedBox(height: 12),

                    // 5. Date: usually today
                    _SectionCard(
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 16,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  ChoiceChip(
                                    label: Text(tr('Hari ini', 'Today')),
                                    selected: isDay(0),
                                    onSelected: (_) => pickDay(0),
                                  ),
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    label: Text(tr('Kemarin', 'Yesterday')),
                                    selected: isDay(1),
                                    onSelected: (_) => pickDay(1),
                                  ),
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    label: Text(
                                      isDay(0) || isDay(1)
                                          ? tr('Pilih tanggal', 'Pick date')
                                          : formatLocalizedDate(
                                              selectedDate.value,
                                              'dd MMM yyyy',
                                            ),
                                    ),
                                    selected: !(isDay(0) || isDay(1)),
                                    onSelected: (_) async {
                                      final picked = await showDatePicker(
                                        context: context,
                                        initialDate: selectedDate.value,
                                        firstDate: DateTime(2020),
                                        lastDate: DateTime.now().add(
                                          const Duration(days: 365),
                                        ),
                                        locale: Locale(
                                          LocaleService.instance.languageCode,
                                        ),
                                      );
                                      if (picked != null) {
                                        selectedDate.value = picked;
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Many items at once (opened from "Detail")
                    if (isExpenseBatch) ...[
                      const SizedBox(height: 12),
                      Showcase(
                        key: batchShowcaseKey,
                        title: tr('Batch Pengeluaran', 'Expense batch'),
                        description:
                            'Input banyak item sekaligus, termasuk parse cepat dari format seperti "telor 5rb, jajan 10rb".',
                        child: _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tr('Item Pengeluaran', 'Expense item'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: cs.onSurface,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => isBatchMode.value = false,
                                    child: const Text('Satu item saja'),
                                  ),
                                ],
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
                                          SnackBar(
                                            content: Text(
                                              tr(
                                                'Format belum terbaca. Contoh: telor 5rb, jajan 10rb',
                                                'Could not read that. Example: eggs 5, snacks 10',
                                              ),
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
                                    parseFlexibleAmount(item.amountText) ?? 0.0;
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
                                                tooltip: tr(
                                                  'Hapus item',
                                                  'Remove item',
                                                ),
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
                                        SearchableDropdown<String?>(
                                          initialValue:
                                              filteredCategories.any(
                                                (c) => c.id == item.categoryId,
                                              )
                                              ? item.categoryId
                                              : null,
                                          decoration: _fieldDecoration(
                                            context,
                                            label: tr('Kategori', 'Category'),
                                            prefix: const Icon(
                                              Icons.category_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          items: [
                                            DropdownMenuItem(
                                              value: null,
                                              child: Text(
                                                tr(
                                                  'Pilih kategori',
                                                  'Select category',
                                                ),
                                              ),
                                            ),
                                            ...filteredCategories.map(
                                              (c) => DropdownMenuItem(
                                                value: c.id,
                                                child: Text(
                                                  categoryLabel(
                                                    c.name,
                                                    type: c.type,
                                                  ),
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
                                            label: tr(
                                              'Catatan item (opsional)',
                                              'Item note (optional)',
                                            ),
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
                                          keyboardType:
                                              const TextInputType.numberWithOptions(
                                                decimal: true,
                                              ),
                                          inputFormatters: [
                                            FilteringTextInputFormatter.allow(
                                              RegExp(r'[0-9.,]'),
                                            ),
                                          ],
                                          decoration: _fieldDecoration(
                                            context,
                                            label: tr('Nominal', 'Amount'),
                                            hint:
                                                activeCurrency.decimalDigits > 0
                                                ? '12.50'
                                                : '5000',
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
                                            final hasAmount =
                                                (parseFlexibleAmount(v) ?? 0) >
                                                0;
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
                                            '${tr('Subtotal item', 'Item subtotal')}: ${formatCurrency(itemAmount)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: cs.onSurfaceVariant,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        SearchableDropdown<String?>(
                                          initialValue:
                                              availableAccounts.any(
                                                (a) => a.id == item.accountId,
                                              )
                                              ? item.accountId
                                              : null,
                                          decoration: _fieldDecoration(
                                            context,
                                            label: tr(
                                              'Akun item (opsional)',
                                              'Item account (optional)',
                                            ),
                                            prefix: const Icon(
                                              Icons
                                                  .account_balance_wallet_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          items: [
                                            DropdownMenuItem(
                                              value: null,
                                              child: Text(
                                                tr(
                                                  'Pakai sumber dana default',
                                                  'Use default account',
                                                ),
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
                                label: Text(tr('Tambah Item', 'Add item')),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],

                    // 6. Everything else, out of the way
                    ...[
                      const SizedBox(height: 6),
                      Showcase(
                        key: accountShowcaseKey,
                        title: 'Detail',
                        description:
                            'Buka untuk memilih akun sumber dana, menambah catatan, atau mencatat banyak item sekaligus.',
                        child: TextButton.icon(
                          onPressed: () =>
                              showAdvanced.value = !showAdvanced.value,
                          icon: Icon(
                            showAdvanced.value
                                ? Icons.keyboard_arrow_up
                                : Icons.keyboard_arrow_down,
                          ),
                          label: Text(detailSummary),
                        ),
                      ),
                      if (showAdvanced.value)
                        _SectionCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (transactionType.value != 'transfer') ...[
                                accountDropdown(
                                  label: isExpenseBatch
                                      ? tr(
                                          'Akun default (opsional)',
                                          'Default account (optional)',
                                        )
                                      : tr(
                                          'Dari akun (opsional)',
                                          'From account (optional)',
                                        ),
                                  value: selectedAccount.value,
                                  allowNone: true,
                                  onChanged: (v) => selectedAccount.value = v,
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (transactionType.value == 'saving' ||
                                  transactionType.value == 'investment') ...[
                                SearchableDropdown<String?>(
                                  value: selectedGoal.value,
                                  decoration: _fieldDecoration(
                                    context,
                                    label: tr(
                                      'Target (opsional)',
                                      'Goal (optional)',
                                    ),
                                    prefix: const Icon(
                                      Icons.flag_outlined,
                                      size: 18,
                                    ),
                                  ),
                                  items: [
                                    DropdownMenuItem(
                                      value: null,
                                      child: Text(
                                        tr(
                                          'Tidak dihubungkan ke target',
                                          'Not linked to a goal',
                                        ),
                                      ),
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
                                const SizedBox(height: 12),
                              ],
                              TextField(
                                controller: descriptionCtrl,
                                maxLines: 2,
                                onChanged: (val) async {
                                  final trimmed = val.trim();
                                  if (trimmed.length < 3) {
                                    noteAutoHint.value = null;
                                    return;
                                  }
                                  final mem = await ChatMemoryStore.instance
                                      .memory();
                                  final habit = mem.guess(trimmed);
                                  var guessedCat = habit.category;
                                  var guessedAccId = habit.accountId;
                                  if (guessedCat == null) {
                                    final parsed = await ParserService.instance
                                        .parseText(
                                          '$trimmed 1000',
                                          groupId: selectedGroupId.value,
                                        );
                                    guessedCat = parsed?.category;
                                    guessedAccId ??= parsed?.accountId;
                                  }
                                  if (selectedCategory.value == null &&
                                      guessedCat != null) {
                                    final matchCat = filteredCategories
                                        .where(
                                          (c) =>
                                              c.name.toLowerCase() ==
                                              guessedCat!.toLowerCase(),
                                        )
                                        .firstOrNull;
                                    if (matchCat != null) {
                                      selectedCategory.value = matchCat.id;
                                      noteAutoHint.value = categoryLabel(
                                        matchCat.name,
                                        type: matchCat.type,
                                      );
                                    }
                                  }
                                  if (selectedAccount.value == null &&
                                      guessedAccId != null &&
                                      availableAccounts.any(
                                        (a) => a.id == guessedAccId,
                                      )) {
                                    selectedAccount.value = guessedAccId;
                                  }
                                },
                                decoration: _fieldDecoration(
                                  context,
                                  label: tr(
                                    'Catatan (opsional)',
                                    'Note (optional)',
                                  ),
                                  hint: 'Contoh: beli kebutuhan dapur',
                                  prefix: const Icon(
                                    Icons.notes_outlined,
                                    size: 18,
                                  ),
                                ),
                              ),
                              if (noteAutoHint.value != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    tr(
                                      '💡 Kategori otomatis dipilih: ${noteAutoHint.value}',
                                      '💡 Auto-matched category: ${noteAutoHint.value}',
                                    ),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: cs.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (transactionType.value == 'expense' &&
                                  !isExpenseBatch) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () {
                                    isBatchMode.value = true;
                                    if (batchItems.value.isEmpty) {
                                      batchItems.value = [
                                        _BatchItemDraft.empty(),
                                      ];
                                    }
                                  },
                                  icon: const Icon(Icons.playlist_add),
                                  label: Text(
                                    tr(
                                      'Catat banyak item sekaligus',
                                      'Add several items at once',
                                    ),
                                  ),
                                ),
                              ],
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

  IconData _getCategoryIcon(String categoryName, [String? type]) =>
      CategoryCatalog.iconFor(categoryName, type: type);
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
      return _TxTypeVisual(
        tr('Pemasukan', 'Income'),
        Icons.south_west_rounded,
        const Color(0xFF16803A),
      );
    case 'saving':
      return _TxTypeVisual(
        tr('Tabungan', 'Savings'),
        Icons.savings_outlined,
        const Color(0xFF155EEF),
      );
    case 'investment':
      return _TxTypeVisual(
        tr('Investasi', 'Investment'),
        Icons.trending_up_rounded,
        const Color(0xFF7A3E9D),
      );
    case 'transfer':
      return const _TxTypeVisual(
        'Transfer',
        Icons.swap_horiz_rounded,
        Color(0xFF0F766E),
      );
    default:
      return _TxTypeVisual(
        tr('Pengeluaran', 'Expense'),
        Icons.north_east_rounded,
        const Color(0xFFB42318),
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

/// One of the two big buttons for the most common kinds of entry.
class _TypeButton extends StatelessWidget {
  final String label;
  final CoinVloIconKind iconKind;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _TypeButton({
    required this.label,
    required this.iconKind,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = _accentFor(context, color);
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.14)
          : cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : cs.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CoinVloIcon(
                iconKind,
                size: 20,
                color: selected ? accent : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : cs.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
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
  String get searchFieldLabel => tr('Cari kategori...', 'Search category...');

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
        : categories.where((cat) {
            final q = query.toLowerCase().trim();
            return cat.name.toLowerCase().contains(q) ||
                categoryLabel(
                  cat.name,
                  type: cat.type,
                ).toLowerCase().contains(q) ||
                cat.keywords.toLowerCase().contains(q);
          }).toList();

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
              tr('Kategori tidak ditemukan', 'Category not found'),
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
          leading: CategoryBadge(cat.name, type: cat.type, size: 36),
          title: Text(
            categoryLabel(cat.name, type: cat.type),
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
