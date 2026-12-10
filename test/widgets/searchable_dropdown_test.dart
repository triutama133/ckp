import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';

Widget host(
  List<String> names,
  ValueChanged<String?> onChanged, {
  String? value,
}) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: StatefulBuilder(
          builder: (context, setState) => SearchableDropdown<String>(
            value: value,
            decoration: const InputDecoration(labelText: 'Akun'),
            items: [
              for (final n in names) DropdownMenuItem(value: n, child: Text(n)),
            ],
            onChanged: (v) {
              onChanged(v);
              setState(() => value = v);
            },
          ),
        ),
      ),
    ),
  );
}

void main() {
  const many = ['BCA', 'BRI', 'Mandiri', 'GoPay', 'OVO', 'DANA', 'Kas'];

  testWidgets('long lists get a search box that filters and selects', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(host(many, (v) => picked = v));
    await tester.tap(find.text('Akun'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Mandiri'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'go');
    await tester.pumpAndSettle();
    expect(find.text('GoPay'), findsOneWidget);
    expect(find.text('Mandiri'), findsNothing);

    await tester.tap(find.text('GoPay'));
    await tester.pumpAndSettle();
    expect(picked, 'GoPay');
    // The closed field now shows the choice.
    expect(find.text('GoPay'), findsOneWidget);
  });

  testWidgets('shows a friendly empty state when nothing matches', (
    tester,
  ) async {
    await tester.pumpWidget(host(many, (_) {}));
    await tester.tap(find.text('Akun'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Tidak ditemukan'), findsOneWidget);
  });

  testWidgets('short lists skip the search box', (tester) async {
    String? picked;
    await tester.pumpWidget(host(['A', 'B', 'C'], (v) => picked = v));
    await tester.tap(find.text('Akun'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(picked, 'B');
  });

  testWidgets('dismissing the sheet changes nothing', (tester) async {
    String? picked;
    await tester.pumpWidget(host(many, (v) => picked = v, value: 'BCA'));
    await tester.tap(find.text('BCA'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // barrier
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.text('BCA'), findsOneWidget);
  });
}
