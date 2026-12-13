import 'dart:math' as math;

import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart'
    show ParsedTransaction;
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// Rich content for a chat reply. The reply's plain text is always stored
/// as the fallback. Cards that can be shown read-only are also stored as
/// JSON (see chat_card_codec.dart), so they survive a restart and reach the
/// other group members; the interactive ones live in memory only.
sealed class ChatCardData {}

/// The "Tercatat" card shown after a transaction is saved.
class SavedCardData extends ChatCardData {
  final TransactionModel tx;
  final String footer;

  SavedCardData({required this.tx, this.footer = ''});
}

class SummaryCardData extends ChatCardData {
  final String periodLabel;
  final double income;
  final double expense;
  final double saving;
  final double investment;
  final double balance;
  final int count;

  SummaryCardData({
    required this.periodLabel,
    required this.income,
    required this.expense,
    required this.saving,
    required this.investment,
    required this.balance,
    required this.count,
  });
}

/// A table of saved transactions. Rows are tappable.
class TxListCardData extends ChatCardData {
  final String title;
  final List<TransactionModel> txs;
  final int hiddenCount;
  final void Function(TransactionModel tx) onTap;
  final VoidCallback? onOpenHistory;

  TxListCardData({
    required this.title,
    required this.txs,
    required this.onTap,
    this.hiddenCount = 0,
    this.onOpenHistory,
  });
}

/// A table of not-yet-saved transactions with edit and remove per row.
class BatchCardData extends ChatCardData {
  List<ParsedTransaction> items;
  final void Function(int index) onEdit;
  final void Function(int index) onRemove;

  BatchCardData({
    required this.items,
    required this.onEdit,
    required this.onRemove,
  });
}

class DeleteCardData extends ChatCardData {
  final List<TransactionModel> txs;

  DeleteCardData({required this.txs});
}

class SavingsRow {
  final String category;
  final double net;
  final double deposits;
  final double withdrawals;
  final int count;

  const SavingsRow({
    required this.category,
    required this.net,
    required this.deposits,
    required this.withdrawals,
    required this.count,
  });
}

class SavingsCardData extends ChatCardData {
  final List<SavingsRow> rows;

  SavingsCardData({required this.rows});
}

class PdfReportCardData extends ChatCardData {
  final String title;
  final String periodLabel;
  final String spaceLabel;
  final String filePath;
  final String format;
  final int txCount;
  final double income;
  final double expense;
  final String? categoryFilter;
  final String? startIso;
  final String? endIso;
  final String? groupId;

  PdfReportCardData({
    required this.title,
    required this.periodLabel,
    required this.spaceLabel,
    required this.filePath,
    this.format = 'pdf',
    required this.txCount,
    required this.income,
    required this.expense,
    this.categoryFilter,
    this.startIso,
    this.endIso,
    this.groupId,
  });
}

String _catType(TransactionModel t) =>
    t.isIncome ? 'income' : (t.type ?? 'expense').replaceAll('_out', '');

/// One-line title for a transaction row.
String transactionTitle(TransactionModel t) {
  final cat = t.category?.trim() ?? '';
  if (cat.isNotEmpty) return categoryLabel(cat, type: _catType(t));
  final desc = t.description?.trim() ?? '';
  return desc.isNotEmpty ? desc : tr('Transaksi', 'Transaction');
}

class ChatCardView extends StatelessWidget {
  final ChatCardData data;

  const ChatCardView(this.data, {super.key});

  @override
  Widget build(BuildContext context) {
    // Tables need room; the bubble otherwise shrinks to its content.
    final width = math.min(MediaQuery.sizeOf(context).width * 0.74, 360.0);
    return SizedBox(
      width: width,
      child: switch (data) {
        SummaryCardData d => _SummaryView(d),
        TxListCardData d => _ListView(d),
        BatchCardData d => _BatchView(d),
        DeleteCardData d => _DeleteView(d),
        SavingsCardData d => _SavingsView(d),
        SavedCardData d => _SavedView(tx: d.tx, footer: d.footer),
        PdfReportCardData d => _PdfReportView(d),
      },
    );
  }
}

// ---------------------------------------------------------------------------

Widget _header(
  BuildContext context,
  IconData icon,
  String title, {
  CoinVloIconKind? customIcon,
  Color? color,
  String? trailing,
}) {
  final tt = Theme.of(context).textTheme;
  final cs = Theme.of(context).colorScheme;
  final c = color ?? cs.onSurface;
  return Row(
    children: [
      if (customIcon != null)
        CoinVloIcon(customIcon, size: 20, color: c)
      else
        Icon(icon, size: 20, color: c),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: c),
        ),
      ),
      if (trailing != null)
        Text(
          trailing,
          style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
    ],
  );
}

Color _colorForTx(BuildContext context, TransactionModel t) => context.finance
    .forType((t.type ?? '').replaceAll('_out', ''), isIncome: t.isIncome);

// ------------------------------- summary -----------------------------------

class _SummaryView extends StatelessWidget {
  final SummaryCardData d;

  const _SummaryView(this.d);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;

    Widget row(String label, double amount, Color dot) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: tt.bodyMedium)),
            MoneyText(
              amount,
              style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          context,
          Icons.insights_outlined,
          '${tr('Ringkasan', 'Summary')} ${d.periodLabel.isNotEmpty ? d.periodLabel : tr('periode', 'period')}',
          customIcon: CoinVloIconKind.budget,
          trailing: tr('${d.count} transaksi', enCount(d.count, 'transaction')),
        ),
        const SizedBox(height: 8),
        row(tr('Pemasukan', 'Income'), d.income, f.income),
        row(tr('Pengeluaran', 'Expenses'), d.expense, f.expense),
        if (d.saving > 0) row(tr('Tabungan', 'Savings'), d.saving, f.saving),
        if (d.investment > 0)
          row(tr('Investasi', 'Investments'), d.investment, f.investment),
        Divider(height: 20, color: cs.outlineVariant),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Saldo bersih', 'Net balance'),
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            MoneyText(
              d.balance,
              color: d.balance >= 0 ? f.income : f.expense,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ],
    );
  }
}

// -------------------------------- list -------------------------------------

class _ListView extends StatelessWidget {
  final TxListCardData d;

  const _ListView(this.d);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final shown = d.txs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          context,
          Icons.receipt_long_outlined,
          d.title,
          customIcon: CoinVloIconKind.history,
          trailing: '${shown.length + d.hiddenCount}',
        ),
        const SizedBox(height: 6),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              tr('Tidak ada transaksi.', 'No transactions.'),
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        for (final t in shown)
          InkWell(
            onTap: () => d.onTap(t),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  CoinVloBadge(
                    coinVloIconForTxType(t.type, isIncome: t.isIncome),
                    color: _colorForTx(context, t),
                    size: 32,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transactionTitle(t),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          formatLocalizedDate(t.date, 'd MMM'),
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  MoneyText(
                    t.isIncome ? t.amount : -t.amount,
                    currencyCode: t.currency,
                    signed: t.isIncome,
                    color: t.isIncome ? context.finance.income : null,
                    style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: cs.outline),
                ],
              ),
            ),
          ),
        if (d.hiddenCount > 0 && d.onOpenHistory != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: d.onOpenHistory,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 36),
              ),
              child: Text(
                tr(
                  '+${d.hiddenCount} lainnya · Buka Riwayat',
                  '+${d.hiddenCount} more · Open History',
                ),
              ),
            ),
          ),
        if (shown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr(
                'Ketuk baris untuk mengubah atau menghapus',
                'Tap a row to edit or delete',
              ),
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

// -------------------------------- batch ------------------------------------

class _BatchView extends StatelessWidget {
  final BatchCardData d;

  const _BatchView(this.d);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final total = d.items.fold<double>(
      0,
      (sum, p) => sum + (p.isIncome ? p.amount : -p.amount),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          context,
          Icons.playlist_add_check_rounded,
          tr(
            'Simpan ${d.items.length} transaksi?',
            'Save ${d.items.length} ${d.items.length == 1 ? 'transaction' : 'transactions'}?',
          ),
          customIcon: CoinVloIconKind.add,
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < d.items.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: cs.surfaceContainerHighest,
                  child: Text('${i + 1}', style: tt.labelSmall),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (d.items[i].category?.trim().isNotEmpty ?? false)
                            ? categoryLabel(
                                d.items[i].category!,
                                type: d.items[i].isIncome
                                    ? 'income'
                                    : d.items[i].type,
                              )
                            : (d.items[i].description ??
                                  tr('Transaksi', 'Transaction')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        // Type, day and account: a long message can hold
                        // entries for different days and accounts, and this is
                        // the last place to see it before saving.
                        [
                          d.items[i].isIncome
                              ? tr('Pemasukan', 'Income')
                              : tr('Pengeluaran', 'Expense'),
                          if (d.items[i].date != null)
                            formatLocalizedDate(d.items[i].date!, 'd MMM yyyy')
                          else
                            tr('hari ini', 'today'),
                          if ((d.items[i].accountName ?? '').trim().isNotEmpty)
                            d.items[i].accountName!.trim(),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                MoneyText(
                  d.items[i].amount,
                  color: d.items[i].isIncome ? f.income : null,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('Ubah', 'Edit'),
                  icon: CoinVloIcon(
                    CoinVloIconKind.manualEdit,
                    size: 18,
                    color: cs.primary,
                  ),
                  onPressed: () => d.onEdit(i),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr('Hapus dari daftar', 'Remove from list'),
                  icon: Icon(Icons.close, size: 18, color: cs.onSurfaceVariant),
                  onPressed: () => d.onRemove(i),
                ),
              ],
            ),
          ),
        Divider(height: 16, color: cs.outlineVariant),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Total', 'Total'),
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            MoneyText(
              total,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------- delete ------------------------------------

class _DeleteView extends StatelessWidget {
  final DeleteCardData d;

  const _DeleteView(this.d);

  static const _maxRows = 8;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final total = d.txs.fold<double>(0, (sum, t) => sum + t.amount);
    final shown = d.txs.take(_maxRows).toList();
    final hidden = d.txs.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          context,
          Icons.warning_amber_rounded,
          tr(
            'Hapus ${d.txs.length} transaksi?',
            'Delete ${d.txs.length} ${d.txs.length == 1 ? 'transaction' : 'transactions'}?',
          ),
          customIcon: CoinVloIconKind.trash,
          color: cs.error,
        ),
        const SizedBox(height: 6),
        for (final t in shown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    formatLocalizedDate(t.date, 'd MMM'),
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  child: Text(
                    transactionTitle(t),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium,
                  ),
                ),
                MoneyText(
                  t.amount,
                  currencyCode: t.currency,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr('+$hidden transaksi lainnya', '+$hidden more transactions'),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        Divider(height: 16, color: cs.outlineVariant),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Total', 'Total'),
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            MoneyText(
              total,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------- savings -----------------------------------

class _SavingsView extends StatelessWidget {
  final SavingsCardData d;

  const _SavingsView(this.d);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final totalNet = d.rows.fold<double>(0, (sum, r) => sum + r.net);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          context,
          Icons.savings_outlined,
          tr('Tabungan per kategori', 'Savings by category'),
          customIcon: CoinVloIconKind.saving,
          color: f.saving,
        ),
        const SizedBox(height: 6),
        for (final r in d.rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        categoryLabel(r.category),
                        style: tt.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        tr(
                          'masuk ${formatRupiah(r.deposits)} · keluar ${formatRupiah(r.withdrawals)} · ${r.count}x',
                          'in ${formatRupiah(r.deposits)} · out ${formatRupiah(r.withdrawals)} · ${r.count}x',
                        ),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MoneyText(
                  r.net,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        Divider(height: 16, color: cs.outlineVariant),
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Total saldo', 'Total balance'),
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            MoneyText(
              totalNet,
              color: f.saving,
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _SavedView extends StatelessWidget {
  final TransactionModel tx;
  final String footer;

  const _SavedView({required this.tx, required this.footer});

  String get _typeLabel {
    switch ((tx.type ?? '').replaceAll('_out', '')) {
      case 'saving':
        return tx.type!.endsWith('_out')
            ? tr('Tarik tabungan', 'Savings withdrawal')
            : tr('Tabungan', 'Savings');
      case 'investment':
        return tx.type!.endsWith('_out')
            ? tr('Jual investasi', 'Investment sale')
            : tr('Investasi', 'Investment');
      default:
        return tx.isIncome
            ? tr('Pemasukan', 'Income')
            : tr('Pengeluaran', 'Expense');
    }
  }

  String get _dateLabel {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(tx.date.year, tx.date.month, tx.date.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return tr('Hari ini', 'Today');
    if (diff == 1) return tr('Kemarin', 'Yesterday');
    return formatLocalizedDate(tx.date, 'd MMM yyyy');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final type = (tx.type ?? '').replaceAll('_out', '');
    final color = context.finance.forType(type, isIncome: tx.isIncome);
    final isExpense = !tx.isIncome && (type == 'expense' || type.isEmpty);

    Widget chip(IconData icon, String label, {CoinVloIconKind? customIcon}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            customIcon != null
                ? CoinVloIcon(customIcon, size: 14, color: cs.onSurfaceVariant)
                : Icon(icon, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CoinVloIcon(
              coinVloIconForTxType(tx.type, isIncome: tx.isIncome),
              size: 18,
              color: color,
            ),
            const SizedBox(width: 6),
            Text(
              '${tr('Tercatat', 'Saved')} · $_typeLabel',
              style: tt.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        MoneyText(
          isExpense ? -tx.amount : tx.amount,
          currencyCode: tx.currency,
          signed: tx.isIncome,
          color: color,
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            chip(
              (tx.category?.trim().isNotEmpty ?? false)
                  ? CategoryCatalog.iconFor(tx.category, type: _catType(tx))
                  : Icons.sell_outlined,
              (tx.category?.trim().isNotEmpty ?? false)
                  ? categoryLabel(tx.category, type: _catType(tx))
                  : tr('Tanpa kategori', 'No category'),
              customIcon: (tx.category?.trim().isNotEmpty ?? false)
                  ? null
                  : CoinVloIconKind.category,
            ),
            chip(
              Icons.calendar_today_outlined,
              _dateLabel,
              customIcon: CoinVloIconKind.calendar,
            ),
            // Which account the money moved in or out of, so it is never a
            // guess ("Bank" the category is not "BRI" the account).
            _AccountChip(accountId: tx.accountId, chip: chip),
          ],
        ),
        if (footer.isNotEmpty) ...[
          const SizedBox(height: 10),
          Divider(height: 1, color: cs.outlineVariant),
          const SizedBox(height: 8),
          Text(
            footer,
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

/// The account an entry was saved to, looked up by id (so it also works for
/// cards restored from history).
class _AccountChip extends StatefulWidget {
  final String? accountId;
  final Widget Function(
    IconData icon,
    String label, {
    CoinVloIconKind? customIcon,
  })
  chip;

  const _AccountChip({required this.accountId, required this.chip});

  @override
  State<_AccountChip> createState() => _AccountChipState();
}

class _AccountChipState extends State<_AccountChip> {
  /// Names seen so far, so a card scrolled back into view shows its account
  /// at once instead of popping it in a moment later.
  static final Map<String, String> _known = {};
  String? _name;

  @override
  void initState() {
    super.initState();
    _name = _known[widget.accountId];
    _load();
  }

  @override
  void didUpdateWidget(covariant _AccountChip old) {
    super.didUpdateWidget(old);
    if (old.accountId != widget.accountId) _load();
  }

  Future<void> _load() async {
    final id = widget.accountId;
    if (id == null || id.isEmpty || id.startsWith('saving_')) {
      if (mounted) setState(() => _name = null);
      return;
    }
    try {
      final account = await DBService.instance.getAccount(id);
      if (account != null) _known[id] = account.name;
      if (mounted) setState(() => _name = account?.name);
    } catch (_) {
      // No database (for example in a widget test): show nothing extra.
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = _name;
    if (name == null || name.isEmpty) return const SizedBox.shrink();
    return widget.chip(
      Icons.account_balance_wallet_outlined,
      name,
      customIcon: CoinVloIconKind.wallet,
    );
  }
}

class _PdfReportView extends StatefulWidget {
  final PdfReportCardData d;

  const _PdfReportView(this.d);

  @override
  State<_PdfReportView> createState() => _PdfReportViewState();
}

class _PdfReportViewState extends State<_PdfReportView> {
  bool _sharing = false;

  Future<void> _share() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await ReportExportService.instance.shareGeneratedReport(
        context,
        filePath: widget.d.filePath,
        format: widget.d.format,
        start: widget.d.startIso != null
            ? DateTime.tryParse(widget.d.startIso!)
            : null,
        end: widget.d.endIso != null
            ? DateTime.tryParse(widget.d.endIso!)
            : null,
        periodLabel: widget.d.periodLabel,
        groupId: widget.d.groupId,
        categoryFilter: widget.d.categoryFilter,
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final d = widget.d;
    final isCsv = d.format == 'csv';
    final formatBadge = isCsv ? 'CSV' : 'PDF';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(
          context,
          isCsv ? Icons.table_chart_outlined : Icons.picture_as_pdf_outlined,
          d.title,
          customIcon: isCsv ? CoinVloIconKind.csv : CoinVloIconKind.pdf,
          color: cs.primary,
          trailing: formatBadge,
        ),
        const SizedBox(height: 4),
        Text(
          '${d.periodLabel} · ${d.spaceLabel}',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Masuk', 'In'),
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    MoneyText(
                      d.income,
                      color: f.income,
                      style: tt.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Keluar', 'Out'),
                      style: tt.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    MoneyText(
                      d.expense,
                      color: f.expense,
                      style: tt.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    tr('Data', 'Items'),
                    style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  Text(
                    '${d.txCount}',
                    style: tt.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _sharing ? null : _share,
            icon: _sharing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : CoinVloIcon(
                    CoinVloIconKind.share,
                    size: 17,
                    color: cs.onPrimary,
                  ),
            label: Text(
              isCsv
                  ? tr('Bagikan / Simpan CSV', 'Share / Save CSV')
                  : tr('Bagikan / Simpan PDF', 'Share / Save PDF'),
            ),
          ),
        ),
      ],
    );
  }
}
