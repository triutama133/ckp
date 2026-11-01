# Design System

CKP uses **Material Design 3** with a custom seed palette. Tokens live in [lib/core/design_system.dart](lib/core/design_system.dart) and the theme in [lib/core/theme/app_theme.dart](lib/core/theme/app_theme.dart). The app follows the system light/dark mode (`ThemeMode.system`).

## 1. Color

### Theme (generated)
`ColorScheme.fromSeed` with:

| Role | Seed | Meaning |
|---|---|---|
| Primary | `#2E7D32` | "Growth Green" |
| Secondary | `#0061A8` | "Trust Blue" |

Always read colors from `Theme.of(context).colorScheme` (`primary`, `surface`, `surfaceContainerHighest`, `onSurfaceVariant`, `error`, `outlineVariant`, …) so dark mode works.

### Semantic finance colors (`FinanceColors`, stored as `int`, wrap with `Color(...)`)

| Token | Hex | Use |
|---|---|---|
| `incomeColor` / `successColor` | `#4CAF50` | Income, positive deltas |
| `expenseColor` / `dangerColor` | `#E53935` | Expense, negative deltas, destructive |
| `savingColor` / `infoColor` | `#2196F3` | Savings, info |
| `investmentColor` / `warningColor` | `#FF9800` | Investment, warnings |

`FinanceColors.chartColors` is the categorical order for charts (purple, blue, green, orange, red, purple, cyan, yellow).

Accounts and goals also store a user-chosen hex string (`color`, e.g. `#4CAF50`) and an emoji `icon` (e.g. `💵`). Render those as data, not as theme colors.

> Gap: some screens still contain hard-coded `Color(0x…)` literals. The Manual entry screen has been migrated to `colorScheme` roles (use it as the reference). Replace the rest with `colorScheme` or `FinanceColors` when you touch a screen.
>
> Mapping used: near-black text → `onSurface`, gray secondary text → `onSurfaceVariant`, hint → `outline`, light borders → `outlineVariant`, light fills → `surfaceContainerLow`/`Highest`, "black" primary button → `inverseSurface`/`onInverseSurface`. For accent colors tuned for light backgrounds, lift them on dark (`Color.lerp(c, Colors.white, 0.4)`; see `_accentFor` in `manual_transaction_screen.dart`).

## 2. Typography

Full MD3 type scale in `AppTheme._buildTextTheme` (system font, no custom font assets):

| Style | Size / Weight | Typical use |
|---|---|---|
| `displayLarge…Small` | 57 / 45 / 36, w400 | Hero balance numbers |
| `headlineLarge…Small` | 32 / 28 / 24, w400 | Section totals |
| `titleLarge` | 22, w500 | AppBar titles |
| `titleMedium` / `titleSmall` | 16 / 14, w500 | Card titles, list headers |
| `bodyLarge` / `bodyMedium` | 16 / 14, w400 | Body copy |
| `bodySmall` | 12, `onSurfaceVariant` | Secondary metadata |
| `labelLarge…Small` | 14 / 12 / 11, w500 | Buttons, chips, nav labels |

Use `Theme.of(context).textTheme.xxx` and `copyWith` for tweaks instead of raw `TextStyle(fontSize: …)`.

## 3. Spacing (`AppSpacing`)

4-pt based scale: `xxs 2 · xs 4 · sm 8 · md 16 · lg 24 · xl 32 · xxl 48 · xxxl 64`.
Default screen padding and card margin: `md` (16). Gaps between related items: `sm` (8). Between sections: `lg` (24).

## 4. Shape (`AppBorderRadius`)

`xs 4 · sm 8 · md 12 · lg 16 · xl 20 · xxl 28 · full 9999`

| Component | Radius |
|---|---|
| Buttons (elevated, filled, text, outlined) | `full` (pill) |
| Cards, text fields | `md` 12 |
| FAB | `lg` 16 |
| Dialogs, bottom sheets (top corners) | `xxl` 28 |
| Chips, list tiles, snackbars | `sm` 8 |

## 5. Elevation (`AppElevation`)

`level0 0 · level1 1 · level2 3 · level3 6 · level4 8 · level5 12`.
Cards and buttons use `level1`. AppBar scrolled-under uses `level2`. FAB and dialogs use `level3`.

## 6. Icons & motion

- `AppIconSize`: `xs 16 · sm 20 · md 24 · lg 32 · xl 48 · xxl 64`. Material Icons with outlined for unselected and filled for selected nav states.
- `AppDuration`: `instant 0 · fast 100 · normal 200 · medium 300 · slow 500` ms. The `animations` and `shimmer` packages are available for transitions and loading skeletons.

## 7. Component defaults (from the theme)

- **AppBar**: left-aligned title, flat (`elevation 0`), `surface` background.
- **Inputs**: filled with `surfaceContainerHighest`, no border at rest, 2 px `primary` border on focus, `error` border on error.
- **Buttons**: `FilledButton` is the primary action. Use `OutlinedButton` / `TextButton` for secondary actions. 16×24 padding.
- **NavigationBar**: height 80, 4 destinations (Dashboard, Chat, Manual, Lainnya).
- **SnackBar**: floating.
- **Charts**: `fl_chart`, colored with `FinanceColors`.
- **Onboarding hints**: `showcaseview` plus `widgets/feature_hint.dart` / `hint_widgets.dart`.

Light and dark themes are built by one function (`AppTheme._buildTheme(brightness)`), so every component style exists in both. Change component styling there once.

## 7b. Shared building blocks (`lib/widgets/ui.dart`)

Build screens from these instead of hand-made white cards, shadows and greys:

| Widget | Use |
|---|---|
| `AppCard` | Flat tonal card (`surfaceContainerLow`, 16 px radius); optional `onTap` / `onLongPress` |
| `SectionHeader` | Section title with optional trailing action ("Lihat semua") |
| `MoneyText` | Rupiah with tabular figures; `signed: true` prefixes `+` |
| `IconBadge` | Tinted rounded icon for list rows and stat tiles |
| `StatTile` | Icon, label and amount tile |
| `FilterPill` | Scope/period filter (icon, label, chevron). Open a bottom sheet on tap, never a dropdown |
| `EmptyState` | Icon, title, message and an optional action button |
| `Skeleton` | Shimmer placeholder. Use instead of a spinner for first loads |
| `colorFromHex(hex, fallback)` | Safe `#RRGGBB` parsing for account/goal colors |

Money colors come from `context.finance` (`lib/core/theme/finance_palette.dart`): `income`, `expense`, `saving`, `investment`, `transfer`, `gold`, plus `forType(type)`. They switch automatically in dark mode.

Patterns used across screens:
- **Hero cards** use `primary` in light mode and `primaryContainer` in dark mode so they don't glare.
- **Lists** are `AppCard` rows (icon badge, title, subtitle, amount). Swipe to delete on history rows, long-press for options elsewhere. Always confirm destructive actions.
- **Loading** is a skeleton that mirrors the layout. **Empty** is an `EmptyState` with a next step.
- **Forms** use the theme's tonal fields. Don't override `border:` or `fillColor:` per field.

## 8. Content conventions

- UI copy in **Indonesian**, sentence case, short (`'Kembali ke Home'`, `'Lainnya'`).
- Currency: `Rp 1.250.000` via `formatRupiah()` / `formatNumber()` in `lib/core/formatters.dart`. No decimals for IDR.
- Gold quantities in grams, price per gram in IDR.
- Dates use `intl` with the device locale, falling back to `id_ID`.
- Emoji are used as account/goal icons and in system chat messages.

## 9. Accessibility checklist

- Use `colorScheme` pairs (`onX` on `X`) to keep contrast in both themes.
- Don't convey income/expense by color alone. Pair it with a sign (`+`/`−`) or an icon.
- Tap targets ≥ 48 dp. Use `IconButton` and `ListTile` defaults.
- Add a `tooltip` to icon-only buttons.
