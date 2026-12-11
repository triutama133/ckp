import 'package:catatan_keuangan_pintar/widgets/emoji_icon_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(String selected, ValueChanged<String> onChanged) => MaterialApp(
    home: Scaffold(
      body: EmojiIconGrid(
        presets: const ['🏦', '💳'],
        selected: selected,
        onChanged: onChanged,
      ),
    ),
  );

  test('firstEmoji keeps a whole emoji and ignores blanks', () {
    expect(firstEmoji('  '), isNull);
    expect(firstEmoji('🐶 dog'), '🐶');
    expect(firstEmoji('👨‍👩‍👧‍👦x'), '👨‍👩‍👧‍👦');
  });

  testWidgets('plus opens the picker and a tapped emoji is chosen', (t) async {
    String? got;
    await t.pumpWidget(host('🏦', (e) => got = e));
    await t.tap(find.byIcon(Icons.add_rounded));
    await t.pumpAndSettle();
    await t.tap(find.text('💰').first);
    await t.pumpAndSettle();
    expect(got, '💰');
  });

  testWidgets('typed emoji is used; custom pick shows as selected tile', (
    t,
  ) async {
    String? got;
    await t.pumpWidget(host('🏦', (e) => got = e));
    await t.tap(find.byIcon(Icons.add_rounded));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '🐢 abc');
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, '🐢'));
    await t.pumpAndSettle();
    expect(got, '🐢');

    await t.pumpWidget(host('🐢', (_) {}));
    expect(find.text('🐢'), findsOneWidget);
  });
}
