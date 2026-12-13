// Cards shown on the Home dashboard. Each takes plain data and a
// BuildContext, so they can be read and tested without the screen's state.
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/brand.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:fl_chart/fl_chart.dart';

// What you own now: one big number and what it is made of.
Widget buildAssetsCard(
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
        style: tt.labelLarge?.copyWith(color: on, fontWeight: FontWeight.w700),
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
Widget buildPeriodCard(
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
Widget buildSectionHeader(String title) {
  return SectionHeader(title);
}

// Helper: Build Insight Card
Widget buildInsightCard(
  BuildContext context,
  CoinVloIconKind icon,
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
          child: CoinVloIcon(icon, color: color, size: 24),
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
Widget buildComparisonCard(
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
        buildComparisonRow(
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
        buildComparisonRow(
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
        buildComparisonRow(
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

Widget buildComparisonRow(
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
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
            if (isPositive || isNegative)
              CoinVloIcon(
                isPositive
                    ? CoinVloIconKind.trendUp
                    : CoinVloIconKind.trendDown,
                color: changeColor,
                size: 16,
              )
            else
              Icon(Icons.remove, color: changeColor, size: 16),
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
Widget buildGoldPortfolioCard(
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
                      style: const TextStyle(color: Colors.white, fontSize: 13),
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
Widget buildGoalProgressCard(BuildContext context, Goal goal) {
  final progress = goal.targetAmount > 0
      ? goal.currentAmount / goal.targetAmount
      : 0;
  final remaining = goal.targetAmount - goal.currentAmount;
  final daysRemaining = goal.targetDate?.difference(DateTime.now()).inDays ?? 0;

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
              child: CoinVloIcon(
                CoinVloIconKind.goal,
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
                              '${enCount(daysRemaining, 'day')} left',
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
                  formatCurrency(remaining > 0 ? remaining : goal.targetAmount),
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
Widget buildCategoryPieChart(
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
          children: topCategories.take(6).toList().asMap().entries.map((entry) {
            final idx = entry.key;
            final cat = entry.value as Map;
            final catName = cat['category'] ?? tr('Tidak diketahui', 'Unknown');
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
