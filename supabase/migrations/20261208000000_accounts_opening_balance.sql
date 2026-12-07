-- Sync each account's starting balance (`opening_balance`) across devices,
-- matching local SQLite v25 (`accounts.openingBalance`).
-- Run once in the Supabase SQL editor (or via `supabase db push`).

alter table public.accounts
  add column if not exists opening_balance numeric default 0;
