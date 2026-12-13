import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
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

/// The PDF's text font. The built-in Helvetica only knows Latin-1 (no euro
/// sign, no Greek or Cyrillic), so the app ships Roboto and falls back to
/// Helvetica only if the files cannot be read.
class PdfFonts {
  final pw.Font? regular;
  final pw.Font? bold;
  final Set<int>? glyphs;
  const PdfFonts({this.regular, this.bold, this.glyphs});

  /// True when [rune] can be drawn without a missing-glyph box.
  bool supports(int rune) {
    if (rune == 0x0A || rune == 0x0D) return true;
    final g = glyphs;
    if (g == null) return rune >= 0x20 && rune <= 0xFF;
    return g.contains(rune);
  }

  static Future<PdfFonts> load() async {
    try {
      final rd = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
      final bd = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
      final glyphs = TtfParser(rd).charToGlyphIndexMap.keys.toSet();
      return PdfFonts(
        regular: pw.Font.ttf(rd),
        bold: pw.Font.ttf(bd),
        glyphs: glyphs,
      );
    } catch (_) {
      return const PdfFonts();
    }
  }
}

/// Keeps what [fonts] can draw and drops the rest (emoji, scripts the font
/// lacks) so the PDF never shows missing-glyph boxes.
String _pdfSafe(String text, [PdfFonts fonts = const PdfFonts()]) {
  final buf = StringBuffer();
  for (final r in text.runes) {
    if (fonts.supports(r)) buf.writeCharCode(r);
  }
  return buf.toString().trim();
}

/// Same as the private cleaner, for tests.
String pdfSafeForTest(String text, [PdfFonts fonts = const PdfFonts()]) =>
    _pdfSafe(text, fonts);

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

class GeneratedReportResult {
  final File file;
  final String format;
  final String title;
  final String periodLabel;
  final String spaceLabel;
  final double income;
  final double expense;
  final int txCount;
  final DateTime start;
  final DateTime end;
  final String? categoryFilter;
  final String? groupId;

  const GeneratedReportResult({
    required this.file,
    required this.format,
    required this.title,
    required this.periodLabel,
    required this.spaceLabel,
    required this.income,
    required this.expense,
    required this.txCount,
    required this.start,
    required this.end,
    this.categoryFilter,
    this.groupId,
  });
}

/// Builds a printable multi-page PDF statement for [transactions].
Future<Uint8List> buildTransactionsPdfBytes(
  List<TransactionModel> transactions, {
  required String title,
  required String periodLabel,
  required String spaceLabel,
  Map<String, String> accountNames = const {},
  List<Account> accounts = const [],
  DateTime? generatedAt,
}) async {
  final fonts = await PdfFonts.load();
  String safe(String t) => _pdfSafe(t, fonts);
  final doc = fonts.regular == null
      ? pw.Document()
      : pw.Document(
          theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
        );
  final dtFmt = DateFormat('dd/MM/yyyy');
  final nowStr = DateFormat(
    'dd/MM/yyyy HH:mm',
  ).format(generatedAt ?? DateTime.now());
  const brandEmerald = PdfColor.fromInt(0xFF0B673E);
  const brandGold = PdfColor.fromInt(0xFFF6BD32);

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
      final cat = safe(tx.category ?? 'Lainnya');
      final key = cat.isEmpty ? 'Lainnya' : cat;
      expenseByCat[key] = (expenseByCat[key] ?? 0) + tx.amount;
    }
  }

  final topExpenseCats = expenseByCat.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final net = totalIncome - totalExpense;
  final pageFooterLabel = tr('Halaman', 'Page');
  final ofLabel = tr('dari', 'of');

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          '$pageFooterLabel ${ctx.pageNumber} $ofLabel ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
        ),
      ),
      build: (ctx) => [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: const pw.BoxDecoration(
            color: brandEmerald,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    safe(title),
                    style: pw.TextStyle(
                      fontSize: 17,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: const pw.BoxDecoration(
                      color: brandGold,
                      borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
                    ),
                    child: pw.Text(
                      'CoinVlo',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: brandEmerald,
                      ),
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                safe(
                  '${tr('Kantong', 'Space')}: $spaceLabel  |  ${tr('Periode', 'Period')}: $periodLabel  |  ${tr('Dicetak', 'Generated')}: $nowStr',
                ),
                style: const pw.TextStyle(
                  fontSize: 9.5,
                  color: PdfColors.grey100,
                ),
              ),
            ],
          ),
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
        if (accounts.isNotEmpty) ...[
          pw.SizedBox(height: 14),
          pw.Text(
            tr('Posisi Saldo Akun', 'Account Balances Snapshot'),
            style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold),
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
              tr('Akun', 'Account'),
              tr('Jenis', 'Type'),
              tr('Saldo', 'Balance'),
            ],
            data: [
              for (final acc in accounts.take(12))
                [safe(acc.name), safe(acc.type), formatRupiah(acc.balance)],
            ],
          ),
        ],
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
                  safe(_txTypeLabel(tx)),
                  safe(tx.category ?? '-'),
                  safe(tx.description ?? '-'),
                  safe(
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
        subject: tr('Laporan Transaksi CSV', 'Transactions report (CSV)'),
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
        subject: tr('Laporan Keuangan PDF', 'Financial report (PDF)'),
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<GeneratedReportResult> generateReportForPeriod({
    required DateTime start,
    required DateTime end,
    required String periodLabel,
    String? groupId,
    String format = 'pdf',
    String? categoryFilter,
    Directory? outputDirOverride,
  }) async {
    final normalizedFormat = format == 'csv' ? 'csv' : 'pdf';
    final rawTxs = await DBService.instance.getTransactionsBetween(
      start,
      end,
      groupId: groupId,
    );
    final filterNeedle = categoryFilter?.trim().toLowerCase();
    final txs = (filterNeedle != null && filterNeedle.isNotEmpty)
        ? rawTxs.where((t) {
            final cat = (t.category ?? '').toLowerCase();
            final desc = (t.description ?? '').toLowerCase();
            return cat.contains(filterNeedle) || desc.contains(filterNeedle);
          }).toList()
        : rawTxs;

    double income = 0;
    double expense = 0;
    for (final tx in txs) {
      if (countsAsIncome(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      )) {
        income += tx.amount;
      }
      if (countsAsExpense(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      )) {
        expense += tx.amount;
      }
    }

    final (accountsMap, groupsMap) = await _lookupNames();
    final allAccounts = await DBService.instance.getAccounts();
    final scopedAccounts = allAccounts.where((a) {
      if (groupId != null && groupId.isNotEmpty && groupId != 'all') {
        return a.scope == 'group' && a.groupId == groupId;
      }
      return a.scope == 'personal' || a.groupId == null;
    }).toList();

    final spaceLabel =
        (groupId == null || groupId.isEmpty || groupId == 'personal')
        ? tr('Pribadi', 'Personal')
        : (groupsMap[groupId] ?? tr('Ruang Bersama', 'Shared Space'));

    final baseTitle = tr(
      'Laporan Keuangan CoinVlo',
      'CoinVlo Financial Report',
    );
    final fullTitle =
        (categoryFilter != null && categoryFilter.trim().isNotEmpty)
        ? '$baseTitle · ${categoryFilter.trim()}'
        : baseTitle;

    Directory baseDir;
    if (outputDirOverride != null) {
      baseDir = outputDirOverride;
    } else {
      try {
        final appDocs = await getApplicationDocumentsDirectory();
        baseDir = Directory('${appDocs.path}/reports');
        if (!await baseDir.exists()) {
          await baseDir.create(recursive: true);
        }
      } catch (_) {
        baseDir = await getTemporaryDirectory();
      }
    }

    final ext = normalizedFormat == 'csv' ? 'csv' : 'pdf';
    final file = File('${baseDir.path}/coinvlo-report-${_fileStamp()}.$ext');

    if (normalizedFormat == 'csv') {
      final csv = buildTransactionsCsv(
        txs,
        accountNames: accountsMap,
        groupNames: groupsMap,
      );
      await file.writeAsBytes([
        ...utf8.encode('\uFEFF'),
        ...utf8.encode(csv),
      ], flush: true);
    } else {
      final bytes = await buildTransactionsPdfBytes(
        txs,
        title: fullTitle,
        periodLabel: periodLabel,
        spaceLabel: spaceLabel,
        accountNames: accountsMap,
        accounts: scopedAccounts,
      );
      await file.writeAsBytes(bytes, flush: true);
    }

    return GeneratedReportResult(
      file: file,
      format: normalizedFormat,
      title: fullTitle,
      periodLabel: periodLabel,
      spaceLabel: spaceLabel,
      income: income,
      expense: expense,
      txCount: txs.length,
      start: start,
      end: end,
      categoryFilter: categoryFilter,
      groupId: groupId,
    );
  }

  Future<void> shareGeneratedReport(
    BuildContext context, {
    required String filePath,
    String format = 'pdf',
    DateTime? start,
    DateTime? end,
    String? periodLabel,
    String? groupId,
    String? categoryFilter,
  }) async {
    final origin = _shareOrigin(context);
    var file = File(filePath);
    if (!await file.exists() && start != null && end != null) {
      final regenerated = await generateReportForPeriod(
        start: start,
        end: end,
        periodLabel: periodLabel ?? tr('periode', 'period'),
        groupId: groupId,
        format: format,
        categoryFilter: categoryFilter,
      );
      file = regenerated.file;
    }
    if (!await file.exists()) return;

    final mimeType = format == 'csv' ? 'text/csv' : 'application/pdf';
    final subject = format == 'csv'
        ? tr('Laporan Keuangan CSV CoinVlo', 'CoinVlo CSV Report')
        : tr('Laporan Keuangan PDF CoinVlo', 'CoinVlo PDF Report');
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType)],
        subject: subject,
        sharePositionOrigin: origin,
      ),
    );
  }
}
