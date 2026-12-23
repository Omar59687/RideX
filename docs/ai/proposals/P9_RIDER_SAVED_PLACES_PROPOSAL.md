# Rider Saved Places Backend Specification & Migration (`public.rider_saved_places`)

> **Status:** Prepared locally in [`supabase/migrations/20261219120000_p9_y06_rider_saved_places.sql`](../../../supabase/migrations/20261219120000_p9_y06_rider_saved_places.sql) — **NOT deployed** to hosted Supabase.
>
> Until this migration is reviewed and deployed to hosted Supabase, `HybridSavedPlacesStorage` preserves all device-local saved places (`SharedPreferences` keyed by `ridex.saved_places.v1.<userId>`) and automatically upgrades to cross-device server sync without losing, duplicating, or overwriting existing local places once the RPCs are live.

## 1. Architecture & Security Alignment

Aligned with `007_phase3_booking_fare_matching_foundation.sql` and `20261203130000_p9_y02_notification_contracts.sql`:

- **Table**: `public.rider_saved_places` referencing `public.rider_profiles (user_id) on delete cascade`.
- **Enum**: `public.saved_place_kind` (`home`, `work`, `shopping_bag`, `grad_cap`, `bookmark`).
- **Session-bound ownership RLS**: Every `SELECT`, `INSERT`, `UPDATE`, and `DELETE` policy requires `rider_id = auth.uid()` AND `private.rider_saved_place_session_is_active()` (live GoTrue `auth.sessions` check + non-expired JWT + non-blocked `rider` role in `public.users`).
- **Home/Work uniqueness**: Partial unique indexes `rider_saved_places_one_home_idx` (`where kind = 'home'`) and `rider_saved_places_one_work_idx` (`where kind = 'work'`).
- **Concurrency-safe 12-place limit**: `private.enforce_saved_places_limit()` acquires `pg_advisory_xact_lock(hashtextextended('rider_saved_places:' || new.rider_id::text, 0))` before counting rows, preventing concurrent inserts from bypassing the 12-place cap.
- **Input & coordinate validation**:
  - `label`: `char_length(btrim(label)) between 1 and 80`.
  - `location`: `private.is_valid_saved_place_location(location)` (reuses `private.is_valid_route_location` for numeric `latitude` in `[-90, 90]`, `longitude` in `[-180, 180]`, optional `label` `1..200`, plus optional `address` `1..240`).
  - `provider_name`: optional `1..40`; `provider_place_reference`: optional `1..255`.
- **Authoritative RPCs**:
  - `public.rider_list_saved_places()`
  - `public.rider_upsert_saved_place(target_place_id, requested_label, requested_kind, requested_location, requested_provider_name, requested_provider_place_reference)`
  - `public.rider_delete_saved_place(target_place_id)`

## 2. Client Hybrid Rollout Behavior

- Implemented in [`lib/features/rider_home/data/supabase_saved_places_storage.dart`](../../../lib/features/rider_home/data/supabase_saved_places_storage.dart) and [`lib/features/rider_home/data/saved_places_repository.dart`](../../../lib/features/rider_home/data/saved_places_repository.dart).
- **Before deployment**: PostgREST `PGRST202` / Postgres `42883` / `42P01` is caught cleanly and falls back to device-local storage (`SavedPlacesSyncMode.localOnly`).
- **First sync after deployment**: Device-local places are merged safely with server places (deduplicating Home/Work by `kind` and custom places by `id` or normalized label + ~15m proximity, preserving the newer `updatedAt` timestamp) and uploaded without silently losing or duplicating places.
- **Account switch / sign-out**: `SavedPlacesController` watches `sessionControllerProvider` and immediately clears/reloads scoped to the active `user.id`.

## 3. Post-Deploy Verification SQL Checks

1. Authenticated Rider A calls `rider_upsert_saved_place` for `home`, `work`, and custom `bookmark` → succeeds.
2. Authenticated Rider B calls `rider_list_saved_places()` → receives 0 rows from Rider A.
3. Blocked Rider A or expired session attempts `rider_list_saved_places()` / `rider_upsert_saved_place(...)` → rejected with SQLSTATE `42501`.
4. Invalid latitude (`95.0`) or empty label → rejected with SQLSTATE `22023`.
5. Concurrent insert beyond 12 places → serialized via advisory lock and rejected with SQLSTATE `54000`.
