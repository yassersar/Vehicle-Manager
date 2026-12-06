-- Migration 2: tables
-- Conventions on every synced table:
--   id          client-generated UUID (idempotent upserts)
--   user_id     owner (RLS)
--   deleted_at  soft delete (sync never hard-deletes silently)
--   version     incremented server-side on each update
--   unique (id, user_id) lets children use composite FKs so a row can never reference another user's parent.

-- 1. profiles -----------------------------------------------------------------
create table public.profiles (
  id             uuid primary key references auth.users(id) on delete cascade,
  display_name   text,
  language       text not null default 'fa' check (language in ('fa','en')),
  calendar       public.calendar_system not null default 'jalali',
  theme          text not null default 'system' check (theme in ('system','light','dark')),
  currency_code  text not null default 'IRT' check (currency_code ~ '^[A-Z]{3}$'),
  timezone       text not null default 'Asia/Tehran',
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  version        integer not null default 1
);

-- 2. motorcycles --------------------------------------------------------------
create table public.motorcycles (
  id                  uuid primary key default gen_random_uuid(),
  user_id             uuid not null default auth.uid() references auth.users(id) on delete cascade,
  brand               text not null,
  model               text not null,
  nickname            text,
  model_year          smallint check (model_year between 1900 and 2200),
  engine_cc           integer check (engine_cc > 0),
  fuel_tank_liters    numeric(5,1) check (fuel_tank_liters > 0),
  vin                 text,
  plate_number        text,
  purchase_date       date,
  notes               text,
  is_active           boolean not null default true,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted_at          timestamptz,
  version             integer not null default 1,
  unique (id, user_id)
);

-- 3. odometer_readings --------------------------------------------------------
create table public.odometer_readings (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id  uuid not null,
  odometer_km    integer not null check (odometer_km >= 0),
  recorded_on    date not null,
  recorded_at    timestamptz,
  source         public.odometer_source not null default 'manual',
  notes          text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz,
  version        integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade
);

-- 4. activities (operations) --------------------------------------------------
create table public.activities (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id   uuid not null,
  category        public.activity_category not null,
  title           text not null check (length(trim(title)) > 0),
  description     text,
  performed_on    date not null,
  performed_time  time,
  odometer_km     integer check (odometer_km >= 0),
  location        text,
  service_center  text,
  labor_cost      numeric(14,2) not null default 0 check (labor_cost >= 0),
  parts_cost      numeric(14,2) not null default 0 check (parts_cost >= 0),
  total_cost      numeric(14,2) generated always as (labor_cost + parts_cost) stored,
  notes           text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deleted_at      timestamptz,
  version         integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade
);

-- 13. maintenance_schedules (declared before maintenance_details which references it)
create table public.maintenance_schedules (
  id                        uuid primary key default gen_random_uuid(),
  user_id                   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id             uuid not null,
  component                 public.maintenance_component not null,
  custom_name               text,
  interval_km               integer check (interval_km > 0),   -- NULL = not configured (never assumed)
  interval_days             integer check (interval_days > 0), -- NULL = not configured
  last_service_date         date,
  last_service_odometer_km  integer check (last_service_odometer_km >= 0),
  next_due_date             date    generated always as (
                              case when interval_days is not null and last_service_date is not null
                                   then last_service_date + interval_days end) stored,
  next_due_km               integer generated always as (
                              case when interval_km is not null and last_service_odometer_km is not null
                                   then last_service_odometer_km + interval_km end) stored,
  is_enabled                boolean not null default true,
  remind_before_km          integer not null default 300 check (remind_before_km >= 0),
  remind_before_days        integer not null default 14  check (remind_before_days >= 0),
  notes                     text,
  created_at                timestamptz not null default now(),
  updated_at                timestamptz not null default now(),
  deleted_at                timestamptz,
  version                   integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade,
  check (component <> 'other' or custom_name is not null)
);
create unique index maintenance_schedules_unique_component
  on public.maintenance_schedules (motorcycle_id, component, coalesce(custom_name, ''))
  where deleted_at is null;

-- 5. maintenance_details (one row per component serviced in an activity) -------
create table public.maintenance_details (
  id                 uuid primary key default gen_random_uuid(),
  user_id            uuid not null default auth.uid() references auth.users(id) on delete cascade,
  activity_id        uuid not null,
  schedule_id        uuid,
  component          public.maintenance_component not null,
  custom_name        text,
  quantity_liters    numeric(6,2) check (quantity_liters >= 0),
  product_brand      text,
  product_spec       text,
  next_service_km    integer check (next_service_km >= 0),
  next_service_date  date,
  notes              text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  deleted_at         timestamptz,
  version            integer not null default 1,
  unique (id, user_id),
  foreign key (activity_id, user_id) references public.activities (id, user_id) on delete cascade,
  foreign key (schedule_id, user_id) references public.maintenance_schedules (id, user_id) on delete set null (schedule_id)
);

-- 7. trips --------------------------------------------------------------------
create table public.trips (
  id                    uuid primary key default gen_random_uuid(),
  user_id               uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id         uuid not null,
  title                 text not null check (length(trim(title)) > 0),
  start_location        text,
  destination           text,
  departure_date        date not null,
  return_date           date,
  start_odometer_km     integer check (start_odometer_km >= 0),
  end_odometer_km       integer check (end_odometer_km >= 0),
  total_distance_km     integer generated always as (
                          case when start_odometer_km is not null and end_odometer_km is not null
                               then end_odometer_km - start_odometer_km end) stored,
  notes                 text,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now(),
  deleted_at            timestamptz,
  version               integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade,
  check (return_date is null or return_date >= departure_date),
  check (end_odometer_km is null or start_odometer_km is null or end_odometer_km >= start_odometer_km)
);

-- 6. fuel_entries -------------------------------------------------------------
create table public.fuel_entries (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id     uuid not null,
  trip_id           uuid,
  performed_on      date not null,
  performed_time    time,
  odometer_km       integer not null check (odometer_km >= 0),
  liters            numeric(6,2) not null check (liters > 0),
  price_per_liter   numeric(12,2) not null check (price_per_liter >= 0),
  total_price       numeric(14,2) not null check (total_price >= 0),
  station           text,
  is_full_tank      boolean not null default true,
  missed_previous   boolean not null default false, -- true if a refuel before this one was not recorded: breaks the Full-to-Full chain
  notes             text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted_at        timestamptz,
  version           integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade,
  foreign key (trip_id, user_id) references public.trips (id, user_id) on delete set null (trip_id)
);

-- 8. trip_expenses (fuel stops are fuel_entries with trip_id, not duplicated here) ---
create table public.trip_expenses (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  trip_id       uuid not null,
  category      public.trip_expense_category not null,
  description   text,
  expense_date  date not null,
  amount        numeric(14,2) not null check (amount >= 0),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  deleted_at    timestamptz,
  version       integer not null default 1,
  unique (id, user_id),
  foreign key (trip_id, user_id) references public.trips (id, user_id) on delete cascade
);

-- 9. parts --------------------------------------------------------------------
create table public.parts (
  id                          uuid primary key default gen_random_uuid(),
  user_id                     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id               uuid not null,
  name                        text not null check (length(trim(name)) > 0),
  brand                       text,
  model                       text,
  part_number                 text,
  status                      public.part_status not null default 'installed',
  installed_on                date,
  installed_odometer_km       integer check (installed_odometer_km >= 0),
  expected_lifetime_km        integer check (expected_lifetime_km > 0),
  expected_lifetime_days      integer check (expected_lifetime_days > 0),
  replaced_on                 date,
  replaced_odometer_km        integer check (replaced_odometer_km >= 0),
  distance_used_km            integer generated always as (
                                case when installed_odometer_km is not null and replaced_odometer_km is not null
                                     then replaced_odometer_km - installed_odometer_km end) stored,
  purchase_price              numeric(14,2) check (purchase_price >= 0),
  supplier                    text,
  notes                       text,
  created_at                  timestamptz not null default now(),
  updated_at                  timestamptz not null default now(),
  deleted_at                  timestamptz,
  version                     integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade
);

-- 10. activity_parts ----------------------------------------------------------
create table public.activity_parts (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  activity_id  uuid not null,
  part_id      uuid not null,
  role         public.part_role not null default 'installed',
  quantity     numeric(8,2) not null default 1 check (quantity > 0),
  unit_price   numeric(14,2) check (unit_price >= 0),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz,
  version      integer not null default 1,
  unique (id, user_id),
  unique (activity_id, part_id, role),
  foreign key (activity_id, user_id) references public.activities (id, user_id) on delete cascade,
  foreign key (part_id, user_id)     references public.parts (id, user_id) on delete cascade
);

-- 11. expense_items (standalone expenses only: insurance, registration, equipment, other).
--     Fuel, activity and trip costs come from their own tables via v_expense_ledger, so nothing is double counted.
create table public.expense_items (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id  uuid not null,
  category       public.expense_category not null,
  title          text not null check (length(trim(title)) > 0),
  incurred_on    date not null,
  amount         numeric(14,2) not null check (amount >= 0),
  notes          text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  deleted_at     timestamptz,
  version        integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade
);

-- 12. reminders ---------------------------------------------------------------
create table public.reminders (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid() references auth.users(id) on delete cascade,
  motorcycle_id    uuid not null,
  kind             public.reminder_kind not null,
  schedule_id      uuid,
  part_id          uuid,
  title            text not null,
  due_date         date,
  due_odometer_km  integer check (due_odometer_km >= 0),
  notify_days_before integer not null default 14 check (notify_days_before >= 0),
  notify_km_before   integer not null default 300 check (notify_km_before >= 0),
  status           public.reminder_status not null default 'pending',
  snoozed_until    timestamptz,
  last_notified_at timestamptz,
  completed_at     timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz,
  version          integer not null default 1,
  unique (id, user_id),
  foreign key (motorcycle_id, user_id) references public.motorcycles (id, user_id) on delete cascade,
  foreign key (schedule_id, user_id) references public.maintenance_schedules (id, user_id) on delete cascade,
  foreign key (part_id, user_id)     references public.parts (id, user_id) on delete cascade,
  check (due_date is not null or due_odometer_km is not null)
);

-- 14. attachments (exactly one owner; file lives in private Storage bucket 'attachments') ----
create table public.attachments (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid() references auth.users(id) on delete cascade,
  activity_id      uuid,
  trip_id          uuid,
  part_id          uuid,
  expense_item_id  uuid,
  storage_path     text not null,  -- '<user_id>/<attachment_id>.<ext>'
  mime_type        text not null,
  size_bytes       integer check (size_bytes >= 0),
  caption          text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz,
  version          integer not null default 1,
  unique (id, user_id),
  foreign key (activity_id, user_id)     references public.activities (id, user_id) on delete cascade,
  foreign key (trip_id, user_id)         references public.trips (id, user_id) on delete cascade,
  foreign key (part_id, user_id)         references public.parts (id, user_id) on delete cascade,
  foreign key (expense_item_id, user_id) references public.expense_items (id, user_id) on delete cascade,
  check (num_nonnulls(activity_id, trip_id, part_id, expense_item_id) = 1),
  check (split_part(storage_path, '/', 1) = user_id::text)
);

-- 15. audit_logs (written only by trigger) ------------------------------------
create table public.audit_logs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users(id) on delete cascade,
  table_name  text not null,
  record_id   uuid not null,
  action      public.audit_action not null,
  old_data    jsonb,
  new_data    jsonb,
  changed_by  uuid,
  changed_at  timestamptz not null default now()
);

-- Triggers: updated_at/version -------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['profiles','motorcycles','odometer_readings','activities','maintenance_schedules',
    'maintenance_details','trips','fuel_entries','trip_expenses','parts','activity_parts','expense_items',
    'reminders','attachments']
  loop
    execute format('create trigger %I before update on public.%I for each row execute function public.set_updated_at()',
                   t || '_set_updated_at', t);
  end loop;
end $$;
