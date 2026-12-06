-- Migration 3: indexes (FK columns and the main query paths)
create index motorcycles_user_idx            on public.motorcycles (user_id) where deleted_at is null;
create index odometer_moto_date_idx          on public.odometer_readings (motorcycle_id, recorded_on desc, odometer_km desc) where deleted_at is null;
create index odometer_user_idx               on public.odometer_readings (user_id);
create index activities_moto_date_idx        on public.activities (motorcycle_id, performed_on desc) where deleted_at is null;
create index activities_user_idx             on public.activities (user_id);
create index activities_category_idx         on public.activities (motorcycle_id, category) where deleted_at is null;
create index maint_details_activity_idx      on public.maintenance_details (activity_id);
create index maint_details_schedule_idx      on public.maintenance_details (schedule_id);
create index maint_details_user_idx          on public.maintenance_details (user_id);
create index schedules_moto_idx              on public.maintenance_schedules (motorcycle_id) where deleted_at is null;
create index schedules_user_idx              on public.maintenance_schedules (user_id);
create index fuel_moto_odo_idx               on public.fuel_entries (motorcycle_id, odometer_km, performed_on) where deleted_at is null;
create index fuel_trip_idx                   on public.fuel_entries (trip_id);
create index fuel_user_idx                   on public.fuel_entries (user_id);
create index trips_moto_date_idx             on public.trips (motorcycle_id, departure_date desc) where deleted_at is null;
create index trips_user_idx                  on public.trips (user_id);
create index trip_expenses_trip_idx          on public.trip_expenses (trip_id) where deleted_at is null;
create index trip_expenses_user_idx          on public.trip_expenses (user_id);
create index parts_moto_idx                  on public.parts (motorcycle_id) where deleted_at is null;
create index parts_user_idx                  on public.parts (user_id);
create index activity_parts_part_idx         on public.activity_parts (part_id);
create index activity_parts_user_idx         on public.activity_parts (user_id);
create index expense_items_moto_date_idx     on public.expense_items (motorcycle_id, incurred_on desc) where deleted_at is null;
create index expense_items_user_idx          on public.expense_items (user_id);
create index reminders_moto_status_idx       on public.reminders (motorcycle_id, status) where deleted_at is null;
create index reminders_schedule_idx          on public.reminders (schedule_id);
create index reminders_part_idx              on public.reminders (part_id);
create index reminders_user_idx              on public.reminders (user_id);
create index attachments_user_idx            on public.attachments (user_id);
create index attachments_activity_idx        on public.attachments (activity_id);
create index attachments_trip_idx            on public.attachments (trip_id);
create index attachments_part_idx            on public.attachments (part_id);
create index attachments_expense_idx         on public.attachments (expense_item_id);
create index audit_user_time_idx             on public.audit_logs (user_id, changed_at desc);
create index audit_record_idx                on public.audit_logs (table_name, record_id);

-- Incremental sync pulls: "everything changed since X"
create index activities_sync_idx    on public.activities (user_id, updated_at);
create index fuel_sync_idx          on public.fuel_entries (user_id, updated_at);

create unique index maint_details_unique_component on public.maintenance_details (activity_id, component, coalesce(custom_name, '')) where deleted_at is null;
