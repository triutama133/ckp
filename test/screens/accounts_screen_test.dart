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
      await DBService.instance.insertAccount(acct('cash', 'Dompet', type: 'cash'));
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
}
