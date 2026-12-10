import 'package:catatan_keuangan_pintar/services/db_service.dart';

/// Real accounts of the current space, most used first, for the "Pilih akun"
/// buttons shown after Chat saves an entry that named no account.
///
/// "Most used" is counted over the last [lookback] entries of that space.
/// Savings envelopes and the "not assigned" placeholder are never suggested.
Future<List<Account>> suggestAccounts({
  String? groupId,
  int limit = 4,
  int lookback = 150,
}) async {
  final all = await DBService.instance.getAccounts();
  final inSpace = all.where(
    (a) =>
        !a.id.startsWith('saving_') &&
        !DBService.instance.isVirtualUnassignedAccountId(a.id) &&
        (groupId == null
            ? (a.scope == 'personal' || a.groupId == null)
            : (a.scope == 'group' && a.groupId == groupId)),
  );
  final recent = await DBService.instance.getRecentTransactions(
    lookback,
    groupId: groupId,
  );
  final used = <String, int>{};
  for (final t in recent) {
    final id = t.accountId;
    if (id != null && id.isNotEmpty) used[id] = (used[id] ?? 0) + 1;
  }
  final ranked = inSpace.toList()
    ..sort((a, b) {
      final byUse = (used[b.id] ?? 0).compareTo(used[a.id] ?? 0);
      return byUse != 0
          ? byUse
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return ranked.take(limit).toList();
}

/// Whether an entry just saved should get the account buttons.
bool needsAccountChoice(TransactionModel tx) =>
    (tx.accountId == null || tx.accountId!.isEmpty) &&
    tx.goalId == null &&
    (tx.type == 'expense' || tx.type == 'income' || tx.type == null);
