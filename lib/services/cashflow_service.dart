import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/home_widget_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

enum SafeSpendBasis { budgets, cashBalance, cycleNet, empty }

enum PacingLevel { ok, runningHot, exceeded }

class PaydayWindow {
  final int paydayDay;
  final DateTime start;
  final DateTime end;
  final DateTime nextPayday;
  final int totalDays;
  final int daysElapsed;
  final int daysRemaining;

  const PaydayWindow({
    required this.paydayDay,
    required this.start,
    required this.end,
    required this.nextPayday,
    required this.totalDays,
    required this.daysElapsed,
    required this.daysRemaining,
  });

  double get timeProgress =>
      totalDays > 0 ? (daysElapsed / totalDays).clamp(0.0, 1.0) : 1.0;

  String shortLabel() =>
      '${formatLocalizedDate(start, 'd MMM')} – ${formatLocalizedDate(nextPayday.subtract(const Duration(days: 1)), 'd MMM')}';
}

class BudgetPacingAlert {
  final BudgetProgress progress;
  final PacingLevel level;
  final double timeProgress;
  final double safeDailyRemaining;

  const BudgetPacingAlert({
    required this.progress,
    required this.level,
    required this.timeProgress,
    required this.safeDailyRemaining,
  });
}

class CashflowInsightSnapshot {
  final PaydayWindow window;
  final double liquidCash;
  final bool hasAccounts;
  final bool hasBudgets;
  final SafeSpendBasis basis;
  final double spendableRemaining;
  final double dailySafeToSpend;
  final double cycleIncome;
  final double cycleExpense;
  final double upcomingBillsBeforePayday;
  final double upcomingBillsNext7Days;
  final double upcomingBillsNext30Days;
  final double upcomingIncomeBeforePayday;
  final double projectedCashAfter30dBills;
  final bool hasBillCrunch;
  final double billShortfall;
  final List<RecurringRule> dueBeforePaydayRules;
  final List<BudgetPacingAlert> pacingAlerts;
  final double activeInstallmentMonthlyTotal;
  final double totalInstallmentDebt;

  const CashflowInsightSnapshot({
    required this.window,
    required this.liquidCash,
    required this.hasAccounts,
    required this.hasBudgets,
    required this.basis,
    required this.spendableRemaining,
    required this.dailySafeToSpend,
    required this.cycleIncome,
    required this.cycleExpense,
    required this.upcomingBillsBeforePayday,
    required this.upcomingBillsNext7Days,
    required this.upcomingBillsNext30Days,
    required this.upcomingIncomeBeforePayday,
    required this.projectedCashAfter30dBills,
    required this.hasBillCrunch,
    required this.billShortfall,
    required this.dueBeforePaydayRules,
    required this.pacingAlerts,
    this.activeInstallmentMonthlyTotal = 0,
    this.totalInstallmentDebt = 0,
  });
}

class CashflowService {
  CashflowService._();
  static final CashflowService instance = CashflowService._();

  static const _paydayPrefKey = 'coinvlo_payday_day';

  final ValueNotifier<int> paydayDay = ValueNotifier<int>(1);
  bool _loaded = false;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_paydayPrefKey);
      if (saved != null && saved >= 1 && saved <= 31) {
        paydayDay.value = saved;
      }
    } catch (_) {}
  }

  Future<void> setPaydayDay(int day) async {
    final clamped = day.clamp(1, 31);
    paydayDay.value = clamped;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_paydayPrefKey, clamped);
    } catch (_) {}
  }

  static int _daysInMonth(int year, int month) =>
      DateTime(year, month + 1, 0).day;

  /// Computes the active payday cycle window containing [now].
  static PaydayWindow windowForDay(int paydayDay, {DateTime? now}) {
    final normalizedDay = paydayDay.clamp(1, 31);
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final thisMonthMax = _daysInMonth(today.year, today.month);
    final pThis = math.min(normalizedDay, thisMonthMax);

    late DateTime start;
    late DateTime nextPayday;

    if (today.day >= pThis) {
      start = DateTime(today.year, today.month, pThis);
      final rawNextMonth = today.month + 1;
      final nextYear = today.year + ((rawNextMonth - 1) ~/ 12);
      final nextMonth = ((rawNextMonth - 1) % 12) + 1;
      final pNext = math.min(normalizedDay, _daysInMonth(nextYear, nextMonth));
      nextPayday = DateTime(nextYear, nextMonth, pNext);
    } else {
      final rawPrevMonth = today.month - 1;
      final prevYear = rawPrevMonth <= 0 ? today.year - 1 : today.year;
      final prevMonth = rawPrevMonth <= 0 ? 12 : rawPrevMonth;
      final pPrev = math.min(normalizedDay, _daysInMonth(prevYear, prevMonth));
      start = DateTime(prevYear, prevMonth, pPrev);
      nextPayday = DateTime(today.year, today.month, pThis);
    }

    final end = nextPayday.subtract(const Duration(milliseconds: 1));
    final totalDays = math.max(1, nextPayday.difference(start).inDays);
    final daysElapsed = (today.difference(start).inDays + 1).clamp(
      1,
      totalDays,
    );
    final daysRemaining = math.max(1, nextPayday.difference(today).inDays);

    return PaydayWindow(
      paydayDay: normalizedDay,
      start: start,
      end: end,
      nextPayday: nextPayday,
      totalDays: totalDays,
      daysElapsed: daysElapsed,
      daysRemaining: daysRemaining,
    );
  }

  /// Pure computation of [CashflowInsightSnapshot] from preloaded entities
  /// (easy to unit test cleanly without touching disk).
  static CashflowInsightSnapshot computeSnapshot({
    required PaydayWindow window,
    required List<Account> accounts,
    required List<Budget> budgets,
    required List<TransactionModel> cycleTxs,
    required List<RecurringRule> recurringRules,
    List<InstallmentPlan> installments = const [],
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final cutoff7 = today.add(const Duration(days: 7));
    final cutoff30 = today.add(const Duration(days: 30));
    final cycleEndDay = DateTime(
      window.end.year,
      window.end.month,
      window.end.day,
    );

    final realAccounts = accounts
        .where((a) => !a.id.startsWith('saving_'))
        .toList();
    final liquidCash = realAccounts.fold<double>(0, (s, a) => s + a.balance);

    double cycleIncome = 0;
    double cycleExpense = 0;
    for (final tx in cycleTxs) {
      if (countsAsIncome(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      )) {
        cycleIncome += tx.amount;
      }
      if (countsAsExpense(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      )) {
        cycleExpense += tx.amount;
      }
    }

    final budgetProgress = budgets.isEmpty
        ? const <BudgetProgress>[]
        : computeBudgetProgress(budgets, cycleTxs);
    final budgetCatSet = {
      for (final b in budgets) b.category.trim().toLowerCase(),
    };

    double upcomingBillsBeforePayday = 0;
    double unbudgetedBillsBeforePayday = 0;
    double upcomingBills7 = 0;
    double upcomingBills30 = 0;
    double upcomingIncomeBeforePayday = 0;
    double upcomingIncome30 = 0;
    final dueBeforePaydayRules = <RecurringRule>[];

    for (final r in recurringRules) {
      if (!r.isActive || r.deletedAt != null) continue;
      final due = DateTime(
        r.nextDueDate.year,
        r.nextDueDate.month,
        r.nextDueDate.day,
      );

      if (r.isIncome) {
        if (!due.isAfter(cycleEndDay)) {
          upcomingIncomeBeforePayday += r.amount;
        }
        if (!due.isAfter(cutoff30)) {
          upcomingIncome30 += r.amount;
        }
        continue;
      }

      if (!due.isAfter(cutoff7)) {
        upcomingBills7 += r.amount;
      }
      if (!due.isAfter(cutoff30)) {
        upcomingBills30 += r.amount;
      }
      if (!due.isAfter(cycleEndDay)) {
        upcomingBillsBeforePayday += r.amount;
        dueBeforePaydayRules.add(r);
        final cat = (r.category ?? '').trim().toLowerCase();
        if (cat.isEmpty || !budgetCatSet.contains(cat)) {
          unbudgetedBillsBeforePayday += r.amount;
        }
      }
    }

    dueBeforePaydayRules.sort((a, b) => a.nextDueDate.compareTo(b.nextDueDate));

    double activeInstallmentMonthlyTotal = 0;
    double totalInstallmentDebt = 0;
    for (final p in installments) {
      if (p.isCompleted) continue;
      activeInstallmentMonthlyTotal += p.monthlyAmount;
      totalInstallmentDebt += p.remainingTotal;
      final due = DateTime(
        p.nextDueDate.year,
        p.nextDueDate.month,
        p.nextDueDate.day,
      );
      if (!due.isAfter(cutoff7)) {
        upcomingBills7 += p.monthlyAmount;
      }
      if (!due.isAfter(cutoff30)) {
        upcomingBills30 += p.monthlyAmount;
      }
      if (!due.isAfter(cycleEndDay)) {
        upcomingBillsBeforePayday += p.monthlyAmount;
        if (!budgetCatSet.contains('cicilan')) {
          unbudgetedBillsBeforePayday += p.monthlyAmount;
        }
      }
    }

    late SafeSpendBasis basis;
    late double spendableRemaining;

    if (budgetProgress.isNotEmpty) {
      basis = SafeSpendBasis.budgets;
      final remainingBudgets = budgetProgress.fold<double>(
        0,
        (s, p) => s + math.max(0.0, p.remaining),
      );
      spendableRemaining = remainingBudgets - unbudgetedBillsBeforePayday;
      if (realAccounts.isNotEmpty && liquidCash > 0) {
        final cashCap = liquidCash - upcomingBillsBeforePayday;
        if (cashCap < spendableRemaining) {
          spendableRemaining = cashCap;
        }
      }
    } else if (realAccounts.isNotEmpty && liquidCash > 0) {
      basis = realAccounts.isEmpty && liquidCash == 0
          ? SafeSpendBasis.empty
          : SafeSpendBasis.cashBalance;
      spendableRemaining = liquidCash - upcomingBillsBeforePayday;
    } else if (cycleIncome > 0) {
      basis = SafeSpendBasis.cycleNet;
      spendableRemaining =
          (cycleIncome - cycleExpense) - upcomingBillsBeforePayday;
    } else {
      basis = SafeSpendBasis.empty;
      spendableRemaining = 0;
    }

    final dailySafe = spendableRemaining <= 0
        ? 0.0
        : spendableRemaining / window.daysRemaining;

    final hasBillCrunch =
        realAccounts.isNotEmpty &&
        upcomingBillsBeforePayday > 0 &&
        liquidCash < upcomingBillsBeforePayday;
    final billShortfall = hasBillCrunch
        ? (upcomingBillsBeforePayday - liquidCash)
        : 0.0;

    final pacingAlerts = <BudgetPacingAlert>[];
    final timeProg = window.timeProgress;
    for (final p in budgetProgress) {
      if (p.status == BudgetStatus.exceeded) {
        pacingAlerts.add(
          BudgetPacingAlert(
            progress: p,
            level: PacingLevel.exceeded,
            timeProgress: timeProg,
            safeDailyRemaining: 0,
          ),
        );
      } else if (p.ratio >= 0.60 && (p.ratio - timeProg) >= 0.18) {
        pacingAlerts.add(
          BudgetPacingAlert(
            progress: p,
            level: PacingLevel.runningHot,
            timeProgress: timeProg,
            safeDailyRemaining:
                math.max(0.0, p.remaining) / window.daysRemaining,
          ),
        );
      }
    }

    return CashflowInsightSnapshot(
      window: window,
      liquidCash: liquidCash,
      hasAccounts: realAccounts.isNotEmpty,
      hasBudgets: budgets.isNotEmpty,
      basis: basis,
      spendableRemaining: spendableRemaining,
      dailySafeToSpend: dailySafe,
      cycleIncome: cycleIncome,
      cycleExpense: cycleExpense,
      upcomingBillsBeforePayday: upcomingBillsBeforePayday,
      upcomingBillsNext7Days: upcomingBills7,
      upcomingBillsNext30Days: upcomingBills30,
      upcomingIncomeBeforePayday: upcomingIncomeBeforePayday,
      projectedCashAfter30dBills:
          liquidCash + upcomingIncome30 - upcomingBills30,
      hasBillCrunch: hasBillCrunch,
      billShortfall: billShortfall,
      dueBeforePaydayRules: dueBeforePaydayRules,
      pacingAlerts: pacingAlerts,
      activeInstallmentMonthlyTotal: activeInstallmentMonthlyTotal,
      totalInstallmentDebt: totalInstallmentDebt,
    );
  }

  /// Loads current cycle accounts, budgets, transactions, and recurring rules
  /// for [groupId] and computes a live [CashflowInsightSnapshot].
  Future<CashflowInsightSnapshot> loadSnapshot({
    String? groupId,
    DateTime? now,
  }) async {
    await ensureLoaded();
    final ref = now ?? DateTime.now();
    final window = windowForDay(paydayDay.value, now: ref);

    final allAccounts = await DBService.instance.getAccountsWithSavings(
      groupId: groupId,
    );
    final scopedAccounts = allAccounts.where((a) {
      if (groupId != null && groupId.isNotEmpty && groupId != 'all') {
        return a.scope == 'group' && a.groupId == groupId;
      }
      return a.scope == 'personal' || a.groupId == null;
    }).toList();

    final budgets = await DBService.instance.getBudgets(groupId: groupId);
    final cycleTxs = await DBService.instance.getTransactionsBetween(
      window.start,
      window.end,
      groupId: groupId,
    );
    final rules = await DBService.instance.getRecurringRules(
      groupId: groupId,
      activeOnly: true,
    );
    final installments = await DBService.instance.getActiveInstallments(
      groupId: groupId,
    );

    final snap = computeSnapshot(
      window: window,
      accounts: scopedAccounts,
      budgets: budgets,
      cycleTxs: cycleTxs,
      recurringRules: rules,
      installments: installments,
      now: ref,
    );
    unawaited(HomeWidgetService.instance.syncSnapshot(snap).catchError((_) {}));
    return snap;
  }

  static String formatSafeSpendReply(CashflowInsightSnapshot s) {
    if (s.basis == SafeSpendBasis.empty) {
      return tr(
        '💡 Tambahkan akun bank/dompet atau buat budget dulu agar aku bisa hitung batas aman jajan harianmu.',
        '💡 Add an account or set a budget first so I can calculate your daily safe-to-spend.',
      );
    }

    final buf = StringBuffer();
    if (s.spendableRemaining <= 0) {
      buf.writeln(
        tr(
          '⚠️ Aman jajan hari ini: Rp 0 (sisa ${s.window.daysRemaining} hari menuju gajian tgl ${s.window.paydayDay}).',
          '⚠️ Safe-to-spend today: Rp 0 (${enCount(s.window.daysRemaining, 'day')} left until payday day ${s.window.paydayDay}).',
        ),
      );
    } else {
      buf.writeln(
        tr(
          '✅ Aman jajan hari ini: ${formatCurrency(s.dailySafeToSpend)} / hari',
          '✅ Safe-to-spend today: ${formatCurrency(s.dailySafeToSpend)} / day',
        ),
      );
      buf.writeln(
        tr(
          '   • Sisa ruang belanja: ${formatCurrency(s.spendableRemaining)} untuk ${s.window.daysRemaining} hari ke depan (gajian tgl ${s.window.paydayDay}).',
          '   • Remaining spendable: ${formatCurrency(s.spendableRemaining)} over the next ${enCount(s.window.daysRemaining, 'day')} (payday day ${s.window.paydayDay}).',
        ),
      );
    }
    if (s.upcomingBillsBeforePayday > 0) {
      buf.writeln(
        tr(
          '   • Tagihan rutin sebelum gajian: ${formatCurrency(s.upcomingBillsBeforePayday)} (${s.dueBeforePaydayRules.length} item).',
          '   • Bills before payday: ${formatCurrency(s.upcomingBillsBeforePayday)} (${enCount(s.dueBeforePaydayRules.length, 'item')}).',
        ),
      );
    }
    return buf.toString().trimRight();
  }

  static String formatCashflowForecastReply(CashflowInsightSnapshot s) {
    final buf = StringBuffer();
    buf.writeln(
      tr(
        '📈 Proyeksi Cashflow (${s.window.shortLabel()}):',
        '📈 Cashflow Forecast (${s.window.shortLabel()}):',
      ),
    );
    buf.writeln(
      tr(
        '  • Kas saat ini: ${formatCurrency(s.liquidCash)} · Tagihan 7 hari: ${formatCurrency(s.upcomingBillsNext7Days)} · Tagihan 30 hari: ${formatCurrency(s.upcomingBillsNext30Days)}',
        '  • Current cash: ${formatCurrency(s.liquidCash)} · 7d bills: ${formatCurrency(s.upcomingBillsNext7Days)} · 30d bills: ${formatCurrency(s.upcomingBillsNext30Days)}',
      ),
    );
    if (s.hasBillCrunch) {
      buf.writeln(
        tr(
          '  🚨 Waspada tagihan: kas kurang ${formatCurrency(s.billShortfall)} untuk menutup tagihan sebelum gajian.',
          '  🚨 Bill crunch alert: cash is short by ${formatCurrency(s.billShortfall)} for upcoming bills before payday.',
        ),
      );
    } else if (s.hasAccounts) {
      buf.writeln(
        tr(
          '  • Estimasi kas bersih setelah tagihan 30 hari: ${formatCurrency(s.projectedCashAfter30dBills)}',
          '  • Est. net cash after 30d bills: ${formatCurrency(s.projectedCashAfter30dBills)}',
        ),
      );
    }

    if (s.pacingAlerts.isNotEmpty) {
      buf.writeln(
        tr(
          '  🔥 Kategori lebih cepat dari ritme:',
          '  🔥 Categories running hot:',
        ),
      );
      for (final a in s.pacingAlerts.take(3)) {
        final pct = a.progress.percentUsed;
        if (a.level == PacingLevel.exceeded) {
          buf.writeln(
            '    - 🔴 ${a.progress.budget.category}: $pct% (over ${formatCurrency(-a.progress.remaining)})',
          );
        } else {
          buf.writeln(
            tr(
              '    - 🟠 ${a.progress.budget.category}: $pct% terpakai · batas aman ${formatCurrency(a.safeDailyRemaining)}/hr',
              '    - 🟠 ${a.progress.budget.category}: $pct% used · cap at ${formatCurrency(a.safeDailyRemaining)}/day',
            ),
          );
        }
      }
    } else if (s.hasBudgets) {
      buf.writeln(
        tr(
          '  🟢 Ritme budget kategori masih terkendali.',
          '  🟢 Category budget pacing looks healthy.',
        ),
      );
    }
    return buf.toString().trimRight();
  }
}
