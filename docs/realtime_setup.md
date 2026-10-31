Realtime setup and RLS instructions
=================================

Follow these steps to enable Realtime delivery for `messages` (and related tables)
and apply the recommended RLS policies included in `scripts/supabase_realtime_rls.sql`.

1) Enable Realtime/Replication for tables
  - Open Supabase Console -> Realtime (left sidebar) -> "Add table"
  - Add `public.messages` and `public.group_members` (and any other tables you need realtime for)

2) Apply RLS policies
  - Open Supabase Console -> SQL Editor -> New Query
  - Paste the contents of `scripts/supabase_realtime_rls.sql` and run it.

3) Verify Auth and RLS behavior
  - Make sure your client tokens are valid (use anon key + user JWTs for clients).
  - Ensure your app uses client JWTs (not `service_role`) on clients.

4) Re-run the realtime test locally
  - Install Node deps (if not already installed):
    ```bash
    npm install @supabase/supabase-js dotenv prompts
    ```
  - Make sure `.env` contains `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `JWT_A`, `JWT_B`, and `GROUP_ID`.
  - Run the test:
    ```bash
    node scripts/realtime_test.mjs
    ```

5) If client B still does not receive events
  - Check Supabase Realtime logs (Project -> Realtime -> Logs) for denied events.
  - Confirm the `messages` table is included in Realtime replication.
  - Double-check RLS `USING` expressions: `auth.uid()` must match `user_id` in rows.

6) Security reminder
  - Never embed `service_role` key in client-side code.
  - Use RLS policies to restrict access to only authorized members.

If you want, I can also generate RLS policies for additional tables (accounts,
transactions, goals, categories, gold_*). Tell me which tables you want policies for
and I'll add them.
