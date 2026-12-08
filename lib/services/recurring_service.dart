import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';

/// Orchestrates recurring / planned bill recording, skipping, and startup
/// auto-creation of due rules.
class RecurringService {
  RecurringService._();
  static final RecurringService instance = RecurringService._();

  static const int _maxAutoCatchUpCycles = 12;

  /// Records a transaction for [rule], advances its [nextDueDate] by one
  /// frequency interval, and persists the updated rule.
  Future<RecurringRule> recordPayment(
    RecurringRule rule, {
    DateTime? now,
    DateTime? transactionDate,
  }) async {
    final ts = now ?? DateTime.now();
    final txId = recurringTxId(rule, rule.nextDueDate);
    // Already recorded for this due date (maybe by another phone): do not add
    // it, or move the account, a second time. Only advance the due date.
    final already = await DBService.instance.getTransactionById(txId);
    if (already == null) {
      final tx = buildTransactionFromRule(
        rule,
        txId: txId,
        recordedAt: transactionDate ?? ts,
      );
      await TransactionRecorder.record(tx);
    }

    final updated = rule.copyWith(
      nextDueDate: advanceDueDate(rule.nextDueDate, rule.frequency),
      updatedAt: ts,
      version: rule.version + 1,
    );
    await DBService.instance.upsertRecurringRule(updated);
    return updated;
  }

  /// Advances [rule.nextDueDate] by one interval without creating a transaction.
  Future<RecurringRule> skipOccurrence(
    RecurringRule rule, {
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final updated = rule.copyWith(
      nextDueDate: advanceDueDate(rule.nextDueDate, rule.frequency),
      updatedAt: ts,
      version: rule.version + 1,
    );
    await DBService.instance.upsertRecurringRule(updated);
    return updated;
  }

  /// Auto-creates transactions for active rules with `autoCreate == true` whose
  /// `nextDueDate` is today or in the past. Caps catch-up at 12 cycles per rule
  /// so a stale rule never floods the ledger.
  Future<int> processDueAutoEntries({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final todayEnd = DateTime(
      current.year,
      current.month,
      current.day,
      23,
      59,
      59,
    );
    final rules = await DBService.instance.getRecurringRules(
      groupId: 'all',
      activeOnly: true,
    );

    var createdCount = 0;
    for (final initialRule in rules) {
      if (!initialRule.autoCreate) continue;
      var rule = initialRule;
      var cycles = 0;

      while (!rule.nextDueDate.isAfter(todayEnd) &&
          cycles < _maxAutoCatchUpCycles) {
        final dueMoment = DateTime(
          rule.nextDueDate.year,
          rule.nextDueDate.month,
          rule.nextDueDate.day,
          current.hour,
          current.minute,
        );
        rule = await recordPayment(
          rule,
          now: current,
          transactionDate: dueMoment,
        );
        createdCount++;
        cycles++;
      }
    }

    if (createdCount > 0) {
      AppLogger.info(
        'RecurringService: auto-created $createdCount due entries',
      );
    }
    return createdCount;
  }
}
