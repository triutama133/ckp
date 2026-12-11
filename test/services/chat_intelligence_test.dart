import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/chat_qa_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/ocr_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/services/share_import_service.dart';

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

  late Directory tmpDir;
  late Database db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_chat_intel_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ChatMemoryStore.instance.resetForTest();
    QuickReplyNotificationService.instance.resetForTest();
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
    for (final table in [
      'transactions',
      'messages',
      'accounts',
      'goals',
      'budgets',
    ]) {
      await db.delete(table);
    }
  });

  tearDown(() async {
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  test(
    'parseFollowUpEdit detects edits without stealing full transactions',
    () {
      final amt = parseFollowUpEdit('ubah jadi 45rb');
      expect(amt?.kind, FollowUpEditKind.amount);
      expect(amt?.value, '45rb');

      final cat = parseFollowUpEdit('ganti kategori ke Transportasi');
      expect(cat?.kind, FollowUpEditKind.category);
      expect(cat?.value, 'Transportasi');

      final acc = parseFollowUpEdit('pakai BCA');
      expect(acc?.kind, FollowUpEditKind.account);
      expect(acc?.value, 'BCA');

      final dt = parseFollowUpEdit('kemarin');
      expect(dt?.kind, FollowUpEditKind.date);
      expect(dt?.value, 'kemarin');

      final dup = parseFollowUpEdit('duplikat');
      expect(dup?.kind, FollowUpEditKind.duplicate);

      // Full new transactions must NOT be treated as follow-up edits.
      expect(parseFollowUpEdit('ganti oli 50rb'), isNull);
      expect(parseFollowUpEdit('dari pak joko 500rb'), isNull);
      expect(parseFollowUpEdit('ubah 35rb')?.kind, FollowUpEditKind.amount);
      for (final t in [
        'edit terakhir jadi 30rb',
        'ubah yang terakhir jadi 30rb',
        'koreksi tadi jadi 30rb',
        'harusnya 30rb',
        'should be 30',
        'make it 30',
        'change last to 30',
      ]) {
        expect(parseFollowUpEdit(t)?.kind, FollowUpEditKind.amount, reason: t);
      }
      expect(parseFollowUpEdit('edit terakhir bensin 30rb'), isNull);
      expect(parseFollowUpEdit('beli kopi 25rb kemarin'), isNull);
      expect(parseFollowUpEdit('bayar bensin 50rb pakai BCA'), isNull);
    },
  );

  test('biggest-spending questions are queries, in both languages', () async {
    for (final q in [
      'biggest expense this month',
      'top spending',
      'pengeluaran terbesar bulan ini',
      'kategori terbesar',
      'paling boros apa?',
    ]) {
      final r = await ParserService.instance.parseIntent(q);
      expect(r['intent'], 'query', reason: q);
      expect(r['queryType'], 'top_expense', reason: q);
    }
  });

  test(
    'ParserService.parseIntent classifies budget, account, goal, compare, and category queries',
    () async {
      final budget = await ParserService.instance.parseIntent(
        'sisa budget makan bulan ini',
      );
      expect(budget['intent'], 'query');
      expect(budget['queryType'], 'budget');
      expect(budget['target'], 'makan');

      final account = await ParserService.instance.parseIntent(
        'saldo bca berapa',
      );
      expect(account['intent'], 'query');
      expect(account['queryType'], 'account');
      expect(account['target'], 'bca');

      final goal = await ParserService.instance.parseIntent(
        'target rumah kurang berapa',
      );
      expect(goal['intent'], 'query');
      expect(goal['queryType'], 'goal');
      expect(goal['target'], 'rumah');

      final compare = await ParserService.instance.parseIntent(
        'bandingin pengeluaran bulan lalu',
      );
      expect(compare['intent'], 'query');
      expect(compare['queryType'], 'compare');

      final category = await ParserService.instance.parseIntent(
        'habis berapa buat kopi bulan ini',
      );
      expect(category['intent'], 'query');
      expect(category['queryType'], 'category');
      expect(category['target'], 'kopi');
    },
  );

  test(
    'summary requests in English and Indonesian are not read as entries',
    () async {
      for (final text in [
        'summary this month',
        'ringkasan bulan ini',
        'rekap minggu ini',
        'monthly recap',
      ]) {
        final r = await ParserService.instance.parseIntent(text);
        expect(r['intent'], 'summary', reason: text);
      }
    },
  );

  test(
    'QuickReplyNotificationService logs transactions, handles follow-up edits, and answers Q&A headlessly',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_cash',
          name: 'Cash',
          type: 'cash',
          balance: 500000,
          openingBalance: 500000,
          createdAt: now,
        ),
      );
      await DBService.instance.upsertBudget(
        Budget(
          id: 'b_makan',
          category: 'Makanan & Minuman',
          limitAmount: 500000,
          createdAt: now,
          updatedAt: now,
        ),
      );

      // 1. Direct reply logs a transaction and deducts account balance.
      final logRes = await QuickReplyNotificationService.instance
          .processReplyText('makan siang 35rb pakai cash');
      expect(logRes.saved, isTrue);
      expect(logRes.savedCount, 1);
      expect(logRes.replyText, contains('35.000'));

      var acc = await DBService.instance.getAccount('acc_cash');
      expect(acc?.balance, 465000);

      // Messages (user + system) are saved so ChatScreen displays them on resume.
      final msgs = await DBService.instance.getMessagesForGroup(null);
      expect(msgs.length, greaterThanOrEqualTo(2));

      // 2. Follow-up edits from notification update amount, category & account balance.
      final editRes = await QuickReplyNotificationService.instance
          .processReplyText('ubah jadi 50rb');
      expect(editRes.saved, isTrue);
      expect(editRes.replyText, contains('50.000'));
      acc = await DBService.instance.getAccount('acc_cash');
      expect(acc?.balance, 450000);

      final catEditRes = await QuickReplyNotificationService.instance
          .processReplyText('ganti kategori ke Makanan & Minuman');
      expect(catEditRes.saved, isTrue);
      expect(catEditRes.replyText, contains('Makanan & Minuman'));

      // 3. Direct reply answers live account balance & budget headroom.
      final balRes = await QuickReplyNotificationService.instance
          .processReplyText('saldo cash berapa');
      expect(balRes.saved, isFalse);
      expect(balRes.replyText, contains('450.000'));

      final budgetRes = await QuickReplyNotificationService.instance
          .processReplyText('sisa budget makan');
      expect(budgetRes.saved, isFalse);
      expect(budgetRes.replyText, contains('50.000'));
      expect(budgetRes.replyText, contains('450.000'));

      // 4. Shared ChatQaService answers goal and comparison queries too.
      await DBService.instance.insertGoal(
        Goal(
          id: 'g_rumah',
          name: 'Rumah',
          targetAmount: 10000000,
          currentAmount: 2500000,
          createdAt: now,
        ),
      );
      final goalAnswer = await ChatQaService.answerQuery({
        'queryType': 'goal',
        'target': 'rumah',
      });
      expect(goalAnswer.text, contains('Rumah'));
      expect(goalAnswer.text, contains('7.500.000'));
    },
  );

  test(
    'Phase 2 chat commands handle transfers, gold, recurring, goals, and split-bill',
    () async {
      final now = DateTime.now();
      for (final table in [
        'gold_transactions',
        'gold_holdings',
        'recurring_rules',
      ]) {
        await db.delete(table);
      }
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
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_gopay',
          name: 'GoPay',
          type: 'ewallet',
          balance: 100000,
          openingBalance: 100000,
          createdAt: now,
        ),
      );
      await DBService.instance.insertGoal(
        Goal(
          id: 'g_umroh',
          name: 'Umroh',
          targetAmount: 5000000,
          currentAmount: 1000000,
          createdAt: now,
        ),
      );

      // 1. Paired transfer
      final xferRes = await QuickReplyNotificationService.instance
          .processReplyText('transfer 250rb dari BCA ke GoPay');
      expect(xferRes.saved, isTrue);
      expect(xferRes.savedCount, 2);
      expect((await DBService.instance.getAccount('acc_bca'))?.balance, 750000);
      expect(
        (await DBService.instance.getAccount('acc_gopay'))?.balance,
        350000,
      );

      // Verify transfer does NOT count as expense or income in totals
      final totals = await DBService.instance.getTotalsBetween(
        DateTime(now.year, now.month, 1),
        DateTime(now.year, now.month + 1, 0, 23, 59, 59),
      );
      expect(totals['income'], 0);
      expect(totals['expense'], 0);

      // 2. Gold buy
      final goldRes = await QuickReplyNotificationService.instance
          .processReplyText('beli antam 2.5 gram 3.75jt');
      expect(goldRes.saved, isTrue);
      final holdings = await DBService.instance.getGoldHoldings();
      expect(holdings.single.grams, closeTo(2.5, 0.001));

      // 3. Recurring bill rule
      final recRes = await QuickReplyNotificationService.instance
          .processReplyText('bayar wifi 350rb tiap tanggal 10');
      expect(recRes.saved, isTrue);
      final rules = await DBService.instance.getRecurringRules();
      expect(rules.length, 1);
      expect(rules.first.amount, 350000);
      expect(rules.first.frequency, 'monthly');
      expect(rules.first.nextDueDate.day, 10);

      // 4. Goal deposit
      final goalRes = await QuickReplyNotificationService.instance
          .processReplyText('nabung target Umroh 500rb');
      expect(goalRes.saved, isTrue);
      final goal = await DBService.instance.getGoal('g_umroh');
      expect(goal?.currentAmount, 1500000);

      // 5. Split bill
      final splitRes = await QuickReplyNotificationService.instance
          .processReplyText('makan bareng 240rb bagi 4');
      expect(splitRes.saved, isTrue);
      expect(splitRes.replyText, contains('60.000'));
    },
  );

  test('quick add Undo gives the money back to the account', () async {
    await DBService.instance.insertAccount(
      Account(
        id: 'kas',
        name: 'Kas',
        type: 'cash',
        balance: 100000,
        openingBalance: 100000,
        createdAt: DateTime.now(),
      ),
    );
    final res = await QuickReplyNotificationService.instance.processReplyText(
      'kopi 18rb',
    );
    expect(res.saved, isTrue);
    expect(res.savedIds, hasLength(1));
    expect((await DBService.instance.getAccount('kas'))!.balance, 82000);

    final messageIds =
        QuickReplyNotificationService.instance.lastTurnMessageIds;
    expect(messageIds.length, 2); // the typed line and the reply card
    await DBService.instance.deleteTransactionsSoft(res.savedIds);
    for (final id in messageIds) {
      await DBService.instance.deleteMessage(id);
    }

    expect((await DBService.instance.getAccount('kas'))!.balance, 100000);
    expect(await DBService.instance.getMessages(), isEmpty);
  });

  test(
    'OCRService parses QRIS transfer screenshot lines and ShareImportService delivers payloads once',
    () async {
      final receipt = await OCRService.instance.parseReceiptLines([
        'Pembayaran Berhasil',
        'QRIS',
        'Penerima',
        'Kopi Kenangan',
        'Total Bayar',
        'Rp 28.000',
        '29/11/2026',
      ], '/tmp/qris_test.jpg');
      expect(receipt.merchantName, 'Kopi Kenangan');
      expect(receipt.totalAmount, 28000);
      expect(receipt.date, '29/11/2026');

      ShareImportService.instance.injectForTest(
        const SharedPayload(
          kind: SharedPayloadKind.image,
          value: '/tmp/qris_test.jpg',
        ),
      );
      final firstTake = ShareImportService.instance.takePending();
      expect(firstTake?.kind, SharedPayloadKind.image);
      expect(firstTake?.value, '/tmp/qris_test.jpg');
      expect(ShareImportService.instance.takePending(), isNull);
    },
  );
}
