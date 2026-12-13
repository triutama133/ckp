import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/app_lock_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';

class _Bio implements AppLockBiometrics {
  bool ok = true;
  bool has = true;
  int asked = 0;
  @override
  Future<bool> available() async => has;
  @override
  Future<bool> authenticate(String reason) async {
    asked++;
    return ok;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryE2eeKeyStore store;
  late _Bio bio;
  late DateTime now;

  AppLockService make() => AppLockService(
    store: store,
    biometrics: bio,
    clock: () => now,
    iterations: 10,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = MemoryE2eeKeyStore();
    bio = _Bio();
    now = DateTime(2026, 12, 13, 9);
  });

  test('off by default: nothing is locked', () async {
    final s = make();
    await s.load();
    expect(s.enabled, isFalse);
    expect(s.locked.value, isFalse);
    s.appLeft();
    s.appBack();
    expect(s.locked.value, isFalse);
  });

  test('only a 6-digit PIN is accepted', () async {
    final s = make();
    for (final bad in ['1234', '1234567', 'abcdef', '12 456', '']) {
      expect(AppLockService.isValidPin(bad), isFalse, reason: bad);
      expect(() => s.enable(bad), throwsArgumentError, reason: bad);
    }
    expect(AppLockService.isValidPin('012345'), isTrue);
  });

  test('the PIN is stored hashed, never as typed', () async {
    final s = make();
    await s.enable('482913');
    final stored = (await store.read('app_lock_pin_hash'))!;
    expect(stored, isNot(contains('482913')));
    expect(stored.split(':'), hasLength(3));
    // Two saves of the same PIN get different salts.
    final s2 = make();
    await s2.enable('482913');
    expect(await store.read('app_lock_pin_hash'), isNot(stored));
  });

  test('a lock that is on starts locked after a restart', () async {
    final s = make();
    await s.enable('482913');
    expect(s.locked.value, isFalse); // just set up: stays open this session
    final restarted = make();
    await restarted.load();
    expect(restarted.enabled, isTrue);
    expect(restarted.locked.value, isTrue);
  });

  test('right PIN unlocks, wrong PIN does not', () async {
    final s = make();
    await s.enable('482913');
    s.lockNow();
    expect(await s.verifyPin('111111'), PinResult.wrong);
    expect(s.locked.value, isTrue);
    expect(await s.verifyPin('482913'), PinResult.ok);
    expect(s.locked.value, isFalse);
  });

  test('five wrong guesses make you wait, and the wait grows', () async {
    final s = make();
    await s.enable('482913');
    s.lockNow();
    for (var i = 0; i < 4; i++) {
      expect(await s.verifyPin('000000'), PinResult.wrong);
    }
    expect(await s.verifyPin('000000'), PinResult.lockedOut);
    expect(s.waitLeft, const Duration(seconds: 30));
    // Even the right PIN is refused during the wait.
    expect(await s.verifyPin('482913'), PinResult.lockedOut);
    expect(s.locked.value, isTrue);

    now = now.add(const Duration(seconds: 31));
    expect(s.waitLeft, isNull);
    expect(await s.verifyPin('000000'), PinResult.lockedOut); // 6th wrong
    expect(s.waitLeft, const Duration(seconds: 60));
  });

  test('the wait survives a restart', () async {
    final s = make();
    await s.enable('482913');
    for (var i = 0; i < 5; i++) {
      await s.verifyPin('000000');
    }
    final restarted = make();
    await restarted.load();
    expect(restarted.waitLeft, isNotNull);
    expect(await restarted.verifyPin('482913'), PinResult.lockedOut);
  });

  test('a right PIN clears the wrong guesses', () async {
    final s = make();
    await s.enable('482913');
    for (var i = 0; i < 4; i++) {
      await s.verifyPin('000000');
    }
    await s.verifyPin('482913');
    for (var i = 0; i < 4; i++) {
      expect(await s.verifyPin('000000'), PinResult.wrong);
    }
  });

  test('locks as soon as the app leaves, when set to immediately', () async {
    final s = make();
    await s.enable('482913');
    s.appLeft();
    expect(s.locked.value, isTrue);
  });

  test('locks only after the chosen time away', () async {
    final s = make();
    await s.enable('482913');
    await s.setTimeoutSeconds(60);
    s.appLeft();
    expect(s.locked.value, isFalse);
    now = now.add(const Duration(seconds: 30));
    s.appBack();
    expect(s.locked.value, isFalse);

    s.appLeft();
    now = now.add(const Duration(seconds: 90));
    s.appBack();
    expect(s.locked.value, isTrue);
  });

  test('fingerprint unlocks only when switched on', () async {
    final s = make();
    await s.enable('482913');
    s.lockNow();
    expect(await s.unlockWithBiometrics('x'), isFalse);
    expect(bio.asked, 0);

    await s.setBiometrics(true);
    bio.ok = false;
    expect(await s.unlockWithBiometrics('x'), isFalse);
    expect(s.locked.value, isTrue);
    bio.ok = true;
    expect(await s.unlockWithBiometrics('x'), isTrue);
    expect(s.locked.value, isFalse);
  });

  test('changing and turning off need the current PIN', () async {
    final s = make();
    await s.enable('482913');
    expect(await s.changePin('000000', '135790'), isFalse);
    expect(await s.changePin('482913', '12'), isFalse);
    expect(await s.changePin('482913', '135790'), isTrue);
    expect(await s.verifyPin('482913'), PinResult.wrong);
    expect(await s.verifyPin('135790'), PinResult.ok);

    expect(await s.disable(pin: '000000'), isFalse);
    expect(s.enabled, isTrue);
    expect(await s.disable(pin: '135790'), isTrue);
    expect(s.enabled, isFalse);
    expect(await store.read('app_lock_pin_hash'), isNull);
    final restarted = make();
    await restarted.load();
    expect(restarted.locked.value, isFalse);
  });

  test('turning off after the account password was checked', () async {
    final s = make();
    await s.enable('482913');
    expect(await s.disable(verified: true), isTrue);
    expect(s.enabled, isFalse);
  });
}
