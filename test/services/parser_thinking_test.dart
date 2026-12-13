import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';
import 'package:catatan_keuangan_pintar/services/chat_qa_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/semantic_text_engine.dart';

class _Paths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _Paths(this.dir);

  @override
  Future<String?> getApplicationDocumentsPath() async => dir;

  @override
  Future<String?> getTemporaryPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;
  late Database db;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id_ID');
    await initializeDateFormatting('en_US');
    try {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'test-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
    } catch (_) {}
    tmp = await Directory.systemTemp.createTemp('coinvlo_think_');
    PathProviderPlatform.instance = _Paths(tmp.path);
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
      'ious',
      'installments',
      'budgets',
      'recurring_rules',
    ]) {
      await db.delete(table);
    }
    await ParserService.instance.reloadCustomCategories();
  });

  tearDownAll(() async {
    await db.close();
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  test(
    'Level 2 SemanticTextEngine classifies unseen category terms and subword affixes',
    () async {
      final pets = SemanticTextEngine.instance.predictCategory(
        'beli whiskas kucing 45rb',
      );
      expect(pets?.category, 'Pets');

      final care = SemanticTextEngine.instance.predictCategory(
        'sunscreen skintific 95rb',
      );
      expect(care?.category, 'Personal Care');

      final groc = SemanticTextEngine.instance.predictCategory(
        'galon aqua 20rb',
      );
      expect(groc?.category, 'Groceries');

      // Also integrated end-to-end inside ParserService.parseText fallback
      final parsed = await ParserService.instance.parseText(
        'sunscreen skintific 95rb',
      );
      expect(parsed, isNotNull);
      expect(parsed!.category, 'Personal Care');
      expect(parsed.amount, 95000);
    },
  );

  test(
    'Level 2 SemanticTextEngine routes messy conversational queries without breaking small talk',
    () async {
      final whyQ = await ParserService.instance.parseIntent(
        'kok duit cepat habis ya bulan ini?',
      );
      expect(whyQ['intent'], 'query');
      expect(whyQ['queryType'], 'why_spend');

      final safeQ = await ParserService.instance.parseIntent(
        'masih aman jajan hari ini gak?',
      );
      expect(safeQ['intent'], 'query');
      expect(safeQ['queryType'], 'safe_spend');

      final topQ = await ParserService.instance.parseIntent(
        'uangku larinya kemana aja sih?',
      );
      expect(topQ['intent'], 'query');
      expect(topQ['queryType'], 'top_expense');

      final chatter = SemanticTextEngine.instance.classifyIntent('halo');
      expect(chatter, isNull);
    },
  );

  test(
    'Level 1 ChatQaService answers "why_spend" with category spikes and outlier rows',
    () async {
      final now = DateTime.now();
      final lastMonth = DateTime(now.year, now.month - 1, 10);
      final thisMonth = DateTime(now.year, now.month, 5);

      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'prev_shop',
          amount: 200000,
          currency: 'IDR',
          category: 'Shopping',
          description: 'Belanja bulan lalu',
          date: lastMonth,
          createdAt: lastMonth,
          isIncome: false,
          type: 'expense',
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'curr_shop_1',
          amount: 750000,
          currency: 'IDR',
          category: 'Shopping',
          description: 'Sepatu kerja',
          date: thisMonth,
          createdAt: thisMonth,
          isIncome: false,
          type: 'expense',
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'curr_food_1',
          amount: 120000,
          currency: 'IDR',
          category: 'Food & Drinks',
          description: 'Makan malam',
          date: thisMonth,
          createdAt: thisMonth,
          isIncome: false,
          type: 'expense',
        ),
      );

      final intent = await ParserService.instance.parseIntent(
        'kenapa bulan ini boros banget?',
      );
      expect(intent['intent'], 'query');
      expect(intent['queryType'], 'why_spend');

      final ans = await ChatQaService.answerQuery(intent);
      expect(ans.text, contains('Shopping'));
      expect(ans.text, contains('Sepatu kerja'));
      expect(ans.transactions, isNotNull);
      expect(ans.transactions!.first.id, 'curr_shop_1');
    },
  );

  test(
    'Level 1 compound expense + partial IOU keeps cash balance and debt accurate',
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

      // Case 1: Receivable split ("makan siang 120rb tapi 40rb talangin Budi pakai BCA")
      final recvIntent = await ParserService.instance.parseIntent(
        'makan siang 120rb pakai BCA, 40rb talangin Budi',
      );
      expect(recvIntent['intent'], 'compound_expense_iou');
      expect(recvIntent['direction'], 'receivable');
      expect(recvIntent['totalAmount'], 120000);
      expect(recvIntent['iouAmount'], 40000);
      expect(recvIntent['person'], 'Budi');

      final recvRes = await ChatCommandService.executeCommand(
        recvIntent,
        messageId: 'msg_cmp_1',
      );
      expect(recvRes.handled, isTrue);
      // 80k net expense + 40k receivable = 120k out of BCA -> 880,000 left
      expect((await DBService.instance.getAccount('acc_bca'))?.balance, 880000);

      // Case 2: Payable split ("servis motor 450rb pakai BCA tapi 150rb ditalangin Andi")
      final payIntent = await ParserService.instance.parseIntent(
        'servis motor 450rb pakai BCA tapi 150rb ditalangin Andi',
      );
      expect(payIntent['intent'], 'compound_expense_iou');
      expect(payIntent['direction'], 'payable');
      expect(payIntent['person'], 'Andi');

      final payRes = await ChatCommandService.executeCommand(
        payIntent,
        messageId: 'msg_cmp_2',
      );
      expect(payRes.handled, isTrue);
      // Only 300k left user's BCA directly; 150k is debt owed to Andi -> 580,000 left
      expect((await DBService.instance.getAccount('acc_bca'))?.balance, 580000);

      final openIous = await DBService.instance.getOpenIous();
      expect(openIous.length, 2);
    },
  );

  test(
    'Level 1 chained addition and compound follow-up edit helpers parse cleanly',
    () {
      final chained = parseChainedAddFollowUp('tambah parkir 5rb');
      expect(chained, isNotNull);
      expect(chained!.rawEntry, 'parkir 5rb');

      expect(parseChainedAddFollowUp('makan 25rb'), isNull);

      final edits = parseCompoundFollowUpEdits(
        'salah, harusnya 45rb pakai BCA',
      );
      expect(edits.length, 2);
      expect(edits[0].kind, FollowUpEditKind.amount);
      expect(edits[0].value, '45rb');
      expect(edits[1].kind, FollowUpEditKind.account);
      expect(edits[1].value, 'BCA');
    },
  );
}
