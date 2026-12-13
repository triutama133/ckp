import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

class ChatQueryAnswer {
  final String text;
  final List<TransactionModel>? transactions;
  final List<IouEntry>? ious;

  const ChatQueryAnswer({required this.text, this.transactions, this.ious});
}

/// Shared financial Q&A responder used by both in-app [ChatScreen] and
/// Notification Direct Reply so users get identical answers from anywhere.
class ChatQaService {
  ChatQaService._();

  static Future<ChatQueryAnswer> answerQuery(
    Map<String, dynamic> intent, {
    String? groupId,
  }) async {
    final queryType = intent['queryType']?.toString() ?? '';
    final target = intent['target']?.toString().trim();
    final period = intent['period'] as Map<String, dynamic>?;

    final now = DateTime.now();
    final start =
        (period?['start'] as DateTime?) ?? DateTime(now.year, now.month, 1);
    final end =
        (period?['end'] as DateTime?) ??
        DateTime(
          now.year,
          now.month + 1,
          1,
        ).subtract(const Duration(milliseconds: 1));
    final periodLabel = (period?['label'] as String?)?.trim().isNotEmpty == true
        ? localizedPeriodLabel(period!['label'] as String)
        : tr('bulan ini', 'this month');

    switch (queryType) {
      case 'budget':
        return _answerBudget(
          target: target,
          start: start,
          end: end,
          groupId: groupId,
        );
      case 'account':
        return _answerAccount(target: target, groupId: groupId);
      case 'goal':
        return _answerGoal(target: target, groupId: groupId);
      case 'compare':
        return _answerCompare(groupId: groupId);
      case 'iou':
        return _answerIou(groupId: groupId);
      case 'installment':
        return _answerInstallments(groupId: groupId);
      case 'top_expense':
        return _answerTopExpense(
          start: start,
          end: end,
          periodLabel: periodLabel,
          groupId: groupId,
        );
      case 'why_spend':
        return _answerWhySpend(
          start: start,
          end: end,
          periodLabel: periodLabel,
          groupId: groupId,
        );
      case 'safe_spend':
        final snap = await CashflowService.instance.loadSnapshot(
          groupId: groupId,
        );
        return ChatQueryAnswer(
          text: CashflowService.formatSafeSpendReply(snap),
        );
      case 'cashflow':
        final snap = await CashflowService.instance.loadSnapshot(
          groupId: groupId,
        );
        return ChatQueryAnswer(
          text: CashflowService.formatCashflowForecastReply(snap),
        );
      case 'category':
        return _answerCategorySpend(
          target: target ?? '',
          start: start,
          end: end,
          periodLabel: periodLabel,
          groupId: groupId,
        );
      default:
        return ChatQueryAnswer(
          text: tr(
            'Aku belum menemukan data untuk pertanyaan itu.',
            'I could not find data for that question.',
          ),
        );
    }
  }

  static Future<ChatQueryAnswer> _answerBudget({
    required String? target,
    required DateTime start,
    required DateTime end,
    String? groupId,
  }) async {
    final budgets = await DBService.instance.getBudgets(groupId: groupId);
    if (budgets.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '💡 Belum ada budget yang diatur untuk kantong ini. Buka Menu → Anggaran untuk membuatnya.',
          '💡 No budgets configured for this space yet. Open Menu → Budgets to set one.',
        ),
      );
    }

    final monthTxs = await DBService.instance.getTransactionsBetween(
      start,
      end,
      groupId: groupId,
    );
    var progresses = computeBudgetProgress(budgets, monthTxs);

    if (target != null && target.isNotEmpty) {
      final needle = target.toLowerCase();
      final matched = progresses
          .where((p) => p.budget.category.toLowerCase().contains(needle))
          .toList();
      if (matched.isEmpty) {
        return ChatQueryAnswer(
          text: tr(
            '💡 Belum ada budget untuk kategori "$target". Budget aktif: ${progresses.map((e) => e.budget.category).join(', ')}.',
            '💡 No budget found for "$target". Active budgets: ${progresses.map((e) => e.budget.category).join(', ')}.',
          ),
        );
      }
      progresses = matched;
    }

    final buf = StringBuffer();
    buf.writeln(tr('💰 Status Budget Bulan Ini:', '💰 Monthly Budget Status:'));
    for (final p in progresses.take(6)) {
      final icon = p.status == BudgetStatus.exceeded
          ? '🔴'
          : (p.status == BudgetStatus.warning ? '🟡' : '🟢');
      final remLabel = p.remaining >= 0
          ? tr(
              'sisa ${formatCurrency(p.remaining)}',
              '${formatCurrency(p.remaining)} left',
            )
          : tr(
              'over ${formatCurrency(-p.remaining)}',
              'over by ${formatCurrency(-p.remaining)}',
            );
      buf.writeln(
        '  $icon ${p.budget.category}: ${formatCurrency(p.spent)} / ${formatCurrency(p.budget.limitAmount)} (${p.percentUsed}% · $remLabel)',
      );
    }
    return ChatQueryAnswer(text: buf.toString().trimRight());
  }

  static Future<ChatQueryAnswer> _answerAccount({
    required String? target,
    String? groupId,
  }) async {
    final all = await DBService.instance.getAccounts();
    final scoped = all.where((a) {
      if (groupId != null && groupId != 'all') {
        return a.scope == 'group' && a.groupId == groupId;
      }
      return a.scope == 'personal' || a.groupId == null;
    }).toList();

    if (scoped.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '🏦 Belum ada akun di kantong ini.',
          '🏦 No accounts found in this space yet.',
        ),
      );
    }

    final needle = (target ?? '').toLowerCase();
    final matches = needle.isEmpty
        ? scoped
        : scoped.where((a) => a.name.toLowerCase().contains(needle)).toList();

    if (matches.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '🏦 Akun "$target" tidak ditemukan. Akun tersedia: ${scoped.map((a) => a.name).join(', ')}.',
          '🏦 Account "$target" not found. Available accounts: ${scoped.map((a) => a.name).join(', ')}.',
        ),
      );
    }

    if (matches.length == 1) {
      final a = matches.first;
      return ChatQueryAnswer(
        text: tr(
          '💳 Saldo ${a.name}: ${formatCurrency(a.balance)}',
          '💳 ${a.name} balance: ${formatCurrency(a.balance)}',
        ),
      );
    }

    final total = matches.fold<double>(0, (s, a) => s + a.balance);
    final buf = StringBuffer();
    buf.writeln(tr('🏦 Saldo Akun:', '🏦 Account Balances:'));
    for (final a in matches.take(8)) {
      buf.writeln('  • ${a.name}: ${formatCurrency(a.balance)}');
    }
    buf.write(
      tr('Total: ${formatCurrency(total)}', 'Total: ${formatCurrency(total)}'),
    );
    return ChatQueryAnswer(text: buf.toString());
  }

  static Future<ChatQueryAnswer> _answerGoal({
    required String? target,
    String? groupId,
  }) async {
    final goals = await DBService.instance.getGoals(
      activeOnly: true,
      groupId: groupId,
      scope: groupId == null ? 'personal' : null,
    );
    if (goals.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '🎯 Belum ada target tabungan aktif.',
          '🎯 No active savings goals yet.',
        ),
      );
    }

    final needle = (target ?? '').toLowerCase();
    final matches = needle.isEmpty
        ? goals
        : goals.where((g) => g.name.toLowerCase().contains(needle)).toList();
    final list = matches.isEmpty ? goals : matches;

    final buf = StringBuffer();
    buf.writeln(tr('🎯 Progress Target:', '🎯 Goal Progress:'));
    for (final g in list.take(5)) {
      final remaining = (g.targetAmount - g.currentAmount).clamp(
        0.0,
        double.infinity,
      );
      final pct = g.progressPercentage.toStringAsFixed(0);
      buf.writeln(
        '  • ${g.name}: ${formatCurrency(g.currentAmount)} / ${formatCurrency(g.targetAmount)} ($pct% · ${tr('kurang ${formatCurrency(remaining)}', '${formatCurrency(remaining)} left')})',
      );
    }
    return ChatQueryAnswer(text: buf.toString().trimRight());
  }

  static Future<ChatQueryAnswer> _answerCompare({String? groupId}) async {
    final now = DateTime.now();
    final thisStart = DateTime(now.year, now.month, 1);
    final thisEnd = DateTime(
      now.year,
      now.month + 1,
      1,
    ).subtract(const Duration(milliseconds: 1));
    final prevMonth = DateTime(now.year, now.month - 1, 1);
    final prevStart = DateTime(prevMonth.year, prevMonth.month, 1);
    final prevEnd = DateTime(
      prevMonth.year,
      prevMonth.month + 1,
      1,
    ).subtract(const Duration(milliseconds: 1));

    final cur = await DBService.instance.getTotalsBetween(
      thisStart,
      thisEnd,
      groupId: groupId,
    );
    final prev = await DBService.instance.getTotalsBetween(
      prevStart,
      prevEnd,
      groupId: groupId,
    );

    final curExp = (cur['expense'] as num).toDouble();
    final prevExp = (prev['expense'] as num).toDouble();
    final curInc = (cur['income'] as num).toDouble();
    final prevInc = (prev['income'] as num).toDouble();

    final diff = curExp - prevExp;
    final pct = prevExp > 0 ? (diff / prevExp * 100).round() : null;
    final trend = diff > 0
        ? tr('naik', 'up')
        : (diff < 0 ? tr('turun', 'down') : tr('sama', 'flat'));
    final absDiff = diff.abs();

    final pctStr = pct == null ? '' : ' (${pct >= 0 ? '+' : ''}$pct%)';
    return ChatQueryAnswer(
      text: tr(
        '📈 Perbandingan Pengeluaran:\n'
            '  • Bulan ini: ${formatCurrency(curExp)} (masuk ${formatCurrency(curInc)})\n'
            '  • Bulan lalu: ${formatCurrency(prevExp)} (masuk ${formatCurrency(prevInc)})\n'
            '  • Selisih: $trend ${formatCurrency(absDiff)}$pctStr',
        '📈 Monthly Comparison:\n'
            '  • This month: ${formatCurrency(curExp)} (in ${formatCurrency(curInc)})\n'
            '  • Last month: ${formatCurrency(prevExp)} (in ${formatCurrency(prevInc)})\n'
            '  • Change: $trend ${formatCurrency(absDiff)}$pctStr',
      ),
    );
  }

  static Future<ChatQueryAnswer> _answerCategorySpend({
    required String target,
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    String? groupId,
  }) async {
    final txs = await DBService.instance.getTransactionsBetween(
      start,
      end,
      groupId: groupId,
    );
    final needle = target.toLowerCase();
    final matching = txs.where((t) {
      if (!countsAsExpense(
        isIncome: t.isIncome,
        type: t.type,
        goalId: t.goalId,
      )) {
        return false;
      }
      final cat = (t.category ?? '').toLowerCase();
      final desc = (t.description ?? '').toLowerCase();
      return cat.contains(needle) || desc.contains(needle);
    }).toList();

    final total = matching.fold<double>(0, (s, t) => s + t.amount);
    if (matching.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '🔍 Tidak ada pengeluaran "$target" pada $periodLabel.',
          '🔍 No spending matching "$target" in $periodLabel.',
        ),
        transactions: const [],
      );
    }

    return ChatQueryAnswer(
      text: tr(
        '💸 Total "$target" ($periodLabel): ${formatCurrency(total)} dari ${matching.length} transaksi.',
        '💸 Total for "$target" ($periodLabel): ${formatCurrency(total)} across ${enCount(matching.length, 'transaction')}.',
      ),
      transactions: matching.take(10).toList(),
    );
  }

  static Future<ChatQueryAnswer> _answerTopExpense({
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    String? groupId,
  }) async {
    final txs = await DBService.instance.getTransactionsBetween(
      start,
      end,
      groupId: groupId,
    );
    final spent = txs
        .where(
          (t) => countsAsExpense(
            isIncome: t.isIncome,
            type: t.type,
            goalId: t.goalId,
          ),
        )
        .toList();
    if (spent.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '🔍 Belum ada pengeluaran pada $periodLabel.',
          '🔍 No spending recorded in $periodLabel yet.',
        ),
      );
    }

    final byCategory = <String, double>{};
    for (final t in spent) {
      final name = (t.category ?? '').trim().isEmpty
          ? tr('Lainnya', 'Other')
          : t.category!.trim();
      byCategory[name] = (byCategory[name] ?? 0) + t.amount;
    }
    final top = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = spent.fold<double>(0, (s, t) => s + t.amount);
    final lines = top
        .take(3)
        .map((e) {
          final pct = total > 0 ? (e.value / total * 100).round() : 0;
          return '  • ${e.key}: ${formatCurrency(e.value)} ($pct%)';
        })
        .join('\n');

    final biggest = [...spent]..sort((a, b) => b.amount.compareTo(a.amount));
    return ChatQueryAnswer(
      text: tr(
        '🏆 Pengeluaran terbesar ($periodLabel):\n$lines\n'
            'Total: ${formatCurrency(total)}',
        '🏆 Biggest spending ($periodLabel):\n$lines\n'
            'Total: ${formatCurrency(total)}',
      ),
      transactions: biggest.take(3).toList(),
    );
  }

  static Future<ChatQueryAnswer> _answerIou({String? groupId}) async {
    final open = await DBService.instance.getOpenIous(groupId: groupId);
    if (open.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '✅ Tidak ada piutang, talangan, atau hutang aktif saat ini.',
          '✅ No open receivables, reimbursements, or debts right now.',
        ),
        ious: const [],
      );
    }
    final receivables = open.where((e) => e.isReceivable).toList();
    final payables = open.where((e) => !e.isReceivable).toList();
    final totalRecv = receivables.fold<double>(
      0,
      (s, e) => s + e.remainingAmount,
    );
    final totalPay = payables.fold<double>(0, (s, e) => s + e.remainingAmount);

    final buf = StringBuffer();
    if (receivables.isNotEmpty) {
      buf.writeln(
        tr(
          '🤝 Piutang / Talangan aktif (${formatCurrency(totalRecv)}):',
          '🤝 Open Receivables / Reimbursements (${formatCurrency(totalRecv)}):',
        ),
      );
      for (final e in receivables.take(6)) {
        buf.writeln(
          '  • ${e.person}: ${formatCurrency(e.remainingAmount)}${e.note != null && e.note!.isNotEmpty ? ' (${e.note})' : ''}',
        );
      }
    }
    if (payables.isNotEmpty) {
      buf.writeln(
        tr(
          '🧾 Hutang yang harus dibayar (${formatCurrency(totalPay)}):',
          '🧾 Open Payables (${formatCurrency(totalPay)}):',
        ),
      );
      for (final e in payables.take(6)) {
        buf.writeln(
          '  • ${e.person}: ${formatCurrency(e.remainingAmount)}${e.note != null && e.note!.isNotEmpty ? ' (${e.note})' : ''}',
        );
      }
    }
    buf.write(
      tr(
        'Ketik "<nama> udah bayar" untuk melunasi otomatis.',
        'Type "<name> paid back" to settle automatically.',
      ),
    );
    return ChatQueryAnswer(text: buf.toString(), ious: open);
  }

  static Future<ChatQueryAnswer> _answerInstallments({String? groupId}) async {
    final plans = await DBService.instance.getActiveInstallments(
      groupId: groupId,
    );
    if (plans.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '✅ Tidak ada cicilan / PayLater aktif saat ini.',
          '✅ No active installments / PayLater plans right now.',
        ),
      );
    }
    final totalMonthly = plans.fold<double>(0, (s, p) => s + p.monthlyAmount);
    final totalDebt = plans.fold<double>(0, (s, p) => s + p.remainingTotal);
    final buf = StringBuffer();
    buf.writeln(
      tr(
        '💳 Cicilan / PayLater Aktif (${formatCurrency(totalMonthly)}/bln · total sisa ${formatCurrency(totalDebt)}):',
        '💳 Active Installments (${formatCurrency(totalMonthly)}/mo · ${formatCurrency(totalDebt)} total left):',
      ),
    );
    for (final p in plans.take(6)) {
      final payoff = formatLocalizedDate(p.estimatedPayoffDate, 'MMM yyyy');
      buf.writeln(
        '  • ${p.title}: ${p.paidMonths}/${p.totalMonths} ${tr('bln', 'mo')} · ${formatCurrency(p.monthlyAmount)}/bln (${tr('lunas $payoff', 'payoff $payoff')})',
      );
    }
    buf.write(
      tr(
        'Ketik "bayar cicilan <nama>" untuk mencatat pembayaran bulan ini.',
        'Type "pay installment <name>" to record this month’s payment.',
      ),
    );
    return ChatQueryAnswer(text: buf.toString());
  }

  static Future<ChatQueryAnswer> _answerWhySpend({
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    String? groupId,
  }) async {
    bool isExpenseTx(TransactionModel t) =>
        countsAsExpense(isIncome: t.isIncome, type: t.type, goalId: t.goalId);

    final currTxs = await DBService.instance.getTransactionsBetween(
      start,
      end,
      groupId: groupId,
    );
    final currSpent = currTxs.where(isExpenseTx).toList();
    if (currSpent.isEmpty) {
      return ChatQueryAnswer(
        text: tr(
          '🔍 Belum ada pengeluaran pada $periodLabel untuk dianalisis.',
          '🔍 No expenses recorded in $periodLabel to analyze yet.',
        ),
      );
    }

    final span = end.difference(start);
    final prevEnd = start.subtract(const Duration(milliseconds: 1));
    final prevStart = prevEnd.subtract(span);
    final prevTxs = await DBService.instance.getTransactionsBetween(
      prevStart,
      prevEnd,
      groupId: groupId,
    );
    final prevSpent = prevTxs.where(isExpenseTx).toList();

    Map<String, double> groupByCat(List<TransactionModel> rows) {
      final map = <String, double>{};
      for (final t in rows) {
        final name = (t.category ?? '').trim().isEmpty
            ? tr('Lainnya', 'Other')
            : t.category!.trim();
        map[name] = (map[name] ?? 0) + t.amount;
      }
      return map;
    }

    final currCats = groupByCat(currSpent);
    final prevCats = groupByCat(prevSpent);
    final currTotal = currSpent.fold<double>(0, (s, t) => s + t.amount);
    final prevTotal = prevSpent.fold<double>(0, (s, t) => s + t.amount);

    final spikes = currCats.entries.map((e) {
      final prevVal = prevCats[e.key] ?? 0.0;
      return (
        category: e.key,
        current: e.value,
        previous: prevVal,
        delta: e.value - prevVal,
      );
    }).toList()..sort((a, b) => b.delta.compareTo(a.delta));

    final outliers = [...currSpent]
      ..sort((a, b) => b.amount.compareTo(a.amount));
    final cashflow = await CashflowService.instance.loadSnapshot(
      groupId: groupId,
    );

    final buf = StringBuffer();
    if (prevTotal > 0) {
      final diff = currTotal - prevTotal;
      final pct = (diff / prevTotal * 100).round();
      final trendLine = diff > 0
          ? tr(
              '📈 Pengeluaran $periodLabel naik ${pct.abs()}% (+${formatCurrency(diff)}) menjadi ${formatCurrency(currTotal)} dibanding periode sebelumnya (${formatCurrency(prevTotal)}).',
              '📈 Spending in $periodLabel is up ${pct.abs()}% (+${formatCurrency(diff)}) to ${formatCurrency(currTotal)} vs ${formatCurrency(prevTotal)} prior.',
            )
          : tr(
              '📉 Pengeluaran $periodLabel sebenarnya turun ${pct.abs()}% (${formatCurrency(diff.abs())}) ke ${formatCurrency(currTotal)}, namun beberapa pos tetap dominan:',
              '📉 Spending in $periodLabel is actually down ${pct.abs()}% (${formatCurrency(diff.abs())}) to ${formatCurrency(currTotal)}, driven mainly by:',
            );
      buf.writeln(trendLine);
    } else {
      buf.writeln(
        tr(
          '🔍 Total pengeluaran $periodLabel: ${formatCurrency(currTotal)}. Pemicu utamanya:',
          '🔍 Total spending in $periodLabel: ${formatCurrency(currTotal)}. Top drivers:',
        ),
      );
    }

    buf.writeln(tr('🔥 Pemicu kategori:', '🔥 Category drivers:'));
    for (final s in spikes.take(2)) {
      if (s.previous > 0 && s.delta > 0) {
        final pct = (s.delta / s.previous * 100).round();
        buf.writeln(
          '  • ${s.category}: ${formatCurrency(s.current)} (+${formatCurrency(s.delta)} / +$pct%)',
        );
      } else {
        final share = currTotal > 0 ? (s.current / currTotal * 100).round() : 0;
        buf.writeln(
          '  • ${s.category}: ${formatCurrency(s.current)} ($share%)',
        );
      }
    }

    if (outliers.isNotEmpty) {
      final topOne = outliers.first;
      final title = (topOne.description ?? '').trim().isNotEmpty
          ? topOne.description!.trim()
          : (topOne.category ?? tr('Transaksi', 'Transaction'));
      buf.writeln(
        tr(
          '💸 Transaksi terbesar: $title (${formatCurrency(topOne.amount)})',
          '💸 Largest single spend: $title (${formatCurrency(topOne.amount)})',
        ),
      );
    }

    if (cashflow.activeInstallmentMonthlyTotal > 0) {
      buf.writeln(
        tr(
          '💳 Beban cicilan rutin: ${formatCurrency(cashflow.activeInstallmentMonthlyTotal)}/bln',
          '💳 Recurring installment load: ${formatCurrency(cashflow.activeInstallmentMonthlyTotal)}/mo',
        ),
      );
    }

    if (cashflow.dailySafeToSpend > 0) {
      buf.write(
        tr(
          '🛡️ Sisa batas aman jajan: ${formatCurrency(cashflow.dailySafeToSpend)}/hari.',
          '🛡️ Safe-to-spend remaining: ${formatCurrency(cashflow.dailySafeToSpend)}/day.',
        ),
      );
    }

    return ChatQueryAnswer(
      text: buf.toString().trimRight(),
      transactions: outliers.take(3).toList(),
    );
  }
}
