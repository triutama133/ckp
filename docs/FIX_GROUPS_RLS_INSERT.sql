-- =========================================================
-- FIX GROUPS TABLE RLS FOR INSERT (CREATE GROUP)
-- =========================================================
-- Problem: Users get "row violates row-level security policy"
--          when creating new groups
-- Solution: Simplify the INSERT policy to allow the creator
--           to insert their own groups
--
-- Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql

-- Drop old restrictive policies
DROP POLICY IF EXISTS groups_select ON public.groups;
DROP POLICY IF EXISTS groups_insert ON public.groups;
DROP POLICY IF EXISTS groups_update ON public.groups;
DROP POLICY IF EXISTS groups_delete ON public.groups;
DROP POLICY IF EXISTS "manage owned conversations" ON public.groups;

-- Allow SELECT: User can see groups they created or are member of
CREATE POLICY groups_select ON public.groups
  FOR SELECT USING (
    created_by = auth.uid()::text OR
    id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text
    )
  );

-- Allow INSERT: Trust the user creating the group
-- The created_by should be set by the client to auth.uid()
CREATE POLICY groups_insert ON public.groups
  FOR INSERT WITH CHECK (
    created_by = auth.uid()::text
  );

-- Allow UPDATE: Group creator can update their groups
CREATE POLICY groups_update ON public.groups
  FOR UPDATE USING (
    created_by = auth.uid()::text
  );

-- Allow DELETE: Group creator can delete their groups
CREATE POLICY groups_delete ON public.groups
  FOR DELETE USING (
    created_by = auth.uid()::text
  );
