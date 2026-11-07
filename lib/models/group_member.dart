/// Group member model tracking membership, role, and status
class GroupMember {
  final String id;
  final String groupId;
  final String userId;
  final String? fullName;
  final String? email;
  final String role; // 'owner'|'admin'|'member'
  final String status; // 'invited'|'accepted'|'left'
  final DateTime? joinedAt;

  GroupMember({
    required this.id,
    required this.groupId,
    required this.userId,
    this.fullName,
    this.email,
    this.role = 'member',
    this.status = 'invited',
    this.joinedAt,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'groupId': groupId,
      'userId': userId,
      'role': role,
      'status': status,
      'joinedAt': joinedAt?.millisecondsSinceEpoch,
    };
  }

  static GroupMember fromMap(Map<String, Object?> m) {
    // Support both camelCase (local DB) and snake_case (Supabase)
    final groupId = (m['groupId'] ?? m['group_id']) as String;
    final userId = (m['userId'] ?? m['user_id']) as String;
    final joinedAtValue = m['joinedAt'] ?? m['joined_at'];
    final fullName = (m['fullName'] ?? m['full_name']) as String?;

    return GroupMember(
      id: m['id'] as String,
      groupId: groupId,
      userId: userId,
      fullName: fullName,
      email: m['email'] as String?,
      role: (m['role'] as String?) ?? 'member',
      status: (m['status'] as String?) ?? 'invited',
      joinedAt: joinedAtValue != null
          ? (joinedAtValue is int
                ? DateTime.fromMillisecondsSinceEpoch(joinedAtValue)
                : DateTime.parse(joinedAtValue as String).toLocal())
          : null,
    );
  }

  /// Check if member is owner
  bool get isOwner => role == 'owner';

  /// Check if member is admin or owner
  bool get isAdminOrOwner => role == 'admin' || role == 'owner';

  /// Check if invitation is accepted
  bool get isAccepted => status == 'accepted';

  /// Check if invitation is pending
  bool get isPending => status == 'invited';

  GroupMember copyWith({
    String? id,
    String? groupId,
    String? userId,
    String? fullName,
    String? email,
    String? role,
    String? status,
    DateTime? joinedAt,
  }) {
    return GroupMember(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      userId: userId ?? this.userId,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      role: role ?? this.role,
      status: status ?? this.status,
      joinedAt: joinedAt ?? this.joinedAt,
    );
  }
}
