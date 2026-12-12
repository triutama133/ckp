import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/activity_text.dart';
import 'package:catatan_keuangan_pintar/services/push_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';

/// Realtime sync service: listens to Supabase Postgres changes for all group tables.
/// When any group member makes changes, all other members get instant updates.
class RealtimeSyncService {
  RealtimeSyncService._();
  static final RealtimeSyncService instance = RealtimeSyncService._();

  final SupabaseClient _supabase = Supabase.instance.client;

  // Active channels per group
  final Map<String, RealtimeChannel> _groupChannels = {};

  // Global channel for personal data
  RealtimeChannel? _personalChannel;

  // Broadcast channel for outbox messages (fallback when replication unavailable)
  RealtimeChannel? _broadcastChannel;

  // Stream controller to notify UI of data changes
  final _changeController = StreamController<RealtimeChangeEvent>.broadcast();
  Stream<RealtimeChangeEvent> get onChange => _changeController.stream;

  /// Emit local data-change event so screens can refresh even without cloud roundtrip.
  void notifyLocalChange({
    required String table,
    required String id,
    String eventType = 'LOCAL',
  }) {
    _changeController.add(
      RealtimeChangeEvent(table: table, eventType: eventType, id: id),
    );
  }

  // Track IDs recently applied from realtime to prevent re-upload during sync
  final Set<String> _recentRealtimeIds = {};
  static const _maxRealtimeIdCache = 500;

  /// Check if an ID was recently received from realtime (prevent re-upload)
  bool wasRecentlyReceivedFromRealtime(String id) =>
      _recentRealtimeIds.contains(id);

  /// Tables that should be synced in realtime for group data
  static const _groupTables = [
    'transactions',
    'accounts',
    'categories',
    'goals',
    'budgets',
    'recurring_rules',
    'messages',
    'gold_types',
    'gold_holdings',
    'gold_transactions',
    'group_members',
  ];

  /// Initialize: subscribe to all groups the user is a member of
  Future<void> initialize() async {
    final userId = AuthService.instance.userId;
    if (userId.isEmpty || userId == 'local_user') return;

    // Get user's groups
    final groups = await DBService.instance.getGroups();
    for (final g in groups) {
      await subscribeToGroup(g.id);
    }

    // Personal data is local-only by product decision.
    // Keep realtime subscriptions only for group-scoped collaboration data.

    // Listen to broadcast channel for outbox messages
    await _subscribeBroadcast();

    AppLogger.info(
      '📡 RealtimeSyncService initialized: ${groups.length} group(s)',
    );
  }

  /// Subscribe to all table changes for a specific group
  Future<void> subscribeToGroup(String groupId) async {
    // Already subscribed
    if (_groupChannels.containsKey(groupId)) return;

    final channelName = 'group_sync:$groupId';
    final channel = _supabase.channel(channelName);

    for (final table in _groupTables) {
      // Listen to INSERT
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'group_id',
          value: groupId,
        ),
        callback: (payload) => _handleChange(table, 'INSERT', payload),
      );

      // Listen to UPDATE
      channel.onPostgresChanges(
        event: PostgresChangeEvent.update,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'group_id',
          value: groupId,
        ),
        callback: (payload) => _handleChange(table, 'UPDATE', payload),
      );

      // Listen to DELETE
      channel.onPostgresChanges(
        event: PostgresChangeEvent.delete,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'group_id',
          value: groupId,
        ),
        callback: (payload) => _handleChange(table, 'DELETE', payload),
      );
    }

    channel.subscribe((status, [error]) {
      AppLogger.info('📡 Realtime group $groupId: $status ${error ?? ""}');
    });

    _groupChannels[groupId] = channel;
  }

  /// Subscribe to broadcast channel for outbox messages
  Future<void> _subscribeBroadcast() async {
    await _broadcastChannel?.unsubscribe();

    _broadcastChannel = _supabase.channel('outbox:messages');

    _broadcastChannel!.onBroadcast(
      event: 'insert',
      callback: (payload) {
        _handleBroadcastMessage('INSERT', payload);
      },
    );

    _broadcastChannel!.onBroadcast(
      event: 'update',
      callback: (payload) {
        _handleBroadcastMessage('UPDATE', payload);
      },
    );

    _broadcastChannel!.onBroadcast(
      event: 'delete',
      callback: (payload) {
        _handleBroadcastMessage('DELETE', payload);
      },
    );

    _broadcastChannel!.subscribe((status, [error]) {
      AppLogger.info(
        '📡 Realtime broadcast (outbox:messages): $status ${error ?? ""}',
      );
    });
  }

  /// Test entry points: run what a realtime event does without a live socket.
  @visibleForTesting
  Future<void> handleBroadcastForTest(
    String eventType,
    Map<String, dynamic> payload,
  ) => _handleBroadcastMessage(eventType, payload);

  @visibleForTesting
  Future<void> handleChangeForTest(
    String table,
    String eventType,
    PostgresChangePayload payload,
  ) => _handleChange(table, eventType, payload);

  /// Handle broadcast message from outbox
  Future<void> _handleBroadcastMessage(
    String eventType,
    Map<String, dynamic> payload,
  ) async {
    try {
      // payload from broadcast is: { "event": "update", "payload": { message_data } }
      // Extract the actual message data
      final msgData = payload['payload'] as Map<String, dynamic>?;
      if (msgData == null) {
        AppLogger.info('⚠️  Broadcast payload missing message data');
        return;
      }

      final msgId = msgData['id']?.toString();
      AppLogger.info('📡 Broadcast message [$msgId] eventType=$eventType');
      if (msgId == null) {
        AppLogger.info('⚠️  Broadcast message missing id');
        return;
      }

      // Skip if message is from current user (don't echo back)
      final msgUserId = msgData['user_id']?.toString();
      final userId = AuthService.instance.userId;
      if (msgUserId == userId) {
        AppLogger.info('💬 Skipping own message $msgId');
        return;
      }

      _trackRealtimeId(msgId);

      final db = await DBService.instance.database;

      if (eventType == 'DELETE') {
        final now = DateTime.now().millisecondsSinceEpoch;
        await db.update(
          'messages',
          {'deletedAt': now, 'updatedAt': now},
          where: 'id = ?',
          whereArgs: [msgId],
        );
      } else {
        // Encrypted messages are opened first; if the key has not arrived the
        // message is picked up by the next full download.
        final openedMsg = await E2ee.openRow('messages', msgData);
        if (openedMsg == null) return;
        // Convert snake_case to camelCase
        final localMsg = _fromRemote('messages', openedMsg);
        AppLogger.info(
          '   📝 Converted to localMsg: id=${localMsg['id']}, groupId=${localMsg['groupId']}',
        );

        final existing = await db.query(
          'messages',
          where: 'id = ?',
          whereArgs: [msgId],
          limit: 1,
        );

        if (existing.isEmpty) {
          AppLogger.info('   ➕ New message, inserting to DB...');
          await db.insert(
            'messages',
            localMsg,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          AppLogger.info('   ✅ Inserted msgId=$msgId to database');
        } else {
          // last_write_wins
          final localUpdated = (existing.first['updatedAt'] as int?) ?? 0;
          final remoteUpdated = (localMsg['updatedAt'] as int?) ?? 0;
          if (remoteUpdated >= localUpdated) {
            AppLogger.info(
              '   🔄 Message exists, updating (remote=$remoteUpdated >= local=$localUpdated)',
            );
            await db.update(
              'messages',
              localMsg,
              where: 'id = ?',
              whereArgs: [msgId],
            );
            AppLogger.info('   ✅ Updated msgId=$msgId in database');
          } else {
            AppLogger.info('   ⏭️  Skipping update: local is newer');
          }
        }
      }

      // Notify UI
      _changeController.add(
        RealtimeChangeEvent(table: 'messages', eventType: eventType, id: msgId),
      );
    } catch (e) {
      AppLogger.info('⚠️ Broadcast handle error: $e');
    }
  }

  /// Handle incoming realtime change
  Future<void> _handleChange(
    String table,
    String eventType,
    PostgresChangePayload payload,
  ) async {
    try {
      final userId = AuthService.instance.userId;
      final data = eventType == 'DELETE'
          ? payload.oldRecord
          : payload.newRecord;
      if (data.isEmpty) return;

      final id = data['id']?.toString();
      if (id == null) return;

      // Skip changes made by this user (already in local DB)
      final changeUserId =
          data['user_id']?.toString() ?? data['created_by']?.toString();
      if (changeUserId == userId) return;

      AppLogger.info(
        '📡 Realtime [$table] $eventType from $changeUserId (id: $id)',
      );

      // Track this ID to prevent re-upload during sync
      _trackRealtimeId(id);

      final db = await DBService.instance.database;
      String? changedGroupId = data['group_id']?.toString();

      if (eventType == 'DELETE') {
        // Soft delete locally
        final now = DateTime.now().millisecondsSinceEpoch;
        await db.update(
          table,
          {'deletedAt': now, 'updatedAt': now},
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        // Encrypted rows are opened first (skipped until the key arrives).
        final openedData = await E2ee.openRow(
          table,
          Map<String, dynamic>.from(data),
        );
        if (openedData == null) return;
        // Convert remote snake_case to local camelCase
        final localData = _fromRemote(table, openedData);
        changedGroupId = localData['groupId'] as String?;

        final existing = await db.query(
          table,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existing.isEmpty) {
          if (table == 'accounts' && localData['openingBalance'] == null) {
            localData.remove('openingBalance');
          }
          await db.insert(
            table,
            localData,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else {
          if (table == 'accounts' && localData['openingBalance'] == null) {
            localData['openingBalance'] = existing.first['openingBalance'] ?? 0;
          }
          // last_write_wins: only update if remote is newer
          final localUpdated = (existing.first['updatedAt'] as int?) ?? 0;
          final remoteUpdated = (localData['updatedAt'] as int?) ?? 0;
          if (remoteUpdated >= localUpdated) {
            await db.update(table, localData, where: 'id = ?', whereArgs: [id]);
          }
        }
      }

      if (table == 'categories') {
        await DBService.instance.dedupeCategories(groupId: changedGroupId);
      }

      // Tell the user about what another member just did.
      if (eventType == 'INSERT' &&
          (table == 'transactions' ||
              table == 'gold_transactions' ||
              table == 'messages')) {
        unawaited(_notifyActivity(table, data, changeUserId));
      }

      // Notify UI
      _changeController.add(
        RealtimeChangeEvent(table: table, eventType: eventType, id: id),
      );
    } catch (e) {
      AppLogger.info('⚠️ Realtime handle error [$table/$eventType]: $e');
    }
  }

  // ---- Group activity notifications ----
  static const prefNotifyGroupActivity = 'notify_group_activity';
  final Map<String, String> _nameCache = {};
  final Map<String, DateTime> _lastTxFrom = {};

  Future<String> _displayName(String? uid) async {
    if (uid == null || uid.isEmpty) return 'Anggota';
    final cached = _nameCache[uid];
    if (cached != null) return cached;
    try {
      final row = await _supabase
          .from('users')
          .select('full_name,email')
          .eq('id', uid)
          .maybeSingle();
      final full = row?['full_name']?.toString().trim() ?? '';
      final email = row?['email']?.toString() ?? '';
      final name = full.isNotEmpty
          ? full
          : (email.contains('@') ? email.split('@').first : 'Anggota');
      _nameCache[uid] = name;
      return name;
    } catch (_) {
      return 'Anggota';
    }
  }

  Future<void> _notifyActivity(
    String table,
    Map<String, dynamic> row,
    String? fromUser,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(prefNotifyGroupActivity) ?? true)) return;

      final groupId = row['group_id']?.toString();
      if (groupId == null || groupId.isEmpty) return;

      if (table == 'transactions') {
        if (fromUser != null) _lastTxFrom[fromUser] = DateTime.now();
      } else {
        // Typing "makan 35rb" in group chat produces a message, a transaction
        // and a bot reply. The transaction notification already covers it.
        await Future<void>.delayed(const Duration(seconds: 2));
        final last = fromUser == null ? null : _lastTxFrom[fromUser];
        if (last != null && DateTime.now().difference(last).inSeconds < 10) {
          return;
        }
      }

      final who = await _displayName(fromUser);
      final body = switch (table) {
        'transactions' => transactionActivityBody(who, row),
        'gold_transactions' => goldActivityBody(who, row),
        _ => messageActivityBody(who, row),
      };
      if (body == null) return;

      final groups = await DBService.instance.getGroups();
      final title = groups
          .where((g) => g.id == groupId)
          .map((g) => g.name)
          .firstOrNull;

      await PushService.instance.showLocal(
        title ?? tr('Grup', 'Group'),
        body,
        data: {
          'type': table == 'messages' ? 'group_message' : 'group_transaction',
          'group_id': groupId,
        },
        id: row['id'].hashCode & 0x7fffffff,
      );
    } catch (e) {
      AppLogger.info('⚠️ Activity notification failed: $e');
    }
  }

  @visibleForTesting
  void trackRealtimeIdForTest(String id) => _trackRealtimeId(id);

  void _trackRealtimeId(String id) {
    _recentRealtimeIds.add(id);
    // Prevent unbounded growth
    if (_recentRealtimeIds.length > _maxRealtimeIdCache) {
      final toRemove = _recentRealtimeIds
          .take(_recentRealtimeIds.length - _maxRealtimeIdCache)
          .toList();
      _recentRealtimeIds.removeAll(toRemove);
    }
  }

  /// Unsubscribe from a group
  Future<void> unsubscribeFromGroup(String groupId) async {
    final channel = _groupChannels.remove(groupId);
    await channel?.unsubscribe();
  }

  /// Refresh subscriptions (call after group changes)
  Future<void> refreshSubscriptions() async {
    final groups = await DBService.instance.getGroups();
    final currentGroupIds = _groupChannels.keys.toSet();
    final newGroupIds = groups.map((g) => g.id).toSet();

    // Unsubscribe from groups we left
    for (final gid in currentGroupIds.difference(newGroupIds)) {
      await unsubscribeFromGroup(gid);
    }

    // Subscribe to new groups
    for (final gid in newGroupIds.difference(currentGroupIds)) {
      await subscribeToGroup(gid);
    }
  }

  /// Unsubscribe from all active channels (e.g. on logout/account deletion)
  /// without closing the shared change stream.
  Future<void> unsubscribeAll() async {
    for (final channel in _groupChannels.values) {
      await channel.unsubscribe();
    }
    _groupChannels.clear();
    await _personalChannel?.unsubscribe();
    _personalChannel = null;
    await _broadcastChannel?.unsubscribe();
    _broadcastChannel = null;
    _recentRealtimeIds.clear();
    _nameCache.clear();
    _lastTxFrom.clear();
  }

  /// Dispose all resources
  Future<void> dispose() async {
    await unsubscribeAll();
    await _changeController.close();
  }

  // ── Column conversion (same logic as SyncService) ──

  Map<String, Object?> _fromRemote(String table, Map<String, dynamic> remote) {
    final out = <String, Object?>{};
    final excludeRemoteColumns = <String, Set<String>>{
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
          // Parse and ensure UTC interpretation for correct epoch
          var dt = DateTime.parse(value.toString());
          if (!dt.isUtc) dt = dt.toUtc();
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

/// Event emitted when realtime data changes
class RealtimeChangeEvent {
  final String table;
  final String eventType; // INSERT, UPDATE, DELETE
  final String id;

  RealtimeChangeEvent({
    required this.table,
    required this.eventType,
    required this.id,
  });

  @override
  String toString() => 'RealtimeChange($table/$eventType/$id)';
}
