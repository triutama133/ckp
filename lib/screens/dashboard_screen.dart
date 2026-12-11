import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_tiles.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:catatan_keuangan_pintar/services/recurring_service.dart';
import 'package:catatan_keuangan_pintar/widgets/cashflow_card.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/brand.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/screens/budgets_screen.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/screens/recurring_screen.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/detected_tx_sheet.dart';
import 'package:catatan_keuangan_pintar/widgets/installment_sheet.dart';
import 'package:catatan_keuangan_pintar/widgets/iou_sheet.dart';
import 'package:catatan_keuangan_pintar/widgets/space_switcher.dart';
import 'package:fl_chart/fl_chart.dart';

class DashboardScreen extends HookWidget {
  /// Bumped by HomeScreen when the tab is re-entered: data refreshes in place
  /// (no rebuild, no full-screen spinner).
  final int refreshTick;

  /// Switches HomeScreen's bottom tab (e.g. 2 = Manual input).
  final ValueChanged<int>? onNavigateTab;

  /// Opens a Menu item by id (a tile on the Beranda card); `more` = Menu page.
  final void Function(String id)? onOpenMenuItem;

  const DashboardScreen({
    super.key,
    this.refreshTick = 0,
    this.onNavigateTab,
    this.onOpenMenuItem,
  });

  @override
  Widget build(BuildContext context) {
    final stats = useState<Map<String, dynamic>?>(null);
    final previousStats = useState<Map<String, dynamic>?>(null);
    final loadError = useState<String?>(null);
    final groups = useState<List<Group>>([]);
    final selectedGroupId = useState<String?>(null);
    final recent = useState<List<TransactionModel>>([]);
    final isLoading = useState(true);
    final selectedPeriod = useState('month'); // day, week, month, year, custom
    final chosenStart = useState<DateTime?>(null);
    final chosenEnd = useState<DateTime?>(null);
    final goldHoldings = useState<List<GoldHolding>>([]);
    final goldTypes = useState<List<GoldType>>([]);
    // Optional features the person switched on (Menu → Atur fitur).
    final features = useValueListenable(FeatureVisibility.instance.enabled);
    final goals = useState<List<Goal>>([]);
    final budgetProgress = useState<List<BudgetProgress>>([]);
    final accountCards = useState<List<Account>>([]);
    final upcomingBills = useState<List<RecurringRule>>([]);
    final openIous = useState<List<IouEntry>>([]);
    final activeInstallments = useState<List<InstallmentPlan>>([]);
    final cashflowSnapshot = useState<CashflowInsightSnapshot?>(null);
    final comparisonMode = useState<String?>(null); // null, 'month', 'year'
    final touchedPieIndex = useState<int>(-1);

    Future<void> loadGroupsAndPrefs() async {
      try {
        final gs = await DBService.instance.getGroups();
        groups.value = gs;
        final savedId = ActiveSpace.instance.groupId.value;
        if (savedId != null && gs.any((g) => g.id == savedId)) {
          selectedGroupId.value = savedId;
        } else {
          selectedGroupId.value = null;
          if (savedId != null) await ActiveSpace.instance.select(null);
        }
      } catch (e) {
        // Silent fail
      }
    }

    Future<void> loadGoldData() async {
      try {
        final holdings = await DBService.instance.getGoldHoldings(
          groupId: selectedGroupId.value,
        );
        // Prices are looked up by type id, so load every type: a group
        // holding's type is not in the personal-only default list.
        final types = await DBService.instance.getGoldTypes(groupId: 'all');
        goldHoldings.value = holdings;
        goldTypes.value = types;
      } catch (e) {
        // Silent fail
      }
    }

    Future<void> loadGoals() async {
      try {
        final goalsList = await DBService.instance.getGoals(
          activeOnly: true,
          groupId: selectedGroupId.value,
          scope: selectedGroupId.value == null ? 'personal' : 'group',
        );
        goals.value = goalsList;
      } catch (e) {
        // Silent fail
      }
    }

    // The accounts of the chosen space, richest first (virtual savings
    // envelopes are goals, not accounts, so they are left out).
    Future<void> loadAccountCards() async {
      try {
        final all = await DBService.instance.getAccountsWithSavings(
          groupId: selectedGroupId.value,
        );
        final real = all.where((a) => !a.id.startsWith('saving_')).toList()
          ..sort((x, y) => y.balance.compareTo(x.balance));
        accountCards.value = real;
      } catch (_) {
        // Silent fail
      }
    }

    Future<void> loadBudgets() async {
      try {
        final budgets = await DBService.instance.getBudgets(
          groupId: selectedGroupId.value,
        );
        if (budgets.isEmpty) {
          budgetProgress.value = const [];
          return;
        }
        final now = DateTime.now();
        final cycleWindow = CashflowService.windowForDay(
          CashflowService.instance.paydayDay.value,
          now: now,
        );
        final txs = await DBService.instance.getTransactionsBetween(
          cycleWindow.start,
          cycleWindow.end,
          groupId: selectedGroupId.value,
        );
        budgetProgress.value = computeBudgetProgress(budgets, txs);
      } catch (_) {
        // Silent fail
      }
    }

    Future<void> loadCashflow() async {
      try {
        cashflowSnapshot.value = await CashflowService.instance.loadSnapshot(
          groupId: selectedGroupId.value,
        );
      } catch (_) {
        // Silent fail
      }
    }

    Future<void> loadIous() async {
      try {
        openIous.value = await DBService.instance.getOpenIous(
          groupId: selectedGroupId.value,
        );
      } catch (_) {
        // Silent fail
      }
    }

    Future<void> loadInstallments() async {
      try {
        activeInstallments.value = await DBService.instance
            .getActiveInstallments(groupId: selectedGroupId.value);
      } catch (_) {
        // Silent fail
      }
    }

    Future<void> loadUpcomingBills() async {
      try {
        final rules = await DBService.instance.getRecurringRules(
          groupId: selectedGroupId.value,
          activeOnly: true,
        );
        final now = DateTime.now();
        upcomingBills.value = rules
            .where(
              (r) =>
                  classifyDue(r.nextDueDate, now: now) != DueUrgency.scheduled,
            )
            .toList();
      } catch (_) {
        // Silent fail
      }
    }

    Future<void> loadComparisonStats(
      DateTime currentStart,
      DateTime currentEnd,
    ) async {
      try {
        if (comparisonMode.value == 'month') {
          // Compare current month vs previous month
          final now = DateTime.now();
          final prevStart = DateTime(now.year, now.month - 1, 1);
          final prevEnd = DateTime(now.year, now.month, 0, 23, 59, 59);
          final data = await DBService.instance.getDashboardStats(
            start: prevStart,
            end: prevEnd,
            groupId: selectedGroupId.value,
          );
          previousStats.value = data;
        } else if (comparisonMode.value == 'year') {
          // Compare current year vs previous year
          final now = DateTime.now();
          final prevStart = DateTime(now.year - 1, 1, 1);
          final prevEnd = DateTime(now.year - 1, 12, 31, 23, 59, 59);
          final data = await DBService.instance.getDashboardStats(
            start: prevStart,
            end: prevEnd,
            groupId: selectedGroupId.value,
          );
          previousStats.value = data;
        } else {
          // Default: compare with same-length previous period
          final periodLength = currentEnd.difference(currentStart).inDays;
          final previousStart = DateTime(
            currentStart.year,
            currentStart.month,
            currentStart.day,
          ).subtract(Duration(days: periodLength + 1));
          final previousEnd = DateTime(
            currentStart.year,
            currentStart.month,
            currentStart.day,
          ).subtract(const Duration(milliseconds: 1));

          final data = await DBService.instance.getDashboardStats(
            start: previousStart,
            end: previousEnd,
            groupId: selectedGroupId.value,
          );
          previousStats.value = data;
        }
      } catch (e) {
        previousStats.value = null;
      }
    }

    Future<void> loadStats() async {
      isLoading.value = true;
      loadError.value = null;
      try {
        final now = DateTime.now();
        DateTime start, end;

        if (chosenStart.value != null && chosenEnd.value != null) {
          start = chosenStart.value!;
          end = chosenEnd.value!;
        } else if (comparisonMode.value == 'month') {
          // For month comparison, show current month
          start = DateTime(now.year, now.month, 1);
          end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
        } else if (comparisonMode.value == 'year') {
          // For year comparison, show current year
          start = DateTime(now.year, 1, 1);
          end = DateTime(now.year, 12, 31, 23, 59, 59);
        } else if (selectedPeriod.value == 'day') {
          start = DateTime(now.year, now.month, now.day);
          end = DateTime(now.year, now.month, now.day, 23, 59, 59);
        } else if (selectedPeriod.value == 'week') {
          final today = DateTime(now.year, now.month, now.day);
          start = today.subtract(Duration(days: now.weekday - 1));
          end = start.add(
            const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
          );
        } else if (selectedPeriod.value == 'payday') {
          await CashflowService.instance.ensureLoaded();
          final w = CashflowService.windowForDay(
            CashflowService.instance.paydayDay.value,
            now: now,
          );
          start = w.start;
          end = w.end;
        } else if (selectedPeriod.value == 'month') {
          start = DateTime(now.year, now.month, 1);
          end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
        } else {
          start = DateTime(now.year, 1, 1);
          end = DateTime(now.year, 12, 31, 23, 59, 59);
        }

        final data = await DBService.instance.getDashboardStats(
          start: start,
          end: end,
          groupId: selectedGroupId.value,
        );
        stats.value = data;
        recent.value = await DBService.instance.getRecentTransactions(
          5,
          groupId: selectedGroupId.value,
        );

        // Load previous period for comparison
        await loadComparisonStats(start, end);
      } catch (e) {
        loadError.value = e.toString();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Gagal memuat statistik: $e',
                  'Failed to load statistics: $e',
                ),
              ),
            ),
          );
        }
      }
      isLoading.value = false;
    }

    // Follow the shared "Dicatat ke" choice made on any tab.
    useEffect(() {
      void follow() {
        selectedGroupId.value = ActiveSpace.instance.groupId.value;
      }

      ActiveSpace.instance.groupId.addListener(follow);
      return () => ActiveSpace.instance.groupId.removeListener(follow);
    }, const []);

    useEffect(
      () {
        loadGroupsAndPrefs();
        loadStats();
        loadGoldData();
        loadGoals();
        loadBudgets();
        loadAccountCards();
        loadUpcomingBills();
        loadCashflow();
        loadIous();
        loadInstallments();
        return null;
      },
      [
        selectedPeriod.value,
        selectedGroupId.value,
        comparisonMode.value,
        refreshTick,
      ],
    );

    Future<void> _pickPeriodDate(String period) async {
      // Simply set the period and clear custom dates — loadStats will compute the range
      chosenStart.value = null;
      chosenEnd.value = null;
      comparisonMode.value = null;
      selectedPeriod.value = period;
    }

    Future<void> _pickCustomRange() async {
      final now = DateTime.now();

      // Show comprehensive period selection dialog
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Pilih Periode', 'Choose Period')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // === Quick Presets ===
                Text(
                  tr('Periode Cepat', 'Quick Presets'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _PeriodDialogOption(
                  icon: Icons.today,
                  label: tr('Hari Ini', 'Today'),
                  onTap: () => Navigator.of(ctx).pop('today'),
                ),
                _PeriodDialogOption(
                  icon: Icons.view_week,
                  label: tr('Minggu Ini', 'This Week'),
                  onTap: () => Navigator.of(ctx).pop('week'),
                ),
                _PeriodDialogOption(
                  icon: Icons.view_week_outlined,
                  label: tr('Minggu Lalu', 'Last Week'),
                  onTap: () => Navigator.of(ctx).pop('last_week'),
                ),
                _PeriodDialogOption(
                  icon: Icons.calendar_month,
                  label: tr('Bulan Ini', 'This Month'),
                  onTap: () => Navigator.of(ctx).pop('month'),
                ),
                _PeriodDialogOption(
                  icon: Icons.calendar_month_outlined,
                  label: tr('Bulan Lalu', 'Last Month'),
                  onTap: () => Navigator.of(ctx).pop('last_month'),
                ),
                _PeriodDialogOption(
                  icon: Icons.calendar_today,
                  label: tr('Tahun Ini', 'This Year'),
                  onTap: () => Navigator.of(ctx).pop('year'),
                ),

                const Divider(height: 24),

                // === Comparison Modes ===
                Text(
                  tr('Bandingkan Periode', 'Compare Periods'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _PeriodDialogOption(
                  icon: Icons.compare_arrows,
                  label: tr(
                    'Bulan Ini vs Bulan Lalu',
                    'This Month vs Last Month',
                  ),
                  subtitle: tr(
                    'Perbandingan pendapatan, pengeluaran, tabungan',
                    'Income, expense & savings comparison',
                  ),
                  onTap: () => Navigator.of(ctx).pop('compare_month'),
                ),
                _PeriodDialogOption(
                  icon: Icons.compare_arrows,
                  label: tr(
                    'Tahun Ini vs Tahun Lalu',
                    'This Year vs Last Year',
                  ),
                  subtitle: tr('Perbandingan tahunan', 'Annual comparison'),
                  onTap: () => Navigator.of(ctx).pop('compare_year'),
                ),

                const Divider(height: 24),

                // === Custom Range ===
                _PeriodDialogOption(
                  icon: Icons.date_range,
                  label: tr('Pilih Tanggal Custom', 'Custom Date Range'),
                  onTap: () => Navigator.of(ctx).pop('custom'),
                ),
              ],
            ),
          ),
        ),
      );

      if (choice == null || !context.mounted) return;

      DateTime start, end;

      switch (choice) {
        case 'today':
          chosenStart.value = null;
          chosenEnd.value = null;
          comparisonMode.value = null;
          selectedPeriod.value = 'day';
          return;
        case 'week':
          chosenStart.value = null;
          chosenEnd.value = null;
          comparisonMode.value = null;
          selectedPeriod.value = 'week';
          return;
        case 'last_week':
          final today = DateTime(now.year, now.month, now.day);
          final weekStart = today.subtract(Duration(days: now.weekday - 1));
          start = weekStart.subtract(const Duration(days: 7));
          end = weekStart.subtract(const Duration(seconds: 1));
          break;
        case 'month':
          chosenStart.value = null;
          chosenEnd.value = null;
          comparisonMode.value = null;
          selectedPeriod.value = 'month';
          return;
        case 'last_month':
          start = DateTime(now.year, now.month - 1, 1);
          end = DateTime(now.year, now.month, 0, 23, 59, 59);
          break;
        case 'year':
          chosenStart.value = null;
          chosenEnd.value = null;
          comparisonMode.value = null;
          selectedPeriod.value = 'year';
          return;
        case 'compare_month':
          chosenStart.value = null;
          chosenEnd.value = null;
          comparisonMode.value = 'month';
          selectedPeriod.value = 'month';
          return;
        case 'compare_year':
          chosenStart.value = null;
          chosenEnd.value = null;
          comparisonMode.value = 'year';
          selectedPeriod.value = 'year';
          return;
        case 'custom':
          final initialStart =
              chosenStart.value ?? DateTime(now.year, now.month, now.day - 7);
          final initialEnd = chosenEnd.value ?? now;
          final initialRange = DateTimeRange(
            start: initialStart,
            end: initialEnd,
          );

          final picked = await showDateRangePicker(
            context: context,
            firstDate: DateTime(2000),
            lastDate: DateTime(now.year + 5),
            initialDateRange: initialRange,
            locale: LocaleService.instance.isIndonesian
                ? const Locale('id')
                : const Locale('en'),
          );

          if (picked == null) return;
          start = DateTime(
            picked.start.year,
            picked.start.month,
            picked.start.day,
          );
          end = DateTime(
            picked.end.year,
            picked.end.month,
            picked.end.day,
            23,
            59,
            59,
          );
          break;
        default:
          return;
      }

      chosenStart.value = start;
      chosenEnd.value = end;
      comparisonMode.value = null;
      selectedPeriod.value = 'custom';
      await loadStats();
    }

    String _rangeLabel() {
      if (comparisonMode.value == 'month') {
        return tr('Bulan Ini vs Lalu', 'This Month vs Last');
      }
      if (comparisonMode.value == 'year') {
        return tr('Tahun Ini vs Lalu', 'This Year vs Last');
      }
      if (chosenStart.value != null && chosenEnd.value != null) {
        return '${formatLocalizedDate(chosenStart.value!, 'd MMM yyyy')} — ${formatLocalizedDate(chosenEnd.value!, 'd MMM yyyy')}';
      }

      switch (selectedPeriod.value) {
        case 'day':
          return tr('Hari ini', 'Today');
        case 'week':
          return tr('Minggu ini', 'This week');
        case 'payday':
          final d = CashflowService.instance.paydayDay.value;
          return d == 31
              ? tr('Siklus akhir bln', 'Month-end cycle')
              : tr('Siklus tgl $d', 'Cycle day $d');
        case 'month':
          return tr('Bulan ini', 'This month');
        case 'year':
          return tr('Tahun ini', 'This year');
        default:
          return tr('Periode', 'Period');
      }
    }

    // Generate AI insights with international standards and comparisons
    List<Map<String, dynamic>> _generateInsights(
      BuildContext ctx,
      Map<String, dynamic> data,
      double income,
      double expense,
      Map<String, dynamic>? previousData,
    ) {
      final f = ctx.finance;
      final cs = Theme.of(ctx).colorScheme;
      final insights = <Map<String, dynamic>>[];
      final saving = (data['saving'] as num?)?.toDouble() ?? 0;
      final savingRate = income > 0 ? (saving / income * 100) : 0;
      final totalBalance =
          ((data['cashBalance'] ?? data['totalBalance']) as num?)?.toDouble() ??
          0;

      // === COMPARISON INSIGHTS ===
      if (previousData != null) {
        final prevIncome = (previousData['income'] as num?)?.toDouble() ?? 0;
        final prevExpense = (previousData['expense'] as num?)?.toDouble() ?? 0;
        final prevSaving = (previousData['saving'] as num?)?.toDouble() ?? 0;

        // Income comparison
        if (prevIncome > 0) {
          final incomeChange = ((income - prevIncome) / prevIncome * 100);
          if (incomeChange > 5) {
            insights.add({
              'icon': Icons.trending_up,
              'color': f.income,
              'severity': 2,
              'title': tr('Pendapatan Naik!', 'Income Up!'),
              'message': tr(
                'Pendapatan naik ${incomeChange.toStringAsFixed(1)}% dari periode sebelumnya. Pertahankan!',
                'Income rose ${incomeChange.toStringAsFixed(1)}% vs the previous period. Keep it up!',
              ),
            });
          } else if (incomeChange < -5) {
            insights.add({
              'icon': Icons.trending_down,
              'color': f.gold,
              'severity': 1,
              'title': tr('Pendapatan Turun', 'Income Down'),
              'message': tr(
                'Pendapatan turun ${incomeChange.abs().toStringAsFixed(1)}% dari periode sebelumnya.',
                'Income dropped ${incomeChange.abs().toStringAsFixed(1)}% vs the previous period.',
              ),
            });
          }
        }

        // Expense comparison
        if (prevExpense > 0) {
          final expenseChange = ((expense - prevExpense) / prevExpense * 100);
          if (expenseChange > 10) {
            insights.add({
              'icon': Icons.warning_amber,
              'color': f.expense,
              'severity': 0,
              'title': tr('Pengeluaran Meningkat!', 'Spending Increased!'),
              'message': tr(
                'Pengeluaran naik ${expenseChange.toStringAsFixed(1)}% dari periode sebelumnya. Cek pengeluaran Anda!',
                'Spending rose ${expenseChange.toStringAsFixed(1)}% vs the previous period. Review your expenses!',
              ),
            });
          } else if (expenseChange < -5) {
            insights.add({
              'icon': Icons.check_circle,
              'color': f.income,
              'severity': 2,
              'title': tr('Pengeluaran Terkendali', 'Spending Controlled'),
              'message': tr(
                'Pengeluaran turun ${expenseChange.abs().toStringAsFixed(1)}% dari periode sebelumnya. Bagus!',
                'Spending dropped ${expenseChange.abs().toStringAsFixed(1)}% vs the previous period. Nice work!',
              ),
            });
          }
        }

        // Saving comparison
        if (prevSaving > 0) {
          final savingChange = ((saving - prevSaving) / prevSaving * 100);
          if (savingChange > 10) {
            insights.add({
              'icon': Icons.savings,
              'color': f.income,
              'severity': 2,
              'title': tr('Tabungan Meningkat!', 'Savings Up!'),
              'message': tr(
                'Tabungan naik ${savingChange.toStringAsFixed(1)}% dari periode sebelumnya. Luar biasa!',
                'Savings grew ${savingChange.toStringAsFixed(1)}% vs the previous period. Great job!',
              ),
            });
          }
        }
      }

      // === INTERNATIONAL FINANCIAL HEALTH STANDARDS ===

      // 1. 50/30/20 Rule (Needs/Wants/Savings)
      if (income > 0) {
        final savingsPercentage = (saving / income * 100);
        if (savingsPercentage < 20) {
          insights.add({
            'icon': Icons.pie_chart_outline,
            'color': f.gold,
            'severity': 1,
            'title': tr('Aturan 50/30/20', '50/30/20 Rule'),
            'message': tr(
              'Standar internasional: 50% kebutuhan, 30% keinginan, 20% tabungan. Anda menabung ${savingsPercentage.toStringAsFixed(1)}%. Target: 20%.',
              'Benchmark: 50% needs, 30% wants, 20% savings. You saved ${savingsPercentage.toStringAsFixed(1)}%. Target: 20%.',
            ),
          });
        } else {
          insights.add({
            'icon': Icons.pie_chart,
            'color': f.income,
            'severity': 2,
            'title': tr('Aturan 50/30/20 ✓', '50/30/20 Rule ✓'),
            'message': tr(
              'Anda menabung ${savingsPercentage.toStringAsFixed(1)}% - memenuhi standar 50/30/20! Pertahankan!',
              'You saved ${savingsPercentage.toStringAsFixed(1)}% — meeting the 50/30/20 benchmark! Keep going!',
            ),
          });
        }
      }

      // 2. Emergency Fund (3-6 months of average monthly income)
      final monthlyIncome = income; // only meaningful for a monthly view
      final emergencyFundMonths = monthlyIncome > 0
          ? (totalBalance / monthlyIncome)
          : 0;
      if (selectedPeriod.value != 'month') {
        // skip: cash vs. one month of income only makes sense monthly
      } else if (emergencyFundMonths < 3) {
        insights.add({
          'icon': Icons.emergency,
          'color': f.expense,
          'severity': 0,
          'title': tr('Dana Darurat Kurang!', 'Low Emergency Fund!'),
          'message': tr(
            'Dana darurat Anda hanya cukup untuk ${emergencyFundMonths.toStringAsFixed(1)} bulan pendapatan. Standar: 3-6x rata-rata pendapatan bulanan (${formatCurrency(monthlyIncome * 3)} - ${formatCurrency(monthlyIncome * 6)}).',
            'Your cash covers ${emergencyFundMonths.toStringAsFixed(1)} months of income. Target 3–6x monthly income (${formatCurrency(monthlyIncome * 3)} – ${formatCurrency(monthlyIncome * 6)}).',
          ),
        });
      } else if (emergencyFundMonths < 6) {
        insights.add({
          'icon': Icons.shield,
          'color': cs.primary,
          'severity': 2,
          'title': tr('Dana Darurat Cukup', 'Solid Emergency Fund'),
          'message': tr(
            'Dana darurat Anda cukup untuk ${emergencyFundMonths.toStringAsFixed(1)} bulan pendapatan. Tingkatkan ke 6 bulan untuk keamanan optimal.',
            'Your cash covers ${emergencyFundMonths.toStringAsFixed(1)} months of income. Build toward 6 months for extra safety.',
          ),
        });
      } else {
        insights.add({
          'icon': Icons.verified_user,
          'color': f.income,
          'severity': 2,
          'title': tr('Dana Darurat Aman!', 'Strong Emergency Fund!'),
          'message': tr(
            'Dana darurat Anda cukup untuk ${emergencyFundMonths.toStringAsFixed(1)} bulan pendapatan. Sangat baik!',
            'Your cash covers ${emergencyFundMonths.toStringAsFixed(1)} months of income. Excellent!',
          ),
        });
      }

      // 3. Savings Rate Assessment
      if (income > 0 && expense <= income) {
        // Only show saving rate insights when not in deficit
        if (savingRate > 30) {
          insights.add({
            'icon': Icons.star,
            'color': f.gold,
            'severity': 2,
            'title': tr('Saving Rate Luar Biasa!', 'Outstanding Savings Rate!'),
            'message': tr(
              'Anda menabung ${savingRate.toStringAsFixed(1)}% dari pendapatan. Jauh di atas rata-rata global (15-20%)!',
              'You saved ${savingRate.toStringAsFixed(1)}% of income — well above the 15–20% global benchmark!',
            ),
          });
        } else if (savingRate > 20) {
          insights.add({
            'icon': Icons.celebration,
            'color': f.income,
            'severity': 2,
            'title': tr('Saving Rate Hebat!', 'Great Savings Rate!'),
            'message': tr(
              'Anda menabung ${savingRate.toStringAsFixed(1)}% dari pendapatan. Memenuhi standar internasional!',
              'You saved ${savingRate.toStringAsFixed(1)}% of income — meeting international benchmarks!',
            ),
          });
        } else if (savingRate > 10) {
          insights.add({
            'icon': Icons.thumb_up,
            'color': cs.primary,
            'severity': 2,
            'title': tr('Saving Rate Bagus', 'Good Savings Rate'),
            'message': tr(
              'Anda menabung ${savingRate.toStringAsFixed(1)}%. Target ideal: 20% (standar internasional).',
              'You saved ${savingRate.toStringAsFixed(1)}%. Ideal target: 20%.',
            ),
          });
        } else if (savingRate > 0) {
          insights.add({
            'icon': Icons.warning,
            'color': f.gold,
            'severity': 1,
            'title': tr('Tingkatkan Saving Rate', 'Boost Your Savings Rate'),
            'message': tr(
              'Saving rate hanya ${savingRate.toStringAsFixed(1)}%. Standar minimum: 10-15%.',
              'Your savings rate is ${savingRate.toStringAsFixed(1)}%. Aim for at least 10–15%.',
            ),
          });
        } else {
          insights.add({
            'icon': Icons.info_outline,
            'color': cs.primary,
            'severity': 2,
            'title': tr('Belum Ada Tabungan', 'No Savings Yet'),
            'message': tr(
              'Pendapatan masih lebih besar dari pengeluaran, tapi belum ada alokasi tabungan. Mulai sisihkan sebagian pendapatan!',
              'Income exceeds spending, but nothing has been set aside for savings yet.',
            ),
          });
        }
      } else if (income > 0 && expense > income) {
        insights.add({
          'icon': Icons.error,
          'color': f.expense,
          'severity': 0,
          'title': tr('Pengeluaran Melebihi!', 'Overspending Alert!'),
          'message': tr(
            'Pengeluaran (${formatCurrency(expense)}) melebihi pemasukan (${formatCurrency(income)}). Segera evaluasi keuangan Anda.',
            'Expenses (${formatCurrency(expense)}) exceed income (${formatCurrency(income)}). Review your spending.',
          ),
        });
      }

      // 4. Category insight
      final topCats = (data['topExpenseCategories'] as List?) ?? [];
      if (topCats.isNotEmpty) {
        final top = topCats[0] as Map;
        final catName = top['category'] ?? tr('Tidak diketahui', 'Unknown');
        final catAmount = (top['total'] as num?)?.toDouble() ?? 0;
        final percentage = expense > 0 ? (catAmount / expense * 100) : 0;

        insights.add({
          'icon': Icons.analytics,
          'color': cs.tertiary,
          'severity': 2,
          'title': tr('Kategori Terbesar', 'Top Spending Category'),
          'message': tr(
            '$catName menghabiskan ${percentage.toStringAsFixed(0)}% (${formatCurrency(catAmount)}) dari total pengeluaran.',
            '$catName accounts for ${percentage.toStringAsFixed(0)}% (${formatCurrency(catAmount)}) of total expenses.',
          ),
        });
      }

      // 5. Balance trend
      if (income > expense) {
        final surplus = income - expense;
        final surplusRate = (surplus / income * 100);
        insights.add({
          'icon': Icons.trending_up,
          'color': f.income,
          'severity': 2,
          'title': 'Surplus ${surplusRate.toStringAsFixed(0)}%',
          'message': tr(
            'Anda memiliki surplus ${formatCurrency(surplus)}. Alokasikan untuk investasi atau dana darurat.',
            'You have a ${formatCurrency(surplus)} surplus. Consider investing or adding to emergency savings.',
          ),
        });
      } else if (expense > income) {
        final deficit = expense - income;
        insights.add({
          'icon': Icons.trending_down,
          'color': f.expense,
          'severity': 0,
          'title': tr('Defisit Keuangan', 'Cash Flow Deficit'),
          'message': tr(
            'Defisit ${formatCurrency(deficit)}. Kurangi pengeluaran atau tingkatkan pendapatan.',
            'Deficit of ${formatCurrency(deficit)}. Trim expenses or boost income.',
          ),
        });
      }

      // Two tips at most, the ones that need attention first.
      final indexed = [
        for (var i = 0; i < insights.length; i++) (i, insights[i]),
      ];
      indexed.sort((x, y) {
        final byRank = (x.$2['severity'] as int) - (y.$2['severity'] as int);
        return byRank != 0 ? byRank : x.$1 - y.$1;
      });
      return [for (final e in indexed.take(2)) e.$2];
    }

    if (stats.value == null && loadError.value != null) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Beranda', 'Home'))),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_rounded,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  tr('Gagal memuat statistik', 'Failed to load statistics'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  loadError.value!,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: loadStats,
                  icon: const Icon(Icons.refresh),
                  label: Text(tr('Coba Lagi', 'Retry')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (stats.value == null) {
      // Skeleton mirrors the real layout so the first paint feels instant.
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            physics: const NeverScrollableScrollPhysics(),
            children: const [
              Skeleton(height: 28, width: 160, radius: 8),
              SizedBox(height: 16),
              Skeleton(height: 44),
              SizedBox(height: 16),
              Skeleton(height: 168, radius: 24),
              SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: Skeleton(height: 104)),
                  SizedBox(width: 12),
                  Expanded(child: Skeleton(height: 104)),
                ],
              ),
              SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: Skeleton(height: 104)),
                  SizedBox(width: 12),
                  Expanded(child: Skeleton(height: 104)),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final data = stats.value!;
    final periodEmpty = _isEmptyStats(data);
    double figure(String k) => ((data[k] as num?) ?? 0).toDouble();
    final income = figure('income');
    final expense = figure('expense');
    final saving = figure('saving');
    final investment = figure('investment');
    final cash = figure('cashBalance');
    final savedTotal = figure('savedTotal');
    final investedTotal = figure('investedTotal');

    final topCategories = (data['topExpenseCategories'] as List?) ?? [];

    // Calculate total gold value from holdings
    double totalGoldValue = 0;
    double totalGoldGrams = 0;
    for (final holding in goldHoldings.value) {
      final type = goldTypes.value.firstWhere(
        (t) => t.id == holding.typeId,
        orElse: () => GoldType(
          id: '',
          name: '',
          pricePerGram: 0,
          createdAt: DateTime.now(),
        ),
      );
      totalGoldGrams += holding.grams;
      totalGoldValue += holding.grams * type.pricePerGram;
    }

    // What you own now. It does not change with the period on screen.
    final totalAssets = cash + savedTotal + investedTotal + totalGoldValue;

    final aiInsights = _generateInsights(
      context,
      data,
      income,
      expense,
      previousStats.value,
    );

    Widget periodChips() {
      final custom =
          selectedPeriod.value == 'custom' || comparisonMode.value != null;
      Widget chip(String label, String value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selectedPeriod.value == value && !custom,
          onSelected: (_) => _pickPeriodDate(value),
        ),
      );
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(tr('Hari ini', 'Today'), 'day'),
            chip(tr('Minggu ini', 'This week'), 'week'),
            chip(tr('Siklus gaji', 'Payday cycle'), 'payday'),
            chip(tr('Bulan ini', 'This month'), 'month'),
            chip(tr('Tahun ini', 'This year'), 'year'),
            ChoiceChip(
              avatar: const Icon(Icons.calendar_today_outlined, size: 16),
              label: Text(custom ? _rangeLabel() : tr('Lainnya', 'Custom')),
              showCheckmark: false,
              selected: custom,
              onSelected: (_) => _pickCustomRange(),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            loadGroupsAndPrefs(),
            loadStats(),
            loadGoldData(),
            loadGoals(),
            loadBudgets(),
            loadAccountCards(),
            loadUpcomingBills(),
            loadCashflow(),
            loadIous(),
            loadInstallments(),
          ]);
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: CustomScrollView(
            key: ValueKey(
              '${selectedGroupId.value}-${selectedPeriod.value}-${comparisonMode.value}',
            ),
            slivers: [
              SliverAppBar(pinned: true, title: Text(tr('Beranda', 'Home'))),

              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Whose money: Pribadi or a group (same choice as every tab)
                      SpaceSwitcher(label: tr('Lihat', 'Space')),
                      PendingSuggestionsBanner(
                        onSaved: () {
                          loadStats();
                          loadAccountCards();
                          loadBudgets();
                          loadGoals();
                          loadCashflow();
                          loadIous();
                        },
                      ),
                      OpenIousBanner(
                        items: openIous.value,
                        onSettled: () {
                          loadStats();
                          loadAccountCards();
                          loadCashflow();
                          loadIous();
                        },
                      ),
                      InstallmentsBanner(
                        plans: activeInstallments.value,
                        groupId: selectedGroupId.value,
                        onUpdated: () {
                          loadStats();
                          loadAccountCards();
                          loadCashflow();
                          loadInstallments();
                        },
                      ),
                      const SizedBox(height: 8),

                      // 1. What you own now: the first thing to see
                      _buildAssetsCard(
                        context,
                        totalAssets,
                        cash,
                        savedTotal,
                        investedTotal,
                        totalGoldGrams,
                      ),
                      if (cashflowSnapshot.value != null) ...[
                        const SizedBox(height: 12),
                        SafeToSpendCard(
                          snapshot: cashflowSnapshot.value!,
                          onChangePayday: (day) async {
                            await CashflowService.instance.setPaydayDay(day);
                            await Future.wait([
                              loadStats(),
                              loadBudgets(),
                              loadCashflow(),
                            ]);
                          },
                        ),
                      ],
                      const SizedBox(height: 12),

                      // The things you do most, one tap away
                      if (onOpenMenuItem != null) ...[
                        QuickTiles(onOpen: onOpenMenuItem!),
                        const SizedBox(height: 12),
                      ],

                      // Period for the sections below
                      periodChips(),
                      const SizedBox(height: 16),

                      // Your accounts at a glance (colour = the account's colour)
                      if (accountCards.value.isNotEmpty) ...[
                        SectionHeader(
                          tr('Akun saya', 'My accounts'),
                          actionLabel: tr('Kelola', 'Manage'),
                          onAction: onOpenMenuItem == null
                              ? null
                              : () => onOpenMenuItem!('accounts'),
                        ),
                        SizedBox(
                          height: 96,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: accountCards.value.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 10),
                            itemBuilder: (_, i) =>
                                _AccountCard(accountCards.value[i]),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // 2. What happened in the chosen period
                      _buildPeriodCard(
                        context,
                        _rangeLabel(),
                        income,
                        expense,
                        saving + investment,
                      ),
                      if (periodEmpty) ...[
                        const SizedBox(height: 12),
                        _EmptyPeriodCard(
                          onAdd: onNavigateTab == null
                              ? null
                              : () => onNavigateTab!(2),
                          onShowYear: selectedPeriod.value == 'year'
                              ? null
                              : () {
                                  chosenStart.value = null;
                                  chosenEnd.value = null;
                                  comparisonMode.value = null;
                                  selectedPeriod.value = 'year';
                                },
                        ),
                      ],
                      const SizedBox(height: 20),

                      // 3. Latest entries
                      SectionHeader(
                        tr('Transaksi terbaru', 'Recent transactions'),
                        actionLabel: recent.value.isEmpty
                            ? null
                            : tr('Lihat semua', 'See all'),
                        onAction: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => TransactionHistoryScreen(
                                initialPocket:
                                    selectedGroupId.value ?? 'personal',
                              ),
                            ),
                          );
                        },
                      ),
                      if (recent.value.isEmpty)
                        AppCard(
                          child: Text(
                            tr(
                              'Belum ada transaksi. Tekan tombol + untuk mencatat.',
                              'No transactions yet. Tap + to add one.',
                            ),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                        )
                      else
                        AppCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              for (final tx in recent.value) _RecentTxRow(tx),
                            ],
                          ),
                        ),
                      const SizedBox(height: 24),

                      // 4. At most two tips
                      if (aiInsights.isNotEmpty) ...[
                        _buildSectionHeader(
                          tr('Saran untukmu', 'Tips for you'),
                          Icons.lightbulb,
                        ),
                        const SizedBox(height: 4),
                        ...aiInsights.map(
                          (insight) => _buildInsightCard(
                            context,
                            insight['icon'] as IconData,
                            insight['color'] as Color,
                            insight['title'] as String,
                            insight['message'] as String,
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Only when asked for: "Bulan ini vs lalu" / "Tahun ini vs lalu"
                      if (comparisonMode.value != null &&
                          previousStats.value != null &&
                          !(periodEmpty &&
                              _isEmptyStats(previousStats.value!))) ...[
                        _buildSectionHeader(
                          comparisonMode.value == 'month'
                              ? tr(
                                  'Bulan Ini vs Bulan Lalu',
                                  'This Month vs Last Month',
                                )
                              : tr(
                                  'Tahun Ini vs Tahun Lalu',
                                  'This Year vs Last Year',
                                ),
                          Icons.compare_arrows,
                        ),
                        const SizedBox(height: 12),
                        _buildComparisonCard(
                          context,
                          data,
                          previousStats.value!,
                          income,
                          expense,
                          saving,
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Where the money went
                      if (topCategories.isNotEmpty) ...[
                        _buildSectionHeader(
                          tr('Kategori pengeluaran', 'Expense breakdown'),
                          Icons.pie_chart,
                        ),
                        const SizedBox(height: 12),
                        _buildCategoryPieChart(
                          context,
                          topCategories,
                          expense,
                          touchedIndex: touchedPieIndex.value,
                          onTouch: (idx) => touchedPieIndex.value = idx,
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Budgets: top 3 for the current month
                      if (features.contains('budgets') &&
                          budgetProgress.value.isNotEmpty) ...[
                        SectionHeader(
                          tr('Anggaran bulan ini', 'Monthly budgets'),
                          actionLabel: tr('Lihat semua', 'See all'),
                          onAction: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const BudgetsScreen(),
                              ),
                            );
                            await loadBudgets();
                          },
                        ),
                        AppCard(
                          child: Column(
                            children: [
                              for (
                                var i = 0;
                                i < budgetProgress.value.take(3).length;
                                i++
                              ) ...[
                                if (i > 0) const SizedBox(height: 12),
                                _DashboardBudgetRow(budgetProgress.value[i]),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Proactive cashflow alerts (bill crunch + running hot categories)
                      if (cashflowSnapshot.value != null &&
                          ProactiveCashflowCard.shouldShow(
                            cashflowSnapshot.value!,
                          )) ...[
                        ProactiveCashflowCard(
                          snapshot: cashflowSnapshot.value!,
                          onOpenBudgets: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const BudgetsScreen(),
                              ),
                            );
                            await Future.wait([loadBudgets(), loadCashflow()]);
                          },
                          onOpenRecurring: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const RecurringScreen(),
                              ),
                            );
                            await Future.wait([
                              loadUpcomingBills(),
                              loadCashflow(),
                            ]);
                          },
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Recurring bills due within 7 days or overdue
                      if (features.contains('recurring') &&
                          upcomingBills.value.isNotEmpty) ...[
                        SectionHeader(
                          tr('Tagihan segera jatuh tempo', 'Upcoming bills'),
                          actionLabel: tr('Lihat semua', 'See all'),
                          onAction: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const RecurringScreen(),
                              ),
                            );
                            await Future.wait([
                              loadUpcomingBills(),
                              loadStats(),
                              loadBudgets(),
                            ]);
                          },
                        ),
                        AppCard(
                          child: Column(
                            children: [
                              for (
                                var i = 0;
                                i < upcomingBills.value.take(3).length;
                                i++
                              ) ...[
                                if (i > 0) const SizedBox(height: 12),
                                _DashboardBillRow(
                                  rule: upcomingBills.value[i],
                                  onQuickRecord: () async {
                                    final rule = upcomingBills.value[i];
                                    await RecurringService.instance
                                        .recordPayment(rule);
                                    await Future.wait([
                                      loadUpcomingBills(),
                                      loadStats(),
                                      loadBudgets(),
                                    ]);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            tr(
                                              '${rule.title} dicatat',
                                              '${rule.title} recorded',
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Targets: three here, the rest on their own screen
                      if (features.contains('goals') &&
                          goals.value.isNotEmpty) ...[
                        SectionHeader(
                          tr('Target', 'Goals'),
                          actionLabel: tr('Lihat semua', 'See all'),
                          onAction: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const GoalsScreen(),
                            ),
                          ),
                        ),
                        ...goals.value
                            .take(3)
                            .map(
                              (goal) => _buildGoalProgressCard(context, goal),
                            ),
                        const SizedBox(height: 20),
                      ],

                      // Gold
                      if (features.contains('gold') &&
                          goldHoldings.value.isNotEmpty) ...[
                        _buildSectionHeader(
                          tr('Portfolio Emas', 'Gold Portfolio'),
                          Icons.stars,
                        ),
                        const SizedBox(height: 12),
                        _buildGoldPortfolioCard(
                          context,
                          goldHoldings.value,
                          goldTypes.value,
                          totalGoldValue,
                          totalGoldGrams,
                        ),
                        const SizedBox(height: 20),
                      ],

                      const SizedBox(height: 60),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // What you own now: one big number and what it is made of.
  Widget _buildAssetsCard(
    BuildContext context,
    double total,
    double cash,
    double saved,
    double invested,
    double goldGrams,
  ) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? cs.primaryContainer : cs.primary;
    final on = isDark ? cs.onPrimaryContainer : cs.onPrimary;

    Widget part(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: tt.labelSmall?.copyWith(color: on.withValues(alpha: 0.75)),
        ),
        Text(
          value,
          style: tt.labelLarge?.copyWith(
            color: on,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );

    final parts = <Widget>[
      part(tr('Kas', 'Cash'), formatCurrency(cash)),
      if (saved != 0) part(tr('Tabungan', 'Savings'), formatCurrency(saved)),
      if (invested != 0)
        part(tr('Investasi', 'Investments'), formatCurrency(invested)),
      if (goldGrams > 0)
        part(tr('Emas', 'Gold'), '${goldGrams.toStringAsFixed(2)} g'),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Total aset kamu sekarang', 'Total current assets'),
            style: tt.labelLarge?.copyWith(color: on.withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: MoneyText(
              total,
              style: tt.headlineLarge?.copyWith(
                color: on,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(spacing: 24, runSpacing: 10, children: parts),
        ],
      ),
    );
  }

  // The chosen period: money in, money spent, what is left.
  Widget _buildPeriodCard(
    BuildContext context,
    String title,
    double income,
    double expense,
    double kept,
  ) {
    final f = context.finance;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final left = income - expense;

    Widget figure(
      String label,
      double amount,
      Color color, {
      CoinVloIconKind? iconKind,
    }) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (iconKind != null) ...[
                CoinVloIcon(iconKind, color: color, size: 14),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: MoneyText(
              amount,
              style: tt.titleMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: tt.titleSmall),
          const SizedBox(height: 12),
          Row(
            children: [
              figure(
                tr('Pemasukan', 'Income'),
                income,
                f.income,
                iconKind: CoinVloIconKind.income,
              ),
              figure(
                tr('Pengeluaran', 'Expense'),
                expense,
                f.expense,
                iconKind: CoinVloIconKind.expense,
              ),
              figure(
                tr('Sisa', 'Net'),
                left,
                left >= 0 ? f.income : f.expense,
                iconKind: CoinVloIconKind.wallet,
              ),
            ],
          ),
          if (kept > 0) ...[
            const SizedBox(height: 10),
            Text(
              tr(
                'Ditabung & diinvestasikan: ${formatCurrency(kept)}',
                'Saved & invested: ${formatCurrency(kept)}',
              ),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  // Helper: Build Section Header
  Widget _buildSectionHeader(String title, IconData icon) {
    return SectionHeader(title);
  }

  // Helper: Build Insight Card
  Widget _buildInsightCard(
    BuildContext context,
    IconData icon,
    Color color,
    String title,
    String message,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Helper: Build Comparison Card
  Widget _buildComparisonCard(
    BuildContext context,
    Map<String, dynamic> currentData,
    Map<String, dynamic> previousData,
    double currentIncome,
    double currentExpense,
    double currentSaving,
  ) {
    final prevIncome = (previousData['income'] as num?)?.toDouble() ?? 0;
    final prevExpense = (previousData['expense'] as num?)?.toDouble() ?? 0;
    final prevSaving = (previousData['saving'] as num?)?.toDouble() ?? 0;

    final incomeChange = prevIncome > 0
        ? ((currentIncome - prevIncome) / prevIncome * 100).toDouble()
        : 0.0;
    final expenseChange = prevExpense > 0
        ? ((currentExpense - prevExpense) / prevExpense * 100).toDouble()
        : 0.0;
    final savingChange = prevSaving > 0
        ? ((currentSaving - prevSaving) / prevSaving * 100).toDouble()
        : 0.0;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Income Comparison
          _buildComparisonRow(
            context,
            tr('Pendapatan', 'Income'),
            CoinVloIconKind.income,
            context.finance.income,
            currentIncome,
            prevIncome,
            incomeChange,
          ),
          const Divider(height: 24),

          // Expense Comparison
          _buildComparisonRow(
            context,
            tr('Pengeluaran', 'Expense'),
            CoinVloIconKind.expense,
            context.finance.expense,
            currentExpense,
            prevExpense,
            expenseChange,
          ),
          const Divider(height: 24),

          // Saving Comparison
          _buildComparisonRow(
            context,
            tr('Tabungan', 'Savings'),
            CoinVloIconKind.saving,
            context.finance.saving,
            currentSaving,
            prevSaving,
            savingChange,
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonRow(
    BuildContext context,
    String label,
    CoinVloIconKind iconKind,
    Color color,
    double current,
    double previous,
    double changePercent,
  ) {
    final isPositive = changePercent > 0;
    final isNegative = changePercent < 0;
    final changeColor = isPositive
        ? context.finance.income
        : (isNegative
              ? context.finance.expense
              : Theme.of(context).colorScheme.onSurfaceVariant);

    return Row(
      children: [
        CoinVloBadge(iconKind, color: color, size: 34),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                formatCurrency(current),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: changeColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isPositive
                    ? Icons.trending_up
                    : (isNegative ? Icons.trending_down : Icons.remove),
                color: changeColor,
                size: 16,
              ),
              const SizedBox(width: 4),
              Text(
                '${changePercent >= 0 ? '+' : ''}${changePercent.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: changeColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Helper: Build Gold Portfolio Card
  Widget _buildGoldPortfolioCard(
    BuildContext context,
    List<GoldHolding> holdings,
    List<GoldType> types,
    double totalValue,
    double totalGrams,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [const Color(0xFFB45309), const Color(0xFFD97706)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const CoinVloIcon(
                  CoinVloIconKind.gold,
                  color: Colors.white,
                  accentColor: CoinVloBrand.gold,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr('Portfolio Emas', 'Gold Portfolio'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Total Gram', 'Total Grams'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${totalGrams.toStringAsFixed(2)} g',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    tr('Nilai Sekarang', 'Current Value'),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatCurrency(totalValue),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Holdings breakdown
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: holdings.take(3).map((holding) {
                final type = types.firstWhere(
                  (t) => t.id == holding.typeId,
                  orElse: () => GoldType(
                    id: '',
                    name: tr('Lainnya', 'Other'),
                    pricePerGram: 0,
                    createdAt: DateTime.now(),
                  ),
                );
                final value = holding.grams * type.pricePerGram;

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${type.name} (${holding.grams.toStringAsFixed(2)}g)',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        formatCurrency(value),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  // Helper: Build Goal Progress Card
  Widget _buildGoalProgressCard(BuildContext context, Goal goal) {
    final progress = goal.targetAmount > 0
        ? goal.currentAmount / goal.targetAmount
        : 0;
    final remaining = goal.targetAmount - goal.currentAmount;
    final daysRemaining =
        goal.targetDate?.difference(DateTime.now()).inDays ?? 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.finance.saving.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.flag,
                  color: context.finance.saving,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goal.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (goal.targetDate != null)
                      Text(
                        daysRemaining > 0
                            ? tr(
                                '$daysRemaining hari lagi',
                                '$daysRemaining days left',
                              )
                            : tr('Target terlewat', 'Past target date'),
                        style: TextStyle(
                          fontSize: 12,
                          color: daysRemaining > 0
                              ? context.finance.income
                              : context.finance.expense,
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                '${(progress * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: progress >= 1
                      ? context.finance.income
                      : context.finance.saving,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (progress > 1 ? 1 : progress).toDouble(),
              minHeight: 8,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(
                progress >= 1 ? context.finance.income : context.finance.saving,
              ),
            ),
          ),

          const SizedBox(height: 12),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Terkumpul', 'Saved'),
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    formatCurrency(goal.currentAmount),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    remaining > 0
                        ? tr('Kurang', 'Remaining')
                        : tr('Target', 'Target'),
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    formatCurrency(
                      remaining > 0 ? remaining : goal.targetAmount,
                    ),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: remaining > 0
                          ? context.finance.gold
                          : context.finance.income,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Helper: Build Category Pie Chart
  Widget _buildCategoryPieChart(
    BuildContext context,
    List<dynamic> topCategories,
    double totalExpense, {
    required int touchedIndex,
    required ValueChanged<int> onTouch,
  }) {
    final cs = Theme.of(context).colorScheme;
    final f = context.finance;
    final colors = [
      f.expense,
      f.gold,
      cs.primary,
      f.income,
      f.saving,
      cs.tertiary,
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 200,
            child: PieChart(
              PieChartData(
                pieTouchData: PieTouchData(
                  touchCallback: (event, pieTouchResponse) {
                    if (!event.isInterestedForInteractions ||
                        pieTouchResponse?.touchedSection == null) {
                      onTouch(-1);
                      return;
                    }
                    onTouch(
                      pieTouchResponse!.touchedSection!.touchedSectionIndex,
                    );
                  },
                ),
                sectionsSpace: 2,
                centerSpaceRadius: 50,
                sections: topCategories.take(6).toList().asMap().entries.map((
                  entry,
                ) {
                  final idx = entry.key;
                  final cat = entry.value as Map;
                  final amount = (cat['total'] as num?)?.toDouble() ?? 0;
                  final percentage = totalExpense > 0
                      ? (amount / totalExpense * 100)
                      : 0;
                  final isTouched = idx == touchedIndex;

                  return PieChartSectionData(
                    value: amount,
                    title: (percentage >= 5 || isTouched)
                        ? '${percentage.toStringAsFixed(0)}%'
                        : '',
                    color: colors[idx % colors.length],
                    radius: isTouched ? 58 : 50,
                    titleStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Legend
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: topCategories.take(6).toList().asMap().entries.map((
              entry,
            ) {
              final idx = entry.key;
              final cat = entry.value as Map;
              final catName =
                  cat['category'] ?? tr('Tidak diketahui', 'Unknown');
              final amount = (cat['total'] as num?)?.toDouble() ?? 0;

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: colors[idx % colors.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$catName (${formatCurrency(amount)})',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: idx == touchedIndex
                          ? FontWeight.w700
                          : FontWeight.normal,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _PeriodDialogOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;

  const _PeriodDialogOption({
    required this.icon,
    required this.label,
    this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: 20,
              color: Theme.of(context).colorScheme.outline,
            ),
          ],
        ),
      ),
    );
  }
}

bool _isEmptyStats(Map<String, dynamic> d) {
  double v(String k) => ((d[k] as num?) ?? 0).toDouble();
  return v('income') == 0 &&
      v('expense') == 0 &&
      v('saving') == 0 &&
      v('investment') == 0;
}

class _EmptyPeriodCard extends StatelessWidget {
  final VoidCallback? onAdd;
  final VoidCallback? onShowYear;

  const _EmptyPeriodCard({this.onAdd, this.onShowYear});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(Icons.event_note_outlined, color: cs.primary, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'Belum ada transaksi di periode ini',
                        'No transactions in this period',
                      ),
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      tr(
                        'Catat pemasukan atau pengeluaran pertamamu.',
                        'Record your first income or expense.',
                      ),
                      style: tt.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (onAdd != null)
                Expanded(
                  child: FilledButton(
                    onPressed: onAdd,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    child: Text(tr('Catat transaksi', 'Add transaction')),
                  ),
                ),
              if (onAdd != null && onShowYear != null) const SizedBox(width: 8),
              if (onShowYear != null)
                Expanded(
                  child: OutlinedButton(
                    onPressed: onShowYear,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    child: Text(tr('Lihat tahun ini', 'View this year')),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecentTxRow extends StatelessWidget {
  final TransactionModel tx;

  const _RecentTxRow(this.tx);

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final color = context.finance.forType(tx.type, isIncome: tx.isIncome);
    final iconKind = coinVloIconForTxType(tx.type, isIncome: tx.isIncome);
    final title = (tx.description?.trim().isNotEmpty ?? false)
        ? tx.description!.trim()
        : (tx.category != null
              ? categoryLabel(
                  tx.category,
                  type: tx.isIncome ? 'income' : tx.type,
                )
              : tr('Transaksi', 'Transaction'));
    final subtitle = [
      if (tx.category != null &&
          categoryLabel(tx.category, type: tx.isIncome ? 'income' : tx.type) !=
              title)
        categoryLabel(tx.category, type: tx.isIncome ? 'income' : tx.type),
      formatLocalizedDate(tx.date, 'd MMM'),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          CoinVloBadge(iconKind, color: color, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          MoneyText(
            tx.isIncome ? tx.amount : -tx.amount,
            signed: true,
            color: tx.isIncome ? context.finance.income : cs.onSurface,
            style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _DashboardBudgetRow extends StatelessWidget {
  final BudgetProgress item;

  const _DashboardBudgetRow(this.item);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final color = switch (item.status) {
      BudgetStatus.exceeded => f.expense,
      BudgetStatus.warning => f.gold,
      BudgetStatus.ok => f.income,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: categoryLabel(item.budget.category, type: 'expense'),
                  children: [
                    if (item.status != BudgetStatus.ok)
                      TextSpan(
                        text: item.status == BudgetStatus.exceeded
                            ? '  ${tr('Terlampaui', 'Exceeded')}'
                            : '  ${tr('Hampir habis', 'Nearly reached')}',
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              '${formatRupiah(item.spent)} / ${formatRupiah(item.budget.limitAmount)}',
              style: tt.bodySmall?.copyWith(
                color: item.status == BudgetStatus.ok
                    ? cs.onSurfaceVariant
                    : color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: item.ratio.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: cs.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _DashboardBillRow extends StatelessWidget {
  final RecurringRule rule;
  final VoidCallback onQuickRecord;

  const _DashboardBillRow({required this.rule, required this.onQuickRecord});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final urgency = classifyDue(rule.nextDueDate);
    final statusLabel = switch (urgency) {
      DueUrgency.overdue => tr('Terlambat', 'Overdue'),
      DueUrgency.dueToday => tr('Hari ini', 'Today'),
      DueUrgency.upcoming => formatLocalizedDate(rule.nextDueDate, 'd MMM'),
      DueUrgency.scheduled => formatLocalizedDate(rule.nextDueDate, 'd MMM'),
    };
    final statusColor = urgency == DueUrgency.overdue
        ? cs.error
        : (urgency == DueUrgency.dueToday ? f.gold : cs.onSurfaceVariant);

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                rule.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                '$statusLabel • ${formatRupiah(rule.amount)}',
                style: tt.bodySmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.tonal(
          onPressed: onQuickRecord,
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          ),
          child: Text(tr('Catat', 'Record')),
        ),
      ],
    );
  }
}

/// A small coloured card for one account: icon, name, balance.
class _AccountCard extends StatelessWidget {
  final Account account;

  const _AccountCard(this.account);

  static Color _colorOf(String? hex, Color fallback) {
    if (hex == null || !hex.startsWith('#') || hex.length != 7) return fallback;
    final v = int.tryParse(hex.substring(1), radix: 16);
    return v == null ? fallback : Color(0xFF000000 | v);
  }

  @override
  Widget build(BuildContext context) {
    final base = _colorOf(account.color, Theme.of(context).colorScheme.primary);
    final dark = HSLColor.fromColor(base);
    final deep = dark
        .withLightness((dark.lightness * 0.7).clamp(0.0, 1.0))
        .toColor();
    final negative = account.balance < 0;
    return Container(
      width: 156,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, deep],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(account.icon ?? '💳', style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  account.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatRupiah(account.balance),
              style: TextStyle(
                color: negative ? const Color(0xFFFFD2CC) : Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
