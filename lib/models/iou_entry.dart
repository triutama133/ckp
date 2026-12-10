/// Tracks money fronted for someone (`receivable` / talangan / reimburse)
/// or borrowed from someone (`payable` / hutang) separately from personal
/// spending categories until settled.
class IouEntry {
  final String id;
  final String direction; // 'receivable' | 'payable'
  final String person;
  final double amount;
  final double paidAmount;
  final String currency;
  final String? note;
  final String? accountId;
  final String? txId;
  final String scope; // 'personal' | 'group'
  final String? groupId;
  final String status; // 'open' | 'settled'
  final DateTime createdAt;
  final DateTime? settledAt;

  const IouEntry({
    required this.id,
    required this.direction,
    required this.person,
    required this.amount,
    this.paidAmount = 0,
    this.currency = 'IDR',
    this.note,
    this.accountId,
    this.txId,
    this.scope = 'personal',
    this.groupId,
    this.status = 'open',
    required this.createdAt,
    this.settledAt,
  });

  double get remainingAmount =>
      (amount - paidAmount).clamp(0.0, double.infinity);

  bool get isReceivable => direction == 'receivable';

  Map<String, Object?> toMap() => {
    'id': id,
    'direction': direction,
    'person': person,
    'amount': amount,
    'paidAmount': paidAmount,
    'currency': currency,
    'note': note,
    'accountId': accountId,
    'txId': txId,
    'scope': scope,
    'groupId': groupId,
    'status': status,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'settledAt': settledAt?.millisecondsSinceEpoch,
  };

  static IouEntry fromMap(Map<String, Object?> m) {
    return IouEntry(
      id: m['id'] as String,
      direction: (m['direction'] as String?) ?? 'receivable',
      person: (m['person'] as String?) ?? '',
      amount: (m['amount'] as num).toDouble(),
      paidAmount: (m['paidAmount'] as num?)?.toDouble() ?? 0,
      currency: (m['currency'] as String?) ?? 'IDR',
      note: m['note'] as String?,
      accountId: m['accountId'] as String?,
      txId: m['txId'] as String?,
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: m['groupId'] as String?,
      status: (m['status'] as String?) ?? 'open',
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      settledAt: m['settledAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['settledAt'] as int)
          : null,
    );
  }

  IouEntry copyWith({
    double? paidAmount,
    String? status,
    DateTime? settledAt,
  }) {
    return IouEntry(
      id: id,
      direction: direction,
      person: person,
      amount: amount,
      paidAmount: paidAmount ?? this.paidAmount,
      currency: currency,
      note: note,
      accountId: accountId,
      txId: txId,
      scope: scope,
      groupId: groupId,
      status: status ?? this.status,
      createdAt: createdAt,
      settledAt: settledAt ?? this.settledAt,
    );
  }
}
