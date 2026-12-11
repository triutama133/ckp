import 'dart:math' as math;

import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';

/// Tracks a BNPL / PayLater / credit-card installment commitment (`cicilan`)
/// across months, including monthly payment progress and projected payoff.
/// The due date one month before [current], keeping the plan's day of month
/// ([anchor]) where the month is long enough. Used when a payment is undone.
DateTime previousMonthlyDue(DateTime current, DateTime anchor) {
  final first = DateTime(current.year, current.month - 1, 1);
  final lastDay = DateTime(first.year, first.month + 1, 0).day;
  return DateTime(
    first.year,
    first.month,
    math.min(anchor.day, lastDay),
    current.hour,
    current.minute,
    current.second,
    current.millisecond,
    current.microsecond,
  );
}

class InstallmentPlan {
  final String id;
  final String title;
  final String? provider;
  final double monthlyAmount;
  final int totalMonths;
  final int paidMonths;
  final String currency;
  final DateTime startDate;
  final DateTime nextDueDate;
  final String? accountId;
  final String scope;
  final String? groupId;
  final String status; // 'active' | 'completed'
  final DateTime createdAt;

  const InstallmentPlan({
    required this.id,
    required this.title,
    this.provider,
    required this.monthlyAmount,
    required this.totalMonths,
    this.paidMonths = 0,
    this.currency = 'IDR',
    required this.startDate,
    required this.nextDueDate,
    this.accountId,
    this.scope = 'personal',
    this.groupId,
    this.status = 'active',
    required this.createdAt,
  });

  int get remainingMonths => math.max(0, totalMonths - paidMonths);

  double get remainingTotal => remainingMonths * monthlyAmount;

  double get totalContractAmount => totalMonths * monthlyAmount;

  double get progress =>
      totalMonths > 0 ? (paidMonths / totalMonths).clamp(0.0, 1.0) : 1.0;

  bool get isCompleted => status == 'completed' || paidMonths >= totalMonths;

  DateTime get estimatedPayoffDate {
    var d = nextDueDate;
    for (var i = 1; i < remainingMonths; i++) {
      d = advanceDueDate(d, 'monthly');
    }
    return d;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'provider': provider,
    'monthlyAmount': monthlyAmount,
    'totalMonths': totalMonths,
    'paidMonths': paidMonths,
    'currency': currency,
    'startDate': startDate.millisecondsSinceEpoch,
    'nextDueDate': nextDueDate.millisecondsSinceEpoch,
    'accountId': accountId,
    'scope': scope,
    'groupId': groupId,
    'status': status,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  static InstallmentPlan fromMap(Map<String, Object?> m) {
    return InstallmentPlan(
      id: m['id'] as String,
      title: (m['title'] as String?) ?? '',
      provider: m['provider'] as String?,
      monthlyAmount: (m['monthlyAmount'] as num).toDouble(),
      totalMonths: (m['totalMonths'] as num).toInt(),
      paidMonths: (m['paidMonths'] as num?)?.toInt() ?? 0,
      currency: (m['currency'] as String?) ?? 'IDR',
      startDate: DateTime.fromMillisecondsSinceEpoch(m['startDate'] as int),
      nextDueDate: DateTime.fromMillisecondsSinceEpoch(m['nextDueDate'] as int),
      accountId: m['accountId'] as String?,
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: m['groupId'] as String?,
      status: (m['status'] as String?) ?? 'active',
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
    );
  }

  InstallmentPlan copyWith({
    String? title,
    String? provider,
    double? monthlyAmount,
    int? totalMonths,
    int? paidMonths,
    DateTime? nextDueDate,
    String? accountId,
    String? status,
  }) {
    return InstallmentPlan(
      id: id,
      title: title ?? this.title,
      provider: provider ?? this.provider,
      monthlyAmount: monthlyAmount ?? this.monthlyAmount,
      totalMonths: totalMonths ?? this.totalMonths,
      paidMonths: paidMonths ?? this.paidMonths,
      currency: currency,
      startDate: startDate,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      accountId: accountId ?? this.accountId,
      scope: scope,
      groupId: groupId,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }
}
