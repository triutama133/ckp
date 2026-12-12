import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_replies.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

void main() {
  testWidgets(
    'all CoinVloIconKind variants render cleanly in light and dark mode',
    (tester) async {
      expect(CoinVloIconKind.values.length, greaterThanOrEqualTo(41));
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        for (final selected in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      Wrap(
                        children: [
                          for (final kind in CoinVloIconKind.values)
                            CoinVloIcon(kind, size: 28, selected: selected),
                          const CoinVloBadge(
                            CoinVloIconKind.gold,
                            color: Color(0xFFB45309),
                          ),
                        ],
                      ),
                      QuickReplyBar(
                        replies: [
                          QuickReply(
                            'Export',
                            customIcon: CoinVloIconKind.pdf,
                            primary: true,
                            onTap: () {},
                          ),
                          QuickReply(
                            'Undo',
                            customIcon: CoinVloIconKind.undo,
                            destructive: true,
                            onTap: () {},
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(
            find.byType(CoinVloIcon),
            findsNWidgets(CoinVloIconKind.values.length + 3),
          );
        }
      }
    },
  );

  test('coinVloIconForTxType maps every transaction type cleanly', () {
    expect(
      coinVloIconForTxType('income', isIncome: true),
      CoinVloIconKind.income,
    );
    expect(coinVloIconForTxType('expense'), CoinVloIconKind.expense);
    expect(coinVloIconForTxType('saving'), CoinVloIconKind.saving);
    expect(coinVloIconForTxType('saving_out'), CoinVloIconKind.saving);
    expect(coinVloIconForTxType('investment'), CoinVloIconKind.investment);
    expect(coinVloIconForTxType('transfer_out'), CoinVloIconKind.transfer);
    expect(coinVloIconForTxType('gold_buy'), CoinVloIconKind.gold);
  });
}
