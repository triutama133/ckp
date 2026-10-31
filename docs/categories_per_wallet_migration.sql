-- =========================================================
-- MIGRATION: Categories Per Wallet/Account
-- =========================================================
-- Run this in Supabase SQL Editor to add account_id to categories

-- 1. Add new columns to categories table
ALTER TABLE public.categories 
ADD COLUMN IF NOT EXISTS account_id text,
ADD COLUMN IF NOT EXISTS scope text DEFAULT 'global';

-- 2. Add foreign key constraint (drop first if exists to avoid duplicate constraint error)
ALTER TABLE public.categories 
DROP CONSTRAINT IF EXISTS categories_account_id_fkey;

ALTER TABLE public.categories 
ADD CONSTRAINT categories_account_id_fkey 
FOREIGN KEY (account_id) REFERENCES public.accounts(id)
ON DELETE SET NULL;

-- 3. Update RLS policy for categories to include account ownership
DROP POLICY IF EXISTS categories_select ON public.categories;
CREATE POLICY categories_select ON public.categories
  FOR SELECT USING (
    -- User owns the category
    user_id = auth.uid()::text OR
    -- Category is global (no account_id)
    account_id IS NULL OR
    -- User owns the account that category is linked to
    account_id IN (
      SELECT id FROM public.accounts 
      WHERE user_id = auth.uid()::text OR
      group_id IN (
        SELECT group_id FROM public.group_members 
        WHERE user_id = auth.uid()::text AND status = 'accepted'
      )
    )
  );

DROP POLICY IF EXISTS categories_insert ON public.categories;
CREATE POLICY categories_insert ON public.categories
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text AND (
      account_id IS NULL OR
      account_id IN (
        SELECT id FROM public.accounts 
        WHERE user_id = auth.uid()::text OR
        group_id IN (
          SELECT group_id FROM public.group_members 
          WHERE user_id = auth.uid()::text AND status = 'accepted'
        )
      )
    )
  );

DROP POLICY IF EXISTS categories_update ON public.categories;
CREATE POLICY categories_update ON public.categories
  FOR UPDATE USING (
    user_id = auth.uid()::text AND (
      account_id IS NULL OR
      account_id IN (
        SELECT id FROM public.accounts 
        WHERE user_id = auth.uid()::text OR
        group_id IN (
          SELECT group_id FROM public.group_members 
          WHERE user_id = auth.uid()::text AND status = 'accepted'
        )
      )
    )
  );

DROP POLICY IF EXISTS categories_delete ON public.categories;
CREATE POLICY categories_delete ON public.categories
  FOR DELETE USING (
    user_id = auth.uid()::text
  );

-- 4. Create index for performance
CREATE INDEX IF NOT EXISTS idx_categories_account_id ON public.categories(account_id);
CREATE INDEX IF NOT EXISTS idx_categories_scope ON public.categories(scope);

-- 5. Verify migration
SELECT 
  column_name, 
  data_type, 
  is_nullable,
  column_default
FROM information_schema.columns 
WHERE table_schema = 'public' 
  AND table_name = 'categories'
ORDER BY ordinal_position;

-- Expected: Should show account_id and scope columns
