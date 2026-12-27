begin;

create index trips_completed_rider_count_idx on public.trips (rider_id)
where status = 'completed';

create function public.rider_completed_ride_count()
returns bigint
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not private.rider_saved_place_session_is_active() then
    raise exception using errcode = '42501', message = 'Active Rider session required';
  end if;

  return (
    select count(*) from public.trips
    where rider_id = auth.uid() and status = 'completed'
  );
end;
$$;

revoke all on function public.rider_completed_ride_count() from public, anon;
grant execute on function public.rider_completed_ride_count() to authenticated;

commit;
