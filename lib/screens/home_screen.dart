import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/push_service.dart';
import 'package:catatan_keuangan_pintar/widgets/tour_step.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_tiles.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/core/theme/brand.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/screens/categories_screen.dart';
import 'package:catatan_keuangan_pintar/screens/chat_screen.dart';
import 'package:catatan_keuangan_pintar/screens/dashboard_screen.dart';
import 'package:catatan_keuangan_pintar/screens/goals_screen.dart';
import 'package:catatan_keuangan_pintar/screens/accounts_screen.dart';
import 'package:catatan_keuangan_pintar/screens/budgets_screen.dart';
import 'package:catatan_keuangan_pintar/screens/recurring_screen.dart';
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
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/services/share_import_service.dart';
import 'package:showcaseview/showcaseview.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _selected = 0; // 0 beranda, 1 chat, 2 manual, 3 menu, 4 riwayat

  /// Tabs opened at least once. Chat and Manual load their data in
  /// initState, so they are built on first visit instead of at launch.
  final Set<int> _visited = {0, 3};
  int _dashboardRefreshKey = 0;
  int _historyRefreshKey = 0;
  final _menuSearch = TextEditingController();
  MenuGroup? _menuGroup;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  DateTime? _lastResumeSyncAt;
  bool _resumeSyncInFlight = false;
  BuildContext? _showcaseContext;
  bool _interactiveTourPending = false;
  bool _interactiveTourStarted = false;
  bool _tourActive = false;

  final GlobalKey _chatTabShowcaseKey = GlobalKey();
  final GlobalKey _manualTabShowcaseKey = GlobalKey();
  final GlobalKey _moreTabShowcaseKey = GlobalKey();
  final GlobalKey _goalsShowcaseKey = GlobalKey();
  final GlobalKey _accountsShowcaseKey = GlobalKey();
  final GlobalKey _categoriesShowcaseKey = GlobalKey();
  final GlobalKey _historyShowcaseKey = GlobalKey();
  final GlobalKey _historyTabShowcaseKey = GlobalKey();
  final GlobalKey _goldShowcaseKey = GlobalKey();
  final GlobalKey _notificationsShowcaseKey = GlobalKey();
  final GlobalKey _syncShowcaseKey = GlobalKey();
  final GlobalKey _settingsShowcaseKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ensureRulesLoaded();
    MenuFavorites.instance.load();
    FeatureVisibility.instance.enabled.addListener(_onFeaturesChanged);
    ShareImportService.instance.pending.addListener(_onSharedImport);
    if (ShareImportService.instance.pending.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onSharedImport());
    }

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

  void _onFeaturesChanged() {
    if (mounted) setState(() {});
  }

  void _onSharedImport() {
    if (!mounted) return;
    if (ShareImportService.instance.pending.value != null && _selected != 1) {
      _goToTab(1);
    }
  }

  Future<void> _checkOnboarding() async {
    final isComplete = await OnboardingService.isOnboardingComplete();
    if (!isComplete && mounted) {
      // Delay to ensure UI is fully rendered
      await Future.delayed(const Duration(milliseconds: 500));
      if (mounted) {
        final action = await OnboardingService.showOnboardingFlow(context);
        if (action == 'chat' && mounted) {
          _goToTab(1);
        }
        // After onboarding, show welcome hints if not already navigated to chat
        if (mounted && action != 'chat') {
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

    // iOS: ask for notifications only now, after the welcome.
    unawaited(PushService.instance.requestPermissionIfNeeded());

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
    // On an idle screen no frame is coming, so the callback below would wait
    // for the next touch; ask for one.
    WidgetsBinding.instance.scheduleFrame();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_interactiveTourPending || _interactiveTourStarted) {
        return;
      }
      final ctx = _showcaseContext;
      if (ctx == null) return;

      _interactiveTourStarted = true;
      _tourActive = true;
      _selected = 0;
      setState(() {});
      // Shown once: counted as seen the moment it starts, so quitting the
      // app mid-way never brings it back on every launch. Settings can
      // replay it.
      unawaited(TutorialService.instance.markInteractiveAppTourCompleted());

      ShowCaseWidget.of(ctx).startShowCase([
        _chatTabShowcaseKey,
        _manualTabShowcaseKey,
        _historyTabShowcaseKey,
        _moreTabShowcaseKey,
      ]);
    });
  }

  void _tourNext() {
    final ctx = _showcaseContext;
    if (ctx != null) ShowCaseWidget.of(ctx).next();
  }

  void _endTour() {
    final ctx = _showcaseContext;
    if (ctx != null) ShowCaseWidget.of(ctx).dismiss();
    _interactiveTourPending = false;
    if (mounted && _tourActive) setState(() => _tourActive = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FeatureVisibility.instance.enabled.removeListener(_onFeaturesChanged);
    ShareImportService.instance.pending.removeListener(_onSharedImport);
    _menuSearch.dispose();
    SyncService.instance.stopAutoSync();
    _connSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncOnResume());
      unawaited(DetectedTransactionService.instance.syncFromNativeQueue());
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

  /// The round "+" button: pick what you are about to record.
  Future<void> _showQuickAdd() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        Widget option(
          String id,
          CoinVloIconKind iconKind,
          Color color,
          String title,
          String sub,
        ) {
          return ListTile(
            leading: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
              ),
              alignment: Alignment.center,
              child: CoinVloIcon(iconKind, color: color, size: 24),
            ),
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(sub),
            onTap: () => Navigator.pop(ctx, id),
          );
        }

        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr('Mau catat apa?', 'What would you like to record?'),
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              option(
                'expense',
                CoinVloIconKind.expense,
                const Color(0xFFB42318),
                tr('Pengeluaran', 'Expense'),
                tr('Belanja, makan, tagihan', 'Shopping, food, bills'),
              ),
              option(
                'income',
                CoinVloIconKind.income,
                const Color(0xFF16803A),
                tr('Pemasukan', 'Income'),
                tr('Gaji, hasil usaha, kiriman', 'Salary, business, transfers'),
              ),
              option(
                'chat',
                CoinVloIconKind.chat,
                CoinVloBrand.emerald,
                tr('Ketik atau ucapkan', 'Type or speak'),
                tr(
                  'Tulis "makan siang 25 ribu" atau foto struk',
                  'Write "lunch 15" or scan a receipt',
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    if (choice == 'chat') return _goToTab(1);
    ManualEntryPreset.request(choice);
    _goToTab(2);
  }

  void _goToTab(int i) => setState(() {
    if (i == 0 && _selected != 0) _dashboardRefreshKey++;
    if (i == 4 && _selected != 4) _historyRefreshKey++;
    // Coming back to Menu later starts from the full list, not an old search.
    if (_selected == 3 && i != 3) {
      _menuSearch.clear();
      _menuGroup = null;
    }
    _selected = i;
    _visited.add(i);
  });

  /// Opens a Menu item. Chat, Manual and the Menu page are tabs; the rest are
  /// screens pushed on top.
  void _openMenuItem(String id) {
    if (!FeatureVisibility.instance.isOn(id)) {
      _offerToEnable(id);
      return;
    }
    switch (id) {
      case 'chat':
        return _goToTab(1);
      case 'manual':
        return _goToTab(2);
      case 'history':
        return _goToTab(4);
      case moreTileId:
        return _goToTab(3);
    }
    final page = switch (id) {
      'categories' => const CategoriesScreen(),
      'accounts' => const AccountsScreen(),
      'goals' => const GoalsScreen(),
      'budgets' => const BudgetsScreen(),
      'recurring' => const RecurringScreen(),
      'gold' => const GoldSavingsScreen(),
      'notifications' => const NotificationsScreen(),
      'sync' => const SyncSettingsScreen(),
      'settings' => const SettingsScreen(),
      _ => null,
    };
    if (page == null) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => page)).then((
      value,
    ) {
      if (id == 'settings' && value == true && mounted) {
        _interactiveTourPending = true;
        _interactiveTourStarted = false;
        _scheduleInteractiveTourStart();
      }
    });
  }

  GlobalKey? _showcaseKeyFor(String id) => switch (id) {
    'goals' => _goalsShowcaseKey,
    'accounts' => _accountsShowcaseKey,
    'categories' => _categoriesShowcaseKey,
    'history' => _historyShowcaseKey,
    'gold' => _goldShowcaseKey,
    'notifications' => _notificationsShowcaseKey,
    'sync' => _syncShowcaseKey,
    'settings' => _settingsShowcaseKey,
    _ => null,
  };

  /// A hidden feature was found (by search): ask, then switch it on and open it.
  Future<void> _offerToEnable(String id) async {
    final m = menuItemById(id);
    if (m == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Aktifkan ${m.title}?', 'Turn on ${m.localizedTitle}?')),
        content: Text(
          '${m.localizedSubtitle}\n\n'
          '${tr('Bisa dimatikan lagi kapan saja di Menu → Atur fitur.', 'You can turn it off again any time in Menu → Features.')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Nanti', 'Not now')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Aktifkan', 'Turn on')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await FeatureVisibility.instance.setFeature(id, true);
    if (mounted) _openMenuItem(id);
  }

  /// Menu → "Atur fitur": one switch per optional feature.
  Future<void> _editFeatures() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ValueListenableBuilder<Set<String>>(
          valueListenable: FeatureVisibility.instance.enabled,
          builder: (ctx, _, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  tr('Atur fitur', 'Features'),
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  tr(
                    'Nyalakan yang kamu pakai. Mematikan hanya menyembunyikan; datamu tidak hilang.',
                    'Turn on what you use. Turning off only hides it; your data stays.',
                  ),
                  style: TextStyle(
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final id in optionalFeatureIds)
                      if (menuItemById(id) case final m?)
                        SwitchListTile(
                          value: FeatureVisibility.instance.isOn(id),
                          secondary: IconBadge(m.icon, color: m.color),
                          title: Text(m.localizedTitle),
                          subtitle: Text(m.localizedSubtitle),
                          onChanged: (on) =>
                              FeatureVisibility.instance.setFeature(id, on),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editFavorites() async {
    var chosen = List<String>.of(MenuFavorites.instance.ids.value);
    final saved = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final cs = Theme.of(ctx).colorScheme;
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr('Pilih menu favorit', 'Choose favorite menus'),
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      tr(
                        'Muncul di Beranda. Pilih sampai $maxFavorites (${chosen.length}/$maxFavorites).',
                        'Shown on Home. Pick up to $maxFavorites (${chosen.length}/$maxFavorites).',
                      ),
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final m in filterMenuItems())
                        CheckboxListTile(
                          value: chosen.contains(m.id),
                          secondary: IconBadge(m.icon, color: m.color),
                          title: Text(m.localizedTitle),
                          onChanged: (on) => setSheet(() {
                            if (on == true) {
                              if (chosen.length < maxFavorites) {
                                chosen.add(m.id);
                              }
                            } else {
                              chosen.remove(m.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: chosen.isEmpty
                          ? null
                          : () => Navigator.pop(ctx, chosen),
                      child: Text(tr('Simpan', 'Save')),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (saved != null) await MenuFavorites.instance.save(saved);
  }

  Widget _buildMoreScreen() {
    final cs = Theme.of(context).colorScheme;
    final searching = _menuSearch.text.trim().isNotEmpty;
    final shown = filterMenuItems(
      query: _menuSearch.text,
      group: _menuGroup,
      includeHidden: searching,
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 8),
        Text('Menu', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        TextField(
          controller: _menuSearch,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr(
              'Cari menu, misalnya "saldo" atau "emas"',
              'Search menu, e.g. "wallet" or "budget"',
            ),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: searching
                ? IconButton(
                    tooltip: tr('Hapus pencarian', 'Clear search'),
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_menuSearch.clear),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _MenuChip(
                label: tr('Semua', 'All'),
                count: filterMenuItems().length,
                selected: _menuGroup == null,
                onTap: () => setState(() => _menuGroup = null),
              ),
              for (final g in MenuGroup.values) ...[
                const SizedBox(width: 8),
                _MenuChip(
                  label: menuGroupLabel(g),
                  count: filterMenuItems(group: g).length,
                  selected: _menuGroup == g,
                  onTap: () => setState(() => _menuGroup = g),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (!searching && _menuGroup == null) ...[
          SectionHeader(
            tr('Favorit di Beranda', 'Home Favorites'),
            actionLabel: tr('Ubah', 'Edit'),
            onAction: _editFavorites,
          ),
          QuickTiles(onOpen: _openMenuItem, showMore: false),
          const SizedBox(height: 20),
        ],
        SectionHeader(
          searching || _menuGroup != null
              ? '${tr('Hasil', 'Results')} (${shown.length})'
              : tr('Semua menu', 'All features'),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              tr(
                'Tidak ada menu yang cocok. Coba kata lain, misalnya "akun" atau "target".',
                'No matching menu items. Try another keyword like "wallet" or "goals".',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ),
        for (final m in shown) ...[
          _MenuCard(
            showcaseKey: _showcaseKeyFor(m.id),
            showcaseTitle: m.localizedTitle,
            showcaseDescription: m.localizedSubtitle,
            icon: m.icon,
            customIcon: m.customIcon,
            title: m.localizedTitle,
            subtitle: FeatureVisibility.instance.isOn(m.id)
                ? m.localizedSubtitle
                : '${tr('Belum aktif', 'Off')} · ${m.localizedSubtitle}',
            color: m.color,
            onTap: () => _openMenuItem(m.id),
          ),
          const SizedBox(height: 8),
        ],
        if (!searching && _menuGroup == null)
          _MenuCard(
            icon: Icons.tune_rounded,
            title: tr('Atur fitur', 'Features'),
            subtitle: tr(
              '${FeatureVisibility.instance.enabledCount} dari ${optionalFeatureIds.length} fitur tambahan aktif · ketuk untuk memilih',
              '${FeatureVisibility.instance.enabledCount} of ${optionalFeatureIds.length} extra features on · tap to choose',
            ),
            color: CoinVloBrand.tileSlate,
            onTap: _editFeatures,
          ),
        const SizedBox(height: 16),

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
                          title: Text(tr('Logout', 'Log out')),
                          content: Text(
                            tr(
                              'Apakah Anda yakin ingin keluar?',
                              'Are you sure you want to log out?',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: Text(tr('Batal', 'Cancel')),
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
                                title: Text(
                                  tr(
                                    'Perubahan belum tersimpan',
                                    'Unsaved changes',
                                  ),
                                ),
                                content: Text(
                                  tr(
                                    'Ada perubahan Grup yang belum terkirim ke cloud. Sinkron sekarang atau logout tanpa mengirimnya?',
                                    'Some Group changes have not been sent to the cloud yet. Sync now, or log out without sending them?',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(d, 2),
                                    child: Text(tr('Batal', 'Cancel')),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(d, 1),
                                    child: Text(
                                      tr('Logout saja', 'Log out anyway'),
                                    ),
                                  ),
                                  ElevatedButton(
                                    onPressed: () => Navigator.pop(d, 0),
                                    child: Text(
                                      tr('Sinkron sekarang', 'Sync now'),
                                    ),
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
                                  SnackBar(
                                    content: Text(
                                      tr('Menyinkronkan...', 'Syncing...'),
                                    ),
                                  ),
                                );
                                await SyncService.instance.syncAll();
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      tr(
                                        'Sinkron selesai. Melakukan logout...',
                                        'Sync done. Logging out...',
                                      ),
                                    ),
                                  ),
                                );
                              } catch (syncErr) {
                                if (!mounted) return;
                                final forceLogout = await showDialog<bool>(
                                  context: context,
                                  builder: (d) => AlertDialog(
                                    title: Text(
                                      tr('Sinkron gagal', 'Sync failed'),
                                    ),
                                    content: Text(
                                      tr(
                                        'Sinkronisasi gagal: $syncErr\n\nLanjut logout tanpa sinkron?',
                                        'Sync failed: $syncErr\n\nLog out without syncing?',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(d, false),
                                        child: Text(tr('Batal', 'Cancel')),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(d, true),
                                        child: Text(
                                          tr('Logout saja', 'Log out anyway'),
                                        ),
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
                                content: Text(
                                  tr('Logout gagal: $e', 'Log out failed: $e'),
                                ),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      }
                    },
                    icon: const Icon(Icons.logout),
                    label: Text(tr('Logout', 'Log out')),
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
                Text(
                  tr('Mode Guest', 'Guest mode'),
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Catatan pribadimu tetap di HP ini. Masuk untuk memakai Grup bersama keluarga atau pasangan.',
                    'Your personal records stay on this phone. Sign in to use Groups with family or a partner.',
                  ),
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
                    label: Text(tr('Login / Daftar', 'Sign in / Sign up')),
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
        onNavigateTab: _goToTab,
        onOpenMenuItem: _openMenuItem,
      ),
      _visited.contains(1) ? ChatScreen() : const SizedBox.shrink(),
      _visited.contains(2)
          ? const ManualTransactionScreen()
          : const SizedBox.shrink(),
      _buildMoreScreen(),
      _visited.contains(4)
          ? TransactionHistoryScreen(
              key: ValueKey('history-$_historyRefreshKey'),
            )
          : const SizedBox.shrink(),
    ];

    return ShowCaseWidget(
      // A stray tap on the dark area must not skip a step; use the buttons.
      disableBarrierInteraction: true,
      onFinish: () {
        _interactiveTourPending = false;
        if (mounted) setState(() => _tourActive = false);
      },
      builder: (showcaseContext) {
        _showcaseContext = showcaseContext;
        _scheduleInteractiveTourStart();
        final cs = Theme.of(showcaseContext).colorScheme;
        return PopScope(
          // While the tour is showing, Back closes it instead of leaving the app.
          canPop: !_tourActive,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _tourActive) _endTour();
          },
          child: Scaffold(
            body: SafeArea(
              child: IndexedStack(index: _selected, children: pages),
            ),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(
                  top: BorderSide(
                    color: cs.outlineVariant.withValues(alpha: 0.45),
                    width: 0.8,
                  ),
                ),
              ),
              child: BottomAppBar(
                color: cs.surface,
                elevation: 0,
                padding: EdgeInsets.zero,
                height: 68,
                child: Row(
                  children: [
                    Expanded(
                      child: _NavItem(
                        kind: CoinVloIconKind.home,
                        label: tr('Beranda', 'Home'),
                        selected: _selected == 0,
                        onTap: () => _goToTab(0),
                      ),
                    ),
                    Expanded(
                      child: TourStep(
                        showcaseKey: _chatTabShowcaseKey,
                        index: 1,
                        total: 4,
                        onNext: _tourNext,
                        onSkip: _endTour,
                        title: tr('Cukup ketik seperti chat', 'Just type it'),
                        description: tr(
                          'Tulis "makan siang 25rb" dan CoinVlo memilihkan kategori serta akunnya. Bisa juga bertanya: "pengeluaran terbesar bulan ini?"',
                          'Type "lunch 25k" and CoinVlo picks the category and account. You can also ask: "biggest expense this month?"',
                        ),
                        child: _NavItem(
                          kind: CoinVloIconKind.chat,
                          label: 'Chat',
                          selected: _selected == 1,
                          onTap: () => _goToTab(1),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: TourStep(
                        showcaseKey: _manualTabShowcaseKey,
                        index: 2,
                        total: 4,
                        onNext: _tourNext,
                        onSkip: _endTour,
                        title: tr('Atau isi lewat formulir', 'Or use the form'),
                        description: tr(
                          'Ketuk tombol + untuk mencatat pengeluaran, pemasukan, atau transfer langkah demi langkah.',
                          'Tap + to record an expense, income or transfer step by step.',
                        ),
                        child: Tooltip(
                          message: tr('Catat transaksi', 'Add transaction'),
                          child: Semantics(
                            button: true,
                            label: tr('Catat transaksi', 'Add transaction'),
                            child: Material(
                              color: cs.primary,
                              shape: const CircleBorder(),
                              elevation: 2,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _showQuickAdd,
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Center(
                                    child: CoinVloIcon(
                                      CoinVloIconKind.add,
                                      size: 24,
                                      color: cs.onPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TourStep(
                        showcaseKey: _historyTabShowcaseKey,
                        index: 3,
                        total: 4,
                        onNext: _tourNext,
                        onSkip: _endTour,
                        title: tr('Semua catatanmu', 'All your records'),
                        description: tr(
                          'Ketuk untuk mengubah, geser ke kiri untuk menghapus. Cari dan filter kapan saja.',
                          'Tap to edit, swipe left to delete. Search and filter any time.',
                        ),
                        child: _NavItem(
                          kind: CoinVloIconKind.history,
                          label: tr('Riwayat', 'History'),
                          selected: _selected == 4,
                          onTap: () => _goToTab(4),
                        ),
                      ),
                    ),
                    Expanded(
                      child: TourStep(
                        showcaseKey: _moreTabShowcaseKey,
                        index: 4,
                        total: 4,
                        onNext: _tourNext,
                        onSkip: _endTour,
                        title: tr('Fitur lainnya', 'More features'),
                        description: tr(
                          'Anggaran, target, tagihan rutin, dan lainnya ada di Menu. Cari atau pilih favoritmu.',
                          'Budgets, goals, recurring bills and more live in Menu. Search or pick your favourites.',
                        ),
                        child: _NavItem(
                          kind: CoinVloIconKind.menu,
                          label: 'Menu',
                          selected: _selected == 3,
                          onTap: () => _goToTab(3),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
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
  final CoinVloIconKind? customIcon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _MenuCard({
    this.showcaseKey,
    this.showcaseTitle,
    this.showcaseDescription,
    required this.icon,
    this.customIcon,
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
          customIcon != null
              ? CoinVloBadge(customIcon!, color: color, size: 40)
              : IconBadge(icon, color: color, size: 40),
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

class _MenuChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _MenuChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => onTap(),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: selected ? cs.primary : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? cs.onPrimary : cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One slot in the bottom bar: a custom CoinVlo vector icon with its name.
class _NavItem extends StatelessWidget {
  final CoinVloIconKind kind;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({
    required this.kind,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = selected ? cs.primary : cs.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CoinVloIcon(kind, color: color, size: 25, selected: selected),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
