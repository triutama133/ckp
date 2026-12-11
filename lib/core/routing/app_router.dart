import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/screens/splash_screen.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/screens/login_screen.dart';
import 'package:catatan_keuangan_pintar/screens/register_screen.dart';
import 'package:catatan_keuangan_pintar/screens/forgot_password_screen.dart';
import 'package:catatan_keuangan_pintar/screens/home_screen.dart';
import 'package:catatan_keuangan_pintar/screens/dashboard_screen.dart';
import 'package:catatan_keuangan_pintar/screens/chat_screen.dart';
import 'package:catatan_keuangan_pintar/screens/manual_transaction_screen.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/screens/accounts_screen.dart';
import 'package:catatan_keuangan_pintar/screens/budgets_screen.dart';
import 'package:catatan_keuangan_pintar/screens/recurring_screen.dart';
import 'package:catatan_keuangan_pintar/screens/categories_screen.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/screens/gold_savings_screen.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:catatan_keuangan_pintar/services/invite_link.dart';
import 'package:catatan_keuangan_pintar/screens/accept_invite.dart';
import 'package:catatan_keuangan_pintar/screens/notifications_screen.dart';
import 'package:catatan_keuangan_pintar/screens/settings_screen.dart';
import 'package:catatan_keuangan_pintar/screens/sync_settings_screen.dart';
import 'package:catatan_keuangan_pintar/screens/pending_changes_screen.dart';

/// Application routing configuration using GoRouter
/// Provides declarative routing with deep-link support
class AppRouter {
  static final _AuthRefresh _authRefresh = _AuthRefresh();

  static final GoRouter router = GoRouter(
    debugLogDiagnostics: true,
    // Re-run the redirect whenever the session changes, so an expired or
    // revoked session sends the person to Login instead of leaving them on a
    // screen that can no longer sync.
    refreshListenable: _authRefresh,
    initialLocation: '/',
    routes: [
      // Splash & Auth Routes
      GoRoute(
        path: '/',
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        name: 'forgot-password',
        builder: (context, state) =>
            ForgotPasswordScreen(initialEmail: state.extra as String?),
      ),
      // Main App Routes
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/dashboard',
        name: 'dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/chat',
        name: 'chat',
        builder: (context, state) => const ChatScreen(),
      ),
      GoRoute(
        path: '/manual-transaction',
        name: 'manual-transaction',
        builder: (context, state) => const ManualTransactionScreen(),
      ),

      // Financial Management Routes
      GoRoute(
        path: '/transactions',
        name: 'transactions',
        builder: (context, state) => const TransactionHistoryScreen(),
      ),
      GoRoute(
        path: '/accounts',
        name: 'accounts',
        builder: (context, state) => const AccountsScreen(),
      ),
      GoRoute(
        path: '/categories',
        name: 'categories',
        builder: (context, state) => const CategoriesScreen(),
      ),
      GoRoute(
        path: '/goals',
        name: 'goals',
        builder: (context, state) => const GoalsScreen(),
      ),
      GoRoute(
        path: '/budgets',
        name: 'budgets',
        builder: (context, state) => const BudgetsScreen(),
      ),
      GoRoute(
        path: '/recurring',
        name: 'recurring',
        builder: (context, state) => const RecurringScreen(),
      ),
      GoRoute(
        path: '/gold-savings',
        name: 'gold-savings',
        builder: (context, state) => const GoldSavingsScreen(),
      ),

      // Group & Collaboration Routes
      GoRoute(
        path: '/group-settings',
        name: 'group-settings',
        builder: (context, state) {
          final groupId = state.uri.queryParameters['groupId'] ?? '';
          return GroupSettingsScreen(groupId: groupId);
        },
      ),
      GoRoute(
        path: '/accept-invite',
        name: 'accept-invite',
        builder: (context, state) => AcceptInviteScreen(
          initialToken: state.uri.queryParameters['token'],
        ),
      ),

      // Settings & System Routes
      GoRoute(
        path: '/notifications',
        name: 'notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/sync-settings',
        name: 'sync-settings',
        builder: (context, state) => const SyncSettingsScreen(),
      ),
      GoRoute(
        path: '/pending-changes',
        name: 'pending-changes',
        builder: (context, state) => const PendingChangesScreen(),
      ),
    ],

    // Error handling
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.red),
            const SizedBox(height: 16),
            Text(
              tr('Halaman tidak ditemukan', 'Page not found'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Path: ${state.uri.path}',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => context.go('/'),
              child: Text(tr('Kembali ke Home', 'Back to Home')),
            ),
          ],
        ),
      ),
    ),

    // Redirect logic (optional - can be used for auth guards)
    redirect: (context, state) => resolveRedirect(
      isLoggedIn: AuthService.instance.isLoggedIn,
      isGuest: AuthService.instance.isGuest,
      location: state.matchedLocation,
    ),
  );

  /// Pure redirect decision helper used by [router].
  static String? resolveRedirect({
    required bool isLoggedIn,
    required bool isGuest,
    required String location,
    String? Function()? takePendingInvite,
  }) {
    final canEnterApp = isLoggedIn || isGuest;
    final isAuthRoute =
        location == '/login' ||
        location == '/register' ||
        location == '/forgot-password';

    // Keep splash accessible while app decides initial state.
    if (location == '/') return null;

    if (!canEnterApp && !isAuthRoute) return '/login';
    // An invite link opened the app: show the join screen once the person
    // is logged in and lands on Home.
    if (isLoggedIn && location == '/home') {
      final invite = (takePendingInvite ?? PendingInvite.take)();
      if (invite != null) {
        return '/accept-invite?token=${Uri.encodeQueryComponent(invite)}';
      }
    }
    // A logged-in user may open the reset flow from Settings.
    if (isLoggedIn && isAuthRoute && location != '/forgot-password') {
      return '/home';
    }

    return null;
  }
}

/// Tells the router when the auth session changes. Safe when Supabase is not
/// initialised (unit tests): it then simply never notifies.
class _AuthRefresh extends ChangeNotifier {
  StreamSubscription<dynamic>? _sub;

  _AuthRefresh() {
    try {
      _sub = AuthService.instance.authStateChanges.listen((_) {
        notifyListeners();
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
