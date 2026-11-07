import 'dart:convert';

import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';

/// Turns a card into JSON text and back, so a reply keeps its card after a
/// restart and arrives intact on the other group members' phones.
///
/// Only read-only cards are encoded. A batch card (edit and remove buttons)
/// returns null and stays in memory on the phone that created it. A table
/// that comes back from [decodeCard] has rows that do nothing when tapped.
const _maxRows = 15;

String? encodeCard(ChatCardData? card) {
  final map = switch (card) {
    SavedCardData d => {'t': 'saved', 'tx': d.tx.toMap(), 'footer': d.footer},
    SummaryCardData d => {
      't': 'summary',
      'period': d.periodLabel,
      'income': d.income,
      'expense': d.expense,
      'saving': d.saving,
      'investment': d.investment,
      'balance': d.balance,
      'count': d.count,
    },
    TxListCardData d => {
      't': 'list',
      'title': d.title,
      'txs': [for (final t in d.txs.take(_maxRows)) t.toMap()],
      'hidden': d.hiddenCount + (d.txs.length - _maxRows).clamp(0, 1 << 30),
    },
    DeleteCardData d => {
      't': 'delete',
      'txs': [for (final t in d.txs.take(_maxRows)) t.toMap()],
    },
    SavingsCardData d => {
      't': 'savings',
      'rows': [
        for (final r in d.rows)
          {
            'category': r.category,
            'net': r.net,
            'deposits': r.deposits,
            'withdrawals': r.withdrawals,
            'count': r.count,
          },
      ],
    },
    _ => null,
  };
  return map == null ? null : jsonEncode(map);
}

ChatCardData? decodeCard(String? json) {
  if (json == null || json.isEmpty) return null;
  try {
    final m = jsonDecode(json) as Map<String, dynamic>;
    TransactionModel tx(Object? o) =>
        TransactionModel.fromMap(Map<String, Object?>.from(o as Map));
    double num_(String k) => (m[k] as num?)?.toDouble() ?? 0;

    return switch (m['t']) {
      'saved' => SavedCardData(tx: tx(m['tx']), footer: '${m['footer'] ?? ''}'),
      'summary' => SummaryCardData(
        periodLabel: '${m['period'] ?? ''}',
        income: num_('income'),
        expense: num_('expense'),
        saving: num_('saving'),
        investment: num_('investment'),
        balance: num_('balance'),
        count: (m['count'] as num?)?.toInt() ?? 0,
      ),
      'list' => TxListCardData(
        title: '${m['title'] ?? ''}',
        txs: [for (final o in (m['txs'] as List)) tx(o)],
        hiddenCount: (m['hidden'] as num?)?.toInt() ?? 0,
        onTap: (_) {},
      ),
      'delete' => DeleteCardData(
        txs: [for (final o in (m['txs'] as List)) tx(o)],
      ),
      'savings' => SavingsCardData(
        rows: [
          for (final o in (m['rows'] as List))
            SavingsRow(
              category: '${(o as Map)['category']}',
              net: (o['net'] as num).toDouble(),
              deposits: (o['deposits'] as num).toDouble(),
              withdrawals: (o['withdrawals'] as num).toDouble(),
              count: (o['count'] as num).toInt(),
            ),
        ],
      ),
      _ => null,
    };
  } catch (_) {
    return null;
  }
}
