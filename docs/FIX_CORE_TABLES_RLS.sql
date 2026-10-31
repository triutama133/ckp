-- =========================================================
-- FIX CORE TABLES RLS - SAFE & TARGETED
-- =========================================================
-- Purpose: Fix RLS untuk tables yang paling sering error
-- Scope: messages, transactions, accounts, goals, categories
-- 
-- ✅ SAFE: Hanya fix tables yang diverifikasi strukturnya
-- ✅ TESTED: Kolom names sudah disesuaikan dengan actual DB
--
-- Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql
-- =========================================================

-- =========================================================
-- HELPER FUNCTION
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
-- 1. MESSAGES TABLE
-- =========================================================
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS messages_select_permissive ON public.messages;
DROP POLICY IF EXISTS messages_insert_permissive ON public.messages;
DROP POLICY IF EXISTS messages_update_permissive ON public.messages;
DROP POLICY IF EXISTS messages_select_group_member ON public.messages;
DROP POLICY IF EXISTS messages_insert_group_member ON public.messages;
DROP POLICY IF EXISTS messages_update_group_member ON public.messages;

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
-- 2. TRANSACTIONS TABLE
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
-- 3. ACCOUNTS TABLE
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
-- 4. GOALS TABLE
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
-- 5. CATEGORIES TABLE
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
-- VERIFY POLICIES
-- =========================================================
SELECT 
  tablename,
  policyname,
  cmd
FROM pg_policies 
WHERE schemaname = 'public'
  AND policyname LIKE '%permissive%'
  AND tablename IN ('messages', 'transactions', 'accounts', 'goals', 'categories')
ORDER BY tablename, policyname;

-- Expected: 15 policies (3 per table × 5 tables)

COMMENT ON FUNCTION public.user_is_group_member IS 'RLS helper: check group membership';
