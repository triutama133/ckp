import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/widgets/listening_panel.dart';

Widget _host(
  ValueNotifier<double> level,
  ValueNotifier<String> text, {
  VoidCallback? onFinish,
  VoidCallback? onCancel,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  home: Scaffold(
    body: Column(
      children: [
        ListeningPanel(
          level: level,
          transcript: text,
          onFinish: onFinish ?? () {},
          onCancel: onCancel ?? () {},
        ),
      ],
    ),
  ),
);

void main() {
  testWidgets('says it is listening and shows a hint before any words', (
    tester,
  ) async {
    await tester.pumpWidget(_host(ValueNotifier(0), ValueNotifier('')));
    expect(find.text('Mendengarkan…'), findsOneWidget);
    expect(find.textContaining('Bicara sekarang'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is CoinVloIcon && w.kind == CoinVloIconKind.mic,
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows the words as they are recognized', (tester) async {
    final text = ValueNotifier('');
    await tester.pumpWidget(_host(ValueNotifier(0), text));
    text.value = 'makan siang tiga puluh lima ribu';
    await tester.pump();
    expect(find.text('makan siang tiga puluh lima ribu'), findsOneWidget);
    expect(find.textContaining('Bicara sekarang'), findsNothing);
  });

  testWidgets('Selesai and Batal are forwarded', (tester) async {
    var finished = 0, cancelled = 0;
    await tester.pumpWidget(
      _host(
        ValueNotifier(0),
        ValueNotifier(''),
        onFinish: () => finished++,
        onCancel: () => cancelled++,
      ),
    );
    await tester.tap(find.text('Selesai'));
    await tester.tap(find.text('Batal'));
    expect(finished, 1);
    expect(cancelled, 1);
  });

  testWidgets('keeps animating as the level changes, in dark mode too', (
    tester,
  ) async {
    final level = ValueNotifier(0.0);
    await tester.pumpWidget(
      _host(level, ValueNotifier(''), theme: AppTheme.darkTheme),
    );
    for (final v in [0.2, 0.9, 0.0]) {
      level.value = v;
      await tester.pump(const Duration(milliseconds: 120));
    }
    expect(tester.takeException(), isNull);
  });
}
