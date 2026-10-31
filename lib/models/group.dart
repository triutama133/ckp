/// Group model for family/team financial collaboration
class Group {
  final String id;
  final String name;
  final String? description;
  final String? icon;
  final DateTime createdAt;
  final String createdBy;

  Group({
    required this.id,
    required this.name,
    this.description,
    this.icon,
    required this.createdAt,
    required this.createdBy,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'icon': icon,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'createdBy': createdBy,
    };
  }

  static Group fromMap(Map<String, Object?> m) {
    return Group(
      id: m['id'] as String,
      name: m['name'] as String,
      description: m['description'] as String?,
      icon: m['icon'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      createdBy: m['createdBy'] as String,
    );
  }

  Group copyWith({
    String? id,
    String? name,
    String? description,
    String? icon,
    DateTime? createdAt,
    String? createdBy,
  }) {
    return Group(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      icon: icon ?? this.icon,
      createdAt: createdAt ?? this.createdAt,
      createdBy: createdBy ?? this.createdBy,
    );
  }
}
