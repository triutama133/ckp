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
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_qa_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';
import 'package:catatan_keuangan_pintar/widgets/iou_sheet.dart';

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
    tempDir = await Directory.systemTemp.createTemp('coinvlo_iou_sync_');
    PathProviderPlatform.instance = _FakePaths(tempDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
    for (final table in ['transactions', 'accounts', 'ious']) {
      await db.delete(table);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'Balance Quick-Sync reconciles account without inflating income/expense',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_bca',
          name: 'BCA',
          type: 'bank',
          balance: 2950000,
          openingBalance: 2950000,
          createdAt: now,
        ),
      );

      final intent = await ParserService.instance.parseIntent(
        'saldo BCA sekarang 3.2jt',
      );
      expect(intent['intent'], 'balance_sync');
      expect(intent['accountName'], 'bca');
      expect(intent['targetBalance'], 3200000);

      final res = await ChatCommandService.executeCommand(
        intent,
        messageId: 'msg_bs_1',
      );
      expect(res.handled, isTrue);

      final bca = await DBService.instance.getAccount('acc_bca');
      expect(bca?.balance, 3200000);

      final totals = await DBService.instance.getTotalsBetween(
        DateTime(now.year, now.month, 1),
        DateTime(now.year, now.month + 1, 0, 23, 59, 59),
      );
      expect((totals['income'] as num).toDouble(), 0);
      expect((totals['expense'] as num).toDouble(), 0);
    },
  );

  test(
    'Talangan/IOU flow logs receivable, answers queries, and settles back to wallet',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_bca',
          name: 'BCA',
          type: 'bank',
          balance: 1000000,
          openingBalance: 1000000,
          createdAt: now,
        ),
      );

      final createIntent = await ParserService.instance.parseIntent(
        'talangin Budi makan 150rb pakai BCA',
      );
      expect(createIntent['intent'], 'iou_create');
      expect(createIntent['direction'], 'receivable');
      expect(createIntent['person'], 'Budi');
      expect(createIntent['amount'], 150000);

      final createRes = await ChatCommandService.executeCommand(
        createIntent,
        messageId: 'msg_iou_1',
      );
      expect(createRes.handled, isTrue);

      // Real wallet cash dropped, personal spending stayed 0.
      expect((await DBService.instance.getAccount('acc_bca'))?.balance, 850000);
      final totals = await DBService.instance.getTotalsBetween(
        DateTime(now.year, now.month, 1),
        DateTime(now.year, now.month + 1, 0, 23, 59, 59),
      );
      expect((totals['expense'] as num).toDouble(), 0);

      // Query open IOUs
      final qIntent = await ParserService.instance.parseIntent('cek piutang');
      expect(qIntent['intent'], 'query');
      expect(qIntent['queryType'], 'iou');
      final answer = await ChatQaService.answerQuery(qIntent);
      expect(answer.text, contains('Budi'));
      expect(answer.ious?.length, 1);

      // Settle by chat
      final settleIntent = await ParserService.instance.parseIntent(
        'Budi udah bayar',
      );
      expect(settleIntent['intent'], 'iou_settle');
      final settleRes = await ChatCommandService.executeCommand(
        settleIntent,
        messageId: 'msg_iou_2',
      );
      expect(settleRes.handled, isTrue);

      expect(
        (await DBService.instance.getAccount('acc_bca'))?.balance,
        1000000,
      );
      expect(await DBService.instance.getOpenIous(), isEmpty);
    },
  );

  test(
    'SmartSuggestionsService prioritizes time-of-day matching repeated habits',
    () {
      TransactionModel tx(String id, int hour, String note, double amount) =>
          TransactionModel(
            id: id,
            amount: amount,
            currency: 'IDR',
            category: 'Makanan',
            description: note,
            date: DateTime(2026, 12, 10, hour, 0),
            createdAt: DateTime(2026, 12, 10, hour, 0),
            isIncome: false,
            type: 'expense',
          );

      final templates = SmartSuggestionsService.buildTemplatesFromTransactions([
        tx('c1', 8, 'Kopi', 25000),
        tx('c2', 8, 'Kopi', 25000),
        tx('d1', 20, 'Makan malam', 45000),
        tx('d2', 20, 'Makan malam', 45000),
      ], now: DateTime(2026, 12, 11, 8, 30));

      expect(templates, isNotEmpty);
      expect(templates.first.description, 'Kopi');
      expect(templates.first.isTimeMatch, isTrue);
      expect(templates.first.chatPhrase, 'Kopi 25rb');
    },
  );

  test('ledger_rules excludes adjustments and IOUs from income/expense', () {
    for (final t in [
      'adjustment_in',
      'adjustment_out',
      'receivable_in',
      'receivable_out',
      'debt_in',
      'debt_out',
    ]) {
      expect(countsAsIncome(isIncome: true, type: t), isFalse);
      expect(countsAsExpense(isIncome: false, type: t), isFalse);
    }
  });

  testWidgets('OpenIousBanner shows active receivables count and total', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: OpenIousBanner(
            items: [
              IouEntry(
                id: 'i1',
                direction: 'receivable',
                person: 'Budi',
                amount: 150000,
                createdAt: DateTime(2026, 12, 10),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Piutang & Talangan'), findsOneWidget);
    expect(find.textContaining('1 piutang aktif'), findsOneWidget);
  });
}
