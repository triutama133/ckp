/// Monthly spending limit for a category within a space (Pribadi or group).
class Budget {
  final String id;
  final String category;
  final double limitAmount;
  final String period; // 'monthly'
  final double alertThreshold; // e.g. 0.8 = warn at 80%
  final String scope; // 'personal' | 'group'
  final String? groupId;
  final String? userId;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  final int version;

  const Budget({
    required this.id,
    required this.category,
    required this.limitAmount,
    this.period = 'monthly',
    this.alertThreshold = 0.8,
    this.scope = 'personal',
    this.groupId,
    this.userId,
    required this.createdAt,
    this.updatedAt,
    this.deletedAt,
    this.version = 1,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'category': category,
      'limitAmount': limitAmount,
      'period': period,
      'alertThreshold': alertThreshold,
      'scope': scope,
      'groupId': groupId,
      'userId': userId,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'updatedAt': updatedAt?.millisecondsSinceEpoch,
      'deletedAt': deletedAt?.millisecondsSinceEpoch,
      'version': version,
    };
  }

  static DateTime? _parseDate(Object? v) {
    if (v == null) return null;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    return DateTime.tryParse(v.toString())?.toLocal();
  }

  static Budget fromMap(Map<String, Object?> m) {
    return Budget(
      id: (m['id'] ?? '').toString(),
      category: (m['category'] ?? '').toString(),
      limitAmount:
          ((m['limitAmount'] ?? m['limit_amount']) as num?)?.toDouble() ?? 0.0,
      period: (m['period'] as String?) ?? 'monthly',
      alertThreshold:
          ((m['alertThreshold'] ?? m['alert_threshold']) as num?)?.toDouble() ??
          0.8,
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: (m['groupId'] ?? m['group_id']) as String?,
      userId: (m['userId'] ?? m['user_id']) as String?,
      createdAt:
          _parseDate(m['createdAt'] ?? m['created_at']) ?? DateTime.now(),
      updatedAt: _parseDate(m['updatedAt'] ?? m['updated_at']),
      deletedAt: _parseDate(m['deletedAt'] ?? m['deleted_at']),
      version: (m['version'] as num?)?.toInt() ?? 1,
    );
  }

  Budget copyWith({
    String? id,
    String? category,
    double? limitAmount,
    String? period,
    double? alertThreshold,
    String? scope,
    String? groupId,
    String? userId,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    int? version,
  }) {
    return Budget(
      id: id ?? this.id,
      category: category ?? this.category,
      limitAmount: limitAmount ?? this.limitAmount,
      period: period ?? this.period,
      alertThreshold: alertThreshold ?? this.alertThreshold,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      userId: userId ?? this.userId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      version: version ?? this.version,
    );
  }
}
