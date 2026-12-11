import 'package:catatan_keuangan_pintar/models/models.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_message_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.en);
  });
  tearDown(() async => LocaleService.instance.set(AppLanguage.id));

  Widget host(
    Message msg, {
    bool isMe = true,
    bool fromOther = false,
    bool showDate = false,
    bool inGroup = false,
    VoidCallback? onQuote,
    Future<void> Function()? onDelete,
  }) => MaterialApp(
    home: Scaffold(
      body: ChatMessageItem(
        msg: msg,
        isMe: isMe,
        fromOther: fromOther,
        showDate: showDate,
        inGroup: inGroup,
        card: null,
        onQuote: onQuote ?? () {},
        onDeleteConfirmed: onDelete ?? () async {},
      ),
    ),
  );

  Message msg({
    String text = 'lunch 25',
    String? sender,
    bool system = false,
  }) => Message(
    id: 'm1',
    text: text,
    createdAt: DateTime.now(),
    senderName: sender,
    isSystem: system,
  );

  testWidgets('shows the text, the time and a Today separator', (t) async {
    await t.pumpWidget(host(msg(), showDate: true));
    expect(find.text('lunch 25'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsOneWidget); // my own message
  });

  testWidgets('hides the separator when it is not the first of the day', (
    t,
  ) async {
    await t.pumpWidget(host(msg()));
    expect(find.text('Today'), findsNothing);
  });

  testWidgets('in a group, another member\'s name is shown', (t) async {
    await t.pumpWidget(
      host(msg(sender: 'Sari'), isMe: false, fromOther: true, inGroup: true),
    );
    expect(find.text('Sari'), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsNothing);
  });

  testWidgets('in a personal chat there is no sender name', (t) async {
    await t.pumpWidget(host(msg(sender: 'Sari'), isMe: false));
    expect(find.text('Sari'), findsNothing);
  });

  testWidgets('swiping right quotes the message and keeps it in place', (
    t,
  ) async {
    var quoted = 0;
    await t.pumpWidget(host(msg(), onQuote: () => quoted++));
    await t.drag(find.text('lunch 25'), const Offset(400, 0));
    await t.pumpAndSettle();
    expect(quoted, 1);
    expect(find.text('lunch 25'), findsOneWidget);
  });

  testWidgets('long-press → Delete → confirm calls onDeleteConfirmed', (
    t,
  ) async {
    var deleted = 0;
    await t.pumpWidget(host(msg(), onDelete: () async => deleted++));
    await t.longPress(find.text('lunch 25'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete Message'));
    await t.pumpAndSettle();
    expect(deleted, 0); // not until confirmed
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(deleted, 1);
    expect(find.text('Message deleted'), findsOneWidget);
  });

  testWidgets('long-press → Cancel deletes nothing', (t) async {
    var deleted = 0;
    await t.pumpWidget(host(msg(), onDelete: () async => deleted++));
    await t.longPress(find.text('lunch 25'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(deleted, 0);
  });
}
