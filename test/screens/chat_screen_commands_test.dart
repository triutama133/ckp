import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/chat_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Future<void> send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).last, text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await settle(tester, rounds: 25);
}

void dump(WidgetTester t) {
  // ignore: avoid_print
  print(
    'DUMP ${t.widgetList<Text>(find.byType(Text)).map((e) => e.data ?? e.textSpan?.toPlainText() ?? '').where((x) => x.isNotEmpty).join(' ## ')}',
  );
}

Future<void> openChat(WidgetTester tester) async {
  await prepareScreenTest(tester, prefs: returningUserPrefs);
  tallScreen(tester);
  await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
  await settle(tester, rounds: 10);
}

Future<List<TransactionModel>> saved(WidgetTester tester) async => (await tester
    .runAsync(() => DBService.instance.getRecentTransactions(50)))!;

void main() {
  group('deleting by command', () {
    testWidgets('"hapus semua transaksi" lists them and removes all on yes', (
      tester,
    ) async {
      await openChat(tester);
      await send(tester, 'makan siang 25rb');
      await send(tester, 'kopi 15rb');
      expect(await saved(tester), hasLength(2));

      await send(tester, 'hapus semua transaksi');
      expect(find.text('Hapus 2 transaksi?'), findsOneWidget);
      // Nothing is deleted until the user says yes.
      expect(await saved(tester), hasLength(2));

      await tester.tap(find.text('Ya, hapus').last);
      await settle(tester, rounds: 15);
      expect(await saved(tester), isEmpty);
      await finishScreenTest(tester);
    });

    testWidgets('saying no keeps everything', (tester) async {
      await openChat(tester);
      await send(tester, 'makan siang 25rb');
      await send(tester, 'hapus semua transaksi');
      await tester.tap(find.text('Batal').last);
      await settle(tester, rounds: 15);
      expect(await saved(tester), hasLength(1));
      await finishScreenTest(tester);
    });

    testWidgets('"hapus transaksi hari ini" asks first', (tester) async {
      await openChat(tester);
      await send(tester, 'makan siang 25rb');
      await send(tester, 'hapus transaksi hari ini');
      expect(find.text('Hapus 1 transaksi?'), findsOneWidget);
      expect(await saved(tester), hasLength(1));
      await finishScreenTest(tester);
    });

    testWidgets('with nothing recorded it says nothing matches', (
      tester,
    ) async {
      await openChat(tester);
      await send(tester, 'hapus semua transaksi');
      expect(
        find.text('❌ Tidak ada transaksi yang cocok untuk dihapus.'),
        findsOneWidget,
      );
      await finishScreenTest(tester);
    });
  });

  group('reports', () {
    testWidgets('a PDF report of this month is made and described', (
      tester,
    ) async {
      await openChat(tester);
      await send(tester, 'makan siang 25rb');
      await send(tester, 'gaji 5jt');
      await send(tester, 'buat laporan pdf bulan ini');
      expect(find.text('PDF'), findsWidgets);
      expect(find.text('Masuk'), findsWidgets);
      await finishScreenTest(tester);
    });

    testWidgets('a CSV export is made the same way', (tester) async {
      await openChat(tester);
      await send(tester, 'makan siang 25rb');
      await send(tester, 'export csv bulan ini');
      expect(find.text('CSV'), findsWidgets);
      await finishScreenTest(tester);
    });
  });

  group('savings and questions', () {
    testWidgets('the savings summary adds deposits and withdrawals', (
      tester,
    ) async {
      await openChat(tester);
      await send(tester, 'setor tabungan 500rb');
      await send(tester, 'tarik dari tabungan 100rb');
      await send(tester, 'ringkasan tabungan');
      expect(find.text('Tabungan per kategori'), findsOneWidget);
      expect(
        find.textContaining('masuk Rp 500.000 · keluar Rp 100.000'),
        findsOneWidget,
      );
      await finishScreenTest(tester);
    });

    testWidgets('asking about a category lists the matching entries', (
      tester,
    ) async {
      await openChat(tester);
      await send(tester, 'makan siang 25rb');
      await send(tester, 'bensin 50rb');
      await send(tester, 'berapa pengeluaran makan bulan ini');
      expect(find.textContaining('25.000'), findsWidgets);
      await finishScreenTest(tester);
    });

    testWidgets('a question with no matches says so', (tester) async {
      await openChat(tester);
      await send(tester, 'berapa pengeluaran makan bulan ini');
      expect(find.textContaining('Tidak ada pengeluaran'), findsOneWidget);
      await finishScreenTest(tester);
    });
  });
}
