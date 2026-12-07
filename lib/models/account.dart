/// Account model for financial accounts (Bank, Cash, E-Wallet, etc.)
class Account {
  final String id;
  final String name;
  final String type; // 'bank'|'cash'|'ewallet'|'credit_card'|'virtual'
  final String? icon; // icon name or emoji
  final double balance;

  /// What the account held before any recorded transaction, plus manual
  /// adjustments. The balance is always opening + income - expense, so
  /// recalculating never wipes it.
  final double openingBalance;
  final String? color; // hex color
  final DateTime createdAt;
  final DateTime? deletedAt;
  final String scope; // 'personal'|'shared'
  final String? groupId; // for group accounts

  Account({
    required this.id,
    required this.name,
    required this.type,
    this.icon,
    this.balance = 0.0,
    this.openingBalance = 0.0,
    this.color,
    required this.createdAt,
    this.deletedAt,
    this.scope = 'personal',
    this.groupId,
  });

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'icon': icon,
      'balance': balance,
      'openingBalance': openingBalance,
      'color': color,
      'createdAt': createdAt.millisecondsSinceEpoch,
      'deletedAt': deletedAt?.millisecondsSinceEpoch,
      'scope': scope,
      'groupId': groupId,
    };
  }

  static Account fromMap(Map<String, Object?> m) {
    return Account(
      id: m['id'] as String,
      name: m['name'] as String,
      type: m['type'] as String,
      icon: m['icon'] as String?,
      balance: (m['balance'] as num?)?.toDouble() ?? 0.0,
      openingBalance: (m['openingBalance'] as num?)?.toDouble() ?? 0.0,
      color: m['color'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      deletedAt: m['deletedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(m['deletedAt'] as int)
          : null,
      scope: (m['scope'] as String?) ?? 'personal',
      groupId: m['groupId'] as String?,
    );
  }

  Account copyWith({
    String? id,
    String? name,
    String? type,
    String? icon,
    double? balance,
    double? openingBalance,
    String? color,
    DateTime? createdAt,
    DateTime? deletedAt,
    String? scope,
    String? groupId,
  }) {
    return Account(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      icon: icon ?? this.icon,
      balance: balance ?? this.balance,
      openingBalance: openingBalance ?? this.openingBalance,
      color: color ?? this.color,
      createdAt: createdAt ?? this.createdAt,
      deletedAt: deletedAt ?? this.deletedAt,
      scope: scope ?? this.scope,
      groupId: groupId ?? this.groupId,
    );
  }
}
