import 'package:catatan_keuangan_pintar/services/auth_service.dart';

/// What the forgot-password screen needs from the backend. A small interface
/// so the screen can be tested without Supabase.
abstract class PasswordResetApi {
  Future<void> requestCode(String email);
  Future<void> verifyCode(String email, String code);

  /// Saves the new password. Returns true when the user was signed out and
  /// must log in again, false when they were already logged in (Settings).
  Future<bool> setNewPassword(String password);

  /// Called when the user leaves before finishing.
  Future<void> cancel();
}

class SupabasePasswordResetApi implements PasswordResetApi {
  final AuthService _auth = AuthService.instance;

  // Captured when the screen opens, before verifying a code logs anyone in.
  // Resetting from Settings: the user stays logged in throughout.
  final bool _wasLoggedIn = AuthService.instance.isLoggedIn;
  bool _sessionOpenedByReset = false;

  @override
  Future<void> requestCode(String email) =>
      _auth.requestPasswordResetCode(email);

  @override
  Future<void> verifyCode(String email, String code) async {
    await _auth.verifyPasswordResetCode(email: email, code: code);
    _sessionOpenedByReset = !_wasLoggedIn;
  }

  @override
  Future<bool> setNewPassword(String password) async {
    await _auth.updatePassword(password);
    if (_sessionOpenedByReset) {
      await _auth.endAuthSession();
      _sessionOpenedByReset = false;
      return true;
    }
    return false;
  }

  @override
  Future<void> cancel() async {
    if (_sessionOpenedByReset) {
      _sessionOpenedByReset = false;
      try {
        await _auth.endAuthSession();
      } catch (_) {}
    }
  }
}
