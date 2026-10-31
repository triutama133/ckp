/// Gold transaction model for buy/sell gold transactions
class GoldTransaction {
  final String id;
  final String typeId;
  final String txType; // buy/sell/installment
  final String mode; // physical/digital/installment
  final double grams;
  final double pricePerGram;
  final double totalValue;
  final DateTime date;
  final String? note;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String? userId;
  final String scope; // 'personal'|'group'
  final String? groupId;
  final DateTime? deletedAt;

  GoldTransaction({
    required this.id,
    required this.typeId,
    required this.txType,
    required this.mode,
    required this.grams,
    required this.pricePerGram,
    required this.totalValue,
    required this.date,
    this.note,
    required this.createdAt,
    this.updatedAt,
    this.userId,
    this.scope = 'personal',
    this.groupId,
    this.deletedAt,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'typeId': typeId,
      'txType': txType,
      'mode': mode,
      'grams': grams,
      'pricePerGram': pricePerGram,
      'totalValue': totalValue,
      'date': date.millisecondsSinceEpoch,
      'note': note,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'userId': userId,
      'scope': scope,
      'groupId': groupId,
      'deletedAt': deletedAt?.millisecondsSinceEpoch,
    };
  }

  static GoldTransaction fromMap(Map<String, Object?> m) {
    return GoldTransaction(
      id: m['id'] as String,
      typeId: m['typeId'] as String,
      txType: (m['txType'] as String?) ?? 'buy',
      mode: (m['mode'] as String?) ?? 'physical',
      grams: (m['grams'] as num?)?.toDouble() ?? 0.0,
      pricePerGram: (m['pricePerGram'] as num?)?.toDouble() ?? 0.0,
      totalValue: (m['totalValue'] as num?)?.toDouble() ?? 0.0,
      date: DateTime.fromMillisecondsSinceEpoch(m['date'] as int),
      note: m['note'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      updatedAt: m['updatedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int)
          : null,
      userId: m['userId'] as String?,
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: m['groupId'] as String?,
      deletedAt: m['deletedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['deletedAt'] as int)
          : null,
    );
  }

  /// Check if this is a buy transaction
  bool get isBuy => txType == 'buy';

  /// Check if this is a sell transaction
  bool get isSell => txType == 'sell';

  /// Check if this is an installment
  bool get isInstallment => txType == 'installment' || mode == 'installment';

  GoldTransaction copyWith({
    String? id,
    String? typeId,
    String? txType,
    String? mode,
    double? grams,
    double? pricePerGram,
    double? totalValue,
    DateTime? date,
    String? note,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? userId,
    String? scope,
    String? groupId,
    DateTime? deletedAt,
  }) {
    return GoldTransaction(
      id: id ?? this.id,
      typeId: typeId ?? this.typeId,
      txType: txType ?? this.txType,
      mode: mode ?? this.mode,
      grams: grams ?? this.grams,
      pricePerGram: pricePerGram ?? this.pricePerGram,
      totalValue: totalValue ?? this.totalValue,
      date: date ?? this.date,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      userId: userId ?? this.userId,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
