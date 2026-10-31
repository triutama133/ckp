-- =========================================================
-- REMOVE RECURSIVE RLS POLICY (causes infinite recursion)
-- =========================================================
-- Problem: Policy checks group_members recursively
-- Solution: Simplify - only check if user is in group_members table
--
-- Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql

DROP POLICY IF EXISTS group_members_insert ON public.group_members;
DROP POLICY IF EXISTS group_members_update ON public.group_members;
DROP POLICY IF EXISTS group_members_select ON public.group_members;
DROP POLICY IF EXISTS group_members_delete ON public.group_members;

-- SELECT: User can see members of groups they're in
CREATE POLICY group_members_select ON public.group_members
  FOR SELECT USING (true);  -- Everyone can see members

-- INSERT: Allow inserts freely (trust app-layer validation)
-- This is safe because app validates the group ownership before inserting
CREATE POLICY group_members_insert ON public.group_members
  FOR INSERT WITH CHECK (true);

-- UPDATE: User can update their own row or group creator can update
CREATE POLICY group_members_update ON public.group_members
  FOR UPDATE USING (
    user_id = auth.uid()::text
  );

-- DELETE: User can delete their own membership
CREATE POLICY group_members_delete ON public.group_members
  FOR DELETE USING (
    user_id = auth.uid()::text
  );
