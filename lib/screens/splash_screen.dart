import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/core/theme/brand.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: const Interval(0.0, 0.6, curve: Curves.easeIn),
      ),
    );

    _scaleAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: const Interval(0.0, 0.6, curve: Curves.easeOutBack),
      ),
    );

    _animationController.forward();

    // Route as soon as the first frame is up; auth state is already loaded
    // by Supabase.initialize in main(), so there is nothing to wait for.
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkAuthState());
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _checkAuthState() async {
    try {
      AppLogger.info('🔍 Starting auth state check...');

      if (!mounted) {
        AppLogger.info('❌ Not mounted, returning');
        return;
      }

      AppLogger.info('🔍 Checking if user is logged in...');
      // Check if user is logged in
      await AuthService.instance.loadGuestMode();
      final isLoggedIn = AuthService.instance.isLoggedIn;
      final isGuest = AuthService.instance.isGuest;
      AppLogger.info('🔍 isLoggedIn: $isLoggedIn');

      if (mounted) {
        if (isLoggedIn || isGuest) {
          AppLogger.info('🔍 User is logged in, navigating to HomeScreen');
          // User is logged in, go to home
          context.go('/home');
        } else {
          AppLogger.info('🔍 User not logged in, navigating to LoginScreen');
          // User not logged in, go to login
          context.go('/login');
        }
      } else {
        AppLogger.info('❌ Not mounted after auth check');
      }
    } catch (e, stackTrace) {
      AppLogger.info('❌ Error in _checkAuthState: $e');
      AppLogger.info('Stack trace: $stackTrace');

      // Navigate to login on error
      if (mounted) {
        context.go('/login');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: CoinVloBrand.emerald,
        child: Center(
          child: AnimatedBuilder(
            animation: _animationController,
            builder: (context, child) {
              return FadeTransition(
                opacity: _fadeAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // App Icon
                      const CoinVloLogo.mark(size: 132, onBrandGradient: true),
                      const SizedBox(height: 24),

                      // App Name
                      const Text(
                        'CoinVlo',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),

                      // Tagline
                      Text(
                        tr(
                          'Kelola keuangan dengan mudah',
                          'Track money effortlessly',
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          letterSpacing: 0.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 48),

                      // Loading Indicator
                      const SizedBox(
                        width: 40,
                        height: 40,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
