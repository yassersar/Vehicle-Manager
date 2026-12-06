-- Migration 4: Row Level Security, grants, audit triggers, profile bootstrap, private storage

-- Hardening: anonymous (signed-out) role gets nothing; signed-in users get table access gated by RLS.
revoke all on all tables in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
revoke insert, update, delete on public.audit_logs from authenticated;

-- profiles: a user sees and edits only their own row
alter table public.profiles enable row level security;
create policy profiles_select on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy profiles_insert on public.profiles for insert to authenticated with check (id = (select auth.uid()));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- audit_logs: read-only for the owner
alter table public.audit_logs enable row level security;
create policy audit_logs_select on public.audit_logs for select to authenticated using (user_id = (select auth.uid()));

-- every other table: owner-only for all operations
do $$
declare t text;
begin
  foreach t in array array['motorcycles','odometer_readings','activities','maintenance_schedules','maintenance_details',
    'trips','fuel_entries','trip_expenses','parts','activity_parts','expense_items','reminders','attachments']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for select to authenticated using (user_id = (select auth.uid()))', t||'_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (user_id = (select auth.uid()))', t||'_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t||'_update', t);
    execute format('create policy %I on public.%I for delete to authenticated using (user_id = (select auth.uid()))', t||'_delete', t);
  end loop;
end $$;

-- Create a profile automatically at sign-up
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id) values (new.id) on conflict (id) do nothing;
  return new;
end;
$$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Audit logging for important tables
create or replace function public.log_audit()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_old jsonb; v_new jsonb; v_user uuid;
begin
  if tg_op = 'DELETE' then
    v_old := to_jsonb(old); v_user := old.user_id;
  elsif tg_op = 'UPDATE' then
    v_old := to_jsonb(old); v_new := to_jsonb(new); v_user := new.user_id;
    -- ignore no-op updates (only bookkeeping columns changed)
    if (v_old - 'updated_at' - 'version') = (v_new - 'updated_at' - 'version') then return null; end if;
  else
    v_new := to_jsonb(new); v_user := new.user_id;
  end if;
  insert into public.audit_logs (user_id, table_name, record_id, action, old_data, new_data, changed_by)
  values (v_user, tg_table_name, coalesce(v_new->>'id', v_old->>'id')::uuid, lower(tg_op)::public.audit_action,
          v_old, v_new, (select auth.uid()));
  return null;
end;
$$;
revoke all on function public.log_audit() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['motorcycles','activities','maintenance_schedules','fuel_entries','trips','parts','expense_items','odometer_readings']
  loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.log_audit()', t||'_audit', t);
  end loop;
end $$;

-- Private storage bucket; each user can only touch files under '<their uid>/...'
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('attachments', 'attachments', false, 10485760,
        array['image/jpeg','image/png','image/webp','image/heic','application/pdf'])
on conflict (id) do nothing;

create policy attachments_obj_select on storage.objects for select to authenticated
  using (bucket_id = 'attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy attachments_obj_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy attachments_obj_update on storage.objects for update to authenticated
  using (bucket_id = 'attachments' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy attachments_obj_delete on storage.objects for delete to authenticated
  using (bucket_id = 'attachments' and (storage.foldername(name))[1] = (select auth.uid())::text);
