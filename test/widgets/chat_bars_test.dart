import 'dart:async';

import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_bars.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget app(Widget child) => MaterialApp(
  theme: ThemeData(extensions: const [FinancePalette.light]),
  home: Scaffold(
    appBar: AppBar(actions: [child]),
    body: const SizedBox(),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.en);
  });
  tearDown(() async => LocaleService.instance.set(AppLanguage.id));

  testWidgets('ChatReplyBar shows both lines and closes', (t) async {
    var closed = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatReplyBar(
            title: 'Sari',
            subtitle: 'lunch 25',
            onClose: () => closed++,
          ),
        ),
      ),
    );
    expect(find.text('Sari'), findsOneWidget);
    expect(find.text('lunch 25'), findsOneWidget);
    await t.tap(find.byIcon(Icons.close));
    expect(closed, 1);
  });

  testWidgets('ChatSyncStatus shows offline and the pending count', (t) async {
    final ctrl = StreamController<(bool, int)>();
    addTearDown(ctrl.close);
    await t.pumpWidget(app(ChatSyncStatus(syncStream: ctrl.stream)));
    ctrl.add((false, 3));
    await t.pump();
    expect(
      find.byWidgetPredicate(
        (w) => w is CoinVloIcon && w.kind == CoinVloIconKind.cloudOffline,
      ),
      findsOneWidget,
    );
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('ChatSyncStatus shows online and no badge when nothing waits', (
    t,
  ) async {
    final ctrl = StreamController<(bool, int)>();
    addTearDown(ctrl.close);
    await t.pumpWidget(app(ChatSyncStatus(syncStream: ctrl.stream)));
    ctrl.add((true, 0));
    await t.pump();
    expect(
      find.byWidgetPredicate(
        (w) => w is CoinVloIcon && w.kind == CoinVloIconKind.cloudOnline,
      ),
      findsOneWidget,
    );
    expect(find.text('0'), findsNothing);
    expect(find.byTooltip('Manual sync'), findsOneWidget);
  });
}
