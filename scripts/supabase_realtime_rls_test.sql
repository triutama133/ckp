-- Temporary permissive RLS policies for troubleshooting Realtime delivery.
-- RUN THIS ONLY IN A TEST PROJECT. Do NOT use in production.

-- Allow any authenticated user to SELECT messages (temporary)
DROP POLICY IF EXISTS debug_select_messages ON public.messages;
CREATE POLICY debug_select_messages ON public.messages
  FOR SELECT
  USING (auth.role() IS NOT NULL);

-- Allow any authenticated user to INSERT messages (temporary)
DROP POLICY IF EXISTS debug_insert_messages ON public.messages;
CREATE POLICY debug_insert_messages ON public.messages
  FOR INSERT
  WITH CHECK (auth.role() IS NOT NULL);

-- Allow any authenticated user to SELECT group_members (temporary)
DROP POLICY IF EXISTS debug_select_group_members ON public.group_members;
CREATE POLICY debug_select_group_members ON public.group_members
  FOR SELECT
  USING (auth.role() IS NOT NULL);

-- Allow any authenticated user to SELECT all tables (very permissive, for quick debug)
-- Uncomment to use (use with extreme caution):
-- DO $$ DECLARE r record; BEGIN
--   FOR r IN SELECT table_name FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE' LOOP
--     EXECUTE format('DROP POLICY IF EXISTS debug_select_all ON public.%I;', r.table_name);
--     EXECUTE format('CREATE POLICY debug_select_all ON public.%I FOR SELECT USING (auth.role() IS NOT NULL);', r.table_name);
--   END LOOP;
-- END $$;

-- After debugging, remove these policies and re-apply the restrictive policies from
-- scripts/supabase_realtime_rls.sql
