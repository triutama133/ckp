/// Gold holding model for tracking gold ownership
class GoldHolding {
  final String id;
  final String typeId;
  final double grams;
  final double? purchasePrice; // Average purchase price per gram
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String? userId;
  final String scope; // 'personal'|'group'
  final String? groupId;
  final DateTime? deletedAt;

  GoldHolding({
    required this.id,
    required this.typeId,
    required this.grams,
    this.purchasePrice,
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
      'grams': grams,
      'purchasePrice': purchasePrice,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'userId': userId,
      'scope': scope,
      'groupId': groupId,
      'deletedAt': deletedAt?.millisecondsSinceEpoch,
    };
  }

  static GoldHolding fromMap(Map<String, Object?> m) {
    return GoldHolding(
      id: m['id'] as String,
      typeId: m['typeId'] as String,
      grams: (m['grams'] as num?)?.toDouble() ?? 0.0,
      purchasePrice: (m['purchasePrice'] as num?)?.toDouble(),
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

  /// Calculate total value based on current price
  double calculateValue(double currentPricePerGram) {
    return grams * currentPricePerGram;
  }

  /// Calculate profit/loss if purchase price is known
  double? calculateProfitLoss(double currentPricePerGram) {
    if (purchasePrice == null) return null;
    return (currentPricePerGram - purchasePrice!) * grams;
  }

  GoldHolding copyWith({
    String? id,
    String? typeId,
    double? grams,
    double? purchasePrice,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? userId,
    String? scope,
    String? groupId,
    DateTime? deletedAt,
  }) {
    return GoldHolding(
      id: id ?? this.id,
      typeId: typeId ?? this.typeId,
      grams: grams ?? this.grams,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      userId: userId ?? this.userId,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
