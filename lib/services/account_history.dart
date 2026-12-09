import 'package:catatan_keuangan_pintar/services/db_service.dart';

/// Whether [tx] belongs in the history of [account] on the Accounts screen.
///
/// - a normal account: entries saved to that account;
/// - the virtual "Belum Dialokasikan" account: entries with no account at all;
/// - a savings envelope (`saving_<goalId>`): entries of that goal.
bool txBelongsToAccount(TransactionModel tx, Account account) {
  final id = account.id;
  if (id.startsWith('saving_')) {
    return tx.goalId == id.substring('saving_'.length);
  }
  if (_isVirtual(id)) {
    final own = tx.accountId;
    return own == null || own.isEmpty || _isVirtual(own);
  }
  return tx.accountId == id;
}

bool _isVirtual(String id) =>
    id == DBService.virtualUnassignedAccountId ||
    id.startsWith('${DBService.virtualUnassignedAccountId}:');
