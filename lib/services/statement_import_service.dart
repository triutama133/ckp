import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';

class ParsedStatementRow {
  final DateTime date;
  final String description;
  final double amount;
  final bool isIncome;
  final String type; // 'expense' | 'income'
  final String category;
  final bool isDuplicate;
  final bool selected;

  const ParsedStatementRow({
    required this.date,
    required this.description,
    required this.amount,
    required this.isIncome,
    required this.type,
    required this.category,
    this.isDuplicate = false,
    bool? selected,
  }) : selected = selected ?? !isDuplicate;

  ParsedStatementRow copyWith({bool? selected, String? category}) {
    return ParsedStatementRow(
      date: date,
      description: description,
      amount: amount,
      isIncome: isIncome,
      type: type,
      category: category ?? this.category,
      isDuplicate: isDuplicate,
      selected: selected ?? this.selected,
    );
  }
}

class StatementParseSummary {
  final List<ParsedStatementRow> rows;
  final int duplicateCount;

  const StatementParseSummary({
    required this.rows,
    required this.duplicateCount,
  });

  int get newCount => rows.length - duplicateCount;
}

/// Parses bank / e-wallet CSV mutasi exports (BCA, Mandiri, BRI, GoPay, CoinVlo
/// CSV, generic comma/semicolon CSVs), auto-skips already recorded entries, and
/// batch-records selected transactions via [TransactionRecorder].
class StatementImportService {
  StatementImportService._();
  static final StatementImportService instance = StatementImportService._();
  static const _uuid = Uuid();

  Future<String?> pickCsvContent() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: tr('Pilih file mutasi CSV', 'Choose bank/wallet CSV file'),
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Parses raw [csvContent] into deduplicated, auto-categorized rows.
  Future<StatementParseSummary> parseAndDeduplicateCsv(
    String csvContent, {
    String? groupId,
  }) async {
    final rawRows = _parseRawCsvRows(csvContent);
    if (rawRows.isEmpty) {
      return const StatementParseSummary(rows: [], duplicateCount: 0);
    }

    final memory = await ChatMemoryStore.instance.memory();
    final minDate = rawRows
        .map((r) => r.date)
        .reduce((a, b) => a.isBefore(b) ? a : b)
        .subtract(const Duration(days: 1));
    final maxDate = rawRows
        .map((r) => r.date)
        .reduce((a, b) => a.isAfter(b) ? a : b)
        .add(const Duration(days: 1));

    final existing = await DBService.instance.getTransactionsBetween(
      minDate,
      maxDate,
      groupId: groupId,
    );

    final resolved = <ParsedStatementRow>[];
    var dupCount = 0;

    for (final r in rawRows) {
      final isDup = existing.any(
        (tx) =>
            DateUtils.isSameDay(tx.date, r.date) &&
            (tx.amount - r.amount).abs() < 0.01,
      );
      if (isDup) dupCount++;

      var category = r.category;
      if (category.isEmpty) {
        final memGuess = memory.guess(r.description).category;
        if (memGuess != null && memGuess.isNotEmpty) {
          category = memGuess;
        } else {
          final parsed = await ParserService.instance.parseText(
            '${r.description} ${r.amount.toStringAsFixed(0)}',
            groupId: groupId,
          );
          category =
              parsed?.category ??
              (r.isIncome
                  ? tr('Pemasukan', 'Income')
                  : tr('Belanja', 'Shopping'));
        }
      }

      resolved.add(
        ParsedStatementRow(
          date: r.date,
          description: r.description,
          amount: r.amount,
          isIncome: r.isIncome,
          type: r.isIncome ? 'income' : 'expense',
          category: category,
          isDuplicate: isDup,
        ),
      );
    }

    return StatementParseSummary(rows: resolved, duplicateCount: dupCount);
  }

  Future<int> commitRows(
    List<ParsedStatementRow> rows, {
    String? accountId,
    String? groupId,
  }) async {
    final chosen = rows.where((r) => r.selected).toList();
    if (chosen.isEmpty) return 0;

    final currency = CurrencyService.instance.code;
    final scope = groupId == null ? 'personal' : 'group';
    final now = DateTime.now();

    for (final r in chosen) {
      final tx = TransactionModel(
        id: 'csv_${_uuid.v4()}',
        amount: r.amount,
        currency: currency,
        category: r.category,
        description: r.description,
        date: r.date,
        createdAt: now,
        isIncome: r.isIncome,
        type: r.type,
        accountId: accountId,
        scope: scope,
        groupId: groupId,
      );
      await TransactionRecorder.record(tx);
    }
    return chosen.length;
  }

  static List<ParsedStatementRow> _parseRawCsvRows(String input) {
    final cleaned = input.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) return const [];

    final rawLines = const LineSplitter()
        .convert(cleaned)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (rawLines.length < 2) return const [];

    // Auto-detect delimiter from top rows.
    final sample = rawLines.take(math.min(8, rawLines.length)).join('\n');
    final commas = ','.allMatches(sample).length;
    final semis = ';'.allMatches(sample).length;
    final tabs = '\t'.allMatches(sample).length;
    final delim = semis >= commas && semis >= tabs
        ? ';'
        : (tabs > commas ? '\t' : ',');

    // Locate header row (banks like BCA often prepend 3-6 metadata rows).
    var headerIdx = -1;
    var dateCol = -1;
    var descCol = -1;
    var amountCol = -1;
    var debitCol = -1;
    var creditCol = -1;
    var typeCol = -1;
    var catCol = -1;

    for (var i = 0; i < math.min(15, rawLines.length); i++) {
      final cols = _splitCsvLine(
        rawLines[i],
        delim,
      ).map((c) => c.trim().toLowerCase()).toList();
      if (cols.length < 2) continue;

      final dIdx = _findCol(cols, ['tanggal', 'tgl', 'date', 'waktu', 'time']);
      final kIdx = _findCol(cols, [
        'keterangan',
        'uraian',
        'catatan',
        'deskripsi',
        'description',
        'note',
        'memo',
        'merchant',
        'details',
      ]);
      final aIdx = _findCol(cols, [
        'jumlah',
        'nominal',
        'amount',
        'mutasi',
        'total',
        'nilai',
      ]);
      final dbIdx = _findCol(cols, ['debit', 'debet', 'keluar', 'pengeluaran']);
      final crIdx = _findCol(cols, ['kredit', 'credit', 'masuk', 'pemasukan']);
      final tIdx = _findCol(cols, ['tipe', 'type', 'jenis', 'db/cr', 'dr/cr']);
      final cIdx = _findCol(cols, ['kategori', 'category']);

      if (dIdx != -1 && (aIdx != -1 || dbIdx != -1 || crIdx != -1)) {
        headerIdx = i;
        dateCol = dIdx;
        descCol = kIdx;
        amountCol = aIdx;
        debitCol = dbIdx;
        creditCol = crIdx;
        typeCol = tIdx;
        catCol = cIdx;
        break;
      }
    }

    if (headerIdx == -1) return const [];

    final out = <ParsedStatementRow>[];
    for (var i = headerIdx + 1; i < rawLines.length; i++) {
      final cols = _splitCsvLine(rawLines[i], delim);
      if (cols.length <= dateCol) continue;

      final dt = _parseCsvDate(cols[dateCol]);
      if (dt == null) continue;

      final desc = (descCol != -1 && descCol < cols.length)
          ? cols[descCol].trim()
          : '';
      final cat = (catCol != -1 && catCol < cols.length)
          ? cols[catCol].trim()
          : '';

      double amount = 0;
      bool isIncome = false;

      if (debitCol != -1 || creditCol != -1) {
        final dbAmt = (debitCol != -1 && debitCol < cols.length)
            ? (_parseCsvAmount(cols[debitCol]) ?? 0).abs()
            : 0.0;
        final crAmt = (creditCol != -1 && creditCol < cols.length)
            ? (_parseCsvAmount(cols[creditCol]) ?? 0).abs()
            : 0.0;
        if (crAmt > 0 && dbAmt == 0) {
          amount = crAmt;
          isIncome = true;
        } else if (dbAmt > 0) {
          amount = dbAmt;
          isIncome = false;
        } else if (amountCol != -1 && amountCol < cols.length) {
          final parsed = _parseCsvAmount(cols[amountCol]) ?? 0;
          amount = parsed.abs();
          isIncome = parsed > 0;
        }
      } else if (amountCol != -1 && amountCol < cols.length) {
        final rawAmtStr = cols[amountCol].trim();
        final parsed = _parseCsvAmount(rawAmtStr);
        if (parsed == null || parsed == 0) continue;
        amount = parsed.abs();
        if (typeCol != -1 && typeCol < cols.length) {
          final t = cols[typeCol].trim().toLowerCase();
          if (t == 'cr' ||
              t == 'k' ||
              t.contains('kredit') ||
              t.contains('credit') ||
              t.contains('masuk') ||
              t.contains('income')) {
            isIncome = true;
          } else if (t == 'db' ||
              t == 'd' ||
              t.contains('debit') ||
              t.contains('debet') ||
              t.contains('keluar') ||
              t.contains('expense')) {
            isIncome = false;
          } else {
            isIncome = parsed > 0;
          }
        } else if (rawAmtStr.toUpperCase().contains('CR')) {
          isIncome = true;
        } else if (rawAmtStr.toUpperCase().contains('DB')) {
          isIncome = false;
        } else {
          isIncome = parsed > 0;
        }
      }

      if (amount <= 0) continue;
      final label = desc.isNotEmpty
          ? desc
          : (cat.isNotEmpty ? cat : tr('Transaksi CSV', 'CSV Entry'));

      out.add(
        ParsedStatementRow(
          date: dt,
          description: label,
          amount: amount,
          isIncome: isIncome,
          type: isIncome ? 'income' : 'expense',
          category: cat,
        ),
      );
    }

    return out;
  }

  static int _findCol(List<String> cols, List<String> candidates) {
    for (var i = 0; i < cols.length; i++) {
      for (final c in candidates) {
        if (cols[i] == c || cols[i].contains(c)) return i;
      }
    }
    return -1;
  }

  static List<String> _splitCsvLine(String line, String delim) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == delim && !inQuotes) {
        out.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    out.add(buf.toString());
    return out;
  }

  static DateTime? _parseCsvDate(String raw) {
    final s = raw.trim().split(' ').first;
    if (s.isEmpty) return null;

    // yyyy-MM-dd
    final iso = RegExp(
      r'^(\d{4})[\/\-](\d{1,2})[\/\-](\d{1,2})$',
    ).firstMatch(s);
    if (iso != null) {
      return DateTime(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }

    // dd/MM/yyyy or dd-MM-yyyy or dd/MM
    final dmy = RegExp(
      r'^(\d{1,2})[\/\-](\d{1,2})(?:[\/\-](\d{2,4}))?$',
    ).firstMatch(s);
    if (dmy != null) {
      final d = int.parse(dmy.group(1)!);
      final m = int.parse(dmy.group(2)!);
      var y = int.tryParse(dmy.group(3) ?? '') ?? DateTime.now().year;
      if (y < 100) y += 2000;
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  static double? _parseCsvAmount(String raw) {
    var s = raw.trim().replaceAll(
      RegExp(r'(?:rp|idr|usd|db|cr|\s)', caseSensitive: false),
      '',
    );
    if (s.isEmpty || s == '-') return null;
    final neg = s.startsWith('-') || (s.startsWith('(') && s.endsWith(')'));
    s = s.replaceAll(RegExp(r'[\(\)\+\-]'), '');
    final parsed = parseFlexibleAmount(s);
    if (parsed == null) return null;
    return neg ? -parsed : parsed;
  }
}
