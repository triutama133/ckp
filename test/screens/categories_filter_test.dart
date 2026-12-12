import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/categories_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Finder inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Future<void> open(WidgetTester tester) async {
  await prepareScreenTest(tester);
  tallScreen(tester);
  await tester.runAsync(() async {
    await DBService.instance.insertGroup(
      Group(
        id: 'g1',
        name: 'Keluarga',
        createdAt: DateTime(2026),
        createdBy: 'local_user',
      ),
    );
    await DBService.instance.insertGroupMember(
      GroupMember(
        id: 'm1',
        groupId: 'g1',
        userId: 'local_user',
        role: 'owner',
        status: 'accepted',
        joinedAt: DateTime(2026),
      ),
    );
    await DBService.instance.insertCategory(
      Category(
        id: 'p1',
        name: 'Warteg Pribadi',
        type: 'expense',
        createdAt: DateTime(2026),
      ),
    );
  });
  await tester.pumpWidget(const MaterialApp(home: CategoriesScreen()));
  await settle(tester);
}

void main() {
  testWidgets('the filter lists All, Personal and each Group', (tester) async {
    await open(tester);
    expect(find.text('Semua kategori'), findsWidgets);
    await tester.tap(find.text('Semua kategori').first);
    await settle(tester, rounds: 6);
    expect(find.text('Personal saja'), findsOneWidget);
    expect(inSheet('Keluarga'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('choosing "Personal saja" keeps the personal categories', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Semua kategori').first);
    await settle(tester, rounds: 6);
    await tester.tap(find.text('Personal saja'));
    await settle(tester, rounds: 10);
    expect(find.text('Personal saja'), findsWidgets);
    expect(find.text('Warteg Pribadi'), findsOneWidget);
    // Auto-generate is only for a Group.
    expect(
      find.byTooltip('Generate kategori otomatis untuk grup ini'),
      findsNothing,
    );
    await finishScreenTest(tester);
  });

  testWidgets('choosing a Group allows auto-generating its categories', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Semua kategori').first);
    await settle(tester, rounds: 6);
    await tester.tap(inSheet('Keluarga'));
    await settle(tester, rounds: 10);
    expect(find.text('Keluarga'), findsWidgets);

    await tester.tap(
      find.byTooltip('Generate kategori otomatis untuk grup ini'),
    );
    await settle(tester, rounds: 40);
    final cats = await tester.runAsync(
      () => DBService.instance.getCategories(groupId: 'g1'),
    );
    expect(cats, isNotEmpty);
    await finishScreenTest(tester);
  });
}
