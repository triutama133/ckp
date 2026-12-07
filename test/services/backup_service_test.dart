import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';

void main() {
  group('LocalOnlySummary', () {
    test('is empty with nothing personal', () {
      expect(const LocalOnlySummary().isEmpty, isTrue);
    });

    test('says only what exists', () {
      expect(
        const LocalOnlySummary(transactions: 12, accounts: 2).describe(),
        '12 transaksi, 2 akun',
      );
      expect(const LocalOnlySummary(goals: 1).describe(), '1 target');
    });
  });

  group('buildBackupJson', () {
    test('keeps every row and says when it was made', () {
      final text = buildBackupJson(
        tables: {
          'transactions': [
            {
              'id': 't1',
              'amount': 35000.0,
              'description': 'makan siang',
              'goalId': null,
            },
          ],
          'accounts': [
            {
              'id': 'a1',
              'name': 'BCA',
              'balance': 1500000.0,
              'openingBalance': 1200000.0,
            },
          ],
        },
        createdAt: DateTime.utc(2026, 12, 8, 10, 30),
        dbVersion: 25,
      );
      final data = jsonDecode(text) as Map<String, dynamic>;
      expect(data['app'], 'catatan_keuangan_pintar');
      expect(data['dbVersion'], 25);
      expect(data['createdAt'], '2026-12-08T10:30:00.000Z');
      final tx = (data['tables']['transactions'] as List).single as Map;
      expect(tx['description'], 'makan siang');
      expect(tx['amount'], 35000.0);
      expect(tx['goalId'], isNull);
      expect(
        (data['tables']['accounts'] as List).single['openingBalance'],
        1200000.0,
      );
    });

    test('covers every table the app keeps data in', () {
      expect(
        backupTables,
        containsAll([
          'transactions',
          'accounts',
          'goals',
          'categories',
          'messages',
        ]),
      );
    });
  });
}
