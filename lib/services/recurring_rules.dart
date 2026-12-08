import 'package:catatan_keuangan_pintar/models/recurring_rule.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

enum DueUrgency { overdue, dueToday, upcoming, scheduled }

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

int _daysInMonth(int year, int month) {
  // Day 0 of month+1 is the last day of month.
  return DateTime(year, month + 1, 0).day;
}

/// Advances [current] by one [frequency] ('weekly' | 'monthly' | 'yearly'),
/// clamping month-end dates (e.g. Jan 31 -> Feb 28/29, Feb 29 -> Feb 28).
DateTime advanceDueDate(DateTime current, String frequency) {
  switch (frequency) {
    case 'weekly':
      return DateTime(
        current.year,
        current.month,
        current.day + 7,
        current.hour,
        current.minute,
        current.second,
      );
    case 'yearly':
      final targetYear = current.year + 1;
      final maxDay = _daysInMonth(targetYear, current.month);
      final day = current.day > maxDay ? maxDay : current.day;
      return DateTime(
        targetYear,
        current.month,
        day,
        current.hour,
        current.minute,
        current.second,
      );
    case 'monthly':
    default:
      final rawMonth = current.month + 1;
      final targetYear = current.year + ((rawMonth - 1) ~/ 12);
      final targetMonth = ((rawMonth - 1) % 12) + 1;
      final maxDay = _daysInMonth(targetYear, targetMonth);
      final day = current.day > maxDay ? maxDay : current.day;
      return DateTime(
        targetYear,
        targetMonth,
        day,
        current.hour,
        current.minute,
        current.second,
      );
  }
}

/// Classifies how urgent [nextDueDate] is relative to [now].
DueUrgency classifyDue(DateTime nextDueDate, {DateTime? now}) {
  final today = _dateOnly(now ?? DateTime.now());
  final due = _dateOnly(nextDueDate);
  final diffDays = due.difference(today).inDays;
  if (diffDays < 0) return DueUrgency.overdue;
  if (diffDays == 0) return DueUrgency.dueToday;
  if (diffDays <= 7) return DueUrgency.upcoming;
  return DueUrgency.scheduled;
}

String frequencyLabel(String frequency) {
  return switch (frequency) {
    'weekly' => tr('Mingguan', 'Weekly'),
    'yearly' => tr('Tahunan', 'Yearly'),
    _ => tr('Bulanan', 'Monthly'),
  };
}

/// Sums active expense bills whose [nextDueDate] is overdue or falls within the
/// next [days] days from [now].
double projectedUpcomingOutflow(
  List<RecurringRule> rules, {
  DateTime? now,
  int days = 30,
}) {
  final cutoff = _dateOnly(now ?? DateTime.now()).add(Duration(days: days));
  var total = 0.0;
  for (final r in rules) {
    if (!r.isActive || r.deletedAt != null || r.isIncome) continue;
    final due = _dateOnly(r.nextDueDate);
    if (!due.isAfter(cutoff)) {
      total += r.amount;
    }
  }
  return total;
}

/// Converts [rule] into a [TransactionModel] ready for [TransactionRecorder].
TransactionModel buildTransactionFromRule(
  RecurringRule rule, {
  required String txId,
  DateTime? recordedAt,
}) {
  final ts = recordedAt ?? DateTime.now();
  return TransactionModel(
    id: txId,
    amount: rule.amount,
    currency: CurrencyService.instance.code,
    category: (rule.category == null || rule.category!.trim().isEmpty)
        ? (rule.isIncome
              ? tr('Pemasukan Rutin', 'Recurring Income')
              : tr('Tagihan', 'Bills'))
        : rule.category,
    description: rule.title,
    date: ts,
    createdAt: ts,
    isIncome: rule.isIncome,
    type: rule.isIncome ? 'income' : 'expense',
    accountId: rule.accountId,
    scope: rule.groupId == null ? 'personal' : 'group',
    groupId: rule.groupId,
  );
}

/// The same bill on the same due date always gets the same transaction id, so
/// two phones recording it (you and your partner both opening the app) end up
/// with one row, not two.
String recurringTxId(RecurringRule rule, DateTime due) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'rec_${rule.id}_${due.year}${two(due.month)}${two(due.day)}';
}
