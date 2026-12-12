import 'package:catatan_keuangan_pintar/models/group.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_space_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Group group(String id, String name) =>
    Group(id: id, name: name, createdAt: DateTime(2026), createdBy: 'u1');

void main() {
  String? picked = 'unset';
  var caughtUp = false;

  Future<void> show(
    WidgetTester t, {
    String? selected,
    List<Group>? groups,
  }) async {
    picked = 'unset';
    caughtUp = false;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatSpaceBar(
            groups: groups ?? [group('g1', 'Keluarga'), group('g2', 'Kantor')],
            selectedGroupId: selected,
            onGroupsChanged: (_) {},
            onSelect: (id, {bool catchUp = false}) async {
              picked = id;
              caughtUp = catchUp;
            },
          ),
        ),
      ),
    );
  }

  testWidgets('shows Pribadi, each Group and the Group button', (t) async {
    await show(t);
    expect(find.text('Pribadi'), findsOneWidget);
    expect(find.text('Keluarga'), findsOneWidget);
    expect(find.text('Kantor'), findsOneWidget);
    expect(find.text('Grup'), findsOneWidget);
  });

  testWidgets('the selected space is the highlighted chip', (t) async {
    await show(t, selected: 'g2');
    ChoiceChip chip(String label) =>
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));
    expect(chip('Kantor').selected, isTrue);
    expect(chip('Keluarga').selected, isFalse);
    expect(chip('Pribadi').selected, isFalse);
  });

  testWidgets('tapping a Group switches to it and catches up on messages', (
    t,
  ) async {
    await show(t);
    await t.tap(find.text('Keluarga'));
    await t.pump();
    expect(picked, 'g1');
    expect(caughtUp, isTrue);
  });

  testWidgets('tapping Personal switches to Personal', (t) async {
    await show(t, selected: 'g1');
    await t.tap(find.text('Pribadi'));
    await t.pump();
    expect(picked, isNull);
  });

  testWidgets('long-pressing a Group offers rename, manage and delete', (
    t,
  ) async {
    await show(t);
    await t.longPress(find.text('Keluarga'));
    await t.pumpAndSettle();
    expect(find.text('Ubah nama grup'), findsOneWidget);
    expect(find.text('Kelola anggota'), findsOneWidget);
    expect(find.text('Hapus grup'), findsOneWidget);
  });
}
