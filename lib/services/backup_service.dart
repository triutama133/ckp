import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

/// How much of the user's own (non-group) data lives only on this phone.
class LocalOnlySummary {
  final int transactions;
  final int accounts;
  final int goals;
  final int ious;
  final int installments;

  const LocalOnlySummary({
    this.transactions = 0,
    this.accounts = 0,
    this.goals = 0,
    this.ious = 0,
    this.installments = 0,
  });

  bool get isEmpty =>
      transactions == 0 &&
      accounts == 0 &&
      goals == 0 &&
      ious == 0 &&
      installments == 0;

  /// "12 transaksi, 2 akun, 1 target", leaving out what is zero.
  String describe() {
    final parts = <String>[
      if (transactions > 0)
        '$transactions ${tr('transaksi', transactions == 1 ? 'transaction' : 'transactions')}',
      if (accounts > 0)
        '$accounts ${tr('akun', accounts == 1 ? 'account' : 'accounts')}',
      if (goals > 0) '$goals ${tr('target', goals == 1 ? 'goal' : 'goals')}',
      if (ious > 0) '$ious ${tr('utang/piutang', ious == 1 ? 'IOU' : 'IOUs')}',
      if (installments > 0)
        '$installments ${tr('cicilan', installments == 1 ? 'installment' : 'installments')}',
    ];
    return parts.join(', ');
  }
}

/// Tables written to a backup. Rows are copied as they are stored.
const backupTables = [
  'transactions',
  'accounts',
  'goals',
  'budgets',
  'recurring_rules',
  'categories',
  'gold_types',
  'gold_holdings',
  'gold_transactions',
  'messages',
  'ious',
  'installments',
  'installment_payments',
  'groups',
  'group_members',
];

/// The backup file's text: every table's rows plus when and from which
/// database version it was made.
String buildBackupJson({
  required Map<String, List<Map<String, Object?>>> tables,
  required DateTime createdAt,
  required int dbVersion,
}) {
  return const JsonEncoder.withIndent('  ').convert({
    'app': 'catatan_keuangan_pintar',
    'format': 1,
    'dbVersion': dbVersion,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'tables': tables,
  });
}

/// Tables holding a user's own entries. Rows with no group are personal and
/// exist only on this phone; group rows come back from the cloud.
const personalSnapshotTables = [
  'transactions',
  'accounts',
  'goals',
  'budgets',
  'recurring_rules',
  'categories',
  'gold_types',
  'gold_holdings',
  'gold_transactions',
  'messages',
  'ious',
  'installments',
  'installment_payments',
];

/// Reads a backup's tables, or null when [text] is not one of our files.
Map<String, List<Map<String, Object?>>>? parseBackupTables(String text) {
  try {
    final data = jsonDecode(text);
    if (data is! Map || data['app'] != 'catatan_keuangan_pintar') return null;
    final tables = data['tables'];
    if (tables is! Map) return null;
    return {
      for (final e in tables.entries)
        e.key as String: [
          for (final row in e.value as List)
            Map<String, Object?>.from(row as Map),
        ],
    };
  } catch (_) {
    return null;
  }
}

class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  Future<File> _snapshotFile(String userId, Directory? dir) async {
    final d = dir ?? await getApplicationDocumentsDirectory();
    return File('${d.path}/personal_snapshot_$userId.json');
  }

  Future<Set<String>> _columns(Database db, String table) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    return {for (final c in info) c['name'] as String};
  }

  /// Keeps this user's personal rows in a file on the phone, so they can come
  /// back at the next login. Throws if the file cannot be written and read
  /// back, so a logout never clears data that was not really saved.
  /// Returns the number of rows kept.
  Future<int> savePersonalSnapshot(
    String userId, {
    Database? db,
    Directory? dir,
  }) async {
    db ??= await DBService.instance.database;
    final tables = <String, List<Map<String, Object?>>>{};
    var rows = 0;
    for (final name in personalSnapshotTables) {
      final cols = await _columns(db, name);
      if (cols.isEmpty) continue; // table does not exist in this version
      tables[name] = await db.query(
        name,
        where: cols.contains('groupId') ? 'groupId IS NULL' : null,
      );
      rows += tables[name]!.length;
    }
    final json = buildBackupJson(
      tables: tables,
      createdAt: DateTime.now(),
      dbVersion:
          (await db.rawQuery('PRAGMA user_version')).first.values.first as int,
    );
    final file = await _snapshotFile(userId, dir);
    await file.writeAsString(json, flush: true);
    final back = parseBackupTables(await file.readAsString());
    if (back == null ||
        back.values.fold<int>(0, (a, l) => a + l.length) != rows) {
      throw Exception(
        tr(
          'Cadangan di HP tidak tersimpan dengan benar',
          'The backup was not saved correctly on this phone',
        ),
      );
    }
    return rows;
  }

  Future<bool> hasPersonalSnapshot(String userId, {Directory? dir}) async =>
      (await _snapshotFile(userId, dir)).exists();

  Future<int> _insertBackupTables(
    Database db,
    Map<String, List<Map<String, Object?>>> tables,
    List<String> allowedTables,
  ) async {
    var restored = 0;
    await db.transaction((txn) async {
      for (final entry in tables.entries) {
        if (!allowedTables.contains(entry.key)) continue;
        final info = await txn.rawQuery('PRAGMA table_info(${entry.key})');
        final cols = {for (final c in info) c['name'] as String};
        if (cols.isEmpty) continue;
        for (final row in entry.value) {
          final clean = {
            for (final e in row.entries)
              if (cols.contains(e.key)) e.key: e.value,
          };
          await txn.insert(
            entry.key,
            clean,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          restored++;
        }
      }
    });
    return restored;
  }

  /// Puts a saved snapshot back into the database, then removes the file.
  /// Returns the rows restored (0 when there was none). A failure leaves the
  /// file in place so the next login can try again.
  Future<int> restorePersonalSnapshot(
    String userId, {
    Database? db,
    Directory? dir,
  }) async {
    final file = await _snapshotFile(userId, dir);
    if (!await file.exists()) return 0;
    final tables = parseBackupTables(await file.readAsString());
    if (tables == null) return 0;
    db ??= await DBService.instance.database;

    final restored = await _insertBackupTables(
      db,
      tables,
      personalSnapshotTables,
    );
    await file.delete();
    AppLogger.info('♻️  Restored $restored personal rows from the saved copy');
    return restored;
  }

  /// Restores data from a user-exported JSON backup string.
  /// Throws [FormatException] when [jsonText] is not a valid CKP backup.
  Future<int> restoreBackupJson(
    String jsonText, {
    Database? db,
    bool personalOnly = false,
  }) async {
    final tables = parseBackupTables(jsonText);
    if (tables == null) {
      throw FormatException(
        tr(
          'File bukan cadangan CoinVlo yang valid.',
          'File is not a valid CoinVlo backup.',
        ),
      );
    }
    final isLiveDb = db == null;
    final targetDb = db ?? await DBService.instance.database;
    final restored = await _insertBackupTables(
      targetDb,
      tables,
      personalOnly ? personalSnapshotTables : backupTables,
    );
    if (isLiveDb) {
      try {
        await DBService.instance.recalculateAccountBalances();
      } catch (_) {}
      try {
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'transactions',
          id: 'backup_restore',
        );
      } catch (_) {}
    }
    AppLogger.info('♻️  Restored $restored rows from JSON backup');
    return restored;
  }

  /// Prompts the user to pick a `.json` backup file and restores it.
  /// Returns null when the user cancels the picker.
  Future<int?> pickAndRestoreBackup() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: tr('Pilih file cadangan JSON', 'Choose a JSON backup file'),
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return null;
    final raw = utf8.decode(await picked.readAsBytes());
    return restoreBackupJson(raw);
  }

  Future<void> deletePersonalSnapshot(String userId, {Directory? dir}) async {
    final file = await _snapshotFile(userId, dir);
    if (await file.exists()) await file.delete();
  }

  /// Personal rows are the ones with no group: the sync never uploads them,
  /// so a logout (which clears the database) would delete them for good.
  Future<LocalOnlySummary> localOnlySummary() async {
    final db = await DBService.instance.database;
    Future<int> count(
      String table, {
      String extra = 'deletedAt IS NULL',
    }) async {
      try {
        final r = await db.rawQuery(
          'SELECT COUNT(1) AS c FROM $table WHERE groupId IS NULL AND $extra',
        );
        return (r.first['c'] as int?) ?? 0;
      } catch (_) {
        return 0;
      }
    }

    return LocalOnlySummary(
      transactions: await count('transactions'),
      accounts: await count('accounts'),
      goals: await count('goals'),
      // Only what is still open: settled IOUs and finished plans are history.
      ious: await count('ious', extra: "status = 'open'"),
      installments: await count('installments', extra: "status = 'active'"),
    );
  }

  /// Writes the backup to a file in the temp folder and returns it.
  Future<File> writeBackupFile() async {
    final db = await DBService.instance.database;
    final tables = <String, List<Map<String, Object?>>>{};
    for (final name in backupTables) {
      try {
        tables[name] = await db.query(name);
      } catch (_) {
        // A table this version does not have: leave it out.
      }
    }
    final now = DateTime.now();
    final json = buildBackupJson(
      tables: tables,
      createdAt: now,
      dbVersion:
          (await db.rawQuery('PRAGMA user_version')).first.values.first as int,
    );
    final dir = await getTemporaryDirectory();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    final file = File('${dir.path}/coinvlo-backup-$stamp.json');
    return file.writeAsString(json, flush: true);
  }

  /// Opens the share sheet so the user can save the backup to Files, Drive,
  /// AirDrop and so on. [context] places the sheet on an iPad.
  Future<void> shareBackup(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final file = await writeBackupFile();
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: tr('Cadangan CoinVlo', 'CoinVlo Backup'),
        sharePositionOrigin: origin,
      ),
    );
  }
}
