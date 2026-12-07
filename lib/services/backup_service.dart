import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

/// How much of the user's own (non-group) data lives only on this phone.
class LocalOnlySummary {
  final int transactions;
  final int accounts;
  final int goals;

  const LocalOnlySummary({
    this.transactions = 0,
    this.accounts = 0,
    this.goals = 0,
  });

  bool get isEmpty => transactions == 0 && accounts == 0 && goals == 0;

  /// "12 transaksi, 2 akun, 1 target", leaving out what is zero.
  String describe() {
    final parts = <String>[
      if (transactions > 0) '$transactions transaksi',
      if (accounts > 0) '$accounts akun',
      if (goals > 0) '$goals target',
    ];
    return parts.join(', ');
  }
}

/// Tables written to a backup. Rows are copied as they are stored.
const backupTables = [
  'transactions',
  'accounts',
  'goals',
  'categories',
  'gold_types',
  'gold_holdings',
  'gold_transactions',
  'messages',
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

class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  /// Personal rows are the ones with no group: the sync never uploads them,
  /// so a logout (which clears the database) would delete them for good.
  Future<LocalOnlySummary> localOnlySummary() async {
    final db = await DBService.instance.database;
    Future<int> count(String table) async {
      try {
        final r = await db.rawQuery(
          'SELECT COUNT(1) AS c FROM $table WHERE groupId IS NULL AND deletedAt IS NULL',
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
    final file = File('${dir.path}/catatan-keuangan-cadangan-$stamp.json');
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
        subject: 'Cadangan Catatan Keuangan',
        sharePositionOrigin: origin,
      ),
    );
  }
}
