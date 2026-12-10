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
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:catatan_keuangan_pintar/widgets/cashflow_card.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_card_codec.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';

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
    tempDir = await Directory.systemTemp.createTemp('coinvlo_pdf_cf_');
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
    'ParserService classifies PDF/CSV reports and named month periods',
    () async {
      final pdfCmd = await ParserService.instance.parseIntent(
        'buat laporan pdf oktober 2026',
      );
      expect(pdfCmd['intent'], 'report');
      expect(pdfCmd['format'], 'pdf');
      final period = pdfCmd['period'] as Map<String, dynamic>;
      expect(period['isPeriod'], isTrue);
      expect(period['start'], DateTime(2026, 10, 1));
      expect((period['end'] as DateTime).month, 10);

      final catPdf = await ParserService.instance.parseIntent(
        'export pdf makanan bulan ini',
      );
      expect(catPdf['intent'], 'report');
      expect(catPdf['format'], 'pdf');
      expect(catPdf['category'], 'makanan');

      final safeQuery = await ParserService.instance.parseIntent(
        'aman jajan berapa hari ini?',
      );
      expect(safeQuery['intent'], 'query');
      expect(safeQuery['queryType'], 'safe_spend');

      final cfQuery = await ParserService.instance.parseIntent(
        'cek proyeksi cashflow bulan ini',
      );
      expect(cfQuery['intent'], 'query');
      expect(cfQuery['queryType'], 'cashflow');
    },
  );

  test(
    'ReportExportService builds PDF & PdfReportCardData round-trips cleanly',
    () async {
      final now = DateTime.now();
      await DBService.instance.insertAccount(
        Account(
          id: 'acc_main',
          name: 'BCA',
          type: 'bank',
          balance: 2500000,
          openingBalance: 2500000,
          createdAt: now,
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_1',
          amount: 45000,
          currency: 'IDR',
          category: 'Makanan',
          description: 'Bakso',
          date: now,
          createdAt: now,
          isIncome: false,
          type: 'expense',
          accountId: 'acc_main',
        ),
      );
      await DBService.instance.insertTransaction(
        TransactionModel(
          id: 'tx_2',
          amount: 5000000,
          currency: 'IDR',
          category: 'Gaji',
          description: 'Gaji bulanan',
          date: now,
          createdAt: now,
          isIncome: true,
          type: 'income',
          accountId: 'acc_main',
        ),
      );

      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
      final res = await ReportExportService.instance.generateReportForPeriod(
        start: start,
        end: end,
        periodLabel: 'bulan ini',
        outputDirOverride: tempDir,
      );

      expect(res.txCount, 2);
      expect(res.income, 5000000);
      expect(res.expense, 45000);
      expect(await res.file.exists(), isTrue);
      final bytes = await res.file.readAsBytes();
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');

      final card = PdfReportCardData(
        title: res.title,
        periodLabel: res.periodLabel,
        spaceLabel: res.spaceLabel,
        filePath: res.file.path,
        format: res.format,
        txCount: res.txCount,
        income: res.income,
        expense: res.expense,
        startIso: res.start.toIso8601String(),
        endIso: res.end.toIso8601String(),
      );
      final encoded = encodeCard(card);
      expect(encoded, isNotNull);
      final decoded = decodeCard(encoded);
      expect(decoded, isA<PdfReportCardData>());
      final pdfCard = decoded as PdfReportCardData;
      expect(pdfCard.filePath, res.file.path);
      expect(pdfCard.txCount, 2);
    },
  );

  test(
    'a first-time user with only an expense gets no "hold spending" warning',
    () {
      final w = CashflowService.windowForDay(1, now: DateTime(2026, 12, 10));
      final snapshot = CashflowService.computeSnapshot(
        window: w,
        now: DateTime(2026, 12, 10),
        accounts: [
          Account(
            id: 'cash',
            name: 'Cash',
            type: 'cash',
            balance: -20,
            createdAt: DateTime(2026, 12, 1),
          ),
        ],
        budgets: const [],
        cycleTxs: [
          TransactionModel(
            id: 't1',
            amount: 20,
            currency: 'USD',
            category: 'Food',
            date: DateTime(2026, 12, 9),
            createdAt: DateTime(2026, 12, 9),
            isIncome: false,
            type: 'expense',
          ),
        ],
        recurringRules: const [],
      );
      expect(snapshot.basis, SafeSpendBasis.empty);
    },
  );

  test('CashflowService computes payday windows, safe-to-spend, and alerts', () {
    // 1. Custom payday cycle day 25 on Dec 10 -> Nov 25..Dec 24, next Dec 25 (15 days remaining)
    final w = CashflowService.windowForDay(25, now: DateTime(2026, 12, 10));
    expect(w.start, DateTime(2026, 11, 25));
    expect(w.nextPayday, DateTime(2026, 12, 25));
    expect(w.daysRemaining, 15);
    expect(w.daysElapsed, 16);

    // Month-end clamping in February (non-leap year 2026 -> Feb 28)
    final wFeb = CashflowService.windowForDay(31, now: DateTime(2026, 2, 15));
    expect(wFeb.start, DateTime(2026, 1, 31));
    expect(wFeb.nextPayday, DateTime(2026, 2, 28));

    // 2. Safe-to-spend + bill crunch + running hot detection
    final earlyWindow = CashflowService.windowForDay(
      1,
      now: DateTime(
        2026,
        12,
        5,
      ), // day 5 of 31 (~16% elapsed, 27 days remaining)
    );
    final snapshot = CashflowService.computeSnapshot(
      window: earlyWindow,
      now: DateTime(2026, 12, 5),
      accounts: [
        Account(
          id: 'a1',
          name: 'BCA',
          type: 'bank',
          balance: 400000,
          createdAt: DateTime(2026, 12, 1),
        ),
      ],
      budgets: [
        Budget(
          id: 'b1',
          category: 'Makanan',
          limitAmount: 1000000,
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        ),
      ],
      cycleTxs: [
        TransactionModel(
          id: 't1',
          amount: 700000, // 70% spent on day 5 -> running hot!
          currency: 'IDR',
          category: 'Makanan',
          date: DateTime(2026, 12, 3),
          createdAt: DateTime(2026, 12, 3),
          isIncome: false,
          type: 'expense',
        ),
      ],
      recurringRules: [
        RecurringRule(
          id: 'r1',
          title: 'Internet Fiber',
          amount: 550000, // > 400000 liquid cash -> bill crunch!
          frequency: 'monthly',
          nextDueDate: DateTime(2026, 12, 10),
          isActive: true,
          createdAt: DateTime(2026, 11, 1),
          updatedAt: DateTime(2026, 11, 1),
        ),
      ],
    );

    expect(snapshot.hasBillCrunch, isTrue);
    expect(snapshot.billShortfall, 150000);
    expect(snapshot.pacingAlerts.length, 1);
    expect(snapshot.pacingAlerts.first.level, PacingLevel.runningHot);
    expect(snapshot.dailySafeToSpend, 0);
  });

  testWidgets(
    'SafeToSpendCard, ProactiveCashflowCard, and PdfReportCard render cleanly',
    (tester) async {
      final w = CashflowService.windowForDay(25, now: DateTime(2026, 12, 10));
      final snap = CashflowService.computeSnapshot(
        window: w,
        now: DateTime(2026, 12, 10),
        accounts: [
          Account(
            id: 'a1',
            name: 'BCA',
            type: 'bank',
            balance: 3000000,
            createdAt: DateTime(2026, 11, 1),
          ),
        ],
        budgets: const [],
        cycleTxs: const [],
        recurringRules: [
          RecurringRule(
            id: 'r1',
            title: 'Listrik',
            amount: 300000,
            frequency: 'monthly',
            nextDueDate: DateTime(2026, 12, 14),
            isActive: true,
            createdAt: DateTime(2026, 11, 1),
            updatedAt: DateTime(2026, 11, 1),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  SafeToSpendCard(snapshot: snap, onChangePayday: (_) {}),
                  ProactiveCashflowCard(snapshot: snap),
                  ChatCardView(
                    PdfReportCardData(
                      title: 'Laporan CoinVlo',
                      periodLabel: 'bulan ini',
                      spaceLabel: 'Pribadi',
                      filePath: '${tempDir.path}/dummy.pdf',
                      txCount: 4,
                      income: 5000000,
                      expense: 1200000,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Aman jajan hari ini'), findsOneWidget);
      expect(find.text('Radar cashflow ke depan'), findsOneWidget);
      expect(find.text('Bagikan / Simpan PDF'), findsOneWidget);
    },
  );
}
