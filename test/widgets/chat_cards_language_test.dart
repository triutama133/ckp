import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';

TransactionModel _tx() => TransactionModel(
  id: 't',
  amount: 25000,
  currency: 'IDR',
  category: null,
  description: null,
  date: DateTime.now(),
  createdAt: DateTime.now(),
  isIncome: false,
  type: 'expense',
);

Future<void> _show(WidgetTester tester, ChatCardData card) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: ChatCardView(card))),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
    await initializeDateFormatting('id');
    await initializeDateFormatting('en');
  });

  tearDown(() async => LocaleService.instance.set(AppLanguage.id));

  final summary = SummaryCardData(
    periodLabel: '',
    income: 1,
    expense: 2,
    saving: 3,
    investment: 4,
    balance: 5,
    count: 6,
  );

  testWidgets('cards speak English when the app is in English', (tester) async {
    await LocaleService.instance.set(AppLanguage.en);
    await _show(tester, summary);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Net balance'), findsOneWidget);
    expect(find.text('Pemasukan'), findsNothing);
    expect(find.text('Saldo bersih'), findsNothing);

    await _show(tester, SavedCardData(tx: _tx()));
    expect(find.textContaining('Saved'), findsWidgets);
    expect(find.text('No category'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('Tercatat'), findsNothing);
  });

  testWidgets('English says "1 transaction", not "1 transactions"', (
    tester,
  ) async {
    await LocaleService.instance.set(AppLanguage.en);
    await _show(tester, DeleteCardData(txs: [_tx()]));
    expect(find.text('Delete 1 transaction?'), findsOneWidget);
    await _show(tester, DeleteCardData(txs: [_tx(), _tx()]));
    expect(find.text('Delete 2 transactions?'), findsOneWidget);
  });

  testWidgets('cards speak Indonesian when the app is in Indonesian', (
    tester,
  ) async {
    await LocaleService.instance.set(AppLanguage.id);
    await _show(tester, summary);
    expect(find.text('Pemasukan'), findsOneWidget);
    expect(find.text('Saldo bersih'), findsOneWidget);
    await _show(tester, SavedCardData(tx: _tx()));
    expect(find.text('Tanpa kategori'), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
  });
}
