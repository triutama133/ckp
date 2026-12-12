import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

/// Cloud icon, number of changes waiting to upload, and the manual Sync button
/// shown in the Chat app bar. Rebuilds only when [syncStream] emits.
class ChatSyncStatus extends StatelessWidget {
  /// (isOnline, pendingCount)
  final Stream<(bool, int)> syncStream;

  const ChatSyncStatus({super.key, required this.syncStream});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<(bool, int)>(
      // Poll gently and rebuild only when the state actually changes.
      stream: syncStream,
      initialData: (
        AutoSyncService.instance.isOnline,
        AutoSyncService.instance.pendingSyncCount,
      ),
      builder: (context, snapshot) {
        final isOnline = snapshot.data?.$1 ?? false;
        final pendingCount = snapshot.data?.$2 ?? 0;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Network status icon
            CoinVloIcon(
              isOnline
                  ? CoinVloIconKind.cloudOnline
                  : CoinVloIconKind.cloudOffline,
              color: isOnline ? context.finance.income : context.finance.gold,
              size: 20,
            ),

            // Pending count badge
            if (pendingCount > 0)
              Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: context.finance.gold,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$pendingCount',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.surface,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

            // Manual sync button
            IconButton(
              icon: const CoinVloIcon(CoinVloIconKind.sync, size: 20),
              tooltip: tr('Sinkronisasi manual', 'Manual sync'),
              onPressed: AutoSyncService.instance.isSyncing
                  ? null
                  : () async {
                      await AutoSyncService.instance.syncNow();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              tr('Sinkronisasi selesai', 'Sync complete'),
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
            ),
          ],
        );
      },
    );
  }
}

/// The "replying to" strip above the input box.
class ChatReplyBar extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onClose;

  const ChatReplyBar({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 36,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            tooltip: tr('Tutup balasan', 'Cancel reply'),
            onPressed: () => onClose(),
          ),
        ],
      ),
    );
  }
}
