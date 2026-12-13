import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'e2ee/e2ee_storage.dart';

/// Asks the phone for a fingerprint / Face ID check. Tests use a fake.
abstract class AppLockBiometrics {
  /// Whether this phone can check a fingerprint or face at all.
  Future<bool> available();
  Future<bool> authenticate(String reason);
}

class DeviceBiometrics implements AppLockBiometrics {
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      if (!await _auth.isDeviceSupported()) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
      );
    } catch (_) {
      return false;
    }
  }
}

/// How the PIN check turned out.
enum PinResult { ok, wrong, lockedOut }

/// Optional app lock: a 6-digit PIN, with fingerprint / Face ID as a shortcut.
///
/// Off until the person turns it on. The PIN is never stored: only a salted
/// PBKDF2 hash, in the Keychain / Keystore. Wrong guesses are slowed down so a
/// 6-digit PIN cannot be tried quickly, and the slow-down survives restarts.
///
/// This keeps people out of the app on an unlocked phone. It does not encrypt
/// the data stored on the phone.
class AppLockService {
  AppLockService({
    E2eeKeyStore? store,
    AppLockBiometrics? biometrics,
    DateTime Function()? clock,
    this.iterations = 100000,
  }) : _store = store ?? SecureE2eeKeyStore(),
       _biometrics = biometrics ?? DeviceBiometrics(),
       _now = clock ?? DateTime.now;

  static final AppLockService instance = AppLockService();

  static const pinLength = 6;

  /// The wrong guesses allowed before the first wait.
  static const freeAttempts = 5;

  static const _hashKey = 'app_lock_pin_hash';
  static const _enabledPref = 'app_lock_enabled';
  static const _biometricPref = 'app_lock_biometric';
  static const _timeoutPref = 'app_lock_timeout_s';
  static const _failedPref = 'app_lock_failed';
  static const _untilPref = 'app_lock_until_ms';

  final E2eeKeyStore _store;
  final AppLockBiometrics _biometrics;
  final DateTime Function() _now;
  final int iterations;

  /// True while the lock screen should cover the app.
  final ValueNotifier<bool> locked = ValueNotifier(false);

  bool _enabled = false;
  bool _useBiometrics = false;
  int _timeoutSeconds = 0;
  int _failed = 0;
  DateTime? _waitUntil;
  DateTime? _leftAt;
  bool _askingDevice = false;

  bool get enabled => _enabled;
  bool get useBiometrics => _enabled && _useBiometrics;

  /// Seconds in the background before the app locks again (0 = at once).
  int get timeoutSeconds => _timeoutSeconds;

  /// The wait left after too many wrong guesses, or null.
  Duration? get waitLeft {
    final until = _waitUntil;
    if (until == null) return null;
    final left = until.difference(_now());
    return left.isNegative || left == Duration.zero ? null : left;
  }

  Future<bool> biometricsAvailable() => _biometrics.available();

  /// Reads the saved settings. Call once at start-up: a lock that is on starts
  /// locked.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final hash = await _store.read(_hashKey);
    _enabled = (prefs.getBool(_enabledPref) ?? false) && hash != null;
    _useBiometrics = prefs.getBool(_biometricPref) ?? false;
    _timeoutSeconds = prefs.getInt(_timeoutPref) ?? 0;
    _failed = prefs.getInt(_failedPref) ?? 0;
    final until = prefs.getInt(_untilPref);
    _waitUntil = until == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(until);
    locked.value = _enabled;
  }

  // ---- PIN hashing ----

  Future<String> _hash(String pin, List<int> salt, int rounds) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: rounds,
      bits: 256,
    ).deriveKeyFromPassword(password: pin, nonce: salt);
    return base64Encode(await key.extractBytes());
  }

  /// "iterations:salt:hash", so the cost can change later without breaking
  /// PINs that were saved earlier.
  Future<String> _encode(String pin) async {
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final h = await _hash(pin, salt, iterations);
    return '$iterations:${base64Encode(salt)}:$h';
  }

  Future<bool> _matches(String pin, String stored) async {
    final parts = stored.split(':');
    if (parts.length != 3) return false;
    final rounds = int.tryParse(parts[0]);
    if (rounds == null) return false;
    final h = await _hash(pin, base64Decode(parts[1]), rounds);
    // Compare every character so the time does not hint where it differs.
    var diff = h.length ^ parts[2].length;
    for (var i = 0; i < h.length && i < parts[2].length; i++) {
      diff |= h.codeUnitAt(i) ^ parts[2].codeUnitAt(i);
    }
    return diff == 0;
  }

  static bool isValidPin(String pin) => RegExp(r'^\d{6}$').hasMatch(pin);

  // ---- Settings ----

  /// Turns the lock on with [pin]. The app stays unlocked for this session.
  Future<void> enable(String pin, {bool biometrics = false}) async {
    if (!isValidPin(pin)) throw ArgumentError('PIN must be 6 digits');
    await _store.write(_hashKey, await _encode(pin));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledPref, true);
    await prefs.setBool(_biometricPref, biometrics);
    _enabled = true;
    _useBiometrics = biometrics;
    await _clearFailures();
    locked.value = false;
  }

  /// Turns the lock off. Needs the current PIN unless [verified] (the account
  /// password was checked instead).
  Future<bool> disable({String? pin, bool verified = false}) async {
    if (!verified) {
      if (pin == null || await verifyPin(pin) != PinResult.ok) return false;
    }
    await _store.delete(_hashKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledPref, false);
    await prefs.setBool(_biometricPref, false);
    _enabled = false;
    _useBiometrics = false;
    await _clearFailures();
    locked.value = false;
    return true;
  }

  Future<bool> changePin(String oldPin, String newPin) async {
    if (!isValidPin(newPin)) return false;
    if (await verifyPin(oldPin) != PinResult.ok) return false;
    await _store.write(_hashKey, await _encode(newPin));
    return true;
  }

  Future<void> setBiometrics(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_biometricPref, on);
    _useBiometrics = on;
  }

  Future<void> setTimeoutSeconds(int seconds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_timeoutPref, seconds);
    _timeoutSeconds = seconds;
  }

  // ---- Checking the PIN ----

  /// Checks a typed PIN. A right one unlocks the app.
  Future<PinResult> verifyPin(String pin) async {
    if (waitLeft != null) return PinResult.lockedOut;
    final stored = await _store.read(_hashKey);
    if (stored != null && await _matches(pin, stored)) {
      await _clearFailures();
      locked.value = false;
      _leftAt = null;
      return PinResult.ok;
    }
    _failed += 1;
    if (_failed >= freeAttempts) {
      // 30 s, then 60 s, 2 min ... up to 15 min.
      final steps = _failed - freeAttempts;
      final seconds = min(30 * pow(2, steps).toInt(), 15 * 60);
      _waitUntil = _now().add(Duration(seconds: seconds));
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_failedPref, _failed);
    final until = _waitUntil;
    if (until != null) {
      await prefs.setInt(_untilPref, until.millisecondsSinceEpoch);
    }
    return waitLeft != null ? PinResult.lockedOut : PinResult.wrong;
  }

  /// Fingerprint / Face ID. A match unlocks the app.
  Future<bool> unlockWithBiometrics(String reason) async {
    if (!useBiometrics) return false;
    _askingDevice = true;
    try {
      final ok = await _biometrics.authenticate(reason);
      if (ok) {
        await _clearFailures();
        locked.value = false;
        _leftAt = null;
      }
      return ok;
    } finally {
      _askingDevice = false;
    }
  }

  Future<void> _clearFailures() async {
    _failed = 0;
    _waitUntil = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_failedPref);
    await prefs.remove(_untilPref);
  }

  // ---- Locking ----

  void lockNow() {
    if (_enabled) locked.value = true;
  }

  /// The app went to the background.
  void appLeft() {
    // The fingerprint sheet also sends the app to the background briefly.
    if (!_enabled || _askingDevice || locked.value) return;
    _leftAt = _now();
    if (_timeoutSeconds <= 0) locked.value = true;
  }

  /// The app came back to the front.
  void appBack() {
    final left = _leftAt;
    _leftAt = null;
    if (!_enabled || _askingDevice || locked.value || left == null) return;
    if (_now().difference(left).inSeconds >= _timeoutSeconds) {
      locked.value = true;
    }
  }
}
