import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/screens/forgot_password_screen.dart';
import 'package:catatan_keuangan_pintar/services/password_reset_api.dart';

class FakeApi implements PasswordResetApi {
  final requested = <String>[];
  final verified = <(String, String)>[];
  final passwords = <String>[];
  var cancelled = 0;
  Object? verifyError;
  bool signsOut;

  FakeApi({this.signsOut = true});

  @override
  Future<void> requestCode(String email) async => requested.add(email);

  @override
  Future<void> verifyCode(String email, String code) async {
    if (verifyError != null) throw verifyError!;
    verified.add((email, code));
  }

  @override
  Future<bool> setNewPassword(String password) async {
    passwords.add(password);
    return signsOut;
  }

  @override
  Future<void> cancel() async => cancelled++;
}

Widget _host(FakeApi api, {String? email, String start = '/forgot'}) {
  final router = GoRouter(
    initialLocation: start,
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('HOME PAGE')),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('LOGIN PAGE')),
      ),
      GoRoute(
        path: '/forgot',
        builder: (_, _) => ForgotPasswordScreen(api: api, initialEmail: email),
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme);
}

Finder get _field => find.byType(TextField);

void main() {
  testWidgets('email -> code -> new password -> login', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(_host(api));

    await tester.enterText(_field, 'budi@example.com');
    await tester.tap(find.text('Kirim kode'));
    await tester.pumpAndSettle();
    expect(api.requested, ['budi@example.com']);
    expect(find.text('Masukkan kode'), findsOneWidget);

    // The last digit triggers verification by itself.
    await tester.enterText(_field, '123456');
    await tester.pumpAndSettle();
    expect(api.verified, [('budi@example.com', '123456')]);
    expect(find.text('Buat password baru'), findsOneWidget);

    await tester.enterText(_field.at(0), 'rahasia1');
    await tester.enterText(_field.at(1), 'beda-beda');
    await tester.tap(find.text('Simpan password'));
    await tester.pump();
    expect(find.text('Konfirmasi password tidak sama'), findsOneWidget);
    expect(api.passwords, isEmpty);

    await tester.enterText(_field.at(1), 'rahasia1');
    await tester.tap(find.text('Simpan password'));
    await tester.pumpAndSettle();
    expect(api.passwords, ['rahasia1']);
    expect(find.text('LOGIN PAGE'), findsOneWidget);
    expect(api.cancelled, 0, reason: 'finished flows must not cancel');
  });

  testWidgets('a wrong code explains itself and stays on the code step', (
    tester,
  ) async {
    final api = FakeApi()
      ..verifyError = const AuthException('Token has expired or is invalid');
    await tester.pumpWidget(_host(api, email: 'a@b.com'));
    await tester.tap(find.text('Kirim kode'));
    await tester.pumpAndSettle();

    await tester.enterText(_field, '000000');
    await tester.pumpAndSettle();
    expect(find.textContaining('Kode salah'), findsOneWidget);
    expect(find.text('Masukkan kode'), findsOneWidget);
    expect(find.text('000000'), findsNothing, reason: 'field is cleared');
  });

  testWidgets('an invalid email is not sent', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(_host(api));
    await tester.enterText(_field, 'bukan-email');
    await tester.tap(find.text('Kirim kode'));
    await tester.pump();
    expect(api.requested, isEmpty);
    expect(find.text('Masukkan email yang valid'), findsOneWidget);
  });

  testWidgets('resend is locked for 60 seconds', (tester) async {
    final api = FakeApi();
    await tester.pumpWidget(_host(api, email: 'a@b.com'));
    await tester.tap(find.text('Kirim kode'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kirim ulang kode (60'), findsOneWidget);

    await tester.pump(const Duration(seconds: 61));
    expect(find.text('Kirim ulang kode'), findsOneWidget);
    await tester.tap(find.text('Kirim ulang kode'));
    await tester.pumpAndSettle();
    expect(api.requested.length, 2);

    await tester.pumpWidget(const SizedBox()); // stop the timer
  });

  testWidgets('leaving after a correct code closes the temporary session', (
    tester,
  ) async {
    final api = FakeApi();
    await tester.pumpWidget(_host(api, email: 'a@b.com'));
    await tester.tap(find.text('Kirim kode'));
    await tester.pumpAndSettle();
    await tester.enterText(_field, '123456');
    await tester.pumpAndSettle();
    expect(find.text('Buat password baru'), findsOneWidget);

    await tester.pumpWidget(const SizedBox()); // user leaves
    expect(api.cancelled, 1);
  });

  testWidgets('from Settings (already logged in) it returns, not to login', (
    tester,
  ) async {
    final api = FakeApi(signsOut: false);
    await tester.pumpWidget(_host(api, email: 'a@b.com', start: '/home'));
    final context = tester.element(find.text('HOME PAGE'));
    GoRouter.of(context).push('/forgot');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kirim kode'));
    await tester.pumpAndSettle();
    await tester.enterText(_field, '654321');
    await tester.pumpAndSettle();
    await tester.enterText(_field.at(0), 'password-baru');
    await tester.enterText(_field.at(1), 'password-baru');
    await tester.tap(find.text('Simpan password'));
    await tester.pumpAndSettle();

    expect(api.passwords, ['password-baru']);
    expect(find.text('HOME PAGE'), findsOneWidget);
    expect(find.text('LOGIN PAGE'), findsNothing);
  });
}
