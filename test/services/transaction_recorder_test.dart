import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';

TransactionModel tx({
  required bool isIncome,
  String? type,
  double amount = 50000,
}) {
  return TransactionModel(
    id: 't',
    amount: amount,
    currency: 'IDR',
    date: DateTime(2026, 1, 1),
    createdAt: DateTime(2026, 1, 1),
    isIncome: isIncome,
    type: type,
  );
}

void main() {
  group('balanceDelta', () {
    test('money in adds to the account', () {
      expect(balanceDelta(tx(isIncome: true, type: 'income')), 50000);
    });

    test('money out takes from the account', () {
      expect(balanceDelta(tx(isIncome: false, type: 'expense')), -50000);
    });

    test('saving and investment leave the account like an expense', () {
      expect(balanceDelta(tx(isIncome: false, type: 'saving')), -50000);
      expect(balanceDelta(tx(isIncome: false, type: 'investment')), -50000);
    });

    test('the two transfer legs cancel out across accounts', () {
      final out = balanceDelta(tx(isIncome: false, type: 'transfer_out'));
      final into = balanceDelta(tx(isIncome: true, type: 'transfer_in'));
      expect(out + into, 0);
    });
  });
}
