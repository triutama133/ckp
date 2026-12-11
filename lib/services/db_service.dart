import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' hide Category;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/models/models.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/builtin_categories.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/group_permissions.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/push_service.dart';

// Re-export models so existing imports still work
export 'package:catatan_keuangan_pintar/models/models.dart';

class DBService {
  DBService._privateConstructor();
  static final DBService instance = DBService._privateConstructor();
  static const String virtualUnassignedAccountId = 'virtual_unassigned';

  Database? _db;
  final SupabaseClient _supabase = Supabase.instance.client;
  static const int _sqliteBusyRetryAttempts = 4;
  static const Duration _sqliteBusyRetryDelay = Duration(milliseconds: 150);

  bool isVirtualUnassignedAccountId(String id) {
    return id == virtualUnassignedAccountId ||
        id.startsWith('$virtualUnassignedAccountId:');
  }

  String _virtualUnassignedAccountIdFor(String? groupId) {
    if (groupId == null || groupId.isEmpty) return virtualUnassignedAccountId;
    return '$virtualUnassignedAccountId:$groupId';
  }

  String? _normalizeRemoteAccountId(String? accountId) {
    if (accountId == null || accountId.isEmpty) return null;
    if (accountId.startsWith('saving_')) return null;
    if (isVirtualUnassignedAccountId(accountId)) return null;
    return accountId;
  }

  Future<double> getUnassignedBalance({String? groupId}) async {
    final db = await database;
    String where = 'deletedAt IS NULL AND accountId IS NULL AND goalId IS NULL';
    final args = <Object?>[];
    if (groupId == null || groupId.isEmpty) {
      where += ' AND groupId IS NULL';
    } else {
      where += ' AND groupId = ?';
      args.add(groupId);
    }

    // Exclude internal helper rows that should not represent wallet balance.
    where += " AND NOT (type = 'transfer_in' AND isIncome = 0)";

    final rows = await db.rawQuery('''
      SELECT COALESCE(SUM(
        CASE WHEN isIncome = 1 THEN amount ELSE -amount END
      ), 0) AS total
      FROM transactions
      WHERE $where
      ''', args);
    return ((rows.first['total'] as num?) ?? 0).toDouble();
  }

  Future<Account> getVirtualUnassignedAccount({String? groupId}) async {
    final balance = await getUnassignedBalance(groupId: groupId);
    return Account(
      id: _virtualUnassignedAccountIdFor(groupId),
      name: tr('Belum Dialokasikan', 'Unassigned'),
      type: 'virtual',
      icon: '🧩',
      balance: balance,
      color: '#6B7280',
      createdAt: DateTime.now(),
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
    );
  }

  Future<void> _notifyGroupMembers({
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

      final members = await _supabase
          .from('group_members')
          .select('user_id')
          .eq('group_id', groupId)
          .eq('status', 'accepted')
          .timeout(const Duration(seconds: 2));
      if (members is! List || members.isEmpty) return;

      final now = DateTime.now().toUtc().toIso8601String();
      final rows = <Map<String, dynamic>>[];
      for (final m in members) {
        final uid = (m as Map)['user_id']?.toString();
        if (uid == null || uid.isEmpty || uid == actorId) continue;
        rows.add({
          'id':
              'notif_${DateTime.now().millisecondsSinceEpoch}_${uid}_${const Uuid().v4().substring(0, 8)}',
          'user_id': uid,
          'title': title,
          'body': body,
          'type': type,
          'data': {'group_id': groupId, 'actor_id': actorId, ...?data},
          'is_read': false,
          'created_at': now,
        });
      }
      if (rows.isNotEmpty) {
        try {
          await _supabase
              .from('notifications')
              .insert(rows)
              .timeout(const Duration(seconds: 2));
        } catch (e) {
          print(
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
      print('⚠️ Notify group members failed group=$groupId type=$type err=$e');
      // best effort only; data operation should not fail because notification fails
    }
  }

  Future<void> _upsertRemoteGroupAccount(
    Account account, {
    int? deletedAtMs,
  }) async {
    final groupId = account.groupId;
    if (groupId == null || groupId.isEmpty) return;
    final row = {
      'id': account.id,
      'name': account.name,
      'type': account.type,
      'icon': account.icon,
      'balance': account.balance,
      'opening_balance': account.openingBalance,
      'color': account.color,
      'created_at': account.createdAt.toUtc().toIso8601String(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      'scope': account.scope,
      'group_id': groupId,
      'user_id': AuthService.instance.userId,
      if (deletedAtMs != null)
        'deleted_at': DateTime.fromMillisecondsSinceEpoch(
          deletedAtMs,
        ).toUtc().toIso8601String(),
    };
    try {
      try {
        await _supabase.from('accounts').upsert(row);
      } catch (e) {
        if (!e.toString().contains('opening_balance')) rethrow;
        final fallback = {...row}..remove('opening_balance');
        await _supabase.from('accounts').upsert(fallback);
      }
    } catch (_) {}
  }

  Future<void> _upsertRemoteGroupGoal(
    Goal goal, {
    int? deletedAtMs,
    bool? isActiveOverride,
  }) async {
    final groupId = goal.groupId;
    if (groupId == null || groupId.isEmpty) return;
    try {
      await _supabase.from('goals').upsert({
        'id': goal.id,
        'name': goal.name,
        'description': goal.description,
        'target_amount': goal.targetAmount,
        'current_amount': goal.currentAmount,
        'target_date': goal.targetDate?.toUtc().toIso8601String(),
        'icon': goal.icon,
        'color': goal.color,
        'created_at': goal.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'is_active': isActiveOverride ?? goal.isActive,
        'scope': goal.scope,
        'group_id': groupId,
        'user_id': AuthService.instance.userId,
        'account_id': goal.accountId,
        'completed_at': goal.completedAt?.toUtc().toIso8601String(),
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _upsertRemoteGroupTransaction(
    TransactionModel tx, {
    int? deletedAtMs,
  }) async {
    final groupId = tx.groupId;
    if (groupId == null || groupId.isEmpty) return;

    // Deliberately off. Group transactions already reach the cloud through
    // AutoSyncService.syncTransaction (right after saving) and the periodic
    // SyncService upload, which also carries edits and deletions. A third,
    // direct push here would only upload the same row twice, and its awaited
    // call sites would make an offline delete wait for the timeout.
    // (The row-level security this once waited for was fixed on 2026-10-31.)
    const skipRemoteSync = true;
    if (skipRemoteSync) {
      debugPrint(
        '⏭️ [DBService] Skipping remote sync for group transaction (RLS not ready)',
      );
      return;
    }

    try {
      debugPrint(
        '🔄 [DBService] Upserting transaction ${tx.id} to Supabase for group $groupId',
      );

      final payload = {
        'id': tx.id,
        'message_id': tx.messageId,
        'amount': tx.amount,
        'currency': tx.currency,
        'category': tx.category,
        'description': tx.description,
        'date': tx.date.toUtc().toIso8601String(),
        'created_at': tx.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'is_income': tx.isIncome,
        'type': tx.type,
        'scope': tx.scope,
        'group_id': groupId,
        'account_id': _normalizeRemoteAccountId(tx.accountId),
        'goal_id': tx.goalId,
        'image_url': tx.imageUrl,
        'voice_url': tx.voiceUrl,
        'user_id': AuthService.instance.userId,
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      };

      debugPrint('📦 [DBService] Payload: $payload');

      final response = await _supabase
          .from('transactions')
          .upsert(payload)
          .select()
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              debugPrint(
                '⚠️ [DBService] Supabase upsert timeout for transaction ${tx.id}',
              );
              throw TimeoutException('Supabase upsert timeout');
            },
          );

      debugPrint(
        '✅ [DBService] Transaction ${tx.id} upserted to Supabase: $response',
      );
    } catch (e, stackTrace) {
      debugPrint('❌ [DBService] Failed to upsert transaction to Supabase: $e');
      debugPrint('Stack trace: $stackTrace');
      // Silently fail - local transaction is already saved
    }
  }

  Future<void> _upsertRemoteGroupGoldType(
    GoldType type, {
    int? deletedAtMs,
  }) async {
    final groupId = type.groupId;
    if (groupId == null || groupId.isEmpty) return;
    try {
      await _supabase.from('gold_types').upsert({
        'id': type.id,
        'name': type.name,
        'price_per_gram': type.pricePerGram,
        'currency': type.currency,
        'created_at': type.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'user_id': type.userId ?? AuthService.instance.userId,
        'scope': type.scope,
        'group_id': groupId,
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _upsertRemoteGroupGoldHolding(
    GoldHolding holding, {
    int? deletedAtMs,
  }) async {
    final groupId = holding.groupId;
    if (groupId == null || groupId.isEmpty) return;
    try {
      await _supabase.from('gold_holdings').upsert({
        'id': holding.id,
        'type_id': holding.typeId,
        'grams': holding.grams,
        'purchase_price': holding.purchasePrice,
        'created_at': holding.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'user_id': holding.userId ?? AuthService.instance.userId,
        'scope': holding.scope,
        'group_id': groupId,
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<void> _upsertRemoteGroupGoldTransaction(
    GoldTransaction tx, {
    int? deletedAtMs,
  }) async {
    final groupId = tx.groupId;
    if (groupId == null || groupId.isEmpty) return;
    try {
      await _supabase.from('gold_transactions').upsert({
        'id': tx.id,
        'type_id': tx.typeId,
        'tx_type': tx.txType,
        'mode': tx.mode,
        'grams': tx.grams,
        'price_per_gram': tx.pricePerGram,
        'total_value': tx.totalValue,
        'date': tx.date.toUtc().toIso8601String(),
        'note': tx.note,
        'created_at': tx.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'user_id': tx.userId ?? AuthService.instance.userId,
        'scope': tx.scope,
        'group_id': groupId,
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB('catatan_keuangan.db');
    return _db!;
  }

  Future<Database> _initDB(String fileName) async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final path = join(documentsDirectory.path, fileName);

    return openDatabase(
      path,
      version:
          32, // v32 adds installments (cicilan / PayLater); v31 adds ious; v30 adds top-up pair columns; v29 adds detected_transactions; v28 adds recurring_rules; v27 adds budgets; v26 adds query/sync indexes; v25 adds accounts.openingBalance; v24 adds messages.card
      onConfigure: (db) async {
        // Improve write concurrency and reduce "database is locked" stalls.
        await db.rawQuery('PRAGMA journal_mode=WAL;');
        await db.rawQuery('PRAGMA busy_timeout=8000;');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            text TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            isSystem INTEGER DEFAULT 0,
            groupId TEXT,
            deletedAt INTEGER,
            card TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE transactions (
            id TEXT PRIMARY KEY,
            messageId TEXT,
            amount REAL,
            currency TEXT,
            category TEXT,
            description TEXT,
            date INTEGER,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            isIncome INTEGER,
            type TEXT,
            accountId TEXT,
            goalId TEXT,
            imageUrl TEXT,
            voiceUrl TEXT,
            deletedAt INTEGER,
            scope TEXT DEFAULT 'personal',
            groupId TEXT
          )
        ''');

        // categories table for user-managed categories
        await db.execute('''
          CREATE TABLE IF NOT EXISTS categories (
            id TEXT PRIMARY KEY,
            name TEXT,
            type TEXT,
            keywords TEXT,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            deletedAt INTEGER
          )
        ''');

        // accounts table untuk sumber dana
        await db.execute('''
          CREATE TABLE accounts (
            id TEXT PRIMARY KEY,
            name TEXT,
            type TEXT,
            icon TEXT,
            balance REAL DEFAULT 0,
            openingBalance REAL DEFAULT 0,
            color TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            deletedAt INTEGER,
            scope TEXT DEFAULT 'personal',
            groupId TEXT
          )
        ''');

        // goals table untuk target tabungan
        await db.execute('''
          CREATE TABLE goals (
            id TEXT PRIMARY KEY,
            name TEXT,
            description TEXT,
            targetAmount REAL,
            currentAmount REAL DEFAULT 0,
            targetDate INTEGER,
            icon TEXT,
            color TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            completedAt INTEGER,
            isActive INTEGER DEFAULT 1,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            accountId TEXT,
            deletedAt INTEGER
          )
        ''');

        // groups table untuk kolaborasi
        await db.execute('''
          CREATE TABLE groups (
            id TEXT PRIMARY KEY,
            name TEXT,
            description TEXT,
            icon TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            createdBy TEXT,
            deletedAt INTEGER
          )
        ''');

        // group_members table: membership, role and status
        await db.execute('''
          CREATE TABLE group_members (
            id TEXT PRIMARY KEY,
            groupId TEXT,
            userId TEXT,
            role TEXT DEFAULT 'member',
            status TEXT DEFAULT 'invited',
            joinedAt INTEGER,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            deletedAt INTEGER
          )
        ''');

        // group_invites table: token-based invites for sharing
        await db.execute('''
          CREATE TABLE group_invites (
            id TEXT PRIMARY KEY,
            groupId TEXT,
            token TEXT,
            createdBy TEXT,
            createdAt INTEGER,
            expiresAt INTEGER,
            usedAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1
          )
        ''');

        // gold types (brand) table
        await db.execute('''
          CREATE TABLE gold_types (
            id TEXT PRIMARY KEY,
            name TEXT,
            pricePerGram REAL,
            currency TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            deletedAt INTEGER
          )
        ''');

        // monthly category budgets
        await db.execute('''
          CREATE TABLE IF NOT EXISTS budgets (
            id TEXT PRIMARY KEY,
            category TEXT NOT NULL,
            limitAmount REAL NOT NULL,
            period TEXT DEFAULT 'monthly',
            alertThreshold REAL DEFAULT 0.8,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            userId TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            deletedAt INTEGER,
            version INTEGER DEFAULT 1
          )
        ''');

        // recurring / planned bills
        await db.execute('''
          CREATE TABLE IF NOT EXISTS recurring_rules (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            amount REAL NOT NULL,
            type TEXT DEFAULT 'expense',
            category TEXT,
            accountId TEXT,
            frequency TEXT DEFAULT 'monthly',
            nextDueDate INTEGER NOT NULL,
            isActive INTEGER DEFAULT 1,
            autoCreate INTEGER DEFAULT 0,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            userId TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            deletedAt INTEGER,
            version INTEGER DEFAULT 1
          )
        ''');

        // gold holdings summary per type
        await db.execute('''
          CREATE TABLE gold_holdings (
            id TEXT PRIMARY KEY,
            typeId TEXT,
            grams REAL DEFAULT 0,
            purchasePrice REAL,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            deletedAt INTEGER
          )
        ''');

        // gold transactions history
        await db.execute('''
          CREATE TABLE gold_transactions (
            id TEXT PRIMARY KEY,
            typeId TEXT,
            txType TEXT, -- buy/sell/installment
            mode TEXT, -- physical/digital/installment
            grams REAL,
            pricePerGram REAL,
            totalValue REAL,
            date INTEGER,
            note TEXT,
            createdAt INTEGER,
            updatedAt INTEGER,
            version INTEGER DEFAULT 1,
            userId TEXT,
            scope TEXT DEFAULT 'personal',
            groupId TEXT,
            deletedAt INTEGER
          )
        ''');

        await db.execute('''
          CREATE TABLE detected_transactions (
            id TEXT PRIMARY KEY,
            sourcePackage TEXT NOT NULL,
            sourceApp TEXT NOT NULL,
            rawTitle TEXT,
            rawBody TEXT,
            amount REAL NOT NULL,
            currency TEXT NOT NULL,
            isIncome INTEGER NOT NULL,
            type TEXT NOT NULL,
            suggestedCategory TEXT,
            suggestedAccountId TEXT,
            pairAccountId TEXT,
            pairSourceApp TEXT,
            merchant TEXT,
            status TEXT NOT NULL DEFAULT 'pending',
            detectedAt INTEGER NOT NULL,
            resolvedAt INTEGER,
            savedTxId TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE ious (
            id TEXT PRIMARY KEY,
            direction TEXT NOT NULL,
            person TEXT NOT NULL,
            amount REAL NOT NULL,
            paidAmount REAL NOT NULL DEFAULT 0,
            currency TEXT NOT NULL DEFAULT 'IDR',
            note TEXT,
            accountId TEXT,
            txId TEXT,
            scope TEXT NOT NULL DEFAULT 'personal',
            groupId TEXT,
            status TEXT NOT NULL DEFAULT 'open',
            createdAt INTEGER NOT NULL,
            settledAt INTEGER
          )
        ''');

        await db.execute('''
          CREATE TABLE installments (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            provider TEXT,
            monthlyAmount REAL NOT NULL,
            totalMonths INTEGER NOT NULL,
            paidMonths INTEGER NOT NULL DEFAULT 0,
            currency TEXT NOT NULL DEFAULT 'IDR',
            startDate INTEGER NOT NULL,
            nextDueDate INTEGER NOT NULL,
            accountId TEXT,
            scope TEXT NOT NULL DEFAULT 'personal',
            groupId TEXT,
            status TEXT NOT NULL DEFAULT 'active',
            createdAt INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE installment_payments (
            txId TEXT PRIMARY KEY,
            planId TEXT NOT NULL
          )
        ''');

        // seed default account (Cash)
        await db.insert('accounts', {
          'id': 'default_cash',
          'name': tr('Kas', 'Cash'),
          'type': 'cash',
          'icon': '💵',
          'balance': 0,
          'color': '#4CAF50',
          'createdAt': DateTime.now().millisecondsSinceEpoch,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
          'version': 1,
          'userId': 'local_user',
          'scope': 'personal',
        });

        // seed builtin categories from BUILTIN_CATEGORIES into categories table
        for (final entry in BUILTIN_CATEGORIES) {
          final name = entry['category'] as String;
          final type = entry['type'] as String;
          final kws = (entry['keywords'] as List).cast<String>().join(',');
          final id =
              'builtin_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
          await db.insert('categories', {
            'id': id,
            'name': name,
            'type': type,
            'keywords': kws,
            'createdAt': DateTime.now().millisecondsSinceEpoch,
            'updatedAt': DateTime.now().millisecondsSinceEpoch,
            'version': 1,
            'userId': 'local_user',
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }

        await _createIndexes(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // add isIncome column with default 0
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN isIncome INTEGER DEFAULT 0',
          );
        }
        if (oldVersion < 3) {
          // add isSystem to messages
          await db.execute(
            'ALTER TABLE messages ADD COLUMN isSystem INTEGER DEFAULT 0',
          );
        }
        if (oldVersion < 4) {
          // add type to transactions
          await db.execute('ALTER TABLE transactions ADD COLUMN type TEXT');
        }
        if (oldVersion < 5) {
          // Backfill: mark old transactions as 'saving' when description/category suggests tabungan/tabung/simpan/setor/tarik
          await db.execute(
            "UPDATE transactions SET type = 'saving' WHERE (type IS NULL OR type = '') AND (LOWER(COALESCE(description,'')) LIKE '%tabung%' OR LOWER(COALESCE(description,'')) LIKE '%tabungan%' OR LOWER(COALESCE(description,'')) LIKE '%simpan%' OR LOWER(COALESCE(description,'')) LIKE '%setor%' OR LOWER(COALESCE(description,'')) LIKE '%tarik%' OR LOWER(COALESCE(category,'')) LIKE '%tabung%' OR LOWER(COALESCE(category,'')) LIKE '%tabungan%')",
          );
        }
        if (oldVersion < 6) {
          // add deletedAt for soft-delete
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN deletedAt INTEGER',
          );
        }
        if (oldVersion < 7) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS categories (
              id TEXT PRIMARY KEY,
              name TEXT,
              type TEXT,
              keywords TEXT,
              createdAt INTEGER
            )
          ''');
          // seed builtin categories during upgrade as well
          for (final entry in BUILTIN_CATEGORIES) {
            final name = entry['category'] as String;
            final type = entry['type'] as String;
            final kws = (entry['keywords'] as List).cast<String>().join(',');
            final id =
                'builtin_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
            await db.insert('categories', {
              'id': id,
              'name': name,
              'type': type,
              'keywords': kws,
              'createdAt': DateTime.now().millisecondsSinceEpoch,
            }, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
        if (oldVersion < 8) {
          // Add new columns to transactions
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN accountId TEXT',
            );
          } catch (_) {}
          try {
            await db.execute('ALTER TABLE transactions ADD COLUMN goalId TEXT');
          } catch (_) {}
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN imageUrl TEXT',
            );
          } catch (_) {}
          try {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN voiceUrl TEXT',
            );
          } catch (_) {}

          // Add groupId to messages
          try {
            await db.execute('ALTER TABLE messages ADD COLUMN groupId TEXT');
          } catch (_) {}

          // Create new tables
          await db.execute('''
            CREATE TABLE IF NOT EXISTS accounts (
              id TEXT PRIMARY KEY,
              name TEXT,
              type TEXT,
              icon TEXT,
              balance REAL DEFAULT 0,
              color TEXT,
              createdAt INTEGER,
              deletedAt INTEGER
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS goals (
              id TEXT PRIMARY KEY,
              name TEXT,
              description TEXT,
              targetAmount REAL,
              currentAmount REAL DEFAULT 0,
              targetDate INTEGER,
              icon TEXT,
              color TEXT,
              createdAt INTEGER,
              completedAt INTEGER,
              isActive INTEGER DEFAULT 1,
              scope TEXT DEFAULT 'personal',
              groupId TEXT
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS groups (
              id TEXT PRIMARY KEY,
              name TEXT,
              description TEXT,
              icon TEXT,
              createdAt INTEGER,
              createdBy TEXT
            )
          ''');

          // Seed default cash account
          await db.insert('accounts', {
            'id': 'default_cash',
            'name': tr('Kas', 'Cash'),
            'type': 'cash',
            'icon': '💵',
            'balance': 0,
            'color': '#4CAF50',
            'createdAt': DateTime.now().millisecondsSinceEpoch,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        if (oldVersion < 9) {
          // Add scope column to accounts and transactions to distinguish personal/shared
          try {
            await db.execute(
              "ALTER TABLE accounts ADD COLUMN scope TEXT DEFAULT 'personal'",
            );
          } catch (_) {}
          try {
            await db.execute(
              "ALTER TABLE transactions ADD COLUMN scope TEXT DEFAULT 'personal'",
            );
          } catch (_) {}
        }
        if (oldVersion < 10) {
          try {
            await db.execute(
              "ALTER TABLE transactions ADD COLUMN groupId TEXT",
            );
          } catch (_) {}
        }
        if (oldVersion < 11) {
          // membership and invite tables
          await db.execute('''
            CREATE TABLE IF NOT EXISTS group_members (
              id TEXT PRIMARY KEY,
              groupId TEXT,
              userId TEXT,
              role TEXT DEFAULT 'member',
              status TEXT DEFAULT 'invited',
              joinedAt INTEGER
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS group_invites (
              id TEXT PRIMARY KEY,
              groupId TEXT,
              token TEXT,
              createdBy TEXT,
              createdAt INTEGER,
              expiresAt INTEGER,
              usedAt INTEGER
            )
          ''');
        }
        if (oldVersion < 12) {
          // Add scope + groupId to goals
          try {
            await db.execute(
              "ALTER TABLE goals ADD COLUMN scope TEXT DEFAULT 'personal'",
            );
          } catch (_) {}
          try {
            await db.execute('ALTER TABLE goals ADD COLUMN groupId TEXT');
          } catch (_) {}
        }
        if (oldVersion < 13) {
          // Add sync columns for offline-first sync
          final cols = [
            "ALTER TABLE messages ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE messages ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE messages ADD COLUMN userId TEXT",
            "ALTER TABLE messages ADD COLUMN deletedAt INTEGER",
            "ALTER TABLE transactions ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE transactions ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE transactions ADD COLUMN userId TEXT",
            "ALTER TABLE categories ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE categories ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE categories ADD COLUMN userId TEXT",
            "ALTER TABLE categories ADD COLUMN deletedAt INTEGER",
            "ALTER TABLE accounts ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE accounts ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE accounts ADD COLUMN userId TEXT",
            "ALTER TABLE goals ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE goals ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE goals ADD COLUMN userId TEXT",
            "ALTER TABLE goals ADD COLUMN deletedAt INTEGER",
            "ALTER TABLE groups ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE groups ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE groups ADD COLUMN deletedAt INTEGER",
            "ALTER TABLE group_members ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE group_members ADD COLUMN version INTEGER DEFAULT 1",
            "ALTER TABLE group_members ADD COLUMN deletedAt INTEGER",
            "ALTER TABLE group_invites ADD COLUMN updatedAt INTEGER",
            "ALTER TABLE group_invites ADD COLUMN version INTEGER DEFAULT 1",
          ];
          for (final sql in cols) {
            try {
              await db.execute(sql);
            } catch (_) {}
          }

          final now = DateTime.now().millisecondsSinceEpoch;
          try {
            await db.execute(
              'UPDATE messages SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE transactions SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE categories SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE accounts SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE goals SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE groups SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE group_members SET updatedAt = COALESCE(updatedAt, joinedAt, ?)',
              [now],
            );
          } catch (_) {}
          try {
            await db.execute(
              'UPDATE group_invites SET updatedAt = COALESCE(updatedAt, createdAt, ?)',
              [now],
            );
          } catch (_) {}
        }
        if (oldVersion < 14) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS gold_types (
                id TEXT PRIMARY KEY,
                name TEXT,
                pricePerGram REAL,
                currency TEXT,
                createdAt INTEGER,
                updatedAt INTEGER,
                version INTEGER DEFAULT 1,
                userId TEXT,
                scope TEXT DEFAULT 'personal',
                groupId TEXT,
                deletedAt INTEGER
              )
            ''');
          } catch (_) {}
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS gold_holdings (
                id TEXT PRIMARY KEY,
                typeId TEXT,
                grams REAL DEFAULT 0,
                purchasePrice REAL,
                createdAt INTEGER,
                updatedAt INTEGER,
                version INTEGER DEFAULT 1,
                userId TEXT,
                scope TEXT DEFAULT 'personal',
                groupId TEXT,
                deletedAt INTEGER
              )
            ''');
          } catch (_) {}
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS gold_transactions (
                id TEXT PRIMARY KEY,
                typeId TEXT,
                txType TEXT,
                mode TEXT,
                grams REAL,
                pricePerGram REAL,
                totalValue REAL,
                date INTEGER,
                note TEXT,
                createdAt INTEGER,
                updatedAt INTEGER,
                version INTEGER DEFAULT 1,
                userId TEXT,
                scope TEXT DEFAULT 'personal',
                groupId TEXT,
                deletedAt INTEGER
              )
            ''');
          } catch (_) {}
        }
        if (oldVersion < 15) {
          // Add purchasePrice column to gold_holdings
          try {
            await db.execute(
              "ALTER TABLE gold_holdings ADD COLUMN purchasePrice REAL",
            );
          } catch (_) {}
        }
        if (oldVersion < 16) {
          // Add groupId column to accounts for group wallet support
          try {
            await db.execute("ALTER TABLE accounts ADD COLUMN groupId TEXT");
          } catch (_) {}
        }
        if (oldVersion < 17) {
          // Add createdAt column to group_members for sync compatibility
          try {
            await db.execute(
              "ALTER TABLE group_members ADD COLUMN createdAt INTEGER",
            );
          } catch (_) {}
        }
        if (oldVersion < 18) {
          try {
            await db.execute(
              "ALTER TABLE gold_holdings ADD COLUMN scope TEXT DEFAULT 'personal'",
            );
          } catch (_) {}
          try {
            await db.execute(
              "ALTER TABLE gold_holdings ADD COLUMN groupId TEXT",
            );
          } catch (_) {}
          try {
            await db.execute(
              "ALTER TABLE gold_transactions ADD COLUMN scope TEXT DEFAULT 'personal'",
            );
          } catch (_) {}
          try {
            await db.execute(
              "ALTER TABLE gold_transactions ADD COLUMN groupId TEXT",
            );
          } catch (_) {}
        }
        if (oldVersion < 19) {
          // Add accountId and scope columns to categories for wallet-specific categories
          try {
            await db.execute(
              "ALTER TABLE categories ADD COLUMN accountId TEXT",
            );
          } catch (_) {}
          try {
            await db.execute(
              "ALTER TABLE categories ADD COLUMN scope TEXT DEFAULT 'global'",
            );
          } catch (_) {}
        }
        if (oldVersion < 20) {
          // Force ensure accountId and scope exist (in case v19 upgrade failed)
          try {
            await db.execute(
              "ALTER TABLE categories ADD COLUMN accountId TEXT",
            );
          } catch (_) {}
          try {
            await db.execute(
              "ALTER TABLE categories ADD COLUMN scope TEXT DEFAULT 'global'",
            );
          } catch (_) {}
        }
        if (oldVersion < 21) {
          // Migrate categories from accountId-based to scope/groupId-based
          try {
            await db.execute("ALTER TABLE categories ADD COLUMN groupId TEXT");
          } catch (_) {}
          // Update existing categories: account-specific become personal, global stay global but we'll change to personal
          await db.execute(
            "UPDATE categories SET scope = 'personal' WHERE scope = 'global' OR scope IS NULL",
          );
          // Remove accountId column as it's no longer needed
          try {
            await db.execute("ALTER TABLE categories DROP COLUMN accountId");
          } catch (_) {}
        }
        if (oldVersion < 22) {
          // Add scope and groupId to gold_types for group-based gold management
          try {
            await db.execute(
              "ALTER TABLE gold_types ADD COLUMN scope TEXT DEFAULT 'personal'",
            );
          } catch (_) {}
          try {
            await db.execute("ALTER TABLE gold_types ADD COLUMN groupId TEXT");
          } catch (_) {}
        }
        if (oldVersion < 23) {
          // Add accountId to goals for linking goals to specific bank accounts
          try {
            await db.execute("ALTER TABLE goals ADD COLUMN accountId TEXT");
          } catch (_) {}
        }
        if (oldVersion < 23) {
          // Add accountId to goals for linking goals to specific accounts
          try {
            await db.execute("ALTER TABLE goals ADD COLUMN accountId TEXT");
          } catch (_) {}
        }
        if (oldVersion < 24) {
          // Reply cards (JSON) so they survive a restart and can be shared
          try {
            await db.execute("ALTER TABLE messages ADD COLUMN card TEXT");
          } catch (_) {}
        }
        if (oldVersion < 25) {
          // Starting balance per account. Backfill so each account keeps the
          // balance it shows today: opening = balance - (income - expense).
          try {
            await db.execute(
              'ALTER TABLE accounts ADD COLUMN openingBalance REAL DEFAULT 0',
            );
          } catch (_) {}
          try {
            await db.execute('''
              UPDATE accounts SET openingBalance = COALESCE(balance, 0) - (
                SELECT COALESCE(SUM(CASE WHEN isIncome = 1 THEN amount ELSE -amount END), 0)
                FROM transactions
                WHERE transactions.accountId = accounts.id AND transactions.deletedAt IS NULL
              )
            ''');
          } catch (_) {}
        }
        if (oldVersion < 26) {
          await createIndexes(db);
        }
        if (oldVersion < 27) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS budgets (
                id TEXT PRIMARY KEY,
                category TEXT NOT NULL,
                limitAmount REAL NOT NULL,
                period TEXT DEFAULT 'monthly',
                alertThreshold REAL DEFAULT 0.8,
                scope TEXT DEFAULT 'personal',
                groupId TEXT,
                userId TEXT,
                createdAt INTEGER,
                updatedAt INTEGER,
                deletedAt INTEGER,
                version INTEGER DEFAULT 1
              )
            ''');
          } catch (_) {}
          try {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_budgets_group ON budgets(groupId, deletedAt)',
            );
          } catch (_) {}
        }
        if (oldVersion < 28) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS recurring_rules (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                amount REAL NOT NULL,
                type TEXT DEFAULT 'expense',
                category TEXT,
                accountId TEXT,
                frequency TEXT DEFAULT 'monthly',
                nextDueDate INTEGER NOT NULL,
                isActive INTEGER DEFAULT 1,
                autoCreate INTEGER DEFAULT 0,
                scope TEXT DEFAULT 'personal',
                groupId TEXT,
                userId TEXT,
                createdAt INTEGER,
                updatedAt INTEGER,
                deletedAt INTEGER,
                version INTEGER DEFAULT 1
              )
            ''');
          } catch (_) {}
          try {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_recurring_group ON recurring_rules(groupId, deletedAt)',
            );
          } catch (_) {}
        }
        if (oldVersion < 29) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS detected_transactions (
                id TEXT PRIMARY KEY,
                sourcePackage TEXT NOT NULL,
                sourceApp TEXT NOT NULL,
                rawTitle TEXT,
                rawBody TEXT,
                amount REAL NOT NULL,
                currency TEXT NOT NULL,
                isIncome INTEGER NOT NULL,
                type TEXT NOT NULL,
                suggestedCategory TEXT,
                suggestedAccountId TEXT,
                merchant TEXT,
                status TEXT NOT NULL DEFAULT 'pending',
                detectedAt INTEGER NOT NULL,
                resolvedAt INTEGER,
                savedTxId TEXT
              )
            ''');
          } catch (_) {}
          try {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_detected_tx_status ON detected_transactions(status, detectedAt DESC)',
            );
          } catch (_) {}
        }
        if (oldVersion < 30) {
          try {
            await db.execute(
              'ALTER TABLE detected_transactions ADD COLUMN pairAccountId TEXT',
            );
          } catch (_) {}
          try {
            await db.execute(
              'ALTER TABLE detected_transactions ADD COLUMN pairSourceApp TEXT',
            );
          } catch (_) {}
        }
        if (oldVersion < 31) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS ious (
                id TEXT PRIMARY KEY,
                direction TEXT NOT NULL,
                person TEXT NOT NULL,
                amount REAL NOT NULL,
                paidAmount REAL NOT NULL DEFAULT 0,
                currency TEXT NOT NULL DEFAULT 'IDR',
                note TEXT,
                accountId TEXT,
                txId TEXT,
                scope TEXT NOT NULL DEFAULT 'personal',
                groupId TEXT,
                status TEXT NOT NULL DEFAULT 'open',
                createdAt INTEGER NOT NULL,
                settledAt INTEGER
              )
            ''');
          } catch (_) {}
          try {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_ious_status ON ious(status, groupId, createdAt DESC)',
            );
          } catch (_) {}
        }
        if (oldVersion < 32) {
          try {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS installments (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                provider TEXT,
                monthlyAmount REAL NOT NULL,
                totalMonths INTEGER NOT NULL,
                paidMonths INTEGER NOT NULL DEFAULT 0,
                currency TEXT NOT NULL DEFAULT 'IDR',
                startDate INTEGER NOT NULL,
                nextDueDate INTEGER NOT NULL,
                accountId TEXT,
                scope TEXT NOT NULL DEFAULT 'personal',
                groupId TEXT,
                status TEXT NOT NULL DEFAULT 'active',
                createdAt INTEGER NOT NULL
              )
            ''');
          } catch (_) {}
          try {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_installments_status ON installments(status, groupId, nextDueDate ASC)',
            );
          } catch (_) {}
          try {
            await db.execute(
              'CREATE TABLE IF NOT EXISTS installment_payments (txId TEXT PRIMARY KEY, planId TEXT NOT NULL)',
            );
          } catch (_) {}
        }
      },
      onOpen: (db) async {
        // Seed the built-in category catalog ONCE per install, then clean out
        // the old Indonesian-only seed rows nobody used. (It used to re-seed
        // on every open, so a deleted built-in category came back.)
        try {
          await _seedCategoryCatalogOnce(db);
        } catch (_) {
          // ignore - safe best-effort
        }
      },
    );
  }

  static const _catalogSeedFlag = 'category_catalog_seeded_v2';

  /// Inserts the built-in catalog and removes unused legacy seed rows. Runs
  /// once (flag in SharedPreferences); safe to call again.
  static Future<void> _seedCategoryCatalogOnce(Database db) async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_catalogSeedFlag) == true) return;
    } catch (_) {
      // No prefs available (e.g. unit tests): still seed, just don't persist.
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final stored = <String>{};
    for (final entry in BUILTIN_CATEGORIES) {
      final name = entry['category'] as String;
      stored.add(name);
      final kws = (entry['keywords'] as List).cast<String>().join(',');
      await db.insert('categories', {
        'id':
            'builtin_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}',
        'name': name,
        'type': entry['type'] as String,
        'keywords': kws,
        'createdAt': now,
        'updatedAt': now,
        'version': 1,
        'userId': 'local_user',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // Drop old built-in rows that are not part of the new catalog AND that no
    // transaction, budget or recurring bill refers to. Anything in use stays
    // (it still resolves to an icon and a translated label).
    try {
      final legacy = await db.query(
        'categories',
        columns: ['id', 'name'],
        where: "id LIKE 'builtin_%' AND (groupId IS NULL OR groupId = '')",
      );
      for (final row in legacy) {
        final name = row['name'] as String?;
        if (name == null || stored.contains(name)) continue;
        var used = false;
        for (final t in const ['transactions', 'budgets', 'recurring_rules']) {
          try {
            final n = Sqflite.firstIntValue(
              await db.rawQuery('SELECT COUNT(*) FROM $t WHERE category = ?', [
                name,
              ]),
            );
            if ((n ?? 0) > 0) used = true;
          } catch (_) {
            used = true; // unknown → keep, never lose data
          }
        }
        if (!used) {
          await db.delete(
            'categories',
            where: 'id = ?',
            whereArgs: [row['id']],
          );
        }
      }
    } catch (_) {}

    try {
      await prefs?.setBool(_catalogSeedFlag, true);
    } catch (_) {}
  }

  /// Creates query and sync indexes on core tables (safe to run repeatedly).
  static Future<void> createIndexes(DatabaseExecutor db) async {
    const statements = [
      'CREATE INDEX IF NOT EXISTS idx_transactions_date ON transactions(date, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_account ON transactions(accountId, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_group ON transactions(groupId, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_sync ON transactions(updatedAt, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_accounts_group ON accounts(groupId, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_goals_group ON goals(groupId, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_budgets_group ON budgets(groupId, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_recurring_group ON recurring_rules(groupId, deletedAt)',
      'CREATE INDEX IF NOT EXISTS idx_messages_group_created ON messages(groupId, createdAt)',
      'CREATE INDEX IF NOT EXISTS idx_detected_tx_status ON detected_transactions(status, detectedAt DESC)',
      'CREATE INDEX IF NOT EXISTS idx_ious_status ON ious(status, groupId, createdAt DESC)',
      'CREATE INDEX IF NOT EXISTS idx_installments_status ON installments(status, groupId, nextDueDate ASC)',
      // Also here so a database already opened at version 32 gets it.
      'CREATE TABLE IF NOT EXISTS installment_payments (txId TEXT PRIMARY KEY, planId TEXT NOT NULL)',
    ];
    for (final sql in statements) {
      try {
        await db.execute(sql);
      } catch (_) {}
    }
  }

  Future<void> _createIndexes(DatabaseExecutor db) => createIndexes(db);

  Future<void> insertMessage(Message message) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = message.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await _runWithSqliteBusyRetry(() async {
      await db.insert(
        'messages',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  /// Updates the serialized rich card payload of an existing chat message so
  /// post-save edits (e.g., category, amount, account, undo) stay in sync.
  Future<void> updateMessageCard(String messageId, String? cardJson) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _runWithSqliteBusyRetry(() async {
      await db.rawUpdate(
        'UPDATE messages SET card = ?, updatedAt = ?, '
        'version = COALESCE(version, 0) + 1 WHERE id = ?',
        [cardJson, now, messageId],
      );
    });
  }

  Future<void> deleteMessage(String messageId) async {
    final db = await database;
    // Soft-delete associated transactions first so account balances, goals,
    // and cloud sync roll back consistently.
    final linked = await db.query(
      'transactions',
      columns: ['id'],
      where: 'messageId = ? AND deletedAt IS NULL',
      whereArgs: [messageId],
    );
    final linkedIds = [for (final r in linked) r['id'] as String];
    if (linkedIds.isNotEmpty) {
      await deleteTransactionsSoft(linkedIds);
    }
    // Delete the message
    await db.delete('messages', where: 'id = ?', whereArgs: [messageId]);
    // Group chat is shared: also hide it in the cloud so it does not come
    // back on the next catch-up (only your own messages can be changed).
    unawaited(() async {
      try {
        final nowIso = DateTime.now().toUtc().toIso8601String();
        await _supabase
            .from('messages')
            .update({'deleted_at': nowIso, 'updated_at': nowIso})
            .eq('id', messageId);
      } catch (_) {}
    }());
  }

  Future<int> clearMessagesForContext(String? groupId) async {
    final db = await database;
    if (groupId == null || groupId.isEmpty) {
      return db.delete(
        'messages',
        where: '(groupId IS NULL OR groupId = \'\' OR groupId = \'null\')',
      );
    }
    return db.delete('messages', where: 'groupId = ?', whereArgs: [groupId]);
  }

  /// Reverse the account balance or goal progress effect of a transaction row.
  Future<void> _reverseTransactionEffect(Map<String, Object?> row) async {
    final amount = (row['amount'] as num?)?.toDouble() ?? 0;
    final isIncome = (row['isIncome'] as int?) == 1;
    final delta = isIncome ? -amount : amount;

    final goalId = row['goalId'] as String?;
    if (goalId != null && goalId.isNotEmpty) {
      try {
        await updateGoalProgress(goalId, delta);
      } catch (_) {}
      return;
    }

    final accountId = row['accountId'] as String?;
    if (accountId == null ||
        accountId.isEmpty ||
        accountId.startsWith('saving_')) {
      return;
    }
    if (isVirtualUnassignedAccountId(accountId)) return;
    final account = await getAccount(accountId);
    if (account == null) return;
    await updateAccountBalance(account.id, account.balance + delta);
  }

  /// Apply the account balance or goal progress effect of [tx].
  Future<void> _applyTransactionEffect(TransactionModel tx) async {
    final delta = tx.isIncome ? tx.amount : -tx.amount;
    final goalId = tx.goalId;
    if (goalId != null && goalId.isNotEmpty) {
      try {
        await updateGoalProgress(goalId, delta);
      } catch (_) {}
      return;
    }

    final accountId = tx.accountId;
    if (accountId == null ||
        accountId.isEmpty ||
        accountId.startsWith('saving_') ||
        isVirtualUnassignedAccountId(accountId)) {
      return;
    }
    final account = await getAccount(accountId);
    if (account == null) return;
    await updateAccountBalance(account.id, account.balance + delta);
  }

  Future<String?> _findTransferCounterpartId(
    Database db,
    Map<String, Object?> row,
  ) async {
    final type = row['type'] as String?;
    if (type != 'transfer_out' && type != 'transfer_in') return null;
    final counterpartType = type == 'transfer_out'
        ? 'transfer_in'
        : 'transfer_out';
    final amount = (row['amount'] as num?)?.toDouble() ?? 0;
    final dateMs = (row['date'] as num?)?.toInt() ?? 0;
    final groupId = row['groupId'] as String?;
    final id = row['id'] as String?;
    final groupClause = (groupId == null || groupId.isEmpty)
        ? "(groupId IS NULL OR groupId = '')"
        : 'groupId = ?';
    final args = <Object?>[
      id ?? '',
      counterpartType,
      amount,
      dateMs - 2000,
      dateMs + 2000,
      if (groupId != null && groupId.isNotEmpty) groupId,
    ];
    final matches = await db.rawQuery('''
      SELECT id FROM transactions
      WHERE deletedAt IS NULL
        AND id != ?
        AND type = ?
        AND ABS(amount - ?) < 0.001
        AND date BETWEEN ? AND ?
        AND $groupClause
      ORDER BY ABS(date - $dateMs) ASC
      LIMIT 1
      ''', args);
    return matches.isEmpty ? null : matches.first['id'] as String?;
  }

  Future<void> deleteTransaction(String transactionId) async {
    final db = await database;
    final old = await db.query(
      'transactions',
      where: 'id = ? AND deletedAt IS NULL',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (old.isEmpty) return;

    final idsToDelete = <String>[transactionId];
    final twinId = await _findTransferCounterpartId(db, old.first);
    if (twinId != null) {
      idsToDelete.add(twinId);
    }
    await deleteTransactionsSoft(idsToDelete);
  }

  Future<void> insertTransaction(TransactionModel tx) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = tx.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await _runWithSqliteBusyRetry(() async {
      await db.insert(
        'transactions',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    // Never block local write on remote sync/notif path.
    unawaited(
      _upsertRemoteGroupTransaction(
        tx,
      ).timeout(const Duration(seconds: 3), onTimeout: () {}),
    );
    if (tx.groupId != null && tx.groupId!.isNotEmpty) {
      final amount = formatRupiah(tx.amount);
      unawaited(
        _notifyGroupMembers(
          groupId: tx.groupId!,
          title: 'Transaksi Grup Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menambahkan transaksi $amount',
          type: 'group_transaction_update',
          data: {'transaction_id': tx.id},
        ).timeout(const Duration(seconds: 3), onTimeout: () {}),
      );
    }
  }

  bool _isDatabaseBusyError(Object e) {
    if (e is! DatabaseException) return false;
    final msg = e.toString().toLowerCase();
    return msg.contains('database is locked') || msg.contains('database busy');
  }

  Future<void> _runWithSqliteBusyRetry(Future<void> Function() action) async {
    var attempt = 0;
    while (true) {
      try {
        await action();
        return;
      } catch (e) {
        if (!_isDatabaseBusyError(e) || attempt >= _sqliteBusyRetryAttempts) {
          rethrow;
        }
        attempt++;
        await Future<void>.delayed(_sqliteBusyRetryDelay * attempt);
      }
    }
  }

  Future<TransactionModel?> getTransactionById(String id) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'id = ? AND deletedAt IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : TransactionModel.fromMap(rows.first);
  }

  Future<void> _updateTransactionColumn(
    String id,
    String column,
    Object value,
  ) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _runWithSqliteBusyRetry(() async {
      await db.rawUpdate(
        'UPDATE transactions SET $column = ?, updatedAt = ?, '
        'version = COALESCE(version, 0) + 1 WHERE id = ?',
        [value, now, id],
      );
    });
    final tx = await getTransactionById(id);
    if (tx != null) {
      unawaited(
        _upsertRemoteGroupTransaction(
          tx,
        ).timeout(const Duration(seconds: 3), onTimeout: () {}),
      );
    }
  }

  /// Changes only the category of a saved transaction. Unlike re-inserting the
  /// row, this does not notify group members about a "new" transaction.
  Future<void> updateTransactionCategory(String id, String category) =>
      _updateTransactionColumn(id, 'category', category);

  /// Changes only the amount of a saved transaction and refreshes balances/goals.
  Future<void> updateTransactionAmount(String id, double amount) async {
    final old = await getTransactionById(id);
    await _updateTransactionColumn(id, 'amount', amount);
    if (old?.goalId != null && old!.goalId!.isNotEmpty) {
      final delta = (old.isIncome ? 1 : -1) * (amount - old.amount);
      if (delta != 0) {
        try {
          await updateGoalProgress(old.goalId!, delta);
        } catch (_) {}
      }
      return;
    }
    try {
      await recalculateAccountBalances();
    } catch (_) {}
  }

  /// Replaces an edited transaction while keeping linked accounts/goals in sync.
  Future<void> updateTransactionEdited(
    TransactionModel oldTx,
    TransactionModel updatedTx,
  ) async {
    final db = await database;
    final existing = await db.query(
      'transactions',
      columns: ['userId', 'version'],
      where: 'id = ?',
      whereArgs: [oldTx.id],
      limit: 1,
    );
    final existingUserId = existing.isNotEmpty
        ? existing.first['userId'] as String?
        : null;
    final existingVersion = existing.isNotEmpty
        ? ((existing.first['version'] as int?) ?? 1)
        : 1;

    await _reverseTransactionEffect(oldTx.toMap());
    final saved = updatedTx.copyWith(
      goalId: updatedTx.goalId ?? oldTx.goalId,
      messageId: updatedTx.messageId ?? oldTx.messageId,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = saved.toMap();
    map['updatedAt'] = now;
    map['version'] = existingVersion + 1;
    map['userId'] = existingUserId ?? AuthService.instance.userId;
    await _runWithSqliteBusyRetry(() async {
      await db.insert(
        'transactions',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    unawaited(
      _upsertRemoteGroupTransaction(
        saved,
      ).timeout(const Duration(seconds: 3), onTimeout: () {}),
    );
    await _applyTransactionEffect(saved);
  }

  Future<void> deleteTransactionsSoft(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    final placeholders = ids.map((_) => '?').join(',');
    final rows = await db.rawQuery(
      'SELECT * FROM transactions WHERE id IN ($placeholders) AND deletedAt IS NULL',
      ids,
    );
    final ts = DateTime.now().millisecondsSinceEpoch;
    final idsPlaceholders = ids.map((_) => '?').join(',');
    await db.rawUpdate(
      'UPDATE transactions SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id IN ($idsPlaceholders)',
      [ts, ts, ...ids],
    );

    // Reverse account balances or goal progress for all deleted transactions.
    for (final row in rows) {
      await _reverseTransactionEffect(row);
    }
    // A deleted installment payment also steps its plan back one month.
    await _revertInstallmentPayments([
      for (final row in rows) row['id'] as String,
    ]);

    for (final row in rows) {
      await _upsertRemoteGroupTransaction(
        TransactionModel.fromMap(row),
        deletedAtMs: ts,
      );
    }
    final affectedGroupIds = <String>{
      for (final row in rows)
        if ((row['groupId'] as String?) != null &&
            (row['groupId'] as String).isNotEmpty)
          (row['groupId'] as String),
    };
    for (final groupId in affectedGroupIds) {
      await _notifyGroupMembers(
        groupId: groupId,
        title: 'Transaksi Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menghapus beberapa transaksi grup',
        type: 'group_transaction_update',
        data: {'count': ids.length},
      );
    }
  }

  // Helper to ensure queries exclude soft-deleted rows
  String _notDeletedWhere(String baseWhere) {
    if (baseWhere.trim().isEmpty) return 'deletedAt IS NULL';
    return '($baseWhere) AND deletedAt IS NULL';
  }

  Future<List<TransactionModel>> getTransactionsBetween(
    DateTime start,
    DateTime end, {
    String? groupId,
  }) async {
    final db = await database;
    String whereClause = 'date >= ? AND date <= ? AND deletedAt IS NULL';
    final List<Object?> args = [
      start.millisecondsSinceEpoch,
      end.millisecondsSinceEpoch,
    ];
    if (groupId == null) {
      whereClause += " AND (groupId IS NULL OR groupId = '')";
    } else if (groupId != 'all') {
      whereClause += ' AND groupId = ?';
      args.add(groupId);
    }
    final maps = await db.query(
      'transactions',
      where: whereClause,
      whereArgs: args,
      orderBy: 'date DESC, createdAt DESC',
    );
    return maps.map((m) => TransactionModel.fromMap(m)).toList();
  }

  Future<List<TransactionModel>> getRecentTransactions(
    int limit, {
    String? groupId,
  }) async {
    final db = await database;
    String where = 'deletedAt IS NULL';
    final List<Object?> args = [];
    if (groupId == null) {
      where += " AND (groupId IS NULL OR groupId = '')";
    } else if (groupId != 'all') {
      where += ' AND groupId = ?';
      args.add(groupId);
    }
    final maps = await db.query(
      'transactions',
      where: where,
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'date DESC, createdAt DESC',
      limit: limit,
    );
    return maps.map((m) => TransactionModel.fromMap(m)).toList();
  }

  Future<Map<String, dynamic>> getTotalsBetween(
    DateTime start,
    DateTime end, {
    String? groupId,
    String? scope,
  }) async {
    final db = await database;
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;

    // build optional group/scope filter
    String extraSql = '';
    final extraArgs = <Object?>[];
    if (groupId != null) {
      if (groupId == 'all') {
        // no-op
      } else {
        extraSql += ' AND groupId = ?';
        extraArgs.add(groupId);
      }
    } else {
      extraSql += ' AND groupId IS NULL';
    }
    if (scope != null) {
      extraSql += ' AND scope = ?';
      extraArgs.add(scope);
    }

    // total income: see ledger_rules.dart (transfers and goal deposits are not earnings)
    final incomeRow = await db.rawQuery(
      'SELECT IFNULL(SUM(amount),0) as total FROM transactions WHERE $incomeRowsSql AND date BETWEEN ? AND ? AND deletedAt IS NULL $extraSql',
      [startMs, endMs, ...extraArgs],
    );
    final totalIncome = (incomeRow.first['total'] as num).toDouble();

    // total expense: see ledger_rules.dart (transfers and %_out rows are not spending)
    final expenseRow = await db.rawQuery(
      "SELECT IFNULL(SUM(amount),0) as total FROM transactions WHERE $expenseRowsSql AND date BETWEEN ? AND ? AND deletedAt IS NULL $extraSql",
      [startMs, endMs, ...extraArgs],
    );
    final totalExpense = (expenseRow.first['total'] as num).toDouble();

    // saving: compute deposits minus withdrawals
    // NEW: Goal transactions now use type='income' (deposit) or type='expense' (withdrawal) with goalId set
    // OLD: Legacy transactions still use type='saving' and type='saving_out'
    final savingRow = await db.rawQuery(
      '''
      SELECT
        IFNULL(SUM(CASE 
          WHEN type = 'saving' THEN amount 
          WHEN goalId IS NOT NULL AND type = 'income' THEN amount 
          ELSE 0 END),0) as saved,
        IFNULL(SUM(CASE 
          WHEN type = 'saving_out' THEN amount 
          WHEN goalId IS NOT NULL AND type = 'expense' THEN amount 
          ELSE 0 END),0) as saved_out
      FROM transactions
      WHERE date BETWEEN ? AND ? AND deletedAt IS NULL $extraSql
    ''',
      [startMs, endMs, ...extraArgs],
    );
    final saved = (savingRow.first['saved'] as num).toDouble();
    final savedOut = (savingRow.first['saved_out'] as num).toDouble();
    final netSaving = saved - savedOut;

    // investment: compute deposits minus withdrawals (investment_out)
    final investRow = await db.rawQuery(
      '''
      SELECT
        IFNULL(SUM(CASE WHEN type = 'investment' THEN amount ELSE 0 END),0) as invested,
        IFNULL(SUM(CASE WHEN type = 'investment_out' THEN amount ELSE 0 END),0) as invested_out
      FROM transactions
      WHERE date BETWEEN ? AND ? AND deletedAt IS NULL $extraSql
    ''',
      [startMs, endMs, ...extraArgs],
    );
    final invested = (investRow.first['invested'] as num).toDouble();
    final investedOut = (investRow.first['invested_out'] as num).toDouble();
    final netInvestment = invested - investedOut;

    // total transaction count (exclude soft-deleted)
    final countRow = await db.rawQuery(
      'SELECT COUNT(1) as c FROM transactions WHERE date BETWEEN ? AND ? AND deletedAt IS NULL $extraSql',
      [startMs, endMs, ...extraArgs],
    );
    final count = (countRow.first['c'] as int) ?? 0;

    // balance = income - expense (transfers to saving/investment already excluded from expense above)
    final balance = totalIncome - totalExpense;

    return {
      'income': totalIncome,
      'expense': totalExpense,
      'saving': netSaving,
      'investment': netInvestment,
      'count': count,
      'balance': balance,
    };
  }

  /// Savings and investments held today, all time. Goal money is not counted
  /// from transactions: a goal linked to an account already sits inside that
  /// account's balance, and one without an account is added from its own
  /// progress, so nothing is counted twice.
  Future<Map<String, double>> getHeldAssets({
    String? groupId,
    String? scope,
  }) async {
    final db = await database;
    var extraSql = '';
    final extraArgs = <Object?>[];
    if (groupId != null) {
      if (groupId != 'all') {
        extraSql += ' AND groupId = ?';
        extraArgs.add(groupId);
      }
    } else {
      extraSql += ' AND groupId IS NULL';
    }
    if (scope != null) {
      extraSql += ' AND scope = ?';
      extraArgs.add(scope);
    }
    final rows = await db.rawQuery('''
      SELECT
        IFNULL(SUM(CASE WHEN type = 'saving' THEN amount WHEN type = 'saving_out' THEN -amount ELSE 0 END), 0) AS saved,
        IFNULL(SUM(CASE WHEN type = 'investment' THEN amount WHEN type = 'investment_out' THEN -amount ELSE 0 END), 0) AS invested
      FROM transactions
      WHERE goalId IS NULL AND deletedAt IS NULL $extraSql
    ''', extraArgs);
    var saved = (rows.first['saved'] as num).toDouble();
    final invested = (rows.first['invested'] as num).toDouble();

    final goals = await getGoals(
      activeOnly: false,
      groupId: groupId,
      scope: scope ?? (groupId == null ? 'personal' : null),
    );
    for (final g in goals) {
      if (g.accountId == null || g.accountId!.isEmpty) saved += g.currentAmount;
    }
    return {'saved': saved, 'invested': invested};
  }

  // New: get savings summary grouped by category or total
  Future<List<Map<String, Object?>>> getSavingsSummaryByPeriod({
    required DateTime start,
    required DateTime end,
    required String period, // 'day' | 'month' | 'year' | 'all'
    String? groupId,
    int limit = 100,
  }) async {
    final db = await database;
    final startMs = start.millisecondsSinceEpoch;
    final endMs = end.millisecondsSinceEpoch;
    late final String scopeWhere;
    late final List<Object?> scopeArgs;
    if (groupId == 'all') {
      scopeWhere = '1 = 1';
      scopeArgs = const [];
    } else if (groupId == null || groupId.isEmpty) {
      scopeWhere = "(groupId IS NULL OR groupId = '')";
      scopeArgs = const [];
    } else {
      scopeWhere = 'groupId = ?';
      scopeArgs = [groupId];
    }

    if (period == 'all') {
      final rows = await db.rawQuery('''
        SELECT
          IFNULL(SUM(CASE WHEN type = 'saving' THEN amount WHEN type = 'saving_out' THEN -amount ELSE 0 END),0) as net,
          IFNULL(SUM(CASE WHEN type = 'saving' THEN amount ELSE 0 END),0) as deposits,
          IFNULL(SUM(CASE WHEN type = 'saving_out' THEN amount ELSE 0 END),0) as withdrawals,
          IFNULL(MAX(COALESCE(date, createdAt)), 0) as lastAt
        FROM transactions
        WHERE deletedAt IS NULL AND $scopeWhere
      ''', scopeArgs);

      final r = rows.first;
      return [
        {
          'category': 'Semua',
          'net': (r['net'] as num).toDouble(),
          'deposits': (r['deposits'] as num).toDouble(),
          'withdrawals': (r['withdrawals'] as num).toDouble(),
          'count': 0,
          'lastAt': (r['lastAt'] as int?) ?? 0,
        },
      ];
    }

    final rows = await db.rawQuery(
      '''
      SELECT
        COALESCE(category, '-') as category,
        SUM(CASE WHEN type = 'saving' THEN amount ELSE 0 END) as deposits,
        SUM(CASE WHEN type = 'saving_out' THEN amount ELSE 0 END) as withdrawals,
        SUM(CASE WHEN type = 'saving' THEN amount WHEN type = 'saving_out' THEN -amount ELSE 0 END) as net,
        COUNT(1) as cnt,
        IFNULL(MAX(COALESCE(date, createdAt)), 0) as lastAt
      FROM transactions
      WHERE COALESCE(date, createdAt) BETWEEN ? AND ? AND deletedAt IS NULL
        AND $scopeWhere
        AND (type = 'saving' OR type = 'saving_out' OR LOWER(COALESCE(category, '')) LIKE '%tabung%')
      GROUP BY category
      ORDER BY net DESC
      LIMIT ?
    ''',
      [startMs, endMs, ...scopeArgs, limit],
    );

    // Normalize numeric types to Dart-friendly types
    return rows.map((r) {
      return {
        'category': r['category'] as String,
        'net': (r['net'] as num?)?.toDouble() ?? 0.0,
        'deposits': (r['deposits'] as num?)?.toDouble() ?? 0.0,
        'withdrawals': (r['withdrawals'] as num?)?.toDouble() ?? 0.0,
        'count': (r['cnt'] as int?) ?? 0,
        'lastAt': (r['lastAt'] as int?) ?? 0,
      };
    }).toList();
  }

  Future<List<Message>> getMessages() async {
    final db = await database;
    final maps = await db.query('messages', orderBy: 'createdAt DESC');
    final List<Message> items = [];
    for (final map in maps) {
      // try find transaction
      final txMaps = await db.query(
        'transactions',
        where: 'messageId = ?',
        whereArgs: [map['id']],
      );
      TransactionModel? tx;
      if (txMaps.isNotEmpty) {
        tx = TransactionModel.fromMap(txMaps.first);
      }
      items.add(Message.fromMap(map, tx: tx));
    }
    return items;
  }

  Future<List<Message>> getMessagesForGroup(String? groupId) async {
    final db = await database;
    String? where;
    List<Object?> args = [];
    if (groupId == null) {
      // personal messages: include legacy empty-string group IDs
      where =
          '(groupId IS NULL OR groupId = \'\' OR groupId = \'null\') AND (deletedAt IS NULL OR deletedAt = 0)';
    } else if (groupId == 'all') {
      where = '(deletedAt IS NULL OR deletedAt = 0)';
    } else {
      where = 'groupId = ? AND (deletedAt IS NULL OR deletedAt = 0)';
      args = [groupId];
    }
    final maps = await db.query(
      'messages',
      where: where,
      whereArgs: args,
      orderBy: 'createdAt DESC',
    );
    final List<Message> items = [];
    final currentUserId = AuthService.instance.userId;

    // Cache for user names to avoid duplicate queries
    final userNameCache = <String, String?>{};

    for (final map in maps) {
      final txMaps = await db.query(
        'transactions',
        where: 'messageId = ?',
        whereArgs: [map['id']],
      );
      TransactionModel? tx;
      if (txMaps.isNotEmpty) tx = TransactionModel.fromMap(txMaps.first);

      // Fetch sender name if not own message and not system
      String? senderName;
      final rawUserId = map['userId'] as String?;
      final rowGroupId = map['groupId'] as String?;
      final userId = (rawUserId == null || rawUserId.isEmpty)
          ? ((rowGroupId == null || rowGroupId.isEmpty) ? currentUserId : null)
          : rawUserId;
      final isSystem = (map['isSystem'] as int?) == 1;

      if (userId != null && userId != currentUserId) {
        // Check cache first
        if (userNameCache.containsKey(userId)) {
          senderName = userNameCache[userId];
        } else {
          // Query sender name from Supabase
          try {
            final userList = await Supabase.instance.client
                .from('users') // Correct table name
                .select('email')
                .eq('id', userId)
                .limit(1);

            if (userList.isNotEmpty) {
              final user = userList.first;
              // Extract name from email (before @)
              final email = user['email'] as String?;
              senderName = email?.split('@').first ?? userId.substring(0, 8);
            } else {
              senderName = userId.substring(0, 8); // Fallback to ID prefix
            }
          } catch (e) {
            print('⚠️ Error fetching user name for $userId: $e');
            senderName = userId.substring(0, 8); // Fallback to ID prefix
          }
          userNameCache[userId] = senderName;
        }
      }

      final normalizedMap = Map<String, Object?>.from(map);
      normalizedMap['userId'] = userId;
      items.add(Message.fromMap(normalizedMap, tx: tx, senderName: senderName));
    }

    return items;
  }

  // Category CRUD
  String _normalizeCategoryName(String name) {
    return name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  String _categoryStableId(
    String name,
    String type,
    String scope,
    String? groupId,
  ) {
    final normName = _normalizeCategoryName(
      name,
    ).replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final grp = (scope == 'group' ? (groupId ?? 'nogroup') : 'personal')
        .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
    return 'cat_${scope}_${grp}_${type}_$normName';
  }

  Future<void> dedupeCategories({String? groupId}) async {
    final db = await database;
    String where = 'deletedAt IS NULL';
    final args = <Object?>[];
    if (groupId != null && groupId.isNotEmpty) {
      where += ' AND groupId = ?';
      args.add(groupId);
    }
    final rows = await db.query(
      'categories',
      where: where,
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updatedAt DESC, createdAt DESC',
    );

    final seen = <String, String>{};
    final toDelete = <String>[];
    for (final row in rows) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      final scope = (row['scope'] as String?) ?? 'personal';
      final g = row['groupId'] as String?;
      final key =
          '${_normalizeCategoryName((row['name'] as String?) ?? '')}|${(row['type'] as String?) ?? ''}|$scope|${scope == 'group' ? (g ?? '') : ''}';
      if (!seen.containsKey(key)) {
        seen[key] = id;
      } else {
        toDelete.add(id);
      }
    }
    for (final id in toDelete) {
      await db.delete('categories', where: 'id = ?', whereArgs: [id]);
    }
  }

  Future<List<Category>> getCategories({
    String? groupId,
    bool includePersonal = true,
    bool includeGroup = true,
  }) async {
    final db = await database;
    final userId = AuthService.instance.userId;

    // If specific groupId requested, use simple logic
    if (groupId != null) {
      String whereClause = '';
      List<dynamic> whereArgs = [];
      List<String> conditions = [];

      if (includePersonal) {
        conditions.add('scope = ?');
        whereArgs.add('personal');
      }

      if (includeGroup) {
        conditions.add('(scope = ? AND groupId = ?)');
        whereArgs.addAll(['group', groupId]);
      }

      if (conditions.isNotEmpty) {
        whereClause = conditions.join(' OR ');
      }

      final maps = await db.query(
        'categories',
        where: whereClause.isNotEmpty ? whereClause : null,
        whereArgs: whereArgs.isNotEmpty ? whereArgs : null,
        orderBy: 'name ASC',
      );
      return maps.map((m) => Category.fromMap(m)).toList();
    }

    // No specific groupId: return categories from accessible groups
    final accessibleGroupIds = await getAccessibleGroupIds();
    final conditions = <String>[];
    final args = <Object?>[];

    if (includePersonal) {
      conditions.add('(c.scope = ? OR c.groupId IS NULL)');
      args.add('personal');
    }

    if (includeGroup && accessibleGroupIds.isNotEmpty) {
      conditions.add(
        'c.groupId IN (${accessibleGroupIds.map((_) => '?').join(',')})',
      );
      args.addAll(accessibleGroupIds);
    }

    if (conditions.isEmpty) {
      return [];
    }

    final maps = await db.rawQuery('''
      SELECT DISTINCT c.*
      FROM categories c
      WHERE ${conditions.join(' OR ')}
      ORDER BY c.name ASC
    ''', args);

    return maps.map((m) => Category.fromMap(m)).toList();
  }

  Future<void> insertCategory(Category c) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final scope = c.scope.isEmpty ? 'personal' : c.scope;
    final normName = _normalizeCategoryName(c.name);
    final stableId = c.id.startsWith('builtin_')
        ? c.id
        : _categoryStableId(c.name, c.type, scope, c.groupId);
    final existing = await db.query(
      'categories',
      columns: ['id', 'keywords', 'createdAt'],
      where:
          'LOWER(TRIM(name)) = ? AND type = ? AND scope = ? AND ((groupId IS NULL AND ? IS NULL) OR groupId = ?)',
      whereArgs: [
        normName,
        c.type,
        scope,
        scope == 'group' ? c.groupId : null,
        scope == 'group' ? c.groupId : null,
      ],
      limit: 1,
    );
    final map = c.toMap();
    map['id'] = existing.isNotEmpty
        ? existing.first['id']
        : (map['id'] as String?) ?? stableId;
    map['scope'] = scope;
    map['groupId'] = scope == 'group' ? c.groupId : null;
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    if (existing.isNotEmpty) {
      final oldKw = (existing.first['keywords'] as String?) ?? '';
      final newKw = (map['keywords'] as String?) ?? '';
      final merged = <String>{
        ...oldKw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty),
        ...newKw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty),
      };
      map['keywords'] = merged.join(', ');
      map['createdAt'] = existing.first['createdAt'] ?? map['createdAt'] ?? now;
    }
    await db.insert(
      'categories',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await dedupeCategories(groupId: scope == 'group' ? c.groupId : null);
    if (c.groupId != null && c.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: c.groupId!,
        title: 'Kategori Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menambahkan kategori "${c.name}"',
        type: 'group_category_update',
        data: {'category_id': c.id},
      );
    }
  }

  Future<void> updateCategory(Category c) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = c.toMap();
    final scope = c.scope.isEmpty ? 'personal' : c.scope;
    map['scope'] = scope;
    map['groupId'] = scope == 'group' ? c.groupId : null;
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.update('categories', map, where: 'id = ?', whereArgs: [c.id]);
    await dedupeCategories(groupId: scope == 'group' ? c.groupId : null);
    if (c.groupId != null && c.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: c.groupId!,
        title: 'Kategori Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} mengubah kategori "${c.name}"',
        type: 'group_category_update',
        data: {'category_id': c.id},
      );
    }
  }

  Future<void> deleteCategory(String id) async {
    final db = await database;
    final old = await db.query(
      'categories',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
    if (old.isNotEmpty) {
      final groupId = old.first['groupId'] as String?;
      final name = old.first['name'] as String? ?? 'kategori';
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Kategori Grup Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menghapus kategori "$name"',
          type: 'group_category_update',
          data: {'category_id': id},
        );
      }
    }
  }

  // Heuristic: extract top tokens from transaction descriptions for a given category name.
  // Returns top `limit` tokens (lowercased), excluding short tokens and stopwords.
  Future<List<String>> topTokensForCategory(
    String? category, {
    int limit = 6,
  }) async {
    final db = await database;
    final Map<String, int> counts = {};

    // small stopword list (id + english)
    final stopwords = <String>{
      'di',
      'ke',
      'dari',
      'dan',
      'yang',
      'untuk',
      'pada',
      'dengan',
      'ini',
      'itu',
      'saya',
      'kamu',
      'anda',
      'oleh',
      'sebuah',
      'sebagai',
      'the',
      'a',
      'an',
      'ke',
    };

    // collect descriptions where category matches or description contains category keyword
    final lowerCat = (category ?? '').toLowerCase().trim();
    List<Map<String, Object?>> rows = [];
    if (lowerCat.isNotEmpty) {
      rows = await db.rawQuery(
        "SELECT description FROM transactions WHERE LOWER(COALESCE(category,'')) = ? AND deletedAt IS NULL",
        [lowerCat],
      );
      if (rows.isEmpty) {
        rows = await db.rawQuery(
          "SELECT description FROM transactions WHERE LOWER(COALESCE(description,'')) LIKE ? AND deletedAt IS NULL",
          ['%$lowerCat%'],
        );
      }
    } else {
      rows = await db.rawQuery(
        'SELECT description FROM transactions WHERE deletedAt IS NULL',
      );
    }

    for (final r in rows) {
      final desc = (r['description'] as String?) ?? '';
      final text = desc.toLowerCase();
      final matches = RegExp(
        r"[a-z0-9]+",
        caseSensitive: false,
      ).allMatches(text);
      for (final m in matches) {
        final token = m.group(0)!.trim();
        if (token.length < 3) continue;
        if (stopwords.contains(token)) continue;
        counts[token] = (counts[token] ?? 0) + 1;
      }
    }

    // include builtin keywords for category if present
    for (final entry in BUILTIN_CATEGORIES) {
      final name = (entry['category'] as String);
      if (name.toLowerCase() == lowerCat) {
        final kws = (entry['keywords'] as List).cast<String>();
        for (final k in kws) {
          final tok = k.toLowerCase().trim();
          if (tok.length < 2) continue;
          counts[tok] = (counts[tok] ?? 0) + 3; // boost builtin keywords
        }
      }
    }

    // also include tokens from the category name itself
    if (lowerCat.isNotEmpty) {
      final m = RegExp(r"[a-z0-9]+", caseSensitive: false).allMatches(lowerCat);
      for (final mm in m) {
        final t = mm.group(0)!.trim();
        if (t.length < 2) continue;
        if (stopwords.contains(t)) continue;
        counts[t] = (counts[t] ?? 0) + 2;
      }
    }

    final ordered = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ordered.take(limit).map((e) => e.key).toList();
  }

  // ============ ACCOUNT CRUD ============
  Future<List<Account>> getAccounts({bool includeDeleted = false}) async {
    final db = await database;
    final userId = AuthService.instance.userId;
    final accessibleGroupIds = (await getAccessibleGroupIds()).toSet().toList();

    // Get personal accounts + accounts from accessible groups
    final whereClause = includeDeleted ? '' : 'WHERE a.deletedAt IS NULL';
    final groupFilter = accessibleGroupIds.isEmpty
        ? ''
        : 'OR a.groupId IN (${accessibleGroupIds.map((_) => '?').join(',')})';

    final maps = await db.rawQuery(
      '''
      SELECT DISTINCT a.*
      FROM accounts a
      $whereClause
        ${whereClause.isEmpty ? 'WHERE' : 'AND'} (
          a.scope = 'personal'
          OR a.userId = ?
          OR a.groupId IS NULL
          $groupFilter
        )
      ORDER BY a.name ASC
    ''',
      [userId, ...accessibleGroupIds],
    );

    final result = maps.map((m) => Account.fromMap(m)).toList();
    result.add(await getVirtualUnassignedAccount());
    for (final gid in accessibleGroupIds) {
      result.add(await getVirtualUnassignedAccount(groupId: gid));
    }
    return result;
  }

  // Get accounts including virtual savings accounts from goals
  Future<List<Account>> getAccountsWithSavings({
    bool includeDeleted = false,
    String? groupId,
  }) async {
    final accounts = await getAccounts(includeDeleted: includeDeleted);
    final scopedAccounts = accounts.where((acc) {
      if (groupId == null) {
        return acc.scope == 'personal' || acc.groupId == null;
      }
      if (groupId == 'all') return true;
      return acc.scope == 'group' && acc.groupId == groupId;
    }).toList();

    // Add virtual accounts from savings goals
    final goalScope = groupId == null
        ? 'personal'
        : (groupId == 'all' ? null : 'group');
    final goals = await getGoals(
      activeOnly: true,
      groupId: groupId,
      scope: goalScope,
    );
    final savingsAccounts = goals.map((goal) {
      return Account(
        id: 'saving_${goal.id}',
        name: 'Tabungan: ${goal.name}',
        type: 'savings',
        icon: '💰',
        balance: goal.currentAmount,
        color: '#4CAF50',
        createdAt: goal.createdAt,
        scope: goal.groupId == null ? 'personal' : 'group',
      );
    }).toList();

    return [...scopedAccounts, ...savingsAccounts];
  }

  Future<Account?> getAccount(String id) async {
    final db = await database;
    final maps = await db.query('accounts', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Account.fromMap(maps.first);
  }

  Future<void> insertAccount(Account account) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = account.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.insert(
      'accounts',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _upsertRemoteGroupAccount(account);
    if (account.groupId != null && account.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: account.groupId!,
        title: 'Akun Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menambahkan akun "${account.name}"',
        type: 'group_account_update',
        data: {'account_id': account.id},
      );
    }
  }

  Future<void> updateAccount(Account account) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = account.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.update('accounts', map, where: 'id = ?', whereArgs: [account.id]);
    await _upsertRemoteGroupAccount(account);
    if (account.groupId != null && account.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: account.groupId!,
        title: 'Akun Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} mengubah akun "${account.name}"',
        type: 'group_account_update',
        data: {'account_id': account.id},
      );
    }
  }

  Future<void> deleteAccount(String id) async {
    final db = await database;
    final old = await db.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final now = DateTime.now().millisecondsSinceEpoch;

    // Calculate the "orphan" balance: account.balance minus what transactions sum to.
    // This is the portion of account balance that has no backing transaction
    // (e.g. initial balance set when creating the account, or manual adjustments).
    // We need to create a carry-over transaction so this amount moves to the
    // virtual unassigned account instead of vanishing.
    if (old.isNotEmpty) {
      final accountBalance = (old.first['balance'] as num?)?.toDouble() ?? 0;
      final groupId = old.first['groupId'] as String?;

      // Sum of all non-deleted transactions linked to this account
      final txSum = await db.rawQuery(
        '''
        SELECT COALESCE(SUM(
          CASE WHEN isIncome = 1 THEN amount ELSE -amount END
        ), 0) AS total
        FROM transactions
        WHERE accountId = ? AND deletedAt IS NULL
      ''',
        [id],
      );
      final txTotal = ((txSum.first['total'] as num?) ?? 0).toDouble();
      final orphanBalance = accountBalance - txTotal;

      // If there's an orphan balance, create a carry-over transaction
      if (orphanBalance.abs() > 0.01) {
        final carryId = const Uuid().v4();
        final carryTx = TransactionModel(
          id: carryId,
          amount: orphanBalance.abs(),
          currency: 'IDR',
          date: DateTime.now(),
          createdAt: DateTime.now(),
          isIncome: orphanBalance > 0,
          type: orphanBalance > 0 ? 'income' : 'expense',
          category: 'Saldo Pindahan',
          description: 'Saldo dari akun "${old.first['name']}" yang dihapus',
          accountId: null, // goes to virtual unassigned
          scope: groupId != null ? 'group' : 'personal',
          groupId: groupId,
        );
        final carryMap = carryTx.toMap();
        carryMap['updatedAt'] = now;
        carryMap['version'] = 1;
        carryMap['userId'] = AuthService.instance.userId;
        await db.insert(
          'transactions',
          carryMap,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }

    await db.rawUpdate(
      'UPDATE accounts SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [now, now, id],
    );

    // Nullify accountId on transactions so they move to virtual unassigned,
    // bumping updatedAt/version so offline changes sync reliably.
    await db.rawUpdate(
      'UPDATE transactions SET accountId = NULL, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE accountId = ?',
      [now, id],
    );

    if (old.isNotEmpty) {
      final deletedAccount = Account.fromMap(
        Map<String, Object?>.from(old.first)..['deletedAt'] = now,
      );
      await _upsertRemoteGroupAccount(deletedAccount, deletedAtMs: now);
      final groupId = old.first['groupId'] as String?;
      final name = old.first['name'] as String? ?? 'akun';
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Akun Grup Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menghapus akun "$name"',
          type: 'group_account_update',
          data: {'account_id': id},
        );
      }
    }
  }

  /// Recalculate all account balances from their initial balance + sum of transactions.
  /// Call this to fix any drift between stored balance and actual transactions.
  Future<void> recalculateAccountBalances() async {
    final db = await database;
    final accounts = await db.query('accounts', where: 'deletedAt IS NULL');

    for (final acc in accounts) {
      final id = acc['id'] as String;
      if (isVirtualUnassignedAccountId(id)) continue;

      // Sum all non-deleted transactions linked directly to this account OR to
      // a goal whose physical envelope is this account (when accountId is null).
      final result = await db.rawQuery(
        '''
        SELECT
          COALESCE(SUM(CASE WHEN isIncome = 1 THEN amount ELSE 0 END), 0) as totalIncome,
          COALESCE(SUM(CASE WHEN isIncome = 0 THEN amount ELSE 0 END), 0) as totalExpense
        FROM transactions
        WHERE deletedAt IS NULL
          AND (
            accountId = ?
            OR (
              (accountId IS NULL OR accountId = '')
              AND goalId IN (
                SELECT id FROM goals WHERE accountId = ? AND deletedAt IS NULL
              )
            )
          )
      ''',
        [id, id],
      );

      final totalIncome =
          (result.first['totalIncome'] as num?)?.toDouble() ?? 0;
      final totalExpense =
          (result.first['totalExpense'] as num?)?.toDouble() ?? 0;
      final opening = (acc['openingBalance'] as num?)?.toDouble() ?? 0;
      final calculatedBalance = opening + totalIncome - totalExpense;

      final currentBalance = (acc['balance'] as num?)?.toDouble() ?? 0;
      if ((calculatedBalance - currentBalance).abs() > 0.01) {
        debugPrint(
          '🔄 Recalc account "$id": $currentBalance → $calculatedBalance',
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        await db.rawUpdate(
          'UPDATE accounts SET balance = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
          [calculatedBalance, now, id],
        );
      }
    }
  }

  /// Manual "Sesuaikan Saldo": moves the balance and the starting balance by
  /// the same amount, so the next recalculation keeps the adjustment.
  Future<void> adjustAccountBalance(String accountId, double delta) async {
    final db = await database;
    final account = await getAccount(accountId);
    if (account == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE accounts SET openingBalance = COALESCE(openingBalance, 0) + ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [delta, now, accountId],
    );
    await updateAccountBalance(accountId, account.balance + delta);
  }

  Future<void> updateAccountBalance(String accountId, double newBalance) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE accounts SET balance = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [newBalance, now, accountId],
    );
    final maps = await db.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [accountId],
      limit: 1,
    );
    if (maps.isNotEmpty) {
      final groupId = maps.first['groupId'] as String?;
      final name = maps.first['name'] as String? ?? 'akun';
      if (groupId != null && groupId.isNotEmpty) {
        final account = Account.fromMap(
          Map<String, Object?>.from(maps.first)..['balance'] = newBalance,
        );
        // Keep local balance updates fast; remote sync/notifications are best-effort.
        unawaited(
          _upsertRemoteGroupAccount(
            account,
          ).timeout(const Duration(seconds: 3), onTimeout: () {}),
        );
        unawaited(
          _notifyGroupMembers(
            groupId: groupId,
            title: 'Saldo Akun Grup Diperbarui',
            body:
                '${AuthService.instance.userName ?? 'Anggota'} memperbarui saldo akun "$name"',
            type: 'group_account_balance_update',
            data: {'account_id': accountId, 'balance': newBalance},
          ).timeout(const Duration(seconds: 3), onTimeout: () {}),
        );
      }
    }
  }

  // ============ GOAL CRUD ============
  Future<List<Goal>> getGoals({
    bool activeOnly = true,
    String? groupId,
    String? scope,
  }) async {
    final db = await database;
    final userId = AuthService.instance.userId;

    // If groupId is explicitly specified, use the old logic
    if (groupId != null) {
      final whereClauses = <String>[];
      final args = <Object?>[];
      whereClauses.add('deletedAt IS NULL');
      if (activeOnly) {
        whereClauses.add('isActive = 1');
      }
      if (groupId == 'all') {
        // no group filter - return all accessible goals
      } else {
        whereClauses.add('groupId = ?');
        args.add(groupId);
      }
      if (scope != null) {
        whereClauses.add('scope = ?');
        args.add(scope);
      }
      final where = whereClauses.isEmpty ? null : whereClauses.join(' AND ');
      final maps = await db.query(
        'goals',
        where: where,
        whereArgs: args,
        orderBy: 'createdAt DESC',
      );
      return maps.map((m) => Goal.fromMap(m)).toList();
    }

    // No groupId specified: return personal goals + goals from accessible groups
    final accessibleGroupIds = await getAccessibleGroupIds();
    final whereClauses = <String>['g.deletedAt IS NULL'];
    final args = <Object?>[];

    if (activeOnly) {
      whereClauses.add('g.isActive = 1');
    }
    if (scope != null) {
      whereClauses.add('g.scope = ?');
      args.add(scope);
    }

    final whereClause = whereClauses.isEmpty
        ? ''
        : 'WHERE ${whereClauses.join(' AND ')}';
    final groupFilter = accessibleGroupIds.isEmpty
        ? ''
        : 'OR g.groupId IN (${accessibleGroupIds.map((_) => '?').join(',')})';

    final maps = await db.rawQuery(
      '''
      SELECT DISTINCT g.*
      FROM goals g
      $whereClause
        ${whereClause.isEmpty ? 'WHERE' : 'AND'} (
          g.groupId IS NULL
          OR g.userId = ?
          $groupFilter
        )
      ORDER BY g.createdAt DESC
    ''',
      [...args, userId, ...accessibleGroupIds],
    );

    return maps.map((m) => Goal.fromMap(m)).toList();
  }

  Future<Goal?> getGoal(String id) async {
    final db = await database;
    final maps = await db.query('goals', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Goal.fromMap(maps.first);
  }

  /// Calculate total amount of active goals allocated to a specific account
  Future<double> getAllocatedGoalsAmount(String accountId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COALESCE(SUM(targetAmount), 0) as total FROM goals WHERE accountId = ? AND isActive = 1 AND deletedAt IS NULL',
      [accountId],
    );
    if (result.isEmpty) return 0.0;
    return (result.first['total'] as num?)?.toDouble() ?? 0.0;
  }

  Future<void> insertGoal(Goal goal) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = goal.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.insert('goals', map, conflictAlgorithm: ConflictAlgorithm.replace);
    await _upsertRemoteGroupGoal(goal);
    if (goal.groupId != null && goal.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: goal.groupId!,
        title: 'Target Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menambahkan target "${goal.name}"',
        type: 'group_goal_update',
        data: {'goal_id': goal.id},
      );
    }
  }

  Future<void> _goalEnsureChain = Future.value();

  /// Adds [goal] unless this space already has a live goal with the same name
  /// (done or not). Calls run one at a time, so two screens loading at once
  /// cannot both decide the goal is missing and each add one.
  Future<bool> insertGoalIfNameMissing(Goal goal) {
    final run = _goalEnsureChain.then((_) async {
      final db = await database;
      final groupId = goal.groupId;
      final rows = await db.query(
        'goals',
        columns: ['id'],
        where:
            'deletedAt IS NULL AND LOWER(TRIM(name)) = ? AND ${groupId == null || groupId.isEmpty ? 'groupId IS NULL' : 'groupId = ?'}',
        whereArgs: [
          goal.name.trim().toLowerCase(),
          if (groupId != null && groupId.isNotEmpty) groupId,
        ],
        limit: 1,
      );
      if (rows.isNotEmpty) return false;
      await insertGoal(goal);
      return true;
    });
    _goalEnsureChain = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  Future<void> updateGoal(Goal goal) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = goal.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.update('goals', map, where: 'id = ?', whereArgs: [goal.id]);
    await _upsertRemoteGroupGoal(goal);
    if (goal.groupId != null && goal.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: goal.groupId!,
        title: 'Target Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} mengubah target "${goal.name}"',
        type: 'group_goal_update',
        data: {'goal_id': goal.id},
      );
    }
  }

  // ============ GROUP MEMBERSHIP & INVITES ==========
  Future<void> insertGroupMember(GroupMember m) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = m.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;

    print('🔵 DBService.insertGroupMember:');
    print('   ID: ${map['id']}');
    print('   GroupID: ${map['groupId']}');
    print('   UserID: ${map['userId']}');
    print('   Role: ${map['role']}');
    print('   Status: ${map['status']}');

    await db.insert(
      'group_members',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    print('   ✅ Insert successful to local SQLite');
    if (m.groupId.isNotEmpty && m.status == 'accepted') {
      final memberLabel = m.fullName ?? m.email ?? 'anggota baru';
      await _notifyGroupMembers(
        groupId: m.groupId,
        title: 'Anggota Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menambahkan $memberLabel ke grup',
        type: 'group_member_update',
        data: {'member_id': m.id, 'member_user_id': m.userId},
      );
    }
  }

  Future<List<GroupMember>> getGroupMembers(String groupId) async {
    final db = await database;
    print('🔍 DBService.getGroupMembers for groupId: $groupId');
    final maps = await db.query(
      'group_members',
      where: 'groupId = ? AND deletedAt IS NULL',
      whereArgs: [groupId],
      orderBy: "joinedAt DESC",
    );
    print('   📊 Local SQLite returned ${maps.length} members');
    if (maps.isNotEmpty) {
      for (var i = 0; i < maps.length; i++) {
        print(
          '   Member $i: userId=${maps[i]['userId']}, role=${maps[i]['role']}, status=${maps[i]['status']}',
        );
      }
    }
    return maps.map((m) => GroupMember.fromMap(m)).toList();
  }

  Future<void> updateGroupMemberRole(String memberId, String role) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final old = await db.query(
      'group_members',
      where: 'id = ?',
      whereArgs: [memberId],
      limit: 1,
    );
    await db.rawUpdate(
      'UPDATE group_members SET role = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [role, now, memberId],
    );
    if (old.isNotEmpty) {
      final groupId = old.first['groupId'] as String?;
      final targetUserId = old.first['userId'] as String?;
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Peran Anggota Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} mengubah peran anggota grup menjadi $role',
          type: 'group_member_role_update',
          data: {
            'member_id': memberId,
            'member_user_id': targetUserId,
            'role': role,
          },
        );
      }
    }
  }

  Future<void> removeGroupMember(String memberId) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final old = await db.query(
      'group_members',
      where: 'id = ?',
      whereArgs: [memberId],
      limit: 1,
    );
    await db.update(
      'group_members',
      {'deletedAt': now, 'updatedAt': now},
      where: 'id = ?',
      whereArgs: [memberId],
    );
    if (old.isNotEmpty) {
      final groupId = old.first['groupId'] as String?;
      final targetUserId = old.first['userId'] as String?;
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Anggota Grup Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menghapus anggota dari grup',
          type: 'group_member_update',
          data: {'member_id': memberId, 'member_user_id': targetUserId},
        );
      }
    }
  }

  Future<void> insertGroupInvite(GroupInvite invite) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = invite.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    await db.insert(
      'group_invites',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    if (invite.groupId.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: invite.groupId,
        title: 'Undangan Grup',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} membuat undangan grup baru',
        type: 'group_invite_update',
        data: {'invite_id': invite.id},
      );
    }
  }

  Future<GroupInvite?> getInviteByToken(String token) async {
    final db = await database;
    final maps = await db.query(
      'group_invites',
      where: 'token = ?',
      whereArgs: [token],
    );
    if (maps.isEmpty) return null;
    return GroupInvite.fromMap(maps.first);
  }

  Future<void> markInviteUsed(String inviteId) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE group_invites SET usedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [now, now, inviteId],
    );
  }

  Future<void> deleteInvite(String inviteId) async {
    final db = await database;
    await db.delete('group_invites', where: 'id = ?', whereArgs: [inviteId]);
  }

  Future<void> deleteGoal(String id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;

    // Get goal before deleting to access linked account info
    final goal = await getGoal(id);
    if (goal != null) {
      // If goal has linked account, reduce account balance by goal amount
      // This reverses the virtual envelope concept
      if (goal.accountId != null && goal.currentAmount > 0) {
        try {
          final account = await getAccount(goal.accountId!);
          if (account != null) {
            final newBalance = account.balance - goal.currentAmount;
            await db.update(
              'accounts',
              {'balance': newBalance, 'updatedAt': now},
              where: 'id = ?',
              whereArgs: [account.id],
            );
            await db.rawUpdate(
              'UPDATE accounts SET version = COALESCE(version, 0) + 1 WHERE id = ?',
              [account.id],
            );
          }
        } catch (e) {
          print('⚠️  Warning: Failed to update account on goal delete: $e');
          // Continue with goal deletion even if account update fails
        }
      }
    }

    // Soft-delete the goal
    await db.update(
      'goals',
      {'isActive': 0, 'deletedAt': now, 'updatedAt': now},
      where: 'id = ?',
      whereArgs: [id],
    );
    await db.rawUpdate(
      'UPDATE goals SET version = COALESCE(version, 0) + 1 WHERE id = ?',
      [id],
    );
    if (goal != null) {
      final deletedGoal = goal.copyWith(isActive: false);
      await _upsertRemoteGroupGoal(
        deletedGoal,
        deletedAtMs: now,
        isActiveOverride: false,
      );
    }
    if (goal != null && goal.groupId != null && goal.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: goal.groupId!,
        title: 'Target Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menghapus target "${goal.name}"',
        type: 'group_goal_update',
        data: {'goal_id': id},
      );
    }
  }

  Future<void> updateGoalProgress(String goalId, double amount) async {
    final db = await database;
    final goal = await getGoal(goalId);
    if (goal == null) return;

    final newAmount = goal.currentAmount + amount;
    final updates = <String, dynamic>{'currentAmount': newAmount};

    // Auto-complete when target reached, and clear if a rollback drops below it.
    if (newAmount >= goal.targetAmount && goal.completedAt == null) {
      updates['completedAt'] = DateTime.now().millisecondsSinceEpoch;
    } else if (newAmount < goal.targetAmount && goal.completedAt != null) {
      updates['completedAt'] = null;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    updates['updatedAt'] = now;
    await db.update('goals', updates, where: 'id = ?', whereArgs: [goalId]);
    await db.rawUpdate(
      'UPDATE goals SET version = COALESCE(version, 0) + 1 WHERE id = ?',
      [goalId],
    );
    final refreshedGoal = await getGoal(goalId);
    if (refreshedGoal != null) {
      await _upsertRemoteGroupGoal(refreshedGoal);
    }

    // Update linked account balance if exists (goal is virtual envelope inside account)
    // When adding to goal, also add to the physical account
    if (goal.accountId != null && amount != 0) {
      final account = await getAccount(goal.accountId!);
      if (account != null) {
        final newBalance = account.balance + amount;
        await db.update(
          'accounts',
          {'balance': newBalance, 'updatedAt': now},
          where: 'id = ?',
          whereArgs: [account.id],
        );
        await db.rawUpdate(
          'UPDATE accounts SET version = COALESCE(version, 0) + 1 WHERE id = ?',
          [account.id],
        );
        final updatedAccount = Account.fromMap(
          Map<String, Object?>.from(account.toMap())..['balance'] = newBalance,
        );
        await _upsertRemoteGroupAccount(updatedAccount);
      }
    }
    if (goal.groupId != null && goal.groupId!.isNotEmpty && amount != 0) {
      await _notifyGroupMembers(
        groupId: goal.groupId!,
        title: 'Progress Target Grup',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} memperbarui progress "${goal.name}"',
        type: 'group_goal_progress_update',
        data: {
          'goal_id': goalId,
          'amount': amount,
          'current_amount': newAmount,
        },
      );
    }
  }

  // ============ GOLD SAVINGS ============
  Future<List<GoldType>> getGoldTypes({String? groupId}) async {
    final db = await database;
    String where = 'deletedAt IS NULL';
    final args = <Object?>[];

    if (groupId == null) {
      where += ' AND groupId IS NULL';
    } else if (groupId != 'all') {
      where += ' AND groupId = ?';
      args.add(groupId);
    } else {
      // 'all' means include both personal and all group types
    }

    final maps = await db.query(
      'gold_types',
      where: where,
      whereArgs: args,
      orderBy: 'createdAt DESC',
    );
    return maps.map((m) => GoldType.fromMap(m)).toList();
  }

  Future<void> insertGoldType(GoldType type) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = type.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.insert(
      'gold_types',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _upsertRemoteGroupGoldType(type);
    if (type.groupId != null && type.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: type.groupId!,
        title: 'Jenis Emas Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menambahkan jenis emas "${type.name}"',
        type: 'group_gold_type_update',
        data: {'gold_type_id': type.id},
      );
    }
  }

  Future<void> updateGoldType(GoldType type) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = type.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    await db.update('gold_types', map, where: 'id = ?', whereArgs: [type.id]);
    await _upsertRemoteGroupGoldType(type);
    if (type.groupId != null && type.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: type.groupId!,
        title: 'Jenis Emas Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} mengubah jenis emas "${type.name}"',
        type: 'group_gold_type_update',
        data: {'gold_type_id': type.id},
      );
    }
  }

  Future<void> deleteGoldType(String id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final old = await db.query(
      'gold_types',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    await db.update(
      'gold_types',
      {'deletedAt': now, 'updatedAt': now},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (old.isNotEmpty) {
      final deletedType = GoldType.fromMap(
        Map<String, Object?>.from(old.first)..['deletedAt'] = now,
      );
      await _upsertRemoteGroupGoldType(deletedType, deletedAtMs: now);
      final groupId = old.first['groupId'] as String?;
      final name = old.first['name'] as String? ?? 'jenis emas';
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Jenis Emas Grup Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menghapus jenis emas "$name"',
          type: 'group_gold_type_update',
          data: {'gold_type_id': id},
        );
      }
    }
  }

  Future<List<GoldHolding>> getGoldHoldings({String? groupId}) async {
    final db = await database;
    String where = 'deletedAt IS NULL';
    final args = <Object?>[];
    if (groupId == null) {
      where += ' AND groupId IS NULL';
    } else if (groupId != 'all') {
      where += ' AND groupId = ?';
      args.add(groupId);
    }
    final maps = await db.query(
      'gold_holdings',
      where: where,
      whereArgs: args,
      orderBy: 'createdAt DESC',
    );
    return maps.map((m) => GoldHolding.fromMap(m)).toList();
  }

  Future<void> upsertGoldHolding(GoldHolding holding) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = holding.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    map['scope'] =
        map['scope'] ?? (holding.groupId == null ? 'personal' : 'group');
    await db.insert(
      'gold_holdings',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _upsertRemoteGroupGoldHolding(holding);
    if (holding.groupId != null && holding.groupId!.isNotEmpty) {
      await _notifyGroupMembers(
        groupId: holding.groupId!,
        title: 'Holdings Emas Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} memperbarui holdings emas grup',
        type: 'group_gold_holding_update',
        data: {'gold_holding_id': holding.id, 'type_id': holding.typeId},
      );
    }
  }

  Future<void> deleteGoldHolding(String id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final old = await db.query(
      'gold_holdings',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    await db.update(
      'gold_holdings',
      {'deletedAt': now, 'updatedAt': now},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (old.isNotEmpty) {
      final deletedHolding = GoldHolding.fromMap(
        Map<String, Object?>.from(old.first)..['deletedAt'] = now,
      );
      await _upsertRemoteGroupGoldHolding(deletedHolding, deletedAtMs: now);
      final groupId = old.first['groupId'] as String?;
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Holdings Emas Grup Diperbarui',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menghapus holdings emas grup',
          type: 'group_gold_holding_update',
          data: {'gold_holding_id': id},
        );
      }
    }
  }

  Future<List<GoldTransaction>> getGoldTransactions({
    String? typeId,
    String? groupId,
  }) async {
    final db = await database;
    final clauses = <String>['deletedAt IS NULL'];
    final args = <Object?>[];
    if (typeId != null) {
      clauses.add('typeId = ?');
      args.add(typeId);
    }
    if (groupId == null) {
      clauses.add('groupId IS NULL');
    } else if (groupId != 'all') {
      clauses.add('groupId = ?');
      args.add(groupId);
    }
    final where = clauses.join(' AND ');
    final maps = await db.query(
      'gold_transactions',
      where: where,
      whereArgs: args,
      orderBy: 'date DESC',
    );
    return maps.map((m) => GoldTransaction.fromMap(m)).toList();
  }

  Future<void> insertGoldTransaction(GoldTransaction tx) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = tx.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    map['userId'] = map['userId'] ?? AuthService.instance.userId;
    map['scope'] = map['scope'] ?? (tx.groupId == null ? 'personal' : 'group');
    await db.insert(
      'gold_transactions',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _upsertRemoteGroupGoldTransaction(tx);

    // update holdings
    String where = 'typeId = ? AND deletedAt IS NULL';
    final args = <Object?>[tx.typeId];
    if (tx.groupId == null) {
      where += ' AND groupId IS NULL';
    } else {
      where += ' AND groupId = ?';
      args.add(tx.groupId);
    }
    final existing = await db.query(
      'gold_holdings',
      where: where,
      whereArgs: args,
      limit: 1,
    );
    double newGrams = tx.grams;
    if (existing.isNotEmpty) {
      final current = (existing.first['grams'] as num?)?.toDouble() ?? 0.0;
      newGrams = tx.txType == 'sell'
          ? (current - tx.grams)
          : (current + tx.grams);
      final holdingId = existing.first['id'] as String;
      await db.rawUpdate(
        'UPDATE gold_holdings SET grams = ?, updatedAt = ?, version = COALESCE(version,0)+1 WHERE id = ?',
        [newGrams, now, holdingId],
      );
      final updatedRows = await db.query(
        'gold_holdings',
        where: 'id = ?',
        whereArgs: [holdingId],
        limit: 1,
      );
      if (updatedRows.isNotEmpty) {
        final updatedHolding = GoldHolding.fromMap(updatedRows.first);
        await _upsertRemoteGroupGoldHolding(updatedHolding);
      }
    } else {
      final groupKey = tx.groupId ?? 'personal';
      final holding = GoldHolding(
        id: 'gh_${groupKey}_${tx.typeId}',
        typeId: tx.typeId,
        grams: tx.txType == 'sell' ? -tx.grams : tx.grams,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        userId: AuthService.instance.userId,
        scope: tx.groupId == null ? 'personal' : 'group',
        groupId: tx.groupId,
      );
      await db.insert(
        'gold_holdings',
        holding.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _upsertRemoteGroupGoldHolding(holding);
    }
    if (tx.groupId != null && tx.groupId!.isNotEmpty) {
      final action = tx.txType == 'sell' ? 'menjual' : 'membeli';
      await _notifyGroupMembers(
        groupId: tx.groupId!,
        title: 'Transaksi Emas Grup',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} $action emas ${tx.grams} gram',
        type: 'group_gold_transaction_update',
        data: {'gold_transaction_id': tx.id, 'type_id': tx.typeId},
      );
    }
  }

  Future<void> deleteGoldTransaction(String id) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final old = await db.query(
      'gold_transactions',
      where: 'id = ? AND deletedAt IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    await db.update(
      'gold_transactions',
      {'deletedAt': now, 'updatedAt': now},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (old.isNotEmpty) {
      final deletedTx = GoldTransaction.fromMap(
        Map<String, Object?>.from(old.first)..['deletedAt'] = now,
      );

      // Revert gold holding grams for this type & space.
      String hWhere = 'typeId = ? AND deletedAt IS NULL';
      final hArgs = <Object?>[deletedTx.typeId];
      if (deletedTx.groupId == null) {
        hWhere += ' AND groupId IS NULL';
      } else {
        hWhere += ' AND groupId = ?';
        hArgs.add(deletedTx.groupId);
      }
      final existingHolding = await db.query(
        'gold_holdings',
        where: hWhere,
        whereArgs: hArgs,
        limit: 1,
      );
      if (existingHolding.isNotEmpty) {
        final current =
            (existingHolding.first['grams'] as num?)?.toDouble() ?? 0.0;
        final reverted = deletedTx.txType == 'sell'
            ? (current + deletedTx.grams)
            : (current - deletedTx.grams);
        final holdingId = existingHolding.first['id'] as String;
        await db.rawUpdate(
          'UPDATE gold_holdings SET grams = ?, updatedAt = ?, version = COALESCE(version,0)+1 WHERE id = ?',
          [reverted, now, holdingId],
        );
        final updatedRows = await db.query(
          'gold_holdings',
          where: 'id = ?',
          whereArgs: [holdingId],
          limit: 1,
        );
        if (updatedRows.isNotEmpty) {
          await _upsertRemoteGroupGoldHolding(
            GoldHolding.fromMap(updatedRows.first),
          );
        }
      }

      await _upsertRemoteGroupGoldTransaction(deletedTx, deletedAtMs: now);
      final groupId = old.first['groupId'] as String?;
      if (groupId != null && groupId.isNotEmpty) {
        await _notifyGroupMembers(
          groupId: groupId,
          title: 'Transaksi Emas Grup',
          body:
              '${AuthService.instance.userName ?? 'Anggota'} menghapus transaksi emas grup',
          type: 'group_gold_transaction_update',
          data: {'gold_transaction_id': id},
        );
      }
    }
  }

  Future<Map<String, double>> getGoldSummary({String? groupId}) async {
    final db = await database;
    String where = 'deletedAt IS NULL';
    final args = <Object?>[];
    if (groupId == null) {
      where += ' AND groupId IS NULL';
    } else if (groupId != 'all') {
      where += ' AND groupId = ?';
      args.add(groupId);
    }
    final holdings = await db.query(
      'gold_holdings',
      where: where,
      whereArgs: args,
    );
    final types = await db.query('gold_types', where: 'deletedAt IS NULL');
    final priceMap = <String, double>{};
    for (final t in types) {
      priceMap[t['id'] as String] =
          (t['pricePerGram'] as num?)?.toDouble() ?? 0.0;
    }
    double totalGrams = 0;
    double totalValue = 0;
    for (final h in holdings) {
      final grams = (h['grams'] as num?)?.toDouble() ?? 0.0;
      totalGrams += grams;
      final typeId = h['typeId'] as String;
      final price = priceMap[typeId] ?? 0.0;
      totalValue += grams * price;
    }
    return {'grams': totalGrams, 'value': totalValue};
  }

  // ============ GROUP CRUD ============
  /// Helper: Get list of group IDs where current user is an accepted member
  Future<List<String>> getAccessibleGroupIds() async {
    final db = await database;
    final userId = AuthService.instance.userId;

    final maps = await db.rawQuery(
      '''
      SELECT DISTINCT g.id
      FROM groups g
      INNER JOIN group_members gm ON g.id = gm.groupId
      WHERE g.deletedAt IS NULL
        AND gm.userId = ?
        AND gm.status = 'accepted'
        AND gm.deletedAt IS NULL
    ''',
      [userId],
    );

    return maps.map((m) => m['id'] as String).toList();
  }

  Future<List<Group>> getGroups() async {
    final db = await database;
    final userId = AuthService.instance.userId;

    // Return only groups where current user still has accepted membership.
    // This avoids stale/ghost groups lingering in filters after leave/delete.
    final maps = await db.rawQuery(
      '''
      SELECT DISTINCT g.*
      FROM groups g
      INNER JOIN group_members gm ON g.id = gm.groupId
      WHERE g.deletedAt IS NULL
        AND gm.userId = ?
        AND gm.status = 'accepted'
        AND gm.deletedAt IS NULL
      ORDER BY g.createdAt DESC
    ''',
      [userId],
    );

    return maps.map((m) => Group.fromMap(m)).toList();
  }

  Future<Group?> getGroup(String id) async {
    final db = await database;
    final maps = await db.query('groups', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Group.fromMap(maps.first);
  }

  Future<void> insertGroup(Group group) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = group.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    final createdBy = map['createdBy'] as String?;
    if (createdBy == null ||
        createdBy.isEmpty ||
        createdBy == 'local_user' ||
        createdBy == 'auto') {
      map['createdBy'] = AuthService.instance.userId;
    }
    await db.insert(
      'groups',
      map,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _notifyGroupMembers(
      groupId: group.id,
      title: 'Grup Diperbarui',
      body:
          '${AuthService.instance.userName ?? 'Anggota'} membuat grup "${group.name}"',
      type: 'group_update',
      data: {'group_id': group.id},
    );

    // Auto-generate categories for this group
    await generateCategoriesForGroup(group.id);
  }

  Future<void> generateCategoriesForGroup(String groupId) async {
    try {
      final db = await database;
      // Get all personal categories
      final personalCategories = await getCategories(
        includePersonal: true,
        includeGroup: false,
      );

      // Create group versions of each personal category
      for (final cat in personalCategories) {
        final groupCategory = Category(
          id: const Uuid().v4(),
          name: cat.name,
          type: cat.type,
          keywords: cat.keywords,
          scope: 'group',
          groupId: groupId,
          createdAt: DateTime.now(),
        );
        await insertCategory(groupCategory);
      }
    } catch (e) {
      print('⚠️ Error generating categories for group $groupId: $e');
    }
  }

  Future<void> updateGroup(Group group) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = group.toMap();
    map['updatedAt'] = now;
    map['version'] = (map['version'] as int?) ?? 1;
    await db.update('groups', map, where: 'id = ?', whereArgs: [group.id]);
    await _notifyGroupMembers(
      groupId: group.id,
      title: 'Grup Diperbarui',
      body:
          '${AuthService.instance.userName ?? 'Anggota'} mengubah detail grup "${group.name}"',
      type: 'group_update',
      data: {'group_id': group.id},
    );
  }

  Future<void> deleteGroup(String id) async {
    final db = await database;
    final old = await db.query(
      'groups',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    // Remove group membership and invites, and detach group from messages/transactions
    await db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await txn.update(
        'group_members',
        {'deletedAt': now, 'updatedAt': now},
        where: 'groupId = ?',
        whereArgs: [id],
      );
      await txn.delete('group_invites', where: 'groupId = ?', whereArgs: [id]);
      // soft-delete transactions and messages belonging to this group
      // (do NOT set groupId=NULL as that would leak them into personal)
      await txn.update(
        'messages',
        {'deletedAt': now, 'updatedAt': now},
        where: 'groupId = ?',
        whereArgs: [id],
      );
      await txn.update(
        'transactions',
        {'deletedAt': now, 'updatedAt': now},
        where: 'groupId = ?',
        whereArgs: [id],
      );
      await txn.update(
        'groups',
        {'deletedAt': now, 'updatedAt': now},
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    if (old.isNotEmpty) {
      final name = old.first['name'] as String? ?? 'grup';
      await _notifyGroupMembers(
        groupId: id,
        title: 'Grup Diperbarui',
        body:
            '${AuthService.instance.userName ?? 'Anggota'} menghapus grup "$name"',
        type: 'group_update',
        data: {'group_id': id},
      );
    }
  }

  Future<List<GroupInvite>> getInvitesForGroup(String groupId) async {
    final db = await database;
    final maps = await db.query(
      'group_invites',
      where: 'groupId = ?',
      whereArgs: [groupId],
      orderBy: 'createdAt DESC',
    );
    return maps.map((m) => GroupInvite.fromMap(m)).toList();
  }

  Future<GroupMember?> getMemberByUser(String groupId, String userId) async {
    final db = await database;
    final maps = await db.query(
      'group_members',
      where: 'groupId = ? AND userId = ? AND deletedAt IS NULL',
      whereArgs: [groupId, userId],
    );
    if (maps.isEmpty) return null;
    return GroupMember.fromMap(maps.first);
  }

  /// Clear all local data (for user logout or switching users)
  /// This prevents data from previous user being shown to new user
  Future<void> clearAllLocalData() async {
    final db = await database;
    await db.transaction((txn) async {
      // Clear all tables
      await txn.delete('messages');
      await txn.delete('transactions');
      await txn.delete('accounts');
      await txn.delete('categories');
      await txn.delete('goals');
      await txn.delete('budgets');
      await txn.delete('recurring_rules');
      await txn.delete('groups');
      await txn.delete('group_members');
      await txn.delete('group_invites');
      await txn.delete('gold_types');
      await txn.delete('gold_holdings');
      await txn.delete('gold_transactions');
    });
    print('✅ All local data cleared');
  }

  /// Clear data for a specific group only (SAFE: keeps structure, resets values)
  Future<void> clearGroupData(String groupId) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    const activeRow = '(deletedAt IS NULL OR deletedAt = 0)';

    // Ask the server first: it alone decides who may reset a group. A refusal
    // throws before anything on this phone is touched.
    await _requestGroupResetInCloud(groupId, now);

    await db.transaction((txn) async {
      // Reset group accounts to 0 balance
      final resetAccounts = await txn.rawUpdate(
        'UPDATE accounts SET balance = 0, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE groupId = ? AND $activeRow',
        [now, groupId],
      );

      // Soft-delete group transactions
      final resetTransactions = await txn.rawUpdate(
        'UPDATE transactions SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE groupId = ? AND $activeRow',
        [now, now, groupId],
      );

      // Reset group goals to 0
      final resetGoals = await txn.rawUpdate(
        'UPDATE goals SET currentAmount = 0, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE groupId = ? AND $activeRow',
        [now, groupId],
      );

      // Reset group gold holdings to 0
      final resetGoldHoldings = await txn.rawUpdate(
        'UPDATE gold_holdings SET grams = 0, purchasePrice = 0, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE groupId = ? AND $activeRow',
        [now, groupId],
      );

      // Soft-delete group gold transactions
      final resetGoldTransactions = await txn.rawUpdate(
        'UPDATE gold_transactions SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE groupId = ? AND $activeRow',
        [now, now, groupId],
      );

      // Soft-delete group messages (keep structure for audit)
      final resetMessages = await txn.rawUpdate(
        'UPDATE messages SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE groupId = ? AND $activeRow',
        [now, now, groupId],
      );

      print(
        '🧹 [RESET][group=$groupId] accounts=$resetAccounts tx=$resetTransactions goals=$resetGoals gold_holdings=$resetGoldHoldings gold_tx=$resetGoldTransactions messages=$resetMessages',
      );
    });
    print('✅ Group data reset (values to 0) for $groupId');
  }

  /// Clear personal data only (SAFE: keeps structure, resets values)
  Future<void> clearPersonalData() async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    const personalGroupWhere =
        "(groupId IS NULL OR groupId = '' OR groupId = 'null')";
    const activeRow = '(deletedAt IS NULL OR deletedAt = 0)';

    await db.transaction((txn) async {
      // Reset personal accounts to 0 balance
      final resetAccounts = await txn.rawUpdate(
        'UPDATE accounts SET balance = 0, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE (scope IS NULL OR scope = ?) AND $activeRow',
        [now, 'personal'],
      );

      // Soft-delete personal transactions
      final resetTransactions = await txn.rawUpdate(
        'UPDATE transactions SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE $personalGroupWhere AND $activeRow',
        [now, now],
      );

      // Reset personal goals to 0
      final resetGoals = await txn.rawUpdate(
        'UPDATE goals SET currentAmount = 0, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE $personalGroupWhere AND $activeRow',
        [now],
      );

      // Reset personal gold holdings to 0
      final resetGoldHoldings = await txn.rawUpdate(
        'UPDATE gold_holdings SET grams = 0, purchasePrice = 0, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE $personalGroupWhere AND $activeRow',
        [now],
      );

      // Soft-delete personal gold transactions
      final resetGoldTransactions = await txn.rawUpdate(
        'UPDATE gold_transactions SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE $personalGroupWhere AND $activeRow',
        [now, now],
      );

      // Soft-delete personal messages
      final resetMessages = await txn.rawUpdate(
        'UPDATE messages SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE $personalGroupWhere AND $activeRow',
        [now, now],
      );

      print(
        '🧹 [RESET][personal] accounts=$resetAccounts tx=$resetTransactions goals=$resetGoals gold_holdings=$resetGoldHoldings gold_tx=$resetGoldTransactions messages=$resetMessages',
      );
    });
    print('✅ Personal data reset (values to 0)');
  }

  /// Resets the group in the cloud through the `group_reset` Edge Function,
  /// which only accepts the group's creator, owners and admins.
  ///
  /// Throws [GroupResetForbidden] when the server refuses. If the server cannot
  /// be reached (offline), the local reset still goes ahead and the normal
  /// sync pushes it later. There is deliberately no direct table update from
  /// the phone as a fallback: it would let any member bypass the role check.
  Future<void> _requestGroupResetInCloud(String groupId, int nowMs) async {
    if (groupId.isEmpty) return;
    final nowIso = DateTime.fromMillisecondsSinceEpoch(
      nowMs,
    ).toUtc().toIso8601String();
    try {
      final res = await _supabase.functions
          .invoke(
            'group_reset',
            method: HttpMethod.post,
            body: {'group_id': groupId, 'reset_at': nowIso},
          )
          .timeout(const Duration(seconds: 20));
      print('☁️ [RESET-CLOUD][$groupId] group_reset status=${res.status}');
    } on FunctionException catch (e) {
      if (e.status == 403) throw GroupResetForbidden();
      print('⚠️ [RESET-CLOUD][$groupId] group_reset failed: ${e.status}');
    } catch (e) {
      print('⚠️ [RESET-CLOUD][$groupId] group_reset not reached: $e');
    }
  }

  Future<void> leaveGroup(String groupId, String userId) async {
    final db = await database;
    final member = await getMemberByUser(groupId, userId);
    if (member == null) return;
    // If owner, prevent leaving; caller should transfer ownership first
    if (member.role == 'owner') {
      throw Exception('owner_cannot_leave_without_transfer');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE group_members SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [now, now, member.id],
    );
    await _notifyGroupMembers(
      groupId: groupId,
      title: 'Anggota Grup Diperbarui',
      body: '${AuthService.instance.userName ?? 'Anggota'} keluar dari grup',
      type: 'group_member_update',
      data: {'member_id': member.id, 'member_user_id': userId},
    );
  }

  Future<void> transferOwnership(
    String groupId,
    String newOwnerMemberId,
  ) async {
    final db = await database;
    String? newOwnerUserId;
    await db.transaction((txn) async {
      // find current owner
      final owners = await txn.query(
        'group_members',
        where: 'groupId = ? AND role = ?',
        whereArgs: [groupId, 'owner'],
      );
      if (owners.isNotEmpty) {
        final current = owners.first;
        await txn.update(
          'group_members',
          {'role': 'admin'},
          where: 'id = ?',
          whereArgs: [current['id']],
        );
      }
      // promote new owner
      await txn.update(
        'group_members',
        {'role': 'owner'},
        where: 'id = ?',
        whereArgs: [newOwnerMemberId],
      );
      // update groups.createdBy to reflect new owner userId
      final newOwner = await txn.query(
        'group_members',
        where: 'id = ?',
        whereArgs: [newOwnerMemberId],
      );
      if (newOwner.isNotEmpty) {
        final uid = newOwner.first['userId'] as String;
        newOwnerUserId = uid;
        await txn.update(
          'groups',
          {'createdBy': uid},
          where: 'id = ?',
          whereArgs: [groupId],
        );
      }
    });
    await _notifyGroupMembers(
      groupId: groupId,
      title: 'Kepemilikan Grup Berubah',
      body:
          '${AuthService.instance.userName ?? 'Anggota'} memindahkan kepemilikan grup',
      type: 'group_ownership_update',
      data: {
        'new_owner_member_id': newOwnerMemberId,
        'new_owner_user_id': newOwnerUserId,
      },
    );
  }

  // ============ STATS & INSIGHTS ============
  Future<Map<String, dynamic>> getDashboardStats({
    DateTime? start,
    DateTime? end,
    String? groupId,
    String? scope,
  }) async {
    final db = await database;
    final now = DateTime.now();
    final startDate = start ?? DateTime(now.year, now.month, 1);
    final endDate = end ?? DateTime(now.year, now.month + 1, 0, 23, 59, 59);

    final totals = await getTotalsBetween(
      startDate,
      endDate,
      groupId: groupId,
      scope: scope,
    );

    // Top categories
    // build optional filters for groupId/scope
    String extraSql = '';
    final extraArgs = <Object?>[];
    if (groupId != null) {
      if (groupId == 'all') {
        // no group filter
      } else {
        extraSql += ' AND groupId = ?';
        extraArgs.add(groupId);
      }
    } else {
      // personal
      extraSql += ' AND groupId IS NULL';
    }
    if (scope != null) {
      extraSql += ' AND scope = ?';
      extraArgs.add(scope);
    }

    final topExpenseQuery = await db.rawQuery(
      '''
      SELECT category, SUM(amount) as total, COUNT(*) as count
      FROM transactions
      WHERE $expenseRowsSql AND deletedAt IS NULL
        AND date BETWEEN ? AND ?
        AND category IS NOT NULL
        AND category NOT LIKE '%Transfer%'
        AND category NOT IN ('Bank', 'E-Wallet', 'Setoran', 'Setoran Bank', 'Transfer dari Emas', 'Transfer dari Investasi', 'Transfer dari Tabungan')
        $extraSql
      GROUP BY category
      ORDER BY total DESC
      LIMIT 5
    ''',
      [
        startDate.millisecondsSinceEpoch,
        endDate.millisecondsSinceEpoch,
        ...extraArgs,
      ],
    );

    // Account balances summary - filtered by wallet (group or personal)
    final accountsData = await getAccounts();
    double totalBalance;
    if (groupId != null && groupId != 'all') {
      // Group wallet: only include accounts belonging to this group
      totalBalance = accountsData
          .where((acc) => acc.scope == 'group' && acc.groupId == groupId)
          .fold<double>(0, (sum, acc) => sum + acc.balance);
    } else if (groupId == null) {
      // Personal wallet: only include personal accounts (or group accounts without groupId)
      totalBalance = accountsData
          .where((acc) => acc.scope == 'personal' || acc.groupId == null)
          .fold<double>(0, (sum, acc) => sum + acc.balance);
    } else {
      // All wallets
      totalBalance = accountsData.fold<double>(
        0,
        (sum, acc) => sum + acc.balance,
      );
    }

    // What you own right now, whatever period is on screen. Money recorded
    // without an account is already inside the personal total.
    final held = await getHeldAssets(groupId: groupId, scope: scope);
    final groupUnassigned = (groupId != null && groupId != 'all')
        ? await getUnassignedBalance(groupId: groupId)
        : 0.0;

    // Active goals progress
    final goalsData = await getGoals(
      activeOnly: true,
      groupId: groupId,
      scope: scope ?? (groupId == null ? 'personal' : null),
    );
    final goalsProgress = goalsData
        .map(
          (g) => {
            'name': g.name,
            'progress': g.progressPercentage,
            'current': g.currentAmount,
            'target': g.targetAmount,
          },
        )
        .toList();

    // Gold summary
    final goldSummary = await getGoldSummary(groupId: groupId);

    return {
      'income': totals['income'],
      'expense': totals['expense'],
      'saving': totals['saving'],
      'investment': totals['investment'],
      'balance': totals['balance'],
      'transactionCount': totals['count'],
      'topExpenseCategories': topExpenseQuery,
      'totalBalance': totalBalance,
      'cashBalance': totalBalance + groupUnassigned,
      'savedTotal': held['saved'],
      'investedTotal': held['invested'],
      'accountCount': accountsData.length,
      'goalsProgress': goalsProgress,
      'activeGoalsCount': goalsData.length,
      'goldSummary': goldSummary,
    };
  }

  // ---- Monthly Category Budgets ----

  Future<List<Budget>> getBudgets({String? groupId}) async {
    final db = await database;
    final whereClauses = <String>['deletedAt IS NULL'];
    final args = <Object?>[];

    if (groupId == 'all') {
      // no group filter
    } else if (groupId == null || groupId.isEmpty) {
      whereClauses.add("(groupId IS NULL OR groupId = '')");
    } else {
      whereClauses.add('groupId = ?');
      args.add(groupId);
    }

    final rows = await db.query(
      'budgets',
      where: whereClauses.join(' AND '),
      whereArgs: args,
      orderBy: 'category ASC',
    );
    return rows.map((r) => Budget.fromMap(r)).toList();
  }

  Future<Budget?> getBudgetForCategory(
    String category, {
    String? groupId,
  }) async {
    final normalized = category.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    final budgets = await getBudgets(groupId: groupId);
    for (final b in budgets) {
      if (b.category.trim().toLowerCase() == normalized) return b;
    }
    return null;
  }

  Future<void> upsertBudget(Budget budget) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = budget.toMap();
    map['updatedAt'] = now;
    map['version'] = budget.version;
    map['userId'] = budget.userId ?? AuthService.instance.userId;

    await _runWithSqliteBusyRetry(() async {
      await db.insert(
        'budgets',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    unawaited(
      _upsertRemoteGroupBudget(
        budget,
      ).timeout(const Duration(seconds: 3), onTimeout: () {}),
    );
  }

  Future<void> deleteBudget(String id) async {
    final db = await database;
    final existing = await db.query(
      'budgets',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE budgets SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [now, now, id],
    );
    if (existing.isNotEmpty) {
      final b = Budget.fromMap(existing.first);
      unawaited(
        _upsertRemoteGroupBudget(
          b,
          deletedAtMs: now,
        ).timeout(const Duration(seconds: 3), onTimeout: () {}),
      );
    }
  }

  Future<void> _upsertRemoteGroupBudget(
    Budget budget, {
    int? deletedAtMs,
  }) async {
    final groupId = budget.groupId;
    if (groupId == null || groupId.isEmpty) return;
    try {
      await _supabase.from('budgets').upsert({
        'id': budget.id,
        'category': budget.category,
        'limit_amount': budget.limitAmount,
        'period': budget.period,
        'alert_threshold': budget.alertThreshold,
        'scope': budget.scope,
        'group_id': groupId,
        'user_id': budget.userId ?? AuthService.instance.userId,
        'created_at': budget.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'version': budget.version,
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  // ---- Recurring / Planned Bills ----

  Future<List<RecurringRule>> getRecurringRules({
    String? groupId,
    bool activeOnly = false,
  }) async {
    final db = await database;
    final whereClauses = <String>['deletedAt IS NULL'];
    final args = <Object?>[];

    if (activeOnly) {
      whereClauses.add('isActive = 1');
    }
    if (groupId == 'all') {
      // no group filter
    } else if (groupId == null || groupId.isEmpty) {
      whereClauses.add("(groupId IS NULL OR groupId = '')");
    } else {
      whereClauses.add('groupId = ?');
      args.add(groupId);
    }

    final rows = await db.query(
      'recurring_rules',
      where: whereClauses.join(' AND '),
      whereArgs: args,
      orderBy: 'nextDueDate ASC',
    );
    return rows.map((r) => RecurringRule.fromMap(r)).toList();
  }

  Future<void> upsertRecurringRule(RecurringRule rule) async {
    final db = await database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final map = rule.toMap();
    map['updatedAt'] = now;
    map['version'] = rule.version;
    map['userId'] = rule.userId ?? AuthService.instance.userId;

    await _runWithSqliteBusyRetry(() async {
      await db.insert(
        'recurring_rules',
        map,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    unawaited(
      _upsertRemoteGroupRecurringRule(
        rule,
      ).timeout(const Duration(seconds: 3), onTimeout: () {}),
    );
  }

  Future<void> deleteRecurringRule(String id) async {
    final db = await database;
    final existing = await db.query(
      'recurring_rules',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.rawUpdate(
      'UPDATE recurring_rules SET deletedAt = ?, updatedAt = ?, version = COALESCE(version, 0) + 1 WHERE id = ?',
      [now, now, id],
    );
    if (existing.isNotEmpty) {
      final rule = RecurringRule.fromMap(existing.first);
      unawaited(
        _upsertRemoteGroupRecurringRule(
          rule,
          deletedAtMs: now,
        ).timeout(const Duration(seconds: 3), onTimeout: () {}),
      );
    }
  }

  Future<void> _upsertRemoteGroupRecurringRule(
    RecurringRule rule, {
    int? deletedAtMs,
  }) async {
    final groupId = rule.groupId;
    if (groupId == null || groupId.isEmpty) return;
    try {
      await _supabase.from('recurring_rules').upsert({
        'id': rule.id,
        'title': rule.title,
        'amount': rule.amount,
        'type': rule.type,
        'category': rule.category,
        'account_id': _normalizeRemoteAccountId(rule.accountId),
        'frequency': rule.frequency,
        'next_due_date': rule.nextDueDate.toUtc().toIso8601String(),
        'is_active': rule.isActive,
        'auto_create': rule.autoCreate,
        'scope': rule.scope,
        'group_id': groupId,
        'user_id': rule.userId ?? AuthService.instance.userId,
        'created_at': rule.createdAt.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'version': rule.version,
        if (deletedAtMs != null)
          'deleted_at': DateTime.fromMillisecondsSinceEpoch(
            deletedAtMs,
          ).toUtc().toIso8601String(),
      });
    } catch (_) {}
  }

  // ---- Notification-Detected Transaction Suggestions ----

  Future<void> insertDetectedTransaction(DetectedTransaction item) async {
    final db = await database;
    await db.insert(
      'detected_transactions',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<DetectedTransaction>> getPendingDetectedTransactions({
    int limit = 30,
  }) async {
    final db = await database;
    final rows = await db.query(
      'detected_transactions',
      where: "status = 'pending'",
      orderBy: 'detectedAt DESC',
      limit: limit,
    );
    return rows.map((r) => DetectedTransaction.fromMap(r)).toList();
  }

  Future<DetectedTransaction?> getDetectedTransactionById(String id) async {
    final db = await database;
    final rows = await db.query(
      'detected_transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : DetectedTransaction.fromMap(rows.first);
  }

  Future<DetectedTransaction?> findPairablePendingDetectedTransaction({
    required double amount,
    required bool incomingIsIncome,
    required String sourceApp,
    required DateTime around,
    Duration window = const Duration(minutes: 5),
  }) async {
    final db = await database;
    final minMs = around.subtract(window).millisecondsSinceEpoch;
    final maxMs = around.add(window).millisecondsSinceEpoch;
    final oppositeIncome = incomingIsIncome ? 0 : 1;
    final rows = await db.query(
      'detected_transactions',
      where:
          "status = 'pending' AND type != 'transfer' AND isIncome = ? AND ABS(amount - ?) < 0.01 AND LOWER(sourceApp) != LOWER(?) AND detectedAt BETWEEN ? AND ?",
      whereArgs: [oppositeIncome, amount, sourceApp.trim(), minMs, maxMs],
      orderBy: 'detectedAt DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : DetectedTransaction.fromMap(rows.first);
  }

  Future<bool> hasRecentDetectedOrSavedDuplicate({
    required double amount,
    required DateTime around,
    Duration window = const Duration(minutes: 3),
  }) async {
    final db = await database;
    final minMs = around.subtract(window).millisecondsSinceEpoch;
    final maxMs = around.add(window).millisecondsSinceEpoch;
    final pendingHit = await db.rawQuery(
      'SELECT 1 FROM detected_transactions WHERE ABS(amount - ?) < 0.01 AND detectedAt BETWEEN ? AND ? LIMIT 1',
      [amount, minMs, maxMs],
    );
    if (pendingHit.isNotEmpty) return true;
    final txHit = await db.rawQuery(
      'SELECT 1 FROM transactions WHERE deletedAt IS NULL AND ABS(amount - ?) < 0.01 AND createdAt BETWEEN ? AND ? LIMIT 1',
      [amount, minMs, maxMs],
    );
    return txHit.isNotEmpty;
  }

  Future<void> markDetectedTransactionSaved(String id, String savedTxId) async {
    final db = await database;
    await db.update(
      'detected_transactions',
      {
        'status': 'saved',
        'savedTxId': savedTxId,
        'resolvedAt': DateTime.now().millisecondsSinceEpoch,
        // The original alert text may hold account numbers; once the entry is
        // saved we only need the parsed fields.
        'rawTitle': '',
        'rawBody': '',
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> markDetectedTransactionDismissed(String id) async {
    final db = await database;
    await db.update(
      'detected_transactions',
      {
        'status': 'dismissed',
        'resolvedAt': DateTime.now().millisecondsSinceEpoch,
        'rawTitle': '',
        'rawBody': '',
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Keeps the detection inbox small and private: suggestions nobody acted on
  /// for a week are dismissed, and resolved ones are deleted after a month.
  Future<void> pruneDetectedTransactions() async {
    final db = await database;
    final now = DateTime.now();
    final weekAgo = now
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;
    final monthAgo = now
        .subtract(const Duration(days: 30))
        .millisecondsSinceEpoch;
    await db.update(
      'detected_transactions',
      {
        'status': 'dismissed',
        'resolvedAt': now.millisecondsSinceEpoch,
        'rawTitle': '',
        'rawBody': '',
      },
      where: "status = 'pending' AND detectedAt < ?",
      whereArgs: [weekAgo],
    );
    await db.delete(
      'detected_transactions',
      where:
          "status != 'pending' AND resolvedAt IS NOT NULL AND resolvedAt < ?",
      whereArgs: [monthAgo],
    );
  }

  Future<void> dismissAllDetectedTransactions() async {
    final db = await database;
    await db.update('detected_transactions', {
      'status': 'dismissed',
      'resolvedAt': DateTime.now().millisecondsSinceEpoch,
      'rawTitle': '',
      'rawBody': '',
    }, where: "status = 'pending'");
  }

  // ------------------------- IOUs (Hutang-Piutang / Reimburse) --------------

  Future<void> insertIou(IouEntry entry) async {
    final db = await database;
    await db.insert(
      'ious',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<IouEntry?> getIouById(String id) async {
    final db = await database;
    final rows = await db.query(
      'ious',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : IouEntry.fromMap(rows.first);
  }

  Future<List<IouEntry>> getOpenIous({String? groupId, int limit = 50}) async {
    final db = await database;
    String where;
    List<Object?> args;
    if (groupId == 'all') {
      where = "status = 'open'";
      args = const [];
    } else if (groupId != null && groupId.isNotEmpty) {
      where = "status = 'open' AND groupId = ?";
      args = [groupId];
    } else {
      where = "status = 'open' AND (groupId IS NULL OR scope = 'personal')";
      args = const [];
    }
    final rows = await db.query(
      'ious',
      where: where,
      whereArgs: args,
      orderBy: 'createdAt DESC',
      limit: limit,
    );
    return rows.map((r) => IouEntry.fromMap(r)).toList();
  }

  Future<List<IouEntry>> findOpenIousByPerson(
    String person, {
    String? groupId,
  }) async {
    final open = await getOpenIous(groupId: groupId);
    final needle = person.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    return open.where((e) {
      final p = e.person.toLowerCase();
      return p == needle || p.contains(needle) || needle.contains(p);
    }).toList();
  }

  Future<void> markIouSettled(String id, {double? paidAmount}) async {
    final db = await database;
    final existing = await getIouById(id);
    if (existing == null) return;
    await db.update(
      'ious',
      {
        'status': 'settled',
        'paidAmount': paidAmount ?? existing.amount,
        'settledAt': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ------------------------- Installments (PayLater / Cicilan) --------------

  Future<void> insertInstallment(InstallmentPlan plan) async {
    final db = await database;
    await db.insert(
      'installments',
      plan.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<InstallmentPlan?> getInstallmentById(String id) async {
    final db = await database;
    final rows = await db.query(
      'installments',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : InstallmentPlan.fromMap(rows.first);
  }

  Future<List<InstallmentPlan>> getActiveInstallments({
    String? groupId,
    int limit = 50,
  }) async {
    final db = await database;
    String where;
    List<Object?> args;
    if (groupId == 'all') {
      where = "status = 'active'";
      args = const [];
    } else if (groupId != null && groupId.isNotEmpty) {
      where = "status = 'active' AND groupId = ?";
      args = [groupId];
    } else {
      where = "status = 'active' AND (groupId IS NULL OR scope = 'personal')";
      args = const [];
    }
    final rows = await db.query(
      'installments',
      where: where,
      whereArgs: args,
      orderBy: 'nextDueDate ASC',
      limit: limit,
    );
    return rows.map((r) => InstallmentPlan.fromMap(r)).toList();
  }

  Future<List<InstallmentPlan>> findActiveInstallmentsByTitle(
    String query, {
    String? groupId,
  }) async {
    final active = await getActiveInstallments(groupId: groupId);
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return active;
    return active.where((p) {
      final t = p.title.toLowerCase();
      final prov = (p.provider ?? '').toLowerCase();
      return t.contains(needle) ||
          needle.contains(t) ||
          (prov.isNotEmpty && (prov.contains(needle) || needle.contains(prov)));
    }).toList();
  }

  Future<void> deleteInstallment(String id) async {
    final db = await database;
    await db.delete('installments', where: 'id = ?', whereArgs: [id]);
    await db.delete(
      'installment_payments',
      where: 'planId = ?',
      whereArgs: [id],
    );
  }

  /// Remembers which transaction paid which month of a plan, so that deleting
  /// or undoing the payment can put the plan back.
  Future<void> linkInstallmentPayment(String txId, String planId) async {
    final db = await database;
    await db.insert('installment_payments', {
      'txId': txId,
      'planId': planId,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// When this plan was last paid (null if never, or if the payment was
  /// deleted). Used to stop an accidental second tap or a re-sent message from
  /// paying two months at once.
  Future<DateTime?> lastInstallmentPaymentAt(String planId) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT MAX(t.createdAt) AS at FROM installment_payments p '
      'JOIN transactions t ON t.id = p.txId '
      'WHERE p.planId = ? AND t.deletedAt IS NULL',
      [planId],
    );
    final v = rows.isEmpty ? null : rows.first['at'];
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    return null;
  }

  Future<void> _revertInstallmentPayments(List<String> txIds) async {
    if (txIds.isEmpty) return;
    final db = await database;
    final marks = txIds.map((_) => '?').join(',');
    final links = await db.rawQuery(
      'SELECT txId, planId FROM installment_payments WHERE txId IN ($marks)',
      txIds,
    );
    for (final link in links) {
      final plan = await getInstallmentById(link['planId'] as String);
      if (plan != null && plan.paidMonths > 0) {
        final wasCompleted = plan.status == 'completed';
        await insertInstallment(
          plan.copyWith(
            paidMonths: plan.paidMonths - 1,
            status: 'active',
            // A finished plan never moved its due date on the last payment.
            nextDueDate: wasCompleted
                ? plan.nextDueDate
                : previousMonthlyDue(plan.nextDueDate, plan.startDate),
          ),
        );
      }
      await db.delete(
        'installment_payments',
        where: 'txId = ?',
        whereArgs: [link['txId']],
      );
    }
  }
}
