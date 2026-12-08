-- Recurring / planned bills table for personal and shared group spaces.
-- Run once in Supabase SQL editor (or via `supabase db push`).

create table if not exists public.recurring_rules (
  id text not null,
  title text not null,
  amount numeric not null,
  type text default 'expense'::text,
  category text,
  account_id text,
  frequency text default 'monthly'::text,
  next_due_date timestamp with time zone not null,
  is_active boolean default true,
  auto_create boolean default false,
  scope text default 'personal'::text,
  group_id text,
  created_at timestamp with time zone default now(),
  updated_at timestamp with time zone default now(),
  deleted_at timestamp with time zone,
  version integer default 1,
  user_id text,
  constraint recurring_rules_pkey primary key (id),
  constraint recurring_rules_account_id_fkey foreign key (account_id) references public.accounts(id),
  constraint recurring_rules_group_id_fkey foreign key (group_id) references public.groups(id)
);

alter table public.recurring_rules enable row level security;

drop policy if exists recurring_rules_own_or_group on public.recurring_rules;
create policy recurring_rules_own_or_group on public.recurring_rules
  for all to authenticated
  using (
    user_id = (select auth.uid())::text
    or public.is_group_member(group_id)
  )
  with check (
    user_id = (select auth.uid())::text
    or public.is_group_member(group_id)
  );
