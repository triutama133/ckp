-- =========================================================
-- DIAGNOSTIC: Check RLS untuk Transactions Table
-- =========================================================
-- Run this in Supabase SQL Editor untuk diagnose masalah
-- =========================================================

-- 1. CEK APAKAH RLS ENABLED
SELECT 
  tablename, 
  rowsecurity AS rls_enabled
FROM pg_tables
WHERE schemaname = 'public'
  AND tablename = 'transactions';

-- Expected: rls_enabled = true
-- ❌ Jika false: RLS belum diaktifkan

-- =========================================================
-- 2. CEK POLICIES YANG ADA
SELECT 
  schemaname,
  tablename,
  policyname,
  permissive,
  cmd,
  qual,
  with_check
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename = 'transactions'
ORDER BY policyname;

-- Expected: 3 policies (select, insert, update) dengan nama *_permissive
-- ❌ Jika kosong: Policies belum dibuat
-- ❌ Jika nama beda: Policy lama masih aktif

-- =========================================================
-- 3. CEK FUNCTION user_is_group_member
SELECT 
  routine_name,
  routine_type,
  data_type
FROM information_schema.routines
WHERE routine_schema = 'public'
  AND routine_name = 'user_is_group_member';

-- Expected: 1 row dengan routine_type = FUNCTION
-- ❌ Jika kosong: Function belum dibuat

-- =========================================================
-- 4. CEK USER SAAT INI
SELECT 
  auth.uid()::text AS current_user_id,
  auth.email() AS current_email;

-- Expected: Muncul UUID user yang sedang login

-- =========================================================
-- 5. CEK GROUP MEMBERSHIPS USER SAAT INI
SELECT 
  gm.id,
  gm.group_id,
  gm.user_id,
  gm.role,
  g.name AS group_name,
  CASE 
    WHEN gm.user_id = auth.uid()::text THEN '✅ YOU'
    ELSE '❌ OTHER USER'
  END AS membership_status
FROM group_members gm
JOIN groups g ON g.id = gm.group_id
WHERE gm.user_id = auth.uid()::text;

-- Expected: Muncul semua groups yang user sudah join
-- ❌ Jika kosong: User belum join ke group manapun
-- ❌ Jika group_id tidak muncul: User belum join ke group tertentu

-- =========================================================
-- 6. TEST FUNCTION user_is_group_member (ganti GROUP_ID)
-- ⚠️ GANTI 'YOUR_GROUP_ID_HERE' dengan group_id yang sebenarnya
SELECT 
  'YOUR_GROUP_ID_HERE' AS test_group_id,
  user_is_group_member('YOUR_GROUP_ID_HERE') AS is_member;

-- Expected: is_member = true jika user adalah member
-- ❌ Jika false: User bukan member atau function error

-- =========================================================
-- 7. SUMMARY - QUICK HEALTH CHECK
SELECT 
  'RLS Enabled' AS check_name,
  CASE 
    WHEN rowsecurity THEN '✅ OK'
    ELSE '❌ NOT ENABLED'
  END AS status
FROM pg_tables
WHERE schemaname = 'public' AND tablename = 'transactions'

UNION ALL

SELECT 
  'Policies Count' AS check_name,
  CASE 
    WHEN COUNT(*) >= 3 THEN '✅ OK (' || COUNT(*) || ' policies)'
    ELSE '❌ MISSING (' || COUNT(*) || ' policies)'
  END AS status
FROM pg_policies
WHERE schemaname = 'public' AND tablename = 'transactions'

UNION ALL

SELECT 
  'Helper Function' AS check_name,
  CASE 
    WHEN COUNT(*) > 0 THEN '✅ OK'
    ELSE '❌ NOT FOUND'
  END AS status
FROM information_schema.routines
WHERE routine_schema = 'public' AND routine_name = 'user_is_group_member'

UNION ALL

SELECT 
  'User Logged In' AS check_name,
  CASE 
    WHEN auth.uid() IS NOT NULL THEN '✅ OK (' || auth.email() || ')'
    ELSE '❌ NOT LOGGED IN'
  END AS status

UNION ALL

SELECT 
  'Group Memberships' AS check_name,
  CASE 
    WHEN COUNT(*) > 0 THEN '✅ OK (' || COUNT(*) || ' groups)'
    ELSE '❌ NO GROUPS'
  END AS status
FROM group_members
WHERE user_id = auth.uid()::text;

-- =========================================================
-- HASIL YANG DIHARAPKAN:
-- ✅ RLS Enabled: OK
-- ✅ Policies Count: OK (3 policies)
-- ✅ Helper Function: OK
-- ✅ User Logged In: OK (email@example.com)
-- ✅ Group Memberships: OK (1+ groups)
-- =========================================================
