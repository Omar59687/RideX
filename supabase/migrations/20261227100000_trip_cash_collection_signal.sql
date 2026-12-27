begin;

create table if not exists public.trip_cash_collection_requests (
  trip_id uuid primary key references public.trips(id) on delete cascade,
  requested_by uuid not null references public.users(id) on delete restrict,
  amount_fils integer not null check (amount_fils > 0),
  requested_at timestamptz not null default now()
);

alter table public.trip_cash_collection_requests enable row level security;

drop policy if exists trip_cash_collection_requests_read
  on public.trip_cash_collection_requests;
create policy trip_cash_collection_requests_read
  on public.trip_cash_collection_requests
  for select
  to authenticated
  using (private.can_read_trip(trip_id));

revoke all on public.trip_cash_collection_requests from public, anon, authenticated;
grant select on public.trip_cash_collection_requests to authenticated;

create or replace function public.driver_mark_awaiting_cash(
  target_trip_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  v_trip record;
begin
  perform private.require_approved_driver();

  select id, driver_id, status, payment_method, current_fare_fils
    into v_trip
    from public.trips
   where id = target_trip_id;

  if not found then
    raise exception using errcode = 'P0002', message = 'Trip was not found.';
  end if;

  if v_trip.driver_id is distinct from auth.uid() then
    raise exception using errcode = '42501', message = 'Only the assigned driver can mark this trip awaiting cash.';
  end if;

  if v_trip.status <> 'inProgress' then
    raise exception using errcode = '55000', message = 'Trip must be in progress to mark awaiting cash.';
  end if;

  if v_trip.payment_method <> 'cash' then
    raise exception using errcode = '55000', message = 'Only cash trips can be marked awaiting cash.';
  end if;

  insert into public.trip_cash_collection_requests (trip_id, requested_by, amount_fils)
  values (target_trip_id, auth.uid(), v_trip.current_fare_fils)
  on conflict (trip_id) do nothing;

  return jsonb_build_object(
    'trip_id', target_trip_id,
    'awaiting_cash', true
  );
end;
$$;

revoke all on function public.driver_mark_awaiting_cash(uuid) from public, anon;
grant execute on function public.driver_mark_awaiting_cash(uuid) to authenticated;

commit;
