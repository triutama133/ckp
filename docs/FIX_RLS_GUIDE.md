# FIX RLS Permissions - Quick Guide

## Problem
Error saat sync: `new row violates row-level security policy (USING expression) for table "messages"`

## Solution
Jalankan SQL script untuk melonggarkan RLS policy di Supabase.

---

## 🚀 Langkah Cepat

### 1. Buka Supabase SQL Editor
1. Login ke dashboard: https://supabase.com/dashboard
2. Pilih project Anda
3. Klik **"SQL Editor"** di sidebar kiri
4. Klik tombol **"New query"**

### 2. Jalankan Script

**PILIHAN A - Fix Messages Only (⭐ Tercepat)**
```sql
-- Copy-paste isi file: docs/FIX_MESSAGES_RLS_PERMISSIVE.sql
-- ✅ Paling aman, hanya fix table messages
-- ⏱️  Cepat, minimal changes
-- Lalu klik "Run" atau tekan Ctrl+Enter
```

**PILIHAN B - Fix Core Tables (⭐ Recommended)**
```sql
-- Copy-paste isi file: docs/FIX_CORE_TABLES_RLS.sql
-- ✅ Fix 5 tables utama: messages, transactions, accounts, goals, categories
-- ✅ Tested & verified column names
-- ⏱️  Balance antara coverage dan safety
-- Lalu klik "Run" atau tekan Ctrl+Enter
```

**PILIHAN C - Fix All Tables (Advanced)**
```sql
-- Copy-paste isi file: docs/FIX_ALL_RLS_PERMISSIVE.sql
-- ⚠️  Fix semua tables termasuk gold, groups, invites
-- ⚠️  Perlu validasi struktur table dulu
-- Lalu klik "Run" atau tekan Ctrl+Enter
```

### 3. Verify
Setelah run script, cek output query:
- ✅ **Messages only:** 3-4 policies dengan nama `messages_*_permissive`
- ✅ **Core tables:** 15 policies (3 per table × 5 tables)
- ✅ **All tables:** 20+ policies untuk semua tables

Query untuk verify:
```sql
SELECT tablename, policyname, cmd
FROM pg_policies 
WHERE policyname LIKE '%permissive%'
ORDER BY tablename, policyname;
```

### 4. Test
Restart app dan coba sync lagi. Error RLS seharusnya hilang.

---

## 📋 Files

| File | Description | Tables |
|------|-------------|--------|
| `FIX_MESSAGES_RLS_PERMISSIVE.sql` | Fix messages only | messages (1) |
| `FIX_CORE_TABLES_RLS.sql` | ⭐ Fix core tables | messages, transactions, accounts, goals, categories (5) |
| `FIX_ALL_RLS_PERMISSIVE.sql` | Fix all tables | All tables (10+) |

---

## 🔧 What Changed

### Before (Strict)
```sql
-- Only allows exact user_id match
CREATE POLICY messages_insert ON messages
  FOR INSERT WITH CHECK (user_id = auth.uid()::text);
```

### After (Permissive)
```sql
-- Allows: user_id match OR group member OR system messages
CREATE POLICY messages_insert_permissive ON messages
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
    OR (user_id IS NULL AND group_id IS NULL)
  );
```

---

## ⚠️ Troubleshooting

### Error: "column does not exist"
```
ERROR: 42703: column "inviter_id" does not exist
```
**Fix:** Struktur table Anda berbeda dengan script. Gunakan **PILIHAN A** (messages only) yang lebih aman, atau edit script sesuai struktur table Anda.

Cek struktur table dengan:
```sql
-- Di Supabase SQL Editor
SELECT column_name, data_type 
FROM information_schema.columns 
WHERE table_name = 'group_invites';
```

### Script Error?
- Pastikan Anda sudah login ke Supabase
- Pastikan project sudah dibuat
- Coba refresh browser

### Masih Error?
- Cek logs di app: `print('⚠️  RLS policy blocked...')`
- Cek Supabase logs: Dashboard → Logs → Postgres Logs
- Contact support jika masih stuck

### Want to Disable RLS Completely? (Not Recommended)
```sql
-- WARNING: This removes ALL security!
ALTER TABLE public.messages DISABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions DISABLE ROW LEVEL SECURITY;
-- ... (repeat for all tables)
```

---

## 📚 References

- [Supabase RLS Docs](https://supabase.com/docs/guides/auth/row-level-security)
- [PostgreSQL RLS Policies](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)

---

**Last Updated:** 2026-02-13
