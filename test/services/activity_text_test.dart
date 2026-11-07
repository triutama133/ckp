import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/activity_text.dart';

void main() {
  group('transactionActivityBody', () {
    test('expense with category', () {
      expect(
        transactionActivityBody('Budi', {
          'amount': 35000,
          'is_income': false,
          'type': 'expense',
          'category': 'Makanan',
        }),
        'Budi mencatat pengeluaran Rp 35.000 · Makanan',
      );
    });

    test('income, saving and withdrawals read naturally', () {
      expect(
        transactionActivityBody('Sari', {
          'amount': 7000000,
          'is_income': true,
          'type': 'income',
        }),
        'Sari mencatat pemasukan Rp 7.000.000',
      );
      expect(
        transactionActivityBody('Sari', {
          'amount': 500000,
          'type': 'saving',
          'category': 'Dana Darurat',
        }),
        'Sari mencatat tabungan Rp 500.000 · Dana Darurat',
      );
      expect(
        transactionActivityBody('Sari', {
          'amount': 100000,
          'type': 'saving_out',
        }),
        'Sari mencatat tarik tabungan Rp 100.000',
      );
    });

    test('skips helper rows, deletions and empty amounts', () {
      expect(
        transactionActivityBody('A', {'amount': 1000, 'type': 'transfer_in'}),
        isNull,
      );
      expect(
        transactionActivityBody('A', {
          'amount': 1000,
          'deleted_at': '2026-11-01T00:00:00Z',
        }),
        isNull,
      );
      expect(transactionActivityBody('A', {'amount': 0}), isNull);
      expect(transactionActivityBody('A', {}), isNull);
    });

    test('blank category is left out', () {
      expect(
        transactionActivityBody('A', {'amount': 1000, 'category': '  '}),
        'A mencatat pengeluaran Rp 1.000',
      );
    });
  });

  group('messageActivityBody', () {
    test('shows the sender and text', () {
      expect(
        messageActivityBody('Budi', {'text': 'jangan lupa bayar listrik'}),
        'Budi: jangan lupa bayar listrik',
      );
    });

    test('skips bot replies, empty and deleted messages', () {
      expect(
        messageActivityBody('Bot', {'text': '✓ Tercatat', 'is_system': true}),
        isNull,
      );
      expect(messageActivityBody('A', {'text': '   '}), isNull);
      expect(
        messageActivityBody('A', {'text': 'x', 'deleted_at': 'now'}),
        isNull,
      );
    });

    test('long messages are truncated', () {
      final out = messageActivityBody('A', {'text': 'x' * 200})!;
      expect(out.length, lessThan(90));
      expect(out.endsWith('...'), isTrue);
    });
  });

  group('goldActivityBody', () {
    test('buy and sell read naturally', () {
      expect(
        goldActivityBody('Sari', {
          'tx_type': 'buy',
          'grams': 2.5,
          'total_value': 3500000,
        }),
        'Sari membeli emas 2,5 gram · Rp 3.500.000',
      );
      expect(
        goldActivityBody('Sari', {'tx_type': 'sell', 'grams': 1}),
        'Sari menjual emas 1 gram',
      );
    });

    test('deleted or empty rows stay silent', () {
      expect(
        goldActivityBody('Sari', {
          'grams': 1,
          'deleted_at': '2026-11-07T00:00:00Z',
        }),
        isNull,
      );
      expect(goldActivityBody('Sari', {'grams': 0}), isNull);
    });
  });
}
