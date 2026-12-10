import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/home_widget_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';

HabitQuickTemplate _t({
  String? description,
  String? category,
  double amount = 20000,
  bool income = false,
}) => HabitQuickTemplate(
  key: 'k',
  label: 'l',
  type: income ? 'income' : 'expense',
  isIncome: income,
  amount: amount,
  category: category,
  description: description,
  chatPhrase: 'x',
  count: 3,
  isTimeMatch: false,
);

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));
  setUp(() async => LocaleService.instance.set(AppLanguage.id));

  test('widget habit buttons are short: topic plus amount', () {
    expect(
      HomeWidgetService.habitLabel(_t(description: 'Kopi')),
      startsWith('Kopi '),
    );
    // A long topic is cut so three buttons fit side by side.
    expect(
      HomeWidgetService.habitLabel(_t(description: 'Makan siang kantor')),
      startsWith('Makan '),
    );
    expect(
      HomeWidgetService.habitLabel(_t(category: 'Food & Drinks')),
      startsWith('Makan '),
    );
    final long = HomeWidgetService.habitLabel(
      _t(description: 'Pembayaranlistrik'),
    );
    expect(long, contains('…'));
    // With no description the category names the button, in the app language.
    expect(
      HomeWidgetService.habitLabel(_t(category: 'Fuel')),
      startsWith('Bensin'),
    );
    // Income is marked.
    expect(
      HomeWidgetService.habitLabel(_t(description: 'Gaji', income: true)),
      startsWith('+Gaji'),
    );
  });
}
