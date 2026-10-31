/// Gold type model for different gold products
class GoldType {
  final String id;
  final String name;
  final double pricePerGram;
  final String currency;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String? userId;
  final String scope; // 'personal'|'group'
  final String? groupId;
  final DateTime? deletedAt;

  GoldType({
    required this.id,
    required this.name,
    required this.pricePerGram,
    this.currency = 'IDR',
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
      'name': name,
      'pricePerGram': pricePerGram,
      'currency': currency,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'userId': userId,
      'scope': scope,
      'groupId': groupId,
      'deletedAt': deletedAt?.millisecondsSinceEpoch,
    };
  }

  static GoldType fromMap(Map<String, Object?> m) {
    return GoldType(
      id: m['id'] as String,
      name: m['name'] as String,
      pricePerGram: (m['pricePerGram'] as num?)?.toDouble() ?? 0.0,
      currency: (m['currency'] as String?) ?? 'IDR',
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

  GoldType copyWith({
    String? id,
    String? name,
    double? pricePerGram,
    String? currency,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? userId,
    String? scope,
    String? groupId,
    DateTime? deletedAt,
  }) {
    return GoldType(
      id: id ?? this.id,
      name: name ?? this.name,
      pricePerGram: pricePerGram ?? this.pricePerGram,
      currency: currency ?? this.currency,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      userId: userId ?? this.userId,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
