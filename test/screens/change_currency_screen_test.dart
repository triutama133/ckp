import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/change_currency_screen.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import '../helpers/screen_harness.dart';

void main() {
  Future<void> open(WidgetTester tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      await FxService.instance.load();
      await DBService.instance.insertAccount(
        Account(
          id: 'bri',
          name: 'BRI',
          type: 'bank',
          balance: 1640000,
          openingBalance: 1640000,
          createdAt: DateTime(2026),
        ),
      );
    });
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => const ChangeCurrencyScreen(to: 'USD'),
                    ),
                  ),
              child: Text('buka'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('buka'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    addTearDown(() => result);
  }

  testWidgets('asks the rate and previews the balance', (tester) async {
    await open(tester);
    expect(find.text('1 USD ='), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('rate-field')))
          .controller!
          .text,
      '16400',
    );
    final line = tester.widget<Text>(
      find.byKey(const ValueKey('balance-line')),
    );
    expect(line.data, contains('Rp 1.640.000'));
    expect(line.data, contains(r'$100'));
    await finishScreenTest(tester);
  });

  testWidgets('a different rate changes the preview', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const ValueKey('rate-field')), '16000');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    final line = tester.widget<Text>(
      find.byKey(const ValueKey('balance-line')),
    );
    expect(line.data, contains(r'$102.5'));
    await finishScreenTest(tester);
  });

  testWidgets('an invalid rate disables the button', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const ValueKey('rate-field')), '0');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('convert-button')))
          .onPressed,
      isNull,
    );
    await finishScreenTest(tester);
  });

  testWidgets('converting changes the data, the currency and the saved rate', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('convert-button')));
    // Real file and database work: alternate real time with frames until the
    // screen has closed.
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.byKey(const ValueKey('convert-button')).evaluate().isEmpty)
        break;
    }
    expect(find.byKey(const ValueKey('convert-button')), findsNothing);
    expect(CurrencyService.instance.code, 'USD');
    final accs = await tester.runAsync(() => DBService.instance.getAccounts());
    expect(accs!.firstWhere((a) => a.id == 'bri').balance, 100);
    expect(FxService.instance.convert(1, 'USD', 'IDR')!.toAmount, 16400);
    await tester.runAsync(() => CurrencyService.instance.setCurrency('IDR'));
    await finishScreenTest(tester);
  });

  testWidgets('"only change the symbol" leaves the numbers alone', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.textContaining('Ganti tampilan saja'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ganti tampilan'));
    await tester.pumpAndSettle();
    expect(CurrencyService.instance.code, 'USD');
    final accs = await tester.runAsync(() => DBService.instance.getAccounts());
    expect(accs!.firstWhere((a) => a.id == 'bri').balance, 1640000);
    await tester.runAsync(() => CurrencyService.instance.setCurrency('IDR'));
    await finishScreenTest(tester);
  });
}
