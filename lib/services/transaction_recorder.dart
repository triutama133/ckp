import 'dart:async';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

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

    unawaited(AutoSyncService.instance.syncTransaction(tx).catchError((_) {}));
  }
}
