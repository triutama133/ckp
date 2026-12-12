# Audit status (Antigravity audit, checked against the code on 2026-12-12)

Legend: DONE = fixed and tested · DECIDED = deliberately not done, reason given ·
OPEN = needs a person or a larger project.

## Critical hazards
| # | Item | Status | Notes |
|---|---|---|---|
| H1 | Logout loses personal data | DONE (differently) | Logout warns, offers a JSON backup, and keeps personal data on the phone to restore at next login. Personal data is **not** synced to the cloud on purpose (privacy promise: only Group rows sync). |
| H2 | Transfers counted as income | DONE | `ledger_rules.dart` + tests. Since DB v33 both halves share `transactions.transferId`, so deleting one removes the other exactly (older rows fall back to amount/time matching). The column is local only. |
| H3 | Deep links | DONE | `ckp://invite` registered on Android and iOS; the reset-password link was removed (reset uses an emailed code). |
| H4 | `group_reset` roles | DONE | owner/admin only, checked by the Edge Function. |
| H5 | iOS FastText stub | DONE | Returns no predictions; the parser falls back to its rules. |

## Architecture
| Item | Status | Notes |
|---|---|---|
| 3.1 God objects | PARTLY DONE / DECIDED | Schema + migrations → `db_schema.dart`; group notifications → `group_notifier.dart`; dashboard / manual-entry helper widgets → `lib/widgets`; chat text helpers → `chat_text.dart`. `db_service.dart` 4,900→~3,800 lines. The remaining size is in the build methods of `chat_screen.dart` (~4,000), `dashboard_screen.dart` (~2,300), `manual_transaction_screen.dart` (~2,050): one HookWidget each, with hundreds of closures sharing hook state. Splitting them needs a controller rewrite per screen and screen-level tests first. Not attempted blind. |
| 3.2 Riverpod | DONE | Removed (it had no providers). |
| 3.3 Navigation | DONE | No `Navigator.push` left; router redirects on session change. |

## Database and sync
| Item | Status | Notes |
|---|---|---|
| 4.1 Indexes | DONE | Query, sync and transfer indexes created on fresh installs and upgrades; tested. |
| 4.2 Sync queue | DONE | Pending uploads are saved on disk and reloaded for the same user. |

## Security
| Item | Status | Notes |
|---|---|---|
| 5.1 Rotate credentials | OPEN (owner) | Do in the Supabase and Firebase consoles. The Firebase client config files stay tracked (client IDs, accepted earlier). |
| 5.2 Outbox worker auth | DONE | Bearer token required. |
| 5.3 Stray files | DONE | `.pid`/`.bak`/state/coverage files untracked and ignored; the unauthenticated prototype server archived under `docs/archive/vps-server-prototype/` with a do-not-deploy note. |
| 5.4 Account deletion | DONE | `delete-user` Edge Function, called by the app. |

## Testing
| Item | Status | Notes |
|---|---|---|
| 6.1 Lints | DONE | `avoid_print`, `use_build_context_synchronously`, dead-code/unused checks on; logging goes through `AppLogger`. |
| 6.2 Unit tests | DONE | Models round-trip, sync conflict strategies, DB schema upgrade, transfer pairing, queue persistence. |
| 6.2 70% coverage | DONE | 71.1% of loaded lines (18,180 of 25,560); about 70.5% if the few files no test loads are counted. 801 tests. Screens are now covered by widget tests on a real in-memory database; cloud code (sync, auth, groups, realtime) by tests against a fake Supabase HTTP layer (`test/helpers/fake_supabase.dart`). Not covered by tests: anything that needs a real phone (keyboard, notifications actually shown, permissions, the real Supabase round trip). |

## Added after this audit
- **Group end-to-end encryption** is merged (see `docs/10-e2ee.md`). Checked with unit and widget tests, the SQL migration, a live run against the Supabase project, and a two-emulator UI test (that test found and fixed four bugs). Still OPEN: a phone that was removed from a Group may not discover a Group it joins later (cause not found), old chat messages are not re-sealed when a retry is needed, and no test on a real phone yet.
- Big screens split further, each piece with tests: Chat 4,127 to 2,904 lines (message row, sync and reply bars, space bar, input bar, edit dialog), Dashboard 2,278 to 1,471 (cards), Manual entry 2,072 to 1,631 (batch editor, batch shortcut parser). The `build` methods and Chat's `handleText` (about 530 lines of intent routing that call `sendSystemReply` and `setReplies`) are still long; splitting them means a separate chat controller, which is a larger change (OPEN, optional).
- **Bugs found while raising coverage, all fixed:** auto-sync put a deleted account/goal id back when it meant to send "none" (the cloud refused the row and it stayed queued); "hapus semua transaksi" was read as a reset the chat cannot handle and asked for an amount, now it asks to confirm a delete; `getGoal` returned goals that were already deleted, so a deposit could still change one; the Group settings QR dialog tripped a layout assertion in debug builds, and its menu labels could overflow; several screens and the dashboard wrote to disposed state after a screen was closed.
- **Removed unused code:** `faq_service.dart`, `insights_widget.dart`, `transaction_card.dart` (nothing referenced them) and `example_supabase_main.dart` (an example entry point; `docs/archive/SUPABASE.md` still mentions it as history).
- Still open from the coverage work: a user's own category keyword phrase loses to a built-in category with a similar phrase ("pakan burung" goes to Pets); the on-phone `acceptInvite` does not check whether an invite was already used.
