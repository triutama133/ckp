# Database

CKP has two databases with the same logical model:

| | Local | Cloud |
|---|---|---|
| Engine | SQLite via `sqflite` | Supabase Postgres |
| File / project | `<appDocs>/catatan_keuangan.db` | project from `SUPABASE_URL` |
| Defined in | `DBService._initDB` ([lib/services/db_service.dart](lib/services/db_service.dart)) | [supabase/db_schema.txt](supabase/db_schema.txt) (reference only) + SQL in `docs/` and `supabase/migrations/` |
| Column case | camelCase | snake_case |
| Timestamps | `INTEGER` epoch ms | `timestamptz` |
| Booleans | `INTEGER` 0/1 | `boolean` |
| Access control | none (single device user) | Row Level Security |

## 1. Entities

```text
users ─┬─< group_members >─ groups ─< group_invites
       │                      │
       │      (group_id, optional on all below)
       ├─< accounts ─< goals (account_id)
       │      │  └─< categories (scope/group)
       │      └─< transactions >─ goals
       ├─< gold_types ─< gold_holdings
       │            └─< gold_transactions
       ├─< messages            (group chat; local-only for sync)
       ├─< notifications       (cloud only)
       └─< device_tokens       (cloud only)
```

### Common sync columns
Every synced table carries: `id TEXT` (UUID, or a stable prefix such as `builtin_…` or `default_cash`), `createdAt`, `updatedAt`, `deletedAt` (soft delete), `version INTEGER DEFAULT 1`, `userId`. Shareable tables also have `scope` (`'personal'` | `'group'`/`'shared'` | `'global'` for categories) and `groupId`.

### Tables (local names → cloud names)

| Table | Key fields | Notes |
|---|---|---|
| `transactions` | `amount REAL`, `currency`, `category` (name, not FK), `description`, `date`, `isIncome`, `type` (`income`/`expense`/`saving`/`investment`/`transfer_in`…), `accountId`, `goalId`, `messageId`, `imageUrl`, `voiceUrl` | Core ledger. `accountId NULL` + `goalId NULL` = unassigned money |
| `accounts` | `name`, `type` (`cash`, bank, e-wallet…), `icon` (emoji), `balance`, `color` (hex) | Seeded `default_cash` "Kas". Balance is recalculated from transactions at startup |
| `categories` | `name`, `type`, `keywords` (comma-separated, used by parser), `scope`, `groupId` | Seeded from `BUILTIN_CATEGORIES` with ids `builtin_<slug>` |
| `goals` | `targetAmount`, `currentAmount`, `targetDate`, `isActive`, `completedAt`, `accountId` | Savings targets |
| `groups` | `name`, `description`, `icon`, `createdBy` | Collaboration unit |
| `group_members` | `groupId`, `userId`, `role` (`owner`/`admin`/`member`), `status` (`invited`/`accepted`…), `joinedAt` | Drives RLS on the cloud |
| `group_invites` | `token` (unique), `createdBy`, `expiresAt`, `usedAt` | Link/token invites |
| `gold_types` | `name` (brand), `pricePerGram`, `currency` | |
| `gold_holdings` | `typeId`, `grams`, `purchasePrice` | Holding per gold type |
| `gold_transactions` | `typeId`, `txType` (`buy`/`sell`/`installment`), `mode` (`physical`/`digital`/`installment`), `grams`, `pricePerGram`, `totalValue`, `date`, `note` | |
| `messages` | `text`, `isSystem`, `groupId`, `userId` | Chat log. **Not uploaded by `SyncService`** |
| `users` (cloud) | `email` (unique), `full_name`, `avatar_url` | Profile mirror of `auth.users`; created by `AuthService` / `SyncService` before syncing to satisfy FKs |
| `notifications` (cloud) | `title`, `body`, `type`, `data jsonb`, `is_read` | Filled by the `notify_group_message_insert` trigger |
| `device_tokens` (cloud) | `token`, `platform` | FCM tokens from `PushService` |
| `realtime_outbox` (cloud) | `table_name`, `event_type`, `record_id`, `payload jsonb`, `sent`, `sent_at` | Event queue filled by a `SECURITY DEFINER` trigger on `messages` and drained by the outbox worker (service role). RLS on with no policies, so clients have no access. See `scripts/outbox_and_trigger.sql` |

> Note: the cloud `id`/`user_id` columns are `text`, so RLS compares `user_id = auth.uid()::text`.

### Virtual rows
- `DBService.virtualUnassignedAccountId = 'virtual_unassigned'` (or `virtual_unassigned:<groupId>`) is a **computed** account ("Belum Dialokasikan"), never stored. Its balance is the sum of transactions with no account and no goal.
- Account IDs starting with `saving_` or `virtual_unassigned` are nulled before upload.

## 2. Local migrations

- Versioned through `openDatabase(version: 28, onCreate, onUpgrade)` (v24 adds `messages.card`, v25 adds `accounts.openingBalance`, v26 adds query/sync indexes, v27 adds `budgets`, v28 adds `recurring_rules`). `onCreate` builds the latest schema. `onUpgrade` runs `if (oldVersion < N)` blocks of `ALTER TABLE … ADD COLUMN` / `CREATE TABLE IF NOT EXISTS` / `CREATE INDEX IF NOT EXISTS`.
- `onConfigure` sets `PRAGMA journal_mode=WAL` and `busy_timeout=8000`. Writes retry on `SQLITE_BUSY` (4 attempts, 150 ms).

**To change the local schema:**
1. Bump `version` and update the comment (`// v24 adds …`).
2. Add the column/table to `onCreate`.
3. Add an `if (oldVersion < 24) { … }` block in `onUpgrade`. Wrap `ADD COLUMN` in `try/catch` like the existing blocks so partially migrated devices don't crash.
4. Update the model's `toMap`/`fromMap`/`copyWith`.
5. Update cloud mapping in `SyncService` and `RealtimeSyncService` if the table syncs.
6. Apply the matching cloud change (below).

## 3. Cloud schema & migrations

There is **no single source of truth** for the cloud schema yet:
- `supabase/db_schema.txt`: snapshot for reading only ("not meant to be run").
- `docs/supabase_migration*.sql`, `docs/categories_per_wallet_migration.sql`: incremental changes, applied by hand in the SQL editor.
- `docs/FIX_*RLS*.sql`, `docs/RLS_POLICIES_FIX.sql`: successive RLS rewrites (later files supersede earlier ones).
- `supabase/migrations/`: tracked Supabase CLI migrations (only the chat notification trigger so far).
- `scripts/*.sql`: realtime outbox, realtime RLS.

**Going forward:** add new cloud changes as timestamped files in `supabase/migrations/` (`YYYYMMDDHHMMSS_description.sql`) and apply them with `supabase db push`. Make them idempotent (`if not exists`, `create or replace`, `drop policy if exists`).

## 4. Sync contract

- Upload: local rows with `updatedAt >= lastSync` (or `deletedAt >= lastSync`). For group-scoped tables, only rows with `groupId IS NOT NULL`.
- Download: remote rows with `updated_at >= lastSync − 2h`, filtered by `user_id` and accepted `group_id`s.
- Order: `group_members` → groups → accounts → categories → goals → transactions → gold tables (parents before children).
- Conflict strategy: `last_write_wins` (by `updatedAt`/`version`), `local_wins`, `remote_wins`.
- Deletes propagate as `deleted_at`. Never hard-delete a synced row, or other devices will never learn about it.
- `sync_last_at` (SharedPreferences) is reset to 0 on sign-out, which forces a full download on next login.

## 5. Useful queries / tools

- Pending local changes: `SyncService.hasPendingLocalChanges()`. UI: `/pending-changes`.
- RLS diagnostics: `docs/CHECK_RLS_TRANSACTIONS.sql`.
- Timestamp checks / seed data: `tools/check_timestamps.py`, `tools/populate_test_data.py`.
- Inspect a device DB: pull `catatan_keuangan.db` from the app's documents dir and open with `sqlite3`.
