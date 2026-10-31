-- =========================================================================
-- Secure RLS: replace every legacy (permissive / debug / `true`) policy
-- =========================================================================
-- Before: several tables had `true` policies, so anyone with the public anon
-- key could read or modify all accounts, categories, messages, user emails
-- and group memberships, and could add themselves to any group.
--
-- After:
--   * Only signed-in users (`authenticated`) get any access. `anon` gets none.
--   * Data rows: your own rows, or rows of a group where you are an
--     ACCEPTED, non-removed member.
--   * Group membership changes: group owner/admin only. Members may accept
--     or decline their own invite but cannot change their own role or
--     undo a removal.
--   * Email lookup for invites and invite-link redemption go through
--     SECURITY DEFINER functions instead of open table reads.
--
-- Run the whole file at once in the Supabase SQL editor. It is one
-- transaction: if anything fails, nothing changes.
--
-- Requires app changes in the same release (already in the repo):
--   GroupService.inviteByEmail      -> rpc('find_user_by_email')
--   GroupService.acceptInviteRemote -> rpc('accept_group_invite')
--   SyncService                     -> uploads only your own group_members rows
--
-- Rollback (restores the old, insecure behavior): docs/FIX_ALL_RLS_PERMISSIVE.sql
-- =========================================================================

begin;

-- -------------------------------------------------------------------------
-- 1. Helper functions (SECURITY DEFINER avoids recursive RLS evaluation)
-- -------------------------------------------------------------------------

-- Accepted, non-removed member of the group, or its creator.
create or replace function public.is_group_member(gid text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select gid is not null and (
    exists (
      select 1 from public.group_members gm
      where gm.group_id = gid
        and gm.user_id = auth.uid()::text
        and gm.status = 'accepted'
        and gm.deleted_at is null
    )
    or exists (
      select 1 from public.groups g
      where g.id = gid
        and g.created_by = auth.uid()::text
        and g.deleted_at is null
    )
  );
$$;

-- Group creator, or accepted owner/admin.
create or replace function public.is_group_admin(gid text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select gid is not null and (
    exists (
      select 1 from public.groups g
      where g.id = gid and g.created_by = auth.uid()::text
    )
    or exists (
      select 1 from public.group_members gm
      where gm.group_id = gid
        and gm.user_id = auth.uid()::text
        and gm.status = 'accepted'
        and gm.deleted_at is null
        and gm.role in ('owner', 'admin')
    )
  );
$$;

-- Any non-removed membership row (including 'invited'): lets invitees see
-- the group they were invited to.
create or replace function public.has_group_membership(gid text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.group_members gm
    where gm.group_id = gid
      and gm.user_id = auth.uid()::text
      and gm.deleted_at is null
  );
$$;

-- Caller and target both have a non-removed membership in some group.
create or replace function public.shares_group_with(target text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select target = auth.uid()::text or exists (
    select 1
    from public.group_members mine
    join public.group_members theirs on theirs.group_id = mine.group_id
    where mine.user_id = auth.uid()::text
      and mine.deleted_at is null
      and theirs.user_id = target
      and theirs.deleted_at is null
  );
$$;

-- The caller already owns a membership row with this id (sync re-upsert).
create or replace function public.owns_member_row(row_id text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.group_members gm
    where gm.id = row_id and gm.user_id = auth.uid()::text
  );
$$;

-- Legacy name used by older scripts: now means "accepted member".
create or replace function public.user_is_group_member(check_group_id text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_group_member(check_group_id);
$$;

-- -------------------------------------------------------------------------
-- 2. RPCs replacing open table reads
-- -------------------------------------------------------------------------

-- Invite by email: exact-match lookup, signed-in users only.
create or replace function public.find_user_by_email(p_email text)
returns table (id text, email text, full_name text)
language sql stable security definer set search_path = public
as $$
  select u.id, u.email, u.full_name
  from public.users u
  where auth.uid() is not null
    and lower(u.email) = lower(trim(p_email))
  limit 1;
$$;

-- Redeem an invite link: validates the token server-side, joins the caller
-- as an accepted member and marks the invite used.
create or replace function public.accept_group_invite(p_token text)
returns public.group_members
language plpgsql security definer set search_path = public
as $$
declare
  me text := auth.uid()::text;
  inv public.group_invites;
  m public.group_members;
  now_ts timestamptz := now();
begin
  if me is null then
    raise exception 'not authenticated' using errcode = '28000';
  end if;

  select * into inv from public.group_invites
  where token = p_token
  for update;

  if not found then
    raise exception 'invite not found' using errcode = 'P0002';
  end if;
  if inv.used_at is not null then
    raise exception 'invite already used' using errcode = 'P0001';
  end if;
  if inv.expires_at is not null and inv.expires_at < now_ts then
    raise exception 'invite expired' using errcode = 'P0001';
  end if;

  -- Re-joining after removal is allowed here: the token proves an invite.
  perform set_config('app.bypass_member_guard', 'on', true);

  select * into m from public.group_members
  where group_id = inv.group_id and user_id = me
  limit 1;

  if found then
    update public.group_members
    set status = 'accepted',
        joined_at = coalesce(joined_at, now_ts),
        deleted_at = null,
        updated_at = now_ts
    where id = m.id
    returning * into m;
  else
    insert into public.group_members
      (id, group_id, user_id, role, status, joined_at, created_at, updated_at)
    values (
      'gm_' || inv.group_id || '_' || me || '_' ||
        (extract(epoch from now_ts) * 1000)::bigint,
      inv.group_id, me, 'member', 'accepted', now_ts, now_ts, now_ts
    )
    returning * into m;
  end if;

  update public.group_invites set used_at = now_ts where id = inv.id;
  return m;
end;
$$;

revoke all on function public.find_user_by_email(text) from public, anon;
revoke all on function public.accept_group_invite(text) from public, anon;
grant execute on function public.find_user_by_email(text) to authenticated;
grant execute on function public.accept_group_invite(text) to authenticated;

-- -------------------------------------------------------------------------
-- 3. Guard: members cannot escalate their own role or undo a removal
-- -------------------------------------------------------------------------

create or replace function public.guard_group_member_update()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  -- Server-side callers (service role) and the accept_group_invite RPC.
  if auth.uid() is null
     or coalesce(current_setting('app.bypass_member_guard', true), '') = 'on' then
    return new;
  end if;

  if new.group_id is distinct from old.group_id
     or new.user_id is distinct from old.user_id then
    raise exception 'group_id and user_id cannot be changed' using errcode = '42501';
  end if;

  if public.is_group_admin(old.group_id) then
    return new;
  end if;

  if new.role is distinct from old.role then
    raise exception 'only group admins can change roles' using errcode = '42501';
  end if;
  if old.deleted_at is not null and new.deleted_at is null then
    raise exception 'removed members must be re-invited' using errcode = '42501';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_guard_group_member_update on public.group_members;
create trigger trg_guard_group_member_update
before update on public.group_members
for each row execute function public.guard_group_member_update();

-- -------------------------------------------------------------------------
-- 4. Drop every existing policy on the affected tables
-- -------------------------------------------------------------------------

do $$
declare
  r record;
begin
  for r in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = any (array[
        'accounts', 'categories', 'goals', 'transactions',
        'gold_types', 'gold_holdings', 'gold_transactions',
        'groups', 'group_members', 'group_invites',
        'messages', 'users', 'notifications', 'device_tokens',
        'realtime_outbox'
      ])
  loop
    execute format('drop policy %I on %I.%I',
                   r.policyname, r.schemaname, r.tablename);
  end loop;
end;
$$;

-- -------------------------------------------------------------------------
-- 5. New policies
-- -------------------------------------------------------------------------

-- Finance data: own rows, or rows of a group you are an accepted member of.
do $$
declare
  t text;
begin
  foreach t in array array[
    'accounts', 'categories', 'goals', 'transactions',
    'gold_types', 'gold_holdings', 'gold_transactions'
  ]
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format(
      'create policy %I on public.%I for all to authenticated
         using (user_id = (select auth.uid())::text
                or public.is_group_member(group_id))
         with check (user_id = (select auth.uid())::text
                     or public.is_group_member(group_id))',
      t || '_own_or_group', t);
  end loop;
end;
$$;

-- groups
alter table public.groups enable row level security;
create policy groups_select on public.groups for select to authenticated
  using (created_by = (select auth.uid())::text
         or public.has_group_membership(id));
create policy groups_insert on public.groups for insert to authenticated
  with check (created_by = (select auth.uid())::text);
create policy groups_update on public.groups for update to authenticated
  using (public.is_group_admin(id))
  with check (public.is_group_admin(id));
create policy groups_delete on public.groups for delete to authenticated
  using (created_by = (select auth.uid())::text);

-- group_members
alter table public.group_members enable row level security;
create policy group_members_select on public.group_members for select to authenticated
  using (user_id = (select auth.uid())::text
         or public.is_group_member(group_id));
-- Admins add members; anyone may re-upsert a row they already own (sync).
-- Joining via link goes through accept_group_invite().
create policy group_members_insert on public.group_members for insert to authenticated
  with check (public.is_group_admin(group_id)
              or (user_id = (select auth.uid())::text
                  and public.owns_member_row(id)));
create policy group_members_update on public.group_members for update to authenticated
  using (user_id = (select auth.uid())::text
         or public.is_group_admin(group_id))
  with check (user_id = (select auth.uid())::text
              or public.is_group_admin(group_id));
create policy group_members_delete on public.group_members for delete to authenticated
  using (user_id = (select auth.uid())::text
         or public.is_group_admin(group_id));

-- group_invites (redeeming a token uses accept_group_invite())
alter table public.group_invites enable row level security;
create policy group_invites_select on public.group_invites for select to authenticated
  using (public.is_group_member(group_id));
create policy group_invites_insert on public.group_invites for insert to authenticated
  with check (public.is_group_member(group_id)
              and created_by = (select auth.uid())::text);
create policy group_invites_update on public.group_invites for update to authenticated
  using (public.is_group_member(group_id))
  with check (public.is_group_member(group_id));
create policy group_invites_delete on public.group_invites for delete to authenticated
  using (created_by = (select auth.uid())::text
         or public.is_group_admin(group_id));

-- messages
alter table public.messages enable row level security;
create policy messages_select on public.messages for select to authenticated
  using (user_id = (select auth.uid())::text
         or public.is_group_member(group_id));
create policy messages_insert on public.messages for insert to authenticated
  with check (user_id = (select auth.uid())::text
              and (group_id is null or public.is_group_member(group_id)));
create policy messages_update on public.messages for update to authenticated
  using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);
create policy messages_delete on public.messages for delete to authenticated
  using (user_id = (select auth.uid())::text
         or public.is_group_admin(group_id));

-- users: yourself, plus people you share a group with
alter table public.users enable row level security;
create policy users_select on public.users for select to authenticated
  using (id = (select auth.uid())::text
         or public.shares_group_with(id));
create policy users_insert on public.users for insert to authenticated
  with check (id = (select auth.uid())::text);
create policy users_update on public.users for update to authenticated
  using (id = (select auth.uid())::text)
  with check (id = (select auth.uid())::text);

-- notifications: read your own; create them for people you share a group with
alter table public.notifications enable row level security;
create policy notifications_select on public.notifications for select to authenticated
  using (user_id = (select auth.uid())::text);
create policy notifications_insert on public.notifications for insert to authenticated
  with check (public.shares_group_with(user_id));
create policy notifications_update on public.notifications for update to authenticated
  using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);
create policy notifications_delete on public.notifications for delete to authenticated
  using (user_id = (select auth.uid())::text);

-- device_tokens: only your own
alter table public.device_tokens enable row level security;
create policy device_tokens_own on public.device_tokens for all to authenticated
  using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);

-- realtime_outbox: server only (filled by SECURITY DEFINER trigger, read by
-- the worker with the service role). RLS on with no policies = no client access.
do $$
begin
  if to_regclass('public.realtime_outbox') is not null then
    execute 'alter table public.realtime_outbox enable row level security';
  end if;
end;
$$;

commit;

-- =========================================================================
-- Verify (run separately after the migration):
--
-- 1) No table in public without RLS (expect no rows):
--    select tablename from pg_tables
--    where schemaname = 'public' and rowsecurity = false;
--
-- 2) Anonymous access is gone (expect 0 for every count):
--    begin;
--    set local role anon;
--    select (select count(*) from accounts)      as accounts,
--           (select count(*) from categories)    as categories,
--           (select count(*) from messages)      as messages,
--           (select count(*) from users)         as users,
--           (select count(*) from group_members) as group_members;
--    rollback;
-- =========================================================================
