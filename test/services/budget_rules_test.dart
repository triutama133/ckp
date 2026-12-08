import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/models/budget.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/budget_rules.dart';

Budget _budget(
  String id,
  String category,
  double limit, {
  double alert = 0.8,
}) => Budget(
  id: id,
  category: category,
  limitAmount: limit,
  alertThreshold: alert,
  createdAt: DateTime(2026, 12, 1),
);

TransactionModel _tx(
  String id,
  String category,
  double amount, {
  bool isIncome = false,
  String? type = 'expense',
  String? goalId,
}) => TransactionModel(
  id: id,
  amount: amount,
  currency: 'IDR',
  category: category,
  date: DateTime(2026, 12, 8),
  createdAt: DateTime(2026, 12, 8),
  isIncome: isIncome,
  type: type,
  goalId: goalId,
);

void main() {
  group('Budget model', () {
    test('roundtrips toMap/fromMap and supports snake_case payload', () {
      final b = _budget('b1', 'Makanan', 1500000);
      final back = Budget.fromMap(b.toMap());
      expect(back.id, 'b1');
      expect(back.category, 'Makanan');
      expect(back.limitAmount, 1500000);
      expect(back.alertThreshold, 0.8);

      final remote = Budget.fromMap({
        'id': 'b2',
        'category': 'Transport',
        'limit_amount': 500000,
        'alert_threshold': 0.75,
        'group_id': 'grp1',
        'scope': 'group',
        'created_at': '2026-12-08T00:00:00Z',
      });
      expect(remote.limitAmount, 500000);
      expect(remote.alertThreshold, 0.75);
      expect(remote.groupId, 'grp1');
    });
  });

  group('computeBudgetProgress', () {
    test(
      'sums matching expenses case-insensitively and ignores non-expenses',
      () {
        final budgets = [
          _budget('b_food', 'Makanan', 1000000),
          _budget('b_tx', 'Transport', 500000),
          _budget('b_shop', 'Belanja', 200000),
        ];
        final txs = [
          _tx('1', 'makanan ', 600000),
          _tx('2', 'Makanan', 250000),
          _tx('3', 'Makanan', 900000, isIncome: true, type: 'income'),
          _tx('4', 'Makanan', 300000, type: 'transfer_out'),
          _tx('5', 'Makanan', 400000, goalId: 'goal_1'),
          _tx('6', 'Transport', 550000),
        ];

        final progress = computeBudgetProgress(budgets, txs);
        expect(progress.map((p) => p.budget.category), [
          'Transport', // 110%
          'Makanan', // 85%
          'Belanja', // 0%
        ]);

        expect(progress[0].status, BudgetStatus.exceeded);
        expect(progress[0].spent, 550000);
        expect(progress[0].remaining, -50000);

        expect(progress[1].status, BudgetStatus.warning);
        expect(progress[1].spent, 850000);
        expect(progress[1].remaining, 150000);

        expect(progress[2].status, BudgetStatus.ok);
        expect(progress[2].spent, 0);
      },
    );
  });

  group('checkBudgetThresholdCrossed', () {
    final b = _budget('b1', 'Makanan', 1000000, alert: 0.8);

    test('triggers warning only when crossing alertThreshold', () {
      expect(
        checkBudgetThresholdCrossed(
          budget: b,
          spentBefore: 500000,
          spentAfter: 790000,
        ),
        isNull,
      );

      final warn = checkBudgetThresholdCrossed(
        budget: b,
        spentBefore: 700000,
        spentAfter: 820000,
      );
      expect(warn?.level, BudgetAlertLevel.warning);

      // Already above 80%, still under 100% -> do not re-alert warning.
      expect(
        checkBudgetThresholdCrossed(
          budget: b,
          spentBefore: 820000,
          spentAfter: 900000,
        ),
        isNull,
      );
    });

    test('triggers exceeded when crossing 100%', () {
      final over = checkBudgetThresholdCrossed(
        budget: b,
        spentBefore: 850000,
        spentAfter: 1050000,
      );
      expect(over?.level, BudgetAlertLevel.exceeded);

      // Already exceeded -> do not re-alert.
      expect(
        checkBudgetThresholdCrossed(
          budget: b,
          spentBefore: 1050000,
          spentAfter: 1100000,
        ),
        isNull,
      );
    });
  });
}
