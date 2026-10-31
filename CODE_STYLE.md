# Code Style

These are the conventions the codebase **actually follows**, plus the rules for new code. When in doubt, match the surrounding file.

## 1. Tooling

- Formatter: `dart format .` (default 80-column style). Run it before committing.
- Analyzer: `flutter analyze`, configured in [analysis_options.yaml](analysis_options.yaml) on top of `package:flutter_lints/flutter.yaml`.
- Many lints are relaxed on purpose (`unused_import`, `dead_code`, `use_build_context_synchronously`, `avoid_print`, `curly_braces_in_flow_control_structures`, and others). Don't add new code that relies on these exemptions. In particular, check `mounted` after `await` before using `context`.
- Enabled extras: `unnecessary_string_interpolations`, `prefer_interpolation_to_compose_strings`, `unnecessary_brace_in_string_interps`, `unnecessary_to_list_in_spreads`.

## 2. Imports

- Use **package imports** for anything in `lib/`: `import 'package:catatan_keuangan_pintar/services/db_service.dart';`. The only relative import is `firebase_options.dart` in `main.dart`.
- Order: `dart:` → `package:flutter` → third-party packages → `package:catatan_keuangan_pintar/...`.
- `db_service.dart` re-exports `models/models.dart`, so existing code often imports models through it. New code may import `models/models.dart` directly.

## 3. Naming

| Thing | Convention | Example |
|---|---|---|
| Files | `snake_case.dart` | `gold_savings_screen.dart` |
| Screens | `XxxScreen` in `lib/screens/` | `GoalsScreen` |
| Services | `XxxService` singleton in `lib/services/` | `SyncService.instance` |
| Models | Noun, no suffix (except `TransactionModel`, to avoid a clash) | `Account`, `GoldHolding` |
| Private members | leading underscore | `_syncTable`, `_db` |
| Route paths / names | kebab-case | `/gold-savings`, `'gold-savings'` |
| Local SQLite columns | camelCase | `groupId`, `createdAt` |
| Supabase columns | snake_case | `group_id`, `created_at` |
| Constants list | SCREAMING_CASE allowed for legacy data | `BUILTIN_CATEGORIES` |

## 4. Services

Every service follows the same singleton shape:

```dart
class FooService {
  FooService._();
  static final FooService instance = FooService._();

  Future<void> initialize() async { ... }
}
```

- Put business logic and I/O in services, not in widgets.
- Keep pure logic (parsing, mapping, math) in plain top-level functions in a separate file so it can be unit-tested without Supabase/SQLite. See `lib/services/parser_utils.dart`.
- Public methods are `Future`-returning and `async`.
- Persist through `DBService`. Don't open your own SQLite handle.
- Any write that should sync must set `updatedAt = DateTime.now().millisecondsSinceEpoch` and bump `version`. Delete with soft delete (`deletedAt`), never a hard `DELETE`, for synced tables.

## 5. Models

Models in `lib/models/` are immutable data classes with:

- `final` fields and a named-parameter constructor,
- `Map<String, Object?> toMap()` producing **local (camelCase, epoch-ms)** shape,
- `static Xxx fromMap(Map<String, Object?>)`, tolerant of null and, where the model is fed by Supabase, of snake_case keys too (`m['groupId'] ?? m['group_id']`),
- `copyWith(...)`.

Booleans are stored as `INTEGER 0/1` locally. Dates are `DateTime` in Dart and `int` milliseconds in SQLite. String enums are documented inline (`// 'income' | 'expense' | 'saving' | 'investment'`).

## 6. Widgets & UI

- Prefer `HookWidget` (flutter_hooks) or `StatefulWidget`, matching the file you're in. Riverpod is available (`ProviderScope` is mounted). New shared state should go in a Riverpod provider rather than another singleton field.
- Use theme values: `Theme.of(context).colorScheme` / `textTheme`, plus tokens from `core/design_system.dart` (`AppSpacing`, `AppBorderRadius`, …). Avoid new hard-coded `Color(0x…)`; see [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md).
- Format money with `formatRupiah(x)` from `lib/core/formatters.dart` (older screens use a local `NumberFormat('#,##0', 'id')`, which is equivalent).
- Extract private sub-widgets (`class _QuickStatCard extends StatelessWidget`) instead of growing `build` methods. The 2k-line screens are debt, not a pattern to copy.
- New navigation should use GoRouter (`context.go/push('/route')`) and a route registered in `app_router.dart`.

## 7. Language

- **User-facing strings are Indonesian** (e.g. `'Halaman tidak ditemukan'`, `'Belum Dialokasikan'`). There is no i18n layer yet. Keep strings inline and in Indonesian.
- Code identifiers and most code comments are English. Comments in Indonesian exist and are acceptable.

## 8. Logging & errors

- Log with `AppLogger.info/warn/error` (wraps `debugPrint`). Don't use `print`.
- Existing logs use emoji prefixes (`🔄`, `✅`, `⚠️`, `❌`); follow that style in the same file.
- **Never log tokens, keys, passwords or full JWTs.** Logging user IDs and emails is already widespread in sync. Avoid adding more.
- Non-critical integrations (push, realtime, balance recalculation) are wrapped in `try/catch` and logged so startup continues.
- Avoid new silent `catch (_) {}` blocks (there are ~68 already). At minimum log at `warn`.
- Comments tagged `// CRITICAL:` mark invariants (FK ordering, user-profile creation, clearing data on logout). Read them before changing nearby code.

## 9. Commits & PRs

- Branch from `main`. Keep generated junk out (`._*`, `.DS_Store`, `build/`).
- Commit messages: imperative summary (`Add …`, `Fix …`), as in the existing history.
- Run `dart format lib test`, `flutter analyze` and `flutter test` before opening a PR. CI enforces all three.
