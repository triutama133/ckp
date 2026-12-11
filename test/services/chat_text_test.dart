import 'package:catatan_keuangan_pintar/services/chat_text.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.en);
  });

  tearDown(() async => LocaleService.instance.set(AppLanguage.id));

  test('isSameDay compares the calendar day only', () {
    expect(
      isSameDay(DateTime(2026, 5, 1, 0, 1), DateTime(2026, 5, 1, 23, 59)),
      isTrue,
    );
    expect(isSameDay(DateTime(2026, 5, 1), DateTime(2026, 5, 2)), isFalse);
    expect(isSameDay(DateTime(2026, 5, 1), DateTime(2027, 5, 1)), isFalse);
  });

  test('date separators say Today and Yesterday', () {
    final now = DateTime.now();
    expect(formatDateSeparator(now), 'Today');
    expect(
      formatDateSeparator(now.subtract(const Duration(days: 1))),
      'Yesterday',
    );
    expect(formatDateSeparator(DateTime(2020, 3, 4)), contains('2020'));
  });

  test('typeLabelOf names the kind of entry', () {
    expect(
      typeLabelOf(ParsedTransaction(amount: 1, type: 'saving')),
      'Savings',
    );
    expect(
      typeLabelOf(ParsedTransaction(amount: 1, type: 'investment')),
      'Investment',
    );
    expect(
      typeLabelOf(ParsedTransaction(amount: 1, isIncome: true, type: 'income')),
      'Income',
    );
    expect(typeLabelOf(ParsedTransaction(amount: 1)), 'Expense');
  });

  test('savedLine shows the category and only a date that is not today', () {
    final today = savedLine(
      ParsedTransaction(amount: 25000, category: 'Food', date: DateTime.now()),
    );
    expect(today, startsWith('✓ Saved: Expense'));
    expect(today, contains('Food'));
    expect(today, isNot(contains('·  ·')));

    final old = savedLine(
      ParsedTransaction(amount: 25000, date: DateTime(2020, 3, 4)),
    );
    expect(old, contains('4 Mar'));
  });

  test('batchSummary lists every item and asks to save all', () {
    final text = batchSummary([
      ParsedTransaction(amount: 10000, category: 'Food'),
      ParsedTransaction(amount: 20000, isIncome: true, type: 'income'),
    ]);
    expect(text, contains('2 transactions'));
    expect(text, contains('1. Expense'));
    expect(text, contains('2. Income'));
    expect(text, contains('Save all?'));
  });

  group('parseFollowUpDateToken', () {
    test('words', () {
      final now = DateTime.now();
      expect(parseFollowUpDateToken('today')!.day, now.day);
      expect(
        parseFollowUpDateToken(' Kemarin ')!.day,
        now.subtract(const Duration(days: 1)).day,
      );
      expect(
        parseFollowUpDateToken('lusa')!.day,
        now.subtract(const Duration(days: 2)).day,
      );
    });

    test('day/month with optional year', () {
      expect(
        parseFollowUpDateToken('5/3/2024'),
        DateTime(2024, 3, 5, DateTime.now().hour, DateTime.now().minute),
      );
      expect(parseFollowUpDateToken('5-3-24')!.year, 2024);
      expect(parseFollowUpDateToken('5/3')!.year, DateTime.now().year);
    });

    test('rejects nonsense', () {
      expect(parseFollowUpDateToken('32/1'), isNull);
      expect(parseFollowUpDateToken('1/13'), isNull);
      expect(parseFollowUpDateToken('next tuesday'), isNull);
    });
  });
}
