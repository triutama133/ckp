import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_replies.dart';

Widget _host(List<QuickReply> replies, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  home: Scaffold(
    body: Column(children: [QuickReplyBar(replies: replies)]),
  ),
);

void main() {
  testWidgets('renders nothing when there are no replies', (tester) async {
    await tester.pumpWidget(_host(const []));
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('primary is filled, others outlined; taps are forwarded', (
    tester,
  ) async {
    final taps = <String>[];
    await tester.pumpWidget(
      _host([
        QuickReply('Ya, simpan', primary: true, onTap: () => taps.add('ya')),
        QuickReply('Ubah', icon: Icons.edit, onTap: () => taps.add('ubah')),
        QuickReply('Batal', destructive: true, onTap: () => taps.add('batal')),
      ]),
    );
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNWidgets(2));

    await tester.tap(find.text('Ya, simpan'));
    await tester.tap(find.text('Ubah'));
    await tester.tap(find.text('Batal'));
    expect(taps, ['ya', 'ubah', 'batal']);
  });

  testWidgets('works in dark theme and scrolls when crowded', (tester) async {
    await tester.pumpWidget(
      _host([
        for (var i = 0; i < 12; i++) QuickReply('Kategori $i', onTap: () {}),
      ], theme: AppTheme.darkTheme),
    );
    expect(find.text('Kategori 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
