import 'package:catatan_keuangan_pintar/widgets/chat_input_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TextEditingController ctrl;
  final sent = <String>[];
  final scans = <String>[];
  var voice = 0;

  Future<void> show(
    WidgetTester t, {
    bool listening = false,
    bool inGroup = false,
    String? groupName,
  }) async {
    ctrl = TextEditingController();
    sent.clear();
    scans.clear();
    voice = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Spacer(),
              ChatInputBar(
                controller: ctrl,
                scrollController: ScrollController(),
                isListening: listening,
                inGroup: inGroup,
                groupName: groupName,
                onVoice: () => voice++,
                onScanChoice: scans.add,
                onSend: (text) async => sent.add(text),
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('Send trims the text, clears the field and sends it', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), '  kopi 18rb  ');
    await t.tap(find.byTooltip('Kirim'));
    await t.pump();
    expect(sent, ['kopi 18rb']);
    expect(ctrl.text, isEmpty);
  });

  testWidgets('Send with an empty field does nothing', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), '   ');
    await t.tap(find.byTooltip('Kirim'));
    await t.pump();
    expect(sent, isEmpty);
  });

  testWidgets('the keyboard send key sends too', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'bakso 15rb');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pump();
    expect(sent, ['bakso 15rb']);
  });

  testWidgets('the hint names the Group being recorded to', (t) async {
    await show(t, inGroup: true, groupName: 'Keluarga');
    expect(find.textContaining('Catat ke Keluarga'), findsOneWidget);
  });

  testWidgets('the hint is the personal example outside a Group', (t) async {
    await show(t);
    expect(find.textContaining('Contoh: makan siang'), findsOneWidget);
  });

  testWidgets('while listening the hint and mic tooltip change', (t) async {
    await show(t, listening: true);
    expect(find.text('Mendengarkan…'), findsOneWidget);
    expect(find.byTooltip('Selesai bicara'), findsOneWidget);
  });

  testWidgets('the mic button calls onVoice', (t) async {
    await show(t);
    await t.tap(find.byTooltip('Input suara'));
    expect(voice, 1);
  });

  testWidgets('scan offers camera, gallery and CSV and reports the choice', (
    t,
  ) async {
    await show(t);
    await t.tap(find.byTooltip('Scan struk'));
    await t.pumpAndSettle();
    expect(find.text('Scan dari Kamera'), findsOneWidget);
    expect(find.text('Ambil dari Galeri'), findsOneWidget);
    await t.tap(find.textContaining('Impor Mutasi Bank'));
    await t.pumpAndSettle();
    expect(scans, ['csv']);
  });
}
