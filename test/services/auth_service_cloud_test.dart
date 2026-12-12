import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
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

String _b64(Object o) =>
    base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');

/// A token the client accepts as unexpired.
String jwt(String userId) {
  final exp = DateTime.now().add(const Duration(hours: 1));
  return '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${_b64({'sub': userId, 'exp': exp.millisecondsSinceEpoch ~/ 1000, 'role': 'authenticated'})}.sig';
}

Map<String, dynamic> userJson(String id, String email, {String? name}) => {
  'id': id,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': email,
  'created_at': DateTime(2026).toUtc().toIso8601String(),
  'app_metadata': <String, dynamic>{},
  'user_metadata': {if (name != null) 'full_name': name},
};

Map<String, dynamic> sessionJson(String id, String email, {String? name}) => {
  'access_token': jwt(id),
  'token_type': 'bearer',
  'expires_in': 3600,
  'refresh_token': 'refresh-$id',
  'user': userJson(id, email, name: name),
};

void main() {
  sqfliteFfiInit();
  final api = FakeSupabaseHttp();
  late Directory tmpDir;
  late Database db;
  late AuthService auth;

  void serverAcceptsPassword(String id, String email, {String? name}) {
    api.on(
      'POST',
      '/auth/v1/token',
      (r) => FakeReply.ok(sessionJson(id, email, name: name)),
    );
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/google_sign_in'),
          (call) async => call.method == 'isSignedIn' ? false : null,
        );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: api,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_auth_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    auth = AuthService.instance;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    api.clearRoutes();
    api.clearRequests();
    if (auth.isLoggedIn) {
      serverAcceptsPassword('x', 'x@x');
      await auth.endAuthSession();
      api.clearRoutes();
    }
    await db.delete('accounts');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test('before anyone signs in the phone has a local identity', () {
    expect(auth.isLoggedIn, isFalse);
    expect(auth.userId, 'local_user');
    expect(auth.userEmail, isNull);
  });

  group('signing in', () {
    test('a correct password logs in and remembers who', () async {
      serverAcceptsPassword('u1', 'ani@example.com', name: 'Ani');
      final res = await auth.signInWithEmail(
        email: 'ani@example.com',
        password: 'rahasia123',
      );
      expect(res.user!.id, 'u1');
      expect(auth.isLoggedIn, isTrue);
      expect(auth.userId, 'u1');
      expect(auth.userEmail, 'ani@example.com');
      expect(auth.userName, 'Ani');
      expect(await auth.getLocalUserId(), 'u1');
      // The public profile row is written so queries by user work.
      final upserts = api.sent('POST', '/rest/v1/users').toList();
      expect(upserts, isNotEmpty);
      expect(upserts.first.body, contains('ani@example.com'));
    });

    test('a wrong password is refused and nobody is logged in', () async {
      api.on(
        'POST',
        '/auth/v1/token',
        (r) => FakeReply(400, {
          'error': 'invalid_grant',
          'error_description': 'Invalid login credentials',
          'code': 400,
          'msg': 'Invalid login credentials',
        }),
      );
      await expectLater(
        auth.signInWithEmail(email: 'ani@example.com', password: 'salah'),
        throwsA(isA<AuthException>()),
      );
      expect(auth.isLoggedIn, isFalse);
    });

    test(
      'a different person logging in does not inherit the old data',
      () async {
        SharedPreferences.setMockInitialValues({'current_user_id': 'old-user'});
        await db.insert('accounts', {
          'id': 'left-over',
          'name': 'Punya orang lain',
          'type': 'cash',
          'balance': 1.0,
          'openingBalance': 1.0,
          'createdAt': DateTime(2026).millisecondsSinceEpoch,
          'scope': 'personal',
        });
        serverAcceptsPassword('u2', 'budi@example.com');
        await auth.signInWithEmail(
          email: 'budi@example.com',
          password: 'rahasia123',
        );
        expect(await db.query('accounts'), isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('current_user_id'), 'u2');
      },
    );

    test('the same person logging in again keeps their data', () async {
      SharedPreferences.setMockInitialValues({'current_user_id': 'u3'});
      await db.insert('accounts', {
        'id': 'mine',
        'name': 'Dompet',
        'type': 'cash',
        'balance': 1.0,
        'openingBalance': 1.0,
        'createdAt': DateTime(2026).millisecondsSinceEpoch,
        'scope': 'personal',
      });
      serverAcceptsPassword('u3', 'cici@example.com');
      await auth.signInWithEmail(
        email: 'cici@example.com',
        password: 'rahasia123',
      );
      expect((await db.query('accounts')).single['id'], 'mine');
    });
  });

  test('signing out forgets the person and empties the phone', () async {
    serverAcceptsPassword('u4', 'dedi@example.com');
    await auth.signInWithEmail(
      email: 'dedi@example.com',
      password: 'rahasia123',
    );
    await db.insert('accounts', {
      'id': 'a',
      'name': 'Dompet',
      'type': 'cash',
      'balance': 1.0,
      'openingBalance': 1.0,
      'createdAt': DateTime(2026).millisecondsSinceEpoch,
      'scope': 'personal',
    });
    api.on('POST', '/auth/v1/logout', (r) => const FakeReply(204, null));
    await auth.signOut();
    expect(auth.isLoggedIn, isFalse);
    expect(auth.userId, 'local_user');
    expect(await auth.getLocalUserId(), isNull);
    expect(await db.query('accounts'), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('sync_last_at'), 0);
  });

  group('signing up', () {
    test('a new account gets a profile row with the name', () async {
      api.on(
        'POST',
        '/auth/v1/signup',
        (r) => FakeReply.ok(sessionJson('u5', 'eka@example.com', name: 'Eka')),
      );
      final res = await auth.signUpWithEmail(
        email: 'eka@example.com',
        password: 'rahasia123',
        fullName: 'Eka',
      );
      expect(res.user!.id, 'u5');
      final body = api.sent('POST', '/auth/v1/signup').single.json as Map;
      expect((body['data'] as Map)['full_name'], 'Eka');
      expect(api.sent('POST', '/rest/v1/users'), isNotEmpty);
      expect(await auth.getLocalUserId(), 'u5');
    });

    test('a refused sign-up is passed on', () async {
      api.on(
        'POST',
        '/auth/v1/signup',
        (r) => FakeReply(422, {
          'code': 422,
          'error_code': 'user_already_exists',
          'msg': 'User already registered',
        }),
      );
      await expectLater(
        auth.signUpWithEmail(email: 'eka@example.com', password: 'rahasia123'),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('password reset and profile', () {
    test('asking for a reset code sends the email', () async {
      api.on('POST', '/auth/v1/recover', (r) => FakeReply.ok({}));
      await auth.requestPasswordResetCode('  ani@example.com ');
      await auth.resetPassword('ani@example.com');
      final sent = api.sent('POST', '/auth/v1/recover').toList();
      expect(sent, hasLength(2));
      expect((sent.first.json as Map)['email'], 'ani@example.com');
    });

    test('a correct code opens the reset session', () async {
      api.on(
        'POST',
        '/auth/v1/verify',
        (r) => FakeReply.ok(sessionJson('u6', 'fani@example.com')),
      );
      await auth.verifyPasswordResetCode(
        email: 'fani@example.com',
        code: ' 123456 ',
      );
      final sent = api.sent('POST', '/auth/v1/verify').single.json as Map;
      expect(sent['token'], '123456');
      expect(sent['type'], 'recovery');
    });

    test('a wrong code is refused', () async {
      api.on(
        'POST',
        '/auth/v1/verify',
        (r) => FakeReply(403, {
          'code': 403,
          'error_code': 'otp_expired',
          'msg': 'Token has expired or is invalid',
        }),
      );
      await expectLater(
        auth.verifyPasswordResetCode(email: 'fani@example.com', code: '000000'),
        throwsA(isA<AuthException>()),
      );
    });

    test('updating the name and the password goes to the server', () async {
      serverAcceptsPassword('u7', 'gina@example.com');
      await auth.signInWithEmail(
        email: 'gina@example.com',
        password: 'rahasia123',
      );
      api.on(
        'PUT',
        '/auth/v1/user',
        (r) => FakeReply.ok(userJson('u7', 'gina@example.com', name: 'Gina')),
      );
      final res = await auth.updateProfile(fullName: 'Gina');
      expect(res.user!.id, 'u7');
      await auth.updatePassword('barulagi123');
      await auth.updateEmail('gina2@example.com');
      final puts = api.sent('PUT', '/auth/v1/user').toList();
      expect(puts, hasLength(3));
      expect(((puts[0].json as Map)['data'] as Map)['full_name'], 'Gina');
      expect((puts[1].json as Map)['password'], 'barulagi123');
      expect((puts[2].json as Map)['email'], 'gina2@example.com');
    });
  });

  group('deleting the account', () {
    test('without a login it asks the person to sign in first', () async {
      await expectLater(auth.deleteAccount(), throwsA(isA<AuthException>()));
    });

    test('the server deletes it, then the phone forgets everything', () async {
      serverAcceptsPassword('u8', 'hani@example.com');
      await auth.signInWithEmail(
        email: 'hani@example.com',
        password: 'rahasia123',
      );
      api.on('POST', '/functions/v1/delete-user', (r) => FakeReply.ok({}));
      api.on('POST', '/auth/v1/logout', (r) => const FakeReply(204, null));
      await auth.deleteAccount();
      expect(api.sent('POST', '/functions/v1/delete-user'), hasLength(1));
      expect(auth.isLoggedIn, isFalse);
      expect(await auth.getLocalUserId(), isNull);
    });

    test('if the server fails, the account is not wiped here', () async {
      serverAcceptsPassword('u9', 'ira@example.com');
      await auth.signInWithEmail(
        email: 'ira@example.com',
        password: 'rahasia123',
      );
      api.on(
        'POST',
        '/functions/v1/delete-user',
        (r) => const FakeReply(500, {'error': 'boom'}),
      );
      await expectLater(auth.deleteAccount(), throwsA(anything));
      expect(auth.isLoggedIn, isTrue);
    });
  });

  test('guest mode is separate from being logged in', () async {
    await auth.loadGuestMode();
    expect(auth.isGuest, isFalse);
    expect(await auth.isEmailAvailable('a@b.c'), isTrue);
  });
}
