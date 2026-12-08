import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/models/transaction.dart';
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';

TransactionModel _tx({
  required String id,
  required double amount,
  required bool isIncome,
  String? type,
  String? category,
  String? description,
  String? accountId,
  String? groupId,
  DateTime? date,
}) {
  final d = date ?? DateTime(2026, 12, 8, 10, 30);
  return TransactionModel(
    id: id,
    amount: amount,
    currency: 'IDR',
    category: category,
    description: description,
    date: d,
    createdAt: d,
    isIncome: isIncome,
    type: type,
    accountId: accountId,
    groupId: groupId,
  );
}

void main() {
  group('buildTransactionsCsv', () {
    test('formats headers, mapped names, escaping, and formula safety', () {
      final csv = buildTransactionsCsv(
        [
          _tx(
            id: '1',
            amount: 5000000,
            isIncome: true,
            type: 'income',
            category: 'Gaji',
            description: 'Gaji Desember',
            accountId: 'acc_bca',
          ),
          _tx(
            id: '2',
            amount: 35000,
            isIncome: false,
            type: 'expense',
            category: 'Makanan, Minuman',
            description: '=SUM(A1:A2) "bakso"',
            accountId: null,
            groupId: 'grp_1',
          ),
        ],
        accountNames: {'acc_bca': 'BCA'},
        groupNames: {'grp_1': 'Keluarga'},
      );

      final lines = csv.trim().split('\r\n');
      expect(lines, hasLength(3));
      expect(
        lines[0],
        'Tanggal,Waktu,Tipe,Kategori,Akun,Catatan,Jumlah,Mata Uang,Ruang',
      );
      expect(
        lines[1],
        '2026-12-08,10:30,Pemasukan,Gaji,BCA,Gaji Desember,5000000,IDR,Pribadi',
      );
      expect(
        lines[2],
        '2026-12-08,10:30,Pengeluaran,"Makanan, Minuman",Belum Dialokasikan,"\'=SUM(A1:A2) ""bakso""",-35000,IDR,Keluarga',
      );
    });
  });

  group('buildTransactionsPdfBytes', () {
    test('generates a valid PDF document including emoji-safe notes', () async {
      final bytes = await buildTransactionsPdfBytes(
        [
          _tx(
            id: '1',
            amount: 1000000,
            isIncome: true,
            type: 'income',
            category: 'Gaji',
            description: 'Bonus',
            accountId: 'acc_bca',
          ),
          _tx(
            id: '2',
            amount: 45000,
            isIncome: false,
            type: 'expense',
            category: 'Makanan 🍜',
            description: 'Ramen',
            accountId: 'acc_bca',
          ),
          _tx(
            id: '3',
            amount: 200000,
            isIncome: true,
            type: 'transfer_in',
            category: 'Transfer',
            description: 'Pindah dompet',
            accountId: 'acc_bca',
          ),
        ],
        title: 'Laporan Catatan Keuangan Pintar',
        periodLabel: 'Desember 2026',
        spaceLabel: 'Pribadi',
        accountNames: {'acc_bca': 'BCA'},
        generatedAt: DateTime(2026, 12, 8, 12, 0),
      );

      expect(bytes.length, greaterThan(500));
      // PDF files always start with "%PDF-"
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    });

    test('handles empty transaction list cleanly', () async {
      final bytes = await buildTransactionsPdfBytes(
        const [],
        title: 'Laporan Kosong',
        periodLabel: 'Desember 2026',
        spaceLabel: 'Pribadi',
      );
      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    });
  });
}
