import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/screens/pending_changes_screen.dart';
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
    if (!mounted) return;
    ShowCaseWidget.of(showcaseCtx).startShowCase([
      _strategyShowcaseKey,
      _syncNowShowcaseKey,
      _forceSyncShowcaseKey,
      _autoSyncShowcaseKey,
    ]);
  }

  Future<void> _saveStrategy(String value) async {
    await SyncService.instance.setStrategy(value);
    setState(() => _strategy = value);
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      await SyncService.instance.syncAll();
      final prefs = await SharedPreferences.getInstance();
      setState(() => _lastSync = prefs.getInt(_prefLastSync) ?? 0);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Sinkronisasi selesai')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Sinkronisasi gagal: $e')));
      }
    }
    if (mounted) setState(() => _syncing = false);
  }

  Future<void> _toggleAutoSync(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAutoSync, value);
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
    setState(() => _intervalMinutes = minutes);
    if (_autoSync) {
      SyncService.instance.startAutoSync(interval: Duration(minutes: minutes));
    }
  }

  Future<void> _forceFullSync() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Force Full Sync'),
        content: const Text(
          'Ini akan reset timestamp sync dan mendownload ulang SEMUA data dari cloud.\n\n'
          'Gunakan jika data tidak muncul setelah sync normal.\n\n'
          'Lanjutkan?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Full Sync'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _syncing = true);
    try {
      // Reset lastSync ke 0 (epoch) untuk download semua data
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefLastSync, 0);

      // Trigger sync
      await SyncService.instance.syncAll();

      // Update UI
      setState(() => _lastSync = prefs.getInt(_prefLastSync) ?? 0);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '✅ Full sync selesai! Semua data berhasil didownload.',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('❌ Full sync gagal: $e')));
      }
    }
    if (mounted) setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryStartTutorial();
    });
    if (_loading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final lastSyncText = _lastSync == 0
        ? 'Belum pernah'
        : DateFormat(
            'dd MMM yyyy HH:mm',
            'id',
          ).format(DateTime.fromMillisecondsSinceEpoch(_lastSync));

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markSyncTutorialCompleted();
      },
      builder: (showcaseContext) {
        _showcaseContext = showcaseContext;
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: const Text('Sinkronisasi'),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Status',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('Terakhir sinkron: $lastSyncText'),
              const SizedBox(height: 16),
              const Text(
                'Strategi Konflik',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Showcase(
                key: _strategyShowcaseKey,
                title: 'Strategi Konflik',
                description:
                    'Tentukan prioritas data saat terjadi konflik antara lokal dan cloud.',
                child: DropdownButtonFormField<String>(
                  initialValue: _strategy,
                  items: const [
                    DropdownMenuItem(
                      value: 'last_write_wins',
                      child: Text('Prioritas terbaru'),
                    ),
                    DropdownMenuItem(
                      value: 'local_wins',
                      child: Text('Utamakan lokal'),
                    ),
                    DropdownMenuItem(
                      value: 'remote_wins',
                      child: Text('Utamakan cloud'),
                    ),
                  ],
                  onChanged: (v) => _saveStrategy(v ?? _strategy),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Showcase(
                key: _syncNowShowcaseKey,
                title: 'Sync Sekarang',
                description:
                    'Jalankan sinkronisasi normal secara manual kapan pun dibutuhkan.',
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _syncing ? null : _syncNow,
                    icon: const Icon(Icons.sync),
                    label: Text(_syncing ? 'Menyinkron...' : 'Sync Sekarang'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Showcase(
                key: _forceSyncShowcaseKey,
                title: 'Force Full Sync',
                description:
                    'Gunakan jika data tidak muncul setelah sync normal; akan menarik ulang semua data cloud.',
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _syncing ? null : _forceFullSync,
                    icon: const Icon(Icons.cloud_download),
                    label: const Text('Force Full Sync'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.orange,
                      side: const BorderSide(color: Colors.orange),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PendingChangesScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.bug_report),
                  label: const Text('Pending Local Changes'),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '💡 Gunakan Force Full Sync jika data tidak muncul setelah sync normal',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 12),
              const Text(
                'Auto Sync',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Showcase(
                key: _autoSyncShowcaseKey,
                title: 'Auto Sync',
                description:
                    'Aktifkan sinkronisasi berkala sebagai fallback saat realtime tidak tersedia.',
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Aktifkan auto-sync'),
                  value: _autoSync,
                  onChanged: _toggleAutoSync,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: _intervalMinutes,
                items: const [
                  DropdownMenuItem(value: 5, child: Text('5 menit')),
                  DropdownMenuItem(value: 15, child: Text('15 menit')),
                  DropdownMenuItem(value: 30, child: Text('30 menit')),
                  DropdownMenuItem(value: 60, child: Text('60 menit')),
                ],
                onChanged: (v) => _setInterval(v ?? _intervalMinutes),
                decoration: const InputDecoration(
                  labelText: 'Interval auto-sync',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
