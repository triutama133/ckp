import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

import '../helpers/fake_supabase.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

PostgresChangePayload change(
  PostgresChangeEvent type, {
  Map<String, dynamic> row = const {},
}) => PostgresChangePayload(
  schema: 'public',
  table: 'x',
  commitTimestamp: DateTime(2026),
  eventType: type,
  newRecord: type == PostgresChangeEvent.delete ? {} : row,
  oldRecord: type == PostgresChangeEvent.delete ? row : {},
  errors: null,
);

void main() {
  sqfliteFfiInit();
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;
  late RealtimeSyncService rt;
  final events = <RealtimeChangeEvent>[];
  StreamSubscription<RealtimeChangeEvent>? sub;

  Map<String, dynamic> goalRow({
    String id = 'goal1',
    String name = 'Liburan',
    int updatedMs = 2000,
    String user = 'u2',
  }) => {
    'id': id,
    'name': name,
    'target_amount': 1000,
    'current_amount': 10,
    'is_active': true,
    'scope': 'group',
    'group_id': 'g1',
    'user_id': user,
    'created_at': DateTime.fromMillisecondsSinceEpoch(
      1000,
    ).toUtc().toIso8601String(),
    'updated_at': DateTime.fromMillisecondsSinceEpoch(
      updatedMs,
    ).toUtc().toIso8601String(),
  };

  Future<Map<String, Object?>?> localGoal([String id = 'goal1']) async {
    final r = await db.query('goals', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_realtime_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    rt = RealtimeSyncService.instance;
    sub = rt.onChange.listen(events.add);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'notify_group_activity': false});
    api.clearRoutes();
    api.clearRequests();
    events.clear();
    await db.delete('goals');
    await db.delete('messages');
    await db.delete('categories');
  });

  tearDownAll(() async {
    await sub?.cancel();
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  Future<void> flush() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  group('a change made by another member', () {
    test(
      'a new row is stored on this phone and the screens are told',
      () async {
        await rt.handleChangeForTest(
          'goals',
          'INSERT',
          change(PostgresChangeEvent.insert, row: goalRow()),
        );
        await flush();
        final g = await localGoal();
        expect(g, isNotNull);
        expect(g!['name'], 'Liburan');
        expect(g['targetAmount'], 1000);
        expect(g['groupId'], 'g1');
        expect(events.single.table, 'goals');
        expect(events.single.id, 'goal1');
        expect(rt.wasRecentlyReceivedFromRealtime('goal1'), isTrue);
      },
    );

    test('a newer copy replaces the old one', () async {
      await rt.handleChangeForTest(
        'goals',
        'INSERT',
        change(PostgresChangeEvent.insert, row: goalRow(updatedMs: 2000)),
      );
      await rt.handleChangeForTest(
        'goals',
        'UPDATE',
        change(
          PostgresChangeEvent.update,
          row: goalRow(name: 'Liburan Bali', updatedMs: 3000),
        ),
      );
      expect((await localGoal())!['name'], 'Liburan Bali');
    });

    test('an older copy does not replace a newer one', () async {
      await rt.handleChangeForTest(
        'goals',
        'INSERT',
        change(PostgresChangeEvent.insert, row: goalRow(updatedMs: 5000)),
      );
      await rt.handleChangeForTest(
        'goals',
        'UPDATE',
        change(
          PostgresChangeEvent.update,
          row: goalRow(name: 'Lama', updatedMs: 3000),
        ),
      );
      expect((await localGoal())!['name'], 'Liburan');
    });

    test('a delete hides the row instead of erasing it', () async {
      await rt.handleChangeForTest(
        'goals',
        'INSERT',
        change(PostgresChangeEvent.insert, row: goalRow()),
      );
      await rt.handleChangeForTest(
        'goals',
        'DELETE',
        change(PostgresChangeEvent.delete, row: goalRow()),
      );
      final g = await localGoal();
      expect(g, isNotNull);
      expect(g!['deletedAt'], isNotNull);
    });

    test('an empty or id-less payload is ignored', () async {
      await rt.handleChangeForTest(
        'goals',
        'INSERT',
        change(PostgresChangeEvent.insert),
      );
      await rt.handleChangeForTest(
        'goals',
        'INSERT',
        change(PostgresChangeEvent.insert, row: {'name': 'tanpa id'}),
      );
      expect(await db.query('goals'), isEmpty);
      expect(events, isEmpty);
    });
  });

  test('my own change coming back is not applied twice', () async {
    await rt.handleChangeForTest(
      'goals',
      'INSERT',
      change(PostgresChangeEvent.insert, row: goalRow(user: 'local_user')),
    );
    expect(await localGoal(), isNull);
    expect(events, isEmpty);
  });

  group('chat messages sent through the broadcast channel', () {
    Map<String, dynamic> msg({String user = 'u2', String text = 'halo'}) => {
      'payload': {
        'id': 'msg1',
        'text': text,
        'is_system': false,
        'group_id': 'g1',
        'user_id': user,
        'created_at': DateTime(2026).toUtc().toIso8601String(),
        'updated_at': DateTime(2026).toUtc().toIso8601String(),
      },
    };

    test('a message from someone else is saved and announced', () async {
      await rt.handleBroadcastForTest('INSERT', msg());
      final rows = await db.query('messages', where: "id = 'msg1'");
      expect(rows.single['text'], 'halo');
      expect(events.single.table, 'messages');
    });

    test('my own message is not echoed back', () async {
      await rt.handleBroadcastForTest('INSERT', msg(user: 'local_user'));
      expect(await db.query('messages'), isEmpty);
    });

    test('an edit updates it and a delete hides it', () async {
      await rt.handleBroadcastForTest('INSERT', msg());
      await rt.handleBroadcastForTest('UPDATE', msg(text: 'halo semua'));
      expect(
        (await db.query('messages', where: "id = 'msg1'")).single['text'],
        'halo semua',
      );
      await rt.handleBroadcastForTest('DELETE', msg());
      expect(
        (await db.query('messages', where: "id = 'msg1'")).single['deletedAt'],
        isNotNull,
      );
    });

    test('a broken payload does nothing', () async {
      await rt.handleBroadcastForTest('INSERT', {'nothing': 1});
      await rt.handleBroadcastForTest('INSERT', {
        'payload': {'text': 'no id'},
      });
      expect(await db.query('messages'), isEmpty);
    });
  });

  test('local changes are announced to the screens', () async {
    rt.notifyLocalChange(table: 'accounts', id: 'a1');
    await flush();
    expect(events.single.table, 'accounts');
    expect(events.single.eventType, 'LOCAL');
  });

  test('the remembered ids stay bounded', () async {
    for (var i = 0; i < 600; i++) {
      await rt.handleChangeForTest(
        'goals',
        'INSERT',
        change(PostgresChangeEvent.insert, row: goalRow(id: 'bulk$i')),
      );
    }
    expect(rt.wasRecentlyReceivedFromRealtime('bulk599'), isTrue);
    expect(rt.wasRecentlyReceivedFromRealtime('bulk0'), isFalse);
  });

  test(
    'initialize does nothing while signed out; unsubscribe is safe',
    () async {
      await rt.initialize();
      await rt.refreshSubscriptions();
      await rt.unsubscribeFromGroup('g1');
      await rt.unsubscribeAll();
      expect(rt.wasRecentlyReceivedFromRealtime('bulk599'), isFalse);
    },
  );
}
