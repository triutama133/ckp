import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/notification_tx_parser.dart';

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
    tmpDir = await Directory.systemTemp.createTemp('ckp_notif_tx_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ChatMemoryStore.instance.resetForTest();
    await LocaleService.instance.set(AppLanguage.id);
    await CurrencyService.instance.setCurrency('IDR');
    for (final table in ['detected_transactions', 'transactions', 'accounts']) {
      await db.delete(table);
    }
    await DetectedTransactionService.instance.refreshPending();
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  test(
    'parseBankNotification extracts valid transactions and rejects OTPs and promos',
    () {
      // 1. GoPay QRIS outgoing payment
      final qris = parseBankNotification(
        packageName: 'com.gojek.app',
        appName: 'Gojek',
        title: 'Pembayaran QRIS berhasil',
        body: 'Kamu bayar Rp 28.000 di Kopi Kenangan via GoPay',
      );
      expect(qris, isNotNull);
      expect(qris!.amount, 28000);
      expect(qris.isIncome, isFalse);
      expect(qris.merchant, 'Kopi Kenangan');
      expect(qris.sourceApp, 'GoPay');

      // 2. BCA outgoing transfer
      final bca = parseBankNotification(
        packageName: 'com.bca',
        appName: 'BCA',
        title: 'Transfer berhasil',
        body: 'Transfer ke Budi Santoso sebesar Rp 250.000 berhasil',
      );
      expect(bca, isNotNull);
      expect(bca!.amount, 250000);
      expect(bca.isIncome, isFalse);
      expect(bca.merchant, 'Budi Santoso');
      expect(bca.sourceApp, 'BCA');

      // 3. Incoming salary/transfer credit
      final incoming = parseBankNotification(
        packageName: 'id.bmri.livin',
        appName: 'Livin',
        title: 'Saldo masuk',
        body: 'Transfer masuk diterima Rp 1.500.000 dari PT Karya',
      );
      expect(incoming, isNotNull);
      expect(incoming!.amount, 1500000);
      expect(incoming.isIncome, isTrue);
      expect(incoming.sourceApp, 'Livin Mandiri');

      // 4. Reject OTP security alerts
      final otp = parseBankNotification(
        packageName: 'com.bca',
        appName: 'BCA',
        title: 'Kode OTP BCA',
        body: 'Kode verifikasi Anda Rp 482910. JANGAN BAGIKAN ke siapapun.',
      );
      expect(otp, isNull);

      // 5. Reject promo/discount spam mentioning money
      final promo = parseBankNotification(
        packageName: 'id.dana',
        appName: 'DANA',
        title: 'Promo Akhir Pekan!',
        body: 'Pembayaran pakai DANA diskon cashback hingga Rp 50.000!',
      );
      expect(promo, isNull);
    },
  );

  test(
    'DetectedTransactionService ingests, deduplicates, accepts, and dismisses suggestions',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_gopay',
          name: 'GoPay',
          type: 'ewallet',
          balance: 200000,
          openingBalance: 200000,
          createdAt: now,
        ),
      );

      final first = await DetectedTransactionService.instance
          .ingestRawNotification({
            'package': 'com.gojek.app',
            'appName': 'Gojek',
            'title': 'Pembayaran QRIS berhasil',
            'body': 'Bayar Rp 35.000 di Warteg Jaya',
            'timestamp': now.millisecondsSinceEpoch,
          }, notify: false);
      expect(first, isNotNull);
      expect(first!.suggestedAccountId, 'acc_gopay');
      expect(DetectedTransactionService.instance.pending.value.length, 1);

      // Duplicate notification with same amount inside 3-minute window is skipped.
      final dup = await DetectedTransactionService.instance
          .ingestRawNotification({
            'package': 'com.gojek.app',
            'appName': 'Gojek',
            'title': 'Pembayaran QRIS berhasil',
            'body': 'Bayar Rp 35.000 di Warteg Jaya',
            'timestamp': now
                .add(const Duration(seconds: 20))
                .millisecondsSinceEpoch,
          }, notify: false);
      expect(dup, isNull);

      // Accept writes transaction, updates account balance, and removes from pending.
      final ok = await DetectedTransactionService.instance.acceptSuggestion(
        first.id,
      );
      expect(ok, isTrue);
      expect(DetectedTransactionService.instance.pending.value, isEmpty);

      final gopay = await DBService.instance.getAccount('acc_gopay');
      expect(gopay?.balance, 165000);

      // Dismiss marks row dismissed without creating a transaction.
      final second = await DetectedTransactionService.instance
          .ingestRawNotification({
            'package': 'id.dana',
            'appName': 'DANA',
            'title': 'Pembayaran berhasil',
            'body': 'Pembayaran Rp 12.000 di Parkir',
            'timestamp': now
                .add(const Duration(minutes: 5))
                .millisecondsSinceEpoch,
          }, notify: false);
      expect(second, isNotNull);
      await DetectedTransactionService.instance.dismissSuggestion(second!.id);
      expect(DetectedTransactionService.instance.pending.value, isEmpty);
      final txs = await DBService.instance.getRecentTransactions(10);
      expect(txs.length, 1);
    },
  );

  test(
    'Auto-pairs opposite bank debit and e-wallet top-up into single transfer',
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
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_ovo',
          name: 'OVO',
          type: 'ewallet',
          balance: 50000,
          openingBalance: 50000,
          createdAt: now,
        ),
      );

      final outLeg = await DetectedTransactionService.instance
          .ingestRawNotification({
            'package': 'com.bca',
            'appName': 'BCA',
            'title': 'Transfer berhasil',
            'body': 'Transfer ke OVO top up sebesar Rp 200.000 berhasil',
            'timestamp': now.millisecondsSinceEpoch,
          }, notify: false);
      expect(outLeg, isNotNull);
      expect(outLeg!.type, 'expense');
      expect(outLeg.suggestedAccountId, 'acc_bca');

      final paired = await DetectedTransactionService.instance
          .ingestRawNotification({
            'package': 'ovo.id',
            'appName': 'OVO',
            'title': 'Top up diterima',
            'body': 'Saldo masuk top up Rp 200.000 dari BCA berhasil',
            'timestamp': now
                .add(const Duration(seconds: 15))
                .millisecondsSinceEpoch,
          }, notify: false);
      expect(paired, isNotNull);
      expect(paired!.id, outLeg.id);
      expect(paired.type, 'transfer');
      expect(paired.sourceApp, 'BCA → OVO');
      expect(paired.suggestedAccountId, 'acc_bca');
      expect(paired.pairAccountId, 'acc_ovo');
      expect(DetectedTransactionService.instance.pending.value.length, 1);

      final ok = await DetectedTransactionService.instance.acceptSuggestion(
        paired.id,
      );
      expect(ok, isTrue);
      expect(DetectedTransactionService.instance.pending.value, isEmpty);

      final bcaAfter = await DBService.instance.getAccount('acc_bca');
      final ovoAfter = await DBService.instance.getAccount('acc_ovo');
      expect(bcaAfter?.balance, 800000);
      expect(ovoAfter?.balance, 250000);
    },
  );

  test(
    'saving or dismissing a suggestion erases the original notification text',
    () async {
      final item = await DetectedTransactionService.instance
          .ingestRawNotification({
            'id': 'ntx_privacy_1',
            'package': 'com.bca',
            'appName': 'BCA',
            'title': 'Transfer berhasil',
            'body':
                'Transfer ke Siti rek 1234567890 sebesar Rp 77.000 berhasil',
            'timestamp': DateTime.now().millisecondsSinceEpoch,
          }, notify: false);
      expect(item, isNotNull);
      final before = await DBService.instance.getDetectedTransactionById(
        item!.id,
      );
      expect(before!.rawBody, contains('1234567890'));

      await DetectedTransactionService.instance.dismissSuggestion(item.id);
      final after = await DBService.instance.getDetectedTransactionById(
        item.id,
      );
      expect(after!.status, 'dismissed');
      expect(after.rawBody, isEmpty);
      expect(after.rawTitle, isEmpty);
    },
  );

  test(
    'old suggestions are pruned: stale pending dismissed, old resolved deleted',
    () async {
      final database = await DBService.instance.database;
      final now = DateTime.now();
      Future<void> put(
        String id,
        String status,
        DateTime at, {
        DateTime? resolved,
      }) => database.insert('detected_transactions', {
        'id': id,
        'sourcePackage': 'com.bca',
        'sourceApp': 'BCA',
        'rawTitle': 't',
        'rawBody': 'b',
        'amount': 1000.0,
        'currency': 'IDR',
        'isIncome': 0,
        'type': 'expense',
        'status': status,
        'detectedAt': at.millisecondsSinceEpoch,
        'resolvedAt': resolved?.millisecondsSinceEpoch,
      });
      await put(
        'old_pending',
        'pending',
        now.subtract(const Duration(days: 9)),
      );
      await put(
        'fresh_pending',
        'pending',
        now.subtract(const Duration(days: 1)),
      );
      await put(
        'old_saved',
        'saved',
        now.subtract(const Duration(days: 50)),
        resolved: now.subtract(const Duration(days: 45)),
      );

      await DBService.instance.pruneDetectedTransactions();

      expect(
        (await DBService.instance.getDetectedTransactionById(
          'old_pending',
        ))!.status,
        'dismissed',
      );
      expect(
        (await DBService.instance.getDetectedTransactionById(
          'fresh_pending',
        ))!.status,
        'pending',
      );
      expect(
        await DBService.instance.getDetectedTransactionById('old_saved'),
        isNull,
      );
    },
  );
}
