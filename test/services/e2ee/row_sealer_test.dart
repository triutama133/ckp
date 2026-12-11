import 'package:catatan_keuangan_pintar/services/e2ee/group_cipher.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/row_sealer.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> tx() => {
  'id': 't1',
  'group_id': 'g1',
  'user_id': 'u1',
  'amount': 125000.5,
  'currency': 'IDR',
  'category': 'Food',
  'description': 'makan malam di Sate Pak Haji',
  'date': '2026-12-01T10:00:00.000Z',
  'is_income': false,
  'type': 'expense',
  'account_id': 'a1',
  'created_at': '2026-12-01T10:00:00.000Z',
  'updated_at': '2026-12-01T10:00:00.000Z',
  'version': 3,
};

void main() {
  test('sealing hides the sensitive columns and keeps the structure', () async {
    final key = await GroupCipher.newGroupKey();
    final sealed = await RowSealer.seal(
      table: 'transactions',
      row: tx(),
      groupKey: key,
      keyVersion: 2,
    );
    expect(RowSealer.isSealed(sealed), isTrue);
    expect(sealed['key_version'], 2);
    // readable structure
    for (final k in ['id', 'group_id', 'user_id', 'account_id', 'created_at']) {
      expect(sealed[k], tx()[k]);
    }
    // hidden content: nothing from the real row survives anywhere
    expect(sealed['amount'], 0);
    expect(sealed['description'], isNull);
    expect(sealed['category'], isNull);
    final all = sealed.values.map((v) => '$v').join('|');
    expect(all, isNot(contains('Sate')));
    expect(all, isNot(contains('125000')));
    expect(all, isNot(contains('Food')));
  });

  test('open restores the original row exactly', () async {
    final key = await GroupCipher.newGroupKey();
    final sealed = await RowSealer.seal(
      table: 'transactions',
      row: tx(),
      groupKey: key,
      keyVersion: 1,
    );
    final back = await RowSealer.open(
      table: 'transactions',
      row: sealed,
      groupKey: key,
    );
    expect(back, tx());
  });

  test('a row moved to another id, group or table cannot be opened', () async {
    final key = await GroupCipher.newGroupKey();
    final sealed = await RowSealer.seal(
      table: 'transactions',
      row: tx(),
      groupKey: key,
      keyVersion: 1,
    );
    for (final tampered in [
      {...sealed, 'id': 't2'},
      {...sealed, 'group_id': 'g2'},
      {...sealed, 'key_version': 2},
    ]) {
      expect(
        () =>
            RowSealer.open(table: 'transactions', row: tampered, groupKey: key),
        throwsA(isA<GroupCryptoException>()),
      );
    }
    expect(
      () => RowSealer.open(table: 'accounts', row: sealed, groupKey: key),
      throwsA(isA<GroupCryptoException>()),
    );
  });

  test('rows that were never sealed pass through unchanged', () async {
    final key = await GroupCipher.newGroupKey();
    final plain = tx();
    expect(RowSealer.isSealed(plain), isFalse);
    expect(
      await RowSealer.open(table: 'transactions', row: plain, groupKey: key),
      plain,
    );
  });

  test('NOT NULL columns get a neutral value, never the real one', () async {
    final key = await GroupCipher.newGroupKey();
    final cases = <String, Map<String, dynamic>>{
      'accounts': {
        'id': 'a',
        'group_id': 'g',
        'name': 'BCA Gaji',
        'balance': 5,
      },
      'categories': {
        'id': 'c',
        'group_id': 'g',
        'name': 'Rahasia',
        'type': 'income',
      },
      'goals': {
        'id': 'o',
        'group_id': 'g',
        'name': 'Rumah',
        'target_amount': 9,
      },
      'budgets': {
        'id': 'b',
        'group_id': 'g',
        'category': 'Food',
        'limit_amount': 7,
      },
      'recurring_rules': {
        'id': 'r',
        'group_id': 'g',
        'title': 'Kontrakan',
        'amount': 3,
        'next_due_date': '2026-12-31T00:00:00.000Z',
      },
      'messages': {'id': 'm', 'group_id': 'g', 'text': 'halo rahasia'},
      'gold_types': {'id': 'gt', 'group_id': 'g', 'name': 'Antam'},
    };
    for (final e in cases.entries) {
      final sealed = await RowSealer.seal(
        table: e.key,
        row: e.value,
        groupKey: key,
        keyVersion: 1,
      );
      final visible = sealed.entries
          .where((x) => x.key != 'enc')
          .map((x) => '${x.value}')
          .join('|');
      for (final secret in [
        'BCA Gaji',
        'Rahasia',
        'Rumah',
        'Food',
        'Kontrakan',
        'halo rahasia',
        'Antam',
      ]) {
        expect(
          visible,
          isNot(contains(secret)),
          reason: '${e.key} leaks $secret',
        );
      }
      expect(
        await RowSealer.open(table: e.key, row: sealed, groupKey: key),
        e.value,
        reason: e.key,
      );
    }
  });

  test('tables without Group content are not handled', () {
    expect(RowSealer.handles('transactions'), isTrue);
    expect(RowSealer.handles('users'), isFalse);
    expect(RowSealer.handles('group_members'), isFalse);
  });
}
