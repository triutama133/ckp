import 'package:catatan_keuangan_pintar/services/db_service.dart';

/// The same account can arrive twice (personal list plus a Group list); keep
/// the first of each id.
List<Account> normalizeAccounts(List<Account> input) {
  final unique = <String, Account>{};
  for (final acc in input) {
    unique.putIfAbsent(acc.id, () => acc);
  }
  return unique.values.toList();
}

/// Turns what the account picker returned into where the money really goes:
/// `(accountId, goalId)`.
///
/// - nothing picked, or the "Unassigned" placeholder: no account, keep the
///   goal the caller already had;
/// - a `saving_<goalId>` entry: no account, that goal;
/// - anything else: that account, keep the caller's goal.
(String? accountId, String? goalId) resolveAccountTarget(
  String? pickedId,
  String? fallbackGoalId,
) {
  if (pickedId == null || pickedId.isEmpty) return (null, fallbackGoalId);
  if (DBService.instance.isVirtualUnassignedAccountId(pickedId)) {
    return (null, fallbackGoalId);
  }
  if (pickedId.startsWith('saving_')) {
    return (null, pickedId.replaceFirst('saving_', ''));
  }
  return (pickedId, fallbackGoalId);
}
