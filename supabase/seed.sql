-- Seed for the Delta Rally 250 Shahin. Contains only facts you supplied; nothing is invented.
-- It is a function because rows need the owner's auth user id, and `supabase db reset` runs seeds before any user exists.
-- Usage (SQL Editor, after you have signed up in the app):
--   select public.seed_delta_rally(
--     (select id from auth.users where email = 'YOU@example.com'),
--     date '2026-12-06');   -- the date your 5,372 km odometer reading was taken
create or replace function public.seed_delta_rally(p_user_id uuid, p_odometer_date date default current_date)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_moto uuid := gen_random_uuid();
  v_act  uuid := gen_random_uuid();
  v_sched uuid;
  c public.maintenance_component;
begin
  if p_user_id is null then raise exception 'user id is required'; end if;

  insert into public.motorcycles (id, user_id, brand, model, engine_cc, fuel_tank_liters)
  values (v_moto, p_user_id, 'Delta', 'Rally 250 Shahin', 250, 12.0);

  insert into public.odometer_readings (user_id, motorcycle_id, odometer_km, recorded_on, source, notes)
  values (p_user_id, v_moto, 5372, p_odometer_date, 'import', 'Last recorded odometer supplied by owner');

  -- 14 Aban 1405 = 2026-11-05 (verify). Odometer at that service is unknown, so it is left empty.
  insert into public.activities (id, user_id, motorcycle_id, category, title, performed_on, notes)
  values (v_act, p_user_id, v_moto, 'maintenance', 'Engine oil and oil filter change', date '2026-11-05',
          'Imported. Odometer at time of service not provided.');

  insert into public.maintenance_details (user_id, activity_id, component, quantity_liters)
  values (p_user_id, v_act, 'engine_oil', 1.4);
  insert into public.maintenance_details (user_id, activity_id, component)
  values (p_user_id, v_act, 'oil_filter');

  -- One schedule per component. Intervals stay NULL (unconfigured) until the owner sets verified values.
  foreach c in array enum_range(null::public.maintenance_component) loop
    continue when c = 'other';
    insert into public.maintenance_schedules (user_id, motorcycle_id, component, last_service_date, is_enabled)
    values (p_user_id, v_moto, c,
            case when c in ('engine_oil','oil_filter') then date '2026-11-05' end,
            c in ('engine_oil','oil_filter'));
  end loop;

  return v_moto;
end;
$$;
revoke all on function public.seed_delta_rally(uuid, date) from public, anon, authenticated;
