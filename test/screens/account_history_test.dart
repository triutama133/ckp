import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/services/account_history.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

class _FakePaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String dir;
  _FakePaths(this.dir);
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

Account acct(String id, String name) =>
    Account(id: id, name: name, type: 'bank', createdAt: DateTime(2026));

TransactionModel tx(
  String id,
  String description, {
  String? accountId,
  String? goalId,
  double amount = 10000,
  bool income = false,
}) => TransactionModel(
  id: id,
  amount: amount,
  currency: 'IDR',
  category: 'Umum',
  description: description,
  date: DateTime.now(),
  createdAt: DateTime.now(),
  isIncome: income,
  type: income ? 'income' : 'expense',
  accountId: accountId,
  goalId: goalId,
);

void main() {
  sqfliteFfiInit();

  group('txBelongsToAccount', () {
    test('a normal account only owns its own entries', () {
      final bri = acct('bri', 'BRI');
      expect(txBelongsToAccount(tx('1', 'a', accountId: 'bri'), bri), isTrue);
      expect(txBelongsToAccount(tx('2', 'b', accountId: 'bca'), bri), isFalse);
      expect(txBelongsToAccount(tx('3', 'c'), bri), isFalse);
    });

    test('the virtual account owns entries without an account', () {
      final virtual = acct(DBService.virtualUnassignedAccountId, 'Belum');
      expect(txBelongsToAccount(tx('1', 'a'), virtual), isTrue);
      expect(txBelongsToAccount(tx('2', 'b', accountId: ''), virtual), isTrue);
      expect(
        txBelongsToAccount(tx('3', 'c', accountId: 'bri'), virtual),
        isFalse,
      );
    });

    test('a savings envelope owns its goal entries', () {
      final saving = acct('saving_g1', 'Tabungan: Haji');
      expect(txBelongsToAccount(tx('1', 'a', goalId: 'g1'), saving), isTrue);
      expect(txBelongsToAccount(tx('2', 'b', goalId: 'g2'), saving), isFalse);
    });
  });

  testWidgets('opening an account shows only its entries', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // Supabase listens for deep links; the test has no such plugin.
    for (final name in [
      'com.llfbandit.app_links/messages',
      'com.llfbandit.app_links/events',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
    await tester.runAsync(() async {
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'test-anon-key',
        authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
      );
      await initializeDateFormatting('id_ID');
      await initializeDateFormatting('en_US');
      final tmp = await Directory.systemTemp.createTemp('ckp_acct_hist_');
      PathProviderPlatform.instance = _FakePaths(tmp.path);
      databaseFactory = databaseFactoryFfi;
      final bri = acct('bri', 'BRI');
      await DBService.instance.insertAccount(bri);
      await DBService.instance.insertAccount(acct('bca', 'BCA'));
      await DBService.instance.insertTransaction(
        tx('t1', 'kopi di BRI', accountId: 'bri'),
      );
      await DBService.instance.insertTransaction(
        tx('t2', 'bensin di BCA', accountId: 'bca'),
      );
      await DBService.instance.insertTransaction(
        tx('t3', 'bonus ke BRI', accountId: 'bri', income: true),
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: TransactionHistoryScreen(
          account: acct('bri', 'BRI'),
          initialPocket: 'personal',
        ),
      ),
    );
    // Let the database queries finish, then draw the result.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    expect(
      find.text('BRI'),
      findsWidgets,
      reason: 'the title names the account',
    );
    expect(find.textContaining('kopi di BRI'), findsOneWidget);
    expect(find.textContaining('bonus ke BRI'), findsOneWidget);
    expect(find.textContaining('bensin di BCA'), findsNothing);
  });

  testWidgets('an entry can be moved to another account from History', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: TransactionHistoryScreen(initialPocket: 'personal'),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    await tester.tap(find.textContaining('bensin di BCA'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    final accountField = find.descendant(
      of: find.byType(SearchableDropdown<String>),
      matching: find.textContaining('Akun'),
    );
    expect(accountField, findsOneWidget);
    await tester.tap(accountField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('BRI').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    final moved = await tester.runAsync(
      () => DBService.instance.getTransactionById('t2'),
    );
    expect(moved?.accountId, 'bri');
  });
}
