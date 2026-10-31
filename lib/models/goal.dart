/// Goal model for savings targets
class Goal {
  final String id;
  final String name;
  final String? description;
  final double targetAmount;
  final double currentAmount;
  final DateTime? targetDate;
  final String? icon;
  final String? color;
  final DateTime createdAt;
  final DateTime? completedAt;
  final bool isActive;
  final String scope; // 'personal' | 'group'
  final String? groupId; // when scope is group
  final String? accountId; // linked bank account

  Goal({
    required this.id,
    required this.name,
    this.description,
    required this.targetAmount,
    this.currentAmount = 0.0,
    this.targetDate,
    this.icon,
    this.color,
    required this.createdAt,
    this.completedAt,
    this.isActive = true,
    this.scope = 'personal',
    this.groupId,
    this.accountId,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'targetAmount': targetAmount,
      'currentAmount': currentAmount,
      'targetDate': targetDate?.millisecondsSinceEpoch,
      'icon': icon,
      'color': color,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'completedAt': completedAt?.millisecondsSinceEpoch,
      'isActive': isActive ? 1 : 0,
      'scope': scope,
      'groupId': groupId,
      'accountId': accountId,
    };
  }

  static Goal fromMap(Map<String, Object?> m) {
    return Goal(
      id: m['id'] as String,
      name: m['name'] as String,
      description: m['description'] as String?,
      targetAmount: (m['targetAmount'] as num).toDouble(),
      currentAmount: (m['currentAmount'] as num?)?.toDouble() ?? 0.0,
      targetDate: m['targetDate'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['targetDate'] as int)
          : null,
      icon: m['icon'] as String?,
      color: m['color'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      completedAt: m['completedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['completedAt'] as int)
          : null,
      isActive: (m['isActive'] as int?) == 1,
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: m['groupId'] as String?,
      accountId: m['accountId'] as String?,
    );
  }

  /// Calculate progress percentage (0-100)
  double get progressPercentage =>
      targetAmount > 0 ? (currentAmount / targetAmount * 100).clamp(0, 100) : 0;

  /// Check if goal is completed
  bool get isCompleted => currentAmount >= targetAmount;

  Goal copyWith({
    String? id,
    String? name,
    String? description,
    double? targetAmount,
    double? currentAmount,
    DateTime? targetDate,
    String? icon,
    String? color,
    DateTime? createdAt,
    DateTime? completedAt,
    bool? isActive,
    String? scope,
    String? groupId,
    String? accountId,
  }) {
    return Goal(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      targetAmount: targetAmount ?? this.targetAmount,
      currentAmount: currentAmount ?? this.currentAmount,
      targetDate: targetDate ?? this.targetDate,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      createdAt: createdAt ?? this.createdAt,
      completedAt: completedAt ?? this.completedAt,
      isActive: isActive ?? this.isActive,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      accountId: accountId ?? this.accountId,
    );
  }
}
