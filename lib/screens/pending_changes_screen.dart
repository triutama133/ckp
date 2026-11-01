import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

class PendingChangesScreen extends StatefulWidget {
  const PendingChangesScreen({Key? key}) : super(key: key);

  @override
  State<PendingChangesScreen> createState() => _PendingChangesScreenState();
}

class _PendingChangesScreenState extends State<PendingChangesScreen> {
  Map<String, int> _counts = {};
  bool _loading = true;

  final List<String> _tables = [
    'groups',
    'group_members',
    'accounts',
    'categories',
    'goals',
    'transactions',
    'gold_transactions',
  ];

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSync = prefs.getInt('sync_last_at') ?? 0;
      const bufferMs = 2 * 60 * 60 * 1000;
      final lastSyncWithBuffer = lastSync > 0 ? lastSync - bufferMs : 0;
      final db = await DBService.instance.database;
      final Map<String, int> out = {};
      for (final t in _tables) {
        try {
          final res = await db.rawQuery(
            'SELECT COUNT(1) as c FROM $t WHERE (updatedAt IS NULL OR updatedAt >= ?) AND (deletedAt IS NULL OR deletedAt = 0)',
            [lastSyncWithBuffer],
          );
          if (res.isNotEmpty) {
            final val = res.first.values.first;
            final c = val is int ? val : int.tryParse(val.toString()) ?? 0;
            out[t] = c;
          } else {
            out[t] = 0;
          }
        } catch (_) {
          out[t] = 0;
        }
      }
      setState(() {
        _counts = out;
      });
    } catch (e) {
      // fallback: mark unknown
      setState(() {
        _counts = {for (final t in _tables) t: -1};
      });
    }
    setState(() => _loading = false);
  }

  Future<void> _syncNow() async {
    setState(() => _loading = true);
    try {
      await SyncService.instance.syncAll();
      await _loadCounts();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Sinkron selesai')));
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Sinkron gagal: $e')));
    }
    setState(() => _loading = false);
  }

  static const _labels = {
    'transactions': 'Transaksi',
    'accounts': 'Akun',
    'categories': 'Kategori',
    'goals': 'Target',
    'groups': 'Grup',
    'group_members': 'Anggota grup',
    'group_invites': 'Undangan grup',
    'gold_types': 'Tipe emas',
    'gold_holdings': 'Kepemilikan emas',
    'gold_transactions': 'Transaksi emas',
    'messages': 'Pesan',
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final pending = _counts.entries.where((e) => e.value > 0).toList();
    final total = pending.fold<int>(0, (sum, e) => sum + e.value);

    return Scaffold(
      appBar: AppBar(title: const Text('Belum terkirim')),
      body: _loading
          ? ListView(
              padding: const EdgeInsets.all(16),
              physics: const NeverScrollableScrollPhysics(),
              children: const [
                Skeleton(height: 80),
                SizedBox(height: 8),
                Skeleton(height: 60),
                SizedBox(height: 8),
                Skeleton(height: 60),
              ],
            )
          : RefreshIndicator(
              onRefresh: _loadCounts,
              child: pending.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 60),
                        EmptyState(
                          icon: Icons.cloud_done_outlined,
                          title: 'Semua data sudah tersinkron',
                          message:
                              'Tidak ada perubahan lokal yang menunggu dikirim.',
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      children: [
                        AppCard(
                          child: Row(
                            children: [
                              IconBadge(
                                Icons.cloud_upload_outlined,
                                color: cs.primary,
                                size: 44,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '$total perubahan menunggu',
                                      style: tt.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Sejak sinkron terakhir (dengan toleransi 2 jam)',
                                      style: tt.bodySmall?.copyWith(
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        AppCard(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              for (final e in pending)
                                ListTile(
                                  title: Text(_labels[e.key] ?? e.key),
                                  trailing: Text(
                                    '${e.value}',
                                    style: tt.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _syncNow,
                          icon: const Icon(Icons.sync),
                          label: const Text('Sinkronkan sekarang'),
                        ),
                      ],
                    ),
            ),
    );
  }
}
