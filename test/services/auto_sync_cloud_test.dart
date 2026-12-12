import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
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

void main() {
  sqfliteFfiInit();
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;
  late AutoSyncService svc;
  final now = DateTime(2026, 5, 1);

  Message msg({String? groupId = 'g1', String id = 'm1'}) => Message(
    id: id,
    text: 'halo',
    createdAt: now,
    groupId: groupId,
    userId: 'local_user',
  );

  TransactionModel tx({
    String? groupId = 'g1',
    String id = 't1',
    String? accountId,
    String? goalId,
  }) => TransactionModel(
    id: id,
    amount: 25000,
    currency: 'IDR',
    category: 'Food',
    date: now,
    createdAt: now,
    groupId: groupId,
    scope: groupId == null ? 'personal' : 'group',
    accountId: accountId,
    goalId: goalId,
  );

  Iterable<Map> bodyRows(Iterable<FakeRequest> reqs) sync* {
    for (final r in reqs) {
      final j = r.json;
      if (j is List) {
        for (final e in j) {
          yield e as Map;
        }
      } else if (j is Map) {
        yield j;
      }
    }
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity'),
          (call) async => call.method == 'check' ? ['wifi'] : null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
          (call) async => null,
        );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_autosync_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    svc = AutoSyncService.instance;
    await svc.initialize();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api.clearRoutes();
    api.clearRequests();
    await db.delete('accounts');
    await db.delete('goals');
    // Empty whatever an earlier test left in the queue.
    await svc.debugRestart(userId: 'nobody');
  });

  tearDownAll(() async {
    svc.dispose();
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test('it notices the phone is online', () {
    expect(svc.isOnline, isTrue);
  });

  group('messages', () {
    test('a personal message never leaves the phone', () async {
      await svc.syncMessage(msg(groupId: null));
      expect(api.requests, isEmpty);
      expect(svc.pendingSyncCount, 0);
    });

    test('a Group message is uploaded at once', () async {
      await svc.syncMessage(msg());
      final rows = bodyRows(api.sent('POST', '/rest/v1/messages')).toList();
      expect(rows.single['id'], 'm1');
      expect(rows.single['group_id'], 'g1');
      expect(rows.single['text'], 'halo');
      expect(svc.pendingSyncCount, 0);
    });

    test('a message the cloud refuses waits in the queue', () async {
      api.on(
        'POST',
        '/rest/v1/messages',
        (r) => FakeReply.error(500, 'XX000', 'down'),
      );
      await svc.syncMessage(msg());
      expect(svc.pendingSyncCount, 1);
    });

    test('the queue is sent by "sync now" once the cloud answers', () async {
      api.on(
        'POST',
        '/rest/v1/messages',
        (r) => FakeReply.error(500, 'XX000', 'down'),
      );
      await svc.syncMessage(msg());
      expect(svc.pendingSyncCount, 1);

      api.clearRoutes();
      api.clearRequests();
      await svc.syncNow();
      expect(svc.pendingSyncCount, 0);
      expect(svc.lastSyncTime, isNotNull);
      expect(
        bodyRows(api.sent('POST', '/rest/v1/messages')).map((r) => r['id']),
        contains('m1'),
      );
    });

    test('a failing flush keeps the queue for the next try', () async {
      svc.debugEnqueue('messages', {
        'id': 'm9',
        'text': 'x',
        'group_id': 'g1',
        'user_id': 'local_user',
      });
      api.on(
        'POST',
        '/rest/v1/messages',
        (r) => FakeReply.error(500, 'XX000', 'down'),
      );
      await svc.syncNow();
      expect(svc.pendingSyncCount, 1);
    });

    test('an old cloud without the card column gets the text alone', () async {
      var calls = 0;
      api.on('POST', '/rest/v1/messages', (r) {
        calls++;
        final rows = bodyRows([r]).toList();
        return rows.any((e) => e.containsKey('card'))
            ? FakeReply.error(400, 'PGRST204', 'no card column')
            : const FakeReply(201, []);
      });
      await svc.syncMessage(
        Message(
          id: 'mc',
          text: 'kartu',
          createdAt: now,
          groupId: 'g1',
          card: '{"k":1}',
        ),
      );
      expect(calls, 2);
      expect(svc.pendingSyncCount, 0);
    });
  });

  group('transactions', () {
    test('a personal transaction never leaves the phone', () async {
      await svc.syncTransaction(tx(groupId: null));
      expect(api.requests, isEmpty);
      expect(svc.pendingSyncCount, 0);
    });

    test('a Group transaction is uploaded with its Group', () async {
      await svc.syncTransaction(tx());
      final rows = bodyRows(api.sent('POST', '/rest/v1/transactions')).toList();
      expect(rows.single['id'], 't1');
      expect(rows.single['group_id'], 'g1');
      expect(rows.single['amount'], 25000);
      expect(rows.single['category'], 'Food');
    });

    test('an account that no longer exists is sent as "no account"', () async {
      await svc.syncTransaction(tx(accountId: 'gone'));
      final rows = bodyRows(api.sent('POST', '/rest/v1/transactions')).toList();
      expect(rows.single['account_id'], isNull);
    });

    test('a goal that no longer exists is sent as "no goal"', () async {
      await svc.syncTransaction(tx(goalId: 'gone'));
      final rows = bodyRows(api.sent('POST', '/rest/v1/transactions')).toList();
      expect(rows.single['goal_id'], isNull);
    });

    test('an existing account is kept', () async {
      await db.insert('accounts', {
        'id': 'acc1',
        'name': 'Kas',
        'type': 'cash',
        'balance': 0.0,
        'openingBalance': 0.0,
        'createdAt': now.millisecondsSinceEpoch,
        'scope': 'group',
        'groupId': 'g1',
      });
      await svc.syncTransaction(tx(accountId: 'acc1'));
      final rows = bodyRows(api.sent('POST', '/rest/v1/transactions')).toList();
      expect(rows.single['account_id'], 'acc1');
    });

    test('a refused upload is queued and sent later', () async {
      api.on(
        'POST',
        '/rest/v1/transactions',
        (r) => FakeReply.error(500, 'XX000', 'down'),
      );
      await svc.syncTransaction(tx());
      expect(svc.pendingSyncCount, 1);

      api.clearRoutes();
      api.clearRequests();
      await svc.syncNow();
      expect(svc.pendingSyncCount, 0);
      expect(
        bodyRows(api.sent('POST', '/rest/v1/transactions')).single['id'],
        't1',
      );
    });
  });

  test(
    'a change from another member on a money table triggers a sync',
    () async {
      svc.debugEnqueue('messages', {
        'id': 'mq',
        'text': 'q',
        'group_id': 'g1',
        'user_id': 'local_user',
      });
      expect(svc.pendingSyncCount, 1);
      RealtimeSyncService.instance.notifyLocalChange(table: 'goals', id: 'x');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(svc.pendingSyncCount, 0);
      expect(api.sent('POST', '/rest/v1/messages'), isNotEmpty);
    },
  );

  test('chat-only changes do not trigger a sync', () async {
    svc.debugEnqueue('messages', {
      'id': 'mq2',
      'text': 'q',
      'group_id': 'g1',
      'user_id': 'local_user',
    });
    RealtimeSyncService.instance.notifyLocalChange(table: 'messages', id: 'x');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(api.requests, isEmpty);
    expect(svc.pendingSyncCount, 1);
  });
}
