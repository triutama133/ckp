import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';

/// Fetches the Group chat messages this phone does not have yet and stores them
/// locally. Realtime only delivers while the app is awake, so this runs when
/// the chat opens, when a Group is picked and when the app resumes.
///
/// [knownIds] are the message ids already on screen. [senderNameFor] turns a
/// sender id into a display name. Returns true when something new was stored,
/// so the caller knows to redraw. Never throws: offline or a failed fetch just
/// returns false and the next catch-up tries again.
Future<bool> catchUpGroupMessages(
  String groupId, {
  required Set<String> knownIds,
  required Future<String?> Function(String? userId) senderNameFor,
}) async {
  try {
    // Pick up the Group key if someone shared it, and share it onward. A
    // failure here must not stop the messages from loading.
    try {
      await E2ee.syncGroups([groupId]);
    } catch (_) {}
    final rows = await Supabase.instance.client
        .from('messages')
        .select()
        .eq('group_id', groupId)
        .isFilter('deleted_at', null)
        .order('created_at', ascending: false)
        .limit(200)
        .timeout(const Duration(seconds: 8));

    var added = false;
    for (final raw in rows) {
      final id = raw['id']?.toString();
      if (id == null || knownIds.contains(id)) continue;
      final r = await E2ee.openRow('messages', Map<String, dynamic>.from(raw));
      if (r == null) continue; // sealed and the key is not here yet
      final senderId = r['user_id']?.toString();
      await DBService.instance.insertMessage(
        Message(
          id: id,
          text: r['text']?.toString() ?? '',
          createdAt:
              DateTime.tryParse(r['created_at']?.toString() ?? '')?.toLocal() ??
              DateTime.now(),
          isSystem: r['is_system'] == true,
          groupId: groupId,
          userId: senderId,
          senderName: await senderNameFor(senderId),
          card: r['card']?.toString(),
        ),
      );
      added = true;
    }
    return added;
  } catch (_) {
    return false;
  }
}
