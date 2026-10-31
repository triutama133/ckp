import 'package:flutter/material.dart';

/// Semantic money colors that adapt to light/dark mode.
/// Read with `context.finance.income`, never hard-code green/red.
@immutable
class FinancePalette extends ThemeExtension<FinancePalette> {
  final Color income;
  final Color expense;
  final Color saving;
  final Color investment;
  final Color transfer;
  final Color gold;

  const FinancePalette({
    required this.income,
    required this.expense,
    required this.saving,
    required this.investment,
    required this.transfer,
    required this.gold,
  });

  static const light = FinancePalette(
    income: Color(0xFF15803D),
    expense: Color(0xFFDC2626),
    saving: Color(0xFF2563EB),
    investment: Color(0xFF7C3AED),
    transfer: Color(0xFF0D9488),
    gold: Color(0xFFB45309),
  );

  // Lighter tones keep contrast on dark surfaces.
  static const dark = FinancePalette(
    income: Color(0xFF4ADE80),
    expense: Color(0xFFF87171),
    saving: Color(0xFF60A5FA),
    investment: Color(0xFFA78BFA),
    transfer: Color(0xFF2DD4BF),
    gold: Color(0xFFFBBF24),
  );

  /// Color for a transaction `type` string.
  Color forType(String? type, {bool isIncome = false}) {
    switch (type) {
      case 'income':
        return income;
      case 'saving':
        return saving;
      case 'investment':
        return investment;
      case 'transfer':
      case 'transfer_in':
      case 'transfer_out':
        return transfer;
      case 'expense':
        return expense;
      default:
        return isIncome ? income : expense;
    }
  }

  @override
  FinancePalette copyWith({
    Color? income,
    Color? expense,
    Color? saving,
    Color? investment,
    Color? transfer,
    Color? gold,
  }) {
    return FinancePalette(
      income: income ?? this.income,
      expense: expense ?? this.expense,
      saving: saving ?? this.saving,
      investment: investment ?? this.investment,
      transfer: transfer ?? this.transfer,
      gold: gold ?? this.gold,
    );
  }

  @override
  FinancePalette lerp(FinancePalette? other, double t) {
    if (other == null) return this;
    return FinancePalette(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      saving: Color.lerp(saving, other.saving, t)!,
      investment: Color.lerp(investment, other.investment, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
    );
  }
}

extension FinanceThemeContext on BuildContext {
  FinancePalette get finance =>
      Theme.of(this).extension<FinancePalette>() ?? FinancePalette.light;
}
