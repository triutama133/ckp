import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:app_links/app_links.dart';
import 'package:catatan_keuangan_pintar/services/invite_link.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'dart:ui' as ui;
import 'dart:async';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/screens/quick_add_screen.dart';
import 'package:catatan_keuangan_pintar/core/routing/app_router.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/supabase_init.dart';
import 'package:catatan_keuangan_pintar/services/push_service.dart';
import 'package:catatan_keuangan_pintar/services/notification_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/services/share_import_service.dart';
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/services/home_widget_service.dart';
import 'package:catatan_keuangan_pintar/screens/app_lock_screen.dart';
import 'package:catatan_keuangan_pintar/services/app_lock_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/theme_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_service.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'firebase_options.dart';

bool _isTransientNetworkError(Object error) {
  final s = error.toString().toLowerCase();
  return s.contains('failed host lookup') ||
      s.contains('socketexception') ||
      s.contains('network is unreachable') ||
      s.contains('connection closed before full header was received') ||
      s.contains('authretryablefetchexception');
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  AppLogger.info('📩 BG message: ${message.messageId}');
}

/// Entry point of the see-through popup the home-screen widget opens
/// (`QuickAddActivity`). It never starts the full app.
@pragma('vm:entry-point')
Future<void> quickAddMain() => runQuickAdd();

Future<void> main() async {
  // Logs include user IDs, emails and sync payloads; keep them out of
  // release builds (visible via logcat / Console otherwise).
  if (kReleaseMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  // Add error boundary for startup errors
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      String? initError;

      try {
        AppLogger.info('🚀 Starting app initialization...');

        // First of all: an app lock that is on starts locked, whatever else
        // fails to start.
        await AppLockService.instance.load();

        // Load public client config (.env.client); privileged keys never ship
        AppLogger.info('📁 Loading .env.client...');
        await dotenv.load(fileName: ".env.client");
        AppLogger.info('✅ .env.client loaded');

        // Decide which features a new install shows. This must run before the
        // local database is first opened: an existing database means an
        // existing install, which keeps every feature on.
        await FeatureVisibility.instance.load();
        await CashflowService.instance.ensureLoaded();

        // Initialize date formatting for the device locale (required by intl DateFormat)
        // Get device locale (e.g. 'id_ID' or 'en_US') and initialize its date symbols.
        final deviceLocale = ui.PlatformDispatcher.instance.locale.toString();
        if (deviceLocale.isNotEmpty) {
          try {
            await initializeDateFormatting(deviceLocale);
            Intl.defaultLocale = deviceLocale;
          } catch (_) {
            // ignore and fall back to 'id_ID'
          }
        }

        // Ensure Indonesian and English locales are available as fallbacks
        try {
          await initializeDateFormatting('id_ID');
          await initializeDateFormatting('en_US');
        } catch (_) {}

        // Initialize Supabase with credentials from .env.client
        AppLogger.info('🔗 Initializing Supabase...');
        await initSupabase();
        AppLogger.info('✅ Supabase initialized');

        // CRITICAL: Enable Supabase remote mode for GroupService
        // This enables email display, invite by email, and cloud sync
        GroupService.instance.useRemote = true;
        GroupService.instance.provider = 'supabase';
        AppLogger.info('✅ Supabase remote mode enabled for GroupService');

        // Initialize Firebase (required for push notifications)
        AppLogger.info('🔥 Initializing Firebase...');
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        AppLogger.info('✅ Firebase Core initialized');
        FirebaseMessaging.onBackgroundMessage(
          _firebaseMessagingBackgroundHandler,
        );

        // Initialize push notifications (non-critical, continue if fails)
        try {
          AppLogger.info('📲 Initializing push notifications...');
          await PushService.instance.initialize();
          AppLogger.info('✅ Push notifications initialized');
        } catch (e) {
          AppLogger.info('⚠️  Push notifications failed (non-critical): $e');
          // Continue app initialization even if push fails
        }

        // Tapping a notification opens the relevant screen.
        PushService.instance.setTapHandler((data) {
          final type = data['type']?.toString();
          if (type == QuickReplyNotificationService.categoryId) {
            AppRouter.router.push('/chat');
            return;
          }
          AppRouter.router.push(
            type == 'group_transaction' ? '/transactions' : '/notifications',
          );
        });

        // Initialize local smart notification service (insights & scheduling)
        AppLogger.info('🔔 Initializing notifications...');
        await SmartNotificationService.instance.initialize();
        AppLogger.info('✅ Notifications initialized');

        // Initialize auto-sync service (offline-first with cloud backup)
        AppLogger.info('🔄 Initializing auto-sync...');
        await AutoSyncService.instance.initialize();
        AppLogger.info('✅ Auto-sync initialized');

        // Initialize realtime sync (push-based updates from other group members)
        AppLogger.info('📡 Initializing realtime sync...');
        try {
          await RealtimeSyncService.instance.initialize();
          AppLogger.info('✅ Realtime sync initialized');
        } catch (e) {
          AppLogger.info('⚠️  Realtime sync failed (non-critical): $e');
        }

        // Recalculate account balances to fix any drift
        try {
          await DBService.instance.recalculateAccountBalances();
        } catch (e) {
          AppLogger.info('⚠️  Balance recalc failed (non-critical): $e');
        }

        // Teach Chat from the history already on this phone (runs once).
        unawaited(
          ChatMemoryStore.instance.backfill(
            () => DBService.instance.getRecentTransactions(400, groupId: 'all'),
          ),
        );

        // Every tab starts on the same "Dicatat ke" choice.
        await ActiveSpace.instance.load();
        await ThemeService.instance.load();
        await LocaleService.instance.load();
        await CurrencyService.instance.load();
        await FxService.instance.load();
        unawaited(
          QuickReplyNotificationService.instance
              .syncNotificationVisibilityIfEnabled()
              .catchError((_) {}),
        );
        unawaited(ShareImportService.instance.initialize().catchError((_) {}));
        unawaited(
          DetectedTransactionService.instance.initialize().catchError((_) {}),
        );
        unawaited(HomeWidgetService.instance.initialize().catchError((_) {}));

        try {
          await RecurringService.instance.processDueAutoEntries();
        } catch (e) {
          AppLogger.info(
            '⚠️  Recurring auto-entries failed (non-critical): $e',
          );
        }

        AppLogger.info('✅ App initialization complete!');
      } catch (e, stackTrace) {
        initError = 'Initialization Error:\n$e\n\nStack:\n$stackTrace';
        AppLogger.info('❌ INIT ERROR: $initError');
        // Don't rethrow - let the app show the error screen
      }

      runApp(MyApp(initError: initError));
    },
    (error, stack) {
      if (_isTransientNetworkError(error)) {
        AppLogger.info('🌐 Transient network error (ignored): $error');
        return;
      }
      AppLogger.info('❌ UNCAUGHT ERROR: $error');
      AppLogger.info('Stack: $stack');
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        if (!kReleaseMode) parent.print(zone, line);
      },
    ),
  );
}

class MyApp extends StatefulWidget {
  final String? initError;

  const MyApp({super.key, this.initError});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  StreamSubscription<Uri>? _linkSub;

  /// Invite links (`ckp://invite?token=…`) open the join screen.
  Future<void> _listenForInviteLinks() async {
    try {
      final links = AppLinks();
      final first = await links.getInitialLink();
      if (first != null) _handleLink(first);
      _linkSub = links.uriLinkStream.listen(
        _handleLink,
        onError: (Object e) => AppLogger.info('❌ Link error: $e'),
      );
    } catch (e) {
      AppLogger.info('❌ Could not listen for links: $e');
    }
  }

  void _handleLink(Uri uri) {
    final token = inviteTokenFrom(uri);
    if (token == null) return;
    PendingInvite.set(token);
    // Already past the splash: re-visit Home so the router hands the code over.
    // On a cold start the splash reaches Home by itself, which does the same.
    final path = AppRouter.router.routeInformationProvider.value.uri.path;
    if (path != '/') AppRouter.router.go('/home');
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _listenForInviteLinks();
    var workerFlag = '';
    try {
      workerFlag = dotenv.env['ENABLE_CLIENT_REALTIME_WORKER'] ?? '';
    } catch (_) {
      // In widget tests dotenv may not be initialized yet.
    }
    final enableClientWorker = workerFlag.toLowerCase() == 'true';
    if (enableClientWorker) {
      _startRealtimeWorker(); // Optional fallback worker trigger
    } else {
      AppLogger.info(
        'ℹ️ Client realtime worker trigger disabled (ENABLE_CLIENT_REALTIME_WORKER != true)',
      );
    }
  }

  void _startRealtimeWorker() {
    // Start a timer that invokes the Edge Function every 2 minutes
    // This polls the realtime_outbox table and broadcasts messages to other users

    AppLogger.info('⏰ Setting up realtime worker timer (every 2 minutes)');

    // Invoke immediately on startup
    _invokeRealtimeWorker();

    // Then invoke every 2 minutes
    Timer.periodic(const Duration(minutes: 2), (_) {
      _invokeRealtimeWorker();
    });
  }

  void _invokeRealtimeWorker() async {
    try {
      // Ensure session is valid before invoking Edge Function
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) return;
      if (session.isExpired) {
        await Supabase.instance.client.auth.refreshSession();
      }

      final timestamp = DateTime.now().toUtc().toIso8601String();
      AppLogger.info('⏳ [$timestamp] Invoking realtime worker...');

      await Supabase.instance.client.functions.invoke(
        'realtime-outbox-worker',
        method: HttpMethod.post,
      );

      final timestamp2 = DateTime.now().toUtc().toIso8601String();
      AppLogger.info('✅ [$timestamp2] Realtime worker completed successfully');
    } catch (e) {
      final timestamp = DateTime.now().toUtc().toIso8601String();
      if (e is FunctionException && e.status == 401) {
        AppLogger.info(
          '⚠️  [$timestamp] Realtime worker unauthorized (401). This is non-fatal.',
        );
        AppLogger.info(
          '   Edge function may require a valid auth/session token for invoke.',
        );
        AppLogger.info(
          '   If needed, keep worker on scheduled trigger and skip client invoke.',
        );
      } else if (e.toString().contains('401')) {
        AppLogger.info(
          '⚠️  [$timestamp] Worker attempt returned 401 - SERVICE_ROLE_KEY may not be configured in Edge Functions',
        );
        AppLogger.info(
          '   Tip: Go to Supabase > Settings > Edge Functions > Environment Variables',
        );
        AppLogger.info(
          '   Set: SUPABASE_SERVICE_ROLE_KEY = your-service-role-key',
        );
      } else {
        AppLogger.info('❌ [$timestamp] Realtime worker error: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Show error screen if initialization failed
    if (widget.initError != null) {
      return MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          backgroundColor: Colors.red[50],
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 48),
                  const SizedBox(height: 16),
                  const Text(
                    'App Initialization Failed',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.red,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Text(
                        widget.initError!,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        ThemeService.instance.mode,
        LocaleService.instance.choice,
        CurrencyService.instance.spec,
      ]),
      builder: (context, _) => _app(
        ThemeService.instance.mode.value,
        LocaleService.instance.materialLocale,
      ),
    );
  }

  Widget _app(ThemeMode mode, Locale? appLocale) {
    return MaterialApp.router(
      title: 'CoinVlo',
      debugShowCheckedModeBanner: false,
      routerConfig: AppRouter.router,
      locale: appLocale,
      builder: (context, child) {
        return AppLockGate(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en', ''), Locale('id', '')],
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: mode,
    );
  }
}
