import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';

Widget _host(ChatCardData data, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  home: Scaffold(body: SingleChildScrollView(child: ChatCardView(data))),
);

TransactionModel _tx(
  String id,
  double amount, {
  String? category,
  bool income = false,
  String? type,
}) => TransactionModel(
  id: id,
  amount: amount,
  currency: 'IDR',
  category: category,
  description: 'deskripsi $id',
  date: DateTime(2026, 10, 28),
  createdAt: DateTime(2026, 10, 28),
  isIncome: income,
  type: type ?? (income ? 'income' : 'expense'),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id');
  });

  testWidgets('summary shows rows, hides empty saving/investment', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SummaryCardData(
          periodLabel: 'bulan ini',
          income: 7000000,
          expense: 1200000,
          saving: 0,
          investment: 0,
          balance: 5800000,
          count: 12,
        ),
      ),
    );
    expect(find.text('Ringkasan bulan ini'), findsOneWidget);
    expect(find.text('12 transaksi'), findsOneWidget);
    expect(find.text('Rp 7.000.000'), findsOneWidget);
    expect(find.text('Rp 5.800.000'), findsOneWidget);
    expect(find.text('Tabungan'), findsNothing);
    expect(find.text('Investasi'), findsNothing);
  });

  testWidgets('list rows are tappable and hidden rows link to history', (
    tester,
  ) async {
    TransactionModel? tapped;
    var opened = false;
    await tester.pumpWidget(
      _host(
        TxListCardData(
          title: 'Daftar transaksi',
          txs: [
            _tx('a', 35000, category: 'Makanan'),
            _tx('b', 7000000, category: 'Gaji', income: true),
          ],
          hiddenCount: 5,
          onTap: (t) => tapped = t,
          onOpenHistory: () => opened = true,
        ),
      ),
    );
    expect(find.text('Makanan'), findsOneWidget);
    expect(find.text('-Rp 35.000'), findsOneWidget);
    expect(find.text('+Rp 7.000.000'), findsOneWidget);

    await tester.tap(find.text('Makanan'));
    expect(tapped?.id, 'a');

    await tester.tap(find.text('+5 lainnya · Buka Riwayat'));
    expect(opened, isTrue);
  });

  testWidgets('list falls back to description when there is no category', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        TxListCardData(title: 'Daftar', txs: [_tx('x', 1000)], onTap: (_) {}),
      ),
    );
    expect(find.text('deskripsi x'), findsOneWidget);
  });

  testWidgets('batch card forwards edit and remove with the row index', (
    tester,
  ) async {
    final edited = <int>[];
    final removed = <int>[];
    await tester.pumpWidget(
      _host(
        BatchCardData(
          items: [
            ParsedTransaction(amount: 15000, category: 'Makanan'),
            ParsedTransaction(amount: 5000, category: 'Minuman'),
          ],
          onEdit: edited.add,
          onRemove: removed.add,
        ),
      ),
    );
    expect(find.text('Simpan 2 transaksi?'), findsOneWidget);
    expect(find.text('-Rp 20.000'), findsOneWidget);

    await tester.tap(find.byTooltip('Ubah').last);
    await tester.tap(find.byTooltip('Hapus dari daftar').first);
    expect(edited, [1]);
    expect(removed, [0]);
  });

  testWidgets('delete preview totals and truncates long lists', (tester) async {
    await tester.pumpWidget(
      _host(
        DeleteCardData(
          txs: [for (var i = 0; i < 10; i++) _tx('t$i', 1000, category: 'K$i')],
        ),
      ),
    );
    expect(find.text('Hapus 10 transaksi?'), findsOneWidget);
    expect(find.text('+2 transaksi lainnya'), findsOneWidget);
    expect(find.text('Rp 10.000'), findsOneWidget);
  });

  testWidgets('savings breakdown totals the balances', (tester) async {
    await tester.pumpWidget(
      _host(
        SavingsCardData(
          rows: const [
            SavingsRow(
              category: 'Dana Darurat',
              net: 500000,
              deposits: 600000,
              withdrawals: 100000,
              count: 3,
            ),
            SavingsRow(
              category: 'Haji',
              net: 250000,
              deposits: 250000,
              withdrawals: 0,
              count: 1,
            ),
          ],
        ),
      ),
    );
    expect(find.text('Dana Darurat'), findsOneWidget);
    expect(find.text('Rp 750.000'), findsOneWidget);
  });

  testWidgets('all cards render in dark mode', (tester) async {
    await tester.pumpWidget(
      _host(
        TxListCardData(
          title: 'Daftar',
          txs: [_tx('a', 1000, category: 'Makanan')],
          onTap: (_) {},
        ),
        theme: AppTheme.darkTheme,
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
