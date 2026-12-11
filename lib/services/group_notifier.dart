import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/push_service.dart';

/// Tells the other members of a group that something changed (in-app
/// notification rows plus a best-effort push). Kept out of the database layer:
/// it is best effort and must never make a data write fail.
class GroupNotifier {
  GroupNotifier._();

  static Future<void> notify({
    required String groupId,
    required String title,
    required String body,
    required String type,
    Map<String, dynamic>? data,
  }) async {
    try {
      final actorId = AuthService.instance.userId;
      if (groupId.isEmpty || actorId.isEmpty || actorId == 'local_user') {
        return;
      }

      final members = await Supabase.instance.client
          .from('group_members')
          .select('user_id')
          .eq('group_id', groupId)
          .eq('status', 'accepted')
          .timeout(const Duration(seconds: 2));
      if (members is! List || members.isEmpty) return;

      // An encrypted Group's notifications carry no amounts or names: the
      // server and the push services can read them.
      final encrypted = await E2ee.isGroupEncrypted(groupId);
      final shownTitle = encrypted
          ? tr('Aktivitas baru di grup', 'New group activity')
          : title;
      final shownBody = encrypted
          ? tr('Buka CoinVlo untuk melihatnya', 'Open CoinVlo to see it')
          : body;

      final now = DateTime.now().toUtc().toIso8601String();
      final rows = <Map<String, dynamic>>[];
      for (final m in members) {
        final uid = (m as Map)['user_id']?.toString();
        if (uid == null || uid.isEmpty || uid == actorId) continue;
        rows.add({
          'id':
              'notif_${DateTime.now().millisecondsSinceEpoch}_${uid}_${const Uuid().v4().substring(0, 8)}',
          'user_id': uid,
          'title': shownTitle,
          'body': shownBody,
          'type': type,
          'data': {'group_id': groupId, 'actor_id': actorId, ...?data},
          'is_read': false,
          'created_at': now,
        });
      }
      if (rows.isNotEmpty) {
        try {
          await Supabase.instance.client
              .from('notifications')
              .insert(rows)
              .timeout(const Duration(seconds: 2));
        } catch (e) {
          AppLogger.info(
            '⚠️ Notification insert failed group=$groupId type=$type err=$e',
          );
        }
        // Push delivery is best-effort and must never block the main data write path.
        unawaited(
          PushService.instance
              .sendPushToUsers(rows)
              .timeout(const Duration(seconds: 3), onTimeout: () {}),
        );
      }
    } catch (e) {
      AppLogger.info(
        '⚠️ Notify group members failed group=$groupId type=$type err=$e',
      );
      // best effort only; data operation should not fail because notification fails
    }
  }
}
