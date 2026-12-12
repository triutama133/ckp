-- Minimal stand-in for the Supabase schema, only what the E2EE migrations touch.
-- Used by run_e2ee_sql_tests.sh against a throwaway local Postgres.

create role authenticated nologin;
create role anon nologin;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant usage on schema public to authenticated;

create table public.groups (id text primary key, name text, created_by text, deleted_at timestamptz);
create table public.group_members (id text primary key, group_id text, user_id text, role text, status text, deleted_at timestamptz);
create table public.notifications (id text primary key, user_id text, title text, body text, type text, data jsonb, is_read boolean, created_at timestamptz);
create table public.accounts (id text primary key, group_id text, user_id text, name text);
create table public.categories (id text primary key, group_id text, user_id text, name text);
create table public.goals (id text primary key, group_id text, user_id text, name text);
create table public.budgets (id text primary key, group_id text, user_id text, name text);
create table public.recurring_rules (id text primary key, group_id text, user_id text, name text);
create table public.transactions (id text primary key, group_id text, user_id text, name text);
create table public.gold_types (id text primary key, group_id text, user_id text, name text);
create table public.gold_holdings (id text primary key, group_id text, user_id text, name text);
create table public.gold_transactions (id text primary key, group_id text, user_id text, name text);
create table public.messages (id text primary key, group_id text, user_id text, text text, is_system boolean, created_at timestamptz);

