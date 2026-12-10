import 'package:flutter/material.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// Compact Dashboard banner shown only when open receivables (talangan /
/// reimburse) or payables (hutang) exist, allowing 1-tap settlement.
class OpenIousBanner extends StatelessWidget {
  final List<IouEntry> items;
  final VoidCallback? onSettled;

  const OpenIousBanner({super.key, required this.items, this.onSettled});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final recv = items.where((e) => e.isReceivable).toList();
    final totalRecv = recv.fold<double>(0, (s, e) => s + e.remainingAmount);

    final summary = recv.isNotEmpty
        ? tr(
            '${recv.length} piutang aktif · ${formatCurrency(totalRecv)} belum kembali',
            '${recv.length} open ${recv.length == 1 ? 'receivable' : 'receivables'} · ${formatCurrency(totalRecv)} owed back',
          )
        : tr(
            '${items.length} catatan hutang aktif',
            '${items.length} open ${items.length == 1 ? 'payable' : 'payables'}',
          );

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          CoinVloBadge(CoinVloIconKind.transfer, color: cs.primary, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Piutang & Talangan', 'Receivables & IOUs'),
                  style: tt.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
                Text(
                  summary,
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
            onPressed: () => showOpenIousSheet(
              context,
              initialItems: items,
              onSettled: onSettled,
            ),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: Text(tr('Kelola', 'Manage')),
          ),
        ],
      ),
    );
  }
}

Future<void> showOpenIousSheet(
  BuildContext context, {
  List<IouEntry>? initialItems,
  String? groupId,
  VoidCallback? onSettled,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _OpenIousModal(
      initialItems: initialItems,
      groupId: groupId,
      onSettled: onSettled,
    ),
  );
}

class _OpenIousModal extends StatefulWidget {
  final List<IouEntry>? initialItems;
  final String? groupId;
  final VoidCallback? onSettled;

  const _OpenIousModal({this.initialItems, this.groupId, this.onSettled});

  @override
  State<_OpenIousModal> createState() => _OpenIousModalState();
}

class _OpenIousModalState extends State<_OpenIousModal> {
  late List<IouEntry> _items;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _items = widget.initialItems ?? const [];
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await DBService.instance.getOpenIous(
        groupId: widget.groupId,
      );
      if (mounted) setState(() => _items = list);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _settle(IouEntry entry) async {
    await ChatCommandService.settleIouEntry(entry);
    widget.onSettled?.call();
    await _reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            entry.isReceivable
                ? tr(
                    'Piutang ${entry.person} dilunasi',
                    'Settled receivable from ${entry.person}',
                  )
                : tr(
                    'Hutang ke ${entry.person} dilunasi',
                    'Settled payable to ${entry.person}',
                  ),
          ),
        ),
      );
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
            Text(
              tr('Piutang, Talangan & Hutang', 'Receivables, IOUs & Debts'),
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Ketik di Chat: "talangin Budi 150rb" atau "Budi udah bayar".',
                'Tip in Chat: "spotted Alex 50k" or "Alex paid back".',
              ),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (_loading && _items.isEmpty)
              const Center(child: CircularProgressIndicator())
            else if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    tr(
                      'Semua talangan & hutang sudah lunas.',
                      'All IOUs and debts are settled.',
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
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final item = _items[i];
                    final color = item.isReceivable ? f.income : f.expense;
                    return AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          CoinVloBadge(
                            item.isReceivable
                                ? CoinVloIconKind.income
                                : CoinVloIconKind.expense,
                            color: color,
                            size: 38,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.person} · ${item.isReceivable ? tr('Piutang', 'Owed to you') : tr('Hutang', 'You owe')}',
                                  style: tt.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (item.note != null && item.note!.isNotEmpty)
                                  Text(
                                    item.note!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              MoneyText(
                                item.remainingAmount,
                                color: color,
                                style: tt.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              FilledButton.tonal(
                                onPressed: () => _settle(item),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                child: Text(
                                  item.isReceivable
                                      ? tr('Sudah dibayar', 'Settled')
                                      : tr('Bayar', 'Pay back'),
                                ),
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
