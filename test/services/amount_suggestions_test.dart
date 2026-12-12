import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/amount_suggestions.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

TransactionModel tx(double amount, String description, {String? category}) =>
    TransactionModel(
      id: '${description}_$amount',
      amount: amount,
      currency: 'IDR',
      category: category,
      description: description,
      date: DateTime(2026, 12, 1),
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  // Newest first, as the database returns them.
  final history = [
    tx(100000, 'token listrik', category: 'Bills'),
    tx(50000, 'token listrik', category: 'Bills'),
    tx(100000, 'bayar token listrik', category: 'Bills'),
    tx(25000, 'makan siang', category: 'Food & Drinks'),
    tx(75000, 'token listrik pln', category: 'Bills'),
  ];

  test('the amounts paid before for the same words, most common first', () {
    expect(amountsFor('beli token listrik', history), [100000, 50000, 75000]);
  });

  test('newest first among amounts that are equally common', () {
    expect(amountsFor('token listrik', history, limit: 2), [100000, 50000]);
  });

  test('words that were never used suggest nothing', () {
    expect(amountsFor('beli sepatu', history), isEmpty);
    expect(amountsFor('beli', history), isEmpty);
    expect(amountsFor('', history), isEmpty);
  });

  test('a category word counts too', () {
    expect(amountsFor('tagihan bills', history).first, 100000);
  });

  test('transfers and empty amounts are never suggested', () {
    final h = [
      TransactionModel(
        id: 't',
        amount: 500000,
        currency: 'IDR',
        category: 'Transfer',
        description: 'Transfer ke BRI',
        date: DateTime(2026, 12, 1),
        createdAt: DateTime(2026, 12, 1),
        type: 'transfer_out',
      ),
    ];
    expect(amountsFor('transfer bri', h), isEmpty);
  });
}
