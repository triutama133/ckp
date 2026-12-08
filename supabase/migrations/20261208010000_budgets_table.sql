-- Category monthly budgets table for personal and shared group spaces.
-- Run once in Supabase SQL editor (or via `supabase db push`).

create table if not exists public.budgets (
  id text not null,
  category text not null,
  limit_amount numeric not null,
  period text default 'monthly'::text,
  alert_threshold numeric default 0.8,
  scope text default 'personal'::text,
  group_id text,
  created_at timestamp with time zone default now(),
  updated_at timestamp with time zone default now(),
  deleted_at timestamp with time zone,
  version integer default 1,
  user_id text,
  constraint budgets_pkey primary key (id),
  constraint budgets_group_id_fkey foreign key (group_id) references public.groups(id)
);

alter table public.budgets enable row level security;

drop policy if exists budgets_own_or_group on public.budgets;
create policy budgets_own_or_group on public.budgets
  for all to authenticated
  using (
    user_id = (select auth.uid())::text
    or public.is_group_member(group_id)
  )
  with check (
    user_id = (select auth.uid())::text
    or public.is_group_member(group_id)
  );
