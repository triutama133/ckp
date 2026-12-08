import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
  });

  group('CurrencyService and formatCurrency', () {
    test('formats USD whole, fractional, and negative values', () async {
      await CurrencyService.instance.setCurrency('USD');
      expect(formatCurrency(1250), r'$1,250');
      expect(formatCurrency(12.5), r'$12.50');
      expect(formatCurrency(-42.75), r'-$42.75');
      expect(formatRupiah(99), r'$99');
    });

    test('formats EUR, GBP, SGD, MYR, and JPY accurately', () {
      expect(formatCurrency(1500, currencyCode: 'EUR'), '€1,500');
      expect(formatCurrency(19.99, currencyCode: 'GBP'), '£19.99');
      expect(formatCurrency(85.5, currencyCode: 'SGD'), r'S$85.50');
      expect(formatCurrency(240, currencyCode: 'MYR'), 'RM 240');
      expect(formatCurrency(1800, currencyCode: 'JPY'), '¥1,800');
    });
  });

  group('LocaleService and English exports', () {
    test('switches copy and MenuCatalog labels between ID and EN', () async {
      expect(tr('Beranda', 'Home'), 'Beranda');
      expect(menuItemById('budgets')?.localizedTitle, 'Anggaran Bulanan');

      await LocaleService.instance.set(AppLanguage.en);
      expect(tr('Beranda', 'Home'), 'Home');
      expect(menuItemById('budgets')?.localizedTitle, 'Monthly Budgets');
      expect(menuGroupLabel(MenuGroup.uang), 'Money');
      expect(
        filterMenuItems(query: 'recurring').map((m) => m.id),
        contains('recurring'),
      );
    });

    test('exports CSV with English headers and decimal amounts', () async {
      await LocaleService.instance.set(AppLanguage.en);
      final d = DateTime(2026, 12, 8, 9, 15);
      final csv = buildTransactionsCsv([
        TransactionModel(
          id: '1',
          amount: 12.5,
          currency: 'USD',
          category: 'Dining',
          description: 'Coffee',
          date: d,
          createdAt: d,
          isIncome: false,
          type: 'expense',
        ),
      ]);

      final lines = csv.trim().split('\r\n');
      expect(
        lines[0],
        'Date,Time,Type,Category,Account,Note,Amount,Currency,Space',
      );
      expect(
        lines[1],
        '2026-12-08,09:15,Expense,Dining,Unassigned,Coffee,-12.50,USD,Personal',
      );
    });
  });
}
