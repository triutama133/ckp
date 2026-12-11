import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:catatan_keuangan_pintar/models/models.dart';
import 'package:catatan_keuangan_pintar/services/chat_text.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

/// One row of the Chat list: an optional date separator plus the message
/// bubble (swipe to quote, long-press for reply / delete). Everything that
/// needs screen state comes in through the constructor.
class ChatMessageItem extends StatelessWidget {
  final Message msg;
  final bool isMe;
  final bool fromOther;
  final bool showDate;
  final bool inGroup;

  /// The rich card to show for this message, if any.
  final ChatCardData? card;

  /// Swipe right or "Reply" from the long-press menu.
  final VoidCallback onQuote;

  /// Called after the person confirmed the delete dialog. The screen removes
  /// the message from its list (and storage).
  final Future<void> Function() onDeleteConfirmed;

  const ChatMessageItem({
    super.key,
    required this.msg,
    required this.isMe,
    required this.fromOther,
    required this.showDate,
    required this.inGroup,
    required this.card,
    required this.onQuote,
    required this.onDeleteConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Date separator
        if (showDate)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                formatDateSeparator(msg.createdAt),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),

        // Message bubble
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          child: Row(
            mainAxisAlignment: isMe
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Avatar for system/group messages
              if (!isMe && inGroup) ...[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: msg.isSystem
                        ? CoinVloIcon(
                            CoinVloIconKind.assistant,
                            size: 20,
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : Icon(
                            Icons.person,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                  ),
                ),
                const SizedBox(width: 8),
              ],

              // Message content (swipe right to quote-reply like WhatsApp)
              Flexible(
                child: Dismissible(
                  key: ValueKey('swipe_${msg.id}'),
                  direction: DismissDirection.startToEnd,
                  dismissThresholds: const {DismissDirection.startToEnd: 0.22},
                  confirmDismiss: (_) async {
                    onQuote();
                    return false;
                  },
                  background: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(left: 16),
                    child: Icon(
                      Icons.reply_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  child: GestureDetector(
                    onLongPress: () async {
                      final choice = await showModalBottomSheet<String?>(
                        context: context,
                        builder: (ctx) => SafeArea(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                leading: Icon(
                                  Icons.reply_rounded,
                                  color: Theme.of(ctx).colorScheme.primary,
                                ),
                                title: Text(
                                  tr('Balas / Quote Reply', 'Reply / Quote'),
                                ),
                                onTap: () => Navigator.of(ctx).pop('reply'),
                              ),
                              ListTile(
                                leading: const Icon(
                                  Icons.delete,
                                  color: Colors.red,
                                ),
                                title: Text(
                                  tr('Hapus Pesan', 'Delete Message'),
                                ),
                                onTap: () => Navigator.of(ctx).pop('delete'),
                              ),
                              ListTile(
                                leading: const Icon(Icons.close),
                                title: Text(tr('Batal', 'Cancel')),
                                onTap: () => Navigator.of(ctx).pop(null),
                              ),
                            ],
                          ),
                        ),
                      );

                      if (choice == 'reply' && context.mounted) {
                        onQuote();
                        return;
                      }

                      if (choice == 'delete' && context.mounted) {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(tr('Hapus Pesan', 'Delete message')),
                            content: Text(
                              tr(
                                'Yakin ingin menghapus pesan ini dan transaksi terkait?',
                                'Delete this message and its linked entries?',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(false),
                                child: Text(tr('Batal', 'Cancel')),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => Navigator.of(ctx).pop(true),
                                child: Text(tr('Hapus', 'Delete')),
                              ),
                            ],
                          ),
                        );

                        if (confirm == true && context.mounted) {
                          await onDeleteConfirmed();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr(
                                    'Pesan berhasil dihapus',
                                    'Message deleted',
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isMe
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(
                                context,
                              ).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(16),
                          topRight: const Radius.circular(16),
                          bottomLeft: Radius.circular(isMe ? 16 : 4),
                          bottomRight: Radius.circular(isMe ? 4 : 16),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Group sender name (if in group and not from me)
                          if (!isMe && inGroup) ...[
                            Text(
                              msg.isSystem
                                  ? (fromOther
                                        ? '${tr('Sistem', 'System')} · ${msg.senderName ?? tr('Anggota', 'Member')}'
                                        : tr('Sistem', 'System'))
                                  : (msg.senderName ?? tr('Anggota', 'Member')),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                          ],

                          // Message text (saved transactions get a card;
                          // the text is the fallback after a restart)
                          if (card != null)
                            ChatCardView(card!)
                          else if (msg.isSystem &&
                              msg.parsedTransaction != null)
                            ChatCardView(
                              SavedCardData(
                                tx: msg.parsedTransaction!,
                                footer: msg.text
                                    .split('\n')
                                    .skip(1)
                                    .join('\n')
                                    .trim(),
                              ),
                            )
                          else
                            Text(
                              msg.text,
                              style: TextStyle(
                                fontSize: 15,
                                color: isMe
                                    ? Theme.of(context).colorScheme.onPrimary
                                    : Theme.of(context).colorScheme.onSurface,
                                height: 1.4,
                              ),
                            ),

                          const SizedBox(height: 4),

                          // Timestamp and status
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                DateFormat('HH:mm').format(msg.createdAt),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isMe
                                      ? Theme.of(context).colorScheme.onPrimary
                                            .withValues(alpha: 0.7)
                                      : Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (isMe) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.done_all,
                                  size: 14,
                                  color: inGroup
                                      ? Theme.of(context).colorScheme.onPrimary
                                      : Theme.of(context).colorScheme.onPrimary
                                            .withValues(alpha: 0.7),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Spacer for alignment
              if (!isMe && !inGroup) const SizedBox(width: 40),
              if (isMe) const SizedBox(width: 40),
            ],
          ),
        ),
      ],
    );
  }
}
