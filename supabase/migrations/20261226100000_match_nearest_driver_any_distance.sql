begin;

-- Expand supported matching radii for staged nearest-driver lookup:
-- 3km -> 5km -> 8km -> 500km -> 20,000km (antipodal / global).
alter table public.driver_match_offers
  drop constraint if exists driver_match_offers_radius_supported;

alter table public.driver_match_offers
  add constraint driver_match_offers_radius_supported
  check (radius_meters in (3000, 5000, 8000, 500000, 20000000));

-- Copied from 20261119141631_p8_a02_local_gated_card_matching.sql,
-- updating only the allowed requested_radius_meters values.
create or replace function public.backend_find_nearby_driver_candidates(
  target_booking_request_id uuid,
  expected_booking_version integer,
  requested_radius_meters integer default 3000,
  requested_limit integer default 3
)
returns table (
  driver_id uuid,
  vehicle_id uuid,
  availability_version integer,
  vehicle_version integer,
  location_sequence bigint,
  distance_meters double precision
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  booking public.booking_requests%rowtype;
  observed_at timestamptz := statement_timestamp();
  pickup_latitude double precision;
  pickup_longitude double precision;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception using errcode = '42501', message = 'Backend access required.';
  end if;
  if target_booking_request_id is null
    or expected_booking_version is null or expected_booking_version < 1
    or requested_radius_meters is null or requested_radius_meters not in (3000, 5000, 8000, 500000, 20000000)
    or requested_limit is null or requested_limit not between 1 and 3 then
    raise exception using errcode = '22023', message = 'Candidate search inputs are invalid.';
  end if;

  -- No FOR UPDATE/SHARE: a STABLE function uses the caller statement snapshot.
  select b.* into booking from public.booking_requests b
  where b.id = target_booking_request_id;
  if not found then
    raise exception using errcode = 'P0002', message = 'Booking was not found.';
  end if;
  if booking.version <> expected_booking_version then
    raise exception using errcode = '40001', message = 'Booking version is stale.';
  end if;
  if not exists (select 1 from public.users u where u.id = booking.rider_id
    and u.role = 'rider' and not u.is_blocked) then
    raise exception using errcode = '42501', message = 'Rider cannot enter matching.';
  end if;
  if (booking.payment_method <> 'cash' and not (booking.payment_method = 'card' and private.p8_card_matching_enabled())) or booking.status not in ('confirmed', 'searching')
    or booking.matched_driver_id is not null or booking.matched_vehicle_id is not null
    or (booking.status = 'searching' and (booking.searching_at is null
      or booking.searching_at + interval '90 seconds' <= observed_at))
    or not exists (select 1 from public.fare_quotes q
      where q.id = booking.fare_quote_id and q.booking_request_id = booking.id
        and q.rider_id = booking.rider_id and q.status = 'locked'
        and q.pickup = booking.pickup and q.vehicle_type_code = booking.vehicle_type_code)
    or exists (select 1 from public.trips t where t.booking_request_id = booking.id) then
    raise exception using errcode = '55000', message = 'Candidate search requires an unmatched confirmed Cash booking with its locked FareQuote.';
  end if;
  pickup_latitude := (booking.pickup ->> 'latitude')::double precision;
  pickup_longitude := (booking.pickup ->> 'longitude')::double precision;

  return query
  select a.driver_id, v.id, a.version, v.version, latest.sequence, latest.distance_meters
  from public.driver_availability a
  join public.users u on u.id = a.driver_id and u.role = 'driver' and not u.is_blocked
  join public.driver_profiles p on p.user_id = u.id and p.approval_status = 'approved'
  join public.vehicles v on v.id = a.vehicle_id and v.driver_id = a.driver_id
    and v.is_active and v.vehicle_type_code = booking.vehicle_type_code
  -- Select latest sequence BEFORE quality filters: never resurrect an older fix.
  cross join lateral private.current_matching_gps(a.driver_id, pickup_latitude, pickup_longitude, observed_at) latest
  where a.state = 'available' and a.reserved_booking_request_id is null and a.active_trip_id is null
    and not exists (select 1 from public.trips t where t.driver_id = a.driver_id
      and t.status not in ('completed', 'cancelledByRider', 'cancelledByDriver', 'cancelledByAdmin', 'failed'))
    -- The existing booking/Driver unique constraint permits only one offer ever.
    and not exists (select 1 from public.driver_match_offers o
      where o.booking_request_id = booking.id and o.driver_id = a.driver_id)
    -- Inclusive boundary, with one micrometre solely for float roundoff.
    and latest.distance_meters <= requested_radius_meters::double precision + 0.000001
  order by latest.distance_meters, a.driver_id
  limit requested_limit;
end;
$$;

revoke all on function public.backend_find_nearby_driver_candidates(uuid, integer, integer, integer)
  from public, anon, authenticated, service_role;
grant execute on function public.backend_find_nearby_driver_candidates(uuid, integer, integer, integer)
  to service_role;

-- Copied from 20261223110000_driver_offer_45s_and_rider_contact_rpc.sql
-- (preserving the 45-second expires_at TTL), updating only the allowed
-- requested_radius_meters values.
create or replace function public.backend_create_driver_match_offer(
  target_booking_request_id uuid, target_driver_id uuid, target_vehicle_id uuid,
  requested_radius_meters integer, expected_booking_version integer
) returns public.driver_match_offers
language plpgsql security definer set search_path = '' as $$
declare b public.booking_requests%rowtype; o public.driver_match_offers%rowtype;
  a public.driver_availability%rowtype; gps record; observed_at timestamptz;
begin
  if target_booking_request_id is null or target_driver_id is null or target_vehicle_id is null
    or requested_radius_meters is null or requested_radius_meters not in (3000, 5000, 8000, 500000, 20000000)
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

commit;
