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
    tempDir = await Directory.systemTemp.createTemp('coinvlo_inst_csv_');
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

  test(
    'PayLater/Cicilan plan creation, Cashflow integration, Q&A, and monthly payment',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_bca',
          name: 'BCA',
          type: 'bank',
          balance: 3000000,
          openingBalance: 3000000,
          createdAt: now,
        ),
      );

      final createIntent = await ParserService.instance.parseIntent(
        'spaylater hp 600rb x 6 bln pakai BCA',
      );
      expect(createIntent['intent'], 'installment_create');
      expect(createIntent['provider'], 'SPayLater');
      expect(createIntent['monthlyAmount'], 600000);
      expect(createIntent['totalMonths'], 6);

      final createRes = await ChatCommandService.executeCommand(
        createIntent,
        messageId: 'msg_inst_1',
      );
      expect(createRes.handled, isTrue);

      final active = await DBService.instance.getActiveInstallments();
      expect(active.length, 1);
      expect(active.first.remainingTotal, 3600000);

      // Cashflow snapshot accounts for the monthly installment burden
      final snap = await CashflowService.instance.loadSnapshot();
      expect(snap.activeInstallmentMonthlyTotal, 600000);
      expect(snap.totalInstallmentDebt, 3600000);

      // Query active installments via Chat
      final qIntent = await ParserService.instance.parseIntent('cek cicilan');
      expect(qIntent['intent'], 'query');
      expect(qIntent['queryType'], 'installment');
      final qAns = await ChatQaService.answerQuery(qIntent);
      expect(qAns.text, contains('600.000'));

      // Pay 1 month via Chat
      final payIntent = await ParserService.instance.parseIntent(
        'bayar cicilan hp',
      );
      expect(payIntent['intent'], 'installment_pay');
      final payRes = await ChatCommandService.executeCommand(
        payIntent,
        messageId: 'msg_inst_2',
      );
      expect(payRes.handled, isTrue);

      final updatedPlans = await DBService.instance.getActiveInstallments();
      expect(updatedPlans.first.paidMonths, 1);
      expect(updatedPlans.first.remainingMonths, 5);
      expect(
        (await DBService.instance.getAccount('acc_bca'))?.balance,
        2400000,
      );
    },
  );

  test(
    'StatementImportService parses bank CSV headers, skips duplicates, and imports net rows',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_bank',
          name: 'Bank Mandiri',
          type: 'bank',
          balance: 1000000,
          openingBalance: 1000000,
          createdAt: now,
        ),
      );
      // Pre-existing coffee transaction on Dec 10, 2026
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'existing_1',
          amount: 25000,
          currency: 'IDR',
          category: 'Makanan',
          description: 'Kopi',
          date: DateTime(2026, 12, 10),
          createdAt: now,
          isIncome: false,
          type: 'expense',
          accountId: 'acc_bank',
        ),
      );

      const bcaStyleCsv = '''
No. Rekening : 1234567890
Periode : 01/12/2026 - 11/12/2026
Tanggal,Keterangan,Jumlah,Tipe
10/12/2026,QRIS KOPI KENANGAN,25000,DB
11/12/2026,QRIS GRABFOOD SIANG,45000,DB
11/12/2026,TRANSFER MASUK GAJI,500000,CR
''';

      final summary = await StatementImportService.instance
          .parseAndDeduplicateCsv(bcaStyleCsv);
      expect(summary.rows.length, 3);
      expect(summary.duplicateCount, 1);
      expect(summary.newCount, 2);
      expect(summary.rows[0].isDuplicate, isTrue);
      expect(summary.rows[0].selected, isFalse);
      expect(summary.rows[1].isIncome, isFalse);
      expect(summary.rows[2].isIncome, isTrue);

      final imported = await StatementImportService.instance.commitRows(
        summary.rows,
        accountId: 'acc_bank',
      );
      expect(imported, 2);
      // 1,000,000 - 45,000 + 500,000 = 1,455,000
      expect(
        (await DBService.instance.getAccount('acc_bank'))?.balance,
        1455000,
      );
    },
  );

  testWidgets(
    'InstallmentsBanner & 15s Aha Onboarding save payday and opening cash',
    (tester) async {
      await tester.runAsync(() async {
        await DBService.instance.insertAccount(
          Account(
            id: 'default_cash',
            name: 'Kas',
            type: 'cash',
            balance: 0,
            createdAt: DateTime.now(),
          ),
        );
      });

      String? resultAction;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  InstallmentsBanner(
                    plans: [
                      InstallmentPlan(
                        id: 'i1',
                        title: 'Laptop',
                        monthlyAmount: 800000,
                        totalMonths: 6,
                        paidMonths: 2,
                        startDate: DateTime(2026, 10, 1),
                        nextDueDate: DateTime(2026, 12, 15),
                        createdAt: DateTime(2026, 10, 1),
                      ),
                    ],
                  ),
                  ElevatedButton(
                    onPressed: () async {
                      resultAction = await OnboardingService.showOnboardingFlow(
                        ctx,
                      );
                    },
                    child: const Text('Start Onboarding'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Cicilan & PayLater'), findsOneWidget);
      await tester.tap(find.text('Start Onboarding'));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tgl 25'));
      await tester.enterText(find.byType(TextField), '2500000');
      await tester.tap(find.text('Mulai di Chat →'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }

      expect(resultAction, 'chat');
      expect(CashflowService.instance.paydayDay.value, 25);
      final cashAcc = await tester.runAsync(
        () => DBService.instance.getAccount('default_cash'),
      );
      expect(cashAcc?.balance, 2500000);
    },
  );
}
