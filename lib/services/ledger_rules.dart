/// What counts as income and expense in the totals.
///
/// A transfer only moves money between two accounts, so it is neither: the
/// "in" leg is not earnings and the "out" leg is not spending. Money moved to
/// or back from savings and investments (`saving_out`, `investment_out`) is
/// likewise not spending. The SQL and Dart versions below are the same rule,
/// so the dashboard, the chat summary and the history list always agree.

bool isTransferType(String? type) =>
    type == 'transfer_in' || type == 'transfer_out';

/// Money earned. Transfers and goal deposits are not.
bool countsAsIncome({required bool isIncome, String? type, String? goalId}) =>
    isIncome && !isTransferType(type) && (goalId == null || goalId.isEmpty);

/// Money spent. Transfers, money put into savings or investments (and taken
/// back out), and goal movements are not: that money is kept, not spent.
bool countsAsExpense({required bool isIncome, String? type, String? goalId}) =>
    !isIncome &&
    !isTransferType(type) &&
    type != 'saving' &&
    type != 'investment' &&
    !(type ?? '').endsWith('_out') &&
    (goalId == null || goalId.isEmpty);

/// SQL `WHERE` fragments equal to [countsAsIncome] and [countsAsExpense].
const String incomeRowsSql =
    "isIncome = 1 AND goalId IS NULL AND (type IS NULL OR type NOT IN ('transfer_in', 'transfer_out'))";
const String expenseRowsSql =
    "isIncome = 0 AND goalId IS NULL AND (type IS NULL OR (type NOT IN ('transfer_in', 'transfer_out', 'saving', 'investment') AND type NOT LIKE '%_out'))";
