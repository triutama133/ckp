-- =========================================================================
-- E2EE guards on the groups table
-- =========================================================================
-- Follow-up to 20261212000000_e2ee.sql. Without this, any Group admin could
-- switch a Group's `encrypted` flag back off (after which the server would
-- accept readable rows again) or move `key_version` backwards.
--
--   * encrypted can only go false -> true, never back
--   * only the Group's creator can switch it on
--   * key_version can only go up
--
-- Calls without a signed-in user (the SQL editor, the service role) are not
-- restricted, so support can still fix things by hand.
-- Run the whole file once in the Supabase SQL editor. Safe to re-run.
-- =========================================================================

begin;

create or replace function public.guard_group_encryption()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  me text := (select auth.uid())::text;
begin
  if me is null then
    return new;
  end if;

  if old.encrypted and not new.encrypted then
    raise exception 'End-to-end encryption cannot be switched off.'
      using errcode = 'P0001';
  end if;

  if not old.encrypted and new.encrypted
     and new.created_by is distinct from me then
    raise exception 'Only the Group owner can switch encryption on.'
      using errcode = 'P0001';
  end if;

  if new.key_version < old.key_version then
    raise exception 'The Group key version cannot go back.'
      using errcode = 'P0001';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_encryption on public.groups;
create trigger guard_encryption
  before update on public.groups
  for each row execute function public.guard_group_encryption();

commit;
