-- Group chat replies can carry a card (saved transaction, summary, table) as
-- JSON text, so the other members see the same card instead of plain text.
-- Run once in the Supabase SQL editor. The app still works without it, but
-- other members then see plain text only.

alter table public.messages add column if not exists card text;
