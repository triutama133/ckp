/// Recurring / planned transaction rule (bills, subscriptions, salary).
class RecurringRule {
  final String id;
  final String title;
  final double amount;
  final String type; // 'expense' | 'income'
  final String? category;
  final String? accountId;
  final String frequency; // 'weekly' | 'monthly' | 'yearly'
  final DateTime nextDueDate;
  final bool isActive;
  final bool autoCreate;
  final String scope; // 'personal' | 'group'
  final String? groupId;
  final String? userId;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;
  final int version;

  const RecurringRule({
    required this.id,
    required this.title,
    required this.amount,
    this.type = 'expense',
    this.category,
    this.accountId,
    this.frequency = 'monthly',
    required this.nextDueDate,
    this.isActive = true,
    this.autoCreate = false,
    this.scope = 'personal',
    this.groupId,
    this.userId,
    required this.createdAt,
    this.updatedAt,
    this.deletedAt,
    this.version = 1,
  });

  bool get isIncome => type == 'income';

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'amount': amount,
      'type': type,
      'category': category,
      'accountId': accountId,
      'frequency': frequency,
      'nextDueDate': nextDueDate.millisecondsSinceEpoch,
      'isActive': isActive ? 1 : 0,
      'autoCreate': autoCreate ? 1 : 0,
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

  static bool _parseBool(Object? v, {required bool fallback}) {
    if (v == null) return fallback;
    if (v is bool) return v;
    if (v is num) return v != 0;
    return fallback;
  }

  static RecurringRule fromMap(Map<String, Object?> m) {
    return RecurringRule(
      id: (m['id'] ?? '').toString(),
      title: (m['title'] ?? '').toString(),
      amount: (m['amount'] as num?)?.toDouble() ?? 0.0,
      type: (m['type'] as String?) ?? 'expense',
      category: m['category'] as String?,
      accountId: (m['accountId'] ?? m['account_id']) as String?,
      frequency: (m['frequency'] as String?) ?? 'monthly',
      nextDueDate:
          _parseDate(m['nextDueDate'] ?? m['next_due_date']) ?? DateTime.now(),
      isActive: _parseBool(m['isActive'] ?? m['is_active'], fallback: true),
      autoCreate: _parseBool(
        m['autoCreate'] ?? m['auto_create'],
        fallback: false,
      ),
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

  RecurringRule copyWith({
    String? id,
    String? title,
    double? amount,
    String? type,
    String? category,
    String? accountId,
    String? frequency,
    DateTime? nextDueDate,
    bool? isActive,
    bool? autoCreate,
    String? scope,
    String? groupId,
    String? userId,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    int? version,
  }) {
    return RecurringRule(
      id: id ?? this.id,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      type: type ?? this.type,
      category: category ?? this.category,
      accountId: accountId ?? this.accountId,
      frequency: frequency ?? this.frequency,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      isActive: isActive ?? this.isActive,
      autoCreate: autoCreate ?? this.autoCreate,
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
