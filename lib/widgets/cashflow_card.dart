import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:flutter/material.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// Shows how much the user can safely spend today across their configured
/// payday cycle, factoring in budgets (or liquid cash) and upcoming recurring
/// bills due before the next payday.
class SafeToSpendCard extends StatelessWidget {
  final CashflowInsightSnapshot snapshot;
  final ValueChanged<int> onChangePayday;

  const SafeToSpendCard({
    super.key,
    required this.snapshot,
    required this.onChangePayday,
  });

  Future<void> _openPaydayPicker(BuildContext context) async {
    final current = snapshot.window.paydayDay;
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        int selected = current;
        return StatefulBuilder(
          builder: (ctx, setState) {
            final tt = Theme.of(ctx).textTheme;
            final cs = Theme.of(ctx).colorScheme;
            final quickDays = [1, 5, 10, 15, 20, 25, 28, 31];
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      'Tanggal gajian / awal siklus',
                      'Payday / cycle start day',
                    ),
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr(
                      'Periode anggaran & batas aman harian dihitung dari tanggal ini hingga gajian berikutnya.',
                      'Budgets & daily safe-to-spend reset on this day each month.',
                    ),
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final d in quickDays)
                        ChoiceChip(
                          label: Text(
                            d == 31
                                ? tr('Akhir bulan', 'Month end')
                                : tr('Tgl $d', 'Day $d'),
                          ),
                          selected: selected == d,
                          onSelected: (_) => setState(() => selected = d),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        tr('Atau pilih tanggal:', 'Or choose exact day:'),
                        style: tt.bodyMedium,
                      ),
                      const SizedBox(width: 12),
                      SearchableDropdown<int>(
                        value: selected,
                        items: [
                          for (var d = 1; d <= 31; d++)
                            DropdownMenuItem(
                              value: d,
                              child: Text(
                                d == 31
                                    ? tr('31 (akhir bulan)', '31 (month end)')
                                    : '$d',
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => selected = v);
                        },
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, selected),
                        child: Text(tr('Simpan', 'Save')),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (picked != null && picked != current) {
      onChangePayday(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final s = snapshot;
    final empty = s.basis == SafeSpendBasis.empty;
    final tight = !empty && (s.spendableRemaining <= 0 || s.hasBillCrunch);
    final accent = empty
        ? cs.onSurfaceVariant
        : (tight ? f.expense : cs.primary);

    final paydayBadge = s.window.paydayDay == 31
        ? tr(
            'Siklus akhir bulan · ${s.window.daysRemaining} hr lagi',
            'Month-end cycle · ${s.window.daysRemaining}d left',
          )
        : tr(
            'Gajian tgl ${s.window.paydayDay} · ${s.window.daysRemaining} hr lagi',
            'Payday day ${s.window.paydayDay} · ${s.window.daysRemaining}d left',
          );

    String subtitle;
    if (empty) {
      subtitle = tr(
        'Catat pemasukan atau saldo awal, atau buat budget, agar batas harianmu terhitung otomatis.',
        'Record your income or opening balance, or set a budget, so CoinVlo can work out your daily limit.',
      );
    } else if (s.spendableRemaining <= 0) {
      subtitle = s.upcomingBillsBeforePayday > 0
          ? tr(
              'Ruang belanja terserap tagihan rutin ${formatCurrency(s.upcomingBillsBeforePayday)} sebelum gajian.',
              'Spendable room is reserved by ${formatCurrency(s.upcomingBillsBeforePayday)} in upcoming bills.',
            )
          : tr(
              'Budget/saldo siklus ini sudah habis. Tahan belanja non-esensial.',
              'Spendable room for this cycle is exhausted. Hold non-essential spending.',
            );
    } else {
      final basisLabel = switch (s.basis) {
        SafeSpendBasis.budgets => tr('Sisa budget', 'Budget left'),
        SafeSpendBasis.cashBalance => tr('Saldo kas', 'Cash balance'),
        SafeSpendBasis.cycleNet => tr('Sisa siklus', 'Cycle net'),
        SafeSpendBasis.empty => '',
      };
      final billSuffix = s.upcomingBillsBeforePayday > 0
          ? tr(
              ' · tagihan ${formatCurrency(s.upcomingBillsBeforePayday)} disisihkan',
              ' · ${formatCurrency(s.upcomingBillsBeforePayday)} reserved for bills',
            )
          : '';
      subtitle =
          '$basisLabel ${formatCurrency(s.spendableRemaining)}$billSuffix';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: empty ? cs.surfaceContainerLow : accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: empty ? cs.outlineVariant : accent.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CoinVloIcon(
                tight ? CoinVloIconKind.expense : CoinVloIconKind.shield,
                size: 18,
                color: accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr('Aman jajan hari ini', 'Safe to spend today'),
                  style: tt.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
              InkWell(
                onTap: () => _openPaydayPicker(context),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        paydayBadge,
                        style: tt.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      CoinVloIcon(
                        CoinVloIconKind.calendar,
                        size: 13,
                        color: cs.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              MoneyText(
                empty ? 0 : s.dailySafeToSpend,
                color: accent,
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 6),
              Text(
                tr('/ hari', '/ day'),
                style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Highlights forward-looking cashflow alerts: upcoming bill crunches,
/// categories burning ahead of pace ("running hot"), and net 30d cash after bills.
class ProactiveCashflowCard extends StatelessWidget {
  final CashflowInsightSnapshot snapshot;
  final VoidCallback? onOpenBudgets;
  final VoidCallback? onOpenRecurring;

  const ProactiveCashflowCard({
    super.key,
    required this.snapshot,
    this.onOpenBudgets,
    this.onOpenRecurring,
  });

  static bool shouldShow(CashflowInsightSnapshot s) =>
      s.hasBillCrunch ||
      s.pacingAlerts.isNotEmpty ||
      s.upcomingBillsNext30Days > 0;

  @override
  Widget build(BuildContext context) {
    if (!shouldShow(snapshot)) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final s = snapshot;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CoinVloIcon(CoinVloIconKind.trendUp, size: 19, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Radar cashflow ke depan', 'Proactive cashflow radar'),
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (s.upcomingBillsNext30Days > 0 && onOpenRecurring != null)
                TextButton(
                  onPressed: onOpenRecurring,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(tr('Tagihan', 'Bills')),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (s.hasBillCrunch) ...[
            _AlertTile(
              icon: CoinVloIconKind.installment,
              color: f.expense,
              title: tr(
                'Waspada tagihan sebelum gajian',
                'Upcoming bill crunch alert',
              ),
              subtitle: tr(
                'Kas ${formatCurrency(s.liquidCash)} kurang ${formatCurrency(s.billShortfall)} untuk menutup tagihan rutin ${formatCurrency(s.upcomingBillsBeforePayday)}.',
                'Cash ${formatCurrency(s.liquidCash)} is short ${formatCurrency(s.billShortfall)} to cover ${formatCurrency(s.upcomingBillsBeforePayday)} in upcoming bills.',
              ),
              onTap: onOpenRecurring,
            ),
            if (s.pacingAlerts.isNotEmpty || s.upcomingBillsNext30Days > 0)
              const SizedBox(height: 8),
          ],
          for (var i = 0; i < s.pacingAlerts.take(2).length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            () {
              final a = s.pacingAlerts[i];
              final isOver = a.level == PacingLevel.exceeded;
              final cat = a.progress.budget.category;
              final pct = a.progress.percentUsed;
              final dayPct = (a.timeProgress * 100).round();
              return _AlertTile(
                icon: isOver
                    ? CoinVloIconKind.trendUp
                    : CoinVloIconKind.sparkles,
                color: isOver ? f.expense : const Color(0xFFD97706),
                title: isOver
                    ? tr(
                        '$cat melebihi anggaran ($pct%)',
                        '$cat exceeded ($pct%)',
                      )
                    : tr(
                        '$cat lebih cepat dari ritme ($pct%)',
                        '$cat running hot ($pct%)',
                      ),
                subtitle: isOver
                    ? tr(
                        'Over ${formatCurrency(-a.progress.remaining)} di hari ke-${s.window.daysElapsed} siklus ($dayPct% waktu berjalan).',
                        'Over by ${formatCurrency(-a.progress.remaining)} on cycle day ${s.window.daysElapsed} ($dayPct% elapsed).',
                      )
                    : tr(
                        'Baru $dayPct% siklus berjalan tapi sudah $pct% terpakai · batas aman ${formatCurrency(a.safeDailyRemaining)}/hr.',
                        '$dayPct% through cycle with $pct% spent · cap at ${formatCurrency(a.safeDailyRemaining)}/day.',
                      ),
                onTap: onOpenBudgets,
              );
            }(),
          ],
          if (s.upcomingBillsNext30Days > 0) ...[
            if (s.pacingAlerts.isNotEmpty && !s.hasBillCrunch)
              const SizedBox(height: 8)
            else if (s.hasBillCrunch && s.pacingAlerts.isNotEmpty)
              const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  CoinVloIcon(
                    CoinVloIconKind.recurring,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.hasAccounts
                          ? tr(
                              'Tagihan 30 hr: ${formatCurrency(s.upcomingBillsNext30Days)} · Estimasi sisa kas: ${formatCurrency(s.projectedCashAfter30dBills)}',
                              '30d bills: ${formatCurrency(s.upcomingBillsNext30Days)} · Est. net cash: ${formatCurrency(s.projectedCashAfter30dBills)}',
                            )
                          : tr(
                              'Tagihan rutin 30 hari ke depan: ${formatCurrency(s.upcomingBillsNext30Days)}',
                              'Recurring bills next 30 days: ${formatCurrency(s.upcomingBillsNext30Days)}',
                            ),
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlertTile extends StatelessWidget {
  final CoinVloIconKind icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _AlertTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CoinVloIcon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: tt.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
