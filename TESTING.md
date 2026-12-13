# Testing

## 1. Current state

| Suite | Location | What it covers | Status (2026-10-31) |
|---|---|---|---|
| Unit | `test/services/parser_utils_test.dart` | Amount/date parsing for chat input (27 cases, including regressions) | ✅ passing |
| Unit | `test/core/formatters_test.dart`, `test/core/app_theme_test.dart` | Rupiah formatting, light/dark theme parity | ✅ passing |
| Unit | `test/group_models_test.dart` | `GroupMember.fromMap` with a snake_case payload | ✅ passing |
| Widget | `test/widget_test.dart` | `MyApp` shows the init-error screen | ✅ passing |
| Manual | `docs/TESTING_CHECKLIST.md`, `docs/FUNCTIONAL_TEST_CHECKLIST.md`, `docs/TESTING_REALTIME.md` | End-to-end feature and realtime checks | manual |
| Backend scripts | `scripts/realtime_test.mjs`, `scripts/create_test_users.mjs`, `scripts/supabase_realtime_rls_test.sql`, `tools/test_supabase_query.py` | RLS and realtime against a real Supabase project | manual |

CI (`.github/workflows/ci.yml`) runs the env guard, `dart format` check, `flutter analyze` and `flutter test` on every PR and on pushes to `main`. Coverage is still thin: `ParserService.parseText` end to end, sync mapping and `DBService` are untested.

## 2. Running tests

```bash
flutter pub get
flutter test                       # all tests
flutter test test/group_models_test.dart
flutter test --coverage            # writes coverage/lcov.info
flutter analyze                    # must be clean of errors before PR
```

Realtime/RLS scripts (need a tooling env with real keys, **never** the bundled app `.env`; see SECURITY.md):

```bash
node scripts/create_test_users.mjs
node scripts/realtime_test.mjs
```

## 3. What to test, by priority

1. **`ParserService.parseText` / `parseIntent`**: amount/date extraction is covered via `lib/services/parser_utils.dart`. Category, account and goal matching still need tests. Table-driven cases for amounts (`35rb`, `1,5jt`, `Rp 12.000`, `2k`), type (income/expense/saving), category keywords, account and goal names, relative dates (`kemarin`), delete/query intents.
2. **Model mapping**: `toMap` → `fromMap` round trip for every model. snake_case ↔ camelCase for synced tables.
3. **Sync mapping**: `SyncService` local↔remote row conversion, FK sanitization (virtual/`saving_` account IDs → null), conflict strategy decisions.
4. **`DBService` balance math**: `recalculateAccountBalances`, `getUnassignedBalance`, transfers, soft delete excluded from totals.
5. **Widgets**: dashboard totals for a seeded DB, manual transaction form validation, login form validation.
6. **Edge Functions**: `group_reset` rejects non-members (401/403). `send_push` authorization once fixed.

## 4. How to make code testable

Services are singletons that grab `Supabase.instance.client` at construction and open SQLite through `path_provider`. Until they are refactored:

- **SQLite in tests**: add `sqflite_common_ffi` as a dev dependency, call `sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;` in `setUpAll`, and use `inMemoryDatabasePath`. This needs a seam in `DBService` to inject the path/factory.
- **Supabase**: initialize with a dummy URL/key in `setUpAll` (`Supabase.initialize(url: 'http://localhost', anonKey: 'test')`) so singletons can be constructed. Don't hit the network in unit tests.
- **dotenv**: `dotenv.testLoad(fileInput: 'SUPABASE_URL=http://localhost\nSUPABASE_ANON_KEY=x')`. Note that `MyApp` already tolerates uninitialized dotenv.
- **SharedPreferences**: `SharedPreferences.setMockInitialValues({})`.
- **Platform plugins** (ML Kit, speech, notifications, Firebase): keep them out of unit tests. Test the parsing of their outputs (`ReceiptData`) instead.
- Prefer extracting pure functions (parsing, mapping, math) out of the big services. They can then be tested without any of the above.

New logic should come with a test. New screens should have at least one widget test for the empty/error state.

## 5. Conventions

- Files: `test/<area>/<subject>_test.dart`, mirroring `lib/` (e.g. `test/services/parser_service_test.dart`).
- Use `group()` per method and descriptive `test()` names stating the behavior.
- Table-driven tests for the parser:

```dart
final cases = <String, double>{
  'makan 35rb': 35000,
  'gaji 7,5jt': 7500000,
  'parkir Rp 5.000': 5000,
};
cases.forEach((input, amount) {
  test('parses amount from "$input"', () async {
    final tx = await ParserService.instance.parseText(input);
    expect(tx?.amount, amount);
  });
});
```

- Use `package:catatan_keuangan_pintar/...` imports in tests.
- No real network, no real secrets, no dependency on test order.

### Parser phrase corpus

`test/eval/parser_corpus.dart` lists real chat phrases and what the parser must
make of them (intent, amounts, type, category, who owes whom...).
`test/eval/parser_eval_test.dart` runs each as its own named test.

When someone reports a sentence the chat got wrong, add it to the corpus first
(it fails), then fix the parser. Run just this part with
`flutter test test/eval`.

## 6. Manual regression (before release)

Run the checklists in `docs/TESTING_CHECKLIST.md` on a physical Android and iOS device, covering at least:

- Sign up → confirm email → login. Google login. Reset password deep link.
- Add a transaction via chat, manual, OCR and voice while **offline**, go online, verify sync and balances.
- Two accounts in one group: invite → accept → transaction on device A appears on B in realtime. Chat push arrives.
- Sign out → sign in as a different user: no data from the previous user is visible.
- Gold buy/sell, goal progress, category keyword affecting chat parsing.
- Light and dark mode on the main screens.

## 7. CI

`.github/workflows/ci.yml` runs:

1. `cp .env.client.example .env.client` (the app bundles it as an asset)
2. `scripts/check_client_env.sh` (fails on privileged keys in the bundled env)
3. `flutter pub get`
4. `dart format --output=none --set-exit-if-changed lib test`
5. `flutter analyze`
6. `flutter test --coverage`

Run the same steps locally before pushing.
