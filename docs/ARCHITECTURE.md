# Motorcycle Manager — Architecture (Phase 1)

## Layers (Clean Architecture + MVVM)
- **domain** — pure Kotlin: models, repository interfaces, use cases (e.g. `CalculateFullToFullConsumption`, `ComputeNextService`). No Android imports.
- **data/local** — Room entities/DAOs, one entity per Supabase table, plus a `sync_queue` table.
- **data/remote** — Supabase Kotlin client (Auth, Postgrest, Storage), DTOs and mappers.
- **data/repository** — implementations. UI reads only from Room (Flow). Writes go to Room + sync_queue in one transaction.
- **feature/** — Compose screens + ViewModels (StateFlow), one package per module (dashboard, operations, fuel, maintenance, parts, trips, expenses, reports, settings).
- **core/** — design system (Material 3, Vazirmatn font, RTL), Jalali/Gregorian date service, notifications, logging, Hilt modules.

## Offline-first sync (built in Phase 5, schema is ready now)
- Client creates UUIDs, so pushes are idempotent upserts (`on_conflict=id`).
- Every row has `version` (server-incremented) and `deleted_at` (soft delete); sync never hard-deletes.
- Push: drain `sync_queue` in order (parents before children) via WorkManager with network constraint and exponential backoff.
- Pull: `updated_at > last_pull` per table.
- Conflict rule: if server `version` is newer than the version the edit was based on, keep both: apply server row, store local edit as a conflict record for the user to resolve. Nothing is dropped silently.

## Key schema decisions
- Dates are Gregorian `date` / `timestamptz` in the DB; Jalali is a presentation concern. `performed_on` (date) is separate from optional `performed_time` (time), so date-only records are never treated as timestamps.
- Composite FKs `(child.parent_id, user_id) -> parent(id, user_id)` make cross-user references impossible, on top of RLS.
- Intervals in `maintenance_schedules` are nullable: unconfigured means unconfigured; no manufacturer values are assumed.
- `v_fuel_consumption_full_to_full` computes L/100 km only between consecutive full tanks, and skips segments flagged `missed_previous`.
- `v_expense_ledger` unions fuel, activities, trip expenses and standalone `expense_items`, so no cost is entered or counted twice.
- Single currency per user (`profiles.currency_code`, default IRT, i.e. Toman; IRT is an unofficial but common code). Per-row currencies are not modelled.
- Trip fuel stops are `fuel_entries.trip_id`; `trip_expenses` covers accommodation, food, toll, other.

## Supabase setup
1. Create a project at supabase.com (free tier is enough).
2. SQL Editor: run the five files in `supabase/migrations/` in filename order (or `supabase db push` with the CLI).
3. Authentication → Providers: enable Email. For personal use, disable "Allow new users to sign up" after creating your own account.
4. Sign up in the app (Phase 2), then run `supabase/seed.sql` and the `select public.seed_delta_rally(...)` call from its header.
5. Project Settings → API: copy **Project URL** and the **anon/publishable key** into `local.properties` (see `local.properties.example`). Never use the service_role key in the app.
