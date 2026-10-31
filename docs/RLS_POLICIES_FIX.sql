-- =========================================================
-- FIX RLS POLICIES FOR TRANSACTIONS & RELATED TABLES
-- =========================================================
-- Problem: transactions, accounts, goals tidak punya user_id
-- Solution: Access ditentukan dari group_id membership

-- Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql


-- =========================================================
-- 1. ACCOUNTS TABLE RLS
-- =========================================================
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS accounts_select ON public.accounts;
CREATE POLICY accounts_select ON public.accounts
  FOR SELECT USING (
    -- Personal accounts: owned by user
    user_id = auth.uid()::text OR
    -- Group accounts: user is member
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS accounts_insert ON public.accounts;
CREATE POLICY accounts_insert ON public.accounts
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS accounts_update ON public.accounts;
CREATE POLICY accounts_update ON public.accounts
  FOR UPDATE USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );


-- =========================================================
-- 2. GOALS TABLE RLS
-- =========================================================
ALTER TABLE public.goals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS goals_select ON public.goals;
CREATE POLICY goals_select ON public.goals
  FOR SELECT USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS goals_insert ON public.goals;
CREATE POLICY goals_insert ON public.goals
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS goals_update ON public.goals;
CREATE POLICY goals_update ON public.goals
  FOR UPDATE USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );


-- =========================================================
-- 3. TRANSACTIONS TABLE RLS (CRITICAL!)
-- =========================================================
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS transactions_select ON public.transactions;
CREATE POLICY transactions_select ON public.transactions
  FOR SELECT USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS transactions_insert ON public.transactions;
CREATE POLICY transactions_insert ON public.transactions
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS transactions_update ON public.transactions;
CREATE POLICY transactions_update ON public.transactions
  FOR UPDATE USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

DROP POLICY IF EXISTS transactions_delete ON public.transactions;
CREATE POLICY transactions_delete ON public.transactions
  FOR DELETE USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );


-- =========================================================
-- 4. CATEGORIES TABLE RLS (USER-SPECIFIC)
-- =========================================================
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS categories_select ON public.categories;
-- Users can only see their own categories
CREATE POLICY categories_select ON public.categories
  FOR SELECT USING (user_id = auth.uid()::text);

DROP POLICY IF EXISTS categories_insert ON public.categories;
-- Users can create categories (will be auto-assigned user_id)
CREATE POLICY categories_insert ON public.categories
  FOR INSERT WITH CHECK (user_id = auth.uid()::text);

DROP POLICY IF EXISTS categories_update ON public.categories;
-- Users can only update their own categories
CREATE POLICY categories_update ON public.categories
  FOR UPDATE USING (user_id = auth.uid()::text);

DROP POLICY IF EXISTS categories_delete ON public.categories;
-- Users can only delete their own categories
CREATE POLICY categories_delete ON public.categories
  FOR DELETE USING (user_id = auth.uid()::text);


-- =========================================================
-- 5. GROUPS & MEMBERS RLS (Already working)
-- =========================================================
ALTER TABLE public.groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.group_members ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS groups_select ON public.groups;
CREATE POLICY groups_select ON public.groups
  FOR SELECT USING (
    created_by = auth.uid()::text OR
    id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text
    )
  );

DROP POLICY IF EXISTS group_members_select ON public.group_members;
CREATE POLICY group_members_select ON public.group_members
  FOR SELECT USING (
    -- Users can see their own memberships
    -- No circular dependency - just check if this row belongs to user
    user_id = auth.uid()::text
  );

DROP POLICY IF EXISTS group_members_insert ON public.group_members;
CREATE POLICY group_members_insert ON public.group_members
  FOR INSERT WITH CHECK (
    -- Members can be added by group creators
    group_id IN (
      SELECT id FROM public.groups WHERE created_by = auth.uid()::text
    )
  );

DROP POLICY IF EXISTS group_members_update ON public.group_members;
CREATE POLICY group_members_update ON public.group_members
  FOR UPDATE USING (
    -- Group creators can update member status/roles
    group_id IN (
      SELECT id FROM public.groups WHERE created_by = auth.uid()::text
    )
  );


-- =========================================================
-- 6. GOLD TABLES RLS (User + Group)
-- =========================================================
ALTER TABLE public.gold_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_holdings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gold_transactions ENABLE ROW LEVEL SECURITY;

-- Gold types: user-specific
DROP POLICY IF EXISTS gold_types_all ON public.gold_types;
CREATE POLICY gold_types_all ON public.gold_types
  FOR ALL USING (user_id = auth.uid()::text);

-- Gold holdings: user + group
DROP POLICY IF EXISTS gold_holdings_all ON public.gold_holdings;
CREATE POLICY gold_holdings_all ON public.gold_holdings
  FOR ALL USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );

-- Gold transactions: user + group
DROP POLICY IF EXISTS gold_transactions_all ON public.gold_transactions;
CREATE POLICY gold_transactions_all ON public.gold_transactions
  FOR ALL USING (
    user_id = auth.uid()::text OR
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text AND status = 'accepted'
    )
  );


-- =========================================================
-- VERIFY POLICIES APPLIED
-- =========================================================
SELECT 
  schemaname,
  tablename,
  policyname,
  cmd,
  qual
FROM pg_policies 
WHERE schemaname = 'public'
ORDER BY tablename, policyname;
