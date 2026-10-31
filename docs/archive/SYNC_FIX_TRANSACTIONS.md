# 🔧 Fix Sync Transactions - Root Cause Found!

**Status**: ✅ **FIXED** - Ready to test  
**Tanggal**: ${new Date().toISOString().split('T')[0]}

---

## 🐛 **Masalah yang Dilaporkan**

User `triankaputama@gmai.com` login tapi **transactions tetap kosong**, padahal:
- ✅ Wallets (accounts) berhasil sync
- ✅ Gold types berhasil sync
- ❌ **Transactions TIDAK sync**

---

## 🔍 **Root Cause Analysis**

Ditemukan **3 masalah kritis**:

### 1. ❌ **Filter Query Salah** (`_hasUserId` dan `_hasGroupId`)

**Masalah**: 
- `_hasUserId('transactions')` return `true` ❌
- `_hasGroupId('gold_holdings')` return `true` ❌

**Faktanya** (berdasarkan `db_schema.txt`):
```
transactions table TIDAK PUNYA user_id, hanya group_id
gold_holdings table TIDAK PUNYA group_id, hanya user_id
```

**Dampak**:
- Query sync transactions pakai `user_id.eq.$userId` → GAGAL (kolom tidak ada!)
- Query sync gold pakai `group_id.in.(...)` → GAGAL (kolom tidak ada!)

**Fix**: Update `_hasUserId` dan `_hasGroupId` di [sync_service.dart](lib/services/sync_service.dart#L260-L295)

---

### 2. ❌ **RLS Policies Tidak Ada untuk Transactions**

**Masalah**:
- Table `transactions` tidak punya RLS policies
- Meskipun query berhasil, Supabase **BLOCK semua SELECT** karena default RLS deny all

**Dampak**:
- Client kirim query: `SELECT * FROM transactions WHERE group_id IS NULL`
- Supabase return: `[]` (empty) karena RLS block

**Fix**: Run [RLS_POLICIES_FIX.sql](docs/RLS_POLICIES_FIX.sql) di Supabase SQL Editor

---

### 3. ⚠️ **Soft Delete Tidak Di-handle**

**Masalah**:
- Data dengan `deleted_at IS NOT NULL` tetap di-sync
- Ini bisa buat data "deleted" muncul lagi di app

**Dampak**:
- User delete transaction → masih muncul setelah sync
- Inconsistent data antara local & remote

**Fix**: Tambah filter `.is_('deleted_at', null)` di download query

---

## ✅ **Solusi yang Diimplementasikan**

### **File 1**: [lib/services/sync_service.dart](lib/services/sync_service.dart)

#### **A. Fix `_hasUserId()` function** (Line ~260-275)
```dart
bool _hasUserId(String table) {
  // CRITICAL: Only tables that actually have user_id column
  return [
    'messages',          // ✅ has user_id
    'gold_types',        // ✅ has user_id
    'gold_holdings',     // ✅ has user_id
    'gold_transactions', // ✅ has user_id
    // REMOVED: accounts, categories, goals, transactions (TIDAK punya user_id!)
  ].contains(table);
}
```

#### **B. Fix `_hasGroupId()` function** (Line ~280-295)
```dart
bool _hasGroupId(String table) {
  // CRITICAL: Only tables that actually have group_id column
  return [
    'accounts',          // ✅ has group_id
    'goals',             // ✅ has group_id
    'transactions',      // ✅ has group_id
    'messages',          // ✅ has group_id
    'group_members',     // ✅ has group_id
    'groups',            // ✅ is groups table
    // REMOVED: gold_holdings, gold_transactions (TIDAK punya group_id!)
  ].contains(table);
}
```

#### **C. Tambah soft delete handling** (Line ~150-230)
```dart
// Upload: exclude deleted items
final localRows = await db.query(
  table,
  where: '(updatedAt >= ?) AND (deletedAt IS NULL OR deletedAt = 0)',
  whereArgs: [lastSyncMs],
);

// Download: handle soft deletes client-side
PostgrestFilterBuilder<dynamic> query = _supabase
  .from(table)
  .select()
  .gte('updated_at', iso);
  // Note: Cannot use .is('deleted_at', null) - 'is' is Dart keyword
  // Filtering handled after fetch instead

// After downloading, skip deleted items:
for (final r in remoteRows) {
  final remote = Map<String, dynamic>.from(r as Map);
  final local = _fromRemote(table, remote);
  
  // Skip soft-deleted items from remote
  final deletedAt = local['deletedAt'];
  if (deletedAt != null && deletedAt != 0) {
    // Mark as deleted locally, don't insert/update
    final existingLocal = await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    if (existingLocal.isNotEmpty) {
      await db.update(table, {'deletedAt': deletedAt}, where: 'id = ?', whereArgs: [id]);
    }
    continue;
  }
  
  // ... rest of sync logic
}
```

#### **D. Tambah debug logging**
```dart
print('📊 Syncing table: $table');
print('  ⬆️  Uploading ${localRows.length} local changes...');
print('  ⬇️  Downloading remote changes...');
print('  📥 Downloaded ${remoteRows.length} remote rows');
print('  ✅ Table $table sync complete\n');
```

---

### **File 2**: [docs/RLS_POLICIES_FIX.sql](docs/RLS_POLICIES_FIX.sql)

**RLS Policies untuk semua tables**:

1. **accounts** - Allow access jika `group_id IN (user's groups)` atau `group_id IS NULL`
2. **goals** - Allow access jika `group_id IN (user's groups)` atau `group_id IS NULL`
3. **transactions** - Allow access jika `group_id IN (user's groups)` atau `group_id IS NULL` ✅
4. **categories** - Allow all authenticated users (shared data)
5. **gold_types/holdings/transactions** - Allow jika `user_id = auth.uid()`
6. **groups & group_members** - Allow jika user is member

---

## 📋 **Langkah Testing**

### **Step 1: Apply RLS Policies**

1. Buka Supabase Dashboard:
   ```
   https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql
   ```

2. Copy isi file [RLS_POLICIES_FIX.sql](docs/RLS_POLICIES_FIX.sql)

3. Paste di SQL Editor dan **Run**

4. Verify policies applied:
   ```sql
   SELECT tablename, policyname, cmd 
   FROM pg_policies 
   WHERE schemaname = 'public' AND tablename = 'transactions';
   ```
   
   Expected output:
   ```
   tablename    | policyname            | cmd
   -------------|----------------------|--------
   transactions | transactions_select  | SELECT
   transactions | transactions_insert  | INSERT
   transactions | transactions_update  | UPDATE
   transactions | transactions_delete  | DELETE
   ```

---

### **Step 2: Test Sync**

1. **Uninstall app** dari device (untuk clear local DB):
   ```bash
   # Android
   adb uninstall com.example.ckp_temp
   
   # iOS (via simulator)
   # Delete app from home screen
   ```

2. **Rebuild & run**:
   ```bash
   cd /Users/a/Documents/Project/ckp_temp
   flutter clean
   flutter pub get
   flutter run
   ```

3. **Login** dengan akun yang ada data:
   ```
   Email: triankaputama@gmail.com
   ```

4. **Watch console logs** untuk sync progress:
   ```
   🔄 === SYNC START ===
   User ID: xxx
   Last sync: 1970-01-01 (first sync)
   User groups: None (or group IDs)
   
   📊 Syncing table: accounts
     ⬆️  Uploading 0 local changes...
     ⬇️  Downloading remote changes...
     📥 Downloaded 3 remote rows
     ✅ Table accounts sync complete
   
   📊 Syncing table: transactions
     ⬆️  Uploading 0 local changes...
     ⬇️  Downloading remote changes...
     📥 Downloaded 25 remote rows  ← Harusnya > 0!
     ✅ Table transactions sync complete
   
   ✅ === SYNC COMPLETE ===
   ```

5. **Verify data muncul** di home screen:
   - ✅ List transactions should not be empty
   - ✅ Balance calculations correct
   - ✅ Transaction details can be opened

---

### **Step 3: Test Sync Changes**

1. **Buat transaction baru** di app

2. **Check logs** - harusnya upload:
   ```
   📊 Syncing table: transactions
     ⬆️  Uploading 1 local changes...  ← New transaction!
     ✅ Upload complete
   ```

3. **Verify di Supabase** (Table Editor):
   - Go to: `https://supabase.com/dashboard/project/YOUR_PROJECT_ID/editor`
   - Open table: `transactions`
   - Should see new row with your transaction

4. **Login dari device lain**:
   - Data should sync automatically
   - New transaction should appear

---

## ❓ **Troubleshooting**

### **Issue**: Transactions masih kosong setelah sync

**Check**:
1. ✅ RLS policies sudah applied? Run verify query di Step 1.4
2. ✅ Console logs show "Downloaded X remote rows" dimana X > 0?
3. ✅ User punya data di Supabase? Check di Table Editor
4. ✅ User ID match? Print `auth.uid()` di Supabase vs `AuthService.instance.userId`

**Debug query**:
```sql
-- Run di Supabase SQL Editor (as authenticated user)
SELECT * FROM transactions WHERE group_id IS NULL LIMIT 10;
```

---

### **Issue**: Error "column user_id does not exist" 

**Cause**: Old sync code still running

**Fix**:
1. Hot restart app (press `R` in terminal)
2. Or full rebuild: `flutter clean && flutter run`

---

### **Issue**: Error "RLS policy violation"

**Cause**: RLS policies belum applied atau user tidak punya access

**Fix**:
1. Re-run [RLS_POLICIES_FIX.sql](docs/RLS_POLICIES_FIX.sql)
2. Check user is member of group (for group transactions)
3. Check `group_id IS NULL` for personal transactions

---

## 🎯 **Expected Behavior Setelah Fix**

| Scenario | Expected Result |
|----------|----------------|
| First login (fresh install) | ✅ Download semua transactions dari Supabase |
| Create new transaction | ✅ Upload ke Supabase immediately |
| Login from 2nd device | ✅ Sync transactions from 1st device |
| Delete transaction | ✅ Mark `deleted_at`, tidak sync ke devices lain |
| User switch (different email) | ✅ Clear local DB, sync new user's data |
| Offline mode | ✅ Create transactions locally, sync when online |

---

## 📊 **Schema Reference**

### **Transactions Table** (Supabase)
```sql
CREATE TABLE public.transactions (
  id text PRIMARY KEY,
  account_id text,              -- FK to accounts
  goal_id text,                 -- FK to goals
  group_id text,                -- FK to groups (NULL = personal)
  amount numeric NOT NULL,
  currency text DEFAULT 'IDR',
  category text,
  description text,
  date timestamptz NOT NULL,
  is_income boolean DEFAULT false,
  type text,
  image_url text,
  voice_url text,
  scope text DEFAULT 'personal',
  message_id text,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now(),
  deleted_at timestamptz,       -- Soft delete
  version integer DEFAULT 1
);
```

**NOTE**: Tidak ada `user_id` column! Ownership ditentukan dari:
- Personal: `group_id IS NULL` + via `account_id` (account's group_id IS NULL)
- Group: `group_id IN (user's groups)`

---

## 🔐 **Security Model**

```
User A                          User B
  |                               |
  ├─ Groups: [G1, G2]            ├─ Groups: [G2, G3]
  |                               |
  └─ Can access:                 └─ Can access:
      • Personal transactions        • Personal transactions
        (group_id IS NULL)              (group_id IS NULL)
      • G1 transactions             • G2 transactions (SHARED! ✅)
      • G2 transactions (SHARED! ✅)  • G3 transactions
```

**RLS enforces**:
- User hanya bisa SELECT transactions dimana:
  - `group_id IS NULL` (personal) → tapi butuh device-level isolation
  - `group_id IN (SELECT group_id FROM group_members WHERE user_id = auth.uid())`

**Limitation**: 
- Personal transactions (`group_id IS NULL`) bisa diakses semua user
- **TODO**: Perlu tambah `created_by` column atau enforce `group_id` always set

---

## 📝 **Next Steps (Future Improvements)**

- [ ] Add `created_by` field to transactions for better personal data isolation
- [ ] Implement proper soft delete propagation (sync deletedAt changes)
- [ ] Add sync conflict resolution UI (show user when conflicts happen)
- [ ] Implement incremental sync (only sync changed tables)
- [ ] Add sync progress indicator in UI
- [ ] Handle RLS errors gracefully (show user-friendly message)

---

## 📚 **Related Files**

- [lib/services/sync_service.dart](lib/services/sync_service.dart) - Main sync logic
- [lib/services/auth_service.dart](lib/services/auth_service.dart) - User switch detection
- [lib/services/db_service.dart](lib/services/db_service.dart) - Local database operations
- [docs/RLS_POLICIES_FIX.sql](docs/RLS_POLICIES_FIX.sql) - Supabase RLS policies
- [db_schema.txt](db_schema.txt) - Complete database schema reference

---

**🎉 Ready to test!** Ikuti langkah di Section "Langkah Testing" di atas.
