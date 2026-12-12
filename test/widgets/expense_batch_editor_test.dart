import 'package:catatan_keuangan_pintar/widgets/manual_entry_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<BatchItemDraft>? latest;
  var single = 0;
  late TextEditingController ctrl;

  Future<void> show(WidgetTester t, List<BatchItemDraft> items) async {
    latest = null;
    single = 0;
    ctrl = TextEditingController();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExpenseBatchEditor(
              items: items,
              onChanged: (n) => latest = n,
              quickInputController: ctrl,
              categories: const [],
              accounts: const [],
              decimalDigits: 0,
              onSingleItem: () => single++,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('shows one card per item with its subtotal', (t) async {
    await show(t, [
      const BatchItemDraft(
        localId: 'a',
        description: 'bakso',
        amountText: '15000',
      ),
      const BatchItemDraft(
        localId: 'b',
        description: 'kopi',
        amountText: '2000',
      ),
    ]);
    expect(find.text('Item 1'), findsOneWidget);
    expect(find.text('Item 2'), findsOneWidget);
    expect(find.textContaining('Subtotal item'), findsNWidgets(2));
  });

  testWidgets('"Tambah Item" adds an empty item', (t) async {
    await show(t, [const BatchItemDraft(localId: 'a')]);
    await t.ensureVisible(find.text('Tambah Item'));
    await t.tap(find.text('Tambah Item'));
    expect(latest, hasLength(2));
  });

  testWidgets('removing an item is offered only when there is more than one', (
    t,
  ) async {
    await show(t, [const BatchItemDraft(localId: 'a')]);
    expect(find.byTooltip('Hapus item'), findsNothing);

    await show(t, [
      const BatchItemDraft(localId: 'a'),
      const BatchItemDraft(localId: 'b'),
    ]);
    await t.tap(find.byTooltip('Hapus item').first);
    expect(latest!.map((e) => e.localId), ['b']);
  });

  testWidgets(
    'pasting "bakso 15rb, kopi 2k" and tapping Parse cepat fills the rows',
    (t) async {
      await show(t, [const BatchItemDraft(localId: 'a')]);
      await t.enterText(find.byType(TextField).first, 'bakso 15rb, kopi 2k');
      await t.ensureVisible(find.text('Parse cepat'));
      await t.tap(find.text('Parse cepat'));
      expect(latest!.map((e) => e.amountText), ['15000', '2000']);
      expect(ctrl.text, isEmpty);
    },
  );

  testWidgets('an unreadable paste says so and changes nothing', (t) async {
    await show(t, [const BatchItemDraft(localId: 'a')]);
    await t.enterText(find.byType(TextField).first, 'halo');
    await t.ensureVisible(find.text('Parse cepat'));
    await t.tap(find.text('Parse cepat'));
    await t.pump();
    expect(latest, isNull);
    expect(find.textContaining('Format belum terbaca'), findsOneWidget);
  });

  testWidgets('"Satu item saja" switches back to a single item', (t) async {
    await show(t, [const BatchItemDraft(localId: 'a')]);
    await t.tap(find.text('Satu item saja'));
    expect(single, 1);
  });
}
