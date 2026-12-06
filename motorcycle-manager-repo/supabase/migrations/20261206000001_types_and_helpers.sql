-- Migration 1: enums and shared helper functions
-- Dates are stored in Gregorian form (date / timestamptz). Jalali conversion is done on the client only.

create type public.activity_category   as enum ('maintenance','repair','part_replacement','inspection','adjustment','other');
create type public.maintenance_component as enum ('engine_oil','oil_filter','air_filter','spark_plug','chain','sprockets','brake_pads','brake_fluid','tires','battery','other');
create type public.expense_category    as enum ('fuel','maintenance','spare_parts','repairs','insurance','registration','equipment','travel','other');
create type public.trip_expense_category as enum ('accommodation','food','toll','other');
create type public.reminder_kind       as enum ('maintenance_schedule','part_lifetime','custom');
create type public.reminder_status     as enum ('pending','notified','snoozed','completed','dismissed');
create type public.part_status         as enum ('installed','replaced','in_stock');
create type public.part_role           as enum ('installed','removed');
create type public.odometer_source     as enum ('manual','activity','fuel','trip','import');
create type public.audit_action        as enum ('insert','update','delete');
create type public.calendar_system     as enum ('jalali','gregorian');

-- Bumps updated_at and version on every update (used for optimistic conflict detection during sync).
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  new.version    := old.version + 1;
  return new;
end;
$$;
