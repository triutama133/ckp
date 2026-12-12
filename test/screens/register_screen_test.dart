import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/screens/register_screen.dart';

import '../helpers/screen_harness.dart';

Finder field(String label) => find.widgetWithText(TextFormField, label);

Future<void> open(WidgetTester tester) async {
  await prepareScreenTest(tester);
  tallScreen(tester);
  await tester.pumpWidget(const MaterialApp(home: RegisterScreen()));
  await settle(tester, rounds: 3);
}

Future<void> submit(WidgetTester tester) async {
  final btn = find.widgetWithText(ElevatedButton, 'Daftar');
  await tester.ensureVisible(btn);
  await tester.tap(btn);
  await settle(tester, rounds: 3);
}

void main() {
  testWidgets('an empty form says what is missing', (tester) async {
    await open(tester);
    await submit(tester);

    expect(find.text('Nama harus diisi'), findsOneWidget);
    expect(find.text('Email harus diisi'), findsOneWidget);
    expect(find.text('Password harus diisi'), findsOneWidget);
    expect(find.text('Konfirmasi password harus diisi'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('a bad email and a short password are explained', (tester) async {
    await open(tester);
    await tester.enterText(field('Nama Lengkap'), 'Budi');
    await tester.enterText(find.byType(TextFormField).at(1), 'bukan-email');
    await tester.enterText(field('Password'), '123');
    await tester.enterText(field('Konfirmasi Password'), '123');
    await submit(tester);

    expect(find.text('Email tidak valid'), findsOneWidget);
    expect(find.text('Password minimal 6 karakter'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('passwords that differ are caught', (tester) async {
    await open(tester);
    await tester.enterText(field('Nama Lengkap'), 'Budi');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'budi@example.com',
    );
    await tester.enterText(field('Password'), 'rahasia1');
    await tester.enterText(field('Konfirmasi Password'), 'rahasia2');
    await submit(tester);

    expect(find.text('Password tidak cocok'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('a valid form still needs the terms accepted', (tester) async {
    await open(tester);
    await tester.enterText(field('Nama Lengkap'), 'Budi');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'budi@example.com',
    );
    await tester.enterText(field('Password'), 'rahasia1');
    await tester.enterText(field('Konfirmasi Password'), 'rahasia1');
    await submit(tester);

    expect(
      find.text('Anda harus menyetujui syarat dan ketentuan'),
      findsOneWidget,
    );
    expect(find.text('Nama harus diisi'), findsNothing);
    await finishScreenTest(tester);
  });
}
