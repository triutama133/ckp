import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('converts with the built-in rates and says they are a guess', () {
    final fx = FxService();
    final c = fx.convert(5, 'USD', 'IDR')!;
    expect(c.toAmount, 82000);
    expect(c.rate, 16400);
    expect(c.approximate, isTrue);
    expect(fx.convert(100, 'IDR', 'IDR')!.toAmount, 100);
    expect(fx.convert(1, 'XYZ', 'IDR'), isNull);
  });

  test('rounds to what the target currency shows', () {
    final fx = FxService();
    // Rp to a currency with cents: 2 decimals.
    final usd = fx.convert(82000, 'IDR', 'USD')!;
    expect(usd.toAmount, 5);
    // Yen has no decimals.
    expect(fx.convert(1, 'USD', 'JPY')!.toAmount, 150);
    expect(fx.convert(10000, 'IDR', 'USD')!.toAmount, closeTo(0.61, 0.001));
  });

  test('crosses between two foreign currencies through USD', () {
    final fx = FxService();
    final c = fx.convert(10, 'EUR', 'SGD')!;
    expect(c.toAmount, closeTo(10 / 0.86 * 1.29, 0.01));
  });

  test('a rate typed by hand is used, remembered and not a guess', () async {
    final fx = FxService();
    expect(await fx.setRate('USD', 16000, 'IDR'), isTrue);
    final c = fx.convert(5, 'USD', 'IDR')!;
    expect(c.toAmount, 80000);
    expect(fx.sourceOf('USD'), FxSource.manual);

    final again = FxService();
    await again.load();
    expect(again.convert(5, 'USD', 'IDR')!.toAmount, 80000);
    expect(again.sourceOf('USD'), FxSource.manual);
  });

  test('rejects nonsense rates', () async {
    final fx = FxService();
    expect(await fx.setRate('USD', 0, 'IDR'), isFalse);
    expect(await fx.setRate('USD', -5, 'IDR'), isFalse);
    expect(await fx.setRate('USD', double.nan, 'IDR'), isFalse);
    expect(await fx.setRate('USD', 16000, 'USD'), isFalse);
    expect(await fx.setRate('XYZ', 16000, 'IDR'), isFalse);
  });

  test('an old entry uses the rate saved for its day', () async {
    final fx = FxService();
    await fx.setRate('USD', 15000, 'IDR', on: DateTime(2026, 12, 1));
    await fx.setRate('USD', 16000, 'IDR', on: DateTime(2026, 12, 10));
    expect(
      fx.convert(1, 'USD', 'IDR', on: DateTime(2026, 12, 5))!.toAmount,
      15000,
    );
    expect(
      fx.convert(1, 'USD', 'IDR', on: DateTime(2026, 12, 12))!.toAmount,
      16000,
    );
    // Before the first saved rate, the first one is the best there is.
    expect(
      fx.convert(1, 'USD', 'IDR', on: DateTime(2026, 11, 1))!.toAmount,
      15000,
    );
  });

  test('a rate set against another main currency still works', () async {
    final fx = FxService();
    // Main currency SGD: 1 USD = 1.35 SGD.
    await fx.setRate('USD', 1.35, 'SGD');
    expect(fx.convert(10, 'USD', 'SGD')!.toAmount, 13.5);
  });

  test('refresh takes the fetched rates and keeps a rate set today', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'result': 'success',
          'rates': {'USD': 1, 'IDR': 16800, 'EUR': 0.9, 'ZZZ': 3},
        }),
        200,
      ),
    );
    final fx = FxService(client: client);
    await fx.setRate('EUR', 20000, 'IDR'); // typed today: must survive
    expect(await fx.refresh(), FxRefresh.ok);
    expect(fx.convert(1, 'USD', 'IDR')!.toAmount, 16800);
    expect(fx.sourceOf('IDR'), FxSource.refreshed);
    expect(fx.convert(1, 'EUR', 'IDR')!.toAmount, 20000);
    expect(fx.refreshedAt, isNotNull);
    expect(fx.knows('ZZZ'), isFalse);
  });

  test('refresh fails quietly when the network does', () async {
    final down = FxService(
      client: MockClient((_) async => throw Exception('offline')),
    );
    expect(await down.refresh(), FxRefresh.failed);
    final bad = FxService(
      client: MockClient((_) async => http.Response('x', 500)),
    );
    expect(await bad.refresh(), FxRefresh.failed);
    final junk = FxService(
      client: MockClient((_) async => http.Response('{"rates":{}}', 200)),
    );
    expect(await junk.refresh(), FxRefresh.failed);
    // The built-in rates are still there.
    expect(down.convert(1, 'USD', 'IDR')!.toAmount, 16400);
  });

  test('a damaged save falls back to the built-in rates', () async {
    SharedPreferences.setMockInitialValues({'fx_rates_v1': '{not json'});
    final fx = FxService();
    await fx.load();
    expect(fx.convert(1, 'USD', 'IDR')!.toAmount, 16400);
  });
}
