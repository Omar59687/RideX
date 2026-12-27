begin;

-- One authorized snapshot. Exact aggregates are deliberately separate from
-- bounded display rows and no personal/contact/payment fields are returned.
create function public.admin_operations_snapshot(include_operations boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  observed timestamptz := statement_timestamp();
  local_day date := (observed at time zone 'Asia/Amman')::date;
  week_start date := local_day - ((extract(dow from local_day)::int + 1) % 7);
  result jsonb;
begin
  if not private.rating_session_is_active() then
    raise exception using errcode = '42501', message = 'Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if include_operations is null then
    raise exception using errcode = '22023', message = 'Operations flag required.';
  end if;

  with active_trips as materialized (
    select t.* from public.trips t
    where t.status in ('accepted', 'driverArriving', 'driverArrived', 'inProgress')
  ), eligible_drivers as materialized (
    select u.id, coalesce(a.state::text, 'offline') as state, a.active_trip_id
    from public.users u
    join public.driver_profiles p on p.user_id = u.id and p.approval_status = 'approved'
    left join public.driver_availability a on a.driver_id = u.id
    where u.role = 'driver' and not u.is_blocked
  ), classified as materialized (
    select d.*, l.latitude, l.longitude,
      least(l.recorded_at, l.received_at) + interval '60 seconds' as position_until,
      case
        when d.state = 'offline' then 'unavailable'
        when l.sequence is null then 'missing'
        when (d.state = 'onTrip' and
            (t.id is null or l.trip_id is distinct from t.id))
          or (d.state <> 'onTrip' and l.trip_id is not null) then 'unavailable'
        when l.recorded_at < observed - interval '60 seconds'
          or l.received_at < observed - interval '60 seconds' then 'stale'
        when l.recorded_at <= observed + interval '5 seconds'
          and l.received_at <= observed
          and l.recorded_at <= l.received_at + interval '5 seconds'
          and l.accuracy_meters <= 50 then 'fresh'
        else 'unavailable'
      end as gps
    from eligible_drivers d
    left join active_trips t on t.id = d.active_trip_id and t.driver_id = d.id
    left join lateral (
      select l.* from public.driver_locations l
      where l.driver_id = d.id order by l.sequence desc limit 1
    ) l on d.state <> 'offline'
  ), days as (
    select week_start + day_offset as day
    from generate_series(0, local_day - week_start) as offsets(day_offset)
  ), week_counts as (
    select (t.completed_at at time zone 'Asia/Amman')::date as day, count(*) as total
    from public.trips t
    where t.status = 'completed'
      and t.completed_at >= (week_start::timestamp at time zone 'Asia/Amman')
      and t.completed_at <= observed
    group by 1
  )
  select jsonb_build_object(
    'observed_at', observed,
    'week_start', week_start,
    'week', (select jsonb_agg(coalesce(w.total, 0) order by d.day)
             from days d left join week_counts w on w.day = d.day),
    'counts', jsonb_build_object(
      'riders', (select count(*) from public.users where role = 'rider'),
      'drivers', (select count(*) from public.users where role = 'driver'),
      'approved', (select count(*) from eligible_drivers),
      'online', (select count(*) from classified where gps = 'fresh'),
      'available', (select count(*) from classified where state = 'available'),
      'reserved', (select count(*) from classified where state = 'reserved'),
      'assigned', (select count(*) from classified where state = 'onTrip'),
      'offline', (select count(*) from classified where state = 'offline'),
      'active', (select count(*) from active_trips),
      'completed', (select count(*) from public.trips where status = 'completed'),
      'pending', (select count(*) from public.driver_profiles p
                  join public.users u on u.id = p.user_id
                  where p.approval_status = 'pending' and u.role = 'driver' and not u.is_blocked),
      'support', (select count(*) from public.help_requests where status = 'open')
    ),
    'drivers', case when include_operations then coalesce((
      select jsonb_agg(jsonb_build_object('id', d.id, 'state', d.state, 'gps', d.gps,
        'position_until', case when d.gps = 'fresh' then d.position_until end,
        'position', case when d.gps = 'fresh'
          then jsonb_build_object('latitude', d.latitude, 'longitude', d.longitude) end)
        order by (d.state = 'offline'), d.id)
      from (select * from classified order by (state = 'offline'), id limit 50) d
    ), '[]'::jsonb) end,
    'trips', case when include_operations then coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'status', t.status,
        'pickup', jsonb_build_object('latitude', t.pickup->'latitude', 'longitude', t.pickup->'longitude'),
        'destination', jsonb_build_object('latitude', t.destination->'latitude', 'longitude', t.destination->'longitude'))
        order by t.updated_at desc, t.id)
      from (select * from active_trips order by updated_at desc, id limit 50) t
    ), '[]'::jsonb) end
  ) into result;
  return result;
end;
$$;

revoke all on function public.admin_operations_snapshot(boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_operations_snapshot(boolean) to authenticated;
commit;
