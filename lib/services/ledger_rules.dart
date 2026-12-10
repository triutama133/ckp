/// What counts as income and expense in the totals.
///
/// A transfer only moves money between two accounts, so it is neither: the
/// "in" leg is not earnings and the "out" leg is not spending. Money moved to
/// or back from savings and investments (`saving_out`, `investment_out`) is
/// likewise not spending. The SQL and Dart versions below are the same rule,
/// so the dashboard, the chat summary and the history list always agree.

bool isTransferType(String? type) =>
    type == 'transfer_in' || type == 'transfer_out';

/// Adjustments, receivables (talangan/reimburse), and debts move account
/// balances without inflating earned income or personal spending.
bool isNonFlowAdjustmentType(String? type) =>
    type == 'adjustment_in' ||
    type == 'adjustment_out' ||
    type == 'receivable_in' ||
    type == 'receivable_out' ||
    type == 'debt_in' ||
    type == 'debt_out';

/// Money earned. Transfers, adjustments, IOUs, and goal deposits are not.
bool countsAsIncome({required bool isIncome, String? type, String? goalId}) =>
    isIncome &&
    !isTransferType(type) &&
    !isNonFlowAdjustmentType(type) &&
    (goalId == null || goalId.isEmpty);

/// Money spent. Transfers, adjustments, IOUs, savings/investments, and goal
/// movements are not spending.
bool countsAsExpense({required bool isIncome, String? type, String? goalId}) =>
    !isIncome &&
    !isTransferType(type) &&
    !isNonFlowAdjustmentType(type) &&
    type != 'saving' &&
    type != 'investment' &&
    !(type ?? '').endsWith('_out') &&
    (goalId == null || goalId.isEmpty);

/// SQL `WHERE` fragments equal to [countsAsIncome] and [countsAsExpense].
const String incomeRowsSql =
    "isIncome = 1 AND goalId IS NULL AND (type IS NULL OR type NOT IN ('transfer_in', 'transfer_out', 'adjustment_in', 'adjustment_out', 'receivable_in', 'receivable_out', 'debt_in', 'debt_out'))";
const String expenseRowsSql =
    "isIncome = 0 AND goalId IS NULL AND (type IS NULL OR (type NOT IN ('transfer_in', 'transfer_out', 'saving', 'investment', 'adjustment_in', 'adjustment_out', 'receivable_in', 'receivable_out', 'debt_in', 'debt_out') AND type NOT LIKE '%_out'))";
