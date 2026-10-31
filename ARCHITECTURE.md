# Architecture

Catatan Keuangan Pintar (CKP) is a Flutter personal and group finance app. Data lives in a **local SQLite database first** and syncs to **Supabase** (Postgres + Auth + Realtime + Edge Functions). Firebase is used only for push notifications (FCM).

> Related: [DATABASE.md](DATABASE.md) · [SECURITY.md](SECURITY.md) · [docs/02-system-architecture.md](docs/02-system-architecture.md) (Indonesian, older)

## 1. High-level picture

```text
┌──────────────────────────── Flutter app ────────────────────────────┐
│  lib/screens, lib/widgets   (UI: HookWidget / StatefulWidget)        │
│            │ calls singletons directly                               │
│  lib/services/*  (XxxService.instance)                               │
│     ├─ DBService ───────────► SQLite  catatan_keuangan.db (v23, WAL) │
│     ├─ SyncService / AutoSyncService ─┐                              │
│     ├─ RealtimeSyncService ◄──────────┼── Supabase Realtime          │
│     ├─ AuthService / GroupService ────┼── Supabase Auth + Postgres   │
│     ├─ ParserService / FastText / OCR / Voice  (on-device input)     │
│     └─ PushService / SmartNotificationService ── FCM / local notifs  │
└───────────────────────────────────────┼─────────────────────────────┘
                                        ▼
                Supabase: Postgres (RLS) · Auth · Realtime
                Edge Functions: send_push · group_reset · realtime-outbox-worker
```

## 2. Repository layout

| Path | Purpose |
|---|---|
| `lib/main.dart` | Bootstrap, error zone, deep links, `MaterialApp.router` |
| `lib/core/routing/app_router.dart` | `GoRouter` routes and auth redirect |
| `lib/core/theme/app_theme.dart`, `lib/core/design_system.dart` | Material 3 theme and design tokens (see [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)) |
| `lib/core/logging/app_logger.dart` | `AppLogger.info/warn/error` wrapper over `debugPrint` |
| `lib/models/` | Plain data classes with `toMap`/`fromMap`/`copyWith`; re-exported by `models.dart` and by `db_service.dart` |
| `lib/services/` | All business logic, persistence, sync and platform integrations |
| `lib/screens/` | One file per screen (several are 1–2k lines) |
| `lib/widgets/` | Shared widgets (insights, hints, transaction card) |
| `supabase/functions/` | Deno Edge Functions |
| `supabase/migrations/` | Tracked SQL migrations (currently one: chat notification trigger) |
| `docs/` | Historical guides, RLS fix scripts, migration SQL (mostly Indonesian) |
| `tools/` | Node outbox worker, alt self-hosted server, FastText training pipeline, Python helpers |
| `scripts/` | Realtime/RLS test scripts and SQL |
| `assets/` | `fasttext/rules.model`, `data/merchants.json`, app icon |

## 3. Layers

### Presentation
- Screens are `HookWidget` (flutter_hooks) or `StatefulWidget`. **Riverpod is installed (`ProviderScope` in `main.dart`) but no providers are defined yet.** Screens read and write data by calling service singletons directly and re-querying after mutations.
- Navigation: `GoRouter` with named routes is the declared system, but most in-app navigation still uses `Navigator.push` (~74 call sites against ~16 `context.go/push`).
- `HomeScreen` hosts a 4-tab `NavigationBar` + `IndexedStack`: Dashboard, Chat, Manual, Lainnya (More). The More tab links to accounts, categories, goals, gold, history, groups, sync and settings.
- First-run tour uses `showcaseview` via `TutorialService` / `OnboardingService`.

### Services (singletons, `XxxService.instance`)

| Service | Responsibility |
|---|---|
| `DBService` (~3.6k lines) | SQLite open/migrate, CRUD for every entity, balance recalculation, virtual "Belum Dialokasikan" (unassigned) account, best-effort direct upserts of group-scoped rows to Supabase |
| `SyncService` | Full bidirectional sync (`syncAll`) in FK dependency order, conflict strategy, user/group backfills |
| `AutoSyncService` | Connectivity listener, pending queue, triggers sync when online |
| `RealtimeSyncService` | Subscribes to Postgres changes (per group / per user) and broadcast channel `outbox:messages`; applies remote rows to SQLite; dedupes echo uploads |
| `AuthService` | Supabase email/password + Google sign-in, password reset, profile row in `public.users`, sign-out cleanup |
| `GroupService` | Groups, members, invites (token and email), remote/local mode (`useRemote`, `provider`) |
| `ParserService` (~1.3k lines) | Rule-based Indonesian NLP: category, account, goal, intent (create/delete/query). Amount/date/similarity live in pure `parser_utils.dart` |
| `FastTextService` | Optional classifier; native bridge is a stub on Android/iOS |
| `OCRService` | ML Kit text recognition → `ReceiptData` |
| `VoiceService` | `speech_to_text` wrapper |
| `PushService` | FCM token registration into `device_tokens` |
| `SmartNotificationService` | Local notifications + spending insights (`SmartInsight`, `SpendingPattern`) |
| `InvitationHandler`, `FaqService`, `TutorialService`, `OnboardingService` | Supporting features |

### Data
- **Local**: SQLite, camelCase columns, epoch-millisecond `INTEGER` timestamps, soft delete via `deletedAt`, `version` column.
- **Remote**: Supabase Postgres, snake_case columns, `timestamptz`, RLS on every table.
- Mapping between the two lives in `SyncService._toRemote` / `_toLocal`-style helpers and in `RealtimeSyncService`; some models accept both casings in `fromMap` (e.g. `GroupMember`).

## 4. Startup sequence (`lib/main.dart`)

1. `runZonedGuarded`; transient network errors are swallowed and logged.
2. `dotenv.load('.env.client')`: the bundled, public-only client config (the root `.env` is for tooling and is not bundled).
   Release builds silence `debugPrint`/`print`.
3. Date formatting for the device locale + `id_ID` fallback.
4. `initSupabase()` from `SUPABASE_URL` / `SUPABASE_ANON_KEY`.
5. `GroupService.instance.useRemote = true; provider = 'supabase'`.
6. `Firebase.initializeApp`, register background message handler.
7. `PushService` (non-fatal), `SmartNotificationService`, `AutoSyncService`, `RealtimeSyncService` (non-fatal).
8. `DBService.recalculateAccountBalances()` to repair drift.
9. `runApp(ProviderScope(MyApp))`. If any step threw, `MyApp` renders an "App Initialization Failed" screen with the error text.
10. `MyApp` listens for deep links `ckp://reset-password?token=…` and, only if `ENABLE_CLIENT_REALTIME_WORKER=true`, invokes the `realtime-outbox-worker` function every 2 minutes.

Routing: `/` (splash) decides between `/home` and `/login`. The router `redirect` sends unauthenticated users to `/login` and authenticated users away from auth routes.

## 5. Sync model

**Write path**: UI → `DBService` writes SQLite (sets `updatedAt`, bumps `version`) → `AutoSyncService` queues/triggers → `SyncService.syncAll()`.

**`syncAll` per run**:
1. Ensure `public.users` row exists (prevents FK failures).
2. Backfill local `userId`, group owners; fix stuck `invited` memberships.
3. Sync `group_members` first, then recompute accepted group IDs, then remaining tables in FK order (groups → accounts → categories → goals → transactions → gold tables …).
4. For each table: upload rows with `updatedAt >= lastSync` (or recently deleted), sanitize FKs (e.g. null out unknown/virtual `accountId`), skip rows just received via realtime, then download remote rows newer than `lastSync − 2h` (clock-skew buffer) and merge.
5. Store `sync_last_at` in `SharedPreferences`.

**Scoping rules**:
- `messages` is **local-only** for sync (chat history is not uploaded by `syncAll`; group chat delivery uses the server trigger + realtime).
- Group-scoped tables (`accounts`, `categories`, `goals`, `transactions`, `gold_*`) upload **only rows with `groupId`**. Personal data stays on device.

**Conflicts**: strategy stored in prefs, one of `last_write_wins` (default), `local_wins`, `remote_wins`; configurable in Sync Settings.

**Realtime**: Postgres-changes subscriptions filtered by `group_id` / `user_id`, plus broadcast fallback fed by the outbox worker. Received IDs are remembered briefly so the next upload does not echo them back.

**Sign-out**: best-effort sync (8 s timeout) → sign out → `DBService.clearAllLocalData()` → reset `sync_last_at`. This prevents data leaking across accounts on a shared device.

## 6. Backend components

| Component | Role |
|---|---|
| `supabase/functions/send_push` | FCM HTTP v1 push to a `user_id`'s `device_tokens` using a service account |
| `supabase/functions/group_reset` | Validates caller JWT + accepted membership, then resets a group's data with the service role |
| `supabase/functions/realtime-outbox-worker` | Reads `realtime_outbox`, broadcasts to `outbox:messages` |
| `supabase/migrations/20260215_chat_notifications_trigger.sql` | `after insert on messages` → rows in `notifications` for other accepted members |
| `tools/realtime_outbox_worker.js` | Node alternative to the outbox Edge Function (`npm run start:worker`) |
| `tools/server/` | Experimental self-hosted Node + Postgres server (Docker), see `docs/06-vps-migration-guide.md` |

## 7. Known architectural debt

- God objects: `DBService` (3.6k lines), `chat_screen`, `manual_transaction_screen`, `dashboard_screen` (2k+ lines each).
- No state-management layer in practice; screens query services directly, so cross-screen refresh uses tricks like `_dashboardRefreshKey`.
- Two navigation styles coexist (`Navigator.push` and `GoRouter`).
- Singletons create `Supabase.instance.client` at construction, which makes unit testing services hard.
- Database schema is not managed by tracked migrations (see [DATABASE.md](DATABASE.md)).
- [docs/archive/REFACTORING_GUIDE.md](docs/archive/REFACTORING_GUIDE.md) lists the planned next phases.
