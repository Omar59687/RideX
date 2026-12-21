begin;

-- A Rider application becomes a pending Driver profile atomically. The
-- submitted vehicle remains inactive until the approved Driver meets the
-- existing vehicle eligibility workflow. Document values are private object
-- keys in the caller's own `driver-applications` bucket under `<uid>/`.
alter table public.driver_profiles
  add column if not exists application_details jsonb not null default '{}'::jsonb;

alter table public.driver_profiles
  add constraint driver_profiles_application_details_object
  check (jsonb_typeof(application_details) = 'object');

do $$ begin
  -- Supabase Storage is managed infrastructure and is absent in the generic
  -- PostgreSQL migration harness. Configure it only where it is installed.
  if to_regclass('storage.buckets') is not null and to_regclass('storage.objects') is not null then
    execute $q$insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
      values ('driver-applications','driver-applications',false,10485760,
        array['image/jpeg','image/png','application/pdf'])
      on conflict (id) do update set public=false,file_size_limit=10485760,
        allowed_mime_types=array['image/jpeg','image/png','application/pdf']$q$;
    execute $q$create policy p10_y13_driver_application_upload on storage.objects
      for insert to authenticated with check (bucket_id='driver-applications'
        and (storage.foldername(name))[1]=auth.uid()::text and owner_id=auth.uid()::text)$q$;
    execute $q$create policy p10_y13_driver_application_read on storage.objects
      for select to authenticated using (bucket_id='driver-applications' and
        ((storage.foldername(name))[1]=auth.uid()::text or exists
          (select 1 from public.users u where u.id=auth.uid() and u.role='admin' and not u.is_blocked)))$q$;
  end if;
end $$;

create or replace function public.rider_submit_driver_application(
  vehicle_type public.vehicle_type_code,
  vehicle_make text,
  vehicle_model text,
  vehicle_color text,
  vehicle_registration_plate text,
  vehicle_seat_capacity smallint,
  vehicle_model_year smallint,
  driver_license_number text,
  license_object_key text,
  registration_object_key text
)
returns public.driver_profiles
language plpgsql security definer set search_path = '' as $$
declare
  caller_id uuid := auth.uid();
  target_user public.users%rowtype;
  created_profile public.driver_profiles%rowtype;
  license_exists boolean;
  registration_exists boolean;
begin
  if caller_id is null or not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  select * into target_user from public.users where id=caller_id for update;
  if not found or target_user.is_blocked or target_user.role <> 'rider' then
    raise exception using errcode='42501', message='Only an eligible Rider can submit a Driver application.';
  end if;
  if char_length(btrim(coalesce(vehicle_make,''))) not between 1 and 100
    or char_length(btrim(coalesce(vehicle_model,''))) not between 1 and 100
    or char_length(btrim(coalesce(vehicle_color,''))) not between 1 and 50
    or char_length(btrim(coalesce(vehicle_registration_plate,''))) not between 3 and 32
    or vehicle_seat_capacity not between 1 and 12
    or (vehicle_model_year is not null and vehicle_model_year not between 1886 and 2100)
    or char_length(btrim(coalesce(driver_license_number,''))) not between 4 and 64 then
    raise exception using errcode='22023', message='Required Driver and vehicle details are invalid.';
  end if;
  if license_object_key is null or registration_object_key is null
    or left(license_object_key, char_length(caller_id::text||'/')) <> caller_id::text||'/'
    or left(registration_object_key, char_length(caller_id::text||'/')) <> caller_id::text||'/' then
    raise exception using errcode='22023', message='Required private Driver documents are missing or out of scope.';
  end if;
  if to_regclass('storage.objects') is null then
    raise exception using errcode='55000', message='Private document storage is unavailable.';
  end if;
  execute 'select exists (select 1 from storage.objects o where o.bucket_id=$1 and o.name=$2 and o.owner_id=$3), exists (select 1 from storage.objects o where o.bucket_id=$1 and o.name=$4 and o.owner_id=$3)'
    into strict license_exists, registration_exists
    using 'driver-applications',license_object_key,caller_id::text,registration_object_key;
  if not license_exists or not registration_exists then
    raise exception using errcode='22023', message='Both required private documents must be uploaded by this Rider.';
  end if;
  perform set_config('ridex.audit_actor_id',caller_id::text,true);
  perform set_config('ridex.audit_action','rider.driver_application_submitted',true);
  update public.users set role='driver' where id=caller_id and role='rider';
  -- Keep the Rider profile: historical Bookings may still reference it.
  insert into public.driver_profiles(user_id,approval_status,application_details)
  values (caller_id,'pending',jsonb_build_object(
    'driver_license_number',btrim(driver_license_number),
    'license_object_key',license_object_key,
    'registration_object_key',registration_object_key,
    'vehicle',jsonb_build_object('type',vehicle_type::text,'make',btrim(vehicle_make),
      'model',btrim(vehicle_model),'color',btrim(vehicle_color),
      'registration_plate',upper(btrim(vehicle_registration_plate)),
      'seat_capacity',vehicle_seat_capacity,'model_year',vehicle_model_year)))
  returning * into created_profile;
  insert into public.vehicles(driver_id,vehicle_type_code,make,model,color,
    registration_plate,seat_capacity,model_year,is_active)
  values(caller_id,vehicle_type,btrim(vehicle_make),btrim(vehicle_model),btrim(vehicle_color),
    upper(btrim(vehicle_registration_plate)),vehicle_seat_capacity,vehicle_model_year,false);
  perform private.write_audit_record(caller_id,'rider.driver_application_submitted',caller_id,null,
    '{}'::jsonb,jsonb_build_object('approval_status','pending'));
  return created_profile;
end;
$$;

create or replace function public.admin_list_driver_applications_with_details(
  requested_status text default 'pending',
  requested_limit integer default 20,
  cursor_created_at timestamptz default null,
  cursor_driver_id uuid default null
)
returns table (
  driver_user_id uuid, display_name text, email text, approval_status text,
  rejection_reason text, created_at timestamptz, updated_at timestamptz,
  version integer, application_details jsonb
)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.rating_session_is_active() then
    raise exception using errcode='42501', message='Active authenticated session required.';
  end if;
  perform private.require_nonblocked_admin();
  if requested_status is null or requested_status not in ('pending','approved','rejected')
    or requested_limit is null or requested_limit not between 1 and 50
    or ((cursor_created_at is null) <> (cursor_driver_id is null)) then
    raise exception using errcode='22023', message='Driver application page request is invalid.';
  end if;
  return query select p.user_id,u.display_name,u.email,p.approval_status,
    p.rejection_reason,p.created_at,p.updated_at,p.version,p.application_details
  from public.driver_profiles p join public.users u on u.id=p.user_id
  where u.role='driver' and p.approval_status=requested_status
    and (cursor_created_at is null or (p.created_at,p.user_id)<(cursor_created_at,cursor_driver_id))
  order by p.created_at desc,p.user_id desc limit requested_limit;
end;
$$;

revoke all on function public.rider_submit_driver_application(public.vehicle_type_code,text,text,text,text,smallint,smallint,text,text,text) from public,anon;
grant execute on function public.rider_submit_driver_application(public.vehicle_type_code,text,text,text,text,smallint,smallint,text,text,text) to authenticated;
revoke all on function public.admin_list_driver_applications_with_details(text,integer,timestamptz,uuid) from public,anon;
grant execute on function public.admin_list_driver_applications_with_details(text,integer,timestamptz,uuid) to authenticated;

commit;
