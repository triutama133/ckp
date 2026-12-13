import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/chat_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';

import '../helpers/screen_harness.dart';

Future<void> send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).last, text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await settle(tester, rounds: 20);
}

Future<List<TransactionModel>> saved(WidgetTester tester) async => (await tester
    .runAsync(() => DBService.instance.getRecentTransactions(20)))!;

void main() {
  testWidgets('chat records an expense, an income, and can undo', (
    tester,
  ) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);
    expect(tester.takeException(), isNull);
    // A new install greets the user with examples to try.
    expect(find.text('Catat dengan mengetik'), findsOneWidget);

    await send(tester, 'makan siang 25rb');
    expect(find.textContaining('Tercatat'), findsWidgets);
    var txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.first.amount, 25000);
    expect(txs.first.isIncome, isFalse);

    await send(tester, 'gaji bulan ini 7jt');
    txs = await saved(tester);
    expect(txs, hasLength(2));
    expect(txs.where((t) => t.isIncome).single.amount, 7000000);

    // Undo removes the newest entry again.
    await tester.tap(find.text('Urungkan').last);
    await settle(tester, rounds: 10);
    txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.isIncome, isFalse);
    await finishScreenTest(tester);
  });

  testWidgets('chat saves nothing for text without an amount', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);

    final before = (await saved(tester)).length;
    await send(tester, 'halo apa kabar');
    expect((await saved(tester)).length, before);
    expect(find.text('halo apa kabar'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('a suggestion chip sends its text', (tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);

    final before = (await saved(tester)).length;
    await tester.tap(find.text('📊 Ringkasan bulan ini'));
    await settle(tester, rounds: 20);
    expect(tester.takeException(), isNull);
    // A question is answered, never recorded as a transaction.
    expect((await saved(tester)).length, before);
    await finishScreenTest(tester);
  });

  Future<void> openChat(WidgetTester tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);
  }

  testWidgets('"kopi 2x 25rb" is recorded as 50.000', (tester) async {
    await openChat(tester);
    await send(tester, 'kopi 2x 25rb');
    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.amount, 50000);
    await finishScreenTest(tester);
  });

  testWidgets('Ganti kategori moves the entry to the chosen category', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'makan siang 25rb');
    final before = (await saved(tester)).single.category;

    await tester.tap(find.text('Ganti kategori').last);
    await settle(tester, rounds: 10);
    expect(find.text('Pindahkan ke kategori apa?'), findsOneWidget);
    await tester.tap(find.text('Bills'));
    await settle(tester, rounds: 10);

    final after = (await saved(tester)).single;
    expect(after.category, 'Bills');
    expect(after.category, isNot(before));
    expect(after.amount, 25000);
    await finishScreenTest(tester);
  });

  testWidgets('"Tidak jadi" leaves the category alone', (tester) async {
    await openChat(tester);
    await send(tester, 'makan siang 25rb');
    final before = (await saved(tester)).single.category;

    await tester.tap(find.text('Ganti kategori').last);
    await settle(tester, rounds: 10);
    await tester.tap(find.text('Tidak jadi'));
    await settle(tester, rounds: 10);

    expect((await saved(tester)).single.category, before);
    await finishScreenTest(tester);
  });

  testWidgets('two items in one message are confirmed together', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'bayar listrik 300rb dan beli bensin 50rb');

    expect(find.text('Simpan 2 transaksi?'), findsOneWidget);
    expect(find.text('-Rp 350.000'), findsOneWidget);
    // Nothing is stored until the user agrees.
    expect(await saved(tester), isEmpty);

    await tester.tap(find.text('Simpan semua'));
    await settle(tester, rounds: 15);
    final txs = await saved(tester);
    expect(txs.map((t) => t.amount).toSet(), {300000.0, 50000.0});
    await finishScreenTest(tester);
  });

  testWidgets('cancelling a two-item message stores nothing', (tester) async {
    await openChat(tester);
    await send(tester, 'bayar listrik 300rb dan beli bensin 50rb');
    await tester.tap(find.text('Batal'));
    await settle(tester, rounds: 10);
    expect(await saved(tester), isEmpty);
    await finishScreenTest(tester);
  });

  testWidgets('"Aman jajan?" with no accounts explains what to set up', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'Aman jajan?');
    expect(find.textContaining('Tambahkan akun bank/dompet'), findsOneWidget);
    expect(await saved(tester), isEmpty);
    await finishScreenTest(tester);
  });

  Future<void> openWithAccounts(WidgetTester tester) async {
    await prepareScreenTest(tester);
    tallScreen(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertAccount(
        Account(
          id: 'bri',
          name: 'BRI',
          type: 'bank',
          balance: 1000000,
          openingBalance: 1000000,
          createdAt: DateTime(2026),
        ),
      );
      await DBService.instance.insertAccount(
        Account(
          id: 'dana',
          name: 'DANA',
          type: 'ewallet',
          balance: 0,
          openingBalance: 0,
          createdAt: DateTime(2026),
        ),
      );
    });
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);
  }

  Future<Map<String, double>> balances(WidgetTester tester) async {
    final accts = await tester.runAsync(() => DBService.instance.getAccounts());
    return {for (final a in accts!) a.name: a.balance};
  }

  testWidgets('a transfer moves money between two accounts', (tester) async {
    await openWithAccounts(tester);
    await send(tester, 'transfer 100rb dari BRI ke DANA');

    final b = await balances(tester);
    expect(b['BRI'], 900000);
    expect(b['DANA'], 100000);
    final types = (await saved(tester)).map((t) => t.type).toSet();
    expect(types, {'transfer_out', 'transfer_in'});
    await finishScreenTest(tester);
  });

  testWidgets('lending to a friend is kept as money owed, not spending', (
    tester,
  ) async {
    await openWithAccounts(tester);
    await send(tester, 'talangin budi 50rb');

    expect(find.text('Talangan / Piutang'), findsOneWidget);
    expect(find.textContaining('Budi'), findsWidgets);
    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.type, 'receivable_out');
    expect(txs.single.amount, 50000);
    await finishScreenTest(tester);
  });

  testWidgets('asking for a balance answers without recording anything', (
    tester,
  ) async {
    await openWithAccounts(tester);
    await send(tester, 'saldo BRI berapa');

    expect(find.text('💳 Saldo BRI: Rp 1.000.000'), findsOneWidget);
    expect(await saved(tester), isEmpty);
    expect((await balances(tester))['BRI'], 1000000);
    await finishScreenTest(tester);
  });

  testWidgets('the monthly summary counts the entries but changes nothing', (
    tester,
  ) async {
    await openWithAccounts(tester);
    await send(tester, 'makan siang 25rb');
    final before = (await saved(tester)).length;
    await send(tester, 'Ringkasan bulan ini');

    expect(find.text('Saldo bersih'), findsOneWidget);
    expect(find.text('Pengeluaran'), findsWidgets);
    expect((await saved(tester)).length, before);
    await finishScreenTest(tester);
  });

  testWidgets('"ubah jadi 40rb" changes the amount of the last entry', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'makan siang 25rb');
    await send(tester, 'ubah jadi 40rb');

    expect(
      find.textContaining('Nominal diubah menjadi Rp 40.000'),
      findsOneWidget,
    );
    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.amount, 40000);
    await finishScreenTest(tester);
  });

  testWidgets('deleting the last entry asks first; "Batal" keeps it', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'makan siang 25rb');
    await send(tester, 'bensin 50rb');
    await send(tester, 'hapus transaksi terakhir');

    expect(find.text('Hapus 1 transaksi?'), findsOneWidget);
    expect(await saved(tester), hasLength(2));

    await tester.tap(find.text('Batal'));
    await settle(tester, rounds: 10);
    expect(await saved(tester), hasLength(2));
    await finishScreenTest(tester);
  });

  testWidgets('confirming "Ya, hapus" removes only the last entry', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'makan siang 25rb');
    await send(tester, 'bensin 50rb');
    await send(tester, 'hapus transaksi terakhir');

    await tester.tap(find.text('Ya, hapus'));
    await settle(tester, rounds: 15);
    final left = await saved(tester);
    expect(left, hasLength(1));
    expect(left.single.amount, 25000);
    await finishScreenTest(tester);
  });

  testWidgets('asking for the list shows this month\'s entries', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'makan siang 25rb');
    await send(tester, 'bensin 50rb');
    await send(tester, 'tampilkan pengeluaran bulan ini');

    expect(find.textContaining('Daftar transaksi'), findsOneWidget);
    expect(
      find.text('Ketuk baris untuk mengubah atau menghapus'),
      findsOneWidget,
    );
    // The list only shows; nothing is changed.
    expect(await saved(tester), hasLength(2));
    await finishScreenTest(tester);
  });

  testWidgets('"total pengeluaran minggu ini" answers with a summary', (
    tester,
  ) async {
    await openWithAccounts(tester);
    await send(tester, 'makan siang 25rb');
    await send(tester, 'bensin 50rb');
    await send(tester, 'total pengeluaran minggu ini');

    expect(find.text('Ringkasan minggu ini'), findsOneWidget);
    expect(find.text('Rp 75.000'), findsWidgets);
    expect(find.text('2 transaksi'), findsOneWidget);
    expect(await saved(tester), hasLength(2));
    await finishScreenTest(tester);
  });

  testWidgets('"pengeluaran terbesar" lists the related entries', (
    tester,
  ) async {
    await openWithAccounts(tester);
    await send(tester, 'makan siang 25rb');
    await send(tester, 'bensin 50rb');
    await send(tester, 'pengeluaran terbesar bulan ini');

    expect(find.text('Transaksi terkait'), findsOneWidget);
    expect(await saved(tester), hasLength(2));
    await finishScreenTest(tester);
  });

  testWidgets('income is credited to the only account the user has', (
    tester,
  ) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
    tallScreen(tester);
    await tester.runAsync(
      () => DBService.instance.insertAccount(
        Account(
          id: 'bri',
          name: 'BRI',
          type: 'bank',
          balance: 0,
          openingBalance: 0,
          createdAt: DateTime(2026),
        ),
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: ChatScreen()));
    await settle(tester, rounds: 10);
    await send(tester, 'gaji 3jt');

    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.isIncome, isTrue);
    expect(txs.single.amount, 3000000);
    expect(txs.single.accountId, 'bri');
    await finishScreenTest(tester);
  });

  testWidgets('with no amount, it offers what you usually pay for it', (
    tester,
  ) async {
    await openChat(tester);
    await send(tester, 'token listrik 75rb');
    await send(tester, 'token listrik 75rb');
    await send(tester, 'token listrik 200rb');
    expect(await saved(tester), hasLength(3));

    await send(tester, 'beli token listrik');
    expect(find.textContaining('belum menangkap nominalnya'), findsOneWidget);
    // The habitual amounts come first, ahead of the fixed 10/25/50/100rb.
    expect(find.text('75rb'), findsOneWidget);
    expect(find.text('200rb'), findsOneWidget);

    await tester.tap(find.text('75rb'));
    await settle(tester, rounds: 20);
    final txs = await saved(tester);
    expect(txs, hasLength(4));
    expect(txs.first.amount, 75000);
    await finishScreenTest(tester);
  });

  testWidgets('a shared bill asks for the whole bill or just my part', (
    tester,
  ) async {
    await openChat(tester);
    // The first parse of a session loads the parser's data files, which needs
    // real time that the test clock does not give.
    await tester.runAsync(
      () => ParserService.instance.parseIntent('patungan makan 4 orang 200rb'),
    );
    await send(tester, 'patungan makan 4 orang 200rb');
    expect(find.textContaining('dibagi 4 orang'), findsOneWidget);
    // Nothing is saved until one is chosen.
    expect(await saved(tester), isEmpty);

    await tester.tap(find.text('Bagianku 50rb'));
    await settle(tester, rounds: 20);
    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.amount, 50000);

    await send(tester, 'patungan bensin 2 orang 100rb');
    await settle(tester, rounds: 20);
    await tester.tap(find.text('Total 100rb'));
    await settle(tester, rounds: 20);
    expect((await saved(tester)).first.amount, 100000);
    await finishScreenTest(tester);
  });

  testWidgets('a bill somebody else paid is not saved unless asked', (
    tester,
  ) async {
    await openChat(tester);
    await tester.runAsync(
      () => ParserService.instance.parseIntent('dibayarin temen makan 50rb'),
    );
    await send(tester, 'dibayarin temen makan 50rb');
    expect(find.textContaining('dibayarin orang lain'), findsOneWidget);
    expect(await saved(tester), isEmpty);

    await tester.tap(find.text('Jangan dicatat'));
    await settle(tester, rounds: 20);
    expect(await saved(tester), isEmpty);

    await send(tester, 'ditraktir andi makan 60rb');
    await tester.tap(find.text('Tetap catat'));
    await settle(tester, rounds: 20);
    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.amount, 60000);
    await finishScreenTest(tester);
  });

  testWidgets('a cash withdrawal asks which account it came from', (
    tester,
  ) async {
    await openWithAccounts(tester);
    await tester.runAsync(
      () => DBService.instance.insertAccount(
        Account(
          id: 'kas_test',
          name: 'Kas',
          type: 'cash',
          balance: 0,
          openingBalance: 0,
          createdAt: DateTime(2026),
        ),
      ),
    );
    await send(tester, 'tarik tunai 500rb');
    expect(find.textContaining('dari akun mana'), findsOneWidget);
    expect(await saved(tester), isEmpty);

    await tester.tap(find.text('BRI'));
    await settle(tester, rounds: 20);
    final b = await balances(tester);
    expect(b['BRI'], 500000);
    expect(b['Kas'], 500000);
    await finishScreenTest(tester);
  });

  testWidgets('a foreign amount is saved in the main currency, with a note', (
    tester,
  ) async {
    await openChat(tester);
    await tester.runAsync(() async {
      await FxService.instance.load();
      await FxService.instance.setRate('USD', 16000, 'IDR');
      await ParserService.instance.parseIntent('kopi 5 usd');
    });
    await send(tester, 'kopi 5 usd');
    // The reply shows what was written and what it became.
    expect(find.textContaining('1 USD = Rp 16.000'), findsOneWidget);
    final txs = await saved(tester);
    expect(txs, hasLength(1));
    expect(txs.single.amount, 80000);
    expect(txs.single.currency, 'IDR');
    expect(txs.single.description, contains(r'$5'));
    await finishScreenTest(tester);
  });

  testWidgets('"tambah ..." after an entry stays a command when it is one', (
    tester,
  ) async {
    await openChat(tester);
    await tester.runAsync(
      () => ParserService.instance.parseIntent('makan 20rb'),
    );
    await send(tester, 'makan 20rb');
    expect(await saved(tester), hasLength(1));

    await send(tester, 'tambah cicilan hp 600rb x 6');
    final plans = await tester.runAsync(
      () => DBService.instance.getActiveInstallments(),
    );
    expect(plans, hasLength(1));
    expect(plans!.single.monthlyAmount, 600000);
    expect(plans.single.title, 'hp');
    await finishScreenTest(tester);
  });

  testWidgets('"tambah parkir 5rb" is one more entry on the last one', (
    tester,
  ) async {
    await openChat(tester);
    await tester.runAsync(
      () => ParserService.instance.parseIntent('makan 20rb'),
    );
    await send(tester, 'makan 20rb');
    await send(tester, 'tambah parkir 5rb');
    final txs = await saved(tester);
    expect(txs, hasLength(2));
    expect(txs.first.amount, 5000);
    expect(txs.first.category, 'Transport');
    await finishScreenTest(tester);
  });
}
