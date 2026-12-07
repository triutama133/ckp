import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/screens/categories_screen.dart';
import 'package:catatan_keuangan_pintar/screens/chat_screen.dart';
import 'package:catatan_keuangan_pintar/screens/dashboard_screen.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/screens/accounts_screen.dart';
import 'package:catatan_keuangan_pintar/screens/manual_transaction_screen.dart';
import 'package:catatan_keuangan_pintar/screens/notifications_screen.dart';
import 'package:catatan_keuangan_pintar/screens/settings_screen.dart';
import 'package:catatan_keuangan_pintar/screens/sync_settings_screen.dart';
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/screens/gold_savings_screen.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/services/onboarding_service.dart';
import 'package:catatan_keuangan_pintar/services/invitation_handler.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/feature_hint.dart';
import 'package:catatan_keuangan_pintar/widgets/logout_data_warning.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:catatan_keuangan_pintar/services/fasttext_service.dart';
import 'package:showcaseview/showcaseview.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _selected = 0; // 0 dashboard, 1 chat, 2 manual, 3 more

  /// Tabs opened at least once. Chat and Manual load their data in
  /// initState, so they are built on first visit instead of at launch.
  final Set<int> _visited = {0, 3};
  int _dashboardRefreshKey = 0;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  DateTime? _lastResumeSyncAt;
  bool _resumeSyncInFlight = false;
  BuildContext? _showcaseContext;
  bool _interactiveTourPending = false;
  bool _interactiveTourStarted = false;

  final GlobalKey _dashboardTabShowcaseKey = GlobalKey();
  final GlobalKey _chatTabShowcaseKey = GlobalKey();
  final GlobalKey _manualTabShowcaseKey = GlobalKey();
  final GlobalKey _moreTabShowcaseKey = GlobalKey();
  final GlobalKey _goalsShowcaseKey = GlobalKey();
  final GlobalKey _accountsShowcaseKey = GlobalKey();
  final GlobalKey _categoriesShowcaseKey = GlobalKey();
  final GlobalKey _historyShowcaseKey = GlobalKey();
  final GlobalKey _goldShowcaseKey = GlobalKey();
  final GlobalKey _notificationsShowcaseKey = GlobalKey();
  final GlobalKey _syncShowcaseKey = GlobalKey();
  final GlobalKey _settingsShowcaseKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ensureRulesLoaded();

    // Start auto-sync timer
    SyncService.instance.startAutoSyncFromPrefs();

    // CRITICAL: Trigger immediate sync on app start to ensure latest data
    _performInitialSync();

    // Listen for connectivity changes
    _connSub = Connectivity().onConnectivityChanged.listen((results) async {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) {
        try {
          await SyncService.instance.syncAll();
        } catch (_) {}
      }
    });
  }

  Future<void> _performInitialSync() async {
    // Run sync in background without blocking UI
    try {
      await SyncService.instance.syncAll();
      AppLogger.info('✅ Home screen initial sync completed');

      // Check if onboarding is needed (first-time user)
      if (mounted) {
        _checkOnboarding();
      }
    } catch (e) {
      AppLogger.warn('Home screen initial sync failed: $e');
      // Don't show error to user - auto-sync will retry
    }
  }

  Future<void> _checkOnboarding() async {
    final isComplete = await OnboardingService.isOnboardingComplete();
    if (!isComplete && mounted) {
      // Delay to ensure UI is fully rendered
      await Future.delayed(const Duration(milliseconds: 500));
      if (mounted) {
        await OnboardingService.showOnboardingFlow(context);
        // After onboarding, show welcome hints
        if (mounted) {
          await Future.delayed(const Duration(milliseconds: 300));
          if (mounted) {
            await WelcomeHintsDialog.showIfNeeded(context);
          }
        }
      }
    } else {
      // For returning users, still show hints if not shown
      if (mounted) {
        await Future.delayed(const Duration(milliseconds: 500));
        if (mounted) {
          await WelcomeHintsDialog.showIfNeeded(context);
        }
      }
    }

    // Check for pending group invitations
    if (mounted) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (mounted) {
        await InvitationHandler.checkPendingInvitations(context);
      }
    }

    final requested = await TutorialService.instance
        .consumeInteractiveAppTourRequest();
    final completed = await TutorialService.instance
        .hasCompletedInteractiveAppTour();
    if (mounted && (requested || !completed)) {
      _interactiveTourPending = true;
      _scheduleInteractiveTourStart();
    }
  }

  void _scheduleInteractiveTourStart() {
    if (!_interactiveTourPending || _interactiveTourStarted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_interactiveTourPending || _interactiveTourStarted) {
        return;
      }
      final ctx = _showcaseContext;
      if (ctx == null) return;

      _interactiveTourStarted = true;
      _selected = 0;
      setState(() {});

      ShowCaseWidget.of(ctx).startShowCase([
        _dashboardTabShowcaseKey,
        _chatTabShowcaseKey,
        _manualTabShowcaseKey,
        _moreTabShowcaseKey,
        _goalsShowcaseKey,
        _accountsShowcaseKey,
        _categoriesShowcaseKey,
        _historyShowcaseKey,
        _goldShowcaseKey,
        _notificationsShowcaseKey,
        _syncShowcaseKey,
        _settingsShowcaseKey,
      ]);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SyncService.instance.stopAutoSync();
    _connSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncOnResume());
      // Ensure dashboard gets fresh local data after resume (notably on iOS).
      if (mounted) {
        setState(() => _dashboardRefreshKey++);
      }
    }
  }

  Future<void> _syncOnResume() async {
    if (_resumeSyncInFlight) return;
    final now = DateTime.now();
    if (_lastResumeSyncAt != null &&
        now.difference(_lastResumeSyncAt!) < const Duration(seconds: 20)) {
      return;
    }
    _resumeSyncInFlight = true;
    _lastResumeSyncAt = now;
    try {
      await SyncService.instance.syncAll();
      if (mounted) {
        setState(() => _dashboardRefreshKey++);
      }
    } catch (_) {
      // best effort; auto-sync and next resume will retry
    } finally {
      _resumeSyncInFlight = false;
    }
  }

  Future<void> _ensureRulesLoaded() async {
    // copy bundled small rules.asset to app documents so native/Dart loader can use it
    try {
      final dir = await getApplicationDocumentsDirectory();
      final target = File('${dir.path}/fasttext_model.bin');
      if (!await target.exists()) {
        final data = await rootBundle.load('assets/fasttext/rules.model');
        await target.writeAsBytes(data.buffer.asUint8List());
      }
      // ask native side to load model (this will use Kotlin fallback if native missing)
      await FastTextService.instance.loadModel();
    } catch (e) {
      // ignore - rules optional
    }
  }

  Widget _buildMoreScreen() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        Text('Lainnya', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        _MenuCard(
          showcaseKey: _goalsShowcaseKey,
          showcaseTitle: 'Target & Goals',
          showcaseDescription:
              'Atur tujuan keuangan dan pantau progres tabungan Anda.',
          icon: Icons.flag,
          title: 'Target & Goals',
          subtitle: 'Kelola target tabungan Anda',
          color: Colors.purple,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const GoalsScreen()),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _accountsShowcaseKey,
          showcaseTitle: 'Akun & Sumber Dana',
          showcaseDescription: 'Kelola rekening/dompet agar saldo terstruktur.',
          icon: Icons.account_balance_wallet,
          title: 'Akun & Sumber Dana',
          subtitle: 'Kelola rekening dan dompet',
          color: Colors.blue,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AccountsScreen()),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _categoriesShowcaseKey,
          showcaseTitle: 'Kategori',
          showcaseDescription:
              'Atur kategori transaksi agar laporan lebih rapi.',
          icon: Icons.category,
          title: 'Kategori',
          subtitle: 'Kelola kategori transaksi',
          color: Colors.orange,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CategoriesScreen()),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _historyShowcaseKey,
          showcaseTitle: 'Riwayat Transaksi',
          showcaseDescription:
              'Lihat, filter, dan audit transaksi yang sudah tercatat.',
          icon: Icons.receipt_long,
          title: 'Riwayat Transaksi',
          subtitle: 'Lihat & edit data bulanan',
          color: Colors.indigo,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const TransactionHistoryScreen(),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _goldShowcaseKey,
          showcaseTitle: 'Tabungan Emas',
          showcaseDescription:
              'Catat kepemilikan emas dan nilai portofolionya.',
          icon: Icons.star,
          title: 'Tabungan Emas',
          subtitle: 'Kelola emas fisik & cicilan',
          color: Colors.amber,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const GoldSavingsScreen()),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _notificationsShowcaseKey,
          showcaseTitle: 'Notifikasi',
          showcaseDescription: 'Cek update aktivitas grup dan insight penting.',
          icon: Icons.notifications,
          title: 'Notifikasi',
          subtitle: 'Pengingat & saran pintar',
          color: Colors.red,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NotificationsScreen()),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _syncShowcaseKey,
          showcaseTitle: 'Sinkronisasi',
          showcaseDescription:
              'Kelola backup, konflik data, dan force full sync.',
          icon: Icons.sync,
          title: 'Sinkronisasi',
          subtitle: 'Atur konflik & sync data',
          color: Colors.teal,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SyncSettingsScreen()),
            );
          },
        ),
        const SizedBox(height: 8),
        _MenuCard(
          showcaseKey: _settingsShowcaseKey,
          showcaseTitle: 'Pengaturan',
          showcaseDescription: 'Ubah profil, preferensi, dan reset tutorial.',
          icon: Icons.settings,
          title: 'Pengaturan',
          subtitle: 'Pengaturan akun',
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ).then((value) {
              if (value == true && mounted) {
                _interactiveTourPending = true;
                _interactiveTourStarted = false;
                _scheduleInteractiveTourStart();
              }
            });
          },
        ),
        const SizedBox(height: 24),

        // User Info & Logout (if logged in)
        if (AuthService.instance.isLoggedIn) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      child: Text(
                        (AuthService.instance.userName ?? 'U')[0].toUpperCase(),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AuthService.instance.userName ?? 'User',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            AuthService.instance.userEmail ?? '',
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Logout'),
                          content: const Text(
                            'Apakah Anda yakin ingin keluar?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Batal'),
                            ),
                            ElevatedButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Theme.of(
                                  ctx,
                                ).colorScheme.error,
                                foregroundColor: Theme.of(
                                  ctx,
                                ).colorScheme.onError,
                              ),
                              child: const Text('Logout'),
                            ),
                          ],
                        ),
                      );

                      if (confirm == true && mounted) {
                        try {
                          // Personal entries live only on this phone.
                          final dataChoice = await askLogoutDataChoice(context);
                          if (dataChoice == LogoutDataChoice.cancel) return;
                          if (!mounted) return;
                          // Guard: check for pending local changes before logging out
                          final hasPending = await SyncService.instance
                              .hasPendingLocalChanges();
                          if (hasPending && mounted) {
                            final choice = await showDialog<int>(
                              context: context,
                              barrierDismissible: false,
                              builder: (d) => AlertDialog(
                                title: const Text('Perubahan belum tersimpan'),
                                content: const Text(
                                  'Terdapat perubahan lokal yang belum tersinkronisasi ke cloud. Sinkron sekarang atau logout tanpa menyimpan perubahan?',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(d, 2),
                                    child: const Text('Batal'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(d, 1),
                                    child: const Text('Logout saja'),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(d, 0),
                                    child: const Text('Sinkron sekarang'),
                                  ),
                                ],
                              ),
                            );

                            if (choice == null || choice == 2) {
                              // Cancel logout
                              return;
                            }

                            if (choice == 0) {
                              // Sync now, then proceed to logout on success
                              try {
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Menyinkronkan...'),
                                  ),
                                );
                                await SyncService.instance.syncAll();
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Sinkron selesai. Melakukan logout...',
                                    ),
                                  ),
                                );
                              } catch (syncErr) {
                                if (!mounted) return;
                                final forceLogout = await showDialog<bool>(
                                  context: context,
                                  builder: (d) => AlertDialog(
                                    title: const Text('Sinkron gagal'),
                                    content: Text(
                                      'Sinkronisasi gagal: $syncErr\n\nLanjut logout tanpa sinkron?',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(d, false),
                                        child: const Text('Batal'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(d, true),
                                        child: const Text('Logout saja'),
                                      ),
                                    ],
                                  ),
                                );
                                if (forceLogout != true) return;
                              }
                            }
                            // if choice == 1 -> logout anyway
                          }

                          await AuthService.instance.signOut(
                            keepPersonalData:
                                dataChoice == LogoutDataChoice.keep,
                          );
                          if (mounted) {
                            context.go('/login');
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Logout gagal: $e'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      }
                    },
                    icon: const Icon(Icons.logout),
                    label: const Text('Logout'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      side: const BorderSide(color: Colors.red),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // Login prompt for guest users
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.05),
                ],
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.cloud_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Mode Guest',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Text(
                  'Login untuk sinkronisasi data ke cloud dan akses dari berbagai perangkat',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      context.go('/login');
                    },
                    icon: const Icon(Icons.login),
                    label: const Text('Login / Daftar'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(
        refreshTick: _dashboardRefreshKey,
        onNavigateTab: (i) => setState(() {
          _selected = i;
          _visited.add(i);
        }),
      ),
      _visited.contains(1) ? ChatScreen() : const SizedBox.shrink(),
      _visited.contains(2)
          ? const ManualTransactionScreen()
          : const SizedBox.shrink(),
      _buildMoreScreen(),
    ];

    return ShowCaseWidget(
      onFinish: () async {
        _interactiveTourPending = false;
        await TutorialService.instance.markInteractiveAppTourCompleted();
      },
      builder: (showcaseContext) {
        _showcaseContext = showcaseContext;
        _scheduleInteractiveTourStart();
        return Scaffold(
          body: SafeArea(
            child: IndexedStack(index: _selected, children: pages),
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selected,
            onDestinationSelected: (index) => setState(() {
              if (index == 0 && _selected != 0) {
                _dashboardRefreshKey++;
              }
              _selected = index;
              _visited.add(index);
            }),
            destinations: [
              NavigationDestination(
                icon: Showcase(
                  key: _dashboardTabShowcaseKey,
                  title: 'Dashboard',
                  description:
                      'Mulai dari sini untuk melihat ringkasan kondisi keuangan.',
                  child: const Icon(Icons.dashboard_outlined),
                ),
                selectedIcon: const Icon(Icons.dashboard),
                label: 'Dashboard',
              ),
              NavigationDestination(
                icon: Showcase(
                  key: _chatTabShowcaseKey,
                  title: 'Chat',
                  description:
                      'Input transaksi cepat lewat percakapan natural.',
                  child: const Icon(Icons.chat_outlined),
                ),
                selectedIcon: const Icon(Icons.chat),
                label: 'Chat',
              ),
              NavigationDestination(
                icon: Showcase(
                  key: _manualTabShowcaseKey,
                  title: 'Manual',
                  description:
                      'Input transaksi detail, termasuk batch item sekaligus.',
                  child: const Icon(Icons.add_circle_outline),
                ),
                selectedIcon: const Icon(Icons.add_circle),
                label: 'Manual',
              ),
              NavigationDestination(
                icon: Showcase(
                  key: _moreTabShowcaseKey,
                  title: 'Lainnya',
                  description:
                      'Semua fitur lanjutan ada di sini: goals, akun, kategori, sync, dst.',
                  disposeOnTap: true,
                  onTargetClick: () {
                    if (mounted) {
                      setState(() => _selected = 3);
                    }
                  },
                  child: const Icon(Icons.more_horiz),
                ),
                selectedIcon: const Icon(Icons.menu),
                label: 'Lainnya',
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MenuCard extends StatelessWidget {
  final GlobalKey? showcaseKey;
  final String? showcaseTitle;
  final String? showcaseDescription;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _MenuCard({
    this.showcaseKey,
    this.showcaseTitle,
    this.showcaseDescription,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final card = AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          IconBadge(icon, color: color, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  subtitle,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: cs.outline),
        ],
      ),
    );
    if (showcaseKey == null ||
        showcaseTitle == null ||
        showcaseDescription == null) {
      return card;
    }
    return Showcase(
      key: showcaseKey!,
      title: showcaseTitle!,
      description: showcaseDescription!,
      child: card,
    );
  }
}
