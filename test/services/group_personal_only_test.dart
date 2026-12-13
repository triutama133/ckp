import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';

class _Paths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String d;
  _Paths(this.d);
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
}

/// Installments and IOUs never sync to a group, so typed in a group space they
/// are kept in the Personal space (and the chat says so).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  sqfliteFfiInit();

  late Directory tmp;
  late Database db;

  setUpAll(() async {
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'k',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmp = await Directory.systemTemp.createTemp('ckp_grp_personal_');
    PathProviderPlatform.instance = _Paths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    await ParserService.instance.reloadCustomCategories();
    await db.delete('accounts');
    await DBService.instance.insertAccount(
      Account(
        id: 'acc_kas',
        name: 'Kas',
        type: 'cash',
        balance: 0,
        createdAt: DateTime.now(),
      ),
    );
  });

  setUp(() async {
    await LocaleService.instance.set(AppLanguage.en);
    await CurrencyService.instance.setCurrency('IDR');
    await db.delete('installments');
    await db.delete('ious');
    await db.delete('transactions');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<ChatCommandResult> say(String text, {String? groupId}) async =>
      ChatCommandService.executeCommand(
        await ParserService.instance.parseIntent(text),
        groupId: groupId,
        messageId: 'm_${text.hashCode}',
      );

  test('an installment typed in a group space is saved as personal', () async {
    final r = await say('cicilan hp 600rb 6 bulan', groupId: 'g1');
    expect(r.handled, isTrue);
    expect(r.replyText, contains('Personal space'));
    final personal = await DBService.instance.getActiveInstallments();
    final group = await DBService.instance.getActiveInstallments(groupId: 'g1');
    expect(personal, hasLength(1));
    expect(personal.single.scope, 'personal');
    expect(personal.single.groupId, isNull);
    expect(group, isEmpty);
  });

  test('an IOU typed in a group space is saved as personal', () async {
    final r = await say('pinjam 100rb ke budi', groupId: 'g1');
    expect(r.replyText, contains('Personal space'));
    expect(await DBService.instance.getOpenIous(), hasLength(1));
    expect(await DBService.instance.getOpenIous(groupId: 'g1'), isEmpty);
  });

  test('settling in the group space finds the personal IOU', () async {
    await say('pinjam 100rb ke budi', groupId: 'g1');
    final r = await say('bayar hutang ke budi 100rb', groupId: 'g1');
    expect(r.handled, isTrue);
    expect(await DBService.instance.getOpenIous(), isEmpty);
  });

  test('in the personal space nothing is added to the reply', () async {
    final r = await say('cicilan hp 600rb 6 bulan');
    expect(r.replyText, isNot(contains('Personal space')));
  });
}
