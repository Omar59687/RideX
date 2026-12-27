begin;

-- Return assigned driver's display name, rating aggregate, and (while the
-- trip is active) phone number to the unblocked rider who owns the trip.
-- Preserves the jsonb contract and returns NULL if unauthorized.
create or replace function public.rider_active_trip_driver_profile(
  target_trip_id uuid
) returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  profile jsonb;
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
      and u.role = 'rider'
      and not u.is_blocked
  ) then
    return null;
  end if;

  select jsonb_build_object(
    'display_name', u.display_name,
    'driver_phone', case
      when t.status in ('accepted', 'driverArriving', 'driverArrived', 'inProgress')
        then nullif(btrim(u.phone), '')
      else null
    end,
    'rating_average', coalesce(
      case when agg.rating_count > 0 then agg.rating_average end,
      dp.rating_average,
      0
    ),
    'rating_count', coalesce(
      case when agg.rating_count > 0 then agg.rating_count end,
      dp.rating_count,
      0
    )
  )
  into profile
  from public.trips t
  join public.users u on u.id = t.driver_id
  left join public.driver_profiles dp on dp.user_id = t.driver_id
  left join lateral (
    select
      round(avg(r.score)::numeric, 2)::numeric(3, 2) as rating_average,
      count(*)::integer as rating_count
    from public.ratings r
    where r.ratee_user_id = t.driver_id
  ) agg on true
  where t.id = target_trip_id
    and t.rider_id = caller_id;

  return profile;
end;
$$;

revoke all on function public.rider_active_trip_driver_profile(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.rider_active_trip_driver_profile(uuid)
  to authenticated;

commit;
