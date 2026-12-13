import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/screens/app_lock_screen.dart';
import 'package:catatan_keuangan_pintar/services/app_lock_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

class _Bio implements AppLockBiometrics {
  int asked = 0;
  @override
  Future<bool> available() async => true;
  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppLockService lock;
  late _Bio bio;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.set(AppLanguage.id);
    bio = _Bio();
    lock = AppLockService(
      store: MemoryE2eeKeyStore(),
      biometrics: bio,
      iterations: 10,
    );
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppLockGate(
          service: lock,
          child: const Scaffold(body: Text('rahasia')),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> type(WidgetTester tester, String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(find.text(d));
      await tester.pump();
    }
    // The check runs real crypto and timers; give it real time.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
  }

  testWidgets('nothing is covered while the lock is off', (tester) async {
    await pump(tester);
    expect(find.text('rahasia'), findsOneWidget);
    expect(find.text('Masukkan PIN'), findsNothing);
  });

  testWidgets('a locked app shows the PIN pad until the right PIN', (
    tester,
  ) async {
    await tester.runAsync(() => lock.enable('482913'));
    lock.lockNow();
    await pump(tester);
    expect(find.text('Masukkan PIN'), findsOneWidget);

    await type(tester, '111111');
    expect(find.text('PIN salah'), findsOneWidget);
    expect(find.text('Masukkan PIN'), findsOneWidget);

    await type(tester, '482913');
    expect(find.text('Masukkan PIN'), findsNothing);
    expect(find.text('rahasia'), findsOneWidget);
  });

  testWidgets('five wrong PINs show the wait and stop the keys', (
    tester,
  ) async {
    await tester.runAsync(() => lock.enable('482913'));
    lock.lockNow();
    await pump(tester);
    for (var i = 0; i < 5; i++) {
      await type(tester, '000000');
    }
    expect(find.textContaining('Terlalu banyak percobaan'), findsOneWidget);
    await type(tester, '482913');
    expect(find.text('Masukkan PIN'), findsOneWidget);
    // Stop the one-second timer before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the fingerprint is asked on its own when it is on', (
    tester,
  ) async {
    await tester.runAsync(() => lock.enable('482913', biometrics: true));
    lock.lockNow();
    await pump(tester);
    await tester.pump();
    expect(bio.asked, 1);
    expect(find.text('rahasia'), findsOneWidget);
  });

  testWidgets('leaving the app locks it and hides the balances', (
    tester,
  ) async {
    await tester.runAsync(() => lock.enable('482913'));
    await pump(tester);
    expect(find.text('rahasia'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(lock.locked.value, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Masukkan PIN'), findsOneWidget);
  });

  testWidgets('choosing a PIN asks twice and rejects a mismatch', (
    tester,
  ) async {
    String? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => chosen = await chooseNewPin(context),
              child: const Text('mulai'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('mulai'));
    await tester.pumpAndSettle();
    expect(find.text('Buat PIN 6 angka'), findsOneWidget);
    await type(tester, '482913');
    await tester.pumpAndSettle();
    expect(find.text('Ulangi PIN'), findsOneWidget);

    await type(tester, '482914');
    expect(find.text('PIN tidak sama'), findsOneWidget);
    await type(tester, '482913');
    await tester.pumpAndSettle();
    expect(chosen, '482913');
  });
}
