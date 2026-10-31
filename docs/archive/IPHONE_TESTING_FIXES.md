# iPhone Testing - Issues & Fixes

## Issues Encountered

### 1. ❌ Supabase Error: Missing `group_id` column in `categories` table
**Error Message:**
```
PostgrestException(message: Could not find the 'group_id' column of 'categories' in the schema cache, code: PGRST204, details: Bad Request, hint: null)
```

**Root Cause:** The app's local SQLite database supports group-specific categories (with `groupId` column), but the Supabase remote schema in PostgreSQL still uses the old "conversations" model and doesn't have `group_id` column in the `categories` table.

**Fix Applied:**
- Created new migration file: `docs/supabase_migration_add_category_groupid.sql`
- Contains SQL to add `group_id` column to `categories` table with proper RLS policies

**What You Need To Do:**
1. Go to your Supabase SQL editor (https://app.supabase.com/project/YOUR_PROJECT/sql/new)
2. Copy and paste the contents of `docs/supabase_migration_add_category_groupid.sql`
3. Execute the migrations
4. After applying the Supabase migration, UPDATE the sync_service.dart `_hasGroupId()` method to include 'categories' in the list

---

### 2. ❌ SQLite Error: Missing `scope` and `groupId` columns in `gold_types` table
**Error Message:**
```
DatabaseException(Error Domain=SqfliteDarianDatabase Code=1 "no such column: groupId" ...)
```

**Root Cause:** The local SQLite `gold_types` table was missing `scope` and `groupId` columns that are needed to support group-based gold savings.

**Fixes Applied:**
✅ Updated SQLite schema version from 21 to 22
✅ Updated `gold_types` table schema definition to include `scope TEXT DEFAULT 'personal'` and `groupId TEXT`
✅ Added migration v22 that adds these columns to existing databases
✅ Updated table creation statement in `v14` migration

**What You Need To Do:**
- Just rebuild and run the app - the database migration will run automatically

---

### 3. ❌ Dashboard Issue: "Bank" category appearing in expense breakdown
**Problem:** Category named "Bank" (likely from a transfer transaction) is appearing in the "Kategori Pengeluaran" (Expense Categories) breakdown on the dashboard, but it should not be counted as an expense.

**Root Cause:** While we already filtered out transactions with type='transfer_in'/'transfer_out', some transfer-related categories created by the app (like "Transfer dari ...", "Bank", "Setoran", etc.) were still being included in the expense category breakdown.

**Fix Applied:**
✅ Enhanced the `topExpenseQuery` SQL to exclude system-generated transfer categories:
```sql
AND category NOT LIKE '%Transfer%'
AND category NOT IN ('Bank', 'Setoran', 'Setoran Bank', 'Transfer dari Emas', 'Transfer dari Investasi', 'Transfer dari Tabungan')
```

**What You Need To Do:**
- Just rebuild and run the app

---

## Also Implemented Earlier (Session Context)

### ✅ Issue 1: Gold Savings Screen Stuck Loading
- **Status:** Fixed in previous session
- **Root Cause:** Malformed async pattern in useEffect
- **Fix:** Proper async/await handling with error states

### ✅ Issue 2: Accounts Scope UI Not Visible 
- **Status:** Fixed in current session  
- **Fix:** Moved "Kategori Akun" (Personal/Grup selection) to prominent blue highlighted box at top of dialog
- **Visual Changes:** Added emoji icons (👤 Personal, 👥 Grup) for better clarity

### ✅ Issue 3 & 4: Generate Categories & Transfer Categorization
- **Status:** Fixed in current session
- **Fix 1:** Added generate categories button (auto_awesome icon) to categories_screen AppBar
- **Fix 2:** Added transfer filter to dashboard category breakdown

---

## Implementation Summary

| Issue | Status | Type | Files Changed |
|-------|--------|------|----------------|
| Gold types schema | ✅ Fixed | Database | `lib/services/db_service.dart` |
| Categories group_id | ✅ Pending Supabase Update | Migration | `docs/supabase_migration_add_category_groupid.sql` (NEW) |
| Bank in expenses | ✅ Fixed | Query | `lib/services/db_service.dart` |
| Accounts scope UI | ✅ Fixed | UI/UX | `lib/screens/accounts_screen.dart` |
| Dashboard transfers | ✅ Fixed | Query | `lib/services/db_service.dart` |
| Categories generate | ✅ Fixed | UI Feature | `lib/screens/categories_screen.dart` |

---

## Next Steps

1. **If you haven't updated Supabase schema yet:**
   - Apply the migration from `docs/supabase_migration_add_category_groupid.sql`
   - This will fix the "Could not find 'group_id'" error

2. **Rebuild and test on iPhone:**
   ```bash
   flutter clean
   flutter pub get
   flutter run -d 00008030-000A61221E69802E
   ```

3. **After Supabase update, update sync_service.dart:**
   - In `_hasGroupId()` method, add 'categories' to the list:
   ```dart
   bool _hasGroupId(String table) {
     return [
       'accounts',
       'goals', 
       'transactions',
       'messages',
       'group_members',
       'groups',
       'categories',  // <-- ADD THIS
     ].contains(table);
   }
   ```

---

## Testing Checklist

After deployment to iPhone:

- [ ] Gold Savings screen loads without hanging
- [ ] Accounts dialog shows Personal/Grup selection prominently at top
- [ ] Dashboard "Kategori Pengeluaran" does NOT include "Bank" or "Transfer dari ..." categories
- [ ] Categories Management has orange "Generate" button (auto_awesome icon) when group is selected
- [ ] Clicking generate creates personal categories for the selected group
- [ ] All features sync properly between local SQLite and Supabase

---

## Database Compatibility

- **SQLite Version:** 22 (updated from 21)
- **Supabase Migration:** Pending (see `supabase_migration_add_category_groupid.sql`)
- **Breaking Changes:** None - all migrations are backwards compatible with ALTER TABLE ADD COLUMN

