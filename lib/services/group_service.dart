import 'dart:math';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/services/push_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';

/// GroupService abstracts group membership and invite operations.
/// It supports local DB, VPS (HTTP) and Supabase providers and can be
/// switched at runtime via `useRemote` + `provider`.
class GroupService {
  GroupService._private();
  static final GroupService instance = GroupService._private();

  /// When true, attempt remote operations according to `provider`.
  bool useRemote = false;

  /// Either 'vps' or 'supabase'. Defaults to 'vps'.
  String provider = 'vps';

  /// VPS base URL (used when provider == 'vps').
  String? remoteBaseUrl;

  final _rng = Random();
  Map<String, String> get _jsonHeaders => {'content-type': 'application/json'};

  Future<void> inviteByEmail(
    String groupId,
    String createdBy,
    String email, {
    String? groupName,
  }) async {
    if (!useRemote || provider != 'supabase') {
      throw Exception(
        tr(
          'Undang pengguna dengan email hanya tersedia untuk Supabase',
          'Inviting by email is only available with Supabase',
        ),
      );
    }

    final client = Supabase.instance.client;
    final normEmail = email.trim().toLowerCase();
    if (normEmail.isEmpty) {
      throw Exception(tr('Email tidak boleh kosong', 'Email cannot be empty'));
    }

    // CRITICAL: Ensure group exists in Supabase first
    try {
      final groupExists = await client
          .from('groups')
          .select('id')
          .eq('id', groupId)
          .maybeSingle();

      if (groupExists == null) {
        AppLogger.info('⚠️  Group $groupId not in Supabase yet, syncing...');
        try {
          await SyncService.instance.syncAll();
          AppLogger.info(
            '✅ Sync completed, group should now exist in Supabase',
          );
        } catch (syncErr) {
          throw Exception(
            tr(
              'Grup belum tersimpan di cloud. Coba sinkronisasi manual dari Menu → Sinkronisasi',
              'The group is not saved in the cloud yet. Try a manual sync from Menu → Cloud Sync',
            ),
          );
        }
      }
    } catch (e) {
      if (e.toString().contains('23503') ||
          e.toString().contains('foreign key')) {
        throw Exception(
          tr(
            'Grup belum tersimpan di cloud. Coba sinkronisasi manual dari Menu → Sinkronisasi, lalu coba lagi',
            'The group is not saved in the cloud yet. Try a manual sync from Menu → Cloud Sync, then try again',
          ),
        );
      }
      rethrow;
    }

    final user = await _findUserByEmail(client, normEmail);

    if (user == null) {
      throw Exception(
        tr(
          'Email belum terdaftar atau belum pernah masuk',
          'That email is not registered or has never signed in',
        ),
      );
    }

    final userId = user['id']?.toString();
    if (userId == null || userId.isEmpty) {
      throw Exception(tr('Pengguna tidak ditemukan', 'User not found'));
    }
    if (userId == createdBy) {
      throw Exception(
        tr('Tidak bisa mengundang diri sendiri', 'You cannot invite yourself'),
      );
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final existing = await client
        .from('group_members')
        .select('id,status')
        .eq('group_id', groupId)
        .eq('user_id', userId)
        .maybeSingle();

    String memberId;
    if (existing != null) {
      memberId = existing['id']?.toString() ?? 'gm_${groupId}_$userId';
      final status = existing['status']?.toString();
      if (status == 'accepted') {
        throw Exception(
          tr('Pengguna sudah menjadi anggota', 'That user is already a member'),
        );
      }
      await client
          .from('group_members')
          .update({
            'status': 'invited',
            'role': 'member',
            'joined_at': null,
            'updated_at': now,
          })
          .eq('id', memberId);
    } else {
      memberId = 'gm_${groupId}_$userId';
      await client.from('group_members').insert({
        'id': memberId,
        'group_id': groupId,
        'user_id': userId,
        'role': 'member',
        'status': 'invited',
        'joined_at': null,
        'created_at': now,
        'updated_at': now,
      });
    }

    String? resolvedGroupName = groupName;
    if (resolvedGroupName == null || resolvedGroupName.isEmpty) {
      final g = await client
          .from('groups')
          .select('name')
          .eq('id', groupId)
          .maybeSingle();
      resolvedGroupName = g?['name']?.toString() ?? 'Grup';
    }

    final notif = {
      'id':
          'notif_${DateTime.now().millisecondsSinceEpoch}_${_rng.nextInt(999999)}',
      'user_id': userId,
      'title': 'Undangan Grup',
      'body': 'Anda diundang ke grup "$resolvedGroupName"',
      'type': 'group_invite',
      'data': {
        'group_id': groupId,
        'member_id': memberId,
        'inviter_id': createdBy,
        'group_name': resolvedGroupName,
      },
      'is_read': false,
      'created_at': now,
    };
    await client.from('notifications').insert(notif);
    await PushService.instance.sendPushToUser(
      userId: userId,
      title: notif['title']!.toString(),
      body: notif['body']!.toString(),
    );
  }

  Future<void> respondToInvite(String memberId, {required bool accept}) async {
    if (!useRemote || provider != 'supabase') {
      throw Exception(
        tr(
          'Menjawab undangan hanya tersedia untuk Supabase',
          'Replying to invites is only available with Supabase',
        ),
      );
    }

    final client = Supabase.instance.client;
    final now = DateTime.now().toUtc().toIso8601String();

    if (accept) {
      await client
          .from('group_members')
          .update({'status': 'accepted', 'joined_at': now, 'updated_at': now})
          .eq('id', memberId);
    } else {
      await client.from('group_members').delete().eq('id', memberId);
    }
  }

  // ============ MEMBERSHIP (list/promote/remove) ============
  Future<List<GroupMember>> getMembers(String groupId) async {
    if (useRemote && provider == 'supabase') {
      try {
        AppLogger.info(
          '  🔍 Getting members for group: $groupId from Supabase',
        );
        final client = Supabase.instance.client;
        final data = await client
            .from('group_members')
            .select('*, users!inner(email, full_name)')
            .eq('group_id', groupId) // FIX: use snake_case untuk Supabase
            .order('joined_at', ascending: false); // FIX: use snake_case

        final rows = (data as List).cast<Map<String, dynamic>>();
        AppLogger.info('  📥 Fetched ${rows.length} members from Supabase');

        // If Supabase returns empty, fallback to local DB (may not be synced yet)
        if (rows.isEmpty) {
          AppLogger.info(
            '  ⚠️  No members from Supabase, falling back to local DB',
          );
          final localMembers = await DBService.instance.getGroupMembers(
            groupId,
          );
          return await _enrichMembersWithProfiles(localMembers);
        }

        final members = rows.map((m) {
          final userEmail = m['users'] != null && m['users'] is Map
              ? m['users']['email'] as String?
              : null;
          final userFullName = m['users'] != null && m['users'] is Map
              ? m['users']['full_name'] as String?
              : null;
          return GroupMember.fromMap({
            ...m,
            'email': userEmail,
            'full_name': userFullName,
          });
        }).toList();

        for (final m in members) {
          AppLogger.info(
            '     - ${m.email ?? m.userId}: ${m.role} (${m.status})',
          );
        }

        return members;
      } catch (e) {
        AppLogger.info(
          '  ⚠️  Error fetching members from Supabase: $e, falling back to local DB',
        );
        // Fallback to local DB on error
        final localMembers = await DBService.instance.getGroupMembers(groupId);
        return await _enrichMembersWithProfiles(localMembers);
      }
    }
    // For VPS remote we currently fall back to local DB (or implement HTTP list if desired)
    AppLogger.info('  🔍 Getting members for group: $groupId from local DB');
    final members = await DBService.instance.getGroupMembers(groupId);
    AppLogger.info('  📥 Fetched ${members.length} members from local DB');
    return members;
  }

  Future<List<GroupMember>> _enrichMembersWithProfiles(
    List<GroupMember> members,
  ) async {
    if (!useRemote || provider != 'supabase') return members;

    final ids = members.map((m) => m.userId).toSet().toList();
    if (ids.isEmpty) return members;

    try {
      final data = await Supabase.instance.client
          .from('users')
          .select('id,email,full_name')
          .inFilter('id', ids);

      if (data is! List) return members;

      final byId = <String, Map<String, dynamic>>{};
      for (final row in data) {
        final map = Map<String, dynamic>.from(row as Map);
        final id = map['id']?.toString();
        if (id != null) {
          byId[id] = map;
        }
      }

      return members.map((m) {
        final profile = byId[m.userId];
        final email = profile?['email'] as String?;
        final fullName = profile?['full_name'] as String?;
        if (profile == null || (email == null && fullName == null)) return m;

        return GroupMember(
          id: m.id,
          groupId: m.groupId,
          userId: m.userId,
          fullName: m.fullName ?? fullName,
          email: m.email ?? email,
          role: m.role,
          status: m.status,
          joinedAt: m.joinedAt,
        );
      }).toList();
    } catch (e) {
      AppLogger.info('  ⚠️  Failed to enrich members: $e');
      return members;
    }
  }

  Future<void> promoteMember(String memberId, String role) async {
    if (useRemote && provider == 'supabase') {
      try {
        final client = Supabase.instance.client;
        await client
            .from('group_members')
            .update({'role': role})
            .eq('id', memberId);
        return;
      } catch (e) {
        throw Exception(
          tr(
            'Gagal menjadikan anggota admin: $e',
            'Could not promote the member: $e',
          ),
        );
      }
    }
    await DBService.instance.updateGroupMemberRole(memberId, role);
  }

  Future<void> removeMember(String memberId) async {
    if (useRemote && provider == 'supabase') {
      try {
        final client = Supabase.instance.client;
        await client.from('group_members').delete().eq('id', memberId);
        return;
      } catch (e) {
        throw Exception(
          tr('Gagal menghapus anggota: $e', 'Could not remove the member: $e'),
        );
      }
    }
    await DBService.instance.removeGroupMember(memberId);
  }

  // ============ INVITES ============
  Future<GroupInvite> generateInvite(
    String groupId,
    String createdBy, {
    Duration? ttl,
  }) async {
    final id =
        'inv_${DateTime.now().millisecondsSinceEpoch}_${_rng.nextInt(999999)}';
    final token =
        't_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_rng.nextInt(9999)}';
    final now = DateTime.now();
    final expires = ttl != null
        ? now.add(ttl)
        : now.add(const Duration(days: 7));

    if (useRemote) {
      if (provider == 'supabase') {
        try {
          final client = Supabase.instance.client;
          final row = {
            'id': id,
            'group_id': groupId,
            'token': token,
            'created_by': createdBy,
            'created_at': now.toUtc().toIso8601String(),
            'expires_at': expires.toUtc().toIso8601String(),
          };
          try {
            await client.from('group_invites').insert(row);
          } on PostgrestException catch (e) {
            // The group may not be in the cloud yet: 23503 is the foreign key,
            // 42501 is the row-level rule ("only a Group admin may invite"),
            // which cannot see a Group that is not uploaded. Sync once and try
            // again.
            if (e.code != '23503' && e.code != '42501') rethrow;
            await SyncService.instance.syncAll();
            await client.from('group_invites').insert(row);
          }

          final invite = GroupInvite(
            id: id,
            groupId: groupId,
            token: token,
            createdBy: createdBy,
            createdAt: now,
            expiresAt: expires,
          );
          // Keep a copy on this phone so "Daftar Invite" can list it. Written
          // directly (not through insertGroupInvite) so members get no push.
          try {
            final db = await DBService.instance.database;
            await db.insert('group_invites', {
              ...invite.toMap(),
              'updatedAt': now.millisecondsSinceEpoch,
              'version': 1,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          } catch (_) {}
          return invite;
        } catch (e) {
          throw Exception(
            tr('Gagal membuat undangan: $e', 'Could not create the invite: $e'),
          );
        }
      }
      // provider == 'vps'
      return await createInviteRemote(groupId, createdBy, ttl: ttl);
    }

    final invite = GroupInvite(
      id: id,
      groupId: groupId,
      token: token,
      createdBy: createdBy,
      createdAt: now,
      expiresAt: expires,
      usedAt: null,
    );
    await DBService.instance.insertGroupInvite(invite);
    return invite;
  }

  Future<void> revokeInvite(String inviteId) async {
    if (useRemote) {
      if (provider == 'supabase') {
        try {
          final client = Supabase.instance.client;
          await client.from('group_invites').delete().eq('id', inviteId);
          return;
        } catch (e) {
          throw Exception(
            tr(
              'Gagal membatalkan undangan: $e',
              'Could not revoke the invite: $e',
            ),
          );
        }
      }
      // vps
      if (remoteBaseUrl == null)
        throw Exception('remoteBaseUrl not configured');
      final url = Uri.parse('$remoteBaseUrl/groups/invites/$inviteId/revoke');
      final res = await http.post(url, headers: _jsonHeaders);
      if (res.statusCode >= 400) throw Exception('remote revoke failed: $res');
      return;
    }
    await DBService.instance.deleteInvite(inviteId);
  }

  Future<GroupInvite> createInviteRemote(
    String groupId,
    String createdBy, {
    Duration? ttl,
  }) async {
    if (remoteBaseUrl == null) throw Exception('remoteBaseUrl not configured');
    final url = Uri.parse('$remoteBaseUrl/groups/$groupId/invites');
    final body = jsonEncode({
      'createdBy': createdBy,
      'ttlSeconds': ttl?.inSeconds,
    });
    final res = await http.post(url, headers: _jsonHeaders, body: body);
    if (res.statusCode != 200) throw Exception('createInviteRemote failed');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return GroupInvite.fromMap({
      'id': data['id'],
      'groupId': data['groupId'],
      'token': data['token'],
      'createdBy': data['createdBy'],
      'createdAt': DateTime.parse(data['createdAt']).millisecondsSinceEpoch,
      'expiresAt': data['expiresAt'] != null
          ? DateTime.parse(data['expiresAt']).millisecondsSinceEpoch
          : null,
      'usedAt': data['usedAt'] != null
          ? DateTime.parse(data['usedAt']).millisecondsSinceEpoch
          : null,
    });
  }

  /// True when the RPC is not deployed (secure RLS migration not applied).
  bool _isMissingRpc(PostgrestException e) =>
      e.code == 'PGRST202' || e.code == '42883';

  Future<Map<String, dynamic>?> _findUserByEmail(
    SupabaseClient client,
    String normEmail,
  ) async {
    try {
      final found = await client.rpc(
        'find_user_by_email',
        params: {'p_email': normEmail},
      );
      return (found is List && found.isNotEmpty)
          ? Map<String, dynamic>.from(found.first as Map)
          : null;
    } on PostgrestException catch (e) {
      if (!_isMissingRpc(e)) rethrow;
      // Pre-migration fallback: direct read of the users table.
      return await client
          .from('users')
          .select('id,email,full_name')
          .eq('email', normEmail)
          .maybeSingle();
    }
  }

  /// Pre-migration fallback for accepting an invite link without the
  /// accept_group_invite() RPC.
  Future<GroupMember?> _acceptInviteDirect(
    SupabaseClient client,
    String token,
    String userId,
  ) async {
    final invData = await client
        .from('group_invites')
        .select()
        .eq('token', token)
        .single();

    final usedAt = invData['usedAt'] ?? invData['used_at'];
    if (usedAt != null) return null;
    final expiresAt = invData['expiresAt'] ?? invData['expires_at'];
    if (expiresAt != null &&
        DateTime.parse(expiresAt).isBefore(DateTime.now())) {
      return null;
    }

    final groupId = (invData['groupId'] ?? invData['group_id']) as String;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final existing = await client
        .from('group_members')
        .select('id')
        .eq('group_id', groupId)
        .eq('user_id', userId)
        .maybeSingle();

    final memberData = existing != null
        ? await client
              .from('group_members')
              .update({
                'status': 'accepted',
                'role': 'member',
                'joined_at': nowIso,
                'updated_at': nowIso,
              })
              .eq('id', existing['id'])
              .select()
              .single()
        : await client
              .from('group_members')
              .insert({
                'id':
                    'gm_${groupId}_${userId}_${DateTime.now().millisecondsSinceEpoch}',
                'group_id': groupId,
                'user_id': userId,
                'role': 'member',
                'status': 'accepted',
                'joined_at': nowIso,
                'created_at': nowIso,
                'updated_at': nowIso,
              })
              .select()
              .single();

    await client
        .from('group_invites')
        .update({'used_at': DateTime.now().toUtc().toIso8601String()})
        .eq('id', invData['id']);

    return GroupMember.fromMap(memberData);
  }

  Future<GroupMember?> acceptInviteRemote(String token, String userId) async {
    if (useRemote && provider == 'supabase') {
      try {
        final client = Supabase.instance.client;
        try {
          // Token is validated server-side (unused, unexpired); the caller is
          // joined as an accepted member. See accept_group_invite() in
          // supabase/migrations/20261031000000_secure_rls.sql.
          final memberData = await client.rpc(
            'accept_group_invite',
            params: {'p_token': token},
          );
          if (memberData is! Map) return null;
          return GroupMember.fromMap(Map<String, Object?>.from(memberData));
        } on PostgrestException catch (e) {
          if (_isMissingRpc(e)) {
            return await _acceptInviteDirect(client, token, userId);
          }
          final msg = e.message.toLowerCase();
          if (msg.contains('invite not found') ||
              msg.contains('already used') ||
              msg.contains('expired')) {
            return null;
          }
          rethrow;
        }
      } catch (e) {
        AppLogger.info('❌ acceptInviteRemote error: $e');
        rethrow;
      }
    }

    // VPS path
    if (remoteBaseUrl == null) throw Exception('remoteBaseUrl not configured');
    final url = Uri.parse('$remoteBaseUrl/invites/accept');
    final body = jsonEncode({'token': token, 'userId': userId});
    final res = await http.post(url, headers: _jsonHeaders, body: body);
    if (res.statusCode != 200) return null;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return GroupMember.fromMap({
      'id': data['id'],
      'groupId': data['groupId'],
      'userId': data['userId'],
      'role': data['role'],
      'status': data['status'],
      'joinedAt': data['joinedAt'] != null
          ? DateTime.parse(data['joinedAt']).millisecondsSinceEpoch
          : null,
    });
  }

  /// Accept invite (public): delegates to remote or local depending on config.
  Future<GroupMember?> acceptInvite(String token, String userId) async {
    if (useRemote) {
      return await acceptInviteRemote(token, userId);
    }
    final inv = await DBService.instance.getInviteByToken(token);
    if (inv == null) return null;
    final now = DateTime.now();
    if (inv.expiresAt != null && inv.expiresAt!.isBefore(now)) return null;
    // An invite works once, as on the server.
    if (inv.usedAt != null) return null;

    final memberId =
        'gm_${inv.groupId}_${userId}_${now.millisecondsSinceEpoch}';
    final member = GroupMember(
      id: memberId,
      groupId: inv.groupId,
      userId: userId,
      role: 'member',
      status: 'accepted',
      joinedAt: now,
    );

    await DBService.instance.insertGroupMember(member);
    await DBService.instance.markInviteUsed(inv.id);
    return member;
  }
}
