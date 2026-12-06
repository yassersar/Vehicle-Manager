-- Migration 5: reporting views. security_invoker makes them respect the caller's RLS.

-- Current odometer = highest reading across every source
create view public.v_current_odometer with (security_invoker = true) as
select motorcycle_id, user_id, max(odometer_km) as odometer_km
from (
  select motorcycle_id, user_id, odometer_km from public.odometer_readings where deleted_at is null
  union all
  select motorcycle_id, user_id, odometer_km from public.activities   where deleted_at is null and odometer_km is not null
  union all
  select motorcycle_id, user_id, odometer_km from public.fuel_entries where deleted_at is null
) s
group by motorcycle_id, user_id;

-- Full-to-Full fuel consumption.
-- A segment = all fill-ups after one full tank up to and including the next full tank.
-- L/100km = litres in segment / (closing full odometer - opening full odometer) * 100.
-- Segments are excluded when there is no opening full tank, no closing full tank,
-- or any entry in the segment is flagged missed_previous (an unrecorded refuel would corrupt the figure).
create view public.v_fuel_consumption_full_to_full with (security_invoker = true) as
with ordered as (
  select f.*,
         count(*) filter (where f.is_full_tank) over w as fulls_before,
         max(f.odometer_km) filter (where f.is_full_tank) over w as baseline_km
  from public.fuel_entries f
  where f.deleted_at is null
  window w as (partition by f.motorcycle_id
               order by f.odometer_km, f.performed_on, f.performed_time, f.created_at
               rows between unbounded preceding and 1 preceding)
), segments as (
  select user_id, motorcycle_id, fulls_before, baseline_km,
         max(odometer_km) filter (where is_full_tank) as end_km,
         max(performed_on)                            as end_date,
         sum(liters)                                  as liters,
         sum(total_price)                             as fuel_cost,
         bool_or(missed_previous)                     as has_gap
  from ordered
  group by user_id, motorcycle_id, fulls_before, baseline_km
)
select user_id, motorcycle_id, end_date as period_end_date,
       baseline_km as start_odometer_km, end_km as end_odometer_km,
       (end_km - baseline_km) as distance_km,
       liters, fuel_cost,
       round(liters / (end_km - baseline_km) * 100, 2) as liters_per_100km
from segments
where baseline_km is not null and end_km is not null and end_km > baseline_km and not has_gap;

-- One ledger for all spending. Fuel, activities and trip expenses are read from their own tables
-- so nothing is entered twice; expense_items holds only standalone costs.
create view public.v_expense_ledger with (security_invoker = true) as
select 'fuel'::text as source, f.id as source_id, f.user_id, f.motorcycle_id,
       f.performed_on as expense_date, 'fuel'::public.expense_category as category, f.total_price as amount
from public.fuel_entries f where f.deleted_at is null
union all
select 'activity', a.id, a.user_id, a.motorcycle_id, a.performed_on,
       (case a.category when 'repair' then 'repairs' when 'part_replacement' then 'spare_parts' else 'maintenance' end)::public.expense_category,
       a.total_cost
from public.activities a where a.deleted_at is null and a.total_cost > 0
union all
select 'trip', e.id, e.user_id, t.motorcycle_id, e.expense_date, 'travel'::public.expense_category, e.amount
from public.trip_expenses e join public.trips t on t.id = e.trip_id and t.user_id = e.user_id
where e.deleted_at is null and t.deleted_at is null
union all
select 'expense_item', x.id, x.user_id, x.motorcycle_id, x.incurred_on, x.category, x.amount
from public.expense_items x where x.deleted_at is null;

-- Trip totals (fuel stops are fuel_entries linked by trip_id)
create view public.v_trip_summary with (security_invoker = true) as
select t.id as trip_id, t.user_id, t.motorcycle_id, t.title, t.total_distance_km,
       coalesce((select sum(f.total_price) from public.fuel_entries f where f.trip_id = t.id and f.deleted_at is null), 0) as fuel_total,
       coalesce((select sum(e.amount) from public.trip_expenses e where e.trip_id = t.id and e.deleted_at is null and e.category = 'accommodation'), 0) as accommodation_total,
       coalesce((select sum(e.amount) from public.trip_expenses e where e.trip_id = t.id and e.deleted_at is null and e.category = 'food'), 0) as food_total,
       coalesce((select sum(e.amount) from public.trip_expenses e where e.trip_id = t.id and e.deleted_at is null and e.category in ('toll','other')), 0) as other_total
from public.trips t where t.deleted_at is null;

grant select on public.v_current_odometer, public.v_fuel_consumption_full_to_full,
                public.v_expense_ledger, public.v_trip_summary to authenticated;
