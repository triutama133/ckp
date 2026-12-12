import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/widgets/edit_parsed_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseDayMonthYear', () {
    test('reads day/month/year', () {
      expect(parseDayMonthYear('05/12/2026'), DateTime(2026, 12, 5));
      expect(parseDayMonthYear(' 1/2/2025 '), DateTime(2025, 2, 1));
    });
    test('blank or not a date gives null', () {
      expect(parseDayMonthYear(''), isNull);
      expect(parseDayMonthYear('kemarin'), isNull);
      expect(parseDayMonthYear('05/12'), isNull);
      expect(parseDayMonthYear('0/12/2026'), isNull);
    });
    test('a bad year falls back to this year', () {
      expect(parseDayMonthYear('05/12/xx')!.year, DateTime.now().year);
    });
  });

  group('the dialog', () {
    ParsedTransaction? result;
    var done = false;

    Future<void> open(WidgetTester t, ParsedTransaction p) async {
      result = null;
      done = false;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showEditParsedTransactionDialog(context, p);
                  done = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    testWidgets('starts with what was understood', (t) async {
      await open(
        t,
        ParsedTransaction(
          amount: 18000,
          category: 'Makan',
          date: DateTime(2026, 12, 5),
        ),
      );
      expect(find.text('18000'), findsOneWidget);
      expect(find.text('Makan'), findsOneWidget);
      expect(find.text('05/12/2026'), findsOneWidget);
    });

    testWidgets('Save returns the edited amount and category', (t) async {
      await open(t, ParsedTransaction(amount: 18000, category: 'Makan'));
      await t.enterText(find.widgetWithText(TextField, '18000'), '25000');
      await t.enterText(find.widgetWithText(TextField, 'Makan'), 'Kopi');
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(done, isTrue);
      expect(result!.amount, 25000);
      expect(result!.category, 'Kopi');
    });

    testWidgets('Cancel returns null', (t) async {
      await open(t, ParsedTransaction(amount: 18000));
      await t.tap(find.text('Batal'));
      await t.pumpAndSettle();
      expect(done, isTrue);
      expect(result, isNull);
    });

    testWidgets('an unreadable amount keeps the old one', (t) async {
      await open(t, ParsedTransaction(amount: 18000));
      await t.enterText(find.widgetWithText(TextField, '18000'), 'abc');
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(result!.amount, 18000);
    });
  });
}
