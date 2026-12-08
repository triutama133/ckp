import 'package:catatan_keuangan_pintar/models/recurring_rule.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RecurringRule model', () {
    test('round-trips through toMap and fromMap preserving all fields', () {
      final created = DateTime(2026, 3, 1, 9, 30);
      final due = DateTime(2026, 3, 15, 0, 0);
      final rule = RecurringRule(
        id: 'r1',
        title: 'Listrik PLN',
        amount: 350000,
        type: 'expense',
        category: 'Tagihan',
        accountId: 'acc-1',
        frequency: 'monthly',
        nextDueDate: due,
        isActive: true,
        autoCreate: true,
        scope: 'group',
        groupId: 'grp-1',
        userId: 'usr-1',
        createdAt: created,
        version: 3,
      );

      final decoded = RecurringRule.fromMap(rule.toMap());
      expect(decoded.id, 'r1');
      expect(decoded.title, 'Listrik PLN');
      expect(decoded.amount, 350000);
      expect(decoded.type, 'expense');
      expect(decoded.category, 'Tagihan');
      expect(decoded.accountId, 'acc-1');
      expect(decoded.frequency, 'monthly');
      expect(decoded.nextDueDate, due);
      expect(decoded.isActive, isTrue);
      expect(decoded.autoCreate, isTrue);
      expect(decoded.scope, 'group');
      expect(decoded.groupId, 'grp-1');
      expect(decoded.userId, 'usr-1');
      expect(decoded.version, 3);
    });

    test('parses snake_case Supabase row payloads', () {
      final decoded = RecurringRule.fromMap({
        'id': 'r2',
        'title': 'Gaji Bulanan',
        'amount': 8000000,
        'type': 'income',
        'category': 'Gaji',
        'account_id': 'acc-2',
        'frequency': 'monthly',
        'next_due_date': '2026-04-01T00:00:00Z',
        'is_active': true,
        'auto_create': false,
        'scope': 'personal',
        'group_id': null,
        'user_id': 'usr-2',
        'created_at': '2026-03-01T00:00:00Z',
      });

      expect(decoded.isIncome, isTrue);
      expect(decoded.accountId, 'acc-2');
      expect(decoded.autoCreate, isFalse);
      expect(decoded.isActive, isTrue);
    });
  });

  group('advanceDueDate', () {
    test('adds 7 days for weekly frequency', () {
      final next = advanceDueDate(DateTime(2026, 3, 27), 'weekly');
      expect(next, DateTime(2026, 4, 3));
    });

    test('clamps month-end dates properly across non-leap and leap years', () {
      expect(
        advanceDueDate(DateTime(2026, 1, 31), 'monthly'),
        DateTime(2026, 2, 28),
      );
      expect(
        advanceDueDate(DateTime(2024, 1, 31), 'monthly'),
        DateTime(2024, 2, 29),
      );
      expect(
        advanceDueDate(DateTime(2026, 3, 31), 'monthly'),
        DateTime(2026, 4, 30),
      );
    });

    test('clamps Feb 29 leap year to Feb 28 in yearly advance', () {
      expect(
        advanceDueDate(DateTime(2024, 2, 29), 'yearly'),
        DateTime(2025, 2, 28),
      );
    });
  });

  group('classifyDue', () {
    final now = DateTime(2026, 6, 10, 14, 30);

    test('classifies overdue, dueToday, upcoming, and scheduled', () {
      expect(
        classifyDue(DateTime(2026, 6, 9, 23), now: now),
        DueUrgency.overdue,
      );
      expect(
        classifyDue(DateTime(2026, 6, 10, 0), now: now),
        DueUrgency.dueToday,
      );
      expect(classifyDue(DateTime(2026, 6, 17), now: now), DueUrgency.upcoming);
      expect(
        classifyDue(DateTime(2026, 6, 18), now: now),
        DueUrgency.scheduled,
      );
    });
  });

  group('projectedUpcomingOutflow', () {
    final now = DateTime(2026, 6, 10);

    test('sums active expenses overdue or within 30 days only', () {
      final rules = [
        RecurringRule(
          id: '1',
          title: 'Overdue Bill',
          amount: 100000,
          nextDueDate: DateTime(2026, 6, 5),
          createdAt: now,
        ),
        RecurringRule(
          id: '2',
          title: 'Due in 15 days',
          amount: 250000,
          nextDueDate: DateTime(2026, 6, 25),
          createdAt: now,
        ),
        RecurringRule(
          id: '3',
          title: 'Too far out',
          amount: 999000,
          nextDueDate: DateTime(2026, 7, 25),
          createdAt: now,
        ),
        RecurringRule(
          id: '4',
          title: 'Inactive bill',
          amount: 500000,
          isActive: false,
          nextDueDate: DateTime(2026, 6, 12),
          createdAt: now,
        ),
        RecurringRule(
          id: '5',
          title: 'Salary income',
          amount: 5000000,
          type: 'income',
          nextDueDate: DateTime(2026, 6, 15),
          createdAt: now,
        ),
      ];

      expect(projectedUpcomingOutflow(rules, now: now), 350000);
    });
  });

  group('buildTransactionFromRule', () {
    test('populates fallback category and group scope cleanly', () {
      final now = DateTime(2026, 6, 10, 12);
      final rule = RecurringRule(
        id: 'r1',
        title: 'Internet Rumah',
        amount: 420000,
        category: '',
        accountId: 'acc-bca',
        groupId: 'fam-1',
        scope: 'group',
        nextDueDate: now,
        createdAt: now,
      );

      final tx = buildTransactionFromRule(rule, txId: 'tx-1', recordedAt: now);
      expect(tx.id, 'tx-1');
      expect(tx.amount, 420000);
      expect(tx.category, 'Tagihan');
      expect(tx.description, 'Internet Rumah');
      expect(tx.accountId, 'acc-bca');
      expect(tx.groupId, 'fam-1');
      expect(tx.scope, 'group');
      expect(tx.isIncome, isFalse);
      expect(tx.type, 'expense');
    });
  });

  test('the same bill and due date always give the same transaction id', () {
    final rule = RecurringRule(
      id: 'r1',
      title: 'Listrik',
      amount: 100000,
      nextDueDate: DateTime(2026, 12, 5),
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );
    expect(recurringTxId(rule, DateTime(2026, 12, 5)), 'rec_r1_20261205');
    expect(
      recurringTxId(rule, DateTime(2026, 12, 5, 9, 30)),
      recurringTxId(rule, DateTime(2026, 12, 5, 23, 59)),
    );
    expect(
      recurringTxId(rule, DateTime(2027, 1, 5)),
      isNot(recurringTxId(rule, DateTime(2026, 12, 5))),
    );
  });
}
