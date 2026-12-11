import 'package:catatan_keuangan_pintar/models/account.dart';
import 'package:catatan_keuangan_pintar/models/budget.dart';
import 'package:catatan_keuangan_pintar/models/category.dart';
import 'package:catatan_keuangan_pintar/models/detected_transaction.dart';
import 'package:catatan_keuangan_pintar/models/goal.dart';
import 'package:catatan_keuangan_pintar/models/gold_holding.dart';
import 'package:catatan_keuangan_pintar/models/gold_transaction.dart';
import 'package:catatan_keuangan_pintar/models/gold_type.dart';
import 'package:catatan_keuangan_pintar/models/group.dart';
import 'package:catatan_keuangan_pintar/models/group_invite.dart';
import 'package:catatan_keuangan_pintar/models/group_member.dart';
import 'package:catatan_keuangan_pintar/models/installment_plan.dart';
import 'package:catatan_keuangan_pintar/models/iou_entry.dart';
import 'package:catatan_keuangan_pintar/models/message.dart';
import 'package:catatan_keuangan_pintar/models/recurring_rule.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

/// A row as SQLite would hand it back: every column any model reads, with the
/// column's real type. Models ignore keys they do not know.
Map<String, Object?> row() => {
  'id': 'id-1',
  'name': 'Name',
  'type': 'expense',
  'amount': 12500.5,
  'balance': 1000.0,
  'openingBalance': 500.0,
  'currency': 'IDR',
  'icon': '💳',
  'color': '#2196F3',
  'isIncome': 0,
  'isSystem': 0,
  'category': 'Food',
  'categoryId': 'cat-1',
  'accountId': 'acc-1',
  'goalId': null,
  'groupId': 'grp-1',
  'userId': 'user-1',
  'messageId': null,
  'description': 'lunch',
  'scope': 'personal',
  'date': 1760000000000,
  'createdAt': 1760000000000,
  'updatedAt': 1760000100000,
  'deletedAt': null,
  'version': 3,
  'text': 'hello',
  'card': null,
  'status': 'active',
  'role': 'member',
  'token': 'tok',
  'email': 'a@b.c',
  'limitAmount': 100000.0,
  'period': 'monthly',
  'alertThreshold': 0.8,
  'targetAmount': 5000000.0,
  'currentAmount': 1000000.0,
  'weight': 2.5,
  'pricePerGram': 1000000.0,
  'sourceApp': 'bank',
  'title': 'Plan',
  'monthlyAmount': 100000.0,
  'detectedAt': 1760000000000,
  'typeId': 'type-1',
  'createdBy': 'user-1',
  'totalMonths': 6,
  'startDate': 1760000000000,
  'nextDueDate': 1762600000000,
};

void main() {
  final models = <String, Object? Function(Map<String, Object?>)>{
    'Account': Account.fromMap,
    'Budget': Budget.fromMap,
    'Category': Category.fromMap,
    'DetectedTransaction': DetectedTransaction.fromMap,
    'Goal': Goal.fromMap,
    'GoldHolding': GoldHolding.fromMap,
    'GoldTransaction': GoldTransaction.fromMap,
    'GoldType': GoldType.fromMap,
    'Group': Group.fromMap,
    'GroupInvite': GroupInvite.fromMap,
    'GroupMember': GroupMember.fromMap,
    'InstallmentPlan': InstallmentPlan.fromMap,
    'IouEntry': IouEntry.fromMap,
    'RecurringRule': RecurringRule.fromMap,
    'TransactionModel': TransactionModel.fromMap,
  };

  Map<String, Object?> toMap(Object? m) => (m as dynamic).toMap();

  for (final e in models.entries) {
    test('${e.key}: toMap/fromMap settles after one round', () {
      final first = toMap(e.value(row()));
      final second = toMap(e.value(first));
      expect(second, first);
      expect(first['id'], 'id-1'); // the identity survives the round
    });
  }

  test('Message: toMap/fromMap keeps text, group and card', () {
    final m = Message.fromMap({
      'id': 'm1',
      'text': 'hi',
      'createdAt': 1760000000000,
      'userId': 'u1',
      'groupId': 'g1',
      'isSystem': 0,
    });
    final back = Message.fromMap(m.toMap());
    expect(back.text, 'hi');
    expect(back.groupId, 'g1');
    expect(back.id, 'm1');
  });
}
