import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

class PendingChangesScreen extends StatefulWidget {
  const PendingChangesScreen({Key? key}) : super(key: key);

  @override
  State<PendingChangesScreen> createState() => _PendingChangesScreenState();
}

class _PendingChangesScreenState extends State<PendingChangesScreen> {
  Map<String, int> _counts = {};
  bool _loading = true;

  static const List<String> _tables = [
    'groups',
    'group_members',
    'group_invites',
    'accounts',
    'categories',
    'goals',
    'budgets',
    'recurring_rules',
    'transactions',
    'gold_types',
    'gold_holdings',
    'gold_transactions',
    'messages',
  ];

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    if (mounted) setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSync = prefs.getInt('sync_last_at') ?? 0;
      final db = await DBService.instance.database;
      final Map<String, int> out = {};
      for (final t in _tables) {
        try {
          final res = await db.rawQuery(
            'SELECT COUNT(1) as c FROM $t WHERE updatedAt IS NULL OR updatedAt > ?',
            [lastSync],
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
      if (mounted) {
        setState(() {
          _counts = out;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _counts = {for (final t in _tables) t: -1};
        });
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _syncNow() async {
    setState(() => _loading = true);
    try {
      await SyncService.instance.syncAll();
      await _loadCounts();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Sinkron selesai', 'Sync complete'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Sinkron gagal: $e', 'Sync failed: $e'))),
        );
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  String _labelFor(String table) => switch (table) {
    'transactions' => tr('Transaksi', 'Transactions'),
    'accounts' => tr('Akun', 'Accounts'),
    'categories' => tr('Kategori', 'Categories'),
    'goals' => tr('Target', 'Goals'),
    'budgets' => tr('Anggaran', 'Budgets'),
    'recurring_rules' => tr('Tagihan rutin', 'Recurring bills'),
    'groups' => tr('Grup', 'Groups'),
    'group_members' => tr('Anggota grup', 'Group members'),
    'group_invites' => tr('Undangan grup', 'Group invites'),
    'gold_types' => tr('Tipe emas', 'Gold types'),
    'gold_holdings' => tr('Kepemilikan emas', 'Gold holdings'),
    'gold_transactions' => tr('Transaksi emas', 'Gold transactions'),
    'messages' => tr('Pesan', 'Messages'),
    _ => table,
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final pending = _counts.entries.where((e) => e.value > 0).toList();
    final total = pending.fold<int>(0, (sum, e) => sum + e.value);

    return Scaffold(
      appBar: AppBar(title: Text(tr('Belum terkirim', 'Pending Changes'))),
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
                      children: [
                        const SizedBox(height: 60),
                        EmptyState(
                          icon: Icons.cloud_done_outlined,
                          title: tr(
                            'Semua data sudah tersinkron',
                            'All data is in sync',
                          ),
                          message: tr(
                            'Tidak ada perubahan lokal yang menunggu dikirim.',
                            'No local changes are waiting to upload.',
                          ),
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
                                      tr(
                                        '$total perubahan menunggu',
                                        '$total pending changes',
                                      ),
                                      style: tt.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      tr(
                                        'Sejak sinkronisasi terakhir',
                                        'Since the last sync',
                                      ),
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
                                  title: Text(_labelFor(e.key)),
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
                          icon: const CoinVloIcon(
                            CoinVloIconKind.sync,
                            inheritColor: true,
                          ),
                          label: Text(tr('Sinkronkan sekarang', 'Sync now')),
                        ),
                      ],
                    ),
            ),
    );
  }
}
