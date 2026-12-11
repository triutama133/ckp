/// Transaction model for financial transactions
class TransactionModel {
  final String id;
  final String? messageId;
  final double amount;
  final String currency;
  final String? category;
  final String? description;
  final DateTime date;
  final DateTime createdAt;
  final bool isIncome;
  final String? type; // 'income' | 'expense' | 'saving' | 'investment'
  final String? accountId; // linked account ID
  final String? goalId; // linked goal ID (untuk saving/investment)
  final String? imageUrl; // foto struk hasil OCR
  final String? voiceUrl; // voice note URL
  final String scope; // 'personal' | 'shared'
  final String? groupId; // optional group id for shared transactions
  // Shared by the two halves of a transfer, so deleting one finds the other.
  // Local only (not synced); rows without it fall back to matching.
  final String? transferId;

  TransactionModel({
    required this.id,
    this.messageId,
    required this.amount,
    required this.currency,
    this.category,
    this.description,
    required this.date,
    required this.createdAt,
    this.isIncome = false,
    this.type,
    this.scope = 'personal',
    this.groupId,
    this.accountId,
    this.goalId,
    this.imageUrl,
    this.voiceUrl,
    this.transferId,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'messageId': messageId,
      'amount': amount,
      'currency': currency,
      'category': category,
      'description': description,
      'date': date.millisecondsSinceEpoch,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'isIncome': isIncome ? 1 : 0,
      'type': type,
      'accountId': accountId,
      'goalId': goalId,
      'imageUrl': imageUrl,
      'voiceUrl': voiceUrl,
      'scope': scope,
      'groupId': groupId,
      'transferId': transferId,
    };
  }

  static TransactionModel fromMap(Map<String, Object?> map) {
    return TransactionModel(
      id: map['id'] as String,
      messageId: map['messageId'] as String?,
      amount: (map['amount'] as num).toDouble(),
      currency: map['currency'] as String,
      category: map['category'] as String?,
      description: map['description'] as String?,
      date: DateTime.fromMillisecondsSinceEpoch(map['date'] as int),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['createdAt'] as int),
      isIncome: (map['isIncome'] as int?) == 1,
      type: map['type'] as String?,
      accountId: map['accountId'] as String?,
      goalId: map['goalId'] as String?,
      imageUrl: map['imageUrl'] as String?,
      voiceUrl: map['voiceUrl'] as String?,
      scope: (map['scope'] as String?) ?? 'personal',
      groupId: (map['groupId'] as String?),
      transferId: map['transferId'] as String?,
    );
  }

  TransactionModel copyWith({
    String? id,
    String? messageId,
    double? amount,
    String? currency,
    String? category,
    String? description,
    DateTime? date,
    DateTime? createdAt,
    bool? isIncome,
    String? type,
    String? scope,
    String? groupId,
    String? accountId,
    String? goalId,
    String? imageUrl,
    String? voiceUrl,
    String? transferId,
  }) {
    return TransactionModel(
      id: id ?? this.id,
      messageId: messageId ?? this.messageId,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      category: category ?? this.category,
      description: description ?? this.description,
      date: date ?? this.date,
      createdAt: createdAt ?? this.createdAt,
      isIncome: isIncome ?? this.isIncome,
      type: type ?? this.type,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      accountId: accountId ?? this.accountId,
      goalId: goalId ?? this.goalId,
      imageUrl: imageUrl ?? this.imageUrl,
      voiceUrl: voiceUrl ?? this.voiceUrl,
      transferId: transferId ?? this.transferId,
    );
  }
}
