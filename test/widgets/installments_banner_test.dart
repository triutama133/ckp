import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/models/installment_plan.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/installment_sheet.dart';

InstallmentPlan _plan(String id, double monthly, String currency) =>
    InstallmentPlan(
      id: id,
      title: id,
      monthlyAmount: monthly,
      totalMonths: 6,
      currency: currency,
      startDate: DateTime(2026, 12, 1),
      nextDueDate: DateTime(2027, 1, 1),
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
    await LocaleService.instance.set(AppLanguage.en);
    await CurrencyService.instance.setCurrency('USD');
  });

  testWidgets('the banner shows a plan in its own currency, not the app one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstallmentsBanner(plans: [_plan('hp', 100000, 'IDR')]),
        ),
      ),
    );
    await tester.pump();
    final text = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .join(' | ');
    expect(text, contains('Rp'));
    expect(text, isNot(contains('\$100,000')));
  });

  testWidgets('plans in two currencies are listed apart, never added up', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InstallmentsBanner(
            plans: [_plan('hp', 100000, 'IDR'), _plan('tv', 50, 'USD')],
          ),
        ),
      ),
    );
    await tester.pump();
    final text = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .join(' | ');
    expect(text, contains('Rp'));
    expect(text, contains('\$50'));
    expect(text, contains(' + '));
  });
}
