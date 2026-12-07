import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';

void main() {
  group('personal copy on the phone', snapshotTests);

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

// Saving and restoring the personal copy kept on the phone at logout.
void snapshotTests() {
  sqfliteFfiInit();

  late Database db;
  late Directory dir;

  Future<void> addTables() async {
    await db.execute(
      'CREATE TABLE transactions (id TEXT PRIMARY KEY, amount REAL, groupId TEXT, deletedAt INTEGER)',
    );
    await db.execute(
      'CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT, balance REAL, openingBalance REAL, groupId TEXT)',
    );
  }

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    dir = await Directory.systemTemp.createTemp('snapshot_test');
    await addTables();
    await db.insert('transactions', {'id': 'p1', 'amount': 35000.0});
    await db.insert('transactions', {
      'id': 'p2',
      'amount': 1000.0,
      'deletedAt': 5,
    });
    await db.insert('transactions', {
      'id': 'g1',
      'amount': 99.0,
      'groupId': 'grp',
    });
    await db.insert('accounts', {
      'id': 'a1',
      'name': 'BCA',
      'balance': 1500000.0,
      'openingBalance': 1200000.0,
    });
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  final svc = BackupService.instance;

  test(
    'keeps personal rows only, and what a logout clears comes back',
    () async {
      expect(await svc.savePersonalSnapshot('u1', db: db, dir: dir), 3);
      expect(await svc.hasPersonalSnapshot('u1', dir: dir), isTrue);

      // What logout does: clear the tables.
      await db.delete('transactions');
      await db.delete('accounts');

      expect(await svc.restorePersonalSnapshot('u1', db: db, dir: dir), 3);
      final tx = await db.query('transactions', orderBy: 'id');
      expect(tx.map((r) => r['id']), ['p1', 'p2']); // the group row stayed out
      expect(tx.first['amount'], 35000.0);
      expect(tx.last['deletedAt'], 5);
      final acc = (await db.query('accounts')).single;
      expect(acc['openingBalance'], 1200000.0);
      expect(acc['balance'], 1500000.0);
    },
  );

  test('the saved copy is used once', () async {
    await svc.savePersonalSnapshot('u1', db: db, dir: dir);
    await svc.restorePersonalSnapshot('u1', db: db, dir: dir);
    expect(await svc.hasPersonalSnapshot('u1', dir: dir), isFalse);
    expect(await svc.restorePersonalSnapshot('u1', db: db, dir: dir), 0);
  });

  test('another user does not get this copy', () async {
    await svc.savePersonalSnapshot('u1', db: db, dir: dir);
    await db.delete('transactions');
    expect(await svc.restorePersonalSnapshot('u2', db: db, dir: dir), 0);
    expect(await db.query('transactions'), isEmpty);
  });

  test('deleting the copy means nothing comes back', () async {
    await svc.savePersonalSnapshot('u1', db: db, dir: dir);
    await svc.deletePersonalSnapshot('u1', dir: dir);
    expect(await svc.restorePersonalSnapshot('u1', db: db, dir: dir), 0);
  });

  test('a restore does not duplicate rows that are still there', () async {
    await svc.savePersonalSnapshot('u1', db: db, dir: dir);
    await svc.restorePersonalSnapshot('u1', db: db, dir: dir);
    expect(await db.query('transactions'), hasLength(3)); // p1, p2, g1
  });

  test('columns that no longer exist are skipped, not fatal', () async {
    await File('${dir.path}/personal_snapshot_u3.json').writeAsString(
      buildBackupJson(
        tables: {
          'transactions': [
            {'id': 'old', 'amount': 5.0, 'columnFromTheFuture': 'x'},
          ],
        },
        createdAt: DateTime.utc(2026, 12, 8),
        dbVersion: 99,
      ),
    );
    expect(await svc.restorePersonalSnapshot('u3', db: db, dir: dir), 1);
    expect(
      (await db.query('transactions', where: "id = 'old'")).single['amount'],
      5.0,
    );
  });

  test('a file that is not ours is ignored', () async {
    await File(
      '${dir.path}/personal_snapshot_u4.json',
    ).writeAsString('{"hello":1}');
    expect(await svc.restorePersonalSnapshot('u4', db: db, dir: dir), 0);
    expect(parseBackupTables('not json'), isNull);
  });

  test(
    'restoreBackupJson restores exported tables and rejects invalid JSON',
    () async {
      await db.execute('CREATE TABLE groups (id TEXT PRIMARY KEY, name TEXT)');
      final payload = buildBackupJson(
        tables: {
          'transactions': [
            {'id': 'imp1', 'amount': 42000.0},
          ],
          'accounts': [
            {
              'id': 'imp_acc',
              'name': 'Mandiri',
              'balance': 500000.0,
              'openingBalance': 500000.0,
            },
          ],
          'groups': [
            {'id': 'imp_grp', 'name': 'Keluarga'},
          ],
        },
        createdAt: DateTime.utc(2026, 12, 8),
        dbVersion: 26,
      );

      final count = await svc.restoreBackupJson(payload, db: db);
      expect(count, 3);
      expect(
        (await db.query('transactions', where: "id = 'imp1'")).single['amount'],
        42000.0,
      );
      expect(
        (await db.query(
          'accounts',
          where: "id = 'imp_acc'",
        )).single['openingBalance'],
        500000.0,
      );
      expect(await db.query('groups', where: "id = 'imp_grp'"), hasLength(1));

      await expectLater(
        () => svc.restoreBackupJson('{"not":"ckp"}', db: db),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('restoreBackupJson personalOnly skips group metadata tables', () async {
    await db.execute('CREATE TABLE groups (id TEXT PRIMARY KEY, name TEXT)');
    final payload = buildBackupJson(
      tables: {
        'transactions': [
          {'id': 'p_only', 'amount': 15000.0},
        ],
        'groups': [
          {'id': 'g_skip', 'name': 'SkipMe'},
        ],
      },
      createdAt: DateTime.utc(2026, 12, 8),
      dbVersion: 26,
    );

    final count = await svc.restoreBackupJson(
      payload,
      db: db,
      personalOnly: true,
    );
    expect(count, 1);
    expect(await db.query('groups', where: "id = 'g_skip'"), isEmpty);
  });

  test(
    'restoreBackupJson restores exported tables and rejects invalid JSON',
    () async {
      await db.execute('CREATE TABLE groups (id TEXT PRIMARY KEY, name TEXT)');
      final payload = buildBackupJson(
        tables: {
          'transactions': [
            {'id': 'imp1', 'amount': 42000.0},
          ],
          'accounts': [
            {
              'id': 'imp_acc',
              'name': 'Mandiri',
              'balance': 500000.0,
              'openingBalance': 500000.0,
            },
          ],
          'groups': [
            {'id': 'imp_grp', 'name': 'Keluarga'},
          ],
        },
        createdAt: DateTime.utc(2026, 12, 8),
        dbVersion: 26,
      );

      final count = await svc.restoreBackupJson(payload, db: db);
      expect(count, 3);
      expect(
        (await db.query('transactions', where: "id = 'imp1'")).single['amount'],
        42000.0,
      );
      expect(
        (await db.query(
          'accounts',
          where: "id = 'imp_acc'",
        )).single['openingBalance'],
        500000.0,
      );
      expect(await db.query('groups', where: "id = 'imp_grp'"), hasLength(1));

      await expectLater(
        () => svc.restoreBackupJson('{"not":"ckp"}', db: db),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('restoreBackupJson personalOnly skips group metadata tables', () async {
    await db.execute('CREATE TABLE groups (id TEXT PRIMARY KEY, name TEXT)');
    final payload = buildBackupJson(
      tables: {
        'transactions': [
          {'id': 'p_only', 'amount': 15000.0},
        ],
        'groups': [
          {'id': 'g_skip', 'name': 'SkipMe'},
        ],
      },
      createdAt: DateTime.utc(2026, 12, 8),
      dbVersion: 26,
    );

    final count = await svc.restoreBackupJson(
      payload,
      db: db,
      personalOnly: true,
    );
    expect(count, 1);
    expect(await db.query('groups', where: "id = 'g_skip'"), isEmpty);
  });
}
