/// Category model for user-manageable transaction categories
class Category {
  final String id;
  final String name;
  final String type; // 'income'|'expense'|'saving'|'investment'
  final String keywords; // comma-separated keywords
  final String scope; // 'personal'|'group'
  final String? groupId; // for group categories
  final DateTime createdAt;

  Category({
    required this.id,
    required this.name,
    required this.type,
    this.keywords = '',
    this.scope = 'personal',
    this.groupId,
    required this.createdAt,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'keywords': keywords,
      'scope': scope,
      'groupId': groupId,
      'createdAt': createdAt.millisecondsSinceEpoch,
    };
  }

  static Category fromMap(Map<String, Object?> m) {
    return Category(
      id: m['id'] as String,
      name: m['name'] as String,
      type: m['type'] as String,
      keywords: (m['keywords'] as String?) ?? '',
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: m['groupId'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
    );
  }

  Category copyWith({
    String? id,
    String? name,
    String? type,
    String? keywords,
    String? scope,
    String? groupId,
    DateTime? createdAt,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      keywords: keywords ?? this.keywords,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
