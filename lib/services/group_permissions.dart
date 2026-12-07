/// Thrown when the server refuses a group reset because the caller is not
/// the group's owner or an admin.
class GroupResetForbidden implements Exception {
  @override
  String toString() =>
      'Hanya pemilik atau admin grup yang bisa mereset dompet grup.';
}

/// Only an owner or an admin may wipe a group's shared data. Mirrors the check
/// in the `group_reset` Edge Function, which is the one that really enforces it.
bool canResetGroup(String? role) => role == 'owner' || role == 'admin';
