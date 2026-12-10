import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/account_suggestions.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

Account _acct(String id, String name) =>
    Account(id: id, name: name, type: 'bank', createdAt: DateTime(2026));

TransactionModel _tx(
  String id, {
  String? accountId,
  String? goalId,
  String? type,
}) => TransactionModel(
  id: id,
  amount: 1000,
  currency: 'IDR',
  category: 'Umum',
  description: id,
  date: DateTime.now(),
  createdAt: DateTime.now(),
  isIncome: false,
  type: type ?? 'expense',
  accountId: accountId,
  goalId: goalId,
);

void main() {
  sqfliteFfiInit();
  late Directory tmp;
  late Database db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmp = await Directory.systemTemp.createTemp('ckp_acct_sugg_');
    PathProviderPlatform.instance = _FakePaths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    for (final t in ['transactions', 'accounts']) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('the most used account comes first, then by name', () async {
    for (final a in [
      _acct('a', 'BCA'),
      _acct('b', 'BRI'),
      _acct('c', 'Tunai'),
      _acct('d', 'Dana'),
    ]) {
      await DBService.instance.insertAccount(a);
    }
    await DBService.instance.insertTransaction(_tx('1', accountId: 'c'));
    await DBService.instance.insertTransaction(_tx('2', accountId: 'c'));
    await DBService.instance.insertTransaction(_tx('3', accountId: 'b'));

    final names = (await suggestAccounts()).map((a) => a.name).toList();
    expect(names, ['Tunai', 'BRI', 'BCA', 'Dana']);
  });

  test('at most four accounts are suggested', () async {
    for (var i = 0; i < 6; i++) {
      await DBService.instance.insertAccount(_acct('x$i', 'Akun $i'));
    }
    expect((await suggestAccounts()).length, 4);
  });

  test('no accounts, no suggestions', () async {
    expect(await suggestAccounts(), isEmpty);
  });

  test('only entries without an account, goal or special type ask', () {
    expect(needsAccountChoice(_tx('1')), isTrue);
    expect(needsAccountChoice(_tx('2', accountId: '')), isTrue);
    expect(needsAccountChoice(_tx('3', accountId: 'a')), isFalse);
    expect(needsAccountChoice(_tx('4', goalId: 'g')), isFalse);
    expect(needsAccountChoice(_tx('5', type: 'saving')), isFalse);
  });
}
