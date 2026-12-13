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
        title: 'Laporan CoinVlo',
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

  group('PDF fonts', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('the bundled font draws euro, accents, Greek and Cyrillic', () async {
      final fonts = await PdfFonts.load();
      expect(fonts.regular, isNotNull);
      for (final ch in ['€', 'é', 'ñ', 'Ω', 'Я', '₹', '£']) {
        expect(fonts.supports(ch.runes.first), isTrue, reason: ch);
      }
      // Emoji and scripts the font lacks are dropped, not boxed.
      for (final ch in ['🍜', '日', 'ก']) {
        expect(fonts.supports(ch.runes.first), isFalse, reason: ch);
      }
    });

    test('the cleaner keeps what the font can draw', () async {
      final fonts = await PdfFonts.load();
      expect(pdfSafeForTest('Kopi €5 Привет 🍜', fonts), 'Kopi €5 Привет');
      // Without the font only Latin-1 is safe, as before.
      expect(pdfSafeForTest('Kopi €5 é'), 'Kopi 5 é');
    });

    test(
      'the PDF embeds the font and still builds with foreign text',
      () async {
        final bytes = await buildTransactionsPdfBytes(
          [
            _tx(
              id: '1',
              amount: 5,
              isIncome: false,
              type: 'expense',
              category: 'Café €',
              description: 'Привет 日本 🍜',
            ),
          ],
          title: 'Laporan',
          periodLabel: 'Desember 2026',
          spaceLabel: 'Pribadi',
        );
        expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
        expect(latin1.decode(bytes).contains('Roboto'), isTrue);
      },
    );
  });
}
