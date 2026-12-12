import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';

/// Professional auto-sync service for offline-first architecture
/// Local-first: all data saved locally first, then synced to cloud when network available
class AutoSyncService {
  AutoSyncService._();
  static final AutoSyncService instance = AutoSyncService._();

  final _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  Timer? _syncTimer;

  bool _isOnline = false;
  bool _isSyncing = false;
  DateTime? _lastSyncTime;

  final _pendingSync = <String, List<Map<String, dynamic>>>{};

  // Rows waiting for the cloud are kept on disk too, so closing the app while
  // offline does not lose a group chat message (messages are not re-uploaded by
  // the periodic SyncService).
  static const _pendingPrefsKey = 'auto_sync_pending_v1';

  void _enqueue(String table, Map<String, dynamic> row) {
    _pendingSync.putIfAbsent(table, () => []).add(row);
    unawaited(_savePending());
  }

  /// Uploads one row, sealed first when its Group is encrypted. Throws
  /// [GroupKeyUnavailable] (so the caller keeps it queued) rather than ever
  /// sending an encrypted Group's data readable.
  Future<void> _upsertSealed(String table, Map<String, dynamic> row) async {
    final sealed = await E2ee.sealRow(table, row);
    await Supabase.instance.client.from(table).upsert(sealed);
  }

  Future<void> _savePending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hasAny = _pendingSync.values.any((l) => l.isNotEmpty);
      if (!hasAny) {
        await prefs.remove(_pendingPrefsKey);
      } else {
        await prefs.setString(_pendingPrefsKey, jsonEncode(_pendingSync));
      }
    } catch (e) {
      AppLogger.warn('Could not save the pending sync queue: $e');
    }
  }

  /// Reloads the saved queue after a restart, keeping only rows that belong
  /// to the person who is logged in now.
  Future<void> _loadPending({String? userIdForTest}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingPrefsKey);
      if (raw == null) return;
      final me = userIdForTest ?? AuthService.instance.userId;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      decoded.forEach((table, rows) {
        final kept = [
          for (final r in (rows as List))
            if (r is Map && me != null && r['user_id'] == me)
              Map<String, dynamic>.from(r),
        ];
        if (kept.isNotEmpty) {
          _pendingSync.putIfAbsent(table, () => []).addAll(kept);
        }
      });
      await _savePending();
    } catch (e) {
      AppLogger.warn('Could not load the pending sync queue: $e');
    }
  }

  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncTime => _lastSyncTime;

  String? _normalizeAccountId(String? accountId) {
    if (accountId == null || accountId.isEmpty) return null;
    if (accountId.startsWith('saving_')) return null;
    if (DBService.instance.isVirtualUnassignedAccountId(accountId)) return null;
    return accountId;
  }

  @visibleForTesting
  void debugEnqueue(String table, Map<String, dynamic> row) =>
      _enqueue(table, row);

  @visibleForTesting
  Future<void> debugRestart({required String userId}) async {
    await Future<void>.delayed(Duration.zero); // let pending saves finish
    _pendingSync.clear();
    await _loadPending(userIdForTest: userId);
  }

  /// Initialize auto-sync service
  Future<void> initialize() async {
    await _loadPending();
    // Check initial connectivity
    final result = await _connectivity.checkConnectivity();
    _isOnline = !result.contains(ConnectivityResult.none);

    // Listen to connectivity changes
    _connectivitySubscription = _connectivity.onConnectivityChanged.listen((
      results,
    ) {
      final wasOnline = _isOnline;
      _isOnline = !results.contains(ConnectivityResult.none);

      // If we just came online, trigger sync
      if (!wasOnline && _isOnline) {
        _triggerSync();
      }
    });

    // Periodic sync every 1 hour as fallback (in case realtime/edge function fails)
    // Primary sync is now realtime events + immediate priority table sync
    _syncTimer = Timer.periodic(const Duration(hours: 1), (_) {
      if (_isOnline && !_isSyncing) {
        AppLogger.info('⏰ Performing 1-hour fallback sync');
        _triggerSync();
      }
    });

    if (_isOnline && _pendingSync.isNotEmpty) unawaited(_triggerSync());

    // Listen to realtime events - trigger immediate sync for priority tables
    RealtimeSyncService.instance.onChange.listen((event) {
      _handleRealtimeEvent(event);
    });
  }

  /// Tables that should trigger immediate sync (high priority)
  static const _priorityTables = {
    'transactions',
    'gold_holdings',
    'gold_transactions',
    'goals',
    'accounts',
  };

  /// Handle realtime event - possibly trigger immediate sync
  void _handleRealtimeEvent(RealtimeChangeEvent event) {
    // For priority tables, sync immediately instead of waiting 5 minutes
    if (_priorityTables.contains(event.table) && _isOnline && !_isSyncing) {
      AppLogger.info(
        '⚡ Priority table changed (${event.table}) - syncing immediately',
      );
      _triggerSync();
    }
  }

  /// Get pending sync count
  int get pendingSyncCount {
    return _pendingSync.values.fold(0, (sum, list) => sum + list.length);
  }

  /// Sync a single message to Supabase
  Future<void> syncMessage(Message message) async {
    // Only group chat is shared; personal chat stays on this phone.
    final groupId = message.groupId;
    if (groupId == null || groupId.isEmpty) return;

    final row = {
      'id': message.id,
      'group_id': groupId,
      'user_id': AuthService.instance.userId,
      'text': message.text,
      'is_system': message.isSystem,
      'created_at': message.createdAt.toUtc().toIso8601String(),
      'updated_at': message.createdAt.toUtc().toIso8601String(),
      if (message.card != null) 'card': message.card,
    };

    if (!_isOnline) {
      _enqueue('messages', row);
      return;
    }

    try {
      try {
        await _upsertSealed('messages', row);
      } catch (e) {
        // The cloud may not have the card column yet: send the text alone.
        if (!row.containsKey('card')) rethrow;
        final plain = {...row}..remove('card');
        await _upsertSealed('messages', plain);
      }
    } catch (e) {
      _enqueue('messages', row);
      // Try again soon; waiting for the hourly sync would hide it for too long.
      Timer(const Duration(seconds: 15), () {
        if (_isOnline && !_isSyncing) _triggerSync();
      });
    }
  }

  /// Sync a single transaction to Supabase
  Future<void> syncTransaction(TransactionModel transaction) async {
    // Personal data stays local. Cloud sync only for group-scoped data.
    if (transaction.groupId == null || transaction.groupId!.isEmpty) {
      return;
    }

    if (!_isOnline) {
      // Queue for later sync
      _enqueue('transactions', {
        'id': transaction.id,
        'message_id': transaction.messageId,
        'amount': transaction.amount,
        'currency': transaction.currency,
        'category': transaction.category,
        'description': transaction.description,
        'date': transaction.date.toUtc().toIso8601String(),
        'created_at': transaction.createdAt.toUtc().toIso8601String(),
        'is_income': transaction.isIncome,
        'type': transaction.type,
        'scope': transaction.scope,
        'group_id': transaction.groupId,
        'account_id': _normalizeAccountId(transaction.accountId),
        'goal_id': transaction.goalId,
        'user_id': AuthService.instance.userId,
      });
      return;
    }

    try {
      // Validate foreign keys before syncing to avoid constraint errors
      // Only validate if FK is NON-NULL (null is valid for goal/non-account transactions)

      // Check if accountId is valid (only if set)
      if (transaction.accountId != null && transaction.accountId!.isNotEmpty) {
        final normalized = _normalizeAccountId(transaction.accountId);
        if (normalized == null) {
          await _syncTransactionSafe(transaction, dropAccount: true);
          return;
        }
        final account = await DBService.instance.getAccount(normalized);
        if (account == null) {
          // Account deleted, nullify for sync
          AppLogger.info(
            '⚠️  Transaction accountId (${transaction.accountId}) no longer exists, syncing with null',
          );
          // Sync with null accountId
          await _syncTransactionSafe(transaction, dropAccount: true);
          return;
        }
      }

      // Check if goalId is valid (only if set)
      if (transaction.goalId != null && transaction.goalId!.isNotEmpty) {
        final goal = await DBService.instance.getGoal(transaction.goalId!);
        if (goal == null) {
          // Goal deleted, nullify for sync
          AppLogger.info(
            '⚠️  Transaction goalId (${transaction.goalId}) no longer exists, syncing with null',
          );
          // Sync with null goalId
          await _syncTransactionSafe(transaction, dropGoal: true);
          return;
        }
      }

      // Both FKs valid or properly null, sync normally
      await _syncTransactionSafe(transaction);
    } catch (e) {
      // Store in pending queue if sync fails
      _enqueue('transactions', {
        'id': transaction.id,
        'message_id': transaction.messageId,
        'amount': transaction.amount,
        'currency': transaction.currency,
        'category': transaction.category,
        'description': transaction.description,
        'date': transaction.date.toUtc().toIso8601String(),
        'created_at': transaction.createdAt.toUtc().toIso8601String(),
        'is_income': transaction.isIncome,
        'type': transaction.type,
        'scope': transaction.scope,
        'group_id': transaction.groupId,
        'account_id': _normalizeAccountId(transaction.accountId),
        'goal_id': transaction.goalId,
        'user_id': AuthService.instance.userId,
      });
    }
  }

  /// [dropAccount] / [dropGoal] send the row without that link: the account
  /// or goal was deleted here, and the cloud would refuse a row pointing at it.
  Future<void> _syncTransactionSafe(
    TransactionModel transaction, {
    bool dropAccount = false,
    bool dropGoal = false,
  }) async {
    final accountId = dropAccount ? null : transaction.accountId;
    final goalId = dropGoal ? null : transaction.goalId;
    try {
      await _upsertSealed('transactions', {
        'id': transaction.id,
        'message_id': transaction.messageId,
        'amount': transaction.amount,
        'currency': transaction.currency,
        'category': transaction.category,
        'description': transaction.description,
        'date': transaction.date.toUtc().toIso8601String(),
        'created_at': transaction.createdAt.toUtc().toIso8601String(),
        'is_income': transaction.isIncome,
        'type': transaction.type,
        'scope': transaction.scope,
        'group_id': transaction.groupId,
        'account_id': _normalizeAccountId(accountId),
        'goal_id': goalId,
        'user_id': AuthService.instance.userId,
      });
    } catch (e) {
      AppLogger.info('⚠️  Transaction sync failed: $e');
      // Store in pending queue
      _enqueue('transactions', {
        'id': transaction.id,
        'message_id': transaction.messageId,
        'amount': transaction.amount,
        'currency': transaction.currency,
        'category': transaction.category,
        'description': transaction.description,
        'date': transaction.date.toUtc().toIso8601String(),
        'created_at': transaction.createdAt.toUtc().toIso8601String(),
        'is_income': transaction.isIncome,
        'type': transaction.type,
        'scope': transaction.scope,
        'group_id': transaction.groupId,
        'account_id': _normalizeAccountId(accountId),
        'goal_id': goalId,
        'user_id': AuthService.instance.userId,
      });
    }
  }

  /// Trigger full sync of pending items
  Future<void> _triggerSync() async {
    if (_isSyncing || !_isOnline || _pendingSync.isEmpty) return;

    _isSyncing = true;
    try {
      // Sync all pending transactions
      final pendingTransactions = _pendingSync['transactions'] ?? [];
      if (pendingTransactions.isNotEmpty) {
        for (final item in pendingTransactions) {
          item['account_id'] = _normalizeAccountId(
            item['account_id'] as String?,
          );
        }
        try {
          // Sealed for encrypted Groups; rows whose key has not arrived stay
          // queued (never sent readable).
          final ready = await E2ee.sealRows(
            'transactions',
            pendingTransactions,
          );
          if (ready.isNotEmpty) {
            await Supabase.instance.client.from('transactions').upsert(ready);
          }
          final sentIds = {for (final r in ready) r['id']};
          _pendingSync['transactions'] = [
            for (final r in pendingTransactions)
              if (!sentIds.contains(r['id'])) r,
          ];
          await _savePending();
        } catch (_) {
          // Keep in queue for retry
        }
      }

      final pendingMessages = _pendingSync['messages'] ?? [];
      if (pendingMessages.isNotEmpty) {
        try {
          final ready = await E2ee.sealRows('messages', pendingMessages);
          if (ready.isNotEmpty) {
            try {
              await Supabase.instance.client.from('messages').upsert(ready);
            } catch (_) {
              // The cloud may not have the card column yet: text only.
              await Supabase.instance.client.from('messages').upsert([
                for (final m in ready) {...m}..remove('card'),
              ]);
            }
          }
          final sentIds = {for (final r in ready) r['id']};
          _pendingSync['messages'] = [
            for (final r in pendingMessages)
              if (!sentIds.contains(r['id'])) r,
          ];
          await _savePending();
        } catch (_) {
          // Keep in queue for retry
        }
      }

      _lastSyncTime = DateTime.now();
    } finally {
      _isSyncing = false;
    }
  }

  /// Manually trigger sync
  Future<void> syncNow() async {
    await _triggerSync();
  }

  /// Dispose resources
  void dispose() {
    _connectivitySubscription?.cancel();
    _syncTimer?.cancel();
  }
}
