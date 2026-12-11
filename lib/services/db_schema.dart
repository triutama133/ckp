import 'package:sqflite/sqflite.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/builtin_categories.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

// Schema creation and migrations for the local SQLite database, kept apart
// from DBService so the query code is not buried under 1,000 lines of
// ALTER TABLE history. Bump DBService's `version` when adding a step here.

/// Builds a fresh database (first install).
Future<void> createSchema(Database db) async {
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
            groupId TEXT,
            transferId TEXT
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

  await DBService.createIndexes(db);
}

/// Upgrades an existing database one step at a time.
Future<void> upgradeSchema(Database db, int oldVersion, int newVersion) async {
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
    await db.execute('ALTER TABLE transactions ADD COLUMN deletedAt INTEGER');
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
      await db.execute('ALTER TABLE transactions ADD COLUMN accountId TEXT');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE transactions ADD COLUMN goalId TEXT');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE transactions ADD COLUMN imageUrl TEXT');
    } catch (_) {}
    try {
      await db.execute('ALTER TABLE transactions ADD COLUMN voiceUrl TEXT');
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
      await db.execute("ALTER TABLE transactions ADD COLUMN groupId TEXT");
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
      await db.execute("ALTER TABLE gold_holdings ADD COLUMN groupId TEXT");
    } catch (_) {}
    try {
      await db.execute(
        "ALTER TABLE gold_transactions ADD COLUMN scope TEXT DEFAULT 'personal'",
      );
    } catch (_) {}
    try {
      await db.execute("ALTER TABLE gold_transactions ADD COLUMN groupId TEXT");
    } catch (_) {}
  }
  if (oldVersion < 19) {
    // Add accountId and scope columns to categories for wallet-specific categories
    try {
      await db.execute("ALTER TABLE categories ADD COLUMN accountId TEXT");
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
      await db.execute("ALTER TABLE categories ADD COLUMN accountId TEXT");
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
    await DBService.createIndexes(db);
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
  if (oldVersion < 33) {
    // v33: the two halves of a transfer share a transferId.
    try {
      await db.execute('ALTER TABLE transactions ADD COLUMN transferId TEXT');
    } catch (_) {}
    try {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_transfer ON transactions(transferId)',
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
}
