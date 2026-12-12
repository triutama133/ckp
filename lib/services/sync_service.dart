import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/group_encryption.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sqflite/sqflite.dart';

class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const _prefLastSync = 'sync_last_at';
  static const _prefStrategy =
      'sync_conflict_strategy'; // last_write_wins | local_wins | remote_wins

  final SupabaseClient _supabase = Supabase.instance.client;
  Timer? _autoTimer;
  bool _autoRunning = false;

  static const _prefAutoSync = 'sync_auto_enabled';
  static const _prefInterval = 'sync_interval_min';

  Future<String> getStrategy() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefStrategy) ?? 'last_write_wins';
  }

  Future<void> setStrategy(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefStrategy, value);
  }

  Future<int> _lastSyncMs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_prefLastSync) ?? 0;
  }

  Future<void> _setLastSyncMs(int ms) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefLastSync, ms);
  }

  /// Sends Group changes (a new or deleted Group, queued chat messages) to the
  /// cloud now instead of at the next app resume. Never throws: offline or
  /// signed out, the next regular sync picks the changes up.
  Future<void> pushNow() async {
    try {
      await syncAll();
      await AutoSyncService.instance.syncNow();
    } catch (_) {}
  }

  Future<void> syncAll({String? strategyOverride}) async {
    final strategy = strategyOverride ?? await getStrategy();
    final lastSync = await _lastSyncMs();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final userId = AuthService.instance.userId;
    final userEmail = AuthService.instance.userEmail;
    final isLoggedIn = AuthService.instance.isLoggedIn;
    final currentUser = AuthService.instance.currentUser;

    // CRITICAL: Add safety buffer to handle timezone/clock skew between client and server
    // Subtract 2 hours from lastSync to ensure we don't miss data due to time differences
    // Trade-off: Download slightly more data, but prevent data loss
    const bufferMs = 2 * 60 * 60 * 1000; // 2 hours in milliseconds
    final lastSyncWithBuffer = lastSync > 0 ? lastSync - bufferMs : 0;

    AppLogger.info('\n🔄 === SYNC START ===');
    AppLogger.info('User ID: $userId');
    AppLogger.info('Email: ${userEmail ?? "(not logged in)"}');
    AppLogger.info('Is logged in: $isLoggedIn');
    AppLogger.info('Auth session active: ${currentUser != null}');
    AppLogger.info(
      'Last sync: ${DateTime.fromMillisecondsSinceEpoch(lastSync)}',
    );
    AppLogger.info(
      'Query since: ${DateTime.fromMillisecondsSinceEpoch(lastSyncWithBuffer)} (with 2hr buffer)',
    );
    AppLogger.info('Strategy: $strategy\n');

    // CRITICAL: Check if user is authenticated
    if (!isLoggedIn || currentUser == null) {
      AppLogger.info(
        '⚠️  WARNING: User not authenticated! RLS will block all queries.',
      );
      AppLogger.info('⚠️  Please sign in first to sync data from cloud.\n');
    }

    // CRITICAL: Ensure user profile exists in public.users BEFORE syncing
    // This prevents FK constraint errors on messages/transactions
    await _ensureUserProfileExists(userId);

    AppLogger.info('🔧 Backfilling local userId...');
    await _backfillLocalUserId(userId);
    await _backfillGroupOwners(userId);

    final localGroups = await DBService.instance.getGroups();
    final initialGroupIds = localGroups.map((g) => g.id).toSet();
    var groupIds = initialGroupIds.toList();
    AppLogger.info(
      'User groups (local): ${groupIds.isEmpty ? "None" : groupIds.join(", ")}\n',
    );

    // IMPORTANT: Sync order matters! Tables MUST be synced in dependency order:
    // 1. Independent tables first (no FK dependencies)
    // 2. Then tables that depend on them

    // Phase 1: Group members first (so invited/accepted groups can be discovered)
    await _syncTable(
      'group_members',
      lastSyncWithBuffer,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    // Auto-fix: Check if any local members are 'invited' but remote is 'accepted'
    // This fixes stuck invited members from previous buggy accept-invite flow
    await _fixStuckInvitedMembers(userId);

    // A member who is removed is deleted on the server; nothing tells their
    // phone. Compare with the server and forget Groups they no longer belong to.
    await _forgetGroupsIWasRemovedFrom(userId, lastSync);

    // Refresh groupIds from accepted memberships after syncing group_members
    final db = await DBService.instance.database;
    final memberRows = await db.query(
      'group_members',
      columns: ['groupId'],
      where: 'userId = ? AND status = ? AND deletedAt IS NULL',
      whereArgs: [userId, 'accepted'],
    );
    final memberGroupIds = <String>{};
    for (final row in memberRows) {
      final gid = row['groupId'] as String?;
      if (gid != null && gid.isNotEmpty) memberGroupIds.add(gid);
    }
    groupIds = memberGroupIds.toList();
    AppLogger.info(
      'User groups (from members): ${groupIds.isEmpty ? "None" : groupIds.join(", ")}\n',
    );

    // CRITICAL: Detect newly discovered groups (accepted membership but group data never downloaded)
    // These groups were created BEFORE this user's lastSync, so the timestamp filter would skip them.
    // Use lastSync=0 for all group-dependent tables to ensure we download ALL historical data.
    final newGroupIds = memberGroupIds.difference(initialGroupIds);
    // Encryption: learn which Groups are encrypted, collect keys others shared,
    // and share mine. Groups with rows that could not be opened before (key
    // had not arrived) are downloaded again from the start.
    await E2ee.syncGroups(groupIds);
    final redownloadGroups = await E2ee.takeRedownloadGroups();
    for (final g in E2ee.takeKeyArrived()) {
      // Rows this phone had to hold back go up in this very pass.
      await GroupEncryption.touchRows(g, onlyMine: true);
      try {
        // Chat messages are not part of the table sync: send mine again, sealed,
        // so what I wrote before encryption was switched on is no longer
        // readable on the server.
        await GroupEncryption.resendMessages(g, onlyMine: true);
      } catch (e) {
        AppLogger.warn('E2EE: could not reseal my messages for $g: $e');
      }
      unawaited(AutoSyncService.instance.syncNow()); // queued chat messages
    }
    final groupDataLastSync =
        (newGroupIds.isNotEmpty || redownloadGroups.isNotEmpty)
        ? 0
        : lastSyncWithBuffer;
    if (newGroupIds.isNotEmpty) {
      AppLogger.info(
        '🆕 Discovered ${newGroupIds.length} NEW group(s): ${newGroupIds.join(", ")}',
      );
      AppLogger.info(
        '   Will download ALL historical data for group-dependent tables (lastSync=0)\n',
      );
    }

    // Phase 2: Groups (now we have groupIds from memberships)
    await _syncTable(
      'groups',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    // Phase 3: Accounts & Goals (depend on groups via group_id FK)
    // CRITICAL: Accounts MUST be synced BEFORE categories because categories.account_id references accounts.id
    await _syncTable(
      'accounts',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );
    await _syncTable(
      'goals',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );
    await _syncTable(
      'budgets',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );
    await _syncTable(
      'recurring_rules',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    // Phase 4: Master data (categories depends on accounts, gold types independent)
    await _syncTable(
      'categories',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );
    await _syncTable(
      'gold_types',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    // Phase 5: Holdings (depend on gold_types)
    await _syncTable(
      'gold_holdings',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    // Phase 6: Transactions (depend on accounts, goals, groups)
    await _syncTable(
      'transactions',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );
    await _syncTable(
      'gold_transactions',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    // Group chat: download what the others typed (uploads happen per message).
    await _syncTable(
      'messages',
      groupDataLastSync,
      nowMs,
      userId,
      groupIds,
      strategy,
    );

    await _setLastSyncMs(nowMs);

    // Refresh realtime subscriptions (new groups may have been discovered)
    try {
      await RealtimeSyncService.instance.refreshSubscriptions();
    } catch (_) {}

    AppLogger.info('✅ === SYNC COMPLETE ===\n');
  }

  /// Drops, on this phone, the Groups the server no longer lists a membership
  /// of mine for. Only memberships that were already uploaded (not changed
  /// since the last completed sync) are considered, and only when the server
  /// answers as me: without that check a signed-out or failed request that
  /// returns nothing would wipe every Group.
  Future<void> _forgetGroupsIWasRemovedFrom(
    String? userId,
    int lastSync,
  ) async {
    if (userId == null || userId.isEmpty || lastSync <= 0) return;
    if (!AuthService.instance.isLoggedIn) return;
    try {
      // Canary: my own profile must be visible, or the empty answer below
      // could just mean the server does not know who I am.
      final me = await _supabase
          .from('users')
          .select('id')
          .eq('id', userId)
          .maybeSingle();
      if (me == null) return;
      final remote = await _supabase
          .from('group_members')
          .select('group_id')
          .eq('user_id', userId);
      final remoteGroups = {for (final r in remote) r['group_id']?.toString()};

      final db = await DBService.instance.database;
      final mine = await db.query(
        'group_members',
        columns: ['id', 'groupId'],
        where:
            'userId = ? AND status = ? AND deletedAt IS NULL '
            'AND updatedAt IS NOT NULL AND updatedAt <= ?',
        whereArgs: [userId, 'accepted', lastSync],
      );
      for (final row in mine) {
        final id = row['id'] as String?;
        final gid = row['groupId'] as String?;
        if (id == null || gid == null || gid.isEmpty) continue;
        if (remoteGroups.contains(gid)) continue;
        AppLogger.info('🚪 Removed from Group $gid on the server');
        await DBService.instance.forgetGroupLocally(gid);
        if (ActiveSpace.instance.groupId.value == gid) {
          await ActiveSpace.instance.select(null);
        }
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'group_members',
          id: id,
        );
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'groups',
          id: gid,
        );
      }
    } catch (e) {
      // Offline or refused: keep everything and try again at the next sync.
      AppLogger.info('⚠️ Could not check Group memberships: $e');
    }
  }

  /// Ensure user profile exists in public.users table
  /// This is critical for FK constraints on messages, transactions, etc.
  Future<void> _ensureUserProfileExists(String userId) async {
    try {
      final user = AuthService.instance.currentUser;
      if (user == null) return;

      // Check if profile exists
      final existing = await _supabase
          .from('users')
          .select('id')
          .eq('id', userId)
          .maybeSingle();

      if (existing == null) {
        // Profile doesn't exist - create it
        await _supabase.from('users').upsert({
          'id': userId,
          'email': user.email,
          'full_name': user.userMetadata?['full_name'],
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'id');
        AppLogger.info('✅ User profile created in public.users: $userId');
      }
    } catch (e) {
      AppLogger.info('⚠️ Warning: Could not ensure user profile exists: $e');
      // Don't throw - allow sync to continue
      // User will be created by auth service later
    }
  }

  void startAutoSync({Duration interval = const Duration(minutes: 60)}) {
    if (_autoRunning) {
      stopAutoSync();
    }
    _autoRunning = true;
    _autoTimer = Timer.periodic(interval, (_) async {
      try {
        await syncAll();
      } catch (_) {
        // ignore background errors
      }
    });
  }

  void stopAutoSync() {
    _autoTimer?.cancel();
    _autoTimer = null;
    _autoRunning = false;
  }

  Future<void> startAutoSyncFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefAutoSync) ?? true;
    final minutes = prefs.getInt(_prefInterval) ?? 60;
    if (enabled) {
      startAutoSync(interval: Duration(minutes: minutes));
    } else {
      stopAutoSync();
    }
  }

  /// True when a Group row was changed on this phone after the last sync and
  /// has not been sent yet (Group rows only: personal data never leaves).
  Future<bool> hasPendingLocalChanges() async {
    try {
      // Own edits are stamped with this phone's clock, the same one that
      // stamps the last sync, so no skew buffer is needed here (the 2 h
      // buffer belongs to downloads). Rows that other members just sent
      // through realtime are not this person's to upload.
      final lastSync = await _lastSyncMs();
      final db = await DBService.instance.database;
      final tablesToCheck = [
        'groups',
        'group_members',
        'accounts',
        'categories',
        'goals',
        'transactions',
        'gold_transactions',
      ];

      for (final table in tablesToCheck) {
        try {
          // Personal rows (no groupId) are never uploaded, so they are not
          // "pending" either.
          final scope = _isGroupScopedCloudTable(table)
              ? ' AND groupId IS NOT NULL'
              : '';
          final rows = await db.rawQuery(
            'SELECT id FROM $table WHERE (updatedAt IS NULL OR updatedAt > ? OR (deletedAt IS NOT NULL AND deletedAt > ?))$scope',
            [lastSync, lastSync],
          );
          final realtime = RealtimeSyncService.instance;
          for (final r in rows) {
            final id = r['id']?.toString();
            if (id == null || !realtime.wasRecentlyReceivedFromRealtime(id)) {
              return true;
            }
          }
        } catch (_) {
          // ignore tables that don't exist on older schemas
        }
      }
    } catch (e) {
      // If any error, be conservative and report pending changes (so we avoid data loss)
      AppLogger.info('⚠️  hasPendingLocalChanges check failed: $e');
      return true;
    }
    return false;
  }

  Future<void> _syncTable(
    String table,
    int lastSyncMs,
    int nowMs,
    String userId,
    List<String> groupIds,
    String strategy,
  ) async {
    final db = await DBService.instance.database;
    var skipDownload = false;

    AppLogger.info(
      '📊 Syncing table: $table (lastSync: ${DateTime.fromMillisecondsSinceEpoch(lastSyncMs)})',
    );
    // 1) Upload local changes (exclude deleted items)
    String localWhere =
        '(updatedAt IS NULL OR updatedAt >= ? OR (deletedAt IS NOT NULL AND deletedAt >= ?))';
    // Chat messages are uploaded one by one when typed (AutoSyncService);
    // this pass only downloads what the others wrote.
    // No placeholders in that clause, so no bind arguments either: Android's
    // SQLite throws "Cannot bind argument ... 0 parameters" otherwise.
    final skipLocalUpload = table == 'messages';
    if (skipLocalUpload) localWhere = '1 = 0';
    final localWhereArgs = skipLocalUpload
        ? <Object?>[]
        : <Object?>[lastSyncMs, lastSyncMs];
    if (!skipLocalUpload && _isGroupScopedCloudTable(table)) {
      localWhere += ' AND groupId IS NOT NULL';
    }
    final localRows = await db.query(
      table,
      where: localWhere,
      whereArgs: localWhereArgs,
    );
    if (localRows.isNotEmpty) {
      AppLogger.info('  ⬆️  Uploading ${localRows.length} local changes...');
      var payload = localRows
          .map((row) => _toRemote(table, row, userId))
          .toList();

      // DEDUPLICATION: Skip rows recently received from realtime (already in remote)
      payload.removeWhere((item) {
        final id = item['id']?.toString();
        if (id != null &&
            RealtimeSyncService.instance.wasRecentlyReceivedFromRealtime(id)) {
          return true; // Skip re-upload
        }
        return false;
      });
      if (payload.isEmpty) {
        AppLogger.info(
          '  ⏭️  All rows already synced via realtime, skipping upload',
        );
      }

      // CRITICAL: Sanitize transactions to avoid FK constraint errors
      if (table == 'transactions') {
        final validAccounts = <String>{};
        final accounts = await db.query('accounts', columns: ['id']);
        for (final acc in accounts) {
          final id = acc['id'] as String?;
          if (id != null) validAccounts.add(id);
        }

        for (var item in payload) {
          final accountId = item['account_id'] as String?;
          if (accountId == null || accountId.isEmpty) continue;
          if (accountId.startsWith('saving_') ||
              accountId.startsWith(DBService.virtualUnassignedAccountId)) {
            item['account_id'] = null;
            continue;
          }
          if (!validAccounts.contains(accountId)) {
            AppLogger.info(
              '  ⚠️  Nullifying invalid accountId: $accountId for transaction ${item['id']}',
            );
            item['account_id'] = null;
          }
        }

        // Ensure FK validity against remote accounts too.
        try {
          final txGroupIds = payload
              .map((e) => e['group_id']?.toString())
              .whereType<String>()
              .where((g) => g.isNotEmpty)
              .toSet()
              .toList();
          if (txGroupIds.isNotEmpty) {
            final remoteAccounts = await _supabase
                .from('accounts')
                .select('id')
                .inFilter('group_id', txGroupIds);
            final remoteIds = <String>{
              for (final r in (remoteAccounts as List))
                if ((r as Map)['id'] != null) r['id'].toString(),
            };
            for (var item in payload) {
              final accountId = item['account_id'] as String?;
              if (accountId != null &&
                  accountId.isNotEmpty &&
                  !remoteIds.contains(accountId)) {
                AppLogger.info(
                  '  ⚠️  Nullifying non-remote accountId: $accountId for transaction ${item['id']}',
                );
                item['account_id'] = null;
              }
            }
          }
        } catch (_) {
          // best effort - keep local sanitization result
        }
      }

      // DEBUG: Log categories data being uploaded
      if (table == 'categories') {
        for (var item in payload) {
          AppLogger.info(
            '  📤 Category upload: ${item['id']} | userId: ${item['user_id']}',
          );
        }
      }

      // DEBUG: Log accounts data being uploaded
      if (table == 'accounts') {
        for (var item in payload) {
          AppLogger.info(
            '  📤 Account upload: ${item['id']} | groupId: ${item['group_id']} | userId: ${item['user_id']} | scope: ${item['scope']}',
          );
        }
      }

      // CRITICAL: For group_members, never upload rows with status='invited'
      // Acceptance happens via acceptInviteRemote (direct API), not via sync.
      // Uploading 'invited' would OVERWRITE a remote 'accepted' status!
      if (table == 'group_members') {
        // RLS only lets members write their own membership row; other
        // members' rows are managed through GroupService (admin actions).
        payload.removeWhere((item) => item['user_id'] != userId);
        payload.removeWhere((item) {
          if (item['status'] == 'invited') {
            AppLogger.info(
              '  ⏭️  Skip upload invited member: groupId=${item['group_id']} | userId=${item['user_id']} (remote is source of truth)',
            );
            return true;
          }
          return false;
        });
        for (var item in payload) {
          AppLogger.info(
            '  📤 GroupMember upload: groupId=${item['group_id']} | userId=${item['user_id']} | role=${item['role']} | status=${item['status']}',
          );
        }
        if (payload.isEmpty) {
          AppLogger.info('  ⏭️  No group_members to upload after filtering');
        }
      }

      // Only the creator and Group admins may change the Group row. A plain
      // member holds a copy it downloaded earlier; sending it back is refused
      // by the server, and a refused upload skips this table's download, which
      // is how a rename or deletion reaches the member's phone.
      if (table == 'groups') {
        final roles = await db.query(
          'group_members',
          columns: ['groupId', 'role'],
          where: 'userId = ? AND status = ? AND deletedAt IS NULL',
          whereArgs: [userId, 'accepted'],
        );
        final adminOf = {
          for (final r in roles)
            if (r['role'] == 'owner' || r['role'] == 'admin')
              r['groupId'] as String?,
        };
        payload.removeWhere(
          (item) =>
              item['created_by'] != userId && !adminOf.contains(item['id']),
        );
      }

      // End-to-end encryption: rows of an encrypted Group are sealed here, and
      // held back (never sent readable) until this phone has the key.
      final held = payload.length;
      payload = await E2ee.sealRows(table, payload);
      if (payload.length != held) {
        AppLogger.info(
          '  🔒 ${held - payload.length} row(s) of $table held back until the Group key arrives',
        );
      }

      // Upload with RLS error handling
      if (payload.isNotEmpty) {
        try {
          await _supabase.from(table).upsert(payload);
          AppLogger.info('  ✅ Upload complete');
        } catch (e) {
          var handled = false;
          if (table == 'accounts' &&
              (e.toString().contains('opening_balance') ||
                  e.toString().contains('openingBalance'))) {
            await _supabase.from(table).upsert([
              for (final row in payload) {...row}..remove('opening_balance'),
            ]);
            AppLogger.info(
              '  ✅ Upload complete (without opening_balance; cloud migration pending)',
            );
            handled = true;
          }
          // Handle FK issues on group_members gracefully so full sync can continue.
          if (table == 'group_members' &&
              (e.toString().contains('23503') ||
                  e.toString().contains('group_members_group_id_fkey'))) {
            AppLogger.info(
              '  ⚠️  group_members FK issue detected, retrying row-by-row and skipping invalid rows',
            );
            for (final row in payload) {
              try {
                await _supabase.from(table).upsert(row);
              } catch (rowErr) {
                if (rowErr.toString().contains('23503') ||
                    rowErr.toString().contains('group_members_group_id_fkey')) {
                  AppLogger.info(
                    '  ⏭️  Skip invalid group_members row id=${row['id']} group_id=${row['group_id']}',
                  );
                  continue;
                }
                rethrow;
              }
            }
            AppLogger.info('  ✅ Upload complete (partial for group_members)');
            // Continue to download phase below.
            handled = true;
          }
          if (!handled) {
            if ((table == 'budgets' || table == 'recurring_rules') &&
                (e.toString().contains('42P01') ||
                    e.toString().contains('PGRST205') ||
                    e.toString().contains('Could not find the table'))) {
              AppLogger.info(
                '  ⏭️  Cloud $table table not migrated yet, skipping upload',
              );
              skipDownload = true;
            } else if (e.toString().contains('is end-to-end encrypted')) {
              // The server refused readable rows of an encrypted Group (for
              // example a phone that was removed from it and still holds old
              // rows). That must not stop every other Group from syncing.
              AppLogger.warn(
                '  ⚠️  Server refused readable rows of an encrypted Group for $table; skipping this table',
              );
              skipDownload = true;
            } else if (e.toString().contains(
              'violates row-level security policy',
            )) {
              AppLogger.info(
                '  ⚠️  RLS policy blocked upload for $table (${localRows.length} rows)',
              );
              AppLogger.info(
                '  ⚠️  This is usually a permission issue - data saved locally only',
              );
              // Important: avoid downloading stale cloud rows that can override local changes.
              // Except memberships: they carry no local edits worth protecting,
              // and the download is how this phone finds out about a Group it
              // just joined. A phone that was removed from a Group still holds
              // its old membership row, whose upload is always refused, and
              // that used to block discovering every later Group.
              if (table != 'group_members') skipDownload = true;
              // Continue sync for other tables
            } else {
              // Re-throw other errors
              rethrow;
            }
          }
        }
      }
    }

    if (skipDownload) {
      AppLogger.info(
        '  ⏭️  Skip remote download for $table because upload was blocked',
      );
      return;
    }

    // 2) Download remote changes
    // Soft-deleted rows are downloaded on purpose: they are the "this was
    // deleted" signal that removes the row on this phone. Filtering them out
    // on the server (e.g. with a row-level security rule) would stop deletions
    // from ever reaching the other members.
    final iso = DateTime.fromMillisecondsSinceEpoch(
      lastSyncMs,
    ).toUtc().toIso8601String();
    PostgrestFilterBuilder<dynamic> query = _supabase
        .from(table)
        .select()
        .gte('updated_at', iso);

    final groupFilter = groupIds.map((g) => '"$g"').join(',');

    if (table == 'groups') {
      if (groupIds.isNotEmpty) {
        query = query.or('created_by.eq.$userId,id.in.($groupFilter)');
      } else {
        query = query.eq('created_by', userId);
      }
    } else if (table == 'group_members') {
      if (groupIds.isNotEmpty) {
        query = query.or('user_id.eq.$userId,group_id.in.($groupFilter)');
      } else {
        query = query.eq('user_id', userId);
      }
    } else if (_hasUserId(table)) {
      // For tables with group_id, sync only group-scoped data.
      // Personal data is local-only by product decision.
      if (_hasGroupId(table)) {
        if (groupIds.isEmpty) {
          AppLogger.info(
            '  ⏭️  No groups available for $table, skipping remote download',
          );
          return;
        }
        query = query.inFilter('group_id', groupIds);
      } else {
        query = query.eq('user_id', userId);
      }
    } else if (_hasGroupId(table)) {
      // Group-scoped tables without user_id: sync group data only.
      if (groupIds.isNotEmpty) {
        query = query.inFilter('group_id', groupIds);
      } else {
        AppLogger.info(
          '  ⏭️  No groups available for $table, skipping remote download',
        );
        return;
      }
    }
    // For categories: no user_id, no group_id — pull everything (RLS filters by user)

    AppLogger.info('  ⬇️  Downloading remote changes...');

    // DEBUG: Log the actual query being executed
    AppLogger.info('  🔍 Query filter for $table:');
    if (table == 'groups') {
      if (groupIds.isNotEmpty) {
        AppLogger.info('     OR(created_by.eq.$userId, id.in.($groupFilter))');
      } else {
        AppLogger.info('     created_by.eq.$userId');
      }
    } else if (table == 'group_members') {
      if (groupIds.isNotEmpty) {
        AppLogger.info(
          '     OR(user_id.eq.$userId, group_id.in.($groupFilter))',
        );
      } else {
        AppLogger.info('     user_id.eq.$userId');
      }
    } else if (_hasUserId(table)) {
      if (_hasGroupId(table)) {
        if (groupIds.isNotEmpty) {
          AppLogger.info('     group_id.in.($groupFilter)');
        } else {
          AppLogger.info('     (skipped: no groups)');
        }
      } else {
        AppLogger.info('     user_id.eq.$userId');
      }
    } else if (_hasGroupId(table)) {
      if (groupIds.isNotEmpty) {
        AppLogger.info('     group_id.in.($groupFilter)');
      } else {
        AppLogger.info('     (skipped: no groups)');
      }
    } else {
      AppLogger.info('     (RLS will filter by auth user)');
    }

    List<dynamic> remoteRows = [];
    try {
      final result = await query;
      if (result is List) {
        remoteRows = result;
      } else {
        AppLogger.info('  ⚠️  Unexpected query result type');
        return;
      }
    } catch (e) {
      // Handle RLS errors gracefully
      if (e.toString().contains('violates row-level security policy') ||
          e.toString().contains('42501')) {
        AppLogger.info('  ⚠️  RLS policy blocked download for $table');
        AppLogger.info(
          '  ⚠️  This table requires proper permissions to sync from cloud',
        );
        return; // Skip this table, continue with others
      } else {
        AppLogger.info('  ❌ Query failed for $table: $e');
        return;
      }
    }

    AppLogger.info('  📥 Downloaded ${remoteRows.length} remote rows');

    for (final r in remoteRows) {
      final remote = Map<String, dynamic>.from(r as Map);
      // Encrypted rows are opened first; one whose key has not arrived is
      // skipped now and fetched again once it has.
      final opened = await E2ee.openRow(table, remote);
      if (opened == null) continue;
      final local = _fromRemote(table, opened);
      final id = local['id'];
      if (id == null) continue;

      // Skip soft-deleted items from remote
      final deletedAt = local['deletedAt'];
      if (deletedAt != null && deletedAt != 0) {
        // Item is deleted on remote, mark as deleted locally too
        final existingLocal = await db.query(
          table,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existingLocal.isNotEmpty) {
          await db.update(
            table,
            {'deletedAt': deletedAt},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        continue;
      }

      final localExisting = await db.query(
        table,
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (localExisting.isEmpty) {
        if (table == 'accounts' && local['openingBalance'] == null) {
          local.remove('openingBalance');
        }
        await db.insert(
          table,
          local,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        continue;
      }

      if (table == 'accounts' && local['openingBalance'] == null) {
        local['openingBalance'] = localExisting.first['openingBalance'] ?? 0;
      }

      final localUpdated = (localExisting.first['updatedAt'] as int?) ?? 0;
      final remoteUpdated = local['updatedAt'] as int? ?? 0;
      if (shouldApplyRemote(
        strategy: strategy,
        localUpdatedAt: localUpdated,
        remoteUpdatedAt: remoteUpdated,
      )) {
        await db.update(table, local, where: 'id = ?', whereArgs: [id]);
      }
    }

    if (table == 'categories') {
      try {
        await DBService.instance.dedupeCategories();
      } catch (_) {}
    }

    AppLogger.info('  ✅ Table $table sync complete\n');
  }

  /// Decides whether a downloaded row replaces the local copy of the same row.
  /// `remote_wins` always does, `local_wins` never does, and
  /// `last_write_wins` (the default) does when the cloud copy is at least as
  /// new as the local one.
  static bool shouldApplyRemote({
    required String strategy,
    required int localUpdatedAt,
    required int remoteUpdatedAt,
  }) {
    if (strategy == 'remote_wins') return true;
    if (strategy == 'local_wins') return false;
    return remoteUpdatedAt >= localUpdatedAt;
  }

  /// The cloud-shaped copy of a local row. Exposed so tests can check the
  /// translation without a network.
  @visibleForTesting
  Map<String, dynamic> toRemoteForTest(
    String table,
    Map<String, Object?> local,
    String userId,
  ) => _toRemote(table, local, userId);

  /// The local-shaped copy of a cloud row (see [toRemoteForTest]).
  @visibleForTesting
  Map<String, Object?> fromRemoteForTest(
    String table,
    Map<String, dynamic> remote,
  ) => _fromRemote(table, remote);

  bool _hasUserId(String table) {
    // CRITICAL: Tables that have user_id column in Supabase schema (checked against supabase/db_schema.txt)
    // Almost all tables have user_id for RLS filtering, except:
    // - groups (has created_by instead)
    // - group_invites (token-based, no user_id)
    return [
      'accounts',
      'categories',
      'goals',
      'budgets',
      'recurring_rules',
      'transactions',
      'gold_types',
      'gold_holdings',
      'gold_transactions',
      'group_members',
    ].contains(table);
  }

  bool _hasGroupId(String table) {
    // CRITICAL: Only tables that actually have group_id column in Supabase schema
    // Checked against supabase/db_schema.txt:
    // - accounts: ✅ has group_id
    // - goals: ✅ has group_id
    // - transactions: ✅ has group_id
    // - messages: ✅ has group_id (group chat; personal chat stays local)
    // - group_members: ✅ has group_id
    // - groups: ✅ is the groups table itself
    // - gold_types: ✅ has group_id (FK to groups.id)
    // - gold_holdings: ✅ has group_id
    // - gold_transactions: ✅ has group_id
    // - categories: ⏳ PENDING MIGRATION: See docs/supabase_migration_add_category_groupid.sql
    //              After applying the migration, add 'categories' to the list below
    return [
      'accounts',
      'categories',
      'goals',
      'budgets',
      'recurring_rules',
      'transactions',
      'group_members',
      'groups',
      'messages',
      'gold_types',
      'gold_holdings',
      'gold_transactions',
    ].contains(table);
  }

  bool _isGroupScopedCloudTable(String table) {
    return const {
      'accounts',
      'categories',
      'goals',
      'budgets',
      'recurring_rules',
      'transactions',
      'gold_types',
      'gold_holdings',
      'gold_transactions',
    }.contains(table);
  }

  Map<String, dynamic> _toRemote(
    String table,
    Map<String, Object?> local,
    String userId,
  ) {
    final out = <String, dynamic>{};

    // Columns to exclude per table (exist locally but not in Supabase)
    final excludeColumns = <String, Set<String>>{
      'groups': {'version'},
      'group_members': {'version'},
      'group_invites': {'version'},
      // Local only: the cloud has no such column.
      'transactions': {'transferId'},
      // Note: All other tables have user_id in both local and Supabase
    };
    final exclude = excludeColumns[table] ?? {};

    local.forEach((key, value) {
      if (exclude.contains(key)) return;

      final remoteKey = _toSnakeKey(key);
      if (_isDateField(key)) {
        if (value == null) {
          out[remoteKey] = null;
        } else {
          final ms = value is int ? value : int.tryParse(value.toString()) ?? 0;
          out[remoteKey] = DateTime.fromMillisecondsSinceEpoch(
            ms,
          ).toUtc().toIso8601String();
        }
      } else if (key == 'isIncome' ||
          key == 'isSystem' ||
          key == 'isActive' ||
          key == 'autoCreate') {
        out[remoteKey] = value == 1 || value == true;
      } else {
        out[remoteKey] = value;
      }
    });
    if (table == 'groups') {
      final createdBy = out['created_by']?.toString();
      if (createdBy == null ||
          createdBy.isEmpty ||
          createdBy == 'local_user' ||
          createdBy == 'auto') {
        out['created_by'] = userId;
      }
    }
    if (_hasUserId(table)) {
      out['user_id'] = out['user_id'] ?? userId;
    }
    return out;
  }

  Map<String, Object?> _fromRemote(String table, Map<String, dynamic> remote) {
    final out = <String, Object?>{};

    // Columns to exclude per table (exist in Supabase but not locally)
    final excludeRemoteColumns = <String, Set<String>>{
      // Local categories no longer store accountId; ignore remote account_id
      'categories': {'account_id'},
    };
    final exclude = excludeRemoteColumns[table] ?? {};

    remote.forEach((key, value) {
      if (exclude.contains(key)) return;
      // Encryption bookkeeping lives only in the cloud.
      if (key == 'enc' || key == 'key_version') return;
      if (table == 'groups' && key == 'encrypted') return;

      final localKey = _toCamelKey(key);
      if (table == 'categories' && localKey == 'accountId') return;
      if (_isDateField(localKey)) {
        if (value == null) {
          out[localKey] = null;
        } else {
          final dt = DateTime.parse(value.toString());
          out[localKey] = dt.millisecondsSinceEpoch;
        }
      } else if (localKey == 'isIncome' ||
          localKey == 'isSystem' ||
          localKey == 'isActive' ||
          localKey == 'autoCreate') {
        out[localKey] = (value == true) ? 1 : 0;
      } else {
        out[localKey] = value;
      }
    });
    return out;
  }

  bool _isDateField(String key) {
    return key == 'createdAt' ||
        key == 'updatedAt' ||
        key == 'deletedAt' ||
        key == 'completedAt' ||
        key == 'joinedAt' ||
        key == 'usedAt' ||
        key == 'expiresAt' ||
        key == 'targetDate' ||
        key == 'nextDueDate' ||
        key == 'date';
  }

  Future<void> _backfillLocalUserId(String userId) async {
    final db = await DBService.instance.database;
    final tables = [
      'accounts',
      'categories',
      'goals',
      'transactions',
      'gold_types',
      'gold_holdings',
      'gold_transactions',
      'messages',
    ];
    for (final table in tables) {
      try {
        await db.rawUpdate(
          "UPDATE $table SET userId = ? WHERE userId IS NULL OR userId = '' OR userId = 'local_user'",
          [userId],
        );
        AppLogger.info('  ✅ Backfilled userId for $table');
      } catch (e) {
        // Ignore if table/column doesn't exist yet on older local schemas
        AppLogger.info('  ⚠️  Failed to backfill $table: $e');
      }
    }

    // Backfill group ownership and membership
    try {
      await db.rawUpdate(
        "UPDATE groups SET createdBy = ? WHERE createdBy IS NULL OR createdBy = '' OR createdBy = 'local_user' OR createdBy = 'auto'",
        [userId],
      );
      AppLogger.info('  ✅ Backfilled createdBy for groups');
    } catch (e) {
      AppLogger.info('  ⚠️  Failed to backfill groups: $e');
    }

    try {
      await db.rawUpdate(
        "UPDATE group_members SET userId = ? WHERE userId IS NULL OR userId = '' OR userId = 'local_user'",
        [userId],
      );
      AppLogger.info('  ✅ Backfilled userId for group_members');
    } catch (e) {
      AppLogger.info('  ⚠️  Failed to backfill group_members: $e');
    }
  }

  /// Backfill group owner members for groups created without owner member
  /// This fixes groups created by parser_service before the fix
  Future<void> _backfillGroupOwners(String userId) async {
    final db = await DBService.instance.database;

    AppLogger.info(
      '  🔍 Checking for orphan groups (groups without owner member)...',
    );

    try {
      // Find groups created by user where they are NOT yet a member
      final orphanGroups = await db.rawQuery(
        '''
        SELECT g.id, g.name FROM groups g
        WHERE g.createdBy = ?
        AND NOT EXISTS (
          SELECT 1 FROM group_members gm 
          WHERE gm.groupId = g.id AND gm.userId = ?
        )
      ''',
        [userId, userId],
      );

      if (orphanGroups.isEmpty) {
        AppLogger.info('  ✅ All groups have owner members');

        // DEBUG: Show all existing groups and their members
        final allGroups = await db.query(
          'groups',
          where: 'createdBy = ?',
          whereArgs: [userId],
        );
        AppLogger.info(
          '  📊 Total groups created by user: ${allGroups.length}',
        );
        for (final g in allGroups) {
          final members = await db.query(
            'group_members',
            where: 'groupId = ?',
            whereArgs: [g['id']],
          );
          AppLogger.info('     - ${g['name']}: ${members.length} members');
        }
        return;
      }

      AppLogger.info(
        '  🔧 Found ${orphanGroups.length} groups without owner member, fixing...',
      );

      for (final g in orphanGroups) {
        final groupId = g['id'] as String;
        final groupName = g['name'] as String;
        final now = DateTime.now().millisecondsSinceEpoch;

        await db.insert('group_members', {
          'id': 'gm_${groupId}_$userId',
          'groupId': groupId,
          'userId': userId,
          'role': 'owner',
          'status': 'accepted',
          'joinedAt': now,
          'createdAt': now,
          'updatedAt': now,
          'version': 1,
        });

        AppLogger.info('  ✅ Added owner member for group: $groupName');
      }
    } catch (e) {
      AppLogger.info('  ⚠️  Failed to backfill group owners: $e');
    }
  }

  /// Fix members stuck in 'invited' status by checking Supabase for actual status
  Future<void> _fixStuckInvitedMembers(String userId) async {
    final db = await DBService.instance.database;
    try {
      // Find local members that are still 'invited'
      final invitedMembers = await db.query(
        'group_members',
        where: 'userId = ? AND status = ? AND deletedAt IS NULL',
        whereArgs: [userId, 'invited'],
      );

      if (invitedMembers.isEmpty) return;

      AppLogger.info(
        '  🔧 Found ${invitedMembers.length} stuck invited member(s), checking remote status...',
      );

      for (final m in invitedMembers) {
        final groupId = m['groupId'] as String?;
        final memberId = m['id'] as String?;
        if (groupId == null || memberId == null) continue;

        try {
          // Check remote status
          final remoteData = await _supabase
              .from('group_members')
              .select('id, status')
              .eq('group_id', groupId)
              .eq('user_id', userId)
              .maybeSingle();

          if (remoteData != null && remoteData['status'] == 'accepted') {
            // Remote is accepted, fix local
            await db.update(
              'group_members',
              {
                'status': 'accepted',
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
              },
              where: 'id = ?',
              whereArgs: [memberId],
            );
            AppLogger.info(
              '  ✅ Fixed: member $memberId status → accepted (group: $groupId)',
            );
          } else if (remoteData == null) {
            // Not in remote at all, update remote to accepted
            final nowIso = DateTime.now().toUtc().toIso8601String();
            await _supabase.from('group_members').upsert({
              'id': memberId,
              'group_id': groupId,
              'user_id': userId,
              'role': 'member',
              'status': 'accepted',
              'joined_at': nowIso,
              'created_at': nowIso,
              'updated_at': nowIso,
            });
            await db.update(
              'group_members',
              {
                'status': 'accepted',
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
              },
              where: 'id = ?',
              whereArgs: [memberId],
            );
            AppLogger.info(
              '  ✅ Fixed: member $memberId → accepted (upserted to remote)',
            );
          } else if (remoteData['status'] == 'invited') {
            // Remote is also stuck as 'invited' — likely corrupted by a previous sync upload.
            // The user already accepted (we have a local row), so force-accept on remote too.
            final nowIso = DateTime.now().toUtc().toIso8601String();
            await _supabase
                .from('group_members')
                .update({
                  'status': 'accepted',
                  'joined_at': nowIso,
                  'updated_at': nowIso,
                })
                .eq('id', remoteData['id'] ?? memberId)
                .eq('user_id', userId);
            await db.update(
              'group_members',
              {
                'status': 'accepted',
                'joinedAt': DateTime.now().millisecondsSinceEpoch,
                'updatedAt': DateTime.now().millisecondsSinceEpoch,
              },
              where: 'id = ?',
              whereArgs: [memberId],
            );
            AppLogger.info(
              '  ✅ Fixed: member $memberId → accepted (remote was also stuck as invited)',
            );
          } else {
            AppLogger.info(
              '  ℹ️  Member $memberId remote status: ${remoteData['status']}',
            );
          }
        } catch (e) {
          AppLogger.info('  ⚠️  Could not fix member $memberId: $e');
        }
      }
    } catch (e) {
      AppLogger.info('  ⚠️  _fixStuckInvitedMembers failed: $e');
    }
  }

  String _toSnakeKey(String key) {
    const mapping = {
      'createdAt': 'created_at',
      'updatedAt': 'updated_at',
      'deletedAt': 'deleted_at',
      'isIncome': 'is_income',
      'isSystem': 'is_system',
      'isActive': 'is_active',
      'messageId': 'message_id',
      'accountId': 'account_id',
      'goalId': 'goal_id',
      'groupId': 'group_id',
      'userId': 'user_id',
      'targetAmount': 'target_amount',
      'currentAmount': 'current_amount',
      'targetDate': 'target_date',
      'completedAt': 'completed_at',
      'createdBy': 'created_by',
      'joinedAt': 'joined_at',
      'usedAt': 'used_at',
      'expiresAt': 'expires_at',
      'typeId': 'type_id',
      'pricePerGram': 'price_per_gram',
      'txType': 'tx_type',
      'totalValue': 'total_value',
      'purchasePrice': 'purchase_price',
      'imageUrl': 'image_url',
      'voiceUrl': 'voice_url',
      'openingBalance': 'opening_balance',
      'limitAmount': 'limit_amount',
      'alertThreshold': 'alert_threshold',
      'nextDueDate': 'next_due_date',
      'autoCreate': 'auto_create',
    };
    return mapping[key] ?? key;
  }

  String _toCamelKey(String key) {
    const mapping = {
      'created_at': 'createdAt',
      'updated_at': 'updatedAt',
      'deleted_at': 'deletedAt',
      'is_income': 'isIncome',
      'is_system': 'isSystem',
      'is_active': 'isActive',
      'message_id': 'messageId',
      'account_id': 'accountId',
      'goal_id': 'goalId',
      'group_id': 'groupId',
      'user_id': 'userId',
      'target_amount': 'targetAmount',
      'current_amount': 'currentAmount',
      'target_date': 'targetDate',
      'completed_at': 'completedAt',
      'created_by': 'createdBy',
      'joined_at': 'joinedAt',
      'used_at': 'usedAt',
      'expires_at': 'expiresAt',
      'type_id': 'typeId',
      'price_per_gram': 'pricePerGram',
      'tx_type': 'txType',
      'total_value': 'totalValue',
      'purchase_price': 'purchasePrice',
      'image_url': 'imageUrl',
      'voice_url': 'voiceUrl',
      'opening_balance': 'openingBalance',
      'limit_amount': 'limitAmount',
      'alert_threshold': 'alertThreshold',
      'next_due_date': 'nextDueDate',
      'auto_create': 'autoCreate',
    };
    return mapping[key] ?? key;
  }
}
