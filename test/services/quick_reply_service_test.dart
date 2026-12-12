import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';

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
  late Directory tmpDir;
  late Database db;
  late QuickReplyNotificationService svc;
  final shown = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            shown.add(call.method);
            return call.method == 'initialize' ||
                    call.method.startsWith('request')
                ? true
                : null;
          },
        );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_quick_reply_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    db = await DBService.instance.database;
    svc = QuickReplyNotificationService.instance;
  });

  const settings = {'app_language': 'id', 'app_currency': 'IDR'};

  setUp(() async {
    SharedPreferences.setMockInitialValues({...settings});
    shown.clear();
    for (final t in ['transactions', 'messages', 'accounts', 'goals']) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  Future<List<TransactionModel>> saved() =>
      DBService.instance.getRecentTransactions(20);

  group('answering from the notification', () {
    test('an empty reply is refused', () async {
      final r = await svc.processReplyText('   ');
      expect(r.replyText, 'Pesan kosong.');
      expect(r.saved, isFalse);
      expect(await saved(), isEmpty);
    });

    test(
      'an expense is saved and answered with this month\'s totals',
      () async {
        final r = await svc.processReplyText('makan siang 25rb');
        expect(r.saved, isTrue);
        expect(r.savedCount, 1);
        expect(r.replyText, contains('✓ Tercatat: Pengeluaran Rp 25.000'));
        expect(r.replyText, contains('Bulan ini · keluar Rp 25.000'));
        final txs = await saved();
        expect(txs.single.amount, 25000);
        // The typed line and the reply are kept so the Chat screen shows them.
        expect(svc.lastTurnMessageIds, hasLength(2));
        expect(await db.query('messages'), hasLength(2));
      },
    );

    test('an income is saved as income', () async {
      final r = await svc.processReplyText('gaji 5jt');
      expect(r.replyText, contains('Pemasukan Rp 5.000.000'));
      expect((await saved()).single.isIncome, isTrue);
    });

    test('several items in one line are all saved', () async {
      final r = await svc.processReplyText('makan 20rb, bensin 30rb');
      expect(r.savedCount, 2);
      expect(r.replyText, startsWith('✓ Tercatat 2 transaksi'));
      expect(await saved(), hasLength(2));
    });

    test('text without an amount gets a hint and saves nothing', () async {
      final r = await svc.processReplyText('halo apa kabar');
      expect(r.saved, isFalse);
      expect(r.replyText, startsWith('Nominal belum terbaca'));
      expect(await saved(), isEmpty);
    });

    test('a deletion is never done from the notification', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('hapus transaksi terakhir');
      expect(r.replyText, contains('konfirmasi penghapusan'));
      expect(await saved(), hasLength(1));
    });

    test('a question about spending is answered', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText(
        'berapa pengeluaran makan bulan ini',
      );
      expect(r.saved, isFalse);
      expect(r.replyText, contains('25.000'));
    });

    test('a monthly summary adds up income and expense', () async {
      await svc.processReplyText('gaji 5jt');
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('ringkasan bulan ini');
      expect(r.replyText, contains('masuk Rp 5.000.000'));
      expect(r.replyText, contains('keluar Rp 25.000'));
      expect(r.replyText, contains('saldo Rp 4.975.000'));
    });

    test('a PDF report is made and announced', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('buat laporan pdf bulan ini');
      expect(r.replyText, contains('Laporan PDF'));
      expect(r.replyText, contains('1 transaksi'));
    });
  });

  group('correcting the last entry', () {
    test('with nothing recorded there is nothing to change', () async {
      final r = await svc.processReplyText('ubah jadi 40rb');
      expect(r.replyText, 'Belum ada transaksi terbaru untuk diubah.');
    });

    test('the amount can be changed', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('ubah jadi 40rb');
      expect(r.replyText, contains('diubah menjadi Rp 40.000'));
      expect((await saved()).single.amount, 40000);
    });

    test('the category can be changed', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('ganti kategori ke Transport');
      expect(r.replyText, contains('Kategori diubah'));
      expect((await saved()).single.category, isNot('Food'));
    });

    test('the date can be moved to yesterday', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('kemarin');
      expect(r.replyText, contains('Tanggal diubah'));
      final tx = (await saved()).single;
      expect(tx.date.day, isNot(DateTime.now().day));
    });

    test('"ulang" records the same entry again', () async {
      await svc.processReplyText('makan siang 25rb');
      final r = await svc.processReplyText('ulang');
      expect(r.replyText, contains('Dicatat lagi'));
      expect(await saved(), hasLength(2));
    });

    test('the account can be switched; an unknown one is explained', () async {
      await DBService.instance.insertAccount(
        Account(
          id: 'bca',
          name: 'BCA',
          type: 'bank',
          balance: 0,
          openingBalance: 0,
          createdAt: DateTime(2026),
        ),
      );
      await svc.processReplyText('makan siang 25rb');
      var r = await svc.processReplyText('pakai bca');
      expect(r.replyText, contains('Akun diubah ke BCA'));
      expect((await saved()).single.accountId, 'bca');

      r = await svc.processReplyText('pakai dompet ajaib');
      expect(r.replyText, contains('tidak ditemukan'));
    });
  });

  group('the notification itself', () {
    test(
      'it is off until switched on, and switching shows or hides it',
      () async {
        expect(await svc.isEnabled(), isFalse);
        await svc.setEnabled(true);
        expect(await svc.isEnabled(), isTrue);
        expect(shown, contains('show'));
        shown.clear();
        await svc.setEnabled(false);
        expect(await svc.isEnabled(), isFalse);
        expect(shown, contains('cancel'));
      },
    );

    test('it is re-shown only when enabled', () async {
      await svc.syncNotificationVisibilityIfEnabled();
      expect(shown.where((m) => m == 'show'), isEmpty);
      SharedPreferences.setMockInitialValues({
        ...settings,
        QuickReplyNotificationService.prefEnabledKey: true,
      });
      await svc.syncNotificationVisibilityIfEnabled();
      expect(shown, contains('show'));
    });

    test(
      'an inline reply is processed and the result shown on the notification',
      () async {
        await svc.handleNotificationResponse(
          const NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotificationAction,
            actionId: QuickReplyNotificationService.actionId,
            input: 'kopi 15rb',
          ),
        );
        expect((await saved()).single.amount, 15000);
        expect(shown, contains('show'));
      },
    );

    test('an empty inline reply does nothing', () async {
      await svc.handleNotificationResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: QuickReplyNotificationService.actionId,
          input: '  ',
        ),
      );
      expect(await saved(), isEmpty);
    });

    test('an ordinary tap is passed to the app', () async {
      NotificationResponse? got;
      svc.onNonReplyTap = (r) async => got = r;
      await svc.handleNotificationResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'x',
        ),
      );
      expect(got?.payload, 'x');
      svc.onNonReplyTap = null;
    });
  });
}
