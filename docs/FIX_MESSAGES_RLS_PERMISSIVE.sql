-- =========================================================
-- FIX MESSAGES TABLE RLS - PERMISSIVE POLICIES
-- =========================================================
-- Problem: RLS policy terlalu ketat, blocking insert/update
-- Solution: Buat policy yang lebih permissive untuk messages
--
-- Run this in Supabase SQL Editor:
-- https://supabase.com/dashboard/project/YOUR_PROJECT_ID/sql
-- =========================================================

-- Drop existing policies untuk messages
DROP POLICY IF EXISTS messages_select_group_member ON public.messages;
DROP POLICY IF EXISTS messages_insert_group_member ON public.messages;
DROP POLICY IF EXISTS messages_update_group_member ON public.messages;
DROP POLICY IF EXISTS messages_delete_group_member ON public.messages;

-- Enable RLS untuk messages table
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;

-- =========================================================
-- POLICY 1: SELECT (Read) Messages
-- User bisa baca messages jika:
-- - Messages milik user sendiri (user_id match)
-- - Messages di grup dimana user adalah member
-- =========================================================
CREATE POLICY messages_select_permissive ON public.messages
  FOR SELECT 
  USING (
    -- Personal messages: user owns it
    user_id = auth.uid()::text
    OR
    -- Group messages: user is member of the group
    (
      group_id IS NOT NULL 
      AND group_id IN (
        SELECT gm.group_id 
        FROM public.group_members gm 
        WHERE gm.user_id = auth.uid()::text
      )
    )
    OR
    -- Fallback: if group_id is NULL and no user_id match, allow read
    -- (This allows system messages or orphaned messages to be visible)
    (group_id IS NULL AND user_id IS NULL)
  );

-- =========================================================
-- POLICY 2: INSERT Messages
-- User bisa insert messages jika:
-- - Messages untuk diri sendiri (user_id = auth.uid)
-- - Messages untuk grup dimana user adalah member
-- =========================================================
CREATE POLICY messages_insert_permissive ON public.messages
  FOR INSERT 
  WITH CHECK (
    -- Allow insert if user_id matches current user
    user_id = auth.uid()::text
    OR
    -- Allow insert if message is for a group where user is member
    (
      group_id IS NOT NULL 
      AND group_id IN (
        SELECT gm.group_id 
        FROM public.group_members gm 
        WHERE gm.user_id = auth.uid()::text
      )
    )
    OR
    -- PERMISSIVE: Allow system messages (no user_id, no group_id)
    (user_id IS NULL AND group_id IS NULL)
  );

-- =========================================================
-- POLICY 3: UPDATE Messages
-- User bisa update messages yang mereka buat sendiri
-- atau messages di grup mereka
-- =========================================================
CREATE POLICY messages_update_permissive ON public.messages
  FOR UPDATE 
  USING (
    -- Can only update own messages
    user_id = auth.uid()::text
    OR
    -- Or messages in user's groups
    (
      group_id IS NOT NULL 
      AND group_id IN (
        SELECT gm.group_id 
        FROM public.group_members gm 
        WHERE gm.user_id = auth.uid()::text
      )
    )
  )
  WITH CHECK (
    -- After update, still must belong to user or their group
    user_id = auth.uid()::text
    OR
    (
      group_id IS NOT NULL 
      AND group_id IN (
        SELECT gm.group_id 
        FROM public.group_members gm 
        WHERE gm.user_id = auth.uid()::text
      )
    )
  );

-- =========================================================
-- POLICY 4: DELETE Messages (Soft Delete)
-- User bisa delete messages mereka sendiri
-- =========================================================
CREATE POLICY messages_delete_permissive ON public.messages
  FOR DELETE 
  USING (
    user_id = auth.uid()::text
    OR
    (
      group_id IS NOT NULL 
      AND group_id IN (
        SELECT gm.group_id 
        FROM public.group_members gm 
        WHERE gm.user_id = auth.uid()::text 
        AND gm.role IN ('owner', 'admin')
      )
    )
  );

-- =========================================================
-- VERIFY POLICIES
-- =========================================================
-- Check jika policies berhasil dibuat:
SELECT 
  schemaname,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual,
  with_check
FROM pg_policies 
WHERE tablename = 'messages' 
ORDER BY policyname;

-- Expected output: 4 policies
-- - messages_select_permissive
-- - messages_insert_permissive
-- - messages_update_permissive
-- - messages_delete_permissive

COMMENT ON TABLE public.messages IS 'Chat messages with permissive RLS policies - allows user messages + group messages';
