import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// Shows a sleek, non-intrusive suggestion bar whenever bank or e-wallet
/// notifications have pending transaction suggestions awaiting confirmation.
class PendingSuggestionsBanner extends StatelessWidget {
  final VoidCallback? onSaved;

  const PendingSuggestionsBanner({super.key, this.onSaved});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<DetectedTransaction>>(
      valueListenable: DetectedTransactionService.instance.pending,
      builder: (context, items, _) {
        if (items.isEmpty) return const SizedBox.shrink();

        final cs = Theme.of(context).colorScheme;
        final f = context.finance;
        final first = items.first;
        final isTransfer = first.type == 'transfer';
        final sign = isTransfer ? '⇄ ' : (first.isIncome ? '+' : '-');
        final amountStr = formatCurrency(
          first.amount,
          currencyCode: first.currency,
        );
        final summary =
            '${first.sourceApp} · $sign$amountStr'
            '${!isTransfer && first.merchant != null && first.merchant!.isNotEmpty ? ' · ${first.merchant}' : ''}';

        return Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: cs.primaryContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              CoinVloBadge(
                CoinVloIconKind.notifications,
                color: cs.primary,
                size: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      items.length == 1
                          ? (isTransfer
                                ? tr(
                                    'Top up / transfer terdeteksi (0 pengeluaran bersih)',
                                    'Top up / transfer detected (net-zero spend)',
                                  )
                                : tr(
                                    'Terdeteksi dari notifikasi',
                                    'Detected from notification',
                                  ))
                          : tr(
                              '${items.length} transaksi terdeteksi',
                              '${items.length} detected transactions',
                            ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                    Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: first.isIncome ? f.income : cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (items.length == 1) ...[
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: tr('Abaikan', 'Dismiss'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => DetectedTransactionService.instance
                      .dismissSuggestion(first.id),
                ),
                FilledButton(
                  onPressed: () async {
                    final ok = await DetectedTransactionService.instance
                        .acceptSuggestion(first.id);
                    if (ok && context.mounted) {
                      onSaved?.call();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr(
                              'Transaksi berhasil dicatat',
                              'Transaction saved',
                            ),
                          ),
                        ),
                      );
                    }
                  },
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(tr('Simpan', 'Save')),
                ),
              ] else
                FilledButton(
                  onPressed: () =>
                      showDetectedTxInbox(context, onSaved: onSaved),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(tr('Tinjau', 'Review')),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Opens the full Suggestion Inbox bottom sheet where users can save, edit,
/// or dismiss detected notification transactions.
Future<void> showDetectedTxInbox(
  BuildContext context, {
  VoidCallback? onSaved,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _DetectedTxInboxSheet(onSaved: onSaved),
  );
}

class _DetectedTxInboxSheet extends StatelessWidget {
  final VoidCallback? onSaved;

  const _DetectedTxInboxSheet({this.onSaved});

  Future<void> _editAndSave(
    BuildContext context,
    DetectedTransaction item,
  ) async {
    final amountCtrl = TextEditingController(
      text: item.amount.truncateToDouble() == item.amount
          ? item.amount.toStringAsFixed(0)
          : item.amount.toStringAsFixed(2),
    );
    final categoryCtrl = TextEditingController(
      text: item.suggestedCategory ?? '',
    );
    final descCtrl = TextEditingController(
      text: item.merchant != null && item.merchant!.isNotEmpty
          ? '${item.merchant} (${item.sourceApp})'
          : item.sourceApp,
    );

    final activeGroup = ActiveSpace.instance.groupId.value;
    final accounts = await DBService.instance.getAccounts();
    final scopedAccounts = accounts.where((a) {
      if (activeGroup != null) {
        return a.scope == 'group' && a.groupId == activeGroup;
      }
      return a.scope == 'personal' || a.groupId == null;
    }).toList();

    String? selectedAccountId =
        item.suggestedAccountId != null &&
            scopedAccounts.any((a) => a.id == item.suggestedAccountId)
        ? item.suggestedAccountId
        : null;
    String? selectedPairAccountId =
        item.pairAccountId != null &&
            scopedAccounts.any((a) => a.id == item.pairAccountId)
        ? item.pairAccountId
        : null;

    if (!context.mounted) return;
    ModalRoute<dynamic>? route;
    try {
      final isTransfer = item.type == 'transfer';
      final ok = await showDialog<bool>(
        context: context,
        builder: (dCtx) {
          route ??= ModalRoute.of(dCtx);
          return StatefulBuilder(
            builder: (dCtx, setDialogState) => AlertDialog(
              title: Text(
                isTransfer
                    ? tr(
                        'Konfirmasi Top Up / Transfer',
                        'Confirm Top Up / Transfer',
                      )
                    : tr('Konfirmasi Transaksi', 'Confirm Transaction'),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr('Nominal', 'Amount'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!isTransfer) ...[
                      TextField(
                        controller: categoryCtrl,
                        decoration: InputDecoration(
                          labelText: tr('Kategori', 'Category'),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: descCtrl,
                      decoration: InputDecoration(
                        labelText: tr('Catatan', 'Note'),
                      ),
                    ),
                    if (scopedAccounts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SearchableDropdown<String?>(
                        initialValue: selectedAccountId,
                        decoration: InputDecoration(
                          labelText: isTransfer
                              ? tr('Dari Akun', 'From Account')
                              : tr('Akun', 'Account'),
                        ),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr('Tanpa akun', 'No account')),
                          ),
                          for (final a in scopedAccounts)
                            DropdownMenuItem<String?>(
                              value: a.id,
                              child: Text(a.name),
                            ),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => selectedAccountId = v),
                      ),
                      if (isTransfer) ...[
                        const SizedBox(height: 12),
                        SearchableDropdown<String?>(
                          initialValue: selectedPairAccountId,
                          decoration: InputDecoration(
                            labelText: tr('Ke Akun', 'To Account'),
                          ),
                          items: [
                            DropdownMenuItem<String?>(
                              value: null,
                              child: Text(tr('Tanpa akun', 'No account')),
                            ),
                            for (final a in scopedAccounts)
                              DropdownMenuItem<String?>(
                                value: a.id,
                                child: Text(a.name),
                              ),
                          ],
                          onChanged: (v) =>
                              setDialogState(() => selectedPairAccountId = v),
                        ),
                      ],
                    ],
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
            ),
          );
        },
      );

      if (ok == true) {
        final parsedAmt = parseFlexibleAmount(amountCtrl.text) ?? item.amount;
        final saved = await DetectedTransactionService.instance
            .acceptSuggestion(
              item.id,
              amount: parsedAmt,
              category: categoryCtrl.text.trim().isEmpty
                  ? item.suggestedCategory
                  : categoryCtrl.text.trim(),
              accountId: selectedAccountId,
              pairAccountId: selectedPairAccountId,
              description: descCtrl.text.trim(),
            );
        if (saved && context.mounted) {
          onSaved?.call();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr('Transaksi berhasil dicatat', 'Transaction saved'),
              ),
            ),
          );
        }
      }
    } finally {
      disposeAfterRoute(route, [amountCtrl, categoryCtrl, descCtrl]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final f = context.finance;

    return SafeArea(
      child: ValueListenableBuilder<List<DetectedTransaction>>(
        valueListenable: DetectedTransactionService.instance.pending,
        builder: (context, items, _) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(
                          'Transaksi dari Notifikasi',
                          'Notification Suggestions',
                        ),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (items.isNotEmpty)
                      TextButton(
                        onPressed: () =>
                            DetectedTransactionService.instance.dismissAll(),
                        child: Text(tr('Abaikan semua', 'Dismiss all')),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        tr(
                          'Belum ada saran transaksi baru.',
                          'No pending transaction suggestions.',
                        ),
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.55,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final amountStr = formatCurrency(
                          item.amount,
                          currencyCode: item.currency,
                        );
                        return AppCard(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cs.secondaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      item.sourceApp,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: cs.onSecondaryContainer,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.merchant ??
                                          item.suggestedCategory ??
                                          '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${item.type == 'transfer' ? '⇄ ' : (item.isIncome ? '+' : '-')}$amountStr',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: item.type == 'transfer'
                                          ? cs.primary
                                          : (item.isIncome
                                                ? f.income
                                                : f.expense),
                                    ),
                                  ),
                                ],
                              ),
                              if ((item.rawBody ?? '').trim().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  item.rawBody!.trim(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  TextButton(
                                    onPressed: () => DetectedTransactionService
                                        .instance
                                        .dismissSuggestion(item.id),
                                    child: Text(tr('Abaikan', 'Dismiss')),
                                  ),
                                  const SizedBox(width: 4),
                                  OutlinedButton(
                                    onPressed: () =>
                                        _editAndSave(context, item),
                                    child: Text(tr('Ubah', 'Edit')),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton(
                                    onPressed: () async {
                                      final ok =
                                          await DetectedTransactionService
                                              .instance
                                              .acceptSuggestion(item.id);
                                      if (ok && context.mounted) {
                                        onSaved?.call();
                                      }
                                    },
                                    child: Text(tr('Simpan', 'Save')),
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
          );
        },
      ),
    );
  }
}
