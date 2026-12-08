import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/models/account.dart';
import 'package:catatan_keuangan_pintar/models/recurring_rule.dart';
import 'package:catatan_keuangan_pintar/screens/recurring_screen.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id');
    await initializeDateFormatting('en_US');
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await LocaleService.instance.set(AppLanguage.id);
  });

  group('RecurringScreen', () {
    testWidgets('shows empty state and creates a recurring rule', (
      tester,
    ) async {
      final saved = <RecurringRule>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: RecurringScreen(
            showSpaceSwitcher: false,
            loadSnapshotFn: () async => RecurringSnapshot(
              rules: List.of(saved),
              expenseCategories: const ['Tagihan', 'Makanan'],
              incomeCategories: const ['Gaji'],
              accounts: [
                Account(
                  id: 'acc-1',
                  name: 'BCA',
                  type: 'bank',
                  createdAt: DateTime(2026),
                ),
              ],
              groupId: null,
            ),
            saveRuleFn: (rule) async => saved.add(rule),
            deleteRuleFn: (_) async {},
            recordFn: (_) async {},
            skipFn: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Belum ada tagihan atau jadwal rutin'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Tambah Rutin'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'Listrik PLN');
      await tester.enterText(find.byType(TextFormField).last, '350000');
      await tester.ensureVisible(find.text('Simpan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(saved, hasLength(1));
      expect(saved.single.title, 'Listrik PLN');
      expect(saved.single.amount, 350000);
      expect(find.text('Estimasi tagihan 30 hari ke depan'), findsOneWidget);
      expect(find.text('Listrik PLN'), findsOneWidget);
    });

    testWidgets(
      'renders overdue and due-today badges in dark mode and triggers Catat',
      (tester) async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final recorded = <String>[];

        final rules = [
          RecurringRule(
            id: 'r-overdue',
            title: 'Internet WiFi',
            amount: 300000,
            category: 'Tagihan',
            nextDueDate: today.subtract(const Duration(days: 2)),
            createdAt: today,
          ),
          RecurringRule(
            id: 'r-today',
            title: 'Sewa Kos',
            amount: 1500000,
            category: 'Tagihan',
            nextDueDate: today,
            createdAt: today,
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: RecurringScreen(
              showSpaceSwitcher: false,
              loadSnapshotFn: () async => RecurringSnapshot(
                rules: rules,
                expenseCategories: const ['Tagihan'],
                incomeCategories: const ['Gaji'],
                accounts: const [],
                groupId: null,
              ),
              saveRuleFn: (_) async {},
              deleteRuleFn: (_) async {},
              recordFn: (rule) async => recorded.add(rule.id),
              skipFn: (_) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Internet WiFi'), findsOneWidget);
        expect(find.text('Sewa Kos'), findsOneWidget);
        expect(find.text('Terlambat'), findsAtLeastNWidgets(1));
        expect(find.text('Hari ini'), findsOneWidget);

        await tester.tap(find.text('Catat').first);
        await tester.pumpAndSettle();

        expect(recorded, ['r-overdue']);
      },
    );

    testWidgets('renders English labels when LocaleService is set to en', (
      tester,
    ) async {
      await LocaleService.instance.set(AppLanguage.en);
      final today = DateTime(2026, 6, 10);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: RecurringScreen(
            showSpaceSwitcher: false,
            loadSnapshotFn: () async => RecurringSnapshot(
              rules: [
                RecurringRule(
                  id: 'r1',
                  title: 'Netflix',
                  amount: 15.99,
                  nextDueDate: today.subtract(const Duration(days: 1)),
                  createdAt: today,
                ),
              ],
              expenseCategories: const ['Bills'],
              incomeCategories: const ['Salary'],
              accounts: const [],
              groupId: null,
            ),
            saveRuleFn: (_) async {},
            deleteRuleFn: (_) async {},
            recordFn: (_) async {},
            skipFn: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bills & Recurring'), findsOneWidget);
      expect(find.text('Estimated bills in the next 30 days'), findsOneWidget);
      expect(find.text('Record'), findsOneWidget);
    });
  });
}
