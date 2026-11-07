-- Group chat now shares the app's replies too (is_system = true). Those must
-- not raise a "Pesan baru di grup" notification; only typed messages do.
-- Run once in the Supabase SQL editor.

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
  -- Group chat only.
  if new.group_id is null or new.group_id = '' then
    return new;
  end if;

  -- The app's replies are part of the conversation, not news.
  if coalesce(new.is_system, false) then
    return new;
  end if;

  body_text := coalesce(new.text, 'Pesan baru');
  if char_length(body_text) > 80 then
    body_text := left(body_text, 80) || '...';
  end if;

  -- Notify accepted members except sender.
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
