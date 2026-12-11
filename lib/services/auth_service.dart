import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// AuthService handles all authentication operations including
/// email/password auth and Google Sign-In via Supabase
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final SupabaseClient _supabase = Supabase.instance.client;

  // Initialize GoogleSignIn lazily to avoid web platform issues
  GoogleSignIn? _googleSignIn;
  GoogleSignIn get googleSignIn {
    _googleSignIn ??= GoogleSignIn(scopes: ['email', 'profile']);
    return _googleSignIn!;
  }

  /// Get current user
  User? get currentUser => _supabase.auth.currentUser;

  /// Check if user is logged in
  bool get isLoggedIn => currentUser != null;

  bool _isGuest = false;

  /// True when the user explicitly chose local-only Guest Mode for this session.
  bool get isGuest => _isGuest && !isLoggedIn;

  static const String _guestPrefKey = 'guest_mode';

  /// Chosen once, remembered: Guest Mode survives closing the app, so people
  /// who keep everything on their phone are not sent to the sign-in screen
  /// on every start. Signing in or out clears it.
  void enterGuestMode() {
    _isGuest = true;
    _persistGuest(true);
  }

  void exitGuestMode() {
    _isGuest = false;
    _persistGuest(false);
  }

  /// Reads the remembered choice. Call once at start-up, before routing.
  Future<void> loadGuestMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isGuest = prefs.getBool(_guestPrefKey) ?? false;
    } catch (_) {}
  }

  Future<void> _persistGuest(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_guestPrefKey, value);
    } catch (_) {}
  }

  /// Get current user ID (fallback to 'local_user' if not logged in)
  String get userId => currentUser?.id ?? 'local_user';

  /// Get current user email
  String? get userEmail => currentUser?.email;

  /// Get current user display name
  String? get userName =>
      currentUser?.userMetadata?['full_name'] ??
      currentUser?.email?.split('@')[0];

  /// Listen to auth state changes
  Stream<AuthState> get authStateChanges => _supabase.auth.onAuthStateChange;

  /// Sign up with email and password
  Future<AuthResponse> signUpWithEmail({
    required String email,
    required String password,
    String? fullName,
  }) async {
    try {
      final response = await _supabase.auth.signUp(
        email: email,
        password: password,
        data: fullName != null ? {'full_name': fullName} : null,
        emailRedirectTo: null, // For web redirect after verification
      );

      if (response.user != null) {
        exitGuestMode();
        await _saveUserIdLocally(response.user!.id);
        // Create a row in the public.users table so sync/queries work
        await _ensureUserProfile(response.user!.id, email, fullName);
      }

      return response;
    } catch (e) {
      rethrow;
    }
  }

  /// Resend email confirmation
  Future<void> resendEmailConfirmation(String email) async {
    try {
      await _supabase.auth.resend(type: OtpType.signup, email: email);
    } catch (e) {
      rethrow;
    }
  }

  /// Sign in with email and password
  Future<AuthResponse> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      // Check if switching to a different user
      final previousUserId = await getLocalUserId();

      final response = await _supabase.auth.signInWithPassword(
        email: email,
        password: password,
      );

      if (response.user != null) {
        exitGuestMode();
        final newUserId = response.user!.id;

        // CRITICAL: Clear local DB if switching to different user
        if (previousUserId != null && previousUserId != newUserId) {
          AppLogger.info(
            '🔄 Detected user switch: $previousUserId -> $newUserId',
          );
          AppLogger.info('🗑️  Clearing local data from previous user...');
          await DBService.instance.clearAllLocalData();
          // CRITICAL: Reset lastSync when switching users to force full sync
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('sync_last_at');
          AppLogger.info('🔄 Reset lastSync for full re-sync');
        }

        await _saveUserIdLocally(newUserId);
        await _restoreSavedPersonalData(newUserId);
        // Ensure public.users row exists (in case signup happened before we added this)
        await _ensureUserProfile(newUserId, email, null);

        // CRITICAL: Trigger sync immediately after login to fetch user data
        AppLogger.info('🔄 Syncing user data from cloud...');
        try {
          await SyncService.instance.syncAll();
          AppLogger.info('✅ Initial sync completed');
        } catch (e) {
          AppLogger.info('⚠️  Initial sync failed: $e');
          // Don't block login if sync fails
        }
      }

      return response;
    } catch (e) {
      rethrow;
    }
  }

  /// Sign in with Google
  Future<AuthResponse?> signInWithGoogle() async {
    try {
      // Check if switching to a different user
      final previousUserId = await getLocalUserId();

      // Sign out first to ensure clean state
      await googleSignIn.signOut();

      // Trigger Google Sign In
      final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        // User cancelled the sign-in
        return null;
      }

      // Get Google Auth tokens
      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final String? idToken = googleAuth.idToken;
      final String? accessToken = googleAuth.accessToken;

      if (idToken == null) {
        throw Exception('Google Sign In failed: No ID token');
      }

      // Sign in to Supabase with Google credentials
      final response = await _supabase.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: accessToken,
      );

      if (response.user != null) {
        exitGuestMode();
        final newUserId = response.user!.id;

        // CRITICAL: Clear local DB if switching to different user
        if (previousUserId != null && previousUserId != newUserId) {
          AppLogger.info(
            '🔄 Detected user switch: $previousUserId -> $newUserId',
          );
          AppLogger.info('🗑️  Clearing local data from previous user...');
          await DBService.instance.clearAllLocalData();
          // CRITICAL: Reset lastSync when switching users to force full sync
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('sync_last_at');
          AppLogger.info('🔄 Reset lastSync for full re-sync');
        }

        await _saveUserIdLocally(newUserId);
        await _restoreSavedPersonalData(newUserId);
        // Ensure public.users row exists for Google sign-in too
        await _ensureUserProfile(
          newUserId,
          response.user!.email,
          response.user!.userMetadata?['full_name'] as String?,
        );

        // CRITICAL: Trigger sync immediately after login to fetch user data
        AppLogger.info('🔄 Syncing user data from cloud...');
        try {
          await SyncService.instance.syncAll();
          AppLogger.info('✅ Initial sync completed');
        } catch (e) {
          AppLogger.info('⚠️  Initial sync failed: $e');
          // Don't block login if sync fails
        }
      }

      return response;
    } catch (e) {
      // Clean up on error
      await googleSignIn.signOut();
      rethrow;
    }
  }

  /// Brings back the personal entries saved on this phone at the last logout.
  Future<void> _restoreSavedPersonalData(String userId) async {
    try {
      await BackupService.instance.restorePersonalSnapshot(userId);
    } catch (e) {
      // The saved copy stays on the phone, so the next login tries again.
      AppLogger.info('⚠️  Could not restore saved personal data: $e');
    }
  }

  /// Sign out. With [keepPersonalData], the user's personal entries (never
  /// uploaded) are first saved on this phone and restored at the next login;
  /// if that save fails the sign out stops, so nothing is cleared unsaved.
  /// Without it, personal entries are deleted for good.
  Future<void> signOut({bool keepPersonalData = false}) async {
    exitGuestMode();
    try {
      final userId = _supabase.auth.currentUser?.id ?? await getLocalUserId();
      if (userId != null) {
        if (keepPersonalData) {
          await BackupService.instance.savePersonalSnapshot(userId);
        } else {
          await BackupService.instance.deletePersonalSnapshot(userId);
        }
      }

      // Attempt best-effort sync before signing out so local changes are pushed
      try {
        AppLogger.info('🔄 Attempting final sync before sign out...');
        await SyncService.instance.syncAll().timeout(
          const Duration(seconds: 8),
        );
        AppLogger.info('✅ Final sync completed');
      } catch (syncErr) {
        AppLogger.info('⚠️  Final sync failed (continuing sign out): $syncErr');
      }

      // Sign out from Google if signed in via Google
      if (await googleSignIn.isSignedIn()) {
        await googleSignIn.signOut();
      }
      // Sign out from Supabase
      await _supabase.auth.signOut();

      // CRITICAL: Clear all local data on logout
      await _clearSessionState();
    } catch (e) {
      rethrow;
    }
  }

  Future<void> _clearSessionState() async {
    try {
      await RealtimeSyncService.instance.unsubscribeAll();
    } catch (_) {}
    AppLogger.info('🗑️  Clearing all local data on logout...');
    await DBService.instance.clearAllLocalData();

    // Reset sync timestamp so re-login triggers a fresh full download
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('sync_last_at', 0);

    // Clear local storage and active space selection
    await _clearUserIdLocally();
    await ActiveSpace.instance.select(null);
  }

  /// Reset password (send reset email)
  Future<void> resetPassword(String email) async {
    try {
      await _supabase.auth.resetPasswordForEmail(email);
    } catch (e) {
      rethrow;
    }
  }

  // ---- Password reset with a typed code (no email link) ----
  // The Supabase "Reset Password" email template must contain {{ .Token }}.

  /// Step 1: email a one-time code to [email].
  Future<void> requestPasswordResetCode(String email) =>
      _supabase.auth.resetPasswordForEmail(email.trim());

  /// Step 2: check the code. This opens a short-lived session that is only
  /// meant for step 3.
  Future<void> verifyPasswordResetCode({
    required String email,
    required String code,
  }) async {
    final res = await _supabase.auth.verifyOTP(
      email: email.trim(),
      token: code.trim(),
      type: OtpType.recovery,
    );
    if (res.session == null) {
      throw const AuthException('Token has expired or is invalid');
    }
  }

  /// Step 3: set the new password in that session.
  Future<void> updatePassword(String newPassword) async {
    await _supabase.auth.updateUser(UserAttributes(password: newPassword));
  }

  /// Ends only the auth session. Unlike [signOut] this does not sync or wipe
  /// local data: the user is sent to the normal login, which handles both.
  Future<void> endAuthSession() => _supabase.auth.signOut();

  /// Update user profile
  Future<UserResponse> updateProfile({
    String? fullName,
    String? avatarUrl,
  }) async {
    try {
      final Map<String, dynamic> data = {};
      if (fullName != null) data['full_name'] = fullName;
      if (avatarUrl != null) data['avatar_url'] = avatarUrl;

      final response = await _supabase.auth.updateUser(
        UserAttributes(data: data),
      );

      return response;
    } catch (e) {
      rethrow;
    }
  }

  /// Update email (Supabase will send confirmation if enabled)
  Future<UserResponse> updateEmail(String email) async {
    try {
      final response = await _supabase.auth.updateUser(
        UserAttributes(email: email),
      );
      return response;
    } catch (e) {
      rethrow;
    }
  }

  /// Save user ID to local storage for offline usage
  Future<void> _saveUserIdLocally(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('current_user_id', userId);
    } catch (e) {
      // Non-critical error, just log
      AppLogger.info('Failed to save user ID locally: $e');
    }
  }

  /// Ensure user profile row exists in public.users table
  Future<void> _ensureUserProfile(
    String userId,
    String? email,
    String? fullName,
  ) async {
    try {
      // Upsert so it works for both new signups and existing users
      await _supabase.from('users').upsert({
        'id': userId,
        'email': email,
        'full_name': fullName,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'id');
    } catch (e) {
      // Non-critical: don't block auth flow
      AppLogger.info('Failed to ensure user profile: $e');
    }
  }

  /// Clear user ID from local storage
  Future<void> _clearUserIdLocally() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('current_user_id');
    } catch (e) {
      AppLogger.info('Failed to clear user ID locally: $e');
    }
  }

  /// Get locally saved user ID (for offline mode)
  Future<String?> getLocalUserId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('current_user_id');
    } catch (e) {
      return null;
    }
  }

  /// Permanently delete the signed-in user's cloud account and local data.
  Future<void> deleteAccount() async {
    final user = _supabase.auth.currentUser;
    if (user == null) {
      throw AuthException(
        tr(
          'Silakan login kembali sebelum menghapus akun',
          'Please sign in again before deleting your account',
        ),
      );
    }

    final session = _supabase.auth.currentSession;
    if (session == null || session.isExpired) {
      await _supabase.auth.refreshSession();
    }

    final res = await _supabase.functions.invoke(
      'delete-user',
      method: HttpMethod.post,
    );
    if (res.status < 200 || res.status >= 300) {
      throw Exception(
        tr(
          'Gagal menghapus akun di server (${res.status})',
          'Could not delete the account on the server (${res.status})',
        ),
      );
    }

    // The account is gone, so its encryption keys on this phone are useless.
    await E2ee.wipe();
    await BackupService.instance.deletePersonalSnapshot(user.id);
    if (await googleSignIn.isSignedIn()) {
      await googleSignIn.signOut();
    }
    try {
      await _supabase.auth.signOut();
    } catch (_) {
      // Server-side deletion already invalidated the user's remote session.
    }
    await _clearSessionState();
  }

  /// Check if email is available (not already registered)
  /// Update password using reset token (from email link)
  Future<void> updatePasswordWithToken({
    required String token,
    required String newPassword,
  }) async {
    try {
      // Verify the token and update password
      final response = await _supabase.auth.verifyOTP(
        token: token,
        type: OtpType.recovery,
      );

      if (response.session == null) {
        throw Exception(
          tr(
            'Token tidak valid atau kadaluarsa',
            'The code is invalid or has expired',
          ),
        );
      }

      // Update the password with verified session
      await _supabase.auth.updateUser(UserAttributes(password: newPassword));
    } catch (e) {
      rethrow;
    }
  }

  Future<bool> isEmailAvailable(String email) async {
    try {
      // This is a workaround - try to sign in with wrong password
      // If email doesn't exist, we'll get "Invalid login credentials"
      // If email exists, we'll get the same error but that's expected
      // A better way is to use Supabase Function

      // For now, return true (let signup handle the error)
      return true;
    } catch (e) {
      return true;
    }
  }
}
