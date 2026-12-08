import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/models/budget.dart';
import 'package:catatan_keuangan_pintar/models/category.dart';
import 'package:catatan_keuangan_pintar/screens/budgets_screen.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id');
  });

  group('BudgetsScreen', () {
    testWidgets('shows empty state and creates a budget via bottom sheet', (
      tester,
    ) async {
      final saved = <Budget>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: BudgetsScreen(
            showSpaceSwitcher: false,
            loadSnapshotFn: (_, _) async => BudgetsSnapshot(
              progress: [
                for (final b in saved)
                  BudgetProgress(
                    budget: b,
                    spent: 0,
                    remaining: b.limitAmount,
                    ratio: 0,
                    status: BudgetStatus.ok,
                  ),
              ],
              expenseCategories: [
                Category(
                  id: 'c1',
                  name: 'Makanan',
                  type: 'expense',
                  createdAt: DateTime(2026),
                ),
              ],
            ),
            saveBudgetFn: (b) async => saved.add(b),
            deleteBudgetFn: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Belum ada anggaran'), findsOneWidget);
      await tester.tap(find.text('Atur anggaran pertama'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Makanan'));
      await tester.enterText(find.byType(TextField).last, '1200000');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(saved, hasLength(1));
      expect(saved.single.category, 'Makanan');
      expect(saved.single.limitAmount, 1200000);
      expect(find.text('Total anggaran bulan ini'), findsOneWidget);
      expect(find.text('Aman · 0%'), findsOneWidget);
    });

    testWidgets('renders warning and exceeded cards in dark mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: BudgetsScreen(
            showSpaceSwitcher: false,
            loadSnapshotFn: (_, _) async => BudgetsSnapshot(
              progress: [
                BudgetProgress(
                  budget: Budget(
                    id: 'b1',
                    category: 'Transport',
                    limitAmount: 500000,
                    createdAt: DateTime(2026),
                  ),
                  spent: 600000,
                  remaining: -100000,
                  ratio: 1.2,
                  status: BudgetStatus.exceeded,
                ),
                BudgetProgress(
                  budget: Budget(
                    id: 'b2',
                    category: 'Makanan',
                    limitAmount: 1000000,
                    createdAt: DateTime(2026),
                  ),
                  spent: 850000,
                  remaining: 150000,
                  ratio: 0.85,
                  status: BudgetStatus.warning,
                ),
              ],
              expenseCategories: const [],
            ),
            saveBudgetFn: (_) async {},
            deleteBudgetFn: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Terlampaui · 120%'), findsOneWidget);
      expect(find.text('Hampir habis · 85%'), findsOneWidget);
      expect(find.text('Lebih Rp 100.000'), findsOneWidget);
      expect(find.text('Sisa Rp 150.000'), findsOneWidget);
    });
  });
}
