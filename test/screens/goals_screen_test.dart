import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

void main() {
  testWidgets('shows saved goals and creates a new one', (tester) async {
    await prepareScreenTest(tester);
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

    expect(find.text('Haji'), findsOneWidget);
    // A starter "Emergency Fund" goal is added when there is none.
    expect(find.text('Dana Darurat'), findsOneWidget);

    await tester.tap(find.text('Buat Target'));
    await settle(tester, rounds: 10);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Motor');
    await tester.enterText(fields.at(2), '20000000');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    await settle(tester);

    final all = await tester.runAsync(() => DBService.instance.getGoals());
    final motor = all!.where((g) => g.name == 'Motor');
    expect(motor, hasLength(1));
    expect(motor.first.targetAmount, 20000000);
    expect(find.text('Motor'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('refuses a goal without a name or target', (tester) async {
    await prepareScreenTest(tester);
    await tester.pumpWidget(const MaterialApp(home: GoalsScreen()));
    await settle(tester);

    await tester.tap(find.text('Buat Target'));
    await settle(tester, rounds: 10);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    await settle(tester, rounds: 5);

    expect(find.text('Nama dan target harus diisi!'), findsOneWidget);
    final all = await tester.runAsync(() => DBService.instance.getGoals());
    expect(all!.where((g) => g.name.isEmpty), isEmpty);
    await finishScreenTest(tester);
  });
}
