import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/notification_service.dart';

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
  late DBService d;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
    tmpDir = await Directory.systemTemp.createTemp('ckp_insights_');
    PathProviderPlatform.instance = _FakePaths(tmpDir.path);
    databaseFactory = databaseFactoryFfi;
    d = DBService.instance;
    db = await d.database;
  });

  setUp(() async {
    for (final t in ['transactions', 'goals', 'budgets']) {
      await db.delete(t);
    }
  });

  tearDownAll(() async {
    await db.close();
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  Future<void> add(String id, double amount, {required bool income}) =>
      d.insertTransaction(
        TransactionModel(
          id: id,
          amount: amount,
          currency: 'IDR',
          category: 'Umum',
          description: id,
          date: DateTime.now(),
          createdAt: DateTime.now(),
          isIncome: income,
          type: income ? 'income' : 'expense',
        ),
      );

  final svc = SmartNotificationService.instance;

  group('spending pattern', () {
    test('spending nearly all income is a high spender', () async {
      await add('i', 10000000, income: true);
      await add('e', 9500000, income: false);
      final p = await svc.analyzeSpendingPattern();
      expect(p.pattern, 'high_spender');
      expect(p.monthlyExpense, 9500000);
      expect(p.avgDailyExpense, closeTo(9500000 / 30, 0.01));
    });

    test('keeping over 30% is a saver', () async {
      await add('i', 10000000, income: true);
      await add('e', 5000000, income: false);
      final p = await svc.analyzeSpendingPattern();
      expect(p.pattern, 'saver');
      expect(p.savingRate, closeTo(50, 0.01));
    });

    test('keeping 10-30% is balanced', () async {
      await add('i', 10000000, income: true);
      await add('e', 7500000, income: false);
      expect((await svc.analyzeSpendingPattern()).pattern, 'balanced');
    });

    test('no income at all is not a saver', () async {
      final p = await svc.analyzeSpendingPattern();
      expect(p.savingRate, 0);
      expect(p.analysis, isNotEmpty);
    });

    test('every pattern has advice text', () {
      for (final name in ['high_spender', 'saver', 'balanced', 'other']) {
        final p = SpendingPattern(
          pattern: name,
          avgDailyExpense: 0,
          savingRate: 0,
          monthlyExpense: 0,
          monthlyIncome: 0,
        );
        expect(p.analysis, isNotEmpty);
      }
    });
  });

  group('insights', () {
    test('spending over 80% of income warns', () async {
      await add('i', 10000000, income: true);
      await add('e', 9000000, income: false);
      final list = await svc.generateInsights();
      expect(
        list.any(
          (x) =>
              x.type == InsightType.warning &&
              x.priority == InsightPriority.high,
        ),
        isTrue,
      );
    });

    test('a comfortable surplus is praised, not warned about', () async {
      await add('i', 10000000, income: true);
      await add('e', 2000000, income: false);
      final list = await svc.generateInsights();
      expect(list.any((x) => x.type == InsightType.positive), isTrue);
      expect(list.any((x) => x.type == InsightType.warning), isFalse);
    });

    test('a goal at 95% gets a high priority nudge tied to it', () async {
      await d.insertGoal(
        Goal(
          id: 'g1',
          name: 'Motor',
          targetAmount: 1000000,
          currentAmount: 950000,
          createdAt: DateTime(2026),
        ),
      );
      final list = await svc.generateInsights();
      final nudge = list.where((x) => x.goalId == 'g1');
      expect(nudge, isNotEmpty);
      expect(nudge.first.priority, InsightPriority.high);
    });

    test(
      'a slow goal with a near deadline asks for a monthly amount',
      () async {
        await d.insertGoal(
          Goal(
            id: 'g2',
            name: 'Liburan',
            targetAmount: 3000000,
            currentAmount: 100000,
            targetDate: DateTime.now().add(const Duration(days: 60)),
            createdAt: DateTime(2026),
          ),
        );
        final list = await svc.generateInsights();
        final info = list.where(
          (x) => x.goalId == 'g2' && x.type == InsightType.info,
        );
        expect(info, hasLength(1));
        // 60 days away, shown as 59 once part of today has passed.
        expect(info.single.message, matches(RegExp(r'\b(59|60)\b')));
      },
    );

    test('an empty install produces no false alarms', () async {
      final list = await svc.generateInsights();
      expect(list.any((x) => x.type == InsightType.warning), isFalse);
    });

    test('insights carry an icon and colour for each type', () {
      for (final t in InsightType.values) {
        final i = SmartInsight(
          type: t,
          title: 't',
          message: 'm',
          priority: InsightPriority.low,
        );
        expect(i.icon, isNotNull);
        expect(i.color, isNotNull);
      }
    });
  });
}
