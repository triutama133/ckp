import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

String _txTypeLabel(TransactionModel tx) {
  return switch (tx.type) {
    'transfer_in' => tr('Transfer Masuk', 'Transfer In'),
    'transfer_out' => tr('Transfer Keluar', 'Transfer Out'),
    'saving' => tr('Tabungan', 'Savings'),
    'saving_out' => tr('Tarik Tabungan', 'Savings Withdrawal'),
    'investment' => tr('Investasi', 'Investment'),
    'investment_out' => tr('Jual Investasi', 'Investment Sale'),
    _ => tx.isIncome ? tr('Pemasukan', 'Income') : tr('Pengeluaran', 'Expense'),
  };
}

String _csvCell(Object? value, {bool isText = true}) {
  var s = (value ?? '').toString();
  if (isText && s.isNotEmpty) {
    final first = s[0];
    // Prevent spreadsheet formula injection when opened in Excel/Sheets.
    if (first == '=' || first == '+' || first == '-' || first == '@') {
      s = "'$s";
    }
  }
  final needsQuotes =
      s.contains(',') ||
      s.contains('"') ||
      s.contains('\n') ||
      s.contains('\r');
  if (!needsQuotes) return s;
  return '"${s.replaceAll('"', '""')}"';
}

/// Built-in PDF Helvetica only supports Latin-1; replace emojis/unsupported
/// runes cleanly so PDFs never show missing-glyph boxes.
String _pdfSafe(String text) {
  final buf = StringBuffer();
  for (final r in text.runes) {
    if (r == 0x0A || r == 0x0D || (r >= 0x20 && r <= 0xFF)) {
      buf.writeCharCode(r);
    }
  }
  return buf.toString().trim();
}

/// Builds an RFC-4180 CSV report (UTF-8) for [transactions].
String buildTransactionsCsv(
  List<TransactionModel> transactions, {
  Map<String, String> accountNames = const {},
  Map<String, String> groupNames = const {},
}) {
  final dateFmt = DateFormat('yyyy-MM-dd');
  final timeFmt = DateFormat('HH:mm');
  final lines = <String>[
    [
      tr('Tanggal', 'Date'),
      tr('Waktu', 'Time'),
      tr('Tipe', 'Type'),
      tr('Kategori', 'Category'),
      tr('Akun', 'Account'),
      tr('Catatan', 'Note'),
      tr('Jumlah', 'Amount'),
      tr('Mata Uang', 'Currency'),
      tr('Ruang', 'Space'),
    ].map((h) => _csvCell(h)).join(','),
  ];

  for (final tx in transactions) {
    final accName = tx.accountId == null || tx.accountId!.isEmpty
        ? tr('Belum Dialokasikan', 'Unassigned')
        : (accountNames[tx.accountId!] ?? tx.accountId!);
    final spaceName = tx.groupId == null || tx.groupId!.isEmpty
        ? tr('Pribadi', 'Personal')
        : (groupNames[tx.groupId!] ?? tx.groupId!);
    final signedAmount = tx.isIncome ? tx.amount : -tx.amount;
    final amountStr = (signedAmount % 1 == 0)
        ? signedAmount.toStringAsFixed(0)
        : signedAmount.toStringAsFixed(2);

    lines.add(
      [
        _csvCell(dateFmt.format(tx.date), isText: false),
        _csvCell(timeFmt.format(tx.date), isText: false),
        _csvCell(_txTypeLabel(tx)),
        _csvCell(tx.category ?? '-'),
        _csvCell(accName),
        _csvCell(tx.description ?? ''),
        _csvCell(amountStr, isText: false),
        _csvCell(tx.currency),
        _csvCell(spaceName),
      ].join(','),
    );
  }
  return '${lines.join('\r\n')}\r\n';
}

/// Builds a printable multi-page PDF statement for [transactions].
Future<Uint8List> buildTransactionsPdfBytes(
  List<TransactionModel> transactions, {
  required String title,
  required String periodLabel,
  required String spaceLabel,
  Map<String, String> accountNames = const {},
  DateTime? generatedAt,
}) async {
  final doc = pw.Document();
  final dtFmt = DateFormat('dd/MM/yyyy');
  final nowStr = DateFormat(
    'dd/MM/yyyy HH:mm',
  ).format(generatedAt ?? DateTime.now());

  double totalIncome = 0;
  double totalExpense = 0;
  final expenseByCat = <String, double>{};

  for (final tx in transactions) {
    if (countsAsIncome(
      isIncome: tx.isIncome,
      type: tx.type,
      goalId: tx.goalId,
    )) {
      totalIncome += tx.amount;
    }
    if (countsAsExpense(
      isIncome: tx.isIncome,
      type: tx.type,
      goalId: tx.goalId,
    )) {
      totalExpense += tx.amount;
      final cat = _pdfSafe(tx.category ?? 'Lainnya');
      final key = cat.isEmpty ? 'Lainnya' : cat;
      expenseByCat[key] = (expenseByCat[key] ?? 0) + tx.amount;
    }
  }

  final topExpenseCats = expenseByCat.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final net = totalIncome - totalExpense;

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Halaman ${ctx.pageNumber} dari ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
        ),
      ),
      build: (ctx) => [
        pw.Text(
          _pdfSafe(title),
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          _pdfSafe(
            'Ruang: $spaceLabel  |  Periode: $periodLabel  |  Dicetak: $nowStr',
          ),
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 14),
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: PdfColors.grey100,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              _pdfMetric(tr('Pemasukan', 'Income'), formatRupiah(totalIncome)),
              _pdfMetric(
                tr('Pengeluaran', 'Expense'),
                formatRupiah(totalExpense),
              ),
              _pdfMetric(tr('Selisih', 'Net'), formatRupiah(net)),
              _pdfMetric(
                tr('Transaksi', 'Transactions'),
                '${transactions.length}',
              ),
            ],
          ),
        ),
        if (topExpenseCats.isNotEmpty) ...[
          pw.SizedBox(height: 16),
          pw.Text(
            tr(
              'Ringkasan Pengeluaran per Kategori',
              'Expense Breakdown by Category',
            ),
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            headers: [
              tr('Kategori', 'Category'),
              'Total',
              tr('Porsi', 'Share'),
            ],
            data: [
              for (final e in topExpenseCats.take(10))
                [
                  e.key,
                  formatRupiah(e.value),
                  totalExpense > 0
                      ? '${(e.value / totalExpense * 100).toStringAsFixed(1)}%'
                      : '0%',
                ],
            ],
          ),
        ],
        pw.SizedBox(height: 16),
        pw.Text(
          tr('Daftar Transaksi', 'Transaction List'),
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        if (transactions.isEmpty)
          pw.Text(
            tr(
              'Tidak ada transaksi pada periode ini.',
              'No transactions in this period.',
            ),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
          )
        else
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            columnWidths: {
              0: const pw.FlexColumnWidth(1.3),
              1: const pw.FlexColumnWidth(1.5),
              2: const pw.FlexColumnWidth(1.6),
              3: const pw.FlexColumnWidth(2.4),
              4: const pw.FlexColumnWidth(1.4),
              5: const pw.FlexColumnWidth(1.6),
            },
            headers: [
              tr('Tanggal', 'Date'),
              tr('Tipe', 'Type'),
              tr('Kategori', 'Category'),
              tr('Catatan', 'Note'),
              tr('Akun', 'Account'),
              tr('Jumlah', 'Amount'),
            ],
            data: [
              for (final tx in transactions)
                [
                  dtFmt.format(tx.date),
                  _pdfSafe(_txTypeLabel(tx)),
                  _pdfSafe(tx.category ?? '-'),
                  _pdfSafe(tx.description ?? '-'),
                  _pdfSafe(
                    tx.accountId == null || tx.accountId!.isEmpty
                        ? tr('Belum Dialokasikan', 'Unassigned')
                        : (accountNames[tx.accountId!] ?? '-'),
                  ),
                  formatRupiah(tx.isIncome ? tx.amount : -tx.amount),
                ],
            ],
          ),
      ],
    ),
  );

  return doc.save();
}

pw.Widget _pdfMetric(String label, String value) {
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        label,
        style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 2),
      pw.Text(
        value,
        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
      ),
    ],
  );
}

class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  Future<(Map<String, String>, Map<String, String>)> _lookupNames() async {
    final accounts = await DBService.instance.getAccounts(includeDeleted: true);
    final groups = await DBService.instance.getGroups();
    return (
      {for (final a in accounts) a.id: a.name},
      {for (final g in groups) g.id: g.name},
    );
  }

  String _fileStamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
  }

  Rect? _shareOrigin(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> shareCsv(
    BuildContext context,
    List<TransactionModel> transactions,
  ) async {
    final origin = _shareOrigin(context);
    final (accounts, groups) = await _lookupNames();
    final csv = buildTransactionsCsv(
      transactions,
      accountNames: accounts,
      groupNames: groups,
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/laporan-keuangan-${_fileStamp()}.csv');
    // UTF-8 BOM makes Excel auto-detect UTF-8 cleanly.
    await file.writeAsBytes([
      ...utf8.encode('\uFEFF'),
      ...utf8.encode(csv),
    ], flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv')],
        subject: 'Laporan Transaksi CSV',
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> sharePdf(
    BuildContext context,
    List<TransactionModel> transactions, {
    required String periodLabel,
    required String spaceLabel,
  }) async {
    final origin = _shareOrigin(context);
    final (accounts, _) = await _lookupNames();
    final bytes = await buildTransactionsPdfBytes(
      transactions,
      title: tr('Laporan CoinVlo', 'CoinVlo Report'),
      periodLabel: periodLabel,
      spaceLabel: spaceLabel,
      accountNames: accounts,
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/laporan-keuangan-${_fileStamp()}.pdf');
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf')],
        subject: 'Laporan Keuangan PDF',
        sharePositionOrigin: origin,
      ),
    );
  }
}
