import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_card_codec.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';

TransactionModel _tx([String id = 't1']) => TransactionModel(
  id: id,
  amount: 75000,
  currency: 'IDR',
  category: 'Belanja',
  description: 'beli susu',
  date: DateTime(2026, 11, 7),
  createdAt: DateTime(2026, 11, 7, 17, 26),
  isIncome: false,
  type: 'expense',
  scope: 'group',
  groupId: 'g1',
);

void main() {
  // The card prints older dates in Indonesian, so the test must not depend on
  // today's date being close to the fixed one below.
  setUpAll(() => initializeDateFormatting('id'));

  test('saved card keeps its transaction and footer', () {
    final json = encodeCard(SavedCardData(tx: _tx(), footer: 'Bulan ini'));
    final back = decodeCard(json) as SavedCardData;
    expect(back.tx.amount, 75000);
    expect(back.tx.category, 'Belanja');
    expect(back.tx.date, DateTime(2026, 11, 7));
    expect(back.footer, 'Bulan ini');
  });

  test('summary, savings and delete cards round trip', () {
    final summary =
        decodeCard(
              encodeCard(
                SummaryCardData(
                  periodLabel: 'November 2026',
                  income: 7000000,
                  expense: 607000,
                  saving: 0,
                  investment: 0,
                  balance: 6393000,
                  count: 12,
                ),
              ),
            )
            as SummaryCardData;
    expect(summary.periodLabel, 'November 2026');
    expect(summary.balance, 6393000);
    expect(summary.count, 12);

    final savings =
        decodeCard(
              encodeCard(
                SavingsCardData(
                  rows: const [
                    SavingsRow(
                      category: 'Dana darurat',
                      net: 400,
                      deposits: 500,
                      withdrawals: 100,
                      count: 3,
                    ),
                  ],
                ),
              ),
            )
            as SavingsCardData;
    expect(savings.rows.single.category, 'Dana darurat');
    expect(savings.rows.single.withdrawals, 100);

    final del =
        decodeCard(encodeCard(DeleteCardData(txs: [_tx('a'), _tx('b')])))
            as DeleteCardData;
    expect(del.txs.map((t) => t.id), ['a', 'b']);
  });

  test('a long table is cut and says how many rows are hidden', () {
    final list =
        decodeCard(
              encodeCard(
                TxListCardData(
                  title: 'Transaksi',
                  txs: [for (var i = 0; i < 20; i++) _tx('t$i')],
                  onTap: (_) {},
                ),
              ),
            )
            as TxListCardData;
    expect(list.txs.length, 15);
    expect(list.hiddenCount, 5);
  });

  test('interactive and broken cards are not stored', () {
    expect(encodeCard(null), isNull);
    expect(
      encodeCard(BatchCardData(items: [], onEdit: (_) {}, onRemove: (_) {})),
      isNull,
    );
    expect(decodeCard(null), isNull);
    expect(decodeCard('not json'), isNull);
    expect(decodeCard('{"t":"unknown"}'), isNull);
  });

  testWidgets('a decoded saved card shows the amount and category', (
    tester,
  ) async {
    final card = decodeCard(encodeCard(SavedCardData(tx: _tx())))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: ChatCardView(card)),
      ),
    );
    expect(find.textContaining('Tercatat'), findsOneWidget);
    expect(find.textContaining('75.000'), findsOneWidget);
    expect(find.text('Belanja'), findsOneWidget);
  });
}
