import 'package:catatan_keuangan_pintar/models/budget.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';

enum BudgetStatus { ok, warning, exceeded }

class BudgetProgress {
  final Budget budget;
  final double spent;
  final double remaining;
  final double ratio;
  final BudgetStatus status;

  const BudgetProgress({
    required this.budget,
    required this.spent,
    required this.remaining,
    required this.ratio,
    required this.status,
  });

  int get percentUsed => (ratio * 100).round();
}

enum BudgetAlertLevel { warning, exceeded }

class BudgetAlertEvent {
  final Budget budget;
  final BudgetAlertLevel level;
  final double spent;
  final double ratio;

  const BudgetAlertEvent({
    required this.budget,
    required this.level,
    required this.spent,
    required this.ratio,
  });
}

String _normCategory(String? raw) => (raw ?? '').trim().toLowerCase();

BudgetStatus statusForRatio(double ratio, double alertThreshold) {
  if (ratio >= 1.0) return BudgetStatus.exceeded;
  if (ratio >= alertThreshold) return BudgetStatus.warning;
  return BudgetStatus.ok;
}

/// Computes each budget's spending progress from [txs] using [countsAsExpense],
/// so transfers, savings deposits, and goal movements never count against
/// spending budgets. Results are sorted with highest usage ratio first.
List<BudgetProgress> computeBudgetProgress(
  List<Budget> budgets,
  List<TransactionModel> txs,
) {
  final spentByCategory = <String, double>{};
  for (final tx in txs) {
    if (!countsAsExpense(
      isIncome: tx.isIncome,
      type: tx.type,
      goalId: tx.goalId,
    )) {
      continue;
    }
    final key = _normCategory(tx.category);
    if (key.isEmpty) continue;
    spentByCategory[key] = (spentByCategory[key] ?? 0) + tx.amount;
  }

  final out = <BudgetProgress>[];
  for (final budget in budgets) {
    final key = _normCategory(budget.category);
    final spent = spentByCategory[key] ?? 0.0;
    final limit = budget.limitAmount;
    final ratio = limit > 0 ? spent / limit : 0.0;
    out.add(
      BudgetProgress(
        budget: budget,
        spent: spent,
        remaining: limit - spent,
        ratio: ratio,
        status: statusForRatio(ratio, budget.alertThreshold),
      ),
    );
  }

  out.sort((a, b) {
    final byRatio = b.ratio.compareTo(a.ratio);
    if (byRatio != 0) return byRatio;
    return a.budget.category.toLowerCase().compareTo(
      b.budget.category.toLowerCase(),
    );
  });
  return out;
}

/// Returns an alert event only when adding an expense newly crosses either
/// 100% ([BudgetAlertLevel.exceeded]) or [budget.alertThreshold]
/// ([BudgetAlertLevel.warning]).
BudgetAlertEvent? checkBudgetThresholdCrossed({
  required Budget budget,
  required double spentBefore,
  required double spentAfter,
}) {
  if (budget.limitAmount <= 0 || spentAfter <= spentBefore) return null;
  final beforeRatio = spentBefore / budget.limitAmount;
  final afterRatio = spentAfter / budget.limitAmount;

  if (beforeRatio < 1.0 && afterRatio >= 1.0) {
    return BudgetAlertEvent(
      budget: budget,
      level: BudgetAlertLevel.exceeded,
      spent: spentAfter,
      ratio: afterRatio,
    );
  }
  if (beforeRatio < budget.alertThreshold &&
      afterRatio >= budget.alertThreshold) {
    return BudgetAlertEvent(
      budget: budget,
      level: BudgetAlertLevel.warning,
      spent: spentAfter,
      ratio: afterRatio,
    );
  }
  return null;
}
