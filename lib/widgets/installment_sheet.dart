import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// Compact Dashboard banner shown only when active BNPL / installment plans
/// exist, allowing 1-tap monthly payment and progress inspection.
class InstallmentsBanner extends StatelessWidget {
  final List<InstallmentPlan> plans;
  final String? groupId;
  final VoidCallback? onUpdated;

  const InstallmentsBanner({
    super.key,
    required this.plans,
    this.groupId,
    this.onUpdated,
  });

  @override
  Widget build(BuildContext context) {
    if (plans.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    // Each plan keeps its own currency: Rp 100.000 is not $100,000.
    String sumBy(double Function(InstallmentPlan) pick) {
      final byCurrency = <String, double>{};
      for (final p in plans) {
        byCurrency[p.currency] = (byCurrency[p.currency] ?? 0) + pick(p);
      }
      return byCurrency.entries
          .map((e) => formatCurrency(e.value, currencyCode: e.key))
          .join(' + ');
    }

    final monthlyTotal = sumBy((p) => p.monthlyAmount);
    final debtTotal = sumBy((p) => p.remainingTotal);

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: f.expense.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: f.expense.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          CoinVloBadge(CoinVloIconKind.recurring, color: f.expense, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Cicilan & PayLater', 'Installments & PayLater'),
                  style: tt.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: f.expense,
                  ),
                ),
                Text(
                  tr(
                    '${plans.length} aktif · $monthlyTotal/bln · sisa $debtTotal',
                    '${plans.length} active · $monthlyTotal/mo · $debtTotal left',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => showInstallmentsSheet(
              context,
              initialPlans: plans,
              groupId: groupId,
              onUpdated: onUpdated,
            ),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text(tr('Kelola', 'Manage')),
          ),
        ],
      ),
    );
  }
}

Future<void> showInstallmentsSheet(
  BuildContext context, {
  List<InstallmentPlan>? initialPlans,
  String? groupId,
  VoidCallback? onUpdated,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _InstallmentsModal(
      initialPlans: initialPlans,
      groupId: groupId,
      onUpdated: onUpdated,
    ),
  );
}

class _InstallmentsModal extends StatefulWidget {
  final List<InstallmentPlan>? initialPlans;
  final String? groupId;
  final VoidCallback? onUpdated;

  const _InstallmentsModal({this.initialPlans, this.groupId, this.onUpdated});

  @override
  State<_InstallmentsModal> createState() => _InstallmentsModalState();
}

class _InstallmentsModalState extends State<_InstallmentsModal> {
  late List<InstallmentPlan> _plans;
  bool _loading = false;
  // Shown inside the sheet: a snackbar would sit behind it, out of sight.
  String? _notice;

  @override
  void initState() {
    super.initState();
    _plans = widget.initialPlans ?? const [];
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await DBService.instance.getActiveInstallments(
        groupId: widget.groupId,
      );
      if (mounted) setState(() => _plans = list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _payOneMonth(InstallmentPlan plan) async {
    if (await ChatCommandService.wasInstallmentJustPaid(plan)) {
      if (!mounted) return;
      setState(
        () => _notice = tr(
          '"${plan.title}" baru saja dibayar, jadi tidak dicatat dua kali. Coba lagi beberapa menit lagi.',
          '"${plan.title}" was just paid, so it was not recorded twice. Try again in a few minutes.',
        ),
      );
      return;
    }
    if (_notice != null) setState(() => _notice = null);
    final (updated, _) = await ChatCommandService.payInstallmentMonth(plan);
    widget.onUpdated?.call();
    await _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updated.isCompleted
              ? tr(
                  'Cicilan "${updated.title}" lunas penuh!',
                  '"${updated.title}" is fully paid!',
                )
              : tr(
                  'Pembayaran ${updated.paidMonths}/${updated.totalMonths} dicatat.',
                  'Payment ${updated.paidMonths}/${updated.totalMonths} recorded.',
                ),
        ),
      ),
    );
  }

  Future<void> _addInstallment() async {
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final monthsCtrl = TextEditingController(text: '6');
    ModalRoute<dynamic>? route;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dCtx) {
          route ??= ModalRoute.of(dCtx);
          return AlertDialog(
            title: Text(
              tr('Tambah Cicilan / PayLater', 'Add Installment / PayLater'),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: tr(
                        'Nama barang / PayLater',
                        'Item or PayLater name',
                      ),
                      hintText: 'SPayLater / Laptop',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('Cicilan per bulan', 'Monthly amount'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: monthsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('Tenor (bulan)', 'Tenor (months)'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: Text(tr('Batal', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dCtx, true),
                child: Text(tr('Simpan', 'Save')),
              ),
            ],
          );
        },
      );
      if (ok != true) return;
      final monthly = parseFlexibleAmount(amtCtrl.text) ?? 0;
      final months = int.tryParse(monthsCtrl.text.trim()) ?? 0;
      final title = titleCtrl.text.trim();
      if (monthly <= 0 || months < 2 || title.isEmpty) return;

      final now = DateTime.now();
      final plan = InstallmentPlan(
        id: 'inst_${const Uuid().v4()}',
        title: title,
        monthlyAmount: monthly,
        totalMonths: months.clamp(2, 60),
        currency: CurrencyService.instance.code,
        startDate: now,
        nextDueDate: advanceDueDate(now, 'monthly'),
        scope: widget.groupId == null ? 'personal' : 'group',
        groupId: widget.groupId,
        createdAt: now,
      );
      await DBService.instance.insertInstallment(plan);
      widget.onUpdated?.call();
      await _reload();
    } finally {
      disposeAfterRoute(route, [titleCtrl, amtCtrl, monthsCtrl]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Cicilan & PayLater', 'Installments & PayLater'),
                    style: tt.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _addInstallment,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(tr('Tambah', 'Add')),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Ketik di Chat: "cicilan HP 600rb x 6 bln" atau "bayar cicilan HP".',
                'Tip in Chat: "installment phone 50 x 6 months" or "pay installment phone".',
              ),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: cs.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '⏱️ $_notice',
                  style: tt.bodySmall?.copyWith(
                    color: cs.onSecondaryContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_loading && _plans.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (_plans.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    tr(
                      'Tidak ada cicilan aktif.',
                      'No active installment plans.',
                    ),
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.5,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _plans.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final p = _plans[i];
                    final payoff = formatLocalizedDate(
                      p.estimatedPayoffDate,
                      'MMM yyyy',
                    );
                    return AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  p.provider != null
                                      ? '${p.title} (${p.provider})'
                                      : p.title,
                                  style: tt.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              MoneyText(
                                p.monthlyAmount,
                                currencyCode: p.currency,
                                color: f.expense,
                                style: tt.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: p.progress),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  tr(
                                    '${p.paidMonths}/${p.totalMonths} bln · sisa ${formatCurrency(p.remainingTotal, currencyCode: p.currency)} · lunas $payoff',
                                    '${p.paidMonths}/${p.totalMonths} mo · ${formatCurrency(p.remainingTotal, currencyCode: p.currency)} left · payoff $payoff',
                                  ),
                                  style: tt.bodySmall?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: () => _payOneMonth(p),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                child: Text(tr('Bayar bln ini', 'Pay month')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
