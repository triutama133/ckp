import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';

class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({Key? key}) : super(key: key);

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  String _strategy = 'last_write_wins';
  int _lastSync = 0;
  bool _loading = true;
  bool _syncing = false;
  bool _autoSync = true;
  int _intervalMinutes = 60;
  bool _syncTourStarted = false;
  BuildContext? _showcaseContext;
  final GlobalKey _strategyShowcaseKey = GlobalKey();
  final GlobalKey _syncNowShowcaseKey = GlobalKey();
  final GlobalKey _forceSyncShowcaseKey = GlobalKey();
  final GlobalKey _autoSyncShowcaseKey = GlobalKey();

  static const _prefLastSync = 'sync_last_at';
  static const _prefAutoSync = 'sync_auto_enabled';
  static const _prefInterval = 'sync_interval_min';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final strategy = await SyncService.instance.getStrategy();
    if (!mounted) return;
    setState(() {
      _strategy = strategy;
      _lastSync = prefs.getInt(_prefLastSync) ?? 0;
      _autoSync = prefs.getBool(_prefAutoSync) ?? true;
      _intervalMinutes = prefs.getInt(_prefInterval) ?? 60;
      _loading = false;
    });
    _tryStartTutorial();
  }

  Future<void> _tryStartTutorial() async {
    if (!mounted || _syncTourStarted || _loading) return;
    final showcaseCtx = _showcaseContext;
    if (showcaseCtx == null) return;
    final appTourDone = await TutorialService.instance
        .hasCompletedInteractiveAppTour();
    if (!appTourDone) return;
    final completed = await TutorialService.instance.hasCompletedSyncTutorial();
    if (completed || !mounted) return;
    _syncTourStarted = true;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || !showcaseCtx.mounted) return;
    ShowCaseWidget.of(showcaseCtx).startShowCase([
      _strategyShowcaseKey,
      _syncNowShowcaseKey,
      _forceSyncShowcaseKey,
      _autoSyncShowcaseKey,
    ]);
  }

  Future<void> _saveStrategy(String value) async {
    await SyncService.instance.setStrategy(value);
    if (!mounted) return;
    setState(() => _strategy = value);
  }

  Future<void> _syncNow() async {
    if (!AuthService.instance.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Masuk dulu untuk sinkronisasi. Data di HP ini tetap aman.',
              'Sign in first to sync. Your data on this phone is safe.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _syncing = true);
    try {
      await SyncService.instance.syncAll();
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() => _lastSync = prefs.getInt(_prefLastSync) ?? 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Sinkronisasi selesai', 'Sync complete'))),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Sinkronisasi gagal: $e', 'Sync failed: $e')),
          ),
        );
      }
    }
    if (mounted) setState(() => _syncing = false);
  }

  Future<void> _toggleAutoSync(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoSync, value);
    if (!mounted) return;
    setState(() => _autoSync = value);
    if (value) {
      SyncService.instance.startAutoSync(
        interval: Duration(minutes: _intervalMinutes),
      );
    } else {
      SyncService.instance.stopAutoSync();
    }
  }

  Future<void> _setInterval(int minutes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefInterval, minutes);
    if (!mounted) return;
    setState(() => _intervalMinutes = minutes);
    if (_autoSync) {
      SyncService.instance.startAutoSync(interval: Duration(minutes: minutes));
    }
  }

  Future<void> _forceFullSync() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Sinkron Ulang Penuh', 'Force Full Sync')),
        content: Text(
          tr(
            'Ini akan reset timestamp sync dan mendownload ulang SEMUA data dari cloud.\n\n'
                'Gunakan jika data tidak muncul setelah sync normal.\n\n'
                'Lanjutkan?',
            'This resets the sync timestamp and re-downloads ALL data from the cloud.\n\n'
                'Use this if data is missing after a normal sync.\n\n'
                'Continue?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Ya, Full Sync', 'Yes, Full Sync')),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => _syncing = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefLastSync, 0);

      await SyncService.instance.syncAll();

      if (!mounted) return;
      setState(() => _lastSync = prefs.getInt(_prefLastSync) ?? 0);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '✅ Full sync selesai! Semua data berhasil didownload.',
              '✅ Full sync complete! All data downloaded.',
            ),
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('❌ Full sync gagal: $e', '❌ Full sync failed: $e'),
            ),
          ),
        );
      }
    }
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryStartTutorial();
    });
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Sinkronisasi', 'Sync'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          physics: const NeverScrollableScrollPhysics(),
          children: const [
            Skeleton(height: 150),
            SizedBox(height: 12),
            Skeleton(height: 130),
          ],
        ),
      );
    }
    final lastSyncText = _lastSync == 0
        ? tr('Belum pernah', 'Never')
        : formatLocalizedDate(
            DateTime.fromMillisecondsSinceEpoch(_lastSync),
            'd MMM yyyy, HH:mm',
          );

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markSyncTutorialCompleted();
      },
      builder: (showcaseContext) {
        _showcaseContext = showcaseContext;
        return Scaffold(
          appBar: AppBar(title: Text(tr('Sinkronisasi', 'Sync'))),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconBadge(
                          Icons.cloud_done_outlined,
                          color: f.income,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr('Terakhir sinkron', 'Last synced'),
                                style: tt.labelMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                lastSyncText,
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Showcase(
                      key: _syncNowShowcaseKey,
                      title: tr('Sync Sekarang', 'Sync Now'),
                      description: tr(
                        'Jalankan sinkronisasi normal secara manual kapan pun dibutuhkan.',
                        'Run a manual sync anytime you want.',
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _syncing ? null : _syncNow,
                          icon: _syncing
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: cs.onSurface.withValues(alpha: 0.5),
                                  ),
                                )
                              : const CoinVloIcon(
                                  CoinVloIconKind.sync,
                                  inheritColor: true,
                                ),
                          label: Text(
                            _syncing
                                ? tr('Menyinkron...', 'Syncing...')
                                : tr('Sinkronkan sekarang', 'Sync now'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SectionHeader(tr('Otomatis', 'Automatic')),
              AppCard(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                child: Column(
                  children: [
                    Showcase(
                      key: _autoSyncShowcaseKey,
                      title: tr('Sinkron Otomatis', 'Auto Sync'),
                      description: tr(
                        'Aktifkan sinkronisasi berkala sebagai fallback saat realtime tidak tersedia.',
                        'Enable periodic background sync as a fallback when realtime is unavailable.',
                      ),
                      child: SwitchListTile(
                        title: Text(tr('Sinkron otomatis', 'Auto-sync')),
                        subtitle: Text(
                          tr(
                            'Sinkron berkala di latar belakang',
                            'Sync periodically in the background',
                          ),
                        ),
                        value: _autoSync,
                        onChanged: _toggleAutoSync,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: SearchableDropdown<int>(
                        initialValue: _intervalMinutes,
                        items: [
                          DropdownMenuItem(
                            value: 5,
                            child: Text(tr('5 menit', '5 minutes')),
                          ),
                          DropdownMenuItem(
                            value: 15,
                            child: Text(tr('15 menit', '15 minutes')),
                          ),
                          DropdownMenuItem(
                            value: 30,
                            child: Text(tr('30 menit', '30 minutes')),
                          ),
                          DropdownMenuItem(
                            value: 60,
                            child: Text(tr('60 menit', '60 minutes')),
                          ),
                        ],
                        onChanged: (v) => _setInterval(v ?? _intervalMinutes),
                        decoration: const InputDecoration(
                          labelText: 'Interval',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SectionHeader(tr('Jika data berbeda', 'Conflict resolution')),
              Showcase(
                key: _strategyShowcaseKey,
                title: tr('Strategi Konflik', 'Conflict Strategy'),
                description: tr(
                  'Tentukan prioritas data saat terjadi konflik antara lokal dan cloud.',
                  'Choose which copy wins when local and cloud data differ.',
                ),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'Pilih data mana yang dipakai jika perangkat dan cloud berbeda.',
                          'Choose which data to keep if device and cloud copies differ.',
                        ),
                        style: tt.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SearchableDropdown<String>(
                        initialValue: _strategy,
                        items: [
                          DropdownMenuItem(
                            value: 'last_write_wins',
                            child: Text(
                              tr('Prioritas terbaru', 'Most recent wins'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'local_wins',
                            child: Text(
                              tr('Utamakan perangkat ini', 'Keep device copy'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'remote_wins',
                            child: Text(
                              tr('Utamakan cloud', 'Keep cloud copy'),
                            ),
                          ),
                        ],
                        onChanged: (v) => _saveStrategy(v ?? _strategy),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SectionHeader(tr('Lanjutan', 'Advanced')),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Showcase(
                      key: _forceSyncShowcaseKey,
                      title: tr('Sinkron Ulang Penuh', 'Force Full Sync'),
                      description: tr(
                        'Gunakan jika data tidak muncul setelah sync normal; akan menarik ulang semua data cloud.',
                        'Use if data does not appear after normal sync; re-downloads everything from cloud.',
                      ),
                      child: ListTile(
                        leading: IconBadge(
                          Icons.cloud_download_outlined,
                          color: f.gold,
                          size: 40,
                        ),
                        title: Text(
                          tr(
                            'Tarik ulang semua data',
                            'Re-download all cloud data',
                          ),
                        ),
                        subtitle: Text(
                          tr(
                            'Pakai jika data tidak muncul setelah sync biasa',
                            'Use if records are missing after normal sync',
                          ),
                        ),
                        enabled: !_syncing,
                        onTap: _forceFullSync,
                      ),
                    ),
                    ListTile(
                      leading: IconBadge(
                        Icons.pending_actions_outlined,
                        color: f.saving,
                        size: 40,
                      ),
                      title: Text(
                        tr('Perubahan belum terkirim', 'Pending changes'),
                      ),
                      subtitle: Text(
                        tr(
                          'Lihat data lokal yang belum sinkron',
                          'View local records waiting to sync',
                        ),
                      ),
                      trailing: Icon(Icons.chevron_right, color: cs.outline),
                      onTap: () {
                        context.push('/pending-changes');
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
