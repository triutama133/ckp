import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/chat_catch_up.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/fake_supabase.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getTemporaryPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;

  Map<String, dynamic> cloudMessage(
    String id,
    String text, {
    String user = 'siti',
    bool system = false,
  }) => {
    'id': id,
    'group_id': 'g1',
    'user_id': user,
    'text': text,
    'is_system': system,
    'created_at': DateTime(2026, 3, 1, 10).toUtc().toIso8601String(),
  };

  Future<String?> nameFor(String? id) async => id == 'siti' ? 'Siti' : id;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_catchup_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    api.clearRoutes();
    api.clearRequests();
    await db.delete('messages');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test(
    'messages the phone does not have are stored with the sender name',
    () async {
      api.on(
        'GET',
        '/rest/v1/messages',
        (r) => FakeReply.ok([
          cloudMessage('m1', 'halo'),
          cloudMessage('m2', 'Saved', user: 'bot', system: true),
        ]),
      );

      final added = await catchUpGroupMessages(
        'g1',
        knownIds: {},
        senderNameFor: nameFor,
      );

      expect(added, isTrue);
      final stored = await DBService.instance.getMessagesForGroup('g1');
      expect(stored.map((m) => m.text), containsAll(['halo', 'Saved']));
      expect(stored.firstWhere((m) => m.id == 'm1').userId, 'siti');
      expect(stored.firstWhere((m) => m.id == 'm2').isSystem, isTrue);
    },
  );

  test('messages already on screen are not stored again', () async {
    api.on(
      'GET',
      '/rest/v1/messages',
      (r) => FakeReply.ok([cloudMessage('m1', 'halo')]),
    );

    final added = await catchUpGroupMessages(
      'g1',
      knownIds: {'m1'},
      senderNameFor: nameFor,
    );

    expect(added, isFalse);
    expect(await DBService.instance.getMessagesForGroup('g1'), isEmpty);
  });

  test('only this Group, and not deleted messages, are asked for', () async {
    api.on('GET', '/rest/v1/messages', (r) => FakeReply.ok([]));

    await catchUpGroupMessages('g1', knownIds: {}, senderNameFor: nameFor);

    final q = api.sent('GET', '/rest/v1/messages').single.url.queryParameters;
    expect(q['group_id'], 'eq.g1');
    expect(q['deleted_at'], 'is.null');
  });

  test('a failed fetch returns false instead of throwing', () async {
    api.on(
      'GET',
      '/rest/v1/messages',
      (r) => FakeReply.error(500, 'XX000', 'boom'),
    );

    final added = await catchUpGroupMessages(
      'g1',
      knownIds: {},
      senderNameFor: nameFor,
    );

    expect(added, isFalse);
  });
}
