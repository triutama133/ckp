import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/notification_service.dart';
import 'package:catatan_keuangan_pintar/widgets/insights_widget.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';

class DashboardScreen extends HookWidget {
  /// Bumped by HomeScreen when the tab is re-entered: data refreshes in place
  /// (no rebuild, no full-screen spinner).
  final int refreshTick;

  /// Switches HomeScreen's bottom tab (e.g. 2 = Manual input).
  final ValueChanged<int>? onNavigateTab;

  const DashboardScreen({super.key, this.refreshTick = 0, this.onNavigateTab});

  @override
  Widget build(BuildContext context) {
    final nf = NumberFormat('#,##0', 'id');
    final df = DateFormat.yMMMd('id');
    const locale = Locale('id');
    final stats = useState<Map<String, dynamic>?>(null);
    final previousStats = useState<Map<String, dynamic>?>(null);
    final groups = useState<List<Group>>([]);
    final selectedGroupId = useState<String?>(null);
    final insights = useState<List<SmartInsight>>([]);
    final recent = useState<List<TransactionModel>>([]);
    final isLoading = useState(true);
    final selectedPeriod = useState('month'); // day, week, month, year, custom
    final chosenStart = useState<DateTime?>(null);
    final chosenEnd = useState<DateTime?>(null);
    final goldHoldings = useState<List<GoldHolding>>([]);
    final goldTypes = useState<List<GoldType>>([]);
    final goals = useState<List<Goal>>([]);
    final comparisonMode = useState<String?>(null); // null, 'month', 'year'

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
          final previousStart = currentStart.subtract(
            Duration(days: periodLength + 1),
          );
          final previousEnd = currentStart.subtract(const Duration(days: 1));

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
          start = now.subtract(Duration(days: now.weekday - 1));
          end = start.add(
            const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
          );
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
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Gagal memuat statistik: $e')));
        }
      }
      isLoading.value = false;
    }

    Future<void> loadInsights() async {
      try {
        final insightsList = await SmartNotificationService.instance
            .generateInsights();
        insights.value = insightsList;
      } catch (e) {
        // Silent fail
      }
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
        loadInsights();
        loadGoldData();
        loadGoals();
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
          title: const Text('Pilih Periode'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // === Quick Presets ===
                Text(
                  'Periode Cepat',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _PeriodDialogOption(
                  icon: Icons.today,
                  label: 'Hari Ini',
                  onTap: () => Navigator.of(ctx).pop('today'),
                ),
                _PeriodDialogOption(
                  icon: Icons.view_week,
                  label: 'Minggu Ini',
                  onTap: () => Navigator.of(ctx).pop('week'),
                ),
                _PeriodDialogOption(
                  icon: Icons.view_week_outlined,
                  label: 'Minggu Lalu',
                  onTap: () => Navigator.of(ctx).pop('last_week'),
                ),
                _PeriodDialogOption(
                  icon: Icons.calendar_month,
                  label: 'Bulan Ini',
                  onTap: () => Navigator.of(ctx).pop('month'),
                ),
                _PeriodDialogOption(
                  icon: Icons.calendar_month_outlined,
                  label: 'Bulan Lalu',
                  onTap: () => Navigator.of(ctx).pop('last_month'),
                ),
                _PeriodDialogOption(
                  icon: Icons.calendar_today,
                  label: 'Tahun Ini',
                  onTap: () => Navigator.of(ctx).pop('year'),
                ),

                const Divider(height: 24),

                // === Comparison Modes ===
                Text(
                  'Bandingkan Periode',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                _PeriodDialogOption(
                  icon: Icons.compare_arrows,
                  label: 'Bulan Ini vs Bulan Lalu',
                  subtitle: 'Perbandingan pendapatan, pengeluaran, tabungan',
                  onTap: () => Navigator.of(ctx).pop('compare_month'),
                ),
                _PeriodDialogOption(
                  icon: Icons.compare_arrows,
                  label: 'Tahun Ini vs Tahun Lalu',
                  subtitle: 'Perbandingan tahunan',
                  onTap: () => Navigator.of(ctx).pop('compare_year'),
                ),

                const Divider(height: 24),

                // === Custom Range ===
                _PeriodDialogOption(
                  icon: Icons.date_range,
                  label: 'Pilih Tanggal Custom',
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
          final weekStart = now.subtract(Duration(days: now.weekday - 1));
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
            locale: locale,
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
        return 'Bulan Ini vs Lalu';
      }
      if (comparisonMode.value == 'year') {
        return 'Tahun Ini vs Lalu';
      }
      if (chosenStart.value != null && chosenEnd.value != null) {
        return '${df.format(chosenStart.value!)} — ${df.format(chosenEnd.value!)}';
      }

      switch (selectedPeriod.value) {
        case 'day':
          return 'Hari ini';
        case 'week':
          return 'Minggu ini';
        case 'month':
          return 'Bulan ini';
        case 'year':
          return 'Tahun ini';
        default:
          return 'Periode';
      }
    }

    // Generate AI insights with international standards and comparisons
    List<Map<String, dynamic>> _generateInsights(
      Map<String, dynamic> data,
      double income,
      double expense,
      Map<String, dynamic>? previousData,
    ) {
      final insights = <Map<String, dynamic>>[];
      final saving = (data['saving'] as num?)?.toDouble() ?? 0;
      final savingRate = income > 0 ? (saving / income * 100) : 0;
      final totalBalance = (data['totalBalance'] as num?)?.toDouble() ?? 0;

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
              'color': Colors.green,
              'title': 'Pendapatan Naik!',
              'message':
                  'Pendapatan naik ${incomeChange.toStringAsFixed(1)}% dari periode sebelumnya. Pertahankan!',
            });
          } else if (incomeChange < -5) {
            insights.add({
              'icon': Icons.trending_down,
              'color': Colors.orange,
              'title': 'Pendapatan Turun',
              'message':
                  'Pendapatan turun ${incomeChange.abs().toStringAsFixed(1)}% dari periode sebelumnya.',
            });
          }
        }

        // Expense comparison
        if (prevExpense > 0) {
          final expenseChange = ((expense - prevExpense) / prevExpense * 100);
          if (expenseChange > 10) {
            insights.add({
              'icon': Icons.warning_amber,
              'color': Colors.red,
              'title': 'Pengeluaran Meningkat!',
              'message':
                  'Pengeluaran naik ${expenseChange.toStringAsFixed(1)}% dari periode sebelumnya. Cek pengeluaran Anda!',
            });
          } else if (expenseChange < -5) {
            insights.add({
              'icon': Icons.check_circle,
              'color': Colors.green,
              'title': 'Pengeluaran Terkendali',
              'message':
                  'Pengeluaran turun ${expenseChange.abs().toStringAsFixed(1)}% dari periode sebelumnya. Bagus!',
            });
          }
        }

        // Saving comparison
        if (prevSaving > 0) {
          final savingChange = ((saving - prevSaving) / prevSaving * 100);
          if (savingChange > 10) {
            insights.add({
              'icon': Icons.savings,
              'color': Colors.green,
              'title': 'Tabungan Meningkat!',
              'message':
                  'Tabungan naik ${savingChange.toStringAsFixed(1)}% dari periode sebelumnya. Luar biasa!',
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
            'color': Colors.orange,
            'title': '50/30/20 Rule',
            'message':
                'Standar internasional: 50% kebutuhan, 30% keinginan, 20% tabungan. Anda menabung ${savingsPercentage.toStringAsFixed(1)}%. Target: 20%.',
          });
        } else {
          insights.add({
            'icon': Icons.pie_chart,
            'color': Colors.green,
            'title': '50/30/20 Rule ✓',
            'message':
                'Anda menabung ${savingsPercentage.toStringAsFixed(1)}% - memenuhi standar 50/30/20! Pertahankan!',
          });
        }
      }

      // 2. Emergency Fund (3-6 months of average monthly income)
      final monthlyIncome = income; // Current period income (assumed monthly)
      final emergencyFundMonths = monthlyIncome > 0
          ? (totalBalance / monthlyIncome)
          : 0;
      if (emergencyFundMonths < 3) {
        insights.add({
          'icon': Icons.emergency,
          'color': Colors.red,
          'title': 'Dana Darurat Kurang!',
          'message':
              'Dana darurat Anda hanya cukup untuk ${emergencyFundMonths.toStringAsFixed(1)} bulan pendapatan. Standar: 3-6x rata-rata pendapatan bulanan (Rp ${nf.format(monthlyIncome * 3)} - ${nf.format(monthlyIncome * 6)}).',
        });
      } else if (emergencyFundMonths < 6) {
        insights.add({
          'icon': Icons.shield,
          'color': Colors.blue,
          'title': 'Dana Darurat Cukup',
          'message':
              'Dana darurat Anda cukup untuk ${emergencyFundMonths.toStringAsFixed(1)} bulan pendapatan. Tingkatkan ke 6 bulan untuk keamanan optimal.',
        });
      } else {
        insights.add({
          'icon': Icons.verified_user,
          'color': Colors.green,
          'title': 'Dana Darurat Aman!',
          'message':
              'Dana darurat Anda cukup untuk ${emergencyFundMonths.toStringAsFixed(1)} bulan pendapatan. Sangat baik!',
        });
      }

      // 3. Savings Rate Assessment
      if (income > 0 && expense <= income) {
        // Only show saving rate insights when not in deficit
        if (savingRate > 30) {
          insights.add({
            'icon': Icons.star,
            'color': Colors.amber,
            'title': 'Saving Rate Luar Biasa!',
            'message':
                'Anda menabung ${savingRate.toStringAsFixed(1)}% dari pendapatan. Jauh di atas rata-rata global (15-20%)!',
          });
        } else if (savingRate > 20) {
          insights.add({
            'icon': Icons.celebration,
            'color': Colors.green,
            'title': 'Saving Rate Hebat!',
            'message':
                'Anda menabung ${savingRate.toStringAsFixed(1)}% dari pendapatan. Memenuhi standar internasional!',
          });
        } else if (savingRate > 10) {
          insights.add({
            'icon': Icons.thumb_up,
            'color': Colors.blue,
            'title': 'Saving Rate Bagus',
            'message':
                'Anda menabung ${savingRate.toStringAsFixed(1)}%. Target ideal: 20% (standar internasional).',
          });
        } else if (savingRate > 0) {
          insights.add({
            'icon': Icons.warning,
            'color': Colors.orange,
            'title': 'Tingkatkan Saving Rate',
            'message':
                'Saving rate hanya ${savingRate.toStringAsFixed(1)}%. Standar minimum: 10-15%.',
          });
        } else {
          insights.add({
            'icon': Icons.info_outline,
            'color': Colors.blue,
            'title': 'Belum Ada Tabungan',
            'message':
                'Pendapatan masih lebih besar dari pengeluaran, tapi belum ada alokasi tabungan. Mulai sisihkan sebagian pendapatan!',
          });
        }
      } else if (income > 0 && expense > income) {
        insights.add({
          'icon': Icons.error,
          'color': Colors.red,
          'title': 'Pengeluaran Melebihi!',
          'message':
              'Pengeluaran (Rp ${nf.format(expense)}) melebihi pemasukan (Rp ${nf.format(income)}). Segera evaluasi keuangan Anda.',
        });
      }

      // 4. Category insight
      final topCats = (data['topExpenseCategories'] as List?) ?? [];
      if (topCats.isNotEmpty) {
        final top = topCats[0] as Map;
        final catName = top['category'] ?? 'Tidak diketahui';
        final catAmount = (top['total'] as num?)?.toDouble() ?? 0;
        final percentage = expense > 0 ? (catAmount / expense * 100) : 0;

        insights.add({
          'icon': Icons.analytics,
          'color': Colors.purple,
          'title': 'Kategori Terbesar',
          'message':
              '$catName menghabiskan ${percentage.toStringAsFixed(0)}% (Rp ${nf.format(catAmount)}) dari total pengeluaran.',
        });
      }

      // 5. Balance trend
      if (income > expense) {
        final surplus = income - expense;
        final surplusRate = (surplus / income * 100);
        insights.add({
          'icon': Icons.trending_up,
          'color': Colors.green,
          'title': 'Surplus ${surplusRate.toStringAsFixed(0)}%',
          'message':
              'Anda memiliki surplus Rp ${nf.format(surplus)}. Alokasikan untuk investasi atau dana darurat.',
        });
      } else if (expense > income) {
        final deficit = expense - income;
        insights.add({
          'icon': Icons.trending_down,
          'color': Colors.red,
          'title': 'Defisit Keuangan',
          'message':
              'Defisit Rp ${nf.format(deficit)}. Kurangi pengeluaran atau tingkatkan pendapatan.',
        });
      }

      return insights;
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
    final income = (data['income'] as num?)?.toDouble() ?? 0;
    final expense = (data['expense'] as num?)?.toDouble() ?? 0;
    final balance = income - expense;
    final saving = (data['saving'] as num?)?.toDouble() ?? 0;
    final investment = (data['investment'] as num?)?.toDouble() ?? 0;
    final totalBalance = (data['totalBalance'] as num?)?.toDouble() ?? 0;

    // Use transaction-derived net balance (income - expense) as cash balance
    // since account balances are not updated by transactions
    final cashBalance = balance > 0 ? balance : totalBalance;

    final topCategories = (data['topExpenseCategories'] as List?) ?? [];
    final goldSummary = (data['goldSummary'] as Map?) ?? {};
    final goldValue = (goldSummary['value'] as num?)?.toDouble() ?? 0;
    final goldGrams = (goldSummary['grams'] as num?)?.toDouble() ?? 0;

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

    // Total portfolio = cash balance (net from transactions) + savings + investments + gold value
    final totalPortfolio = cashBalance + saving + investment + totalGoldValue;

    String scopeLabel = 'Pribadi';
    if (selectedGroupId.value != null) {
      String? groupName;
      for (final g in groups.value) {
        if (g.id == selectedGroupId.value) {
          groupName = g.name;
          break;
        }
      }
      scopeLabel = 'Grup${groupName != null ? ': $groupName' : ''}';
    }

    final aiInsights = _generateInsights(
      data,
      income,
      expense,
      previousStats.value,
    );

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            loadGroupsAndPrefs(),
            loadStats(),
            loadInsights(),
            loadGoldData(),
            loadGoals(),
          ]);
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: CustomScrollView(
            key: ValueKey(
              '${selectedGroupId.value}-${selectedPeriod.value}-${comparisonMode.value}',
            ),
            slivers: [
              SliverAppBar(pinned: true, title: const Text('Ringkasan')),

              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Filter Controls
                      _buildFilterControls(
                        context,
                        selectedGroupId,
                        groups,
                        selectedPeriod,
                        _pickPeriodDate,
                        _pickCustomRange,
                        _rangeLabel,
                        loadStats,
                      ),

                      const SizedBox(height: 20),

                      // Portfolio Overview Card - HERO SECTION
                      _buildPortfolioOverviewCard(
                        context,
                        totalPortfolio,
                        cashBalance,
                        totalGoldValue,
                        totalGoldGrams,
                        income,
                        expense,
                        saving,
                        nf,
                      ),

                      const SizedBox(height: 20),

                      // Quick Stats Grid
                      _buildQuickStatsGrid(
                        context,
                        income,
                        expense,
                        saving,
                        investment,
                        balance,
                        totalGoldValue,
                        totalGoldGrams,
                        nf,
                      ),

                      const SizedBox(height: 12),

                      if (periodEmpty) ...[
                        const SizedBox(height: 4),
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
                        const SizedBox(height: 20),
                      ],

                      // Recent transactions
                      SectionHeader(
                        'Transaksi terbaru',
                        actionLabel: recent.value.isEmpty
                            ? null
                            : 'Lihat semua',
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
                            'Belum ada transaksi. Catat lewat Chat atau Manual.',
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

                      // Comparison with Previous Period
                      if (previousStats.value != null &&
                          !(periodEmpty &&
                              _isEmptyStats(previousStats.value!))) ...[
                        _buildSectionHeader(
                          comparisonMode.value == 'month'
                              ? 'Bulan Ini vs Bulan Lalu'
                              : comparisonMode.value == 'year'
                              ? 'Tahun Ini vs Tahun Lalu'
                              : 'Perbandingan Periode',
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
                          nf,
                        ),
                        const SizedBox(height: 20),
                      ],

                      // AI Insights Section
                      if (aiInsights.isNotEmpty) ...[
                        _buildSectionHeader('Smart Insights', Icons.lightbulb),
                        const SizedBox(height: 12),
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

                      // Gold Portfolio Card
                      if (goldHoldings.value.isNotEmpty) ...[
                        _buildSectionHeader('Portfolio Emas', Icons.stars),
                        const SizedBox(height: 12),
                        _buildGoldPortfolioCard(
                          context,
                          goldHoldings.value,
                          goldTypes.value,
                          totalGoldValue,
                          totalGoldGrams,
                          nf,
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Goals Progress
                      if (goals.value.isNotEmpty) ...[
                        _buildSectionHeader(
                          'Progress Tujuan',
                          Icons.track_changes,
                        ),
                        const SizedBox(height: 12),
                        ...goals.value.map(
                          (goal) => _buildGoalProgressCard(context, goal, nf),
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Category Breakdown Pie Chart
                      if (topCategories.isNotEmpty) ...[
                        _buildSectionHeader(
                          'Kategori pengeluaran',
                          Icons.pie_chart,
                        ),
                        const SizedBox(height: 12),
                        _buildCategoryPieChart(
                          context,
                          topCategories,
                          expense,
                          nf,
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

  // Helper: Build Filter Controls
  Widget _buildFilterControls(
    BuildContext context,
    ValueNotifier<String?> selectedGroupId,
    ValueNotifier<List<Group>> groups,
    ValueNotifier<String> selectedPeriod,
    Function(String) pickPeriodDate,
    Function() pickCustomRange,
    String Function() rangeLabel,
    Function() loadStats,
  ) {
    String scopeName = 'Pribadi';
    for (final g in groups.value) {
      if (g.id == selectedGroupId.value) scopeName = g.name;
    }

    Future<void> pickScope() async {
      final picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Pribadi'),
                trailing: selectedGroupId.value == null
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(sheetContext, ''),
              ),
              ...groups.value.map(
                (g) => ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(g.name),
                  trailing: selectedGroupId.value == g.id
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, g.id),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (picked == null) return;
      final v = picked.isEmpty ? null : picked;
      selectedGroupId.value = v;
      await ActiveSpace.instance.select(v);
      await loadStats();
    }

    return Row(
      children: [
        Expanded(
          child: _FilterPill(
            icon: selectedGroupId.value == null
                ? Icons.person_outline
                : Icons.groups_outlined,
            label: scopeName,
            onTap: groups.value.isEmpty ? null : pickScope,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _FilterPill(
            icon: Icons.calendar_today_outlined,
            label: rangeLabel(),
            onTap: () => pickCustomRange(),
          ),
        ),
      ],
    );
  }

  // Helper: Build Portfolio Overview Card
  Widget _buildPortfolioOverviewCard(
    BuildContext context,
    double totalPortfolio,
    double cashBalance,
    double goldValue,
    double goldGrams,
    double income,
    double expense,
    double saving,
    NumberFormat nf,
  ) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Solid brand green in light mode; a deep tonal green in dark mode so
    // the card doesn't glare.
    final bg = isDark ? cs.primaryContainer : cs.primary;
    final on = isDark ? cs.onPrimaryContainer : cs.onPrimary;
    final savingRate = income > 0 ? (saving / income * 100) : 0.0;

    Widget flow(IconData icon, String label, double amount) {
      return Expanded(
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: on.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 16, color: on),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: tt.labelSmall?.copyWith(
                      color: on.withValues(alpha: 0.75),
                    ),
                  ),
                  MoneyText(
                    amount,
                    style: tt.titleSmall?.copyWith(
                      color: on,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Total aset',
                style: tt.labelLarge?.copyWith(
                  color: on.withValues(alpha: 0.8),
                ),
              ),
              const Spacer(),
              if (income > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: on.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Menabung ${savingRate.toStringAsFixed(0)}%',
                    style: tt.labelSmall?.copyWith(
                      color: on,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: MoneyText(
              totalPortfolio,
              style: tt.headlineLarge?.copyWith(
                color: on,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Text(
            goldValue > 0
                ? 'Kas ${formatRupiah(cashBalance)} · Emas ${goldGrams.toStringAsFixed(2)} g'
                : 'Kas ${formatRupiah(cashBalance)}',
            style: tt.bodySmall?.copyWith(color: on.withValues(alpha: 0.75)),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              flow(Icons.south_west_rounded, 'Pemasukan', income),
              const SizedBox(width: 12),
              flow(Icons.north_east_rounded, 'Pengeluaran', expense),
            ],
          ),
        ],
      ),
    );
  }

  // Helper: Build Quick Stats Grid
  Widget _buildQuickStatsGrid(
    BuildContext context,
    double income,
    double expense,
    double saving,
    double investment,
    double balance,
    double goldValue,
    double goldGrams,
    NumberFormat nf,
  ) {
    final f = context.finance;
    final tiles = <Widget>[
      _MiniStat(
        icon: Icons.account_balance_wallet_outlined,
        label: 'Saldo bersih',
        amount: balance,
        color: balance >= 0 ? f.income : f.expense,
      ),
      _MiniStat(
        icon: Icons.savings_outlined,
        label: 'Tabungan',
        amount: saving,
        color: f.saving,
      ),
      _MiniStat(
        icon: Icons.trending_up_rounded,
        label: 'Investasi',
        amount: investment,
        color: f.investment,
      ),
      if (goldGrams > 0)
        _MiniStat(
          icon: Icons.workspace_premium_outlined,
          label: 'Emas ${goldGrams.toStringAsFixed(2)} g',
          amount: goldValue,
          color: f.gold,
          caption: goldValue == 0 ? 'Harga belum diatur' : null,
        ),
    ];
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 76,
      ),
      children: tiles,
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
    NumberFormat nf,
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
            'Pendapatan',
            Icons.arrow_downward,
            context.finance.income,
            currentIncome,
            prevIncome,
            incomeChange,
            nf,
          ),
          const Divider(height: 24),

          // Expense Comparison
          _buildComparisonRow(
            context,
            'Pengeluaran',
            Icons.arrow_upward,
            context.finance.expense,
            currentExpense,
            prevExpense,
            expenseChange,
            nf,
          ),
          const Divider(height: 24),

          // Saving Comparison
          _buildComparisonRow(
            context,
            'Tabungan',
            Icons.savings,
            context.finance.saving,
            currentSaving,
            prevSaving,
            savingChange,
            nf,
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonRow(
    BuildContext context,
    String label,
    IconData icon,
    Color color,
    double current,
    double previous,
    double changePercent,
    NumberFormat nf,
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
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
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
                'Rp ${nf.format(current)}',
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
    NumberFormat nf,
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
                child: const Icon(Icons.stars, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Portfolio Emas',
                  style: TextStyle(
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
                    'Total Gram',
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
                    'Nilai Sekarang',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Rp ${nf.format(totalValue)}',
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
                    name: 'Unknown',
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
                        'Rp ${nf.format(value)}',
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
  Widget _buildGoalProgressCard(
    BuildContext context,
    Goal goal,
    NumberFormat nf,
  ) {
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
                            ? '$daysRemaining hari lagi'
                            : 'Target terlewat',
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
                    'Terkumpul',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'Rp ${nf.format(goal.currentAmount)}',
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
                    remaining > 0 ? 'Kurang' : 'Target',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'Rp ${nf.format(remaining > 0 ? remaining : goal.targetAmount)}',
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
    double totalExpense,
    NumberFormat nf,
  ) {
    final colors = [
      Colors.red,
      Colors.orange,
      Colors.blue,
      Colors.green,
      Colors.purple,
      Colors.pink,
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

                  return PieChartSectionData(
                    value: amount,
                    title: '${percentage.toStringAsFixed(0)}%',
                    color: colors[idx % colors.length],
                    radius: 50,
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
              final catName = cat['category'] ?? 'Tidak diketahui';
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
                    '$catName (Rp ${nf.format(amount)})',
                    style: const TextStyle(fontSize: 12),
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

class _FilterPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _FilterPill({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (onTap != null)
                Icon(Icons.expand_more, size: 18, color: cs.onSurfaceVariant),
            ],
          ),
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

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final double amount;
  final Color color;
  final String? caption;

  const _MiniStat({
    required this.icon,
    required this.label,
    required this.amount,
    required this.color,
    this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          IconBadge(icon, color: color, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                caption != null
                    ? Text(
                        caption!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelMedium?.copyWith(color: color),
                      )
                    : MoneyText(
                        amount,
                        style: tt.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
                      'Belum ada transaksi di periode ini',
                      style: tt.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Catat pemasukan atau pengeluaran pertamamu.',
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
                    child: const Text('Catat transaksi'),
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
                    child: const Text('Lihat tahun ini'),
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

  static const _icons = {
    'income': Icons.south_west_rounded,
    'saving': Icons.savings_outlined,
    'investment': Icons.trending_up_rounded,
    'transfer': Icons.swap_horiz_rounded,
    'transfer_in': Icons.swap_horiz_rounded,
    'transfer_out': Icons.swap_horiz_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final color = context.finance.forType(tx.type, isIncome: tx.isIncome);
    final icon =
        _icons[tx.type] ??
        (tx.isIncome ? Icons.south_west_rounded : Icons.north_east_rounded);
    final title = (tx.description?.trim().isNotEmpty ?? false)
        ? tx.description!.trim()
        : (tx.category ?? 'Transaksi');
    final subtitle = [
      if (tx.category != null && tx.category != title) tx.category!,
      DateFormat('d MMM', 'id').format(tx.date),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          IconBadge(icon, color: color, size: 36),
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
