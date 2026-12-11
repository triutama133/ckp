-- =========================================================================
-- Group end-to-end encryption (E2EE)
-- =========================================================================
-- What this adds
--   * user_keys            each person's PUBLIC key (the private key never
--                          leaves their phone)
--   * group_key_envelopes  the group key, wrapped for one member at a time;
--                          only that member's phone can open it
--   * groups.encrypted / groups.key_version
--   * enc + key_version on every Group-content table: the sealed blob that
--     holds amounts, names, notes, chat text ... (the app moves them there)
--   * a guard that refuses readable rows for an encrypted Group, so an old
--     app version cannot upload plaintext by accident
--   * the chat notification trigger no longer copies message text of an
--     encrypted message into the notification
--
-- What the server can still see: who is in a Group, ids, timestamps, which
-- account/goal a row links to, row counts and sizes, the Group name. It can
-- NOT see amounts, descriptions, categories, account/goal/budget names or
-- chat text of an encrypted Group.
--
-- Run the whole file once in the Supabase SQL editor (one transaction).
-- It changes no existing data. Safe to run before the app update ships.
-- =========================================================================

begin;

-- 1. Public keys ----------------------------------------------------------
create table if not exists public.user_keys (
  user_id text primary key,
  public_key text not null,
  updated_at timestamptz not null default now()
);
alter table public.user_keys enable row level security;

drop policy if exists user_keys_select on public.user_keys;
create policy user_keys_select on public.user_keys for select to authenticated
  using (public.shares_group_with(user_id));

drop policy if exists user_keys_insert on public.user_keys;
create policy user_keys_insert on public.user_keys for insert to authenticated
  with check (user_id = (select auth.uid())::text);

drop policy if exists user_keys_update on public.user_keys;
create policy user_keys_update on public.user_keys for update to authenticated
  using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);

-- 2. Wrapped group keys ---------------------------------------------------
create table if not exists public.group_key_envelopes (
  group_id text not null,
  user_id text not null,            -- who the key is for
  key_version integer not null,
  wrapped_key text not null,
  sender_user_id text not null,
  sender_public_key text not null,
  recipient_public_key text not null,
  created_at timestamptz not null default now(),
  primary key (group_id, user_id, key_version)
);
alter table public.group_key_envelopes enable row level security;

-- The recipient reads their own; members may see which envelopes exist so the
-- app knows who still needs a key (the blobs are useless without a private key).
drop policy if exists envelopes_select on public.group_key_envelopes;
create policy envelopes_select on public.group_key_envelopes
  for select to authenticated
  using (user_id = (select auth.uid())::text
         or public.is_group_member(group_id));

-- Only an accepted member may hand out keys, and only in their own name.
drop policy if exists envelopes_insert on public.group_key_envelopes;
create policy envelopes_insert on public.group_key_envelopes
  for insert to authenticated
  with check (sender_user_id = (select auth.uid())::text
              and public.is_group_member(group_id));

drop policy if exists envelopes_update on public.group_key_envelopes;
create policy envelopes_update on public.group_key_envelopes
  for update to authenticated
  using (sender_user_id = (select auth.uid())::text
         and public.is_group_member(group_id))
  with check (sender_user_id = (select auth.uid())::text
              and public.is_group_member(group_id));

-- 3. Group flag -----------------------------------------------------------
alter table public.groups
  add column if not exists encrypted boolean not null default false,
  add column if not exists key_version integer not null default 0;

-- 4. Sealed blob on every Group-content table ------------------------------
do $$
declare t text;
begin
  foreach t in array array[
    'accounts', 'categories', 'goals', 'budgets', 'recurring_rules',
    'transactions', 'messages', 'gold_types', 'gold_holdings',
    'gold_transactions'
  ]
  loop
    execute format('alter table public.%I add column if not exists enc text', t);
    -- messages already has a key_version-free shape; the others may too.
    execute format(
      'alter table public.%I add column if not exists key_version integer', t);
  end loop;
end $$;

-- 5. Refuse readable rows for an encrypted Group ---------------------------
create or replace function public.enforce_group_encryption()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.group_id is not null and new.group_id <> '' and new.enc is null then
    if exists (
      select 1 from public.groups g
      where g.id = new.group_id and g.encrypted
    ) then
      raise exception 'This Group is end-to-end encrypted: update the app to continue.'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array[
    'accounts', 'categories', 'goals', 'budgets', 'recurring_rules',
    'transactions', 'messages', 'gold_types', 'gold_holdings',
    'gold_transactions'
  ]
  loop
    execute format('drop trigger if exists enforce_encryption on public.%I', t);
    execute format(
      'create trigger enforce_encryption before insert or update on public.%I
         for each row execute function public.enforce_group_encryption()', t);
  end loop;
end $$;

-- 6. Chat notifications never copy sealed text ------------------------------
create or replace function public.notify_group_message_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  m record;
  body_text text;
begin
  if new.group_id is null or new.group_id = '' then
    return new;
  end if;
  if coalesce(new.is_system, false) then
    return new;
  end if;

  if new.enc is not null then
    body_text := 'Pesan baru';          -- sealed: the server cannot read it
  else
    body_text := coalesce(new.text, 'Pesan baru');
    if char_length(body_text) > 80 then
      body_text := left(body_text, 80) || '...';
    end if;
  end if;

  for m in
    select gm.user_id
    from public.group_members gm
    where gm.group_id = new.group_id
      and gm.status = 'accepted'
      and gm.user_id is not null
      and gm.user_id <> coalesce(new.user_id, '')
  loop
    insert into public.notifications (
      id, user_id, title, body, type, data, is_read, created_at
    ) values (
      'notif_chat_' || new.id || '_' || m.user_id,
      m.user_id,
      'Pesan baru di grup',
      body_text,
      'chat',
      jsonb_build_object(
        'group_id', new.group_id,
        'message_id', new.id,
        'sender_user_id', new.user_id
      ),
      false,
      coalesce(new.created_at, now())
    )
    on conflict (id) do nothing;
  end loop;

  return new;
end;
$$;

commit;
