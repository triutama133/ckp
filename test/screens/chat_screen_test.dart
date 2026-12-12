import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/chat_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Future<void> send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).last, text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await settle(tester, rounds: 20);
}

Future<List<TransactionModel>> saved(WidgetTester tester) async =>
    (await tester.runAsync(() => DBService.instance.getRecentTransactions(20)))!;

void main() {
  testWidgets('chat records an expense, an income, and can undo', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);
    expect(tester.takeException(), isNull);
    // A new install greets the user with examples to try.
    expect(find.text('Catat dengan mengetik'), findsOneWidget);

    await send(tester, 'makan siang 25rb');
    expect(find.textContaining('Tercatat'), findsWidgets);
    var txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.first.amount, 25000);
    expect(txs.first.isIncome, isFalse);

    await send(tester, 'gaji bulan ini 7jt');
    txs = await saved(tester);
    expect(txs, hasLength(2));
    expect(txs.where((t) => t.isIncome).single.amount, 7000000);

    // Undo removes the newest entry again.
    await tester.tap(find.text('Urungkan').last);
    await settle(tester, rounds: 10);
    txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.isIncome, isFalse);
    await finishScreenTest(tester);
  });

  testWidgets('chat saves nothing for text without an amount', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);

    final before = (await saved(tester)).length;
    await send(tester, 'halo apa kabar');
    expect((await saved(tester)).length, before);
    expect(find.text('halo apa kabar'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('a suggestion chip sends its text', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);

    final before = (await saved(tester)).length;
    await tester.tap(find.text('📊 Ringkasan bulan ini'));
    await settle(tester, rounds: 20);
    expect(tester.takeException(), isNull);
    // A question is answered, never recorded as a transaction.
    expect((await saved(tester)).length, before);
    await finishScreenTest(tester);
  });
}
