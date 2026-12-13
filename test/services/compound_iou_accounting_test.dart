import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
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
    tmp = await Directory.systemTemp.createTemp('ckp_cmds_');
    PathProviderPlatform.instance = _Paths(tmp.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    await ParserService.instance.reloadCustomCategories();
    // Three real accounts, so nothing is picked by default.
    await db.delete('accounts');
    for (final n in ['Kas', 'BRI', 'Bank Jago']) {
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_${n.toLowerCase().replaceAll(' ', '_')}',
          name: n,
          type: 'bank',
          balance: 0,
          createdAt: DateTime.now(),
        ),
      );
    }
  });

  setUp(() async {
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  Future<Map<String, dynamic>> parse(String t) =>
      ParserService.instance.parseIntent(t);

  Future<List<TransactionModel>> run(String t, String id) async {
    final r = await ChatCommandService.executeCommand(
      await parse(t),
      messageId: id,
    );
    expect(r.handled, isTrue, reason: t);
    return r.transactions;
  }

  group('a bill split with a friend', () {
    test(
      'a friend covered part of it: the whole bill is my spending',
      () async {
        final made = await run(
          'servis motor 450rb tapi 150rb ditalangin Andi',
          'cmp_pay',
        );
        expect(made, hasLength(2));
        final expense = made.firstWhere((t) => t.type == 'expense');
        final debt = made.firstWhere((t) => t.type == 'debt_in');
        expect(expense.amount, 450000);
        expect(debt.amount, 150000);
        expect(debt.isIncome, isTrue);
        // The 450.000 counts as spending; the borrowed 150.000 does not count
        // as income, and paying it back later is not spending again.
        expect(
          made
              .where(
                (t) => countsAsExpense(
                  isIncome: t.isIncome,
                  type: t.type,
                  goalId: t.goalId,
                ),
              )
              .fold<double>(0, (a, t) => a + t.amount),
          450000,
        );
        expect(
          made.any(
            (t) => countsAsIncome(
              isIncome: t.isIncome,
              type: t.type,
              goalId: t.goalId,
            ),
          ),
          isFalse,
        );
      },
    );

    test('I fronted for a friend: only my part is my spending', () async {
      final made = await run('makan 120rb, 40rb talangin Budi', 'cmp_recv');
      final expense = made.firstWhere((t) => t.type == 'expense');
      final owed = made.firstWhere((t) => t.type == 'receivable_out');
      expect(expense.amount, 80000);
      expect(owed.amount, 40000);
    });
  });

  group('the semantic category guess stays careful', () {
    Future<String?> categoryOf(String t) async {
      final r = await parse(t);
      expect(r['intent'], 'create', reason: t);
      return ((r['transactions'] as List).first as dynamic).category as String?;
    }

    test('words the rules never knew are now placed', () async {
      expect(await categoryOf('beli cat tembok 150rb'), 'Rent & Home');
      expect(await categoryOf('spaylater 500rb'), 'Installments & Debt');
    });

    test('giving money to somebody is asked about, not guessed', () async {
      expect(await categoryOf('ngasih ibu 100rb'), isNull);
    });

    test(
      'a payment category from the rules is not overridden by a guess',
      () async {
        expect(await categoryOf('topup gopay 100rb'), 'E-Wallet');
      },
    );
  });
}
