import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_qa_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';
import 'package:catatan_keuangan_pintar/services/onboarding_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/statement_import_service.dart';
import 'package:catatan_keuangan_pintar/widgets/installment_sheet.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);

  @override
  Future<String?> getApplicationDocumentsPath() async => dir;

  @override
  Future<String?> getTemporaryPath() async => dir;
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late Database db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
    } catch (_) {}
    tempDir = await Directory.systemTemp.createTemp('coinvlo_inst_fix_');
    PathProviderPlatform.instance = _FakePaths(tempDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
    await CashflowService.instance.setPaydayDay(1);
    for (final table in [
      'transactions',
      'accounts',
      'installments',
      'installment_payments',
      'ious',
      'budgets',
      'recurring_rules',
    ]) {
      await db.delete(table);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> addBca() => DBService.instance.insertAccount(
    Account(
      id: 'acc_bca',
      name: 'BCA',
      type: 'bank',
      balance: 3000000,
      openingBalance: 3000000,
      createdAt: DateTime.now(),
    ),
  );

  /// Pretends the payments so far were made ten minutes ago.
  Future<void> ageTransactions() async {
    await db.update('transactions', {
      'createdAt': DateTime.now()
          .subtract(const Duration(minutes: 10))
          .millisecondsSinceEpoch,
    });
  }

  Future<ChatCommandResult> say(String text, String id) async =>
      ChatCommandService.executeCommand(
        await ParserService.instance.parseIntent(text),
        messageId: id,
      );

  test('the pay command keeps the plan name and the amount apart', () async {
    final i = await ParserService.instance.parseIntent(
      'bayar cicilan motor 1,2jt',
    );
    expect(i['intent'], 'installment_pay');
    expect(i['target'], 'motor');
    expect(i['amount'], 1200000);
  });

  test('paying an untracked installment still records the expense', () async {
    await addBca();
    final res = await say('bayar cicilan motor 1,2jt pakai BCA', 'm1');
    expect(res.handled, isTrue);
    expect(res.transactions, hasLength(1));
    expect(res.transactions.first.amount, 1200000);
    expect(res.transactions.first.category, isNotNull);
    expect(res.replyText, contains('motor'));
    expect(await DBService.instance.getActiveInstallments(), isEmpty);
    expect((await DBService.instance.getAccount('acc_bca'))?.balance, 1800000);
  });

  test('with nothing to pay and no amount, it says so', () async {
    final res = await say('bayar cicilan', 'm2');
    expect(res.handled, isTrue);
    expect(res.transactions, isEmpty);
  });

  test('deleting a payment steps the plan back', () async {
    await addBca();
    await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
    final before = (await DBService.instance.getActiveInstallments()).first;
    final pay = await say('bayar cicilan hp', 'b');
    var plan = (await DBService.instance.getActiveInstallments()).first;
    expect(plan.paidMonths, 1);
    expect((await DBService.instance.getAccount('acc_bca'))?.balance, 2400000);

    await DBService.instance.deleteTransactionsSoft([
      for (final t in pay.transactions) t.id,
    ]);
    plan = (await DBService.instance.getActiveInstallments()).first;
    expect(plan.paidMonths, 0);
    expect(plan.remainingMonths, 6);
    expect(plan.nextDueDate, before.nextDueDate);
    expect((await DBService.instance.getAccount('acc_bca'))?.balance, 3000000);

    // Deleting it again changes nothing.
    await DBService.instance.deleteTransactionsSoft([
      for (final t in pay.transactions) t.id,
    ]);
    plan = (await DBService.instance.getActiveInstallments()).first;
    expect(plan.paidMonths, 0);
  });

  test('deleting the last payment reopens a finished plan', () async {
    await addBca();
    await say('kredivo 200rb x 2 bln pakai BCA', 'a');
    await say('bayar cicilan kredivo', 'b');
    await ageTransactions();
    final last = await say('bayar cicilan kredivo', 'c');
    expect(await DBService.instance.getActiveInstallments(), isEmpty);

    await DBService.instance.deleteTransactionsSoft([
      for (final t in last.transactions) t.id,
    ]);
    final plan = (await DBService.instance.getActiveInstallments()).single;
    expect(plan.paidMonths, 1);
    expect(plan.status, 'active');
  });

  test('with several plans it never guesses which one to pay', () async {
    await addBca();
    await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
    await say('kredivo laptop 900rb x 3 bln pakai BCA', 'b');

    final ask = await say('bayar cicilan', 'c');
    expect(ask.handled, isTrue);
    expect(ask.transactions, isEmpty);
    expect(ask.replyText, contains('hp'));
    expect(ask.replyText, contains('laptop'));
    for (final p in await DBService.instance.getActiveInstallments()) {
      expect(p.paidMonths, 0);
    }

    final named = await say('bayar cicilan laptop', 'd');
    expect(named.transactions, hasLength(1));
    final plans = await DBService.instance.getActiveInstallments();
    expect(plans.firstWhere((p) => p.title.contains('laptop')).paidMonths, 1);
    expect(plans.firstWhere((p) => p.title.contains('hp')).paidMonths, 0);
  });

  test('the account is not part of the plan name', () async {
    await addBca();
    await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
    final plan = (await DBService.instance.getActiveInstallments()).single;
    expect(plan.title, 'hp');
    expect(plan.accountId, isNotNull);

    await say('kredivo 200rb x 3 bln pakai BCA', 'b');
    final titles = (await DBService.instance.getActiveInstallments())
        .map((p) => p.title);
    expect(titles, contains('Kredivo'));
  });

  test('a repeated pay message does not pay two months', () async {
    await addBca();
    await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
    final first = await say('bayar cicilan hp', 'b');
    expect(first.transactions, hasLength(1));
    final again = await say('bayar cicilan hp', 'c');
    expect(again.handled, isTrue);
    expect(again.transactions, isEmpty);
    expect(
      (await DBService.instance.getActiveInstallments()).single.paidMonths,
      1,
    );

    // A few minutes later the next month can be paid.
    await ageTransactions();
    final next = await say('bayar cicilan hp', 'd');
    expect(next.transactions, hasLength(1));
    expect(
      (await DBService.instance.getActiveInstallments()).single.paidMonths,
      2,
    );
  });

  test('deleting the just-made payment lets it be paid again at once',
      () async {
    await addBca();
    await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
    final first = await say('bayar cicilan hp', 'b');
    await DBService.instance.deleteTransactionsSoft([
      for (final t in first.transactions) t.id,
    ]);
    final again = await say('bayar cicilan hp', 'c');
    expect(again.transactions, hasLength(1));
  });

  test('the logout summary counts open IOUs and installments', () async {
    await addBca();
    await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
    await db.insert('ious', {
      'id': 'iou2',
      'direction': 'owed_to_me',
      'person': 'Budi',
      'amount': 50000.0,
      'paidAmount': 0.0,
      'currency': 'IDR',
      'scope': 'personal',
      'status': 'open',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    await db.insert('ious', {
      'id': 'iou3',
      'direction': 'owed_to_me',
      'person': 'Sari',
      'amount': 10000.0,
      'paidAmount': 10000.0,
      'currency': 'IDR',
      'scope': 'personal',
      'status': 'settled',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    final summary = await BackupService.instance.localOnlySummary();
    expect(summary.ious, 1);
    expect(summary.installments, 1);
    expect(summary.isEmpty, isFalse);
    expect(summary.describe(), contains('1'));
  });

  test(
    'installments, payments and IOUs survive a backup and restore',
    () async {
      await addBca();
      await say('spaylater hp 600rb x 6 bln pakai BCA', 'a');
      final pay = await say('bayar cicilan hp', 'b');
      await db.insert('ious', {
        'id': 'iou1',
        'direction': 'owed_to_me',
        'person': 'Budi',
        'amount': 50000.0,
        'paidAmount': 0.0,
        'currency': 'IDR',
        'scope': 'personal',
        'status': 'open',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });

      final dir = await Directory.systemTemp.createTemp('coinvlo_snap_');
      final kept = await BackupService.instance.savePersonalSnapshot(
        'user1',
        db: db,
        dir: dir,
      );
      expect(kept, greaterThan(0));

      for (final t in ['installments', 'installment_payments', 'ious']) {
        await db.delete(t);
      }
      expect(await DBService.instance.getActiveInstallments(), isEmpty);

      await BackupService.instance.restorePersonalSnapshot(
        'user1',
        db: db,
        dir: dir,
      );
      expect(
        (await DBService.instance.getActiveInstallments()).single.paidMonths,
        1,
      );
      expect(await db.query('ious'), hasLength(1));

      // The restored link still lets an undo step the plan back.
      await DBService.instance.deleteTransactionsSoft([
        for (final t in pay.transactions) t.id,
      ]);
      expect(
        (await DBService.instance.getActiveInstallments()).single.paidMonths,
        0,
      );
      await dir.delete(recursive: true);
    },
  );
}
