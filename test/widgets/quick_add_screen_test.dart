import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/screens/quick_add_screen.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';

HabitQuickTemplate _habit(String label, String phrase) => HabitQuickTemplate(
  key: label,
  label: label,
  type: 'expense',
  isIncome: false,
  amount: 20000,
  chatPhrase: phrase,
  count: 3,
  isTimeMatch: true,
);

class _Harness {
  final saved = <String>[];
  final undone = <List<String>>[];
  var closed = 0;

  Widget build({
    String? text,
    bool auto = false,
    QuickReplyResult? reply,
    List<HabitQuickTemplate> habits = const [],
    Duration autoClose = const Duration(seconds: 4),
  }) {
    return MaterialApp(
      home: QuickAddScreen(
        initialText: text,
        auto: auto,
        autoCloseAfter: autoClose,
        onClose: () => closed++,
        process: (t) async {
          saved.add(t);
          return reply ??
              const QuickReplyResult(
                replyText: '✓ Tercatat: Pengeluaran Rp 20.000',
                saved: true,
                savedCount: 1,
                savedIds: ['tx1'],
              );
        },
        undo: (ids) async => undone.add(ids),
        loadHabits: () async => habits,
      ),
    );
  }
}

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));
  setUp(() async => LocaleService.instance.set(AppLanguage.id));

  testWidgets('typing a line and pressing send saves it and shows the result', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'kopi 20rb');
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is CoinVloIcon && w.kind == CoinVloIconKind.send,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(h.saved, ['kopi 20rb']);
    expect(find.textContaining('Tercatat'), findsOneWidget);
    expect(find.text('Urungkan'), findsOneWidget);

    // Leave the auto-close timer to run out so no timer is pending.
    await tester.pump(const Duration(seconds: 5));
    expect(h.closed, 1);
  });

  testWidgets('the keyboard action sends too', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'bensin 50rb');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    await tester.pump();
    expect(h.saved, ['bensin 50rb']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a habit button saves its phrase in one tap', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(
      h.build(habits: [_habit('Kopi · 20rb', 'kopi 20rb')]),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Kopi · 20rb'));
    await tester.pump();
    await tester.pump();

    expect(h.saved, ['kopi 20rb']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('opened from a widget habit button it saves without typing', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.build(text: 'kopi 20rb', auto: true));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(h.saved, ['kopi 20rb']);
    expect(find.textContaining('Tercatat'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('undo removes what was saved and then closes', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.build(text: 'kopi 20rb', auto: true));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Urungkan'));
    await tester.pump();
    await tester.pump();

    expect(h.undone, [
      ['tx1'],
    ]);
    expect(find.textContaining('Dibatalkan'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(h.closed, 1);
  });

  testWidgets('an answer to a question stays open until the user closes it', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(
      h.build(reply: const QuickReplyResult(replyText: 'Saldo kamu Rp 1.000')),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'saldo?');
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is CoinVloIcon && w.kind == CoinVloIconKind.send,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Saldo kamu Rp 1.000'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(h.closed, 0);
    // No Undo for something that saved nothing.
    expect(find.text('Urungkan'), findsNothing);
  });

  testWidgets('tapping the dimmed area or the close button closes', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.build());
    await tester.pump();
    await tester.tap(find.byIcon(Icons.close_rounded));
    expect(h.closed, 1);
    await tester.tapAt(const Offset(200, 40));
    expect(h.closed, 2);
  });

  testWidgets('speaks English when the app is in English', (tester) async {
    await LocaleService.instance.set(AppLanguage.en);
    final h = _Harness();
    await tester.pumpWidget(h.build());
    await tester.pump();
    expect(find.text('Quick add'), findsOneWidget);
    expect(find.textContaining('e.g. lunch 15'), findsOneWidget);
  });
}
