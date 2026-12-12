import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/accounts_screen.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

import '../helpers/screen_harness.dart';

Account acct(String id, String name, {String type = 'bank'}) =>
    Account(id: id, name: name, type: type, createdAt: DateTime(2026));

void main() {
  testWidgets('lists saved accounts and adds a new one', (tester) async {
    await prepareScreenTest(tester);
    await tester.runAsync(() async {
      await DBService.instance.insertAccount(acct('bri', 'BRI'));
      await DBService.instance.insertAccount(
        acct('cash', 'Dompet', type: 'cash'),
      );
    });

    await tester.pumpWidget(const MaterialApp(home: AccountsScreen()));
    await settle(tester);

    expect(find.text('BRI'), findsOneWidget);
    expect(find.text('Dompet'), findsOneWidget);

    await tester.tap(find.text('Tambah Akun'));
    await settle(tester, rounds: 10);
    // The editor sheet has a name field.
    final nameField = find.byType(TextField).first;
    await tester.enterText(nameField, 'Mandiri');
    await tester.pump();
    final save = find.text('Simpan');
    expect(save, findsWidgets);
    await tester.tap(save.last);
    await settle(tester);

    final all = await tester.runAsync(() => DBService.instance.getAccounts());
    expect(all!.map((a) => a.name), contains('Mandiri'));
    expect(find.text('Mandiri'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('adjusting a balance, then deleting the account', (tester) async {
    await prepareScreenTest(tester, prefs: returningUserPrefs);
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
    });
    await tester.pumpWidget(const MaterialApp(home: AccountsScreen()));
    await settle(tester, rounds: 10);

    Future<void> openOption(String label) async {
      await tester.tap(find.byTooltip('Opsi akun').first);
      await settle(tester, rounds: 8);
      await tester.tap(find.text(label));
      await settle(tester, rounds: 8);
    }

    Future<double> balance() async {
      final all = await tester.runAsync(() => DBService.instance.getAccounts());
      return all!.firstWhere((a) => a.id == 'bri').balance;
    }

    // Adding money.
    await openOption('Sesuaikan Saldo');
    expect(find.text('Sesuaikan Saldo BRI'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '250000');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    await settle(tester, rounds: 10);
    expect(await balance(), 1250000);
    expect(find.text('Saldo berhasil disesuaikan!'), findsOneWidget);

    // Taking money away.
    await openOption('Sesuaikan Saldo');
    await tester.tap(find.text('Kurangi'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '50000');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    await settle(tester, rounds: 10);
    expect(await balance(), 1200000);

    // An empty amount changes nothing.
    await openOption('Sesuaikan Saldo');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Simpan'));
    // Earlier snack bars are shown one after another; let them pass.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 6));
    await settle(tester, rounds: 8);
    expect(find.text('Jumlah harus lebih dari 0!'), findsOneWidget);
    expect(await balance(), 1200000);

    // Deleting asks first; "Batal" keeps the account.
    await openOption('Hapus Akun');
    await tester.tap(find.widgetWithText(TextButton, 'Batal'));
    await settle(tester, rounds: 8);
    var all = await tester.runAsync(() => DBService.instance.getAccounts());
    expect(all!.map((a) => a.id), contains('bri'));

    // Confirming removes it.
    await openOption('Hapus Akun');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Hapus'));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 6));
    await settle(tester, rounds: 10);
    all = await tester.runAsync(() => DBService.instance.getAccounts());
    expect(all!.map((a) => a.id), isNot(contains('bri')));
    expect(find.text('Akun "BRI" berhasil dihapus'), findsOneWidget);
    await finishScreenTest(tester);
  });
}
