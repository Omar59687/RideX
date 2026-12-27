begin;

-- 1. Extend driver match offer TTL from 15 seconds to 45 seconds while
-- keeping historical 15-second rows valid.
alter table public.driver_match_offers
  drop constraint if exists driver_match_offers_expiry_exact;

alter table public.driver_match_offers
  add constraint driver_match_offers_expiry_exact
  check (
    expires_at between offered_at + interval '15 seconds'
    and offered_at + interval '60 seconds'
  );

alter table public.driver_match_offers
  alter column expires_at set default (now() + interval '45 seconds');

-- Recreate the latest backend_create_driver_match_offer definition
-- (from 20261119141631_p8_a02_local_gated_card_matching.sql), changing only
-- the new offer expiry interval from 15 seconds to 45 seconds.
create or replace function public.backend_create_driver_match_offer(
  target_booking_request_id uuid, target_driver_id uuid, target_vehicle_id uuid,
  requested_radius_meters integer, expected_booking_version integer
) returns public.driver_match_offers
language plpgsql security definer set search_path = '' as $$
declare b public.booking_requests%rowtype; o public.driver_match_offers%rowtype;
  a public.driver_availability%rowtype; gps record; observed_at timestamptz;
begin
  if target_booking_request_id is null or target_driver_id is null or target_vehicle_id is null
    or requested_radius_meters is null or requested_radius_meters not in (3000,5000,8000)
    or expected_booking_version is null or expected_booking_version < 1 then
    raise exception using errcode='22023',message='Matching offer inputs are invalid.';
  end if;
  perform private.lock_matching_driver(target_driver_id);
  perform 1 from public.users where id=(select rider_id from public.booking_requests where id=target_booking_request_id) for no key update;
  select * into b from public.booking_requests where id=target_booking_request_id for update;
  if not found then raise exception using errcode='P0002',message='Booking was not found.'; end if;
  perform 1 from public.driver_match_offers where booking_request_id=b.id order by id for update;
  -- Canonical pair uniqueness is the creation retry/recovery identity. Return
  -- terminal rows too: recovery never resurrects or extends an old offer.
  select * into o from public.driver_match_offers where booking_request_id=b.id and driver_id=target_driver_id;
  if found then
    if o.vehicle_id is distinct from target_vehicle_id or o.radius_meters is distinct from requested_radius_meters then
      raise exception using errcode='23505',message='Matching offer retry conflicts.';
    end if;
    return o;
  end if;
  if b.version <> expected_booking_version then raise exception using errcode='40001',message='Booking version is stale.'; end if;
  if (b.payment_method <> 'cash' and not (b.payment_method = 'card' and private.p8_card_matching_gate_locked())) or b.status not in ('confirmed','searching')
    or not exists(select 1 from public.fare_quotes q where q.id=b.fare_quote_id
      and q.booking_request_id=b.id and q.rider_id=b.rider_id and q.status='locked'
      and q.pickup=b.pickup and q.vehicle_type_code=b.vehicle_type_code)
    or exists(select 1 from public.trips t where t.booking_request_id=b.id) then
    raise exception using errcode='55000',message='Matching requires an unmatched Cash booking with its locked FareQuote.';
  end if;
  if not exists(select 1 from public.users where id=b.rider_id and role='rider' and not is_blocked) then
    raise exception using errcode='42501',message='A blocked Rider cannot enter matching.';
  end if;
  perform private.expire_booking_offers(b.id);
  select * into b from public.booking_requests where id=b.id;
  if b.status not in ('confirmed','searching') then
    raise exception using errcode='55000',message='The matching window has expired.';
  end if;
  if (select count(*) from public.driver_match_offers where booking_request_id=b.id and status='offered') >= 3 then
    raise exception using errcode='54000',message='A booking can have at most three active matching offers.';
  end if;
  select * into a from public.driver_availability where driver_id=target_driver_id for update;
  perform 1 from public.vehicles where id=target_vehicle_id for update;
  if not exists(select 1 from public.users u join public.driver_profiles p on p.user_id=u.id
    join public.vehicles v on v.driver_id=u.id and v.id=target_vehicle_id
    where u.id=target_driver_id and u.role='driver' and not u.is_blocked and p.approval_status='approved'
      and v.is_active and v.vehicle_type_code=b.vehicle_type_code)
    or a.driver_id is null or a.vehicle_id is distinct from target_vehicle_id
    or not (a.state='available' or (a.state='reserved' and a.reserved_booking_request_id=b.id))
    or a.active_trip_id is not null
    or exists(select 1 from public.trips t where t.driver_id=target_driver_id
      and t.status not in ('completed','cancelledByRider','cancelledByDriver','cancelledByAdmin','failed')) then
    raise exception using errcode='42501',message='Driver is not eligible for this matching offer.';
  end if;
  -- driver_record_location serializes on availability. After this lock wait,
  -- obtain the newest sequence and recompute, never trust discovery evidence.
  observed_at := clock_timestamp();
  select * into gps from private.current_matching_gps(target_driver_id,
    (b.pickup->>'latitude')::double precision,(b.pickup->>'longitude')::double precision,observed_at);
  if not found or gps.distance_meters > requested_radius_meters + 0.000001 then
    raise exception using errcode='55000',message='Current Driver location is not eligible for this offer.';
  end if;
  if b.searching_at is not null and b.searching_at + interval '90 seconds' <= observed_at then
    raise exception using errcode='55000',message='The matching window has expired.';
  end if;
  if b.status='confirmed' then
    update public.booking_requests set status='searching',searching_at=observed_at where id=b.id;
  end if;
  insert into public.driver_match_offers(booking_request_id,fare_quote_id,driver_id,vehicle_id,radius_meters,offered_at,expires_at)
    values(b.id,b.fare_quote_id,target_driver_id,target_vehicle_id,requested_radius_meters,observed_at,observed_at+interval '45 seconds') returning * into o;
  perform private.write_audit_record(null,'matching.offer_created',target_driver_id,null,
    jsonb_build_object('booking_request_id',b.id),
    jsonb_build_object('offer_id',o.id,'location_sequence',gps.sequence));
  return o;
end;
$$;

revoke all on function public.backend_create_driver_match_offer(uuid, uuid, uuid, integer, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.backend_create_driver_match_offer(uuid, uuid, uuid, integer, integer)
  to service_role;

-- 2. Return rider contact details to the assigned unblocked driver while the
-- trip is active. Returns NULL if unauthorized or not active.
create or replace function public.driver_active_trip_rider_contact(
  target_trip_id uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  contact jsonb;
begin
  if caller_id is null or target_trip_id is null then
    return null;
  end if;

  if not private.rating_session_is_active() then
    return null;
  end if;

  if not exists (
    select 1
    from public.users u
    where u.id = caller_id
      and u.role = 'driver'
      and not u.is_blocked
  ) then
    return null;
  end if;

  select jsonb_build_object(
    'display_name', u.display_name,
    'phone', u.phone,
    'email', u.email
  )
  into contact
  from public.trips t
  join public.users u on u.id = t.rider_id
  where t.id = target_trip_id
    and t.driver_id = caller_id
    and t.status in ('accepted', 'driverArriving', 'driverArrived', 'inProgress');

  return contact;
end;
$$;

revoke all on function public.driver_active_trip_rider_contact(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.driver_active_trip_rider_contact(uuid)
  to authenticated;

commit;
