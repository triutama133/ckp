import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

// Small widgets used by the Home dashboard, moved out of dashboard_screen.dart.
class PeriodDialogOption extends StatelessWidget {
  final IconData? icon;
  final CoinVloIconKind? customIcon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;

  const PeriodDialogOption({
    super.key,
    this.icon,
    this.customIcon,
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
            customIcon != null
                ? CoinVloIcon(
                    customIcon!,
                    size: 22,
                    color: Theme.of(context).colorScheme.primary,
                  )
                : Icon(
                    icon ?? Icons.calendar_today,
                    size: 22,
                    color: Theme.of(context).colorScheme.primary,
                  ),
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

bool isEmptyStats(Map<String, dynamic> d) {
  double v(String k) => ((d[k] as num?) ?? 0).toDouble();
  return v('income') == 0 &&
      v('expense') == 0 &&
      v('saving') == 0 &&
      v('investment') == 0;
}

class EmptyPeriodCard extends StatelessWidget {
  final VoidCallback? onAdd;
  final VoidCallback? onShowYear;

  const EmptyPeriodCard({super.key, this.onAdd, this.onShowYear});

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
              CoinVloBadge(
                CoinVloIconKind.calendar,
                color: cs.primary,
                size: 36,
              ),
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

class RecentTxRow extends StatelessWidget {
  final TransactionModel tx;

  const RecentTxRow(this.tx, {super.key});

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

class DashboardBudgetRow extends StatelessWidget {
  final BudgetProgress item;

  const DashboardBudgetRow(this.item, {super.key});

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

class DashboardBillRow extends StatelessWidget {
  final RecurringRule rule;
  final VoidCallback onQuickRecord;

  const DashboardBillRow({
    super.key,
    required this.rule,
    required this.onQuickRecord,
  });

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
class AccountCard extends StatelessWidget {
  final Account account;

  const AccountCard(this.account, {super.key});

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
