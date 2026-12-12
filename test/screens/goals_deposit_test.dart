import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

// One test on purpose: opening the Goals screen a second time in the same
// test process shows an empty list, so the whole deposit story runs in one
// session.
void main() {
  testWidgets('depositing into a goal: checks, warning, then the transfer', (
    tester,
  ) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
    tallScreen(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertAccount(
        Account(
          id: 'bri',
          name: 'BRI',
          type: 'bank',
          balance: 1000000,
          openingBalance: 1000000,
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertGoal(
        Goal(
          id: 'haji',
          name: 'Haji',
          targetAmount: 5000000,
          createdAt: DateTime(2026),
        ),
      );
    });
    await tester.pumpWidget(const MaterialApp(home: GoalsScreen()));
    await settle(tester, rounds: 10);
    // The starter Emergency Fund is listed first; Haji is the last card.
    await tester.tap(find.text('Setor').last);
    await settle(tester, rounds: 10);
    expect(find.text('Setor ke Haji'), findsOneWidget);

    // 1. Nothing typed: refused, and the dialog stays open.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Setor'));
    await settle(tester, rounds: 5);
    expect(find.text('Jumlah harus lebih dari 0!'), findsOneWidget);
    expect(find.text('Setor ke Haji'), findsOneWidget);
    var goal = await tester.runAsync(() => DBService.instance.getGoal('haji'));
    expect(goal!.currentAmount, 0);

    // 2. More than the account holds: a warning appears.
    await tester.enterText(find.byType(TextField).first, '2000000');
    await tester.pump();
    expect(find.text('Saldo BRI hanya Rp 1.000.000.'), findsOneWidget);

    // 3. A fair amount moves from the account into the goal.
    await tester.enterText(find.byType(TextField).first, '300000');
    await tester.pump();
    expect(find.text('Saldo BRI hanya Rp 1.000.000.'), findsNothing);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Setor'));
    await settle(tester, rounds: 15);

    goal = await tester.runAsync(() => DBService.instance.getGoal('haji'));
    expect(goal!.currentAmount, 300000);
    final accts = await tester.runAsync(() => DBService.instance.getAccounts());
    expect(accts!.firstWhere((a) => a.id == 'bri').balance, 700000);
    expect(find.textContaining('Setoran berhasil dicatat'), findsOneWidget);
    expect(find.text('6%'), findsOneWidget);
    await finishScreenTest(tester);
  });
}
