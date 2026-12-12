import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/screens/login_screen.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';

import '../helpers/fake_supabase.dart';
import '../helpers/screen_harness.dart';
import '../services/auth_service_cloud_test.dart' show sessionJson;

final api = FakeSupabaseHttp();

Future<void> open(WidgetTester tester) async {
  await prepareScreenTest(tester, httpClient: api);
  tallScreen(tester);
  api.clearRoutes();
  api.clearRequests();
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('HALAMAN HOME')),
      ),
      GoRoute(
        path: '/register',
        builder: (_, _) => const Scaffold(body: Text('HALAMAN DAFTAR')),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (_, _) => const Scaffold(body: Text('HALAMAN LUPA')),
      ),
    ],
  );
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await settle(tester, rounds: 3);
}

Future<void> submit(WidgetTester tester) async {
  final btn = find.widgetWithText(ElevatedButton, 'Login');
  await tester.ensureVisible(btn);
  await tester.tap(btn);
  await settle(tester, rounds: 6);
}

void main() {
  testWidgets('an empty form says what is missing', (tester) async {
    await open(tester);
    await submit(tester);
    expect(find.text('Email harus diisi'), findsOneWidget);
    expect(find.text('Password harus diisi'), findsOneWidget);
    expect(api.requests, isEmpty);
    await finishScreenTest(tester);
  });

  testWidgets('a bad email is explained', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextFormField).first, 'bukan-email');
    await tester.enterText(find.byType(TextFormField).last, 'rahasia123');
    await submit(tester);
    expect(find.text('Email tidak valid'), findsOneWidget);
    expect(api.requests, isEmpty);
    await finishScreenTest(tester);
  });

  testWidgets('a wrong password shows a clear message and stays here', (
    tester,
  ) async {
    await open(tester);
    api.on(
      'POST',
      '/auth/v1/token',
      (r) => FakeReply(400, {
        'error': 'invalid_grant',
        'error_description': 'Invalid login credentials',
        'code': 400,
        'msg': 'Invalid login credentials',
      }),
    );
    await tester.enterText(find.byType(TextFormField).first, 'ani@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'salah123');
    await submit(tester);
    expect(
      find.textContaining('Login gagal: Email atau password salah'),
      findsOneWidget,
    );
    expect(find.text('HALAMAN HOME'), findsNothing);
    expect(AuthService.instance.isLoggedIn, isFalse);
    await finishScreenTest(tester);
  });

  testWidgets('the password can be shown and hidden', (tester) async {
    await open(tester);
    EditableText password() => tester.widget<EditableText>(
      find.descendant(
        of: find.byType(TextFormField).last,
        matching: find.byType(EditableText),
      ),
    );
    expect(password().obscureText, isTrue);
    await tester.tap(
      find.descendant(
        of: find.byType(TextFormField).last,
        matching: find.byType(IconButton),
      ),
    );
    await settle(tester, rounds: 2);
    expect(password().obscureText, isFalse);
    await finishScreenTest(tester);
  });

  testWidgets('the links lead to sign-up and password reset', (tester) async {
    await open(tester);
    await tester.tap(find.text('Lupa Password?'));
    await settle(tester, rounds: 4);
    expect(find.text('HALAMAN LUPA'), findsOneWidget);
    await finishScreenTest(tester);

    await open(tester);
    await tester.ensureVisible(find.text('Daftar'));
    await tester.tap(find.text('Daftar'));
    await settle(tester, rounds: 4);
    expect(find.text('HALAMAN DAFTAR'), findsOneWidget);
    await finishScreenTest(tester);
  });

  testWidgets('a correct password opens Home', (tester) async {
    await open(tester);
    api.on(
      'POST',
      '/auth/v1/token',
      (r) => FakeReply.ok(sessionJson('u1', 'ani@example.com', name: 'Ani')),
    );
    await tester.enterText(find.byType(TextFormField).first, 'ani@example.com');
    await tester.enterText(find.byType(TextFormField).last, 'rahasia123');
    await submit(tester);
    await settle(tester, rounds: 40);
    expect(find.text('HALAMAN HOME'), findsOneWidget);
    expect(AuthService.instance.userEmail, 'ani@example.com');
    await finishScreenTest(tester);
  });
}
