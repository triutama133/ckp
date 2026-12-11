import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/models/account.dart';
import 'package:catatan_keuangan_pintar/models/goal.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';

/// How much of a goal deposit comes out of one account.
class DepositPart {
  const DepositPart(this.account, this.amount);
  final Account account;
  final double amount;
}

/// Putting money into a goal. The money has to come from somewhere, so each
/// part is a move out of an account into the goal (not new income): the
/// account goes down, the goal goes up, and total assets stay the same.
class GoalDeposit {
  GoalDeposit._();

  /// Accounts a deposit to [goal] can be taken from: the ones in the same
  /// space (personal, or the goal's group), never the "Unassigned" view.
  static List<Account> sourceAccountsFor(Goal goal, List<Account> all) {
    return all.where((a) {
      if (a.type == 'virtual' || a.type == 'savings') return false;
      if (a.id.startsWith('saving_')) return false;
      if (goal.groupId == null || goal.groupId!.isEmpty) {
        return a.groupId == null || a.groupId!.isEmpty;
      }
      return a.groupId == goal.groupId;
    }).toList();
  }

  /// Spreads [total] over [accounts] in order, each up to its balance, and
  /// whatever is left over lands on the first account. Used as the starting
  /// point of a split; the person can edit every amount afterwards.
  static List<DepositPart> suggestSplit(double total, List<Account> accounts) {
    if (accounts.isEmpty || total <= 0) return const [];
    final parts = <DepositPart>[];
    var left = total;
    for (final a in accounts) {
      if (left <= 0) break;
      final take = a.balance <= 0 ? 0.0 : (a.balance < left ? a.balance : left);
      if (take > 0) {
        parts.add(DepositPart(a, take));
        left -= take;
      }
    }
    if (left > 0.004) {
      if (parts.isEmpty) {
        parts.add(DepositPart(accounts.first, left));
      } else {
        parts[0] = DepositPart(parts[0].account, parts[0].amount + left);
      }
    }
    return parts;
  }

  /// Saves the deposit. With [parts] empty (no accounts at all) it falls back
  /// to the old behaviour: income straight into the goal.
  static Future<List<TransactionModel>> record(
    Goal goal,
    List<DepositPart> parts, {
    DateTime? when,
    String? messageId,
  }) async {
    final saved = <TransactionModel>[];
    final now = when ?? DateTime.now();
    final scope = goal.scope;
    final currency = CurrencyService.instance.code;
    final used = parts.where((p) => p.amount > 0).toList();

    if (used.isEmpty) {
      throw ArgumentError('A deposit needs an amount');
    }

    for (final p in used) {
      final transferId = const Uuid().v4(); // links the two halves
      final out = TransactionModel(
        transferId: transferId,
        id: 'tx_${const Uuid().v4()}',
        amount: p.amount,
        currency: currency,
        date: now,
        createdAt: DateTime.now(),
        isIncome: false,
        type: 'transfer_out',
        category: 'Transfer',
        description: tr('Setor ke ${goal.name}', 'Deposit to ${goal.name}'),
        accountId: p.account.id,
        messageId: messageId,
        scope: scope,
        groupId: goal.groupId,
      );
      final into = TransactionModel(
        transferId: transferId,
        id: 'tx_${const Uuid().v4()}',
        amount: p.amount,
        currency: currency,
        date: now,
        createdAt: DateTime.now(),
        isIncome: true,
        type: 'transfer_in',
        category: 'Transfer',
        description: tr(
          'Setor dari ${p.account.name}',
          'Deposit from ${p.account.name}',
        ),
        goalId: goal.id,
        messageId: messageId,
        scope: scope,
        groupId: goal.groupId,
      );
      await TransactionRecorder.record(out);
      await TransactionRecorder.record(into);
      saved.addAll([out, into]);
    }
    return saved;
  }

  /// No account exists yet: keep the plain "income into the goal" entry so a
  /// brand-new user can still start saving.
  static Future<void> recordWithoutAccount(
    Goal goal,
    double amount, {
    DateTime? when,
  }) async {
    final now = when ?? DateTime.now();
    await TransactionRecorder.record(
      TransactionModel(
        id: 'tx_${const Uuid().v4()}',
        amount: amount,
        currency: CurrencyService.instance.code,
        date: now,
        createdAt: DateTime.now(),
        isIncome: true,
        type: 'income',
        category: tr('Tabungan', 'Savings'),
        description: tr('Setor ke ${goal.name}', 'Deposit to ${goal.name}'),
        goalId: goal.id,
        scope: goal.scope,
        groupId: goal.groupId,
      ),
    );
  }
}
