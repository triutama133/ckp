import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pending Local Changes')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadCounts,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Pending changes since last sync (with 2h buffer):',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  ..._counts.entries.map((e) {
                    final name = e.key;
                    final val = e.value;
                    final subtitle = val < 0
                        ? 'unknown / table may not exist'
                        : '$val pending change(s)';
                    return ListTile(
                      title: Text(name),
                      subtitle: Text(subtitle),
                      trailing: val > 0
                          ? ElevatedButton(
                              onPressed: _syncNow,
                              child: const Text('Sync Now'),
                            )
                          : null,
                    );
                  }),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _syncNow,
                    icon: const Icon(Icons.sync),
                    label: const Text('Sync All'),
                  ),
                ],
              ),
            ),
    );
  }
}
