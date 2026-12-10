import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() async => LocaleService.instance.set(AppLanguage.id));

  test('period names follow the app language', () async {
    await LocaleService.instance.set(AppLanguage.en);
    expect(localizedPeriodLabel('bulan ini'), 'this month');
    expect(localizedPeriodLabel('hari ini'), 'today');
    expect(localizedPeriodLabel('minggu ini'), 'this week');
    expect(localizedPeriodLabel('bulan lalu'), 'last month');
    expect(localizedPeriodLabel('09/12/2026'), '09/12/2026');

    await LocaleService.instance.set(AppLanguage.id);
    expect(localizedPeriodLabel('bulan ini'), 'bulan ini');
  });
}
