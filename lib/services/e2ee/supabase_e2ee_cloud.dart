import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_cloud.dart';

/// [E2eeCloud] backed by Supabase. Needs
/// `supabase/migrations/20261212000000_e2ee.sql` applied.
class SupabaseE2eeCloud implements E2eeCloud {
  /// Uses the app's signed-in client unless one is given (tests that sign in
  /// as several people at once).
  SupabaseE2eeCloud([SupabaseClient? client]) : _client = client;
  final SupabaseClient? _client;

  SupabaseClient get _db => _client ?? Supabase.instance.client;

  @override
  Future<void> publishPublicKey(String userId, String publicKeyBase64) async {
    await _db.from('user_keys').upsert({
      'user_id': userId,
      'public_key': publicKeyBase64,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  @override
  Future<Map<String, String>> publicKeys(List<String> userIds) async {
    if (userIds.isEmpty) return {};
    final rows = await _db
        .from('user_keys')
        .select('user_id, public_key')
        .inFilter('user_id', userIds);
    return {
      for (final r in (rows as List))
        (r as Map)['user_id'] as String: r['public_key'] as String,
    };
  }

  @override
  Future<void> putEnvelopes(List<KeyEnvelope> envelopes) async {
    if (envelopes.isEmpty) return;
    await _db.from('group_key_envelopes').upsert([
      for (final e in envelopes)
        {
          'group_id': e.groupId,
          'user_id': e.userId,
          'key_version': e.keyVersion,
          'wrapped_key': e.wrappedKey,
          'sender_user_id': e.senderUserId,
          'sender_public_key': e.senderPublicKey,
          'recipient_public_key': e.recipientPublicKey,
        },
    ]);
  }

  @override
  Future<List<KeyEnvelope>> envelopesFor(String userId, String groupId) async {
    final rows = await _db
        .from('group_key_envelopes')
        .select()
        .eq('user_id', userId)
        .eq('group_id', groupId);
    return [
      for (final r in (rows as List))
        KeyEnvelope(
          groupId: (r as Map)['group_id'] as String,
          userId: r['user_id'] as String,
          keyVersion: (r['key_version'] as num).toInt(),
          wrappedKey: r['wrapped_key'] as String,
          senderUserId: r['sender_user_id'] as String,
          senderPublicKey: r['sender_public_key'] as String,
          recipientPublicKey: r['recipient_public_key'] as String,
        ),
    ];
  }

  @override
  Future<List<String>> acceptedMemberIds(String groupId) async {
    final rows = await _db
        .from('group_members')
        .select('user_id')
        .eq('group_id', groupId)
        .eq('status', 'accepted')
        .filter('deleted_at', 'is', null);
    return [
      for (final r in (rows as List))
        if ((r as Map)['user_id'] != null) r['user_id'] as String,
    ];
  }

  @override
  Future<GroupEncryptionInfo> groupInfo(String groupId) async {
    final row = await _db
        .from('groups')
        .select('encrypted, key_version')
        .eq('id', groupId)
        .maybeSingle();
    if (row == null) {
      return const GroupEncryptionInfo(encrypted: false, keyVersion: 0);
    }
    return GroupEncryptionInfo(
      encrypted: row['encrypted'] == true,
      keyVersion: (row['key_version'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<void> setGroupEncryption(
    String groupId, {
    required bool encrypted,
    required int keyVersion,
  }) async {
    await _db
        .from('groups')
        .update({'encrypted': encrypted, 'key_version': keyVersion})
        .eq('id', groupId);
  }
}
