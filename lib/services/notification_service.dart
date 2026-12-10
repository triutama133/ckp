import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';

class SmartNotificationService {
  SmartNotificationService._();
  static final SmartNotificationService instance = SmartNotificationService._();

  FlutterLocalNotificationsPlugin get _notifications =>
      QuickReplyNotificationService.instance.plugin;
  bool _isInitialized = false;

  Future<void> initialize() async {
    if (_isInitialized) return;

    await QuickReplyNotificationService.instance.ensurePluginInitialized();
    await _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    _isInitialized = true;
  }

  /// Generate and show smart insights based on financial data
  Future<List<SmartInsight>> generateInsights() async {
    final insights = <SmartInsight>[];
    final now = DateTime.now();
    final startOfMonth = DateTime(now.year, now.month, 1);
    final endOfMonth = DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    // Get monthly stats
    final monthlyStats = await DBService.instance.getTotalsBetween(
      startOfMonth,
      endOfMonth,
    );
    final income = (monthlyStats['income'] as num?)?.toDouble() ?? 0;
    final expense = (monthlyStats['expense'] as num?)?.toDouble() ?? 0;
    final saving = (monthlyStats['saving'] as num?)?.toDouble() ?? 0;

    // Get goals
    final goals = await DBService.instance.getGoals(
      activeOnly: true,
      groupId: 'all',
    );

    // Insight 1: Spending vs Income
    if (income > 0 && expense > income * 0.8) {
      insights.add(
        SmartInsight(
          type: InsightType.warning,
          title: tr('Pengeluaran Tinggi!', 'High Spending!'),
          message: tr(
            'Pengeluaran bulan ini sudah ${(expense / income * 100).toStringAsFixed(0)}% dari pemasukan. Pertimbangkan untuk mengurangi pengeluaran.',
            'This month\'s spending is ${(expense / income * 100).toStringAsFixed(0)}% of income. Consider trimming expenses.',
          ),
          priority: InsightPriority.high,
          source: tr(
            'Sumber: Data transaksi bulan berjalan',
            'Source: Current month transactions',
          ),
        ),
      );
    }

    // Insight 2: Positive balance
    if (income > expense && (income - expense) > income * 0.2) {
      insights.add(
        SmartInsight(
          type: InsightType.positive,
          title: tr('Keuangan Sehat!', 'Healthy Finances!'),
          message: tr(
            'Saldo bulan ini positif ${formatRupiah(income - expense)}. Pertimbangkan untuk menabung lebih.',
            'Positive balance of ${formatRupiah(income - expense)} this month. Consider saving more.',
          ),
          priority: InsightPriority.medium,
          source: tr(
            'Sumber: Analisis pendapatan vs pengeluaran',
            'Source: Income vs. expense analysis',
          ),
        ),
      );
    }

    // Insight 3: Goal progress
    for (final goal in goals) {
      final progress = goal.progressPercentage;

      if (progress >= 90 && progress < 100) {
        insights.add(
          SmartInsight(
            type: InsightType.positive,
            title: tr('Hampir Tercapai!', 'Almost There!'),
            message: tr(
              'Target "${goal.name}" sudah ${progress.toStringAsFixed(0)}%! Kurang ${formatRupiah(goal.targetAmount - goal.currentAmount)} lagi.',
              'Goal "${goal.name}" is ${progress.toStringAsFixed(0)}% complete! ${formatRupiah(goal.targetAmount - goal.currentAmount)} remaining.',
            ),
            priority: InsightPriority.high,
            goalId: goal.id,
            source: tr(
              'Sumber: Progress target finansial',
              'Source: Financial goal progress',
            ),
          ),
        );
      } else if (progress < 20 && goal.targetDate != null) {
        final daysLeft = goal.targetDate!.difference(now).inDays;
        if (daysLeft > 0 && daysLeft < 90) {
          final monthlyNeeded =
              (goal.targetAmount - goal.currentAmount) / (daysLeft / 30);
          insights.add(
            SmartInsight(
              type: InsightType.info,
              title: tr('Target "${goal.name}"', 'Goal "${goal.name}"'),
              message: tr(
                'Untuk mencapai target dalam $daysLeft hari, perlu menabung ${formatRupiah(monthlyNeeded)} per bulan.',
                'Save ${formatRupiah(monthlyNeeded)}/month to hit your target in $daysLeft days.',
              ),
              priority: InsightPriority.medium,
              goalId: goal.id,
              source: tr(
                'Sumber: Target date & sisa target',
                'Source: Target date & remaining amount',
              ),
            ),
          );
        }
      }
    }

    // Insight 4: Saving habit
    if (saving < income * 0.1 && income > 0) {
      insights.add(
        SmartInsight(
          type: InsightType.info,
          title: tr('Tips Menabung', 'Savings Tip'),
          message: tr(
            'Cobalah menabung minimal 10% dari pemasukan (${formatRupiah(income * 0.1)}) setiap bulan.',
            'Try saving at least 10% of your income (${formatRupiah(income * 0.1)}) each month.',
          ),
          priority: InsightPriority.low,
          source: tr(
            'Sumber: Aturan tabungan 10% sederhana',
            'Source: 10% savings rule of thumb',
          ),
        ),
      );
    }

    // Insight 5: Emergency fund - based on average monthly salary
    final accounts = await DBService.instance.getAccounts();
    final totalBalance = accounts.fold<double>(
      0,
      (sum, acc) => sum + acc.balance,
    );

    // Calculate average monthly salary from last 3 months
    final threeMonthsAgo = DateTime(now.year, now.month - 3, 1);
    final lastThreeMonthsTx = await DBService.instance.getTransactionsBetween(
      threeMonthsAgo,
      now,
    );
    final salaryTotal = lastThreeMonthsTx
        .where((tx) {
          final cat = (tx.category ?? '').toLowerCase();
          return tx.isIncome &&
              (cat.contains('gaji') ||
                  cat.contains('tunjangan') ||
                  cat.contains('salary'));
        })
        .fold<double>(0, (sum, tx) => sum + tx.amount);
    final avgMonthlySalary = salaryTotal / 3;

    final recommendedEmergencyFund =
        avgMonthlySalary * 6; // 6 months of avg salary

    if (totalBalance < recommendedEmergencyFund && avgMonthlySalary > 0) {
      insights.add(
        SmartInsight(
          type: InsightType.warning,
          title: tr('Dana Darurat', 'Emergency Fund'),
          message: tr(
            'Dana darurat yang direkomendasikan adalah ${formatRupiah(recommendedEmergencyFund)} (6x rata-rata gaji per bulan). Saat ini: ${formatRupiah(totalBalance)}.',
            'Recommended emergency fund is ${formatRupiah(recommendedEmergencyFund)} (6x average monthly income). Current: ${formatRupiah(totalBalance)}.',
          ),
          priority: InsightPriority.medium,
          source: tr(
            'Sumber: Rata-rata gaji 3 bulan terakhir',
            'Source: 3-month income average',
          ),
        ),
      );
    }

    // Insight 6: Spending trend (compare with last month)
    final lastMonthStart = DateTime(now.year, now.month - 1, 1);
    final lastMonthEnd = DateTime(now.year, now.month, 0, 23, 59, 59);
    final lastMonthStats = await DBService.instance.getTotalsBetween(
      lastMonthStart,
      lastMonthEnd,
    );
    final lastMonthExpense =
        (lastMonthStats['expense'] as num?)?.toDouble() ?? 0;

    if (lastMonthExpense > 0 && expense > 0) {
      final changePercent =
          ((expense - lastMonthExpense) / lastMonthExpense * 100);
      if (changePercent > 20) {
        insights.add(
          SmartInsight(
            type: InsightType.warning,
            title: tr('Pengeluaran Naik Signifikan', 'Spending Up Sharply'),
            message: tr(
              'Pengeluaran bulan ini naik ${changePercent.toStringAsFixed(0)}% dibanding bulan lalu. Periksa kategori pengeluaran terbesar.',
              'Spending is up ${changePercent.toStringAsFixed(0)}% vs last month. Review your top expense categories.',
            ),
            priority: InsightPriority.high,
            source: tr(
              'Sumber: Perbandingan pengeluaran bulan ini vs bulan lalu',
              'Source: Month-over-month expense comparison',
            ),
          ),
        );
      } else if (changePercent < -15) {
        insights.add(
          SmartInsight(
            type: InsightType.positive,
            title: tr('Pengeluaran Menurun!', 'Spending Down!'),
            message: tr(
              'Hebat! Pengeluaran turun ${changePercent.abs().toStringAsFixed(0)}% dibanding bulan lalu. Pertahankan!',
              'Great! Spending dropped ${changePercent.abs().toStringAsFixed(0)}% vs last month. Keep it up!',
            ),
            priority: InsightPriority.medium,
            source: tr(
              'Sumber: Perbandingan pengeluaran bulan ini vs bulan lalu',
              'Source: Month-over-month expense comparison',
            ),
          ),
        );
      }
    }

    // Insight 7: Top expense category warning
    final transactions = await DBService.instance.getTransactionsBetween(
      startOfMonth,
      endOfMonth,
    );
    final categoryTotals = <String, double>{};
    for (final tx in transactions) {
      if (!tx.isIncome && tx.category != null) {
        categoryTotals[tx.category!] =
            (categoryTotals[tx.category!] ?? 0) + tx.amount;
      }
    }
    if (categoryTotals.isNotEmpty && expense > 0) {
      final topCategory = categoryTotals.entries.reduce(
        (a, b) => a.value > b.value ? a : b,
      );
      if (topCategory.value > expense * 0.3) {
        insights.add(
          SmartInsight(
            type: InsightType.info,
            title: tr(
              'Kategori Terbesar: ${topCategory.key}',
              'Top Category: ${topCategory.key}',
            ),
            message: tr(
              '${formatRupiah(topCategory.value)} (${(topCategory.value / expense * 100).toStringAsFixed(0)}% dari total pengeluaran). Cek apakah bisa dihemat.',
              '${formatRupiah(topCategory.value)} (${(topCategory.value / expense * 100).toStringAsFixed(0)}% of total expenses). See if you can trim it.',
            ),
            priority: InsightPriority.medium,
            source: tr(
              'Sumber: Analisis kategori pengeluaran bulan ini',
              'Source: Monthly category breakdown',
            ),
          ),
        );
      }
    }

    // Insight 7b: Monthly category budget warnings
    try {
      final activeGroup = ActiveSpace.instance.groupId.value;
      final budgets = await DBService.instance.getBudgets(groupId: activeGroup);
      if (budgets.isNotEmpty) {
        final scopedTxs = await DBService.instance.getTransactionsBetween(
          startOfMonth,
          endOfMonth,
          groupId: activeGroup,
        );
        for (final p in computeBudgetProgress(budgets, scopedTxs)) {
          if (p.status == BudgetStatus.exceeded) {
            insights.add(
              SmartInsight(
                type: InsightType.warning,
                title: tr(
                  'Anggaran ${p.budget.category} Terlampaui',
                  '${p.budget.category} Budget Exceeded',
                ),
                message: tr(
                  'Sudah terpakai ${formatRupiah(p.spent)} dari batas ${formatRupiah(p.budget.limitAmount)} (${p.percentUsed}%).',
                  'Spent ${formatRupiah(p.spent)} of ${formatRupiah(p.budget.limitAmount)} (${p.percentUsed}%).',
                ),
                priority: InsightPriority.high,
                source: tr(
                  'Sumber: Anggaran kategori bulan ini',
                  'Source: Monthly category budgets',
                ),
              ),
            );
          } else if (p.status == BudgetStatus.warning) {
            insights.add(
              SmartInsight(
                type: InsightType.warning,
                title: tr(
                  'Anggaran ${p.budget.category} Hampir Habis',
                  '${p.budget.category} Budget Nearly Full',
                ),
                message: tr(
                  'Terpakai ${p.percentUsed}% (${formatRupiah(p.spent)} dari ${formatRupiah(p.budget.limitAmount)}). Sisa ${formatRupiah(p.remaining)}.',
                  'Used ${p.percentUsed}% (${formatRupiah(p.spent)} of ${formatRupiah(p.budget.limitAmount)}). ${formatRupiah(p.remaining)} remaining.',
                ),
                priority: InsightPriority.high,
                source: tr(
                  'Sumber: Anggaran kategori bulan ini',
                  'Source: Monthly category budgets',
                ),
              ),
            );
          }
        }
      }
    } catch (_) {}

    // Insight 7c: Recurring / planned bills overdue or due within 3 days
    try {
      final activeGroup = ActiveSpace.instance.groupId.value;
      final rules = await DBService.instance.getRecurringRules(
        groupId: activeGroup,
        activeOnly: true,
      );
      final today = DateTime(now.year, now.month, now.day);
      for (final rule in rules) {
        final due = DateTime(
          rule.nextDueDate.year,
          rule.nextDueDate.month,
          rule.nextDueDate.day,
        );
        final diffDays = due.difference(today).inDays;
        final kindLabel = rule.isIncome
            ? tr('Pemasukan rutin', 'Recurring income')
            : tr('Tagihan', 'Bill');
        if (diffDays < 0) {
          insights.add(
            SmartInsight(
              type: InsightType.warning,
              title: tr(
                'Tagihan Terlambat: ${rule.title}',
                'Overdue: ${rule.title}',
              ),
              message: tr(
                '$kindLabel ${formatRupiah(rule.amount)} melewati jatuh tempo ${-diffDays} hari lalu.',
                '$kindLabel ${formatRupiah(rule.amount)} was due ${-diffDays} days ago.',
              ),
              priority: InsightPriority.high,
              source: tr(
                'Sumber: Tagihan & Rutin',
                'Source: Bills & Recurring',
              ),
            ),
          );
        } else if (diffDays <= 3) {
          insights.add(
            SmartInsight(
              type: diffDays == 0 ? InsightType.warning : InsightType.info,
              title: diffDays == 0
                  ? tr(
                      'Jatuh Tempo Hari Ini: ${rule.title}',
                      'Due Today: ${rule.title}',
                    )
                  : tr(
                      'Segera Jatuh Tempo: ${rule.title}',
                      'Due Soon: ${rule.title}',
                    ),
              message: diffDays == 0
                  ? tr(
                      '$kindLabel ${formatRupiah(rule.amount)} jatuh tempo hari ini.',
                      '$kindLabel ${formatRupiah(rule.amount)} is due today.',
                    )
                  : tr(
                      '$kindLabel ${formatRupiah(rule.amount)} jatuh tempo dalam $diffDays hari.',
                      '$kindLabel ${formatRupiah(rule.amount)} is due in $diffDays days.',
                    ),
              priority: InsightPriority.high,
              source: tr(
                'Sumber: Tagihan & Rutin',
                'Source: Bills & Recurring',
              ),
            ),
          );
        }
      }
    } catch (_) {}

    // Insight 7d: Proactive cashflow forecast (bill crunch & budget pacing)
    try {
      final activeGroup = ActiveSpace.instance.groupId.value;
      final cashflow = await CashflowService.instance.loadSnapshot(
        groupId: activeGroup,
      );
      if (cashflow.hasBillCrunch) {
        insights.add(
          SmartInsight(
            type: InsightType.warning,
            title: tr(
              'Waspada Tagihan Sebelum Gajian',
              'Upcoming Bill Crunch Alert',
            ),
            message: tr(
              'Kas saat ini kurang ${formatRupiah(cashflow.billShortfall)} untuk menutup tagihan rutin sebelum gajian tgl ${cashflow.window.paydayDay}.',
              'Current cash is short ${formatRupiah(cashflow.billShortfall)} for upcoming recurring bills before payday day ${cashflow.window.paydayDay}.',
            ),
            priority: InsightPriority.high,
            source: tr('Sumber: Radar Cashflow', 'Source: Cashflow Radar'),
          ),
        );
      }
      for (final p
          in cashflow.pacingAlerts
              .where((a) => a.level == PacingLevel.runningHot)
              .take(2)) {
        insights.add(
          SmartInsight(
            type: InsightType.warning,
            title: tr(
              '${p.progress.budget.category} Lebih Cepat dari Ritme',
              '${p.progress.budget.category} Running Hot',
            ),
            message: tr(
              'Baru ${(p.timeProgress * 100).round()}% siklus berjalan, sudah terpakai ${p.progress.percentUsed}%. Batas aman sisa: ${formatRupiah(p.safeDailyRemaining)}/hari.',
              '${(p.timeProgress * 100).round()}% through cycle with ${p.progress.percentUsed}% spent. Safe pace: ${formatRupiah(p.safeDailyRemaining)}/day.',
            ),
            priority: InsightPriority.medium,
            source: tr('Sumber: Radar Cashflow', 'Source: Cashflow Radar'),
          ),
        );
      }
    } catch (_) {}

    // Insight 8: Investment suggestion
    if (totalBalance > avgMonthlySalary * 3 && avgMonthlySalary > 0) {
      final investmentSuggestion = totalBalance * 0.2;
      insights.add(
        SmartInsight(
          type: InsightType.info,
          title: tr('Pertimbangkan Investasi', 'Consider Investing'),
          message: tr(
            'Saldo Anda sudah cukup stabil. Pertimbangkan investasi sekitar ${formatRupiah(investmentSuggestion)} untuk pertumbuhan jangka panjang.',
            'Your balance looks healthy. Consider investing around ${formatRupiah(investmentSuggestion)} for long-term growth.',
          ),
          priority: InsightPriority.low,
          source: tr(
            'Sumber: Rekomendasi alokasi aset sederhana',
            'Source: Simple asset allocation tip',
          ),
        ),
      );
    }

    // Insight 9: Saving rate highlight
    if (income > 0) {
      final savingRate = ((income - expense) / income * 100).clamp(-100, 100);
      if (savingRate >= 20) {
        insights.add(
          SmartInsight(
            type: InsightType.positive,
            title: tr('Rasio Menabung Bagus', 'Strong Savings Rate'),
            message: tr(
              'Rasio menabung bulan ini ${savingRate.toStringAsFixed(0)}%. Terus pertahankan untuk capai tujuan lebih cepat.',
              'Your savings rate is ${savingRate.toStringAsFixed(0)}% this month. Keep it up to reach your goals faster.',
            ),
            priority: InsightPriority.medium,
            source: tr(
              'Sumber: (Pemasukan - Pengeluaran) / Pemasukan',
              'Source: (Income - Expense) / Income',
            ),
          ),
        );
      } else if (savingRate >= 0 && savingRate < 10) {
        insights.add(
          SmartInsight(
            type: InsightType.info,
            title: tr('Rasio Menabung Rendah', 'Low Savings Rate'),
            message: tr(
              'Rasio menabung bulan ini ${savingRate.toStringAsFixed(0)}%. Coba sisihkan 10% agar dana darurat cepat terbentuk.',
              'Your savings rate is ${savingRate.toStringAsFixed(0)}% this month. Try setting aside 10% to grow your cushion.',
            ),
            priority: InsightPriority.low,
            source: tr(
              'Sumber: (Pemasukan - Pengeluaran) / Pemasukan',
              'Source: (Income - Expense) / Income',
            ),
          ),
        );
      }
    }

    // Insight 10: Transaction frequency
    if (monthlyStats['count'] != null) {
      final count = (monthlyStats['count'] as num?)?.toInt() ?? 0;
      if (count > 0) {
        final avgPerDay = (count / (endOfMonth.day)).toStringAsFixed(1);
        insights.add(
          SmartInsight(
            type: InsightType.info,
            title: tr('Kebiasaan Transaksi', 'Tracking Habit'),
            message: tr(
              'Rata-rata $avgPerDay transaksi per hari. Pertahankan pencatatan agar analisis makin akurat.',
              'Average of $avgPerDay transactions/day. Consistent tracking improves your insights.',
            ),
            priority: InsightPriority.low,
            source: tr(
              'Sumber: Jumlah transaksi bulan berjalan',
              'Source: Current month transaction count',
            ),
          ),
        );
      }
    }

    // Sort by priority
    insights.sort((a, b) => b.priority.index.compareTo(a.priority.index));

    return insights;
  }

  /// Show notification
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_isInitialized) await initialize();

    final androidDetails = AndroidNotificationDetails(
      'smart_insights',
      'Smart Insights',
      channelDescription: tr(
        'Notifikasi pintar tentang keuangan Anda',
        'Smart financial alerts and insights',
      ),
      importance: Importance.high,
      priority: Priority.high,
    );

    const iosDetails = DarwinNotificationDetails();

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.show(id, title, body, details, payload: payload);
  }

  /// Show daily insight notification
  Future<void> showDailyInsight() async {
    final insights = await generateInsights();
    if (insights.isEmpty) return;

    final topInsight = insights.first;
    await showNotification(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: topInsight.title,
      body: topInsight.message,
    );
  }

  /// Schedule daily insights
  Future<void> scheduleDailyInsights() async {
    if (!_isInitialized) await initialize();

    // Fallback daily reminder (content not dynamic in background)
    final androidDetails = AndroidNotificationDetails(
      'daily_reminder',
      'Daily Reminder',
      channelDescription: tr(
        'Pengingat harian untuk cek catatan keuangan',
        'Daily reminder to check your finances',
      ),
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notifications.periodicallyShow(
      1001,
      tr('Saatnya cek keuangan', 'Time to check your finances'),
      tr(
        'Buka aplikasi untuk melihat insight terbaru.',
        'Open CoinVlo to view your latest insights.',
      ),
      RepeatInterval.daily,
      details,
      androidAllowWhileIdle: true,
    );
  }

  Future<void> cancelDailyInsights() async {
    if (!_isInitialized) await initialize();
    await _notifications.cancel(1001);
  }

  /// Get spending pattern analysis
  Future<SpendingPattern> analyzeSpendingPattern() async {
    final now = DateTime.now();
    final last30Days = now.subtract(const Duration(days: 30));

    final stats = await DBService.instance.getTotalsBetween(last30Days, now);
    final expense = (stats['expense'] as num?)?.toDouble() ?? 0;
    final income = (stats['income'] as num?)?.toDouble() ?? 0;

    final avgDailyExpense = (expense / 30).toDouble();
    final savingRate = income > 0
        ? (((income - expense) / income * 100).toDouble())
        : 0.0;

    String pattern;
    if (expense > income * 0.9) {
      pattern = 'high_spender';
    } else if (savingRate > 30) {
      pattern = 'saver';
    } else if (savingRate > 10) {
      pattern = 'balanced';
    } else {
      pattern = 'moderate_spender';
    }

    return SpendingPattern(
      pattern: pattern,
      avgDailyExpense: avgDailyExpense,
      savingRate: savingRate,
      monthlyExpense: expense,
      monthlyIncome: income,
    );
  }
}

enum InsightType { positive, warning, info }

enum InsightPriority { low, medium, high }

class SmartInsight {
  final InsightType type;
  final String title;
  final String message;
  final InsightPriority priority;
  final String? goalId;
  final String? actionUrl;
  final String? source;

  SmartInsight({
    required this.type,
    required this.title,
    required this.message,
    required this.priority,
    this.goalId,
    this.actionUrl,
    this.source,
  });

  IconData get icon {
    switch (type) {
      case InsightType.positive:
        return Icons.check_circle;
      case InsightType.warning:
        return Icons.warning;
      case InsightType.info:
        return Icons.info;
    }
  }

  Color get color {
    switch (type) {
      case InsightType.positive:
        return Colors.green;
      case InsightType.warning:
        return Colors.orange;
      case InsightType.info:
        return Colors.blue;
    }
  }
}

class SpendingPattern {
  final String pattern;
  final double avgDailyExpense;
  final double savingRate;
  final double monthlyExpense;
  final double monthlyIncome;

  SpendingPattern({
    required this.pattern,
    required this.avgDailyExpense,
    required this.savingRate,
    required this.monthlyExpense,
    required this.monthlyIncome,
  });

  String get analysis {
    switch (pattern) {
      case 'high_spender':
        return tr(
          'Kamu cenderung menghabiskan sebagian besar pemasukan. Pertimbangkan untuk mengurangi pengeluaran.',
          'You tend to spend most of your income. Consider cutting back a little.',
        );
      case 'saver':
        return tr(
          'Luar biasa! Kamu menabung lebih dari 30% pemasukan. Terus pertahankan!',
          'Great! You are saving more than 30% of your income. Keep it up!',
        );
      case 'balanced':
        return tr(
          'Keuanganmu cukup seimbang. Tingkatkan tabungan untuk hasil lebih baik.',
          'Your finances look balanced. Save a bit more for an even better result.',
        );
      default:
        return tr(
          'Mulai biasakan menabung minimal 10% dari pemasukan setiap bulan.',
          'Start by saving at least 10% of your income each month.',
        );
    }
  }
}
