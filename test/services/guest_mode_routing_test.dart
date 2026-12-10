import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/core/routing/app_router.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  tearDown(() {
    AuthService.instance.exitGuestMode();
  });

  test('AuthService toggles Guest Mode cleanly when logged out', () {
    expect(AuthService.instance.isLoggedIn, isFalse);
    expect(AuthService.instance.isGuest, isFalse);

    AuthService.instance.enterGuestMode();
    expect(AuthService.instance.isGuest, isTrue);

    AuthService.instance.exitGuestMode();
    expect(AuthService.instance.isGuest, isFalse);
  });

  test('Guest Mode is remembered across app starts', () async {
    SharedPreferences.setMockInitialValues({});
    AuthService.instance.enterGuestMode();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // A new start: the flag in memory is gone, the saved choice is read back.
    AuthService.instance.exitGuestMode();
    SharedPreferences.setMockInitialValues({'guest_mode': true});
    await AuthService.instance.loadGuestMode();
    expect(AuthService.instance.isGuest, isTrue);

    SharedPreferences.setMockInitialValues({});
    await AuthService.instance.loadGuestMode();
    expect(AuthService.instance.isGuest, isFalse);
  });

  test('AppRouter.resolveRedirect enforces auth unless guest or logged in', () {
    // Unauthenticated & not guest: protected routes go to /login; auth & splash stay.
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: false,
        isGuest: false,
        location: '/home',
      ),
      '/login',
    );
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: false,
        isGuest: false,
        location: '/',
      ),
      isNull,
    );
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: false,
        isGuest: false,
        location: '/login',
      ),
      isNull,
    );

    // Guest mode: allowed into /home and inner routes, stays on /login if navigating there.
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: false,
        isGuest: true,
        location: '/home',
      ),
      isNull,
    );
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: false,
        isGuest: true,
        location: '/login',
      ),
      isNull,
    );

    // Logged in: auth routes redirect to /home except /forgot-password; pending invite triggers on /home.
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: true,
        isGuest: false,
        location: '/login',
      ),
      '/home',
    );
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: true,
        isGuest: false,
        location: '/forgot-password',
      ),
      isNull,
    );
    expect(
      AppRouter.resolveRedirect(
        isLoggedIn: true,
        isGuest: false,
        location: '/home',
        takePendingInvite: () => 'tok_123',
      ),
      '/accept-invite?token=tok_123',
    );
  });
}
