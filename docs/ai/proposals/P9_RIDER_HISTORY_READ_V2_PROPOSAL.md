# Proposed Backward-Compatible Migration: `user_trip_history_v2`

> **Status:** Proposal only — **NOT applied** to hosted Supabase.
>
> Today, `SupabaseRiderHistorySummaryRepository` already retrieves all existing authoritative fields (`pickup`, `destination`, `current_fare_fils`, `currency`, `route_distance_meters`, `route_duration_seconds`, `completed_at`, `terminated_at`, `trip_stops`, and `fare_quotes.vehicle_type_code` / `breakdown`) through existing participant-RLS policies (`trips_participant_select`, `trip_stops_participant_select`, `fare_quotes_participant_select`).
>
> This optional migration collapses the Activity list page enrichment into a single server-side RPC round-trip while leaving `user_trip_history_v1` completely unchanged.

## 1. Proposed SQL Migration

```sql
begin;

create or replace function public.user_trip_history_v2(
  page_size integer default 20,
  before_created_at timestamptz default null,
  before_trip_id uuid default null
)
returns table (
  contract_version integer,
  trip_id uuid,
  trip_version integer,
  trip_status public.trip_status,
  created_at timestamptz,
  completed_at timestamptz,
  terminated_at timestamptz,
  pickup_label text,
  destination_label text,
  current_fare_fils integer,
  currency text,
  payment_id uuid,
  payment_version integer,
  payment_method public.payment_method
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if page_size is null
     or page_size < 1
     or page_size > 50
     or (before_created_at is null) <> (before_trip_id is null) then
    raise exception using errcode = '22023', message = 'Invalid pagination.';
  end if;

  return query
  select
    2,
    t.id,
    t.version,
    t.status,
    t.created_at,
    t.completed_at,
    t.terminated_at,
    nullif(btrim(t.pickup ->> 'label'), ''),
    nullif(btrim(t.destination ->> 'label'), ''),
    t.current_fare_fils,
    t.currency,
    p.id,
    p.version,
    p.method
  from public.trips t
  left join public.payments p
    on p.trip_id = t.id
   and p.rider_id = t.rider_id
   and p.booking_request_id = t.booking_request_id
   and p.fare_quote_id = t.fare_quote_id
   and p.method = t.payment_method
   and p.currency = t.currency
  where private.can_read_canonical_payment(t.rider_id)
    and (
      before_created_at is null
      or (t.created_at, t.id) < (before_created_at, before_trip_id)
    )
  order by t.created_at desc, t.id desc
  limit page_size;
end;
$$;

revoke all on function public.user_trip_history_v2(integer, timestamptz, uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.user_trip_history_v2(integer, timestamptz, uuid)
  to authenticated;

commit;
```

## 2. Security & Authorization Considerations

- Reuses `private.can_read_canonical_payment(t.rider_id)` so blocked users, non-riders, and foreign riders receive zero rows.
- Preserves exact tuple keyset pagination `(t.created_at, t.id) < (before_created_at, before_trip_id)` and `page_size` bounds (`1..50`).
- Projects only sanitized text labels (`pickup ->> 'label'`, `destination ->> 'label'`) and authoritative fare/currency fields—no driver PII, raw coordinates, or payment provider secrets.
- `user_trip_history_v1` remains intact for backward compatibility with older app builds and existing tests.

## 3. Schema Gaps Still Absent in DB

- **Coupon / Promo discounts**: No `coupons` or `discounts` table/column exists on `fare_quotes` or `trips`. The UI never fabricates coupon discounts.
