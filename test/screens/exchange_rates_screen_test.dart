import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/screens/exchange_rates_screen.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
  });

  Future<FxService> open(WidgetTester tester, {http.Client? client}) async {
    final fx = FxService(client: client);
    await tester.pumpWidget(
      MaterialApp(home: ExchangeRatesScreen(service: fx)),
    );
    await tester.pump();
    return fx;
  }

  testWidgets('lists every other currency against the main one', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('1 USD = Rp 16.400'), findsOneWidget);
    expect(find.byKey(const ValueKey('rate-IDR')), findsNothing);
    expect(find.byKey(const ValueKey('rate-EUR')), findsOneWidget);
    expect(find.textContaining('Perkiraan awal'), findsWidgets);
  });

  testWidgets('typing a rate changes it and marks it as yours', (tester) async {
    final fx = await open(tester);
    await tester.tap(find.byKey(const ValueKey('rate-USD')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '16000');
    await tester.tap(find.text('Simpan'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 USD = Rp 16.000'), findsOneWidget);
    expect(find.textContaining('Kamu yang atur'), findsOneWidget);
    expect(fx.convert(1, 'USD', 'IDR')!.toAmount, 16000);
  });

  testWidgets('a nonsense rate is refused', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('rate-USD')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Masukkan angka lebih dari 0'), findsOneWidget);
  });

  testWidgets('refresh without a connection says so and changes nothing', (
    tester,
  ) async {
    await open(
      tester,
      client: MockClient((_) async => throw Exception('offline')),
    );
    await tester.tap(find.byIcon(Icons.sync_rounded));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('tidak ada koneksi'), findsOneWidget);
    expect(find.text('1 USD = Rp 16.400'), findsOneWidget);
  });
}
