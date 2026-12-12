import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

/// Gives a screen test a real, empty app database in a temp folder, a
/// signed-out Supabase client and the plugin stubs the app expects.
///
/// Call once at the start of the test (inside the test body, not setUpAll, so
/// it can use `tester.runAsync`). Seed data afterwards with `DBService`.
Future<void> prepareScreenTest(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  http.Client? httpClient,
}) async {
  // Settings saved by an earlier test must not leak into this one.
  SharedPreferences.resetStatic();
  SharedPreferences.setMockInitialValues(prefs);
  for (final name in [
    'com.llfbandit.app_links/messages',
    'com.llfbandit.app_links/events',
    'dev.fluttercommunity.plus/connectivity',
    'dev.fluttercommunity.plus/connectivity_status',
  ]) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
  }
  // Secure storage (E2EE keys) kept in memory, empty at the start of each test.
  final secure = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async {
          final args = (call.arguments as Map?) ?? const {};
          final key = args['key'] as String?;
          switch (call.method) {
            case 'read':
              return secure[key];
            case 'write':
              secure[key!] = args['value'] as String;
              return null;
            case 'delete':
              secure.remove(key);
              return null;
            case 'deleteAll':
              secure.clear();
              return null;
            case 'readAll':
              return Map<String, String>.from(secure);
            case 'containsKey':
              return secure.containsKey(key);
          }
          return null;
        },
      );
  // Notifications: accept every call; permission questions are answered "yes".
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('dexterous.com/flutter/local_notifications'),
        (call) async =>
            call.method == 'initialize' || call.method.startsWith('request')
            ? true
            : null,
      );
  await tester.runAsync(() async {
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      httpClient: httpClient,
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
    final tmp = await Directory.systemTemp.createTemp('ckp_screen_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // The app database is a singleton that outlives a single test, so start
    // each test from an empty ledger.
    DBService.instance.resetGoalEnsureChainForTest();
    final db = await DBService.instance.database;
    for (final table in [
      'transactions',
      'messages',
      'accounts',
      'goals',
      'gold_transactions',
      'gold_holdings',
      'gold_types',
      'group_members',
      'group_invites',
      'groups',
    ]) {
      await db.delete(table);
    }
  });
}

/// Lets database work and animations finish, then draws the result.
Future<void> settle(WidgetTester tester, {int rounds = 20}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Removes the screen and lets zero-length timers (tour start, debounced
/// saves) run, so the test does not end with a timer still pending.
Future<void> finishScreenTest(WidgetTester tester) async {
  // Let database reads that are still running finish while the screen exists.
  await settle(tester, rounds: 6);
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

/// Makes the test window tall enough that long lists are fully built.
void tallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 8000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Preferences of a user who has already finished the first-run setup, the
/// welcome notes and the app tour, so none of them covers the screen.
const returningUserPrefs = <String, Object>{
  'onboarding_complete': true,
  'welcome_hints_shown': true,
  'tutorial_interactive_app_tour_completed': true,
};
