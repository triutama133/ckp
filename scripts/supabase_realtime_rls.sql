-- Recommended RLS policies for realtime `messages` and `group_members` tables
-- Apply these in the Supabase SQL editor (Project -> SQL Editor -> New Query).
-- Notes:
-- 1) Enable Realtime (Replication) for the `messages` and `group_members` tables
--    in the Supabase Console (Realtime -> Add table).
-- 2) Ensure RLS is enabled on these tables (Supabase enables by default when
--    creating policies). These policies grant access only to accepted group members.

-- messages: allow only group members to select messages for that group
CREATE POLICY if_group_member_select ON public.messages
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.group_members gm
      WHERE gm.group_id = messages.group_id
        AND gm.user_id = auth.uid()
        AND gm.status = 'accepted'
    )
  );

-- messages: allow inserts only when user_id matches auth.uid() and group membership
CREATE POLICY if_owner_insert ON public.messages
  FOR INSERT
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM public.group_members gm
      WHERE gm.group_id = messages.group_id
        AND gm.user_id = auth.uid()
        AND gm.status = 'accepted'
    )
  );

-- messages: allow updates/deletes only by the message owner
CREATE POLICY if_owner_update_delete ON public.messages
  FOR UPDATE, DELETE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- group_members: allow users to see their own membership rows
CREATE POLICY group_members_select_self ON public.group_members
  FOR SELECT
  USING (
    user_id = auth.uid()
    OR EXISTS (
      SELECT 1 FROM public.group_members gm2
      WHERE gm2.group_id = group_members.group_id
        AND gm2.user_id = auth.uid()
        AND gm2.status = 'accepted'
    )
  );

-- group_members: allow users to insert their own membership (sign-up/accept flows)
CREATE POLICY group_members_insert_self ON public.group_members
  FOR INSERT
  WITH CHECK (user_id = auth.uid());

-- group_members: allow updates when user_id matches (e.g., accept invite)
CREATE POLICY group_members_update_self ON public.group_members
  FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- Optional: if you have server-side processes that need full access (service_role),
-- keep using the `service_role` key server-side only. Do NOT expose it to clients.
