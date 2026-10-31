/// Invite token model for group invitations
class GroupInvite {
  final String id;
  final String groupId;
  final String token;
  final String createdBy;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final DateTime? usedAt;

  GroupInvite({
    required this.id,
    required this.groupId,
    required this.token,
    required this.createdBy,
    required this.createdAt,
    this.expiresAt,
    this.usedAt,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'groupId': groupId,
      'token': token,
      'createdBy': createdBy,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'expiresAt': expiresAt?.millisecondsSinceEpoch,
      'usedAt': usedAt?.millisecondsSinceEpoch,
    };
  }

  static GroupInvite fromMap(Map<String, Object?> m) {
    return GroupInvite(
      id: m['id'] as String,
      groupId: m['groupId'] as String,
      token: m['token'] as String,
      createdBy: m['createdBy'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      expiresAt: m['expiresAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['expiresAt'] as int)
          : null,
      usedAt: m['usedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['usedAt'] as int)
          : null,
    );
  }

  /// Check if invite is expired
  bool get isExpired =>
      expiresAt != null && expiresAt!.isBefore(DateTime.now());

  /// Check if invite is used
  bool get isUsed => usedAt != null;

  /// Check if invite is valid (not expired and not used)
  bool get isValid => !isExpired && !isUsed;

  GroupInvite copyWith({
    String? id,
    String? groupId,
    String? token,
    String? createdBy,
    DateTime? createdAt,
    DateTime? expiresAt,
    DateTime? usedAt,
  }) {
    return GroupInvite(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      token: token ?? this.token,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      usedAt: usedAt ?? this.usedAt,
    );
  }
}
