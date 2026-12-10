import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'dart:async';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/home_widget_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/notification_service.dart';

/// How a saved transaction moves its account: money in adds, money out takes
/// away. Transfers need no special case, because the out leg is an expense
/// and the in leg is income. Matches what deleting a transaction reverses.
double balanceDelta(TransactionModel tx) =>
    tx.isIncome ? tx.amount : -tx.amount;

/// The one way to save a transaction. Chat and manual entry both come through
/// here, so the same entry leaves the same account balance and goal progress
/// no matter how it was typed.
class TransactionRecorder {
  TransactionRecorder._();

  /// Saves [tx], then keeps the linked account or goal in step with it and
  /// queues the cloud sync (the local write never waits for the network).
  static Future<void> record(TransactionModel tx) async {
    final db = DBService.instance;
    await db.insertTransaction(tx);
    // Every saved entry teaches Chat this person's habits (offline, private).
    unawaited(ChatMemoryStore.instance.learnFrom(tx));

    final accountId = tx.accountId;
    final goalId = tx.goalId;

    if (goalId != null && goalId.isNotEmpty) {
      // A goal is an envelope inside an account: updating the goal also moves
      // its linked account, so the account is not touched twice here.
      try {
        await db.updateGoalProgress(goalId, balanceDelta(tx));
      } catch (_) {}
    } else if (accountId != null &&
        accountId.isNotEmpty &&
        !accountId.startsWith('saving_') &&
        !db.isVirtualUnassignedAccountId(accountId)) {
      try {
        final account = await db.getAccount(accountId);
        if (account != null) {
          await db.updateAccountBalance(
            account.id,
            account.balance + balanceDelta(tx),
          );
        }
      } catch (_) {}
    }

    unawaited(_checkBudgetAlert(tx));
    unawaited(AutoSyncService.instance.syncTransaction(tx).catchError((_) {}));
    unawaited(
      HomeWidgetService.instance.refreshFromLedger().catchError((_) {}),
    );
  }

  static Future<void> _checkBudgetAlert(TransactionModel tx) async {
    try {
      if (!countsAsExpense(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      )) {
        return;
      }
      final cat = tx.category?.trim();
      if (cat == null || cat.isEmpty) return;

      final budget = await DBService.instance.getBudgetForCategory(
        cat,
        groupId: tx.groupId,
      );
      if (budget == null) return;

      final start = DateTime(tx.date.year, tx.date.month, 1);
      final end = DateTime(tx.date.year, tx.date.month + 1, 0, 23, 59, 59);
      final monthTxs = await DBService.instance.getTransactionsBetween(
        start,
        end,
        groupId: tx.groupId,
      );
      final progress = computeBudgetProgress([budget], monthTxs).first;
      final alert = checkBudgetThresholdCrossed(
        budget: budget,
        spentBefore: (progress.spent - tx.amount).clamp(0.0, double.infinity),
        spentAfter: progress.spent,
      );
      if (alert == null) return;

      final pct = (alert.ratio * 100).round();
      final title = alert.level == BudgetAlertLevel.exceeded
          ? tr(
              'Anggaran ${budget.category} terlampaui!',
              'Budget ${budget.category} exceeded!',
            )
          : tr(
              'Anggaran ${budget.category} hampir habis ($pct%)',
              'Budget ${budget.category} almost used up ($pct%)',
            );
      final body = alert.level == BudgetAlertLevel.exceeded
          ? tr(
              'Pengeluaran ${formatRupiah(alert.spent)} sudah melewati batas ${formatRupiah(budget.limitAmount)}.',
              'Spent ${formatRupiah(alert.spent)}, over the limit of ${formatRupiah(budget.limitAmount)}.',
            )
          : tr(
              'Terpakai ${formatRupiah(alert.spent)} dari batas ${formatRupiah(budget.limitAmount)} bulan ini.',
              'Used ${formatRupiah(alert.spent)} of the ${formatRupiah(budget.limitAmount)} limit this month.',
            );

      await SmartNotificationService.instance.showNotification(
        id: budget.id.hashCode & 0x7fffffff,
        title: title,
        body: body,
      );
    } catch (_) {}
  }
}
