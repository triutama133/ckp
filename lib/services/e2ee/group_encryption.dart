import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turning Group encryption on, and re-sending data once keys are in place.
class GroupEncryption {
  GroupEncryption._();

  static const _tables = [
    'accounts',
    'categories',
    'goals',
    'budgets',
    'recurring_rules',
    'transactions',
    'gold_types',
    'gold_holdings',
    'gold_transactions',
  ];

  /// Marks rows of [groupId] as changed now, so the next sync uploads them
  /// again (sealed). [onlyMine] limits it to rows this person created.
  static Future<int> touchRows(String groupId, {required bool onlyMine}) async {
    final db = await DBService.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final me = AuthService.instance.userId;
    var n = 0;
    for (final t in _tables) {
      try {
        n += await db.rawUpdate(
          onlyMine
              ? "UPDATE $t SET updatedAt = ? WHERE groupId = ? AND (userId = ? OR userId IS NULL OR userId = '' OR userId = 'local_user')"
              : 'UPDATE $t SET updatedAt = ? WHERE groupId = ?',
          onlyMine ? [now, groupId, me] : [now, groupId],
        );
      } catch (_) {
        // table or column missing on an old local schema: nothing to resend
      }
    }
    return n;
  }

  /// Uploads every chat message of the Group again, sealed. (Messages are not
  /// part of the regular table sync, so they need their own pass.)
  ///
  /// [onlyMine] sends only the messages this person wrote: a member whose key
  /// just arrived reseals their own, and leaves other people's alone.
  static Future<int> resendMessages(
    String groupId, {
    bool onlyMine = false,
  }) async {
    final db = await DBService.instance.database;
    final me = AuthService.instance.userId;
    final rows = await db.query(
      'messages',
      where: onlyMine
          ? "groupId = ? AND deletedAt IS NULL AND (userId = ? OR userId IS NULL OR userId = '' OR userId = 'local_user')"
          : 'groupId = ? AND deletedAt IS NULL',
      whereArgs: onlyMine ? [groupId, me] : [groupId],
    );
    final remote = <Map<String, dynamic>>[];
    for (final r in rows) {
      DateTime ts(Object? ms) => DateTime.fromMillisecondsSinceEpoch(
        (ms as num?)?.toInt() ?? 0,
      ).toUtc();
      remote.add({
        'id': r['id'],
        'group_id': groupId,
        'user_id': r['userId'],
        'text': r['text'] ?? '',
        'is_system': (r['isSystem'] as num?)?.toInt() == 1,
        'created_at': ts(r['createdAt']).toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        if (r['card'] != null) 'card': r['card'],
      });
    }
    final sealed = await E2ee.sealRows('messages', remote);
    const chunk = 100;
    for (var i = 0; i < sealed.length; i += chunk) {
      await Supabase.instance.client
          .from('messages')
          .upsert(
            sealed.sublist(
              i,
              i + chunk > sealed.length ? sealed.length : i + chunk,
            ),
          );
    }
    return sealed.length;
  }

  /// The owner's one-tap upgrade: create the key, share it, switch the Group
  /// to encrypted, and send everything again sealed.
  static Future<void> enable(String groupId) async {
    final s = E2ee.service;
    if (s == null) throw StateError('Sign in to encrypt a Group');
    await s.enableEncryption(groupId);
    AppLogger.info('E2EE: encryption on for group $groupId, resending data');
    // From here on the Group IS encrypted. Sending the old data again is best
    // effort: a failure (for example another sync running right now) must not
    // be reported as "could not turn on encryption", and whatever was marked
    // as changed goes up, sealed, on the next sync anyway.
    try {
      await touchRows(groupId, onlyMine: false);
      await resendMessages(groupId);
      await SyncService.instance.syncAll();
    } catch (e) {
      AppLogger.warn(
        'E2EE: resending old data for $groupId did not finish: $e',
      );
    } finally {
      E2ee.changes.value++;
    }
  }
}
