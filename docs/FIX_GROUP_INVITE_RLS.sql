-- =========================================================
-- FIX GROUP MEMBERS RLS TO ALLOW INVITES & ACCEPTANCE
-- =========================================================
-- Problem: Group invite flows fail with RLS violations:
--   1. Inviting by email → RLS blocks INSERT 
--   2. Accepting invite → RLS blocks UPDATE (invitee can't update own row)
--   3. Token-based accept → RLS blocks INSERT (invitee can't insert own membership)
--   4. Admin removing members → RLS blocks DELETE
-- 
-- Solution: Comprehensive RLS policies untuk:
--   ✅ Owner/admin dapat invite (INSERT) members
--   ✅ Invitee dapat accept invite (UPDATE own row)
--   ✅ User dapat insert own membership saat token accept
--   ✅ Owner/admin/self dapat delete membership
--
-- IMPORTANT: Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql/editor
--
-- UPDATED: 12 Feb 2026 - Added self-update, self-insert, and delete policies

-- Drop ALL existing policies first to avoid conflicts
DROP POLICY IF EXISTS group_members_insert ON public.group_members;
DROP POLICY IF EXISTS group_members_update ON public.group_members;
DROP POLICY IF EXISTS group_members_insert_self ON public.group_members;
DROP POLICY IF EXISTS group_members_delete ON public.group_members;

-- New insert policy: Allow group creators OR 
-- members with owner/admin role to add members
CREATE POLICY group_members_insert ON public.group_members
  FOR INSERT WITH CHECK (
    -- Option 1: Group creator can always add
    group_id IN (
      SELECT id FROM public.groups WHERE created_by = auth.uid()::text
    )
    OR
    -- Option 2: Users with owner/admin role in group can add
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text 
        AND role IN ('owner', 'admin')
    )
  );

-- New update policy: Allow similar permissions for updating members
-- PLUS allow users to update their OWN membership (for accepting invites)
CREATE POLICY group_members_update ON public.group_members
  FOR UPDATE USING (
    -- Option 1: Group creators can update
    group_id IN (
      SELECT id FROM public.groups WHERE created_by = auth.uid()::text
    )
    OR
    -- Option 2: Members with owner/admin role in group can update
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text 
        AND role IN ('owner', 'admin')
    )
    OR
    -- Option 3: Users can update their OWN membership row (accept/leave invite)
    user_id = auth.uid()::text
  );

-- Allow users to insert their own membership row when accepting token invites
-- This supports the token-based invite acceptance flow
CREATE POLICY group_members_insert_self ON public.group_members
  FOR INSERT WITH CHECK (
    user_id = auth.uid()::text
  );

-- Delete policy: Allow group creators and admins to remove members
CREATE POLICY group_members_delete ON public.group_members
  FOR DELETE USING (
    -- Group creators can delete
    group_id IN (
      SELECT id FROM public.groups WHERE created_by = auth.uid()::text
    )
    OR
    -- Members with owner/admin role can delete
    group_id IN (
      SELECT group_id FROM public.group_members 
      WHERE user_id = auth.uid()::text 
        AND role IN ('owner', 'admin')
    )
    OR
    -- Users can remove themselves
    user_id = auth.uid()::text
  );
