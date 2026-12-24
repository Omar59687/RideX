begin;

-- Automatically activate a driver's most recent vehicle when their application
-- is approved, if they do not already have an active vehicle.
create or replace function private.activate_vehicle_on_driver_approval()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.approval_status = 'approved'
     and not exists (
       select 1
       from public.vehicles v
       where v.driver_id = new.user_id
         and v.is_active
     ) then
    update public.vehicles
    set is_active = true
    where id = (
      select v.id
      from public.vehicles v
      where v.driver_id = new.user_id
      order by v.updated_at desc, v.created_at desc
      limit 1
    );
  end if;

  return new;
end;
$$;

-- Trigger entrypoints are only invoked by their owning table trigger; clients
-- must not receive the default PUBLIC execute grant on this SECURITY DEFINER.
revoke all on function private.activate_vehicle_on_driver_approval()
  from public, anon, authenticated;

drop trigger if exists driver_profiles_activate_vehicle_on_approval on public.driver_profiles;
create trigger driver_profiles_activate_vehicle_on_approval
after insert or update of approval_status on public.driver_profiles
for each row
execute function private.activate_vehicle_on_driver_approval();

-- Backfill any already-approved driver whose submitted vehicle is still inactive.
update public.vehicles v
set is_active = true
where not v.is_active
  and exists (
    select 1
    from public.driver_profiles dp
    where dp.user_id = v.driver_id
      and dp.approval_status = 'approved'
  )
  and not exists (
    select 1
    from public.vehicles v2
    where v2.driver_id = v.driver_id
      and v2.is_active
  )
  and v.id = (
    select v3.id
    from public.vehicles v3
    where v3.driver_id = v.driver_id
    order by v3.updated_at desc, v3.created_at desc
    limit 1
  );

commit;
