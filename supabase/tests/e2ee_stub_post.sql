-- Applied after the E2EE migrations: grants, RLS on groups, chat notify trigger.
grant all on all tables in schema public to authenticated;
alter table public.groups enable row level security;
create policy groups_select on public.groups for select to authenticated using (created_by = (select auth.uid())::text or exists (select 1 from group_members gm where gm.group_id=groups.id and gm.user_id=auth.uid()::text));
create policy groups_update on public.groups for update to authenticated using (public.is_group_admin(id)) with check (public.is_group_admin(id));

create trigger notify_msg after insert on public.messages for each row execute function public.notify_group_message_insert();
