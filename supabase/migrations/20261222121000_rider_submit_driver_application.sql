begin;

-- Stores full rider-submitted driver application metadata alongside the
-- canonical public.driver_profiles / public.vehicles rows so Admin
-- /admin/applications (admin_list_driver_applications) and
-- admin_operations_snapshot immediately reflect pending applications.
create table if not exists public.driver_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.users (id) on delete cascade,
  national_id_number text not null,
  license_number text not null,
  city text not null,
  vehicle_make text not null,
  vehicle_model text not null,
  vehicle_year smallint not null,
  vehicle_color text not null,
  registration_plate text not null,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  submitted_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint driver_applications_national_id_bounded check (char_length(btrim(national_id_number)) between 4 and 40),
  constraint driver_applications_license_bounded check (char_length(btrim(license_number)) between 4 and 40),
  constraint driver_applications_city_bounded check (char_length(btrim(city)) between 2 and 80),
  constraint driver_applications_vehicle_make_bounded check (char_length(btrim(vehicle_make)) between 1 and 100),
  constraint driver_applications_vehicle_model_bounded check (char_length(btrim(vehicle_model)) between 1 and 100),
  constraint driver_applications_vehicle_color_bounded check (char_length(btrim(vehicle_color)) between 1 and 50),
  constraint driver_applications_vehicle_year_bounded check (vehicle_year between 1990 and 2100),
  constraint driver_applications_plate_normalized check (
    registration_plate = upper(btrim(registration_plate))
    and char_length(registration_plate) between 3 and 32
    and registration_plate ~ '^[A-Z0-9][A-Z0-9 -]*[A-Z0-9]$'
  )
);

drop trigger if exists driver_applications_set_updated_at on public.driver_applications;
create trigger driver_applications_set_updated_at
before update on public.driver_applications
for each row execute function public.set_updated_at();

alter table public.driver_applications enable row level security;

drop policy if exists driver_applications_owner_or_admin_select on public.driver_applications;
create policy driver_applications_owner_or_admin_select
on public.driver_applications
for select
to authenticated
using (
  exists (
    select 1
    from public.users u
    where u.id = auth.uid()
      and not u.is_blocked
      and (u.id = driver_applications.user_id or u.role = 'admin')
  )
);

revoke all on table public.driver_applications from public, anon, authenticated;
grant select on table public.driver_applications to authenticated;

create or replace function public.rider_submit_driver_application(
  requested_national_id text,
  requested_license_number text,
  requested_city text,
  requested_vehicle_make text,
  requested_vehicle_model text,
  requested_vehicle_year smallint,
  requested_vehicle_color text,
  requested_plate_number text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  caller_user public.users%rowtype;
  v_national_id text := btrim(coalesce(requested_national_id, ''));
  v_license text := btrim(coalesce(requested_license_number, ''));
  v_city text := btrim(coalesce(requested_city, ''));
  v_make text := btrim(coalesce(requested_vehicle_make, ''));
  v_model text := btrim(coalesce(requested_vehicle_model, ''));
  v_color text := btrim(coalesce(requested_vehicle_color, ''));
  v_plate text := upper(btrim(coalesce(requested_plate_number, '')));
  v_app public.driver_applications%rowtype;
begin
  if not private.rating_session_is_active() then
    raise exception using
      errcode = '42501',
      message = 'Active authenticated session required.';
  end if;

  if caller_id is null then
    raise exception using
      errcode = '42501',
      message = 'Authentication is required.';
  end if;

  select *
  into caller_user
  from public.users
  where id = caller_id
  for update;

  if not found or caller_user.is_blocked then
    raise exception using
      errcode = '42501',
      message = 'Account is not eligible to apply as a driver.';
  end if;

  if caller_user.role <> 'rider' then
    raise exception using
      errcode = '22023',
      message = 'Only a Rider account can submit a driver application.';
  end if;

  if char_length(v_national_id) not between 4 and 40 then
    raise exception using errcode = '22023', message = 'National ID must be between 4 and 40 characters.';
  end if;
  if char_length(v_license) not between 4 and 40 then
    raise exception using errcode = '22023', message = 'Driver license number must be between 4 and 40 characters.';
  end if;
  if char_length(v_city) not between 2 and 80 then
    raise exception using errcode = '22023', message = 'City must be between 2 and 80 characters.';
  end if;
  if char_length(v_make) not between 1 and 100 then
    raise exception using errcode = '22023', message = 'Vehicle make is required.';
  end if;
  if char_length(v_model) not between 1 and 100 then
    raise exception using errcode = '22023', message = 'Vehicle model is required.';
  end if;
  if requested_vehicle_year is null or requested_vehicle_year not between 1990 and 2100 then
    raise exception using errcode = '22023', message = 'Vehicle year must be between 1990 and 2100.';
  end if;
  if char_length(v_color) not between 1 and 50 then
    raise exception using errcode = '22023', message = 'Vehicle color is required.';
  end if;
  if char_length(v_plate) not between 3 and 32
    or v_plate !~ '^[A-Z0-9][A-Z0-9 -]*[A-Z0-9]$' then
    raise exception using errcode = '22023', message = 'Plate number format is invalid.';
  end if;

  if exists (
    select 1
    from public.vehicles v
    where v.registration_plate = v_plate
      and v.driver_id <> caller_id
  ) then
    raise exception using
      errcode = '23505',
      message = 'This vehicle plate number is already registered.';
  end if;

  perform set_config('ridex.audit_actor_id', caller_id::text, true);
  perform set_config('ridex.audit_action', 'rider.driver_application_submitted', true);

  -- Promote user role to driver in pending approval state so existing
  -- admin_list_driver_applications / admin_operations_snapshot /
  -- admin_decide_driver_application contracts see this application immediately.
  update public.users
  set role = 'driver'
  where id = caller_id;

  insert into public.driver_profiles (
    user_id,
    approval_status,
    rejection_reason,
    is_online,
    is_available
  )
  values (
    caller_id,
    'pending',
    null,
    false,
    false
  )
  on conflict (user_id) do update
  set approval_status = 'pending',
      rejection_reason = null,
      is_online = false,
      is_available = false;

  insert into public.driver_availability (driver_id, state)
  values (caller_id, 'offline')
  on conflict (driver_id) do nothing;

  insert into public.vehicles (
    driver_id,
    vehicle_type_code,
    make,
    model,
    color,
    registration_plate,
    seat_capacity,
    model_year,
    is_active
  )
  values (
    caller_id,
    'economy',
    v_make,
    v_model,
    v_color,
    v_plate,
    4,
    requested_vehicle_year,
    false
  )
  on conflict (registration_plate) do update
  set make = excluded.make,
      model = excluded.model,
      color = excluded.color,
      model_year = excluded.model_year
  where public.vehicles.driver_id = caller_id;

  insert into public.driver_applications (
    user_id,
    national_id_number,
    license_number,
    city,
    vehicle_make,
    vehicle_model,
    vehicle_year,
    vehicle_color,
    registration_plate,
    status,
    submitted_at
  )
  values (
    caller_id,
    v_national_id,
    v_license,
    v_city,
    v_make,
    v_model,
    requested_vehicle_year,
    v_color,
    v_plate,
    'pending',
    now()
  )
  on conflict (user_id) do update
  set national_id_number = excluded.national_id_number,
      license_number = excluded.license_number,
      city = excluded.city,
      vehicle_make = excluded.vehicle_make,
      vehicle_model = excluded.vehicle_model,
      vehicle_year = excluded.vehicle_year,
      vehicle_color = excluded.vehicle_color,
      registration_plate = excluded.registration_plate,
      status = 'pending',
      submitted_at = now()
  returning * into v_app;

  return jsonb_build_object(
    'application_id', v_app.id,
    'user_id', v_app.user_id,
    'approval_status', 'pending',
    'city', v_app.city,
    'vehicle_make', v_app.vehicle_make,
    'vehicle_model', v_app.vehicle_model,
    'vehicle_year', v_app.vehicle_year,
    'vehicle_color', v_app.vehicle_color,
    'plate_number', v_app.registration_plate
  );
end;
$$;

revoke all on function public.rider_submit_driver_application(
  text, text, text, text, text, smallint, text, text
) from public, anon, authenticated, service_role;

grant execute on function public.rider_submit_driver_application(
  text, text, text, text, text, smallint, text, text
) to authenticated;

commit;
