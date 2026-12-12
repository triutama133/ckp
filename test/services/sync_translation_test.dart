import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  late Directory tmpDir;
  late Database db;
  late SyncService sync;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_sync_tr_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    sync = SyncService.instance;
    db = await DBService.instance.database;
  });

  tearDownAll(() async {
    sync.stopAutoSync();
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  group('local -> cloud', () {
    test('names become snake_case and dates become UTC ISO strings', () {
      final out = sync.toRemoteForTest('goals', {
        'id': 'g1',
        'targetAmount': 1000.0,
        'isActive': 1,
        'createdAt': DateTime.utc(2026, 1, 2, 3).millisecondsSinceEpoch,
        'completedAt': null,
      }, 'u1');
      expect(out['target_amount'], 1000.0);
      expect(out['is_active'], true);
      expect(out['created_at'], '2026-01-02T03:00:00.000Z');
      expect(out['completed_at'], isNull);
      expect(out['user_id'], 'u1');
    });

    test('a zero flag is false and a true flag stays true', () {
      final off = sync.toRemoteForTest('transactions', {'isIncome': 0}, 'u1');
      final on = sync.toRemoteForTest('transactions', {'isIncome': true}, 'u1');
      expect(off['is_income'], false);
      expect(on['is_income'], true);
    });

    test('local-only columns are not sent', () {
      final tx = sync.toRemoteForTest('transactions', {
        'id': 't',
        'transferId': 'x',
      }, 'u1');
      expect(tx.containsKey('transferId'), isFalse);
      expect(tx.containsKey('transfer_id'), isFalse);
      final grp = sync.toRemoteForTest('groups', {
        'id': 'g',
        'version': 3,
      }, 'u1');
      expect(grp.containsKey('version'), isFalse);
    });

    test('a Group made while signed out is credited to the real user', () {
      for (final who in [null, '', 'local_user', 'auto']) {
        final out = sync.toRemoteForTest('groups', {
          'id': 'g',
          'createdBy': who,
        }, 'real-user');
        expect(out['created_by'], 'real-user', reason: '$who');
      }
      final kept = sync.toRemoteForTest('groups', {
        'id': 'g',
        'createdBy': 'someone-else',
      }, 'real-user');
      expect(kept['created_by'], 'someone-else');
    });

    test('tables with a user column get one; groups do not', () {
      expect(
        sync.toRemoteForTest('accounts', {'id': 'a'}, 'u1')['user_id'],
        'u1',
      );
      expect(
        sync.toRemoteForTest('accounts', {
          'id': 'a',
          'userId': 'owner',
        }, 'u1')['user_id'],
        'owner',
      );
      expect(
        sync
            .toRemoteForTest('groups', {'id': 'g'}, 'u1')
            .containsKey('user_id'),
        isFalse,
      );
    });
  });

  group('cloud -> local', () {
    test('names become camelCase and dates become milliseconds', () {
      final out = sync.fromRemoteForTest('goals', {
        'id': 'g1',
        'target_amount': 1000,
        'is_active': true,
        'created_at': '2026-01-02T03:00:00.000Z',
        'completed_at': null,
      });
      expect(out['targetAmount'], 1000);
      expect(out['isActive'], 1);
      expect(
        out['createdAt'],
        DateTime.utc(2026, 1, 2, 3).millisecondsSinceEpoch,
      );
      expect(out['completedAt'], isNull);
    });

    test('encryption bookkeeping and foreign columns stay out', () {
      final tx = sync.fromRemoteForTest('transactions', {
        'id': 't',
        'enc': 'blob',
        'key_version': 2,
      });
      expect(tx.containsKey('enc'), isFalse);
      expect(tx.containsKey('keyVersion'), isFalse);
      expect(tx.containsKey('key_version'), isFalse);

      final grp = sync.fromRemoteForTest('groups', {
        'id': 'g',
        'encrypted': true,
      });
      expect(grp.containsKey('encrypted'), isFalse);

      final cat = sync.fromRemoteForTest('categories', {
        'id': 'c',
        'account_id': 'a',
      });
      expect(cat.containsKey('accountId'), isFalse);
    });

    test('a row survives a trip there and back', () {
      final local = <String, Object?>{
        'id': 'goal-1',
        'name': 'Haji',
        'targetAmount': 5000.0,
        'currentAmount': 250.0,
        'isActive': 1,
        'createdAt': DateTime.utc(2026, 3, 4).millisecondsSinceEpoch,
        'groupId': 'grp-1',
      };
      final back = sync.fromRemoteForTest(
        'goals',
        sync.toRemoteForTest('goals', local, 'u1'),
      );
      for (final k in local.keys) {
        expect(back[k], local[k], reason: k);
      }
    });
  });

  group('settings and pending changes', () {
    test(
      'conflict strategy defaults to last write wins and can change',
      () async {
        expect(await sync.getStrategy(), 'last_write_wins');
        await sync.setStrategy('local_wins');
        expect(await sync.getStrategy(), 'local_wins');
      },
    );

    test('personal rows are never "pending"; Group rows are', () async {
      for (final t in ['accounts', 'goals', 'transactions', 'categories']) {
        await db.delete(t);
      }
      await db.delete('groups');
      await db.delete('group_members');
      // Nothing saved yet.
      expect(await sync.hasPendingLocalChanges(), isFalse);

      await DBService.instance.insertGoal(
        Goal(
          id: 'mine',
          name: 'Pribadi',
          targetAmount: 100,
          createdAt: DateTime.now(),
        ),
      );
      expect(await sync.hasPendingLocalChanges(), isFalse);

      await DBService.instance.insertGoal(
        Goal(
          id: 'shared',
          name: 'Bersama',
          targetAmount: 100,
          createdAt: DateTime.now(),
          scope: 'group',
          groupId: 'grp-1',
        ),
      );
      expect(await sync.hasPendingLocalChanges(), isTrue);
    });

    test('only changes made after the last sync count as pending', () async {
      for (final t in ['groups', 'group_members', 'goals']) {
        await db.delete(t);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      Future<void> shared(String id) => DBService.instance.insertGoal(
        Goal(
          id: id,
          name: id,
          targetAmount: 100,
          createdAt: DateTime.now(),
          scope: 'group',
          groupId: 'grp-1',
        ),
      );
      await shared('sent');
      // The sync ran just after the row was written: nothing is waiting.
      SharedPreferences.setMockInitialValues({'sync_last_at': now + 5000});
      expect(await sync.hasPendingLocalChanges(), isFalse);

      // A row from another member that arrived live is not this phone's.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      SharedPreferences.setMockInitialValues({'sync_last_at': now - 5000});
      expect(await sync.hasPendingLocalChanges(), isTrue);
      RealtimeSyncService.instance.trackRealtimeIdForTest('sent');
      expect(await sync.hasPendingLocalChanges(), isFalse);

      // An edit made after the sync is pending.
      await shared('edited-later');
      expect(await sync.hasPendingLocalChanges(), isTrue);
      SharedPreferences.setMockInitialValues({});
    });

    test(
      'auto sync can be started, replaced and stopped from settings',
      () async {
        SharedPreferences.setMockInitialValues({
          'sync_auto_enabled': true,
          'sync_interval_min': 30,
        });
        await sync.startAutoSyncFromPrefs();
        sync.startAutoSync(interval: const Duration(hours: 1));
        SharedPreferences.setMockInitialValues({'sync_auto_enabled': false});
        await sync.startAutoSyncFromPrefs();
        sync.stopAutoSync();
      },
    );
  });
}
