-- =========================================================
-- FIX ALL TABLES RLS - COMPREHENSIVE & PERMISSIVE
-- =========================================================
-- Purpose: Longgarkan semua RLS policies agar sync lancar
-- Problem: RLS terlalu ketat, blocking sync operations
-- Solution: Buat policies yang permissive tapi tetap aman
--
-- ⚠️  WARNING: Script ini assumes struktur table tertentu!
-- Jika ada error "column does not exist", cek struktur table Anda
-- dengan query: \d table_name atau SELECT * FROM table_name LIMIT 1;
--
-- Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql
-- =========================================================

-- =========================================================
-- HELPER FUNCTION: Check if user is group member
-- =========================================================
CREATE OR REPLACE FUNCTION public.user_is_group_member(check_group_id text)
RETURNS boolean AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.group_members
    WHERE group_id = check_group_id
    AND user_id = auth.uid()::text
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- =========================================================
-- 1. MESSAGES TABLE - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS messages_select_permissive ON public.messages;
DROP POLICY IF EXISTS messages_insert_permissive ON public.messages;
DROP POLICY IF EXISTS messages_update_permissive ON public.messages;

CREATE POLICY messages_select_permissive ON public.messages
  FOR SELECT USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
    OR (user_id IS NULL AND group_id IS NULL)
  );

CREATE POLICY messages_insert_permissive ON public.messages
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
    OR (user_id IS NULL AND group_id IS NULL)
  );

CREATE POLICY messages_update_permissive ON public.messages
  FOR UPDATE USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- 2. TRANSACTIONS TABLE - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS transactions_select_permissive ON public.transactions;
DROP POLICY IF EXISTS transactions_insert_permissive ON public.transactions;
DROP POLICY IF EXISTS transactions_update_permissive ON public.transactions;

CREATE POLICY transactions_select_permissive ON public.transactions
  FOR SELECT USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY transactions_insert_permissive ON public.transactions
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
    OR (user_id IS NULL AND group_id IS NULL)
  );

CREATE POLICY transactions_update_permissive ON public.transactions
  FOR UPDATE USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- 3. ACCOUNTS TABLE - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS accounts_select_permissive ON public.accounts;
DROP POLICY IF EXISTS accounts_insert_permissive ON public.accounts;
DROP POLICY IF EXISTS accounts_update_permissive ON public.accounts;

CREATE POLICY accounts_select_permissive ON public.accounts
  FOR SELECT USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY accounts_insert_permissive ON public.accounts
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY accounts_update_permissive ON public.accounts
  FOR UPDATE USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- 4. GOALS TABLE - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.goals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS goals_select_permissive ON public.goals;
DROP POLICY IF EXISTS goals_insert_permissive ON public.goals;
DROP POLICY IF EXISTS goals_update_permissive ON public.goals;

CREATE POLICY goals_select_permissive ON public.goals
  FOR SELECT USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY goals_insert_permissive ON public.goals
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY goals_update_permissive ON public.goals
  FOR UPDATE USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- 5. CATEGORIES TABLE - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS categories_select_permissive ON public.categories;
DROP POLICY IF EXISTS categories_insert_permissive ON public.categories;
DROP POLICY IF EXISTS categories_update_permissive ON public.categories;

CREATE POLICY categories_select_permissive ON public.categories
  FOR SELECT USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY categories_insert_permissive ON public.categories
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
    OR (user_id IS NULL AND group_id IS NULL)
  );

CREATE POLICY categories_update_permissive ON public.categories
  FOR UPDATE USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- 6. GOLD TABLES - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.gold_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_holdings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS gold_types_all_permissive ON public.gold_types;
DROP POLICY IF EXISTS gold_holdings_all_permissive ON public.gold_holdings;
DROP POLICY IF EXISTS gold_transactions_all_permissive ON public.gold_transactions;

CREATE POLICY gold_types_all_permissive ON public.gold_types
  FOR ALL USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY gold_holdings_all_permissive ON public.gold_holdings
  FOR ALL USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY gold_transactions_all_permissive ON public.gold_transactions
  FOR ALL USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- 7. GROUPS & MEMBERS - PERMISSIVE RLS
-- =========================================================
ALTER TABLE public.groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_invites ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS groups_all_permissive ON public.groups;
DROP POLICY IF EXISTS group_members_all_permissive ON public.group_members;
DROP POLICY IF EXISTS group_invites_all_permissive ON public.group_invites;

CREATE POLICY groups_all_permissive ON public.groups
  FOR ALL USING (
    created_by = auth.uid()::text
    OR user_is_group_member(id)
  );

CREATE POLICY group_members_all_permissive ON public.group_members
  FOR ALL USING (
    user_id = auth.uid()::text
    OR user_is_group_member(group_id)
  );

CREATE POLICY group_invites_all_permissive ON public.group_invites
  FOR ALL USING (
    created_by = auth.uid()::text
    OR user_is_group_member(group_id)
  );

-- =========================================================
-- VERIFY ALL POLICIES
-- =========================================================
SELECT 
  tablename,
  policyname,
  cmd,
  permissive
FROM pg_policies 
WHERE schemaname = 'public'
  AND policyname LIKE '%permissive%'
ORDER BY tablename, policyname;

-- =========================================================
-- GRANT PUBLIC ACCESS (OPTIONAL - VERY PERMISSIVE!)
-- =========================================================
-- Uncomment if you want to bypass RLS completely for testing:
-- ALTER TABLE public.messages DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.transactions DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.accounts DISABLE ROW LEVEL SECURITY;
-- ALTER TABLE public.goals DISABLE ROW LEVEL SECURITY;

COMMENT ON FUNCTION public.user_is_group_member IS 'Helper function to check group membership for RLS';
