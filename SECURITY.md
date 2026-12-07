# Security

CKP handles personal financial data. This document describes the security model, the current known issues, and the rules for contributors.

## 1. Model

| Layer | Control |
|---|---|
| Identity | Supabase Auth (email/password, Google). Session/JWT is managed by `supabase_flutter` |
| Cloud data | Postgres **Row Level Security** on every table. Access is by `user_id = auth.uid()::text` or accepted membership in `group_members` (helper `user_is_group_member()`, `SECURITY DEFINER`) |
| Privileged ops | Edge Functions using `SUPABASE_SERVICE_ROLE_KEY` (server-side env only) |
| Device data | SQLite in app documents dir. Wiped on sign-out (`DBService.clearAllLocalData`) |
| Data minimization | Personal (non-group) rows are not uploaded. Only `groupId` rows sync |
| Push | FCM via `send_push` using a Google service account stored as function env |

The client is only allowed to hold `SUPABASE_URL` and `SUPABASE_ANON_KEY`. These are public by design, and RLS is what protects data.

## 2. Known issues (as of 2026-10-31)

### 🔴 S1: Service-role key and Firebase service account were bundled into the app (code fixed, keys still need rotating)
Builds before this fix packaged the root `.env` into every APK/IPA. That file holds `SUPABASE_SERVICE_ROLE`, `FIREBASE_SERVICE_ACCOUNT_JSON` and test JWTs (`JWT_A`, `JWT_B`). Anyone holding the service-role key bypasses all RLS.

**Done:**
- The app now bundles and loads **`.env.client`**, which may contain only `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `ENABLE_CLIENT_REALTIME_WORKER` (template: `.env.client.example`). The root `.env` is for `tools/` and `scripts/` only and is no longer an asset.
- `scripts/check_client_env.sh` fails if `.env.client` contains any other key or `service_role`/`private_key`, or if `pubspec.yaml` bundles `.env` again. CI runs it.

**Still required (manual):**
1. **Rotate** the Supabase service-role key, the Firebase service-account key and the test users' credentials. Assume every build shipped so far has leaked them.
2. Run `flutter clean` so stale `build/` artifacts that contain the old `.env` are removed.
3. Run `scripts/check_client_env.sh` before every release build.

### 🟠 S2: `send_push` did not authorize the caller (fixed in code, needs deploy)
The function now requires `Authorization: Bearer <jwt>`. It resolves the caller via `/auth/v1/user` and only sends when the target is the caller, or belongs to a group where the caller is an accepted member. The service-role key is accepted for server-side callers. `user_id` is URL-encoded, and title/body are capped at 100/500 characters. **Deploy:** `supabase functions deploy send_push`.

### 🟠 S3: `realtime-outbox-worker` has no caller check (fixed in code, needs deploy)
The function now requires `Authorization: Bearer <jwt>` (validating user JWTs via `auth.getUser`) or the service-role key, and applies a 5-second cooldown for client calls. Prefer scheduled invocation (Supabase cron) and keep `ENABLE_CLIENT_REALTIME_WORKER=false`. **Deploy:** `supabase functions deploy realtime-outbox-worker`.

### ✅ S4: Live RLS policies left the database open (fixed 2026-10-31)
An audit of `pg_policies` on 2026-10-31 found `true` policies on `accounts`, `categories`, `group_members` and `users`, plus `debug_*` policies on `messages`. Anyone holding the anon key could read and modify all accounts and categories, read all chat messages and user emails, and add themselves to any group. `user_is_group_member()` also ignored invite status and removal.

**Fix:** `supabase/migrations/20261031000000_secure_rls.sql` drops every policy on those tables and recreates one clean set:
- `authenticated` only; `anon` has no access.
- Data rows: your own rows, or rows of a group where you are an accepted, non-removed member.
- Membership changes are limited to group owners/admins. A trigger stops members from changing their own role or undoing a removal.
- Invite-by-email and invite links go through the `find_user_by_email` / `accept_group_invite` RPCs.

Applied 2026-10-31. Verified: as `anon`, accounts/categories/messages/users/group_members return 0 rows (tables hold 16 accounts, 537 messages, 4 users, 29 memberships). The app falls back to direct queries if the RPCs are ever missing.

### 🟠 S5: Account deletion (fixed in code, needs deploy)
`supabase/functions/delete-user` removes the caller's personal rows, detaches or cleans up groups, deletes `public.users`, and removes the `auth.users` account. `AuthService.deleteAccount()` invokes it and clears local state; Settings → Keamanan → Hapus akun exposes the flow with an optional local backup prompt. **Deploy:** `supabase functions deploy delete-user`. Also redeploy `group_reset` (`supabase functions deploy group_reset`) for the owner/admin role check.

### ✅ S6: Sensitive logging (mitigated)
`SyncService` logs user ID and email on every sync. In release builds `main.dart` now silences `debugPrint` and zone `print`, so these no longer reach `logcat`/Console. Debug builds still log, so never log tokens.

### ⚪ S7: Local data at rest
SQLite is unencrypted. It's protected by OS app sandboxing only. Consider `sqflite_sqlcipher` plus a key in the Keychain/Keystore if the threat model includes rooted or jailbroken devices or device backups.

### ⚪ S8: Committed Firebase config
`android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist` are tracked. These identify the Firebase project and aren't secret on their own, but restrict the API key to the app's package/bundle ID and SHA fingerprints in Google Cloud Console.

## 3. Secrets inventory

| Secret | Where it may live | Never in |
|---|---|---|
| `SUPABASE_ANON_KEY` | `.env.client` (bundled) | — |
| `SUPABASE_SERVICE_ROLE(_KEY)` | Edge Function env, root `.env` (tooling only), CI secrets | `.env.client`, app assets, git |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | `send_push` function env | app assets, git |
| Google OAuth client secret | Supabase Auth dashboard | app, git |
| Test JWTs / passwords | local tooling env | app assets, git |

`.env`, `.env.client`, `.env.local` and `.env.*.local` are git-ignored. Commit only `.env.example` and `.env.client.example` with placeholder values.

## 4. Contributor rules

- Never use the service-role key from Flutter code. If something needs to bypass RLS, write an Edge Function that verifies `Authorization: Bearer <jwt>` and checks membership before acting (see `supabase/functions/group_reset`).
- Every new table: `enable row level security` plus explicit policies in a tracked migration.
- `SECURITY DEFINER` functions must `set search_path = public` and validate inputs.
- Validate deep link parameters. Only handle the `ckp` scheme and known paths.
- Don't log secrets, tokens, full payloads or receipts.
- Keep personal data local unless the user explicitly shares it to a group.

## 5. Reporting

Report vulnerabilities privately to the maintainer (repo owner `triutama133` on GitHub) rather than opening a public issue. Include steps to reproduce and the affected build.
