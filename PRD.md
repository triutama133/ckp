# Product Requirements: Catatan Keuangan Pintar (CKP)

| | |
|---|---|
| Product | Catatan Keuangan Pintar ("Smart Finance Notes") |
| Package | `catatan_keuangan_pintar` v1.0.0+1 |
| Platforms | Android, iOS (primary); web/desktop scaffolding exists |
| Market | Indonesian users, IDR, Indonesian UI |
| Status | Functional MVP; refactor phase 1 complete (see `docs/archive/REFACTORING_GUIDE.md`) |

## 1. Problem

Recording expenses is tedious, so people stop doing it. Their money is spread across cash, bank and e-wallet accounts. Couples and families have no shared, trustworthy view of joint spending. Connectivity in Indonesia is unreliable, so cloud-only apps lose entries.

## 2. Goals

1. **Fast capture**: log a transaction in under 5 seconds by typing a natural sentence ("makan siang 35rb pakai gopay").
2. **Clarity**: one dashboard that answers "how much did I spend, on what, and how much is left?"
3. **Shared finance**: families and teams see and edit a group ledger in near real time.
4. **Offline-first**: every core action works without internet and syncs later without data loss.

### Non-goals (current)
Bank account aggregation and open banking. Investment portfolio tracking beyond gold. Multi-currency conversion. Tax reporting.

## 3. Personas

| Persona | Need |
|---|---|
| Individual saver | Track personal cash flow, hit savings goals |
| Couple / family | Shared household budget, transparency between members |
| Power user | Multiple wallets, custom categories, history filters, gold savings |

## 4. Features & requirements

Priority: **P0** = must work for release, **P1** = important, **P2** = nice to have.

### 4.1 Authentication (P0)
- Email/password sign-up with email confirmation, sign-in, resend confirmation.
- Google sign-in.
- Forgot/reset password with a 6-digit code sent by email (typed in the app; no link).
- Sign-out pushes pending changes, then wipes local data.
- *Gap:* "Delete account" currently only signs out. A server-side deletion function is still required (app store requirement).

### 4.2 Transaction capture (P0)
- **Chat**: free-text Indonesian input parsed by `ParserService` into amount (supports `rb`, `jt`, `k`, digits with separators), type, category (keywords + merchant map), account, goal, date and group. Supports delete and query intents. Parsed result is confirmed in the chat thread.
- **Manual form**: full fields, including batch entry of multiple items.
- **OCR receipt** (P1): photo → ML Kit → total/items prefilled.
- **Voice** (P1): speech-to-text → chat parser.
- **Acceptance**: a created transaction appears in dashboard, history and account balance immediately, offline included.

### 4.3 Money organization (P0)
- **Accounts/wallets** with emoji icon, color and live balance. Default "Kas" account. Virtual "Belum Dialokasikan" shows unassigned money. Transfers between accounts.
- **Categories**: built-in + custom, with keywords that train the parser. Scope can be global, personal or group.
- **Goals** (P1): target amount/date, optional linked account, progress from `saving` transactions, completion state.
- **Gold savings** (P1): gold types (brand + price/gram), holdings, buy/sell/installment history, unrealized gain from purchase price.

### 4.4 Insights (P0/P1)
- Dashboard: income/expense/net for a selectable period, category breakdown charts (`fl_chart`), quick stats.
- Transaction history with search and filters (period, type, category, account).
- Smart insights and local notifications for spending patterns (P1).

### 4.5 Collaboration (P1)
- Create a group. Invite by email or by token/link. Accept or decline. Roles: owner, admin, member.
- Group-scoped accounts, categories, goals, transactions and gold records, visible to accepted members only.
- Group chat with system messages for transactions. Push notification to other members on new messages.
- Group settings: rename, manage members, revoke invites, reset group data (owner/admin via `group_reset` function).

### 4.6 Sync (P0)
- Auto sync on connectivity regain. Manual "sync now".
- Conflict strategy selectable: last write wins (default), local wins, remote wins.
- Pending changes screen shows what hasn't been uploaded.
- Realtime updates from other group members without manual refresh.

### 4.7 Onboarding & help (P2)
- Interactive app tour (showcase), feature hints, FAQ.

## 5. Non-functional requirements

| Area | Requirement |
|---|---|
| Offline | All P0 flows work offline. No data loss on reconnect |
| Performance | Cold start to usable home < 3 s on mid-range Android. Dashboard renders < 1 s with 10k transactions |
| Privacy | Personal (non-group) records never leave the device. Group data is readable only by accepted members (RLS) |
| Security | No privileged keys in the client. See [SECURITY.md](SECURITY.md) |
| Reliability | Startup survives failure of push, realtime or notifications. Shows a diagnosable error screen if core init fails |
| Localization | Indonesian UI, `id_ID` number/date formats. English locale registered |
| Accessibility | Light/dark themes, MD3 contrast, 48 dp targets |

## 6. Success metrics

- Transactions logged per weekly active user (WAU). Share logged via chat/voice/OCR vs manual.
- D7/D30 retention.
- % of WAU in at least one group with ≥2 accepted members.
- Sync failure rate and pending-change age (p95).
- Crash-free sessions ≥ 99.5%.

## 7. Open issues / roadmap candidates

1. Rotate the keys leaked by earlier builds (**blocker**; the code no longer bundles them, see SECURITY.md).
2. Real account deletion (Edge Function).
3. Finish the FastText native bridge or remove it.
4. Consolidate cloud schema into `supabase/migrations/`.
5. Budgets per category with alerts.
6. Data export (CSV/PDF).
7. Expand automated tests (parser, sync mapping); see [TESTING.md](TESTING.md).
