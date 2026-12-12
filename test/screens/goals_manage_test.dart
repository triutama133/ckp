import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Future<void> open(WidgetTester tester) async {
  await prepareScreenTest(tester);
  tallScreen(tester);
  await tester.runAsync(() async {
    await DBService.instance.insertGoal(
      Goal(
        id: 'haji',
        name: 'Haji',
        targetAmount: 50000000,
        currentAmount: 10000000,
        createdAt: DateTime(2026),
      ),
    );
  });
  await tester.pumpWidget(const MaterialApp(home: GoalsScreen()));
  await settle(tester);
}

Future<void> holdGoal(WidgetTester tester) async {
  await tester.longPress(find.text('Haji'));
  await settle(tester, rounds: 6);
}

Future<Goal?> goal(WidgetTester tester) async =>
    await tester.runAsync<Goal?>(() => DBService.instance.getGoal('haji'));

void main() {
  testWidgets('holding a goal offers edit and delete', (tester) async {
    await open(tester);
    await holdGoal(tester);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Hapus'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('deleting asks first and then removes the goal', (tester) async {
    await open(tester);
    await holdGoal(tester);
    await tester.tap(find.text('Hapus'));
    await settle(tester, rounds: 6);
    expect(find.text('Hapus target?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
    await settle(tester, rounds: 12);
    expect(find.text('Target berhasil dihapus'), findsOneWidget);
    expect(find.text('Haji'), findsNothing);
    final left = await tester.runAsync(
      () => DBService.instance.getGoals(activeOnly: false),
    );
    expect(left!.where((g) => g.id == 'haji'), isEmpty);
    // A deleted goal can no longer be fetched by id either.
    expect(await goal(tester), isNull);
    await finishScreenTest(tester);
  });

  testWidgets('cancelling the delete keeps the goal', (tester) async {
    await open(tester);
    await holdGoal(tester);
    await tester.tap(find.text('Hapus'));
    await settle(tester, rounds: 6);
    await tester.tap(find.widgetWithText(TextButton, 'Batal'));
    await settle(tester, rounds: 8);
    expect(find.text('Haji'), findsOneWidget);
    expect(await goal(tester), isNotNull);
    await finishScreenTest(tester);
  });

  testWidgets('editing changes the name and the target', (tester) async {
    await open(tester);
    await holdGoal(tester);
    await tester.tap(find.text('Edit'));
    await settle(tester, rounds: 10);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Haji Plus');
    await tester.enterText(fields.at(2), '60000000');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    await settle(tester, rounds: 12);
    final g = (await goal(tester))!;
    expect(g.name, 'Haji Plus');
    expect(g.targetAmount, 60000000);
    // What was already saved is kept.
    expect(g.currentAmount, 10000000);
    expect(find.text('Haji Plus'), findsOneWidget);
    await finishScreenTest(tester);
  });
}
